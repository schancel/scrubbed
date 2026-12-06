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
- `licensed-ownership-generalized:v1`: a separate explicit experimental
  profile retaining the all9 options exactly and adding eight reviewed
  options: corroborated alternate markup, generalized UI controls,
  conventional discussion, owned metadata reconciliation, scoped header row
  support, equivalent editorial ties, complete native lists, and native
  source lazy images. The ordinary profile's identifier and compiled options
  do not change. The generalized profile uses the same article-only data
  permission, child identity, source metadata semantics and native signature
  stage; even positively recovered reader forums and compatibility fallback
  prose/lists remain withheld. Changed primary Markdown receives its own exact
  native signature. No extension/unknown source fields are automatically
  admitted by new extraction stages.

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
rewritten. Unknown wire fields or unsupported region authority are rejected. The generalized
profile alone can admit the native `lazyImageReferences` extension on an
explicitly approved article source-region. Its fixed shape, source ordinals
and corresponding retained figure/image references, width, inert bounded
empty SVG placeholder and canonical rendered image destination are checked;
ordinary links, escaped literals, code and bare URL substring do not
authorize a witness. Old profiles reject the additional key. This validates
the scalar and retained-primary consistency of a pinned producer's evidence,
not independent reachability of the original source tree. Source-region
permission and independent license/rights review remain required.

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

## Root CLI integration

The same native effects adapter is integrated into the root executable as two
explicit experimental commands. This does not change the existing default
pipeline, generic filters, JSONL, or V3/V4 composition contracts. DUB builds
the independent local parquet-d package as a dependency.

```sh
./scrubbed columnar-export --input approved-input.parquet --output events.parquet \
  --profile licensed-main-content-markdown:v1 \
  --producer-commit "$APPROVED_COMMIT" --approval-id "$APPROVAL_ID"
./scrubbed columnar-verify --input events.parquet \
  --profile licensed-main-content-markdown:v1 \
  --producer-commit "$APPROVED_COMMIT" --approval-id "$APPROVAL_ID" \
  --producer-executable-sha256 "$APPROVED_BINARY_SHA256"
```

Operator-verified pins and approval are mandatory. Optional `--source-authors`
and `--source-region` explicitly enable the respective metadata categories and
must match on export and verify. Unknown and duplicate flags fail without
routing to generic error journals or repeating private path arguments. Neither
command accepts arbitrary filters or a generic job; use the profiles described
above. Neither command reads Arrow IPC directly.

## Reproduction

Root CLI plus independent native standalone reference (macOS arm64):


