# parquet-d

A native D Parquet writer and reader for flat tables.
`parquet.writer.ParquetWriter` buffers one row group at a time and supports both the existing full-file
in-memory API and an explicit streamed file sink. Groups flush when their
buffered data crosses `WriterOptions.rowGroupTargetBytes` (default 128 MiB)
or the row-count threshold. The default memory API still retains serialized
output; use the File constructor and finishStream for bounded streamed
output. A corpus smaller than the target still produces a single row group. `parquet.reader.ParquetReader`
reads flat Parquet files produced by other writers -- in particular the
pyarrow/parquet-cpp output that Hugging Face Hub corpora (FineWeb, C4, HF
`datasets` exports) are published as. The package has zero dependency on
scrubbed's own `dub.json` or `source/` tree and builds and tests entirely on
its own.

```d
import parquet.writer;

auto w = new ParquetWriter([
    ColumnSpec("id", ColumnType.int64, false),   // REQUIRED
    ColumnSpec("text", ColumnType.string_),      // OPTIONAL (nullable)
], WriterOptions(Compression.zstd));
w.addRow([ParquetValue(1L), ParquetValue("hello")]);
w.addRow([ParquetValue(2L), ParquetValue("")]);          // empty string
w.addRow([ParquetValue(3L), ParquetValue.null_]);        // null
w.writeFile("out.parquet");                              // or: ubyte[] bytes = w.finish();
```

## What it writes

- `PAR1` framing, Thrift compact-protocol footer (`FileMetaData` /
  `RowGroup` / `ColumnChunk` / `ColumnMetaData`), 4-byte little-endian footer
  length, trailing `PAR1`.
- Multiple row groups; one v1 data page per column in a row group.
- Column types: `string_` (`BYTE_ARRAY` + `STRING`/`UTF8`, UTF-8 validated on
  append), unannotated `binary` (arbitrary BYTE_ARRAY), `int32`, `int64`,
  `timestampMicrosUtc` (signed int64 UTC microseconds with both TIMESTAMP and
  TIMESTAMP_MICROS annotations), `double_`, `boolean`. Each column is `REQUIRED`
  or `OPTIONAL`; nested and repeated columns are not supported.
- `PLAIN` values. Nullable columns carry definition levels in the
  RLE/bit-packing hybrid encoding (bit-packed LSB-first), so a null and an
  empty string are distinct: pyarrow and DuckDB read them back as `None`/
  `NULL` and `""` respectively.
- zstd (default, level 3) or uncompressed pages.
- No dictionary encoding, no statistics, no page index, no Snappy.

A row group is buffered before its compressed page offsets are known.
With the memory API the serialized file remains retained until finish.
For a caller-owned new file, stream completed groups directly:

```d
import std.stdio : File;
auto sink = File("private-temporary.parquet", "wb");
auto w = new ParquetWriter([
    ColumnSpec("observed_at", ColumnType.timestampMicrosUtc, false),
    ColumnSpec("payload", ColumnType.binary)
], sink, WriterOptions.init);
w.addRow([ParquetValue(1700000000000000L), ParquetValue.binary([cast(ubyte) 0xff,cast(ubyte) 0x00])]);
w.finishStream(); // footer + flush, no full-file buffer
sink.close();     // caller owns atomic publication and cleanup
```

The writer checks the page-size/row-count integer limits and optional
`maxRowGroupRows`, `maxOutputBytes`, and `maxRowGroups` budgets.
A sink error may leave a partial file; never retry or publish that partial
file. The stream communicates with a seekable, empty local File; it does
not implement a distributed commit or an Arrow IPC writer. Footer bookkeeping
still grows with bounded row-group count.

## Reading

```d
import parquet.reader;

auto r = ParquetReader.open("corpus.parquet");   // mmap; or new ParquetReader(bytes)
const text = r.columnIndex("text");
foreach (g; 0 .. r.numRowGroups) {
    auto col = r.readColumn(g, text);            // one column chunk
    foreach (row; 0 .. col.length)
        if (!col.isNull(row)) process(col.text(row)); // exact stored bytes
}
r.close();
```

What it reads:

- Any number of row groups and pages; data pages v1 and v2; dictionary
  pages; index pages skipped.
- Flat schemas only: a root group of `REQUIRED`/`OPTIONAL` leaves. Nested
  groups and `REPEATED` fields are rejected.
