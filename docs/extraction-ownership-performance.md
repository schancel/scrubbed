# Ownership-first extraction: native resource and compatibility evidence

Scope: independent performance and actual compatibility probes only. The old
runtime is retained and no default/release/deployment is changed.

## Initial reference campaign

The exact-archive V3 executor benchmark reused the reviewed native counting
probe from the prior parallel experiment (ordinary and instrumented builds
separate). Same digest across repetitions, workers, and instrumented vs
ordinary builds for every mode. Balanced full rotations, two cycles per
worker, one and four workers; 78 historical development pages (44 small, 21
medium, 13 raw-limit guard), no fresh or consumed final pages.

Reference: v1.1.0 runtime 9781f210c10af8adc7ce6fde159676425d81dae3; prior
experimental evidence tip c8be4df03e4064805eea87a62df5916d1b2da1fd (same release
runtime as aa4d4b7). Development cohort identity, full commit/probe/archive
SHA-256 records and every aggregate trial are in the artifact headers.
Each ordinary and counted campaign verified 28,080 timed attempts; 12
mode/worker complete event digest parity checks.

| Mode | p95 1 worker ms | p95 4 workers ms | docs/s 1/4 | RSS MiB 1/4 | native parse calls per attempt |
|---|---:|---:|---:|---:|---:|
| v1.1.0 raw article | 4.333 | 14.495 | 630/1063 | 86.5/101.4 | 65/78 |
| v1.1.0 metadata→article | 8.433 | 24.551 | 407/633 | 92.8/110.3 | 130/78 |
| prior raw article | 4.401 | 15.257 | 637/961 | 86.7/101.9 | 65/78 |
| prior raw discussion | 6.070 | 18.842 | 515/810 | 87.4/121.4 | 65/78 |
| prior metadata→article | 7.593 | 27.623 | 413/608 | 92.7/111.8 | 130/78 |
| prior metadata→discussion | 9.366 | 31.394 | 378/559 | 93.4/123.6 | 130/78 |

Values are median trial ordinary p95, throughput including verifier and
process peak RSS. Native parse calls are actual instrumented routine entry
counts (not inferred allocation ratios); oversized raw-limit guards never
parse. Host includes concurrent experimental workers, so absolute latency
should not be compared to prior quiet campaigns. Remeasure on identical
inputs and balanced trial order with the exact integrated stage.

Artifacts in `experiments/html_semantic/evidence/`: 
- `arch-baseline-normal.jsonl`
- `arch-baseline-counted.jsonl`
- `arch-baseline-parity.json`

## Fused-only actual registered stage experiment

Exact experimental fused-only revision 3e62950fdabc0387f3ac49dbe7faeb4a5d7d0da8,
before dependent region/alternate/graph lanes. Six same-input modes on the
same 78 development pages, one cycle, six complete balanced rotations,
ordinary and count-instrumented runs separate: 14,040 verified attempts
each, twelve mode/worker digest parity comparisons.

| Mode | p95 1 ms | p95 4 ms | native parse calls per attempt |
|---|---:|---:|---:|
| prior raw discussion | 6.751 | 54.233 | 65/78 |
| ownership raw compatibility | 6.017 | 44.644 | 65/78 |
| prior metadata→discussion | 9.199 | 94.698 | 130/78 |
| fused source metadata + discussion | 5.839 | 52.581 | 65/78 |
| prior identity-aware metadata→discussion | 8.881 | 82.415 | 130/78 |
| fused identity-aware metadata + discussion | 5.712 | 37.473 | 65/78 |

The matched per-repetition p95 median ratios fused/prior pipeline
were 0.64/0.61 (1/4 worker); source-options paired 0.68/0.63. Substantial
host contention in four-worker trials means absolute medians cannot be
compared to unrelated campaigns. Actual native parse entry count halves
for both fused routes; raw route unchanged.

Cross-stage comparisons verify ordered statuses, child ordinals, emitted
bytes or failure reason, and every **emitted** standard metadata field
presence/value, extension key/value and structured payload identity.
The digests intentionally exclude different document IDs/output names
and stage provenance labels; they are not a claim that event identity
or quarantine metadata necessarily stays identical across different
atomic stage boundaries. All three raw/fused/source comparison pairs
had equal ordered content and emitted metadata-value digests on this
cohort. Deterministic emitted-event and failure-reason hashes still
cover stage-specific output names and provenance within each mode.

