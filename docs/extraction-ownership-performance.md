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

## Reviewed exact integrated candidate

The independently reviewed final experimental runtime b5747bf8f298ab5b91b76bc6f9cd450e0de2ebb6
was built from exact archives. Only development inputs were opened:
78 previous and 27 freshly approved independent development records,
105 distinct parser-visible documents (62 small, 30 medium, 13 over-limit).
Their ordered parser-visible digest is
`805e587a23ffb6e665202789aa55c9fee46fe0b2d15b886bd6c1d4a654e31be6`.
The core nine-mode campaign uses nine complete rotations; the matched
source/render-option campaign uses six, with one cycle per trial and
one/four workers. Each ordinary and instrumented campaign individually
verified 42,525 core and 9,450 option attempts. The integrated experiment
therefore contributes 103,950 actual timed attempts, in addition to the
84,240 preliminary reference/fusion attempts. Independent re-verification
checks complete balanced trial order, worker parity, deterministic
emitted and failed payload identities, recomputed summaries/pair ratios,
and separately instrumented native parse counts.

`ownership-default` turns on no new feature options.
`ownership-fused` adds in-tree source metadata annotation.
`ownership-editorial`, `ownership-alternates`, `ownership-region` and
`ownership-graph` each enable just that feature individually on the
ownership default. `ownership-all` adds source metadata and all four
architecture flags. The second campaign matches explicit source identity
and all rendering options on prior pipeline, fused and full architecture.
All modes are actual registered native stages through the V3 executor;
there are no emulated renderers or inferred parse timings.

Values below report median trial ordinary measurements (stage latency,
throughput including verifier, stage resource counters and process peak RSS),
and median of matched same-cycle candidate/reference ratios, not ratios
of median trial values. The two experiments are separate sessions and
should not be compared as if simultaneous. Multiple other agent
experiments and local release compilation were active during these
measurements; one-worker and four-worker absolute p95 variance reflects
host contention. Ratios and count-instrumented work are more informative
than a single wall-clock estimate; exact trial ranges and per-size
quantiles are preserved with the artifacts.

### Core architectural ablation

| Mode | p50 ms 1/4 | p95 ms 1/4 | docs/s 1/4 | RSS MiB 1/4 | native parses / attempts (1 worker) |
|---|---:|---:|---:|---:|---:|
| ownership-all | 1.114/1.653 | 12.839/15.670 | 354/983 | 79.8/114.0 | 92/105 |
| ownership-alternates | 0.789/1.261 | 10.020/13.616 | 442/1204 | 78.8/115.6 | 92/105 |
| ownership-default | 0.743/1.263 | 7.188/9.949 | 532/1358 | 95.9/108.7 | 92/105 |
| ownership-editorial | 0.853/1.305 | 9.000/12.330 | 417/1145 | 74.4/111.8 | 92/105 |
| ownership-fused | 0.824/1.449 | 7.042/11.069 | 521/1290 | 77.3/114.6 | 92/105 |
| ownership-graph | 0.858/1.278 | 7.400/10.695 | 502/1318 | 76.5/112.2 | 92/105 |
| ownership-region | 0.840/1.226 | 7.334/11.219 | 473/1225 | 76.5/116.6 | 92/105 |
| prior-pipeline | 1.289/2.398 | 10.907/16.724 | 373/847 | 84.2/122.7 | 184/105 |
| prior-raw | 0.814/1.190 | 7.012/10.075 | 540/1397 | 94.9/111.3 | 92/105 |

| Candidate / reference | matched p50 ratio 1/4 | matched p95 ratio 1/4 | matched throughput ratio 1/4 | matched RSS ratio 1/4 | content / emitted metadata / failed payload parity |
|---|---:|---:|---:|---:|---:|
| ownership-all / ownership-fused | 1.242/1.168 | 1.720/1.504 | 0.697/0.751 | 1.021/0.998 | no / no / yes |
| ownership-all / prior-pipeline | 0.844/0.693 | 1.184/0.973 | 0.933/1.139 | 0.957/0.918 | no / no / no |
| ownership-alternates / ownership-default | 1.027/0.980 | 1.352/1.275 | 0.886/0.899 | 0.818/1.063 | yes / no / yes |
| ownership-default / prior-raw | 0.972/1.079 | 0.953/1.035 | 1.039/1.009 | 1.005/0.978 | yes / yes / yes |
| ownership-editorial / ownership-default | 1.127/1.102 | 1.262/1.123 | 0.809/0.860 | 0.783/1.033 | no / no / yes |
| ownership-fused / ownership-default | 1.077/1.199 | 1.036/1.086 | 0.941/0.917 | 0.815/1.049 | yes / no / yes |
| ownership-fused / prior-pipeline | 0.689/0.604 | 0.662/0.662 | 1.420/1.492 | 0.937/0.926 | yes / yes / no |
| ownership-graph / ownership-default | 1.156/1.042 | 1.057/0.971 | 0.891/0.986 | 0.800/1.038 | yes / no / yes |
| ownership-region / ownership-default | 1.108/1.042 | 1.051/1.080 | 0.889/0.917 | 0.802/1.074 | yes / no / yes |

