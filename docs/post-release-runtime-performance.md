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
