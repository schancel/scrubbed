# Post-release runtime and columnar performance lane

Reference is the **actual shipped v1.2.0** source
`6ee56064ec72394d6288608ffb031edc62208dee`, not the preceding draft
experimental commit. The release is public/non-prerelease; tag, BUILDINFO,
signed manifest, macOS arm64 archive and unpacked binary verified
independently on this host. GitHub's attestation verification returned
one valid result each for the manifest and selected platform archive;
both authenticated seven release subjects and exact tagged source SHA.
Six manifest checksum entries, downloaded archive and BUILDINFO
checksums, all internal archive checksums and binary version match.
Published shared-parser CLI smoke passes 8 successful and 4 expected
selector-quarantine checks; published ownership mask511 actual CLI
passes split, option and replay/collision/terminal/JSONL/V4 contracts.
Evidence `experiments/html_semantic/evidence/post-release-v120-verification.json`
pins hashes and workflow run. This is independent verification of one
host platform; the prior release process already verified every platform.

No sealed validation/final source is admitted to performance tooling.
Previously approved development captures remain valid historical
measurement inputs, and fresh resource cohorts require explicit new
dev custody admission. Default output and compatibility must remain
exact; candidate research stays opt-in. This lane owns benchmark and
test tools only, not product selectors or columnar implementation.

## Baseline actual released stages

Extend the existing actual V3 executor ordinary/allocation-counted probe
with the released one-to-one shared parser options, including native
plain-text and Markdown, explicit rendering and automatic (BOM-aware,
strict) charset mode. No simulated pipeline. Automatic mode does not
mean arbitrary legacy charset guessing: it omits the stage charset key
and exercises the release's actual strict decoder. Compare equivalent
sequential metadata and shared-stage profiles, distinguish successful
emitted metadata/content identity from the intentional atomic
failed-payload metadata difference. Ownership profiles remain explicit
comparison references with their previously versioned mask and options.

Baseline measurement pending.

## Released historical-development baseline

The immutable v1.2.0 runtime was compiled with normal and counted native
Lexbor instrumentation. Only the 46 previously approved development pages
were used, never any prior holdout or new validation/final. Ten balanced
rotations with one and four workers for ten main modes; four rotations
for four ownership modes; 53,360 timed native attempts total. All 28
worker-mode output digests match counted and ordinary runs. In each
46-page cycle, 42 records emitted, three quarantined before parse, and one
quarantined after parse. Counted parse calls per attempt fell from 1.8696
(sequential) to 0.9348 (fused); emitted content and metadata values matched
exactly, while intentional failure-payload differences remain visible.
These measurements are local shared-workstation observations under load,
not standalone process/CLI latency or a new held-out quality estimate.

| Actual released main mode, 1 worker | p50 ms | p95 ms | RSS MiB | Docs/s incl. verifier |
|---|---:|---:|---:|---:|
| Raw plain | 1.80 | 3.32 | 26.58 | 564 |
| Metadata + sequential plain | 3.65 | 6.32 | 54.31 | 300 |
| Fused plain | 1.99 | 3.42 | 29.61 | 524 |
| Raw Markdown | 1.82 | 3.73 | 27.28 | 527 |
| Metadata + sequential Markdown | 3.67 | 6.29 | 53.92 | 286 |
| Fused Markdown | 2.02 | 3.78 | 34.59 | 482 |
| Sequential explicit renderer | 3.65 | 6.43 | 53.81 | 290 |
| Fused explicit renderer | 1.99 | 3.77 | 34.45 | 493 |
| Sequential auto charset | 3.76 | 6.38 | 53.84 | 287 |
| Fused auto charset | 2.10 | 3.83 | 34.58 | 487 |
| Ownership default | 2.48 | 4.67 | 50.52 | 398 |
| Ownership fused | 2.50 | 5.44 | 52.70 | 361 |
| Ownership mask511 | 4.18 | 12.98 | 53.06 | 176 |
| Ownership mask511 source | 3.81 | 9.90 | 50.60 | 216 |

Complete worker metrics, paired ratios, exact cohort/artifact hashes and
parse counts: `experiments/html_semantic/evidence/post-release-v120-historical-baseline.json`.

## Released native Parquet flat-package scaling