| Mode | Lexbor allocation requests | Lexbor requested bytes | D GC alloc requests | Stage GC alloc bytes | GC cycles |
|---|---:|---:|---:|---:|---:|
| ownership-all | 140.91 | 1,299,368 | 4,612.80 | 3,482,696 | 13 |
| ownership-alternates | 140.91 | 1,299,368 | 3,629.97 | 3,018,857 | 11 |
| ownership-default | 140.91 | 1,299,368 | 3,409.17 | 2,979,692 | 13 |
| ownership-editorial | 140.91 | 1,299,368 | 3,665.26 | 3,189,436 | 13 |
| ownership-fused | 140.91 | 1,299,368 | 3,860.94 | 3,012,406 | 11 |
| ownership-graph | 140.91 | 1,299,368 | 3,517.43 | 3,102,724 | 12 |
| ownership-region | 140.91 | 1,299,368 | 3,502.08 | 3,052,724 | 11 |
| prior-pipeline | 281.83 | 2,598,735 | 6,646.72 | 3,443,275 | 12 |
| prior-raw | 140.91 | 1,299,368 | 3,408.85 | 2,979,174 | 13 |

### Matched source identity and rendering options

| Mode | p50 ms 1/4 | p95 ms 1/4 | docs/s 1/4 | RSS MiB 1/4 | native parses / attempts (1 worker) |
|---|---:|---:|---:|---:|---:|
| fused-source-render | 0.773/1.334 | 6.610/10.241 | 564/1355 | 77.8/114.6 | 92/105 |
| ownership-all-source | 0.988/1.606 | 10.744/15.454 | 399/1009 | 77.7/114.5 | 92/105 |
| prior-source-render | 1.095/2.339 | 9.152/16.259 | 420/904 | 81.0/124.5 | 184/105 |

| Candidate / reference | matched p50 ratio 1/4 | matched p95 ratio 1/4 | matched throughput ratio 1/4 | matched RSS ratio 1/4 | content / emitted metadata / failed payload parity |
|---|---:|---:|---:|---:|---:|
| fused-source-render / prior-source-render | 0.696/0.572 | 0.723/0.631 | 1.363/1.527 | 0.963/0.924 | yes / yes / no |
| ownership-all-source / fused-source-render | 1.261/1.215 | 1.621/1.497 | 0.718/0.744 | 1.000/0.986 | no / no / yes |
| ownership-all-source / prior-source-render | 0.860/0.694 | 1.165/0.969 | 0.978/1.153 | 0.953/0.913 | no / no / no |

| Mode | Lexbor allocation requests | Lexbor requested bytes | D GC alloc requests | Stage GC alloc bytes | GC cycles |
|---|---:|---:|---:|---:|---:|
| fused-source-render | 140.91 | 1,299,368 | 3,869.43 | 3,020,903 | 11 |
| ownership-all-source | 140.91 | 1,299,368 | 4,623.61 | 3,475,657 | 13 |
| prior-source-render | 281.83 | 2,598,735 | 6,655.10 | 3,451,437 | 12 |

### Interpretation and compatibility

The fused path preserves emitted content bytes and metadata value evidence
exactly relative to prior equivalent sequential pipelines; it deliberately
changes failed payload metadata on a semantic abstention when its own
annotation would otherwise have committed in an earlier stage. The
old prior raw route and ownership default also have exact failed-payload
parity; the new event source stage and child output names are distinct.
Each architecture feature has the intended evidence differences; all modes
emit 107 children and quarantine 19 of 105 attempts, on each single-worker
trial; that count alone is not a claim of per-source correctness.

