# Apache `nanoarrow` C IPC Evaluation

## Purpose

This document evaluates [Apache Arrow `nanoarrow`](https://arrow.apache.org/nanoarrow/)
(specifically its C99 core + IPC extension) as a candidate for native Arrow IPC
reading and writing in Scrubbed, per the follow-up contract in
[`docs/columnar-transport.md`](columnar-transport.md).

**Decision: NO-GO for v1.4.0 (defer).** Do not vendor `nanoarrow` yet. Keep the
existing native `parquet-d` transport and the separate
`internal-source-metadata:v1` relation as the only native columnar wire format
until a concrete downstream consumer requires incremental IPC streaming with an
explicit commit/abort protocol.

---

## 1. Library Profile, License, and Vendored Footprint

| Property | Apache `nanoarrow` (core + IPC extension) | Arrow C++ (`libarrow`) | Hand-rolled FlatBuffers |
|---|---|---|---|
| Language / ABI | Pure C99, zero C++ runtime | C++17 + heavy runtime | D |
| License | Apache-2.0 (`nanoarrow` + vendored `flatcc` runtime) | Apache-2.0 | MIT (in-repo) |
| Vendored source size | ~18–22k LOC total (`nanoarrow.c/.h`, `nanoarrow_ipc.c/.h`, `flatcc` runtime) | >500k LOC + CMake/transitive deps | ~2–4k LOC, high spec risk |
| Compiled object size (`-O2`) | ~150–250 KiB static archive | Tens of MiB | ~30–50 KiB |
| Platform fit (`dub.json`) | `cc -O2 -c` on `Darwin-arm64`, `Linux-x86_64`, `Linux-aarch64` | Poor (heavy cross-platform CMake) | Native D |
| `THIRD_PARTY_NOTICES.md` impact | Add pinned `nanoarrow` + `flatcc` entries | Large transitive notice tree | None |

`nanoarrow` is by far the cleanest C library option if native Arrow IPC is ever
adopted: its bundled C amalgamation avoids CMake and C++ ABI friction, and its
Apache-2.0 license (including `flatcc`) is compatible with Scrubbed's MIT
license once recorded in `THIRD_PARTY_NOTICES.md`.

---

## 2. Allocator and Bounded-Callback Semantics

Scrubbed's columnar boundary treats every input file as untrusted and enforces
strict memory and byte budgets before decoding. `nanoarrow` provides two hooks
that map well onto that model, alongside several invariants Scrubbed must still
enforce itself:

1. **Custom bounded allocator (`ArrowBufferAllocator`)**:
   - Every buffer allocation in `nanoarrow` goes through a caller-supplied
     `reallocate`/`free` callback with opaque `private_data`.
   - Scrubbed can track live allocated bytes per stream/batch and return `NULL`
     (`ENOMEM`) before any single buffer or cumulative stream crosses
     `maxGroupBytes` / `maxFileBytes`.
2. **Pull-based bounded input stream (`ArrowIpcInputStream`)**:
   - `ArrowIpcInputStream` reads incrementally via a caller-supplied `read`
     callback (`ArrowErrorCode (*read)(..., uint8_t* buf, int64_t size_bytes, int64_t* size_read_out, ...)`),
     so Scrubbed does not need to `mmap` an entire untrusted IPC stream.
3. **Header-before-body inspection (`ArrowIpcDecoder`)**:
   - `ArrowIpcDecoderDecodeHeader` parses the FlatBuffers `Message` metadata
     before reading the record-batch body, exposing `metadata_size`,
     `body_size`, and message type (`SCHEMA`, `RECORD_BATCH`, `DICTIONARY_BATCH`).
   - Scrubbed can reject oversized headers, oversized bodies, dictionary
     batches, compressed bodies, or unexpected message types before allocating
     any body buffer.
4. **Invariants `nanoarrow` does NOT enforce for Scrubbed**:
   - **Schema policy**: `nanoarrow` accepts arbitrary nested, dictionary-encoded,
     or extension Arrow schemas. Scrubbed must explicitly verify the exact flat
     ordered schema (`int32`, `int64`, `bool`, `utf8`, `binary`,
     `timestamp[us, tz=UTC]`) and reject unknown fields, custom metadata, or
     implicit casts.
   - **UTF-8 and offset hygiene**: `nanoarrow` checks FlatBuffers framing and
     buffer length bounds, but Scrubbed must still validate UTF-8 on every
     non-null `utf8` cell, check 32-bit offset monotonicity (`offsets[i] <= offsets[i+1]`),
     and enforce per-cell (`maxCellBytes`) and per-root (`maxRootProjectionBytes`)
     caps.
   - **Writer maturity**: `nanoarrow`'s IPC reader is mature; its IPC writer
     (`ArrowIpcWriter`) is newer and narrower. For uncompressed flat batches it
     is sufficient, but any codec support (LZ4/ZSTD) adds extra integration and
     would still be excluded from v1.
   - **D FFI / DIP1000 lifetime safety**: `ArrowSchema` and `ArrowArray` carry
     C function-pointer `release` callbacks. Wrapping them safely under
     `-preview=dip1000` requires `@trusted` RAII structs with explicit `scope(exit)`
     release and `@nogc nothrow extern(C)` allocator/stream callbacks.

---

## 3. Arrow IPC Framing vs. Native Parquet (`parquet-d`)

| Dimension | Native Parquet (`parquet-d`) | Native Arrow IPC (`nanoarrow`) |
|---|---|---|
| Primary use case | Immutable compressed storage snapshots, lake/object-store interchange | Transient zero-copy/low-overhead batch exchange between processes |
| On-disk size (HTML/Markdown) | Compact (ZSTD ~2–25× smaller than raw) | Uncompressed (roughly raw buffer size + alignment padding) |
| Ecosystem interoperability | Direct native read by PyArrow, DuckDB, Spark, ClickHouse | PyArrow, DuckDB (via Arrow), Polars, DataFusion |
| Streaming write RSS (100k rows) | **5.1–9.0 MiB** (with 128 KiB bounded write buffer) | Bounded by single record batch (~1–4 MiB) |
| Streaming write latency vs buffered | **0.91–1.05×** buffered (parity/faster) | Faster when skipping ZSTD compression |
| Atomic verified file publication | Full file written to `O_CREAT\|O_EXCL` temp, `fsync`, full verify, `link` | Same requirement for local files; stdout/pipe streaming cannot be atomic |
| Security / parser attack surface | Existing `parquet-d` + `thrift_compact` + `zstd` | Adds `flatcc` FlatBuffers parser + IPC framing + C ABI lifecycle |

Key observation: Scrubbed's current columnar contract requires **atomic verified
no-replace publication** on local files (write private temp → `fsync` → full
independent verify → `link`). Under that contract, a producer cannot stream
unverified batches directly to a downstream consumer over stdout/pipes without
first designing a two-phase consumer commit/abort protocol. Consequently, Arrow
IPC's primary advantage (low first-batch streaming latency) cannot be realized
under the current local-file publication model.

---

## 4. Exact Integration Seam (If Adopted Later)

If a future milestone justifies native Arrow IPC, it should be wired strictly
behind the existing `effects` boundary without touching `domain`, `stages`,
`composition`, or the licensed v1 Parquet schemas:

1. **Isolated subpackage (`arrow-ipc-d/`)**:
   - Mirror `parquet-d/` as an independent local DUB package wrapping pinned
     amalgamated `nanoarrow` + `flatcc`, with its own unit tests and external
     PyArrow reciprocal test suite.
2. **Typed batch seam (`effects.columnar_batch_io`)**:
   - Extract a minimal internal row-source / row-sink seam shared by
     `effects.columnar_transport` and `effects.columnar_source_metadata`:
     - Reader callback: `scanRows(path, schema, rowLimit, consume)`
     - Writer sink: `addRow(row)` / `finishStream()`
   - Keep `admittedMetadata`, `validateSourceMetadataRow`, per-root budgets,
     and canonical cross-format semantic SHA-256 identical across Parquet and
     Arrow IPC.
3. **Strict v1 IPC profile**:
   - Little-endian uncompressed IPC stream/file only; no dictionaries, no
     nesting, no IPC body compression, no extension/custom metadata.
   - Same exact ordered columns and `timestamp[us, tz=UTC]` requirement.
   - Separate opt-in CLI flag/subcommand; never silently change default
     `columnar-export` / `columnar-verify` Parquet behavior.

---

## 5. Recommendation (Go / No-Go)

**NO-GO for v1.4.0.**

1. **No bottleneck left in `parquet-d` streaming**: With the 128 KiB bounded
   write buffer, zero-copy non-nullable chunk emit, and reusable `ColumnBuffer`
   in `parquet-d/source/parquet/writer.d`, streaming Parquet writes now match or
   beat buffered writes (`0.91–1.05×` elapsed ratio on 100k rows) at `5.1–9.0 MiB`
   peak RSS while remaining 100% byte-identical.
2. **Atomic publication mismatch**: Local verified temp-file publication
   eliminates Arrow IPC's incremental first-batch advantage unless a separate
   streaming consumer commit protocol is designed.
3. **Unjustified C FFI surface today**: Vendoring ~20k LOC of C (`nanoarrow` +
   `flatcc`) adds notice, build, and FlatBuffers security-boundary maintenance
   with no active downstream consumer demanding native IPC.
4. **Clear revisit trigger**: Flip to **GO** only when a concrete downstream
   consumer (e.g., local DuckDB/DataFusion/PyArrow worker) needs sub-10ms
   first-batch streaming with an explicit commit/abort protocol and profiling
   proves Parquet encode/decode accounts for >25% of end-to-end wall time. At
   that point, amalgamated Apache `nanoarrow` with a bounded
   `ArrowBufferAllocator` and `ArrowIpcInputStream` is the recommended
   implementation path.