- All eight physical types, returned in physical form (`ColumnValues`:
  one typed array plus a per-row null flag). Logical annotations
  (`STRING`, timestamps, ...) are reported on `ColumnDescriptor`, not
  applied. `isTimestampMicrosUtc` distinguishes explicit UTC microseconds
  from local or other-unit timestamps; signed integers remain raw physical
  values. String bytes are returned exactly as stored, not UTF-8 validated.
- Value encodings `PLAIN`, `PLAIN_DICTIONARY`/`RLE_DICTIONARY`, and `RLE`
  booleans; definition levels in the RLE/bit-packing hybrid. Nulls and empty
  strings stay distinct.
- Codecs `SNAPPY` (native decoder, `parquet.snappy`), `ZSTD` (vendored
  zstd), `GZIP` (the zlib inside D's Phobos runtime), and `UNCOMPRESSED`.
- Not supported, rejected with a `ParquetFormatException` that names the
  feature: `DELTA_BINARY_PACKED`, `DELTA_LENGTH_BYTE_ARRAY`,
  `DELTA_BYTE_ARRAY`, `BYTE_STREAM_SPLIT`, deprecated `BIT_PACKED` levels,
  `LZ4`/`LZ4_RAW`/`BROTLI`/`LZO`, encrypted files, and column data in
  external files. None of these appear in pyarrow's defaults or in the
  corpora verified below.

Input is treated as hostile: every offset, length, count, and dictionary
index from the file is checked explicitly (not left to D bounds checks,
which release builds drop), the Thrift decode guards the vendored protocol
against invalid type nibbles, forged sizes, and unbounded nesting, and
`ReaderOptions.maxRowGroupRows` (default 2^26) refuses forged row counts
before allocating for them. Forged page sizes are refused per codec before
the output buffer exists: Snappy's preamble must be reachable at its maximum
22x expansion, zstd's declared size must fit `ZSTD_decompressBound`, gzip's
must fit DEFLATE's ~1032x maximum ratio, and uncompressed pages must match
exactly. `FIXED_LEN_BYTE_ARRAY` widths must be positive, so every dictionary
entry costs page bytes. Pages themselves are not capped by default --
parquet-cpp checks its ~1 MiB page target only every 1024 values, so corpora
of long documents contain pages of hundreds of MiB -- but
`ReaderOptions.maxPageBytes` can impose a ceiling. Optional `maxColumnPageBytes` checks accumulated
uncompressed page-header sizes per decoded chunk; with
`boundColumnPagesByFooter` enabled the footer's advertised uncompressed
column total is a further cap. Applications should preflight file/footer,
row/group and aggregate group bytes rather than trust a compression ratio
alone. Malformed input raises `ParquetFormatException`,
never a D `Error`. Decoded values never alias the input buffer.

### Why Snappy is a native decoder

Parquet uses Snappy's raw block format, whose decoder is one varint preamble
plus a four-case tag loop (literal, and three copy forms), about 100 lines
in `parquet.snappy`. Google's snappy library is C++, not C: pyarrow's own
`libarrow` exports it as C++ symbols (`snappy::RawUncompress(...)`), and
building it needs a C++ toolchain, CMake-generated headers
(`snappy-stubs-public.h`) and linking the C++ runtime into D binaries --
far more build surface than zstd's plain-C `make` here, for a decompressor
this small. The native decoder is checked against hand-derived vectors, a
randomized independent encoder in its unit tests, and -- the real proof --
every SNAPPY page of the files below, which pyarrow wrote with Google's
snappy.

## Modules

- `parquet.thrift_codec` -- the `parquet.thrift` struct subset above, encoded
  with a vendored, unmodified copy of Apache Thrift's own D
  `TCompactProtocol` (`third_party/thrift`, six files from tag `v0.24.0`).
  See [`third_party/thrift/README.md`](third_party/thrift/README.md) for the
  pin, hashes, and why it is vendored instead of depending on the
  `apache-thrift` dub package (libevent/openssl).
  It also decodes footers and page headers for the reader, through the same
  protocol over a zero-copy slice transport.
- `parquet.writer` -- file framing, PLAIN encoding, the RLE/bit-packing hybrid
  encoder, and footer offset bookkeeping.
- `parquet.reader` -- footer/schema validation, page iteration, PLAIN and
  dictionary decoding, the RLE/bit-packing hybrid decoder, null placement.
- `parquet.snappy` -- raw Snappy block decompression.
- `parquet.exception` -- `ParquetFormatException`.
- `parquet.zstd_ffi` -- one-shot compression and exact-size decompression
  over the vendored zstd v1.5.7 (`third_party/zstd`, a byte-identical copy
  of scrubbed's pinned zstd).

## Build and test

```sh
cd parquet-d
dub build --compiler=ldc2
dub test --compiler=ldc2
```

Both build the pinned zstd archives and the six-file Thrift archive
(`.dub/thrift/libthrift_compact.a`) from vendored source, with no network
access. `dub test` runs the codec's hand-derived compact-protocol byte
vectors (encode and decode, plus malformed-metadata cases), the bit-packing
known-answer vector from the Parquet encodings spec, randomized hybrid
encode/decode checks against two independent encoders, Snappy vectors and a
randomized independent Snappy encoder, zstd round trips, whole-file
structural checks in `tests/writer_checks.d`, and writer-to-reader round
trips plus mutation fuzzing in `tests/reader_checks.d`.

### External proof (writer and reader)

```sh
parquet-d/tests/external_verify.sh          # or: ... writer | ... reader
```

creates a pinned `uv` venv (`pyarrow==25.0.1`, `duckdb==1.5.6`, exact pins
re-checked with `uv pip freeze`) under `.dub/external-verify`, builds the
`external-fixture` configuration, writes zstd and uncompressed versions of
three tables (a 1037-row mixed table with every column type, null/empty/
non-empty strings and long null and empty-string runs; a zero-row table; an
all-null column), and has both pyarrow and DuckDB read every file and compare
every value, type, nullability, and footer codec against the expected rows.

The reader half then downloads four real Hugging Face Hub files, each pinned
to a repository revision and SHA-256 (not committed; they stay under
`.dub/external-verify/real`, and each dataset keeps its own license):

| File | Source | Size | Why |
| --- | --- | --- | --- |
| `rotten_tomatoes.validation.parquet` | `cornell-movie-review-data/rotten_tomatoes`, HF parquet conversion, validation split | 90 KB | the file inspected when #392 was scoped |
| `fineweb.CC-MAIN-2013-20.004_00004.parquet` | `HuggingFaceFW/fineweb`, `data/CC-MAIN-2013-20/004_00004.parquet` (datatrove output) | 593 KB | a native FineWeb shard |
| `c4-10k.train.parquet` | `NeelNanda/c4-10k`, `data/train-00000-of-00001-*.parquet` | 13.6 MB | C4 text; 10 row groups; dictionary-to-PLAIN fallback |
| `the-stack-smol-xs.agda.parquet` | `bigcode/the-stack-smol-xs`, HF parquet conversion, `agda` config | 179 KB | real nulls (34 of 100 `max_stars_count`) |

All are SNAPPY with `PLAIN`/`RLE`/`RLE_DICTIONARY`. It also has the pinned
pyarrow write edge-case files (SNAPPY/ZSTD/GZIP/uncompressed, v1 and v2
pages, 64-byte pages, dictionary fallback, RLE booleans, NaN/-0.0/extreme
values, nulls in every type, `REQUIRED` columns, an all-null column, an
empty file). For every file, `parquet-reader-dump` (the `reader-dump`
configuration) writes each row's physical values and `tests/reader_verify.py`
compares them with pyarrow's decode of the same file: byte arrays byte for
byte, floats bit for bit, nulls as nulls. A negative control confirms the
comparison notices one altered byte; files using unsupported features must
be rejected with a message naming the feature; and 1000 mutations of each
real file must each decode or raise `ParquetFormatException`, never
anything else.

Network access is needed once, for the pinned wheels and the real files.

## Scrubbed integration (experimental)

The package remains standalone. The opt-in versioned source-event adapter
uses this flat reader/writer with strict bounded schemas, a licensed editorial
field allowlist and binary native evidence. See
[the columnar transport contract](../docs/columnar-transport.md). This is not a
generic pass-through of arbitrary Parquet datasets or nested Arrow arrays.
The existing JSONL/V3/V4 execution surfaces do not implicitly select it.

## Platform support

Verified on macOS arm64 with LDC 1.43.0 only.

## Not published

This package is **not** published to code.dlang.org. That is held for a
separate go-ahead.

## License

MIT for this package's own code (see `LICENSE`), including the Snappy
decoder, written from the format description with no Snappy code vendored.
Vendored code: Apache Thrift under Apache-2.0 (`third_party/thrift/LICENSE`,
`NOTICE`) and Zstandard under its BSD-style license
(`third_party/zstd/LICENSE`); see `THIRD_PARTY_NOTICES.md`.