This is the standalone existing `parquet-d` package, **not** a released
root CLI adapter. The authored synthetic seven-column (ordinal, content,
nullable title, word count, nullable score/retained, SHA-256 fingerprint)
fixture checks every value in both directions against PyArrow 25.0.1 and
DuckDB 1.5.6. Cases use null/empty/Unicode distinctions and deterministic
repeated or hash-derived high-entropy content. Three independent process
runs for each of nine cases (2k, 20k, 100k rows at 1024 content bytes,
1MiB native row-group target, repeat/zstd, entropy/zstd, entropy/uncompressed).
All 162 processes verified, with identical writer SHA-256 across repetitions.

| Native writer, synthetic rows | Profile/codec | Peak RSS MiB | Median generation + write s |
|---|---|---:|---:|
| 2k | repeat/zstd | 8.9 | 0.019 |
| 20k | repeat/zstd | 12.8 | 0.115 |
| 100k | repeat/zstd | 18.8 | 0.775 |
| 2k | entropy/zstd | 12.3 | 0.037 |
| 20k | entropy/zstd | 28.8 | 0.284 |
| 100k | entropy/zstd | 113.4 | 1.838 |
| 2k | entropy/uncompressed | 10.6 | 0.025 |
| 20k | entropy/uncompressed | 47.6 | 0.466 |
| 100k | entropy/uncompressed | 213.9 | 1.215 |

The released `ParquetWriter` limits uncompressed row-group buffering but
accumulates the finished file in memory. Entropy and uncompressed growth
show why a file-oriented writer matters. Native reader memory also grows
with touched memory-mapped file pages; no claim of bounded total RSS is
made. PyArrow and DuckDB RSS include interpreter and native library startup;
all read timing includes cell verification and synthetic generation.
These results are not a pure compressor or competing-engine speed claim.
Full per-process resource evidence and synthetic file hashes:
`experiments/html_semantic/evidence/post-release-parquet-flat-baseline.json`.

### Independent streaming candidate package

The same synthetic 162-process interoperability/scale campaign, compiled
from immutable package commit `dfbdf848d9b1da8c81816e681bb80de5d6cb48c9`
and using only the new explicit File constructor and `finishStream`, passes
all cell comparisons. All nine serialized native Parquet SHA-256 values are
identical to the released buffered writer (including three repeat writes
per case). Peak RSS on 100k rows falls from 18.8 to 11.6 MiB (highly
compressible), 113.4 to 11.9 MiB (entropy/zstd) and 213.9 to 9.6 MiB
(entropy/uncompressed). The output files are 4.1, 57.7 and 112.7 decimal MB.
Retained row-group footer metadata still grows with number of groups;
this is not a proof of constant memory for arbitrary inputs. These separate
runs on a shared machine do not support exact latency regression claims.
Raw elapsed times remain recorded and a matched native-writer comparison
will isolate this tradeoff. The PDF/HTML native stage, root adapter and
Arrow IPC are distinct evaluation targets.

Aggregate evidence: `experiments/html_semantic/evidence/post-release-parquet-stream-candidate.json`.

## Provisional four-new-option stage (dc965f1)

Actual normal and counted native comparisons on the first fresh 58 admitted
DEVELOPMENT pages (not validation/holdout): 174,000 timed attempts, complete
balanced label rotation per phase. All unchanged default raw/fused/sequential,
renderer/auto, ownership default and prior mask-zero profile comparisons have
exact complete events, content, metadata and failed-payload hashes for both
one and four workers. The normal and counted events also match exactly.
The four newly added explicit modes are not treated as unchanged profiles.
On this provisional revision versus tag mask511, full mask8191 adds 5--7% GC
bytes per document; observed median p50 paired ratios span 0.78--0.99.
Comparing full to candidate's own mask511, p50 ratios span 0.93--1.16,
peak RSS 1.02--1.24. The explicit sequential/renderer timings include a
shared-machine p95 outlier 1.61 despite exact events; the aggregate is not
interpreted as a production tail latency bound. All options remain opt-in.
Full aggregate artifact/plan and paired observations:
`experiments/html_semantic/evidence/post-release-provisional-dc965f1.json`.

## Exact eight-option native MinHash proof (9c60052)

