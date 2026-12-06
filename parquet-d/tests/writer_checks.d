/// D-side structural checks on whole files produced by `parquet.writer`.
/// These cover framing, footer bookkeeping and input validation; the proof
/// that the files are actually valid Parquet is the external pyarrow/DuckDB
/// read in `tests/external_verify.sh`, not these checks.
module tests.writer_checks;

import parquet.writer;
import parquet.reader : ParquetReader;
import parquet.thrift_codec : PhysicalType;
import std.bitmanip : littleEndianToNative;
import std.conv : to;
import std.exception : assertThrown;

private uint footerLength(const(ubyte)[] file) {
    ubyte[4] b = file[$ - 8 .. $ - 4];
    return littleEndianToNative!uint(b);
}

private ubyte[] sample(Compression c) {
    auto w = new ParquetWriter([
        ColumnSpec("id", ColumnType.int64, false),
        ColumnSpec("text", ColumnType.string_),
    ], WriterOptions(c));
    w.addRow([ParquetValue(1L), ParquetValue("a")]);
    w.addRow([ParquetValue(2L), ParquetValue.null_]);
    w.addRow([ParquetValue(3L), ParquetValue("")]);
    return w.finish();
}

unittest {
    foreach (c; [Compression.uncompressed, Compression.zstd]) {
        const file = sample(c);
        assert(file[0 .. 4] == "PAR1" && file[$ - 4 .. $] == "PAR1");
        const len = footerLength(file);
        assert(len > 0 && 8 + len + 4 <= file.length);
        // First column chunk starts right after the leading magic: its page
        // header begins with field 1 (type, i32) = DATA_PAGE.
        assert(file[4 .. 6] == [0x15, 0x00]);
    }
}

// Uncompressed: the nullable string page body is exactly
// [len=4 LE][hybrid levels 1 0 1 -> one bit-packed group 0b101][PLAIN values].
unittest {
    const file = sample(Compression.uncompressed);
    const ubyte[] expectedBody = [
        2, 0, 0, 0, 0x03, 0x05,         // def levels: length 2, header 3, bits 101
        1, 0, 0, 0, 'a',                // "a"
        0, 0, 0, 0,                     // ""  (the null has no value)
    ];
    import std.algorithm.searching : canFind;
    assert((cast(const(ubyte)[]) file).canFind(expectedBody));
}

// Validation: wrong arity, wrong type, null in required column, bad UTF-8,
// int32 overflow; rejected rows leave the writer unchanged.
unittest {
    auto w = new ParquetWriter([
        ColumnSpec("n", ColumnType.int32, false),
        ColumnSpec("s", ColumnType.string_),
    ], WriterOptions(Compression.uncompressed));
    assertThrown(w.addRow([ParquetValue(1)]));
    assertThrown(w.addRow([ParquetValue("x"), ParquetValue("y")]));
    assertThrown(w.addRow([ParquetValue.null_, ParquetValue("y")]));
    assertThrown(w.addRow([ParquetValue(1), ParquetValue(cast(string) [cast(char) 0xff])]));
    assertThrown(w.addRow([ParquetValue(long(int.max) + 1), ParquetValue("y")]));
    assert(w.rowCount == 0);
    w.addRow([ParquetValue(1), ParquetValue.null_]);
    assert(w.rowCount == 1);
    w.finish();
    assertThrown(w.finish());
    assertThrown(w.addRow([ParquetValue(1), ParquetValue.null_]));
}

// Schema validation.
unittest {
    assertThrown(new ParquetWriter([]));
    assertThrown(new ParquetWriter([ColumnSpec("", ColumnType.int64)]));
    assertThrown(new ParquetWriter([ColumnSpec("a", ColumnType.int64),
        ColumnSpec("a", ColumnType.string_)]));
    assertThrown(new ParquetWriter([ColumnSpec("a", ColumnType.int64)],
        WriterOptions(Compression.zstd, 0)));
    auto zeroTarget = WriterOptions.init;
    zeroTarget.rowGroupTargetBytes = 0;
    assertThrown(new ParquetWriter([ColumnSpec("a", ColumnType.int64)], zeroTarget));
}