Every architecture mode makes exactly one native parser entry per eligible
source, including combined and source/render-option modes, vs two in
the former equivalent sequential metadata pipeline. Every native parser
allocation count and requested byte total halves; full architecture still
reduces D GC requests by 30.6% while increasing stage GC allocated bytes
by only about 1.1% relative to the previous pipeline. All architecture
flags cost extra vs fused-only; full core has 1.72/1.50 matched p95 ratio
(one/four workers), a clear tradeoff rather than a free improvement.
Against the prior metadata pipeline the same full core route gives
0.84/0.69 median matched p50, 1.18/0.97 p95, 0.93/1.14 throughput and
0.96/0.92 RSS. The source/render-option ablation independently repeats
the pattern: fused-only p95 0.72/0.63 relative to prior options; full
p95 1.17/0.97, throughput 0.98/1.15 and RSS 0.95/0.91. Even accounting
for the host variance, the added evidence retention visibly costs
work, and is not justified by performance alone. It stays opt-in;
the independent quality and validity evaluation determines adoption.

Actual exact reviewed b574 native verification passed five configurations:
old discussion with source/all renderer options; ownership default,
fused, fused with source/structure opt-ins, and full all-source/structure.
Native MinHash/metadata mutation invariance, lineage, ownership backing
lifetime, malformed-next-source isolation, cancellation and replay pass.
The full authored integrated fixture additionally verifies source table grid
with rowspan anchor, exact alternate raw-string identity and residual
survival outside editorial Markdown, and typed nested discussion graph
including authored/modified date evidence. All checked through real
native emitted metadata and actual native MinHash, including the
four-section capacity limit. The exact released-shape local CLI and
separate ManifestCliHarness build pass six configurations: ownership
default, fused, fused/structure, all/structure, prior discussion/structure
and prior semantic split. Each passes actual crash-after-first-child
publication and explicit retry, journal replay, output collision refusal,
terminal and JSONL gate and V4 behavior. No release was performed.
The exact ordinary/count-instrumented resource and stack-profile testing
suite passes 24/24 with no skips.

Aggregate artifacts:
- `arch-final-core-{normal,counted}.jsonl`, `arch-final-core-parity.json`
- `arch-final-opt-{normal,counted}.jsonl`, `arch-final-opt-parity.json`
- `arch-final-native.jsonl`, `arch-final-cli.jsonl`,
  `arch-final-resource-tests.json`
- `arch-prospective-ownership.jsonl` (pre-review integrated native proof,
  superseded by the exact b574 native result)

### Actual wall-stack attribution

Ten-second one-worker sample runs on the same 105 development documents
use the exact ordinary b574 V3 executor. These are approximate wall-stack
observations, not precise time or allocation-request measurements.

| Mode | stage stack observations | parser/tree | legacy selector | alternate | owned editorial | region projection | discussion graph |
|---|---:|---:|---:|---:|---:|---:|---:|
| metadata-discussion | 8,189 | 4,716 (57.6%) | 1,072 (13.1%) | — | — | — | — |
| ownership-fused | 8,065 | 3,319 (41.2%) | 1,500 (18.6%) | — | — | — | — |
| ownership-alternates | 8,028 | 3,126 (38.9%) | 1,394 (17.4%) | 538 (6.7%) | — | — | — |
| ownership-all | 7,806 | 2,245 (28.8%) | 2,155 (27.6%) | 370 (4.7%) | 62 (0.8%) | 60 (0.8%) | 117 (1.5%) |
| ownership-all-source | 8,022 | 2,339 (29.2%) | 2,065 (25.7%) | 413 (5.1%) | 59 (0.7%) | 76 (0.9%) | 119 (1.5%) |

A dash means no attributed frame, not necessarily zero elapsed work;
compiler inlining and deepest matching owning module limit attribution.
The count-instrumented native parse counter independently establishes
that eliminating the second parse is real. The largest surviving single
category in the full core sample is legacy selection or parser/tree, not
all architectural features combined. The aggregate profile artifact also
records allocator/copy stack observations, useful for locating costly work
without treating samples as allocation invocations. No raw stack paths
or private content are published. Further resource optimization should
focus on shared traversal and avoiding repeated candidate selection work,
not deleting required ownership evidence solely to improve p95.

Artifact: `arch-final-profiles.json`.