Fresh admitted DEVELOPMENT only: 70 source HTML captures. Independently
compiled exact released and candidate stages plus the real native
`similarity-signature-annotate` stage. Each mode replayed twice, checks content
length and native signature envelope; private per-source hash rows are held
only transiently by the aggregate comparator. Source inputs have identical
SHA-256, and matching emitted content always has an exactly equal native
MinHash payload. For mask0 and mask511, 70/70 sources have exact emitted event
identity/content/signature and failure cardinality across revisions. The new
mask131071 has 61/70 exact all-event/signature source comparisons and 64
matching-content events with native signature invariance; eight sources
change primary fallback bytes/cardinality and one failure count changes.
Five forum events are newly emitted. The synthetic capture locator cohort has
no strict `article` role (69 prior `other` and two discussion events), so
primary *fallback* and source-owned article are counted separately. Primary
fallback is invariant on 69/69 old profiles and 61/69 full profile; no strict
article-role claim is made from this cohort. Independent authored article
mutation/comment-removal compatibility tests cover strict article cases.
Aggregate: `experiments/html_semantic/evidence/post-release-final-fingerprint-9c60052.json`.

Exact compiled runtime/root CLI functional gates pass for `9c60052`:
38 resource/evaluator tests (zero skipped), seven actual native compatibility
configurations including mask131071 strict source-owned editorial article
comment mutation and comment-free byte/MinHash parity, replay, identity,
borrowed source lifetimes, cancellation and malformed next-input atomicity.
All nine original option positive fixtures pass, in addition to the reviewed
new option native unit fixtures. Eight actual root CLI split configurations
(including full mask131071) verify manifest crash after first child publication
and explicit retry, ordinary collision refusal, terminal/JSONL guards, and
V4 inventory behavior. Shared-parser actual CLI still passes eight positive
and four expected quarantine runs. Ordinary CLI binary SHA-256
`2058bf01bfae5575f86b788005bc2504e00fe2b5df832bbfa8e828418f5fca08`,
distinct ManifestCliHarness digest in the exact aggregate receipt:
`experiments/html_semantic/evidence/post-release-final-native-gates-9c60052.json`.

## Exact eight-option matched stage resources (9c60052)

Five phases, 70 newly admitted DEVELOPMENT pages from six sealed manifests,
ordinary/counted builds, complete balanced rotations, one and four workers.
266,700 actual timed attempts. Baseline is immutable released tag6ee56064;
exact candidate 9c60052, mask131071. **All five phase ordinary/counted
verification gates pass; all 28 unchanged-profile worker comparisons pass
exact complete event/content/metadata/failure/cardinality/byte parity.**
All single-pass profiles use exactly one native Lexbor parse per attempt;
sequential metadata/extraction paths use exactly two, including one
postparse quarantine per cohort. The combined new option profile emits 72
child events (previous full mask emits 71 and quarantines one root).

Shared machine was under compiler/other workload contention during much of
this lengthy run. Absolute p95 fluctuations are large; use the matched
paired ratios, invariant counters and actual event hashes, not these raw
wall observations as production latency estimates. Median paired RSS ratios
for unchanged profiles stay 0.99--1.03 and stage GC bytes ratios 0.99--1.00;
p50 0.78--1.18, p95 0.45--1.93 across the three unchanged-profile phases.

| Opt-in actual path (one worker) | p50 ms | p95 ms (noisy) | RSS MiB | Stage GC MB/doc | Docs/s incl. verifier |
|---|---:|---:|---:|---:|---:|
| Tag mask511 | 6.98 | 128.77 | 50.0 | 4.14 | 33 |
| Candidate mask511 | 6.74 | 137.59 | 49.4 | 4.14 | 31 |
| Candidate mask131071 | 8.79 | 194.40 | 50.8 | 6.49 | 26 |
| Tag source mask511 | 5.44 | 92.73 | 49.8 | 4.16 | 46 |
| Candidate source mask511 | 6.06 | 179.26 | 49.6 | 4.15 | 28 |
| Candidate source mask131071 | 10.97 | 153.36 | 51.3 | 6.50 | 24 |

Same-candidate full-versus-mask511 median paired p50 ratios 1.17--1.57,
p95 1.00--1.55, RSS 1.01--1.03, GC bytes/document 1.55--1.57. This explicit
mode cost is materially greater even though default resources are stable.
Individual toggles over source mask511 isolate the allocation source:

| New flag | 1-worker paired p50 ratio | 4-worker paired p50 ratio | GC/doc (both) |
|---|---:|---:|---:|
| corroborate-alternate-markup | 0.96 | 1.03 | 1.04--1.05 |
| generalize-ui-controls | 0.99 | 0.90 | 1.00--1.01 |
| generalize-conventional-discussion | 0.87 | 0.97 | 1.01 |
| reconcile-owned-metadata | 0.92 | 1.12 | 1.01 |
| include-scoped-header-row-support | 1.04 | 1.09 | 1.00 |
| recover-equivalent-editorial-ties | 0.93 | 1.01 | 1.00 |
| recover-complete-native-list | 0.94 | 1.10 | 1.00 |
| recover-source-lazy-images | 1.02 | 1.20 | 1.50 |

The lazy-image path repeats the legacy Markdown render before testing if
any eligible owned image exists. A next bounded optimization should first
collect validated image witnesses without any tree mutation, then perform
legacy equivalence render and exact attr-copy modifications only if a
nonempty bounded witness set exists. Preserve all source/projection, render
limits and exact event hashes; no frozen candidate mutation or broad
allocator rewrite is warranted. This is a measured hotspot hypothesis, not
an implemented improvement. All profiles remain explicit opt-ins.

Complete ordinary/counted run hashes, input/harness plan, allocation/counter,
per-mode and paired p50/p95/throughput/RSS evidence:
`experiments/html_semantic/evidence/post-release-final-resource-9c60052.json`.

## Exact root columnar scaling and paired native writer

The same retained normal release-build CLI binary from exact 9c60052
functional gates was exercised on synthetic source captures, with 27 native
exports (three repetitions × three fixed profiles × three size cohorts),
27 native verifications, 27 independent PyArrow exact-schema and ordered
cell content/signature/timestamp checks and 27 DuckDB row/byte/unique-ID
checks. Every replay has identical file SHA-256 and schema-versioned semantic
SHA-256, with no claim of native Arrow IPC. Earlier reciprocal Arrow-stream
and Parquet-codec evidence remains separate from this larger dataset scale.

| Synthetic rows × added paragraphs | Profile | Median export s | Peak RSS MiB | Output groups |
|---|---|---:|---:|---:|
| 256 × 4 | reviewed-root | 0.483 | 36.7 | 1 |
| 256 × 4 | ownership-all9 | 0.457 | 38.8 | 1 |
| 256 × 4 | ownership-generalized | 0.584 | 38.7 | 1 |
| 2048 × 4 | reviewed-root | 4.175 | 45.9 | 5 |
| 2048 × 4 | ownership-all9 | 6.425 | 43.1 | 7 |
| 2048 × 4 | ownership-generalized | 4.848 | 43.1 | 7 |
| 512 × 64 | reviewed-root | 4.825 | 54.7 | 8 |
| 512 × 64 | ownership-all9 | 6.687 | 59.5 | 10 |
| 512 × 64 | ownership-generalized | 6.260 | 59.5 | 10 |

Generalized long cohort retains ~16.23 decimal MB content, produces ~1.72MB
Parquet output; timings include decode, compiled native stage and MinHash,
write/sync and complete output verification. Root verification alone median
1.30s on this cohort. This is a bounded authored scale experiment, not a
claim of release adoption, arbitrary-source privacy, or faster new mode.

The independent matched writer experiment alternates buffered/streaming
order for four repetitions and nine previously defined synthetic cases,
72 timed native writes. All outputs remain byte-identical across revisions
and repeats. No runtime package source difference exists between tested
streaming commit dfbdf848 and exact 9c60052 (`git diff ... -- parquet-d/source`).
At 100k rows entropy/zstd, peak RSS 113.5→12.8MiB, median elapsed ratio 1.54;
entropy/uncompressed 213.9→8.5MiB, ratio 1.61; repeat/zstd 18.8→12.3MiB,
ratio 1.38. At 20k entropy/zstd and uncompressed, elapsed ratios 1.04/1.07.
Tiny 2k repeat/zstd timings are highly unstable (17.16 median ratio, range
1.91–38.77) under shared host load; no universal speed advantage is claimed.
The intended benefit is resident file-buffer elimination, not latency.

Evidence:
- `experiments/html_semantic/evidence/post-release-final-columnar-root-scale.json`
- `experiments/html_semantic/evidence/post-release-paired-writer-scale.json`