// A 300-byte filler so a handful of rows cross a small rowGroupTargetBytes.
private immutable string filler = {
    string s;
    foreach (i; 0 .. 300) s ~= cast(char)('a' + i % 26);
    return s;
}();

// #399: a small target byte size forces multiple row groups well below the
// writer's 128 MiB default, and every row still round-trips through
// parquet.reader correctly across the row-group boundaries.
unittest {
    auto opts = WriterOptions(Compression.uncompressed);
    opts.rowGroupTargetBytes = 4096; // deliberately tiny: see `filler`
    auto w = new ParquetWriter([
        ColumnSpec("id", ColumnType.int64, false),
        ColumnSpec("text", ColumnType.string_),
    ], opts);
    enum n = 2000;
    foreach (i; 0 .. n)
        w.addRow([ParquetValue(cast(long) i), ParquetValue("row-" ~ i.to!string ~ "-" ~ filler)]);
    assert(w.rowGroupCount > 1, "expected multiple row groups before finish()");
    const preFinishGroups = w.rowGroupCount;
    const file = w.finish();
    assert(w.rowGroupCount == preFinishGroups || w.rowGroupCount == preFinishGroups + 1);

    auto r = new ParquetReader(file);
    assert(r.numRowGroups > 1, "expected multiple row groups in the footer");
    assert(r.numRows == n);
    long seen;
    foreach (g; 0 .. r.numRowGroups) {
        auto cols = r.readRowGroup(g);
        const ids = cols[0];
        const texts = cols[1];
        assert(ids.length == texts.length);
        foreach (row; 0 .. ids.length) {
            assert(!ids.isNull(row) && ids.int64s[row] == seen,
                "row group " ~ g.to!string ~ " row " ~ row.to!string ~ ": id mismatch");
            assert(texts.text(row) == "row-" ~ seen.to!string ~ "-" ~ filler,
                "row group " ~ g.to!string ~ " row " ~ row.to!string ~ ": text mismatch");
            ++seen;
        }
    }
    assert(seen == n);
}

// #399: every row group's uncompressed size stays close to
// rowGroupTargetBytes regardless of total corpus size -- the structural
// proof that peak per-row-group buffering does not grow with the corpus.
// `RowGroup.totalByteSize` (page headers + uncompressed page bytes) is a
// direct proxy for what was buffered in `ColumnBuffer` just before the
// flush that produced it.
unittest {
    enum target = 4096;
    auto opts = WriterOptions(Compression.uncompressed);
    opts.rowGroupTargetBytes = target;
    auto w = new ParquetWriter([
        ColumnSpec("id", ColumnType.int64, false),
        ColumnSpec("text", ColumnType.string_),
    ], opts);
    foreach (i; 0 .. 5000)
        w.addRow([ParquetValue(cast(long) i), ParquetValue("row-" ~ i.to!string ~ "-" ~ filler)]);
    const file = w.finish();

    auto r = new ParquetReader(file);
    // 5000 rows at ~320 bytes/row against a 4 KiB target: dozens of row
    // groups, not one -- rules out a no-op flush trigger.
    assert(r.numRowGroups > 20, "expected many row groups, got " ~ r.numRowGroups.to!string);
    // One row's worth of overshoot (addRow flushes strictly after crossing
    // the target, so the triggering row is already buffered) plus small
    // per-column page-header overhead, generously bounded.
    foreach (g; 0 .. r.numRowGroups) {
        const size = r.metadata.rowGroups[g].totalByteSize;
        assert(size <= target + 2000,
            "row group " ~ g.to!string ~ " grew past the bound: " ~ size.to!string ~ " bytes");
    }
}

// Small input still produces exactly one row group: #399's flush trigger
// does not change behavior below its target (unaffected by the default
// 128 MiB target, and explicit here rather than only implied by the other
// single-row-group checks above still passing unmodified).
unittest {
    auto w = new ParquetWriter([ColumnSpec("id", ColumnType.int64, false)]);
    foreach (i; 0 .. 5) w.addRow([ParquetValue(cast(long) i)]);
    assert(w.rowGroupCount == 1);
    const file = w.finish();
    assert(w.rowGroupCount == 1);
    auto r = new ParquetReader(file);
    assert(r.numRowGroups == 1);
    assert(r.numRows == 5);
}

