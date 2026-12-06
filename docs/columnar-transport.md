# Columnar extraction transport v1 (opt-in experiment)

## Scope

Release v1.2.0 did not wire Parquet or Arrow into the root CLI. The standalone
parquet-d package already provided real flat Parquet reading, writing and
row groups; its original writer retained *all serialized output* in memory.
Issue [#41](https://github.com/schancel/scrubbed/issues/41) explicitly closed
the JSONL-only proof and deferred Parquet/Arrow. No compatible nested schema or
native Arrow IPC implementation existed. This experiment does not reinterpret
the independent FairGazette k-anonymous data export or enable its production
pipeline. Existing JSONL/V3/V4 behavior and wire formats are independent.

An actual native adapter reads a strict flat Parquet capture schema, executes
existing compiled V3 stages, projects permitted terminal events, writes true
streamed Parquet, and independently decodes and verifies the complete result
before atomically linking it to its output path. It does not intercept generic
`run`, invent a nested object schema, pass arbitrary columns through, or use
Python in the Scrubbed execution path.

## Schema and approval

Both schemas are exactly version 1; unknown columns, wrong type/nullability,
unknown version or profile, noncanonical source locator, duplicate/out-of-order
capture IDs and incomplete terminal child groups fail closed. Input requires
the following ordered columns:

| Column | Required logical type | Meaning |
|---|---|---|
| schema_version | int32 | exactly 1 |
| capture_id | UTF8 | unique strictly increasing opaque capture-operation ID |
| dataset_namespace, source_key, record_key | UTF8 | approved canonical SourceLocator strings; 1024 bytes each |
| observed_at | timestamp[us, UTC] | exact signed microseconds since epoch; independent observation time |
| input | nullable binary | exact source bytes; null means no input, empty is present and runs the stage |

No other input fields are exported by implication. The output schema, exact
column order and typed nullability are in native `eventSchema()` and pinned
PyArrow reference `EVENTS` schema. Every row repeats immutable producer
commit/executable digest, fixed policy/profile, actual compiled job identity,
operator license-decision ID, explicit source-author and region permissions,
source/capture identity and observation time. Direct root and immediate child
identity are verified against Scrubbed's canonical source-ID and stage-instance
derivation; the grouped event count/ordinal is verified across row groups.
A null source, a quarantined input, restricted source event and a successfully
retained content value are explicitly distinct. The output is an event stream,
not a claim that every event is a new article or every capture is representative.

Profiles:

- `licensed-main-content-markdown:v1`: actual fused source annotation and
  main-content Markdown with opt-in join-control preservation, then native
  similarity signature. The source must have been independently reviewed
  as licensed **editorial-only** input. This profile is not a comment/PII
  sanitizer. It exports the exact successful selected bytes.
- `licensed-ownership-all9:v1`: actual explicit ownership split with source
  annotation, owned editorial, separate region/alternate/graph evidence,
  all nine generalized options and opt-in join-control preservation, then
  native similarity signature. Only source-owned `article` children may
  export content. Unclassified fallback, reader discussion, forum, unknown
  and failed events retain structural event identity/status but no content,
  size/hash, raw reason, author or evidence.

The licensed projection is **not** a lossless dump of all private events.
It preserves exact admitted primary content bytes, explicit source title,
publication date and canonical URL with source-stage provenance, independently
approved source-author metadata when flagged, native byte-shingle MinHash
binary section, and separately approved native article-region section bytes.
Body byte-length and SHA-256 are typed, computed and checked. The publication
date remains its exact source-provided literal string, not guessed UTC
event time. Source region, title/author/date/URL and signature each have a
required state column: present (including a genuinely empty value), absent,
or withheld; their nullable payload and provenance are consistent with that
state. A region containing source-local author evidence is withheld in full
if source-author export is not approved. No region or metadata is silently
rewritten. Unknown wire fields or unsupported region authority are rejected.
Reconstruction returns a DocumentMetadata with only admitted original
standard fields and approved structured sections; all other extensions,
metadata sidecars, raw alternate payload, discussion graph, individual
reader names/IDs/quotes, and unknown private content are denied. Even an
approved source must undergo independent privacy/rights review beforehand:
the native extractor and article-region shape checks do not establish facts,
lawful rights, PII redaction or source-tree reachability on their own.

## Bounds and deterministic replay

File ≤512 MiB, footer ≤8 MiB, groups ≤2048, rows/group ≤2048, group advertised
uncompressed column total ≤12 MiB; actual page-header uncompressed sums are
also checked against each column's cap and footer total before decoding. This
bounds row-group work even if valid highly compressed values exist. Decoded
DOM source ≤1 MiB, cells ≤2 MiB, children/root ≤16, output projection/root
≤8 MiB; row counts and total output bytes are capped. The native writer now
has a real File sink and row/byte/group thresholds; no retained serialized
file bytes. Row-group metadata and decoder object overhead still take bounded
space; whole-file mmap address space is not the same as physical RSS.

Each root is validated before appending its first event. The local exporter
writes a mode-0600 private temporary with exclusive creation, closes/syncs it
and verifies the complete file, then links without replacing an existing
destination. Late malformed input, exceptional pipeline failure, budget
exhaustion or output collision never publishes a partial destination. A failed
sink is terminal; discard the temporary. The whole-file replay key is the
approved immutable source file/order, producer/profile/permission, and capture
IDs. Same input and executable yield byte-identical output; verification also
returns a schema-versioned semantic SHA-256 over all ordered typed cells,
independent of Parquet codec/row-group packing. Require its expected value
from a trusted manifest when accepting an external repack. The digest of
logical cells is not an authentication of arbitrary Parquet footer/user
metadata or hidden raw file bytes. No guarantee of multi-file transactions,
directory fsync/power-loss durability, concurrent malicious local-path
mutation, distributed journal, permission CAS or remote deletion is claimed.
Operate only in trusted local directories with immutable admitted input paths.

## Native versus Arrow

Parquet is the storage format; Arrow record batches/IPC streams are distinct.
The package's new binary column emits unannotated BYTE_ARRAY, timestamp emits
both TIMESTAMP(isAdjustedToUTC=true, MICROS) and legacy TIMESTAMP_MICROS.
The native reader verifies explicit UTC micros (not plain int64 or local time).
See Apache [Parquet logical types](https://github.com/apache/parquet-format/blob/master/LogicalTypes.md)
and [Thrift schema](https://github.com/apache/parquet-format/blob/master/src/main/thrift/parquet.thrift).
No nested/repeated Arrow/Parquet columns have been introduced: native opaque
source evidence is binary, not coerced JSON string. Independent PyArrow reads
the precise schema, writes it reciprocally with multiple codecs/page versions,
and transports actual record batches through an external Arrow IPC stream.
Native Arrow IPC decoding/encoding, Arrow C Data ABI, streaming untrusted IPC
budgets and nested normalized child relations remain separately scoped; do
not market the external interoperability proof as a native IPC adapter.

## Reproduction

Standalone prototype (from repository root; macOS arm64):

```sh
(cd parquet-d && dub test --compiler=ldc2)
# Build the root Lexbor once (e.g. by dub build), then:
ldc2 -O2 -preview=dip1000 -i -I. -Isource -Iparquet-d/source -Iparquet-d/third_party \
  -of=/tmp/columnar experiments/columnar/columnar_tool.d \
  .dub/lexbor/liblexbor_static.a parquet-d/.dub/thrift/libthrift_compact.a \
  parquet-d/.dub/zstd/libzstd_compress.a parquet-d/.dub/zstd/libzstd_decompress.a
ldc2 -O2 -preview=dip1000 -i -I. -Isource -Iparquet-d/source -Iparquet-d/third_party \
  -of=/tmp/columnar-reference experiments/columnar/native_roundtrip_check.d \
  .dub/lexbor/liblexbor_static.a parquet-d/.dub/thrift/libthrift_compact.a \
  parquet-d/.dub/zstd/libzstd_compress.a parquet-d/.dub/zstd/libzstd_decompress.a
uv venv /tmp/columnar-python
uv pip install --python /tmp/columnar-python/bin/python pyarrow==25.0.1 duckdb==1.5.6
/tmp/columnar-python/bin/python experiments/columnar/verify_interop.py \
  /tmp/columnar /tmp/columnar-reference "$(git rev-parse HEAD)"
```

All data in the tests and performance probe is authored, synthetic; no
private corpus, live ingestion, publisher license claim or release.

## Initial evidence (standalone native prototype)

Four profile/permission combinations pass independent actual V3 output versus
native restored content, standard fields and opaque section byte/provenance
equality: ownership three article events and one withheld discussion, real
native restricted alternate payload and reader graph proved present but not
exported, three source regions/signatures exact with permissions; root profile
two selected, no reader records. Null input, present-empty and malformed input
are separate. PyArrow 25.0.1 and DuckDB 1.5.6 read all nullable binary and UTC
timestamp values; 16 reciprocal PyArrow repacks (SNAPPY, ZSTD, GZIP,
uncompressed, v1/v2 pages, changed groups), four Arrow IPC stream conversions
and 25 malformed/collision/late-failure rejections passed. An identical
source run produced byte-identical Parquet, and altered event/content/pin
replay was refused. Existing parquet-d 8 native modules and eight legacy
writer-external fixtures passed. See [aggregate interop evidence](../experiments/columnar/evidence/standalone-interop.json).

The independent native package stream probe writes deterministic authored
32 KiB opaque cells and a typed ordinal, forcing 1 MiB row groups. Ordinary
and streamed outputs were byte-identical at both sizes, checked with cmp
and SHA-256; max RSS from /usr/bin/time -l on macOS arm64:

| Rows | File bytes | Groups | Stream RSS MiB | Old full memory RSS MiB |
|---:|---:|---:|---:|---:|
| 1024 | 33,571,168 | 32 | 6.56 | 84.61 |
| 4096 | 134,284,545 | 128 | 13.61 | 334.78 |

RSS is not strictly constant (bounded group metadata and allocator behavior)
but streaming avoids full serialized-file retention. Actual input/reader
and full pipeline additional resource evidence is measured separately. This
result does not justify a speculative allocator rewrite. See
[stream aggregate](../experiments/columnar/evidence/package-stream.json).