Actual independently authored native ownership runs in default,
fused and fused+source identity+all structure configurations verify
article/comment-free equality on unchanged options, reader mutation
independence (native MinHash and editorial metadata), exact reply
source evidence, child order/lineage, replay, cancellation, malformed
next-source isolation and released input backing-store lifetime.
A separate synthetic fixture authorizes a deliberate atomic difference:
the previous sequential metadata stage completes before the extraction
quarantines a title-only document; the fused stage quarantines with the
same reason but retains the incoming metadata, without partially
committing its own annotation. Upstream preexisting metadata survives
exactly. Both fused modes passed this explicit native test.

Artifacts `arch-fused-normal.jsonl`, `arch-fused-counted.jsonl`,
`arch-fused-parity.json`, `arch-fused-ownership.jsonl` preserve aggregate
trial and authored proof reports, exact runtime/probe/binary identities.

Count-instrumented allocation evidence (single worker median, normalized
per attempted document) confirms the same native parser work is not merely
moved elsewhere:

| Mode | Lexbor allocation requests | Lexbor requested bytes | D GC allocation requests | Stage GC allocated bytes |
|---|---:|---:|---:|---:|
| prior raw discussion | 132.77 | 1,218,456 | 3,044.78 | 2,825,204 |
| ownership raw | 132.77 | 1,218,456 | 3,044.77 | 2,835,391 |
| prior metadata→discussion | 265.54 | 2,436,913 | 5,803.37 | 3,183,302 |
| ownership fused | 132.77 | 1,218,456 | 3,295.40 | 2,836,087 |
| prior source identity pipeline | 265.54 | 2,436,913 | 5,810.47 | 3,183,603 |
| ownership fused source identity | 132.77 | 1,218,456 | 3,302.51 | 2,855,638 |

The fused mode halves native parse entries and native requested bytes; GC
request counts fall about 43% and stage GC allocated bytes about 11%. Native
allocation and parse counter behavior is identical across worker scaling.
The counted build is not used for ordinary latency comparison.

Approximate ten-second actual executor wall-stack sampling on the same
78 development inputs (both modes exact 3e62950 runtime, uninstrumented)
shows 4,123/7,953 parser/tree observations (51.8%) on sequential
metadata→discussion vs 2,534/7,641 (33.2%) on fused-only. This is
sampled wall-stack attribution, not a precise CPU-time comparison; the
actual native parse-entry counter above provides the direct evidence.
`arch-fused-profiles.json` preserves aggregate phase, copy and allocator
stack observations, not raw stack paths.

The exact 3e62950 local release and separate ManifestCliHarness builds
passed five actual CLI/recovery configurations: new ownership default,
fused, fused+all structure opts, prior discussion+all structure opts,
and prior semantic split. Each exercised source-order two-child output,
ordinary output collision refusal, manifest/journal replay, explicit retry
after process kill following first child publication, terminal and JSONL
rejection, and V4 pass/incompatible route behavior. `arch-fused-cli.jsonl`
records exact binary SHA-256, flags and authored checks. This was a local
compatibility build, not a release or deployment.

## Reproduction contract

For each campaign use the same exact fixed probe and sealed
development-only manifests. A typical fused pair command:

```sh
python3 experiments/html_semantic/parallel_resource_campaign.py "$DEV_ARTICLES" \
  --mixed "$DEV_MIXED" --lexbor "$LEXBOR_STATIC_ARCHIVE" \
  --mode prior-pipeline c8be4df03e4064805eea87a62df5916d1b2da1fd metadata-discussion \
  --mode fused 3e62950fdabc0387f3ac49dbe7faeb4a5d7d0da8 ownership-fused \
  --pair fused prior-pipeline --cap 13 --cycles 1 --repetitions 6 > normal.jsonl
```

Repeat unchanged with `--counted` to separately instrument allocation
requests and native parse entry count, then verify:

```sh
python3 experiments/html_semantic/verify_parallel_resource_campaign.py \
  normal.jsonl counted.jsonl
```

The report header pins all revisions, stage aliases, manifest identities,
exact ordered parser-visible input hash, probe hashes, compiler and binary
identities. Use the probe source revision from the report for reproduction;
the initial reference campaign predates the additive cross-stage payload
digests, and the fused-only campaign predates the additional failed-payload
digest. All stages still verify the deterministic full emitted-event identity
and failed status/reason. New campaigns additionally verify the complete
failed payload bytes and metadata, separately from successful payload value
parity, so an intentional atomic failure scope change remains independently
visible rather than hidden by a normalization.
