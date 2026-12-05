# Ownership-first shared document analysis experiment (lane A)

## Contract and disposition

Tier 3: ownership/lifetime and stage authority. Exact reference
`c8be4df03e4064805eea87a62df5916d1b2da1fd`. Retained source
`c04354518747975fe6494baf86c6d5fd2a042727`. Strong requested,
inherited model used.

The prior actual source metadata → discussion extractor parses the identical
input twice. This is an architectural duplication, not a need to change the
metadata authority or the selection policy. Reuse existing bounded
`HtmlOutcome` + `SemanticAnalysis` and source ordinals in
`HtmlDocumentAnalysis`; expose const views for callers while they own the
context. Extract a package-local `annotateHtmlMetadataFromTree` seam
from the existing stage, preserving selected-field and source-stage
provenance and input content exactly. In particular, metadata must see the
**original source tree**, not a projected editorial tree. Do not cache a
borrowed/native parser handle in stage payloads. No default switch,
format change, allocator change, or new metadata heuristics.

The coordinator owns the explicit fused V3 stage registration and
integration. Lane A source change is independently testable; no changes
to existing stage options, admission decisions or registered behavior.
The old metadata stage invokes the same helper after its existing parse.
An opt-in fused consumer must check raw size *before* copying, use one
source parse for both metadata and semantic facts, and separately honor
`SemanticAnalysis.valid`; a successful HTML parse does not manufacture
valid structural analysis.

## Native isolated reuse evidence

Two measured operations on identical historical **development-only**
inputs: (a) source parse + metadata helper, then second source parse +
semantic facts, and (b) source parse + shared semantic facts + same metadata
helper. Both perform the existing raw-limit check before copying. Compare
full metadata v2 bytes (including producer provenance), individual
semantic node facts, page vector, parsed/invalid state and HTML failure
record exactly after each paired timed attempt.

The deterministic size stratified cohort contains 60 distinct SHA-verified
inputs (24 under 64KiB, 24 up to 1MiB, 12 raw-limit guards); six alternating
paired rotations; 360 attempts/path, 288 parsed each. All pairs exact
parity. No validation/final records exposed. Aggregate input digest
`e384db638c69f19f24fb6655449e11f271606082b5fee82f41253b2610883e05`.

| Same-input measurement | Separate | Shared |
|---|---:|---:|
| Ordinary p50 | 1.440 ms | 0.747 ms |
| Ordinary p95 | 9.324 ms | 5.076 ms |
| Ordinary D GC allocation bytes / 360 attempts | 416,955,040 | 224,310,688 |
| Instrumented native parse entries | 576 | 288 |
| Instrumented p50 | 1.289 ms | 0.728 ms |
| Instrumented p95 | 7.383 ms | 4.161 ms |
| Instrumented D GC allocation bytes / 360 attempts | 418,040,480 | 224,888,224 |

The native parse-entry counter is the existing TLS C interposition from
the parallel performance probe. Ordinary output's parse counter field is
zero because instrumentation is absent, **not** evidence no native parses
occurred. Timings are same-input paired, single-worker on a contended host;
do not conflate with executor/render end-to-end results. No allocator or
RSS claims derived from the isolated timing. Lane G separately evaluates
actual registered V3 pipeline and terminal outcomes, RSS, throughput,
native allocator bytes/calls, cancellation/replay and multiworker behavior.

Reproduction from this branch with the existing private development
manifest:

```sh
ldc2 -O2 -preview=dip1000 -Isource -I. -i -of=/tmp/shared-analysis-ordinary \
  experiments/html_semantic/arch_shared_analysis_probe.d /path/to/liblexbor_static.a
python3 experiments/html_semantic/run_arch_shared_analysis.py \
  /private/development-manifest.json /tmp/shared-analysis-ordinary --repeat 6
# Counted variant, Darwin symbol prefix; Linux uses no leading underscore.
llvm-objcopy --redefine-sym _lxb_html_document_parse=_scrubd_bench_lexbor_document_parse \
  /path/to/liblexbor_static.a /tmp/shared-analysis-counted.a
ldc2 -O2 -preview=dip1000 -Isource -I. -i -d-version=ParallelParseCount \
  -of=/tmp/shared-analysis-counted experiments/html_semantic/arch_shared_analysis_probe.d \
  /tmp/shared-analysis-counted.a
python3 experiments/html_semantic/run_arch_shared_analysis.py \
  /private/development-manifest.json /tmp/shared-analysis-counted --repeat 6
```

The probe refuses non-development manifests; selects per-domain per-size
bucket, verifies each source hash and deduplicates input hash. Only
aggregates are emitted. Source path and error messages withheld.
Evidence:
`experiments/html_semantic/evidence/arch-shared-analysis-ordinary.json`
and `arch-shared-analysis-counted.json`. Exact binary, manifest, and
aggregate input hashes included in both rows.

## Compact facts, ownership, and limits

The existing `SemanticNodeFacts` is already a contiguous **48 byte**
record on this arm64 build, bounded to 65,536 records (3,145,728 bytes
maximum facts array), alongside the existing bounded flat source tree.
No duplicate topology arrays required: source `parentIndex` and fact
`subtreeEnd` provide parent and exclusive subtree boundary; first-child
is i+1 if parent matches i, next-sibling is subtreeEnd if parent matches.
The 48-float page vector remains unchanged and available to experimental
consumers. Structural flags, article/discussion markers, visible/link
text byte counts, paragraph counts and sibling density remain
observations, not ownership authority. Existing parse tree bounds and
semantic validation remain unchanged; parsed strings/attributes are
D-owned, never Lexbor or source-buffer views.

A more aggressive shared metadata authority traversal is **not** selected
for this scoped experiment. Metadata's actor-permission-specific foreign
scope, head/script provenance and explicit author/date/URL checks differ
from semantic markers; replacing them with a generic classification flag
would change authority. To avoid that, reuse the same parse, while the
authority-specific passes remain separate. A future independently
measured exact-context index would require a dedicated metadata contract
and comparison of both actor modes, not a naive visibility/classification
shortcut. The previously tested alternative facts-only implementation
(#665) did not justify added duplicated logic, and this experiment does
not reintroduce it. The demonstrated parse-boundary improvement plus
the existing compact facts establishes a bounded next architecture step,
not license for a broader allocator/metadata rewrite.

## Gates and rollback

28 focused native modules pass with
`ldc2 -O2 -unittest -main -preview=dip1000 -Isource -i` on
`html_document_analysis.d` and `html_metadata_annotate_stage.d`
including all four source-context/source-identity option combinations
against the actual compiled standalone annotation stage, exact wire
provenance and prior extension preservation. An authored source backing
overwrite verifies parsed tree/facts and metadata survive source byte
reuse. Invalid oversized input preserves rawLimit and analysis is not
accessible on failure. Existing standalone parser and annotation tests
remain included.

The coordinator's integration tests and independent review are the
authority for acceptance of the fused registered stage. If those gates
fail, do not adopt. Reversal consists of dropping the opt-in fused
registration and this source helper/wrapper; no durable data migration
or public default needs rollback. No release, merge or deployment.