```sh
(cd parquet-d && dub test --compiler=ldc2)
dub build --compiler=ldc2 --build=release
# Optionally build the thin standalone experiment wrapper, then:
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
  ./scrubbed /tmp/columnar-reference "$(git rev-parse HEAD)" --root-cli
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

## Root CLI evidence

Runtime/test candidate: `12afa2f0639bc61cb6c7ad1cb98470f3c150982c`.
Tested macOS arm64 native release executable SHA-256:
`ba0915df5acd183b69a49116fa51666cdc18e652b3e01bc54bb1c63582599cc8`.
Four independent V3 native reference comparisons, 16 reciprocal Parquet
files, four external Arrow IPC stream conversions, four DuckDB checks and
27 negative/collision/strict-flag cases passed. Additional negatives verify
that the wrong generic journal option cannot route into another command and
a retained event cannot be missing its native signature. New command help
is independently checked. See [root CLI evidence](../experiments/columnar/evidence/root-interop.json).

The actual root CLI benchmark includes the native HTML extractor, native
signature, Parquet writer, output fsync and full native verification (authored
repeated editorial-only fixture, Snappy input). Measured wall time and maximum
RSS on macOS arm64:

| Roots | Time s | Roots/s | Peak RSS MiB | Output bytes | Groups |
|---:|---:|---:|---:|---:|---:|
| 256 | 0.192 | 1,334 | 27.28 | 24,468 | 1 |
| 2048 | 1.177 | 1,740 | 35.66 | 163,729 | 3 |

These are authored repeated-input throughput observations, not corpus quality
or extrapolated production latency claims. Reproduce using
`experiments/columnar/benchmark_pipeline.py ./scrubbed "$(git rev-parse HEAD)" --root-cli`.
See [raw resource totals](../experiments/columnar/evidence/root-pipeline-resource.json).
The package's standalone eight native module tests and root module-layer
checker both pass. No native Arrow IPC support, release or deployment claimed.

Local root release-unittest exact candidate: initial run passed 111/112
modules and hit the unchanged macOS PDF timeout test's "grandchild never
started" assertion at pdf_execve.d:449 under concurrent build load. The
same compiled test executable was rerun without source or test changes:
112/112 modules passed. No change to that unrelated test was made.

### Native Arrow IPC follow-up contract

Parquet serves immutable compressed lake/object-store snapshots efficiently.
Arrow IPC's principal distinct benefit is low-overhead exchange of typed
record batches to a downstream analytics process with bounded buffering,
rather than creating and decoding a second Parquet file merely for transient
exchange. Arrow C Data/C Stream is a same-process ABI, not itself serialization.
The [Arrow IPC format](https://arrow.apache.org/docs/format/Columnar.html#serialization-and-interprocess-communication-ipc)
uses schema and record-batch FlatBuffers messages plus validity, offset and
value buffers; accepting arbitrary Arrow schema is not interchangeable with
the fixed policy-defined event schema.

One viable implementation to evaluate is the Apache
[nanoarrow IPC extension](https://arrow.apache.org/nanoarrow/0.8.0/reference/ipc.html)
rather than a hand-built FlatBuffers parser or full Arrow C++ runtime.
Evaluate an isolated pinned C IPC library, license/build/platform footprint,
allocator semantics and explicit bounded input callbacks before any dependency
is adopted. Refactor only the typed batch source/sink seam after demonstrating
the existing native Parquet path is byte-identical. Initially accept only
the same ordered flat capture and event fields, little-endian primitive
int32/int64/bool/UTF8/binary and exact UTC microsecond timestamps; no dictionary,
compression, nesting, arbitrary extension/custom metadata or implicit cast.
Cap message metadata, body size, record count, individual values, cumulative
stream bytes and every decoded buffer before allocating; validate offset
monotonicity, lengths, validity bits and EOS. Reuse the same per-root admission,
canonical typed digest, producer/approval pins and permission fields.
Local file exports retain the same atomic verified no-replace publication;
stdout/remote streaming cannot share that guarantee and is out of scope
until an explicit consumer commit protocol and abort semantics are designed.
Prove reciprocal native↔PyArrow IPC streams, same admitted payload and digest
as native↔Parquet, independent invalid-schema/null/offset/truncation and
over-budget cases, deterministic replay, and no leakage of reader or alternate
payload. Compare wall throughput, first batch latency, RSS, bytes on disk
and real cross-runtime/dependency overhead against the existing Parquet path.
Only add the separate native IPC route if the evidence supports a useful
measured capability. This is a design recommendation, not implemented support.

### Generalized ownership profile evidence

Exact authored native runtime candidate `ab8e035a2d0b2043c34fb88073a7214e137f6cae`
on macOS arm64: seven native independent reference comparisons, 28 external
reciprocal Parquet repacks, seven actual external Arrow IPC streams, seven
DuckDB checks, 42 rejection cases, and four old-profile typed exact parity
checks against the earlier executable (all columns identical excluding the
deliberately different executable digest). Three new-profile permission cases
each retained six article children with exact native content/signature and
withheld four restricted terminal events. The native comparator proved the
conventional forum graph, the existing discussion and alternate evidence,
and both unclassified fallback recoveries were present internally but not
exported. A recovered source-author reference was admitted only with author
permission; the lazy image witness and original complete table grid were
byte-exact native region evidence only with region permission. Five damaged
lazy witnesses and injected unapproved region author were rejected. See
[aggregate proof](../experiments/columnar/evidence/generalized-profile-interop.json).
This is an authored-only interoperability and policy proof, not corpus quality
evidence. No release or native Arrow IPC capability is implied.

## Intentional schema boundary and next typed transport contract

The native standard metadata domain currently has exactly four keys (title,
author, date, URL), all represented here with explicit value/state/source
columns. Source reconciliation can also yield source language, publisher,
site name, modification date, source identity and richer conflict evidence
outside that standard-key domain. They are **not** implicitly admitted by
either licensed schema-v1 profile. Nor is the licensed transport a full
private article/reaction/alternate archive. The generalized profile preserves
the exact permitted source-region section (including corroborated lazy
image evidence) but still withholds unclassified editorial candidates and
all reader/alternate payload; an extraction success is not a licensing
decision.

A future explicit internal source-metadata relation should use a versioned
producer/profile/capture/child key and typed nullable per-field values with
separate present/absent/withheld/ambiguous state and source-stage provenance.
Keep source publication and modification literals separate from the typed
UTC observation timestamp; do not cast ambiguous source literals to UTC.
Define permitted fields individually, test equivalence to exact native
evidence and reject unknown schema/roles. Any private full-event relation
requires separate custody/retention/deletion authorization; it must not be
consumed by the licensed exporter by default. This is distinct from
FairGazette's existing k-anonymous rollup product and from Arrow IPC support.