// A zero-row corpus still produces exactly one (empty) row group, matching
// the writer's pre-#399 behavior.
unittest {
    auto w = new ParquetWriter([ColumnSpec("id", ColumnType.int64, false)]);
    const file = w.finish();
    auto r = new ParquetReader(file);
    assert(r.numRowGroups == 1);
    assert(r.numRows == 0);
    assert(r.rowGroupNumRows(0) == 0);
}

// A stream emits the same deterministic bytes as the existing memory API,
// including arbitrary BYTE_ARRAY bytes (not UTF-8) and typed UTC timestamps.
unittest {
    import std.file : tempDir, read, remove;
    import std.path : buildPath;
    import std.stdio : File;
    import std.uuid : randomUUID;
    auto path = buildPath(tempDir(), "parquet-stream-" ~ randomUUID().toString);
    scope(exit) remove(path);
    auto schema = [ColumnSpec("id", ColumnType.int64, false),
        ColumnSpec("opaque", ColumnType.binary),
        ColumnSpec("when", ColumnType.timestampMicrosUtc)];
    auto options = WriterOptions(Compression.zstd);
    options.rowGroupTargetBytes = 48;
    auto memory = new ParquetWriter(schema, options);
    auto file = File(path, "wb");
    auto streaming = new ParquetWriter(schema, file, options);
    foreach (i; 0 .. 20) {
        auto value = i % 3 == 0 ? ParquetValue.null_ :
            ParquetValue.binary(i % 3 == 1 ? cast(const(ubyte)[]) [] : [cast(ubyte) 255, cast(ubyte) 0, cast(ubyte) 128]);
        auto timestamp = i % 3 == 0 ? ParquetValue.null_ : ParquetValue(-20L + i);
        auto row = [ParquetValue(cast(long) i), value, timestamp];
        memory.addRow(row);
        streaming.addRow(row);
    }
    assert(streaming.rowGroupCount > 1);
    assertThrown(streaming.finish());
    streaming.finishStream();
    file.close();
    assert(cast(const(ubyte)[]) read(path) == memory.finish());
    auto reader = ParquetReader.open(path);
    scope(exit) reader.close();
    assert(reader.columns[1].type == PhysicalType.byteArray &&
        !reader.columns[1].isString);
    assert(reader.columns[2].isTimestampMicrosUtc);
    long i;
    foreach (g; 0 .. reader.numRowGroups) {
        const opaque = reader.readColumn(g, 1);
        const stamp = reader.readColumn(g, 2);
        foreach (r; 0 .. opaque.length) {
            assert(opaque.isNull(r) == (i % 3 == 0));
            assert(stamp.isNull(r) == (i % 3 == 0));
            if (!opaque.isNull(r))
                assert(opaque.binaries[r] == (i % 3 == 1 ?
                    cast(const(ubyte)[]) [] : [cast(ubyte) 255, cast(ubyte) 0, cast(ubyte) 128]));
            if (!stamp.isNull(r)) assert(stamp.int64s[r] == -20 + i);
            ++i;
        }
    }
    assert(i == 20);
}

// Full row validation occurs before touching any column.
unittest {
    auto w = new ParquetWriter([ColumnSpec("binary", ColumnType.binary),
        ColumnSpec("timestamp", ColumnType.timestampMicrosUtc)]);
    assertThrown(w.addRow([ParquetValue("not bytes"), ParquetValue(1L)]));
    assertThrown(w.addRow([ParquetValue.binary([cast(ubyte) 0]), ParquetValue("not timestamp")]));
    assert(w.rowCount == 0);
}

unittest {
    import parquet.reader : ReaderOptions;
    import parquet.exception : ParquetFormatException;
    auto opts = WriterOptions(Compression.uncompressed);
    opts.maxRowGroupRows = 2;
    opts.maxRowGroups = 2;
    auto w = new ParquetWriter([ColumnSpec("x", ColumnType.binary, false)], opts);
    foreach (i; 0 .. 4) w.addRow([ParquetValue.binary(new ubyte[60])]);
    assert(w.rowGroupCount == 2);
    auto bytes = w.finish();
    auto limits = ReaderOptions.init;
    limits.maxColumnPageBytes = 50;
    auto r = new ParquetReader(bytes, limits);
    assertThrown!ParquetFormatException(r.readColumn(0, 0));
    // A final-file byte cap is checked before writing the over-budget chunk.
    opts.maxOutputBytes = 128;
    auto capped = new ParquetWriter([ColumnSpec("x", ColumnType.binary, false)], opts);
    capped.addRow([ParquetValue.binary(new ubyte[60])]);
    assertThrown(capped.addRow([ParquetValue.binary(new ubyte[60])]));
    assertThrown(capped.finish());
    assertThrown(capped.addRow([ParquetValue.binary([])]));
}

// Streaming bounded write buffer: byte-identical parity with in-memory finish()
// across buffer sizes that exercise partial fills, exact boundary straddles,
// oversized direct writes, multiple row groups, and zero-row files.
unittest {
    import std.file : tempDir, read, remove;
    import std.path : buildPath;
    import std.stdio : File;
    import std.uuid : randomUUID;

    auto schema = [
        ColumnSpec("id", ColumnType.int64, false),
        ColumnSpec("text", ColumnType.string_, false),
        ColumnSpec("opt", ColumnType.string_),
        ColumnSpec("raw", ColumnType.binary),
        ColumnSpec("flag", ColumnType.boolean),
    ];

    // Invalid streamBufferBytes must be rejected.
    auto badZero = WriterOptions.init;
    badZero.streamBufferBytes = 0;
    assertThrown(new ParquetWriter(schema, badZero));
    auto badHuge = WriterOptions.init;
    badHuge.streamBufferBytes = 2 * 1024 * 1024;
    assertThrown(new ParquetWriter(schema, badHuge));

    foreach (codec; [Compression.uncompressed, Compression.zstd]) {
        foreach (bufBytes; [cast(size_t) 16, cast(size_t) 64, cast(size_t) 4096, cast(size_t) 128 * 1024]) {
            auto opts = WriterOptions(codec);
            opts.rowGroupTargetBytes = 512;
            opts.streamBufferBytes = bufBytes;

            auto mem = new ParquetWriter(schema, opts);
            auto path = buildPath(tempDir(), "parquet-sbuf-" ~ randomUUID().toString);
            scope(exit) remove(path);
            auto file = File(path, "wb");
            auto stream = new ParquetWriter(schema, file, opts);

            foreach (i; 0 .. 40) {
                auto payload = new ubyte[i == 17 ? 200 : (i % 13)];
                foreach (j, ref b; payload) b = cast(ubyte)((i + j) & 0xff);
                auto row = [
                    ParquetValue(cast(long) i),
                    ParquetValue("row-" ~ i.to!string ~ "-" ~ filler[0 .. (i * 7) % 120]),
                    i % 3 == 0 ? ParquetValue.null_ : ParquetValue("opt-" ~ i.to!string),
                    i % 4 == 0 ? ParquetValue.null_ : ParquetValue.binary(payload),
                    i % 5 == 0 ? ParquetValue.null_ : ParquetValue((i & 1) == 0),
                ];
                mem.addRow(row);
                stream.addRow(row);
            }
            stream.finishStream();
            file.close();

            const expected = mem.finish();
            const actual = cast(const(ubyte)[]) read(path);
            assert(actual == expected, "streaming buffer parity mismatch");
        }
    }

    // Zero-row streaming file with bounded buffer matches in-memory bytes.
    {
        auto opts = WriterOptions(Compression.uncompressed);
        opts.streamBufferBytes = 16;
        auto mem = new ParquetWriter(schema, opts);
        auto path = buildPath(tempDir(), "parquet-sbuf-empty-" ~ randomUUID().toString);
        scope(exit) remove(path);
        auto file = File(path, "wb");
        auto stream = new ParquetWriter(schema, file, opts);
        stream.finishStream();
        file.close();
        assert(cast(const(ubyte)[]) read(path) == mem.finish());
    }
}
