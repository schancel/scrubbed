# Parallel quality convergence: actual performance and ownership gates

Scope: experiment tooling and independent performance/compatibility evidence;
no production runtime changes. The previous resource campaign measured one
extraction stage. This campaign additionally times the actual V3 source
metadata annotation followed by extraction, to attribute any metadata-lane
cost honestly rather than benchmarking a stage which does not use it.

## Measurement contract

`experiments/html_semantic/parallel_resource_campaign.py` takes explicit
`--mode LABEL GIT_COMMIT STAGE` and `--pair CANDIDATE REFERENCE` entries. It
resolves each commit to its exact 40-character SHA, compiles private source
archives against a common Lexbor archive and the same probe sources/compiler,
and records binary, source, archive, manifest and ordered parser-visible
input hashes. Only `partition: dev` manifests are admitted. All modes see the
same size-stratified and deliberately mixed-page oversampled cohort, cycles,
worker count, and complete balanced trial rotations. Each worker sees every
selected input exactly once per cycle. All successful timed attempts verify
complete ordered event content, structured metadata, child identity,
lineage, quarantine/rejection reasons, and output bytes against an untimed
oracle of that exact mode. Per-mode output digests must match across trials
and worker counts, but modes may legitimately differ.

Real job boundaries:

- `html-main-content-markdown`, `html-discussion-split`, and
  `html-metadata-annotate` are actual single registered V3 stages.
- `metadata-article` and `metadata-discussion` are **benchmark-only aliases**
  constructing `html-metadata-annotate` followed by the matching actual
  extraction stage. No production registration, behavior, or default changes.
- Relative performance compares same-path baselines for lane attribution;
  cross-path comparisons are explicitly labelled feature/pipeline costs.

Ordinary mode times `runCompiledJob` (input prepared beforehand, verifier
outside stage timer). RSS is process peak including the untimed oracle,
measured via OS `/usr/bin/time`; wall throughput includes the verifier. Report
median trial p50/p95 and actual GC allocation bytes, matched-repetition ratio
median and observed range (not a confidence interval), and size strata.

Count instrumentation is a separately compiled experiment, not used for
ordinary latency. It retains the prior instrumented **same conservative D
collector** and Lexbor allocator callbacks, including requested bytes,
malloc/calloc/reallocation/free requests, extend calls/successes. A new
`llvm-objcopy --redefine-sym` operation creates a private native archive
with only the `lxb_html_document_parse` C linkage entry symbol renamed (both
definition and references). A tiny experiment-only D `extern(C)` wrapper
increments a per-thread parse-entry counter then calls the renamed original
routine directly. The ordinary archive and runtime source are unchanged;
archive symbol layout is validated. This counts actual D-to-native parse
entry calls (not internal Lexbor recursive parsing or inferred allocation
ratios); parser attempts quarantined by admission/decode before native
parsing do not increment the counter. Aggregate native entry counts must be
reproducible and scale exactly with workers/corpus cycles. `verify_parallel_resource_campaign.py`
checks the same cohort/runtime/stage/probe/archive/compiler identity for the
ordinary/counted runs, their per-mode complete event digest, and normalized
output/event totals if the cycles differ.

Synthetic native pipeline tests verify exact ordinary/counted event digest
parity, one native entry call for admitted one-stage input, two calls for
source annotation plus extraction, and no native parse call for a >1 MiB
input rejected by raw admission. Existing count/replay/profile tests and the
expanded raw-source ownership proof cover actual output/fingerprint behavior.
No final inputs were accessed for this work.

## Scope of optimization

The new pipeline measurement exposes two independently configured parser
passes (source metadata and extraction); collapsing these across stage
boundaries would alter authority, failure, ownership, and stage semantics.
Do not infer that a second parse inside the discussion selector is required:
that stage itself reuses one parsed tree. A fused stage is a separate
architecture decision, not an unreviewed performance tweak in this cycle.
Prior rejected arena, facts-only and absence-preflight experiments remain
historical; no arbitrary 10% veto is imposed on quality improvements.

## Initial balanced reference campaign

Mac arm64, same 99 historical development pages (51 <64 KiB, 28 <=1 MiB,
20 raw-limit guard inputs), six mode rotations. Reference `9781f21`
(v1.1.0 runtime), prior candidate `40a4fa3` (`ddee73b` runtime). All 35,640
ordinary and 17,820 counted timed attempts verified, with exact full event
parity across the ordinary and count-instrumented binaries, repetitions,
and worker counts. These are **initial** resource measurements under
substantial host contention from concurrent quality worker builds; do not
compare their absolute latency directly with the previous experiment.
Pair and remeasure all accepted exact revisions in one later campaign.

| Mode | Workers | p50 ms | p95 ms | docs/s incl verifier | peak RSS MiB | GC request/attempt | Lexbor requested bytes/attempt | actual native parses/attempt |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| legacy-extraction | 1 | 0.236 | 21.805 | 265.9 | 108.6 | 2899.2 | 1,191,556 | 0.7980 |
| legacy-annotated | 1 | 0.335 | 37.343 | 181.9 | 113.6 | 5549.7 | 2,383,113 | 1.5960 |
| prior-extraction | 1 | 0.269 | 14.364 | 276.9 | 108.0 | 2898.2 | 1,191,556 | 0.7980 |
| prior-discussion | 1 | 0.299 | 26.907 | 202.4 | 106.8 | 3089.0 | 1,191,556 | 0.7980 |
| prior-annotated | 1 | 0.360 | 38.828 | 151.8 | 114.1 | 5548.7 | 2,383,113 | 1.5960 |
| prior-annotated-discussion | 1 | 0.437 | 55.808 | 124.2 | 114.0 | 5740.6 | 2,383,113 | 1.5960 |
| legacy-extraction | 4 | 0.476 | 34.081 | 620.6 | 138.4 | 2900.0 | 1,191,556 | 0.7980 |
| legacy-annotated | 4 | 0.720 | 52.236 | 396.2 | 157.2 | 5550.8 | 2,383,113 | 1.5960 |
| prior-extraction | 4 | 0.387 | 31.341 | 611.9 | 128.5 | 2899.1 | 1,191,556 | 0.7980 |
| prior-discussion | 4 | 0.607 | 44.934 | 489.8 | 143.8 | 3090.0 | 1,191,556 | 0.7980 |
| prior-annotated | 4 | 0.484 | 58.200 | 384.0 | 138.5 | 5550.1 | 2,383,113 | 1.5960 |
| prior-annotated-discussion | 4 | 0.970 | 63.152 | 320.7 | 130.9 | 5741.9 | 2,383,113 | 1.5960 |

Actual standalone parser-entry total is 79 per 99 attempts; both metadata-
then-extraction jobs call native parse 158 times, with the same counts
scaled by four workers. The 20 raw-limit inputs cause no native parse.
This is counted directly at the native C entry, not inferred from allocator
activity. The one-stage discussion extractor and ordinary article stage
use one parse per admitted source; the explicit prior metadata enrichment
pipeline uses two. Source metadata annotation has a substantial measured
additional cost; it does not justify silently fusing stage authority.

Aggregate-only evidence in `experiments/html_semantic/evidence`:
- `parallel-baseline-normal.jsonl`: SHA-256 `1e00a998aa5f5f77aac49493af6b783277424356c44d042198fc99d39445b673`
- `parallel-baseline-counted.jsonl`: SHA-256 `84ecf069dc99985b7b8ed4b5ce08450bffb96bc103ff52a58eae94b22a5d538d`
- `parallel-baseline-parity.json`: verification of exact output/event parity,
  trial coverage and recomputed medians, including direct parse-entry counts.

## Explicit structure option ablations

The structure lane introduces a separate opt-in `gfm-table-spans: true`
boolean; the pre-existing `gfm-headerless-tables: true` remains independent.
Resource aliases `html-markdown-gfm` and `metadata-article-gfm` configure
only headerless GFM, while `html-markdown-spans` and
`metadata-article-spans` also enable span projection. Where the exact
experimental split registry supports these options, the corresponding
`metadata-discussion-gfm` and `metadata-discussion-spans` aliases use the
same options. Unsupported options fail in real `compileJob`; they are not
silently omitted. The old runtime cannot accept span projection. Compare
old headerless GFM to candidate headerless GFM first for implementation
cost, then candidate spans to candidate headerless GFM for option cost.
Do not infer default performance from opt-in measurements. Actual authored
headerless/spanning table pipeline tests verify distinct complete event
digests and real article registration behavior against the prior reference
and candidate structure commit `13e3d4f`.

## Preliminary structure-only resource comparison (not final)

Provisional renderer commit `4eefb93` compared with prior `40a4fa3` on 96
historical development table-rich pages (28 small, 68 medium), actual
full Markdown and metadata→article paths, six balanced rotations.
17,280 verified ordinary attempts. This is under heavy concurrent builds,
not a quiet-host final result; the accepted exact renderer may differ.

| Candidate/reference feature | Workers | matched median p95 ratio | throughput ratio | GC stage bytes/attempt ratio | RSS ratio |
|---|---:|---:|---:|---:|---:|
| structure-full-gfm / prior-full-gfm | 1 | 1.001 | 0.872 | 0.999 | 0.990 |
| structure-full-gfm / prior-full-gfm | 4 | 0.958 | 1.016 | 0.997 | 1.011 |
| structure-full-spans / structure-full-gfm | 1 | 0.979 | 1.154 | 1.000 | 1.007 |
| structure-full-spans / structure-full-gfm | 4 | 1.063 | 0.927 | 1.001 | 0.997 |
| structure-article-gfm / prior-article-gfm | 1 | 1.049 | 0.922 | 1.006 | 1.017 |
| structure-article-gfm / prior-article-gfm | 4 | 1.094 | 0.935 | 0.999 | 0.986 |
| structure-article-spans / structure-article-gfm | 1 | 1.179 | 0.921 | 0.997 | 0.990 |
| structure-article-spans / structure-article-gfm | 4 | 0.903 | 1.093 | 0.996 | 1.023 |

There is no clear systematic allocation increase for the span option on
this sample. Timing effects vary across worker counts; do not claim a
speed improvement or impose an arbitrary latency veto. Continue quality
selection and remeasure the accepted exact option/runtime against the
same-path reference. Aggregate data `parallel-provisional-structure-normal.jsonl` SHA-256
`73991ec4ed7f96bbe59a6997e8bffe6f243276ff34ae1ee4a237b84f0319188f`.

## Actual prior pipeline stack sampling

The same 99 development input pages and prior runtime probe were sampled
for ten seconds per path in a single worker. These are approximate
exclusive wall-stack observations, not exact CPU or invocation counts.

| Phase | Discussion extraction only | Metadata→discussion pipeline |
|---|---:|---:|
| discussion_select | 655 | 513 |
| executor_other | 92 | 207 |
| legacy_article_select | 1,722 | 1,342 |
| markdown_render | 2,145 | 1,433 |
| materialize | 24 | 4 |
| metadata | 33 | 79 |
| parse_tree | 3,228 | 4,604 |
| shared_facts | 557 | 451 |
| total | 8,456 | 8,633 |

Within the pipeline's actual 4,604 `parse_tree` samples, 2,957 were
under an explicit source `html_metadata_annotate_stage` owning frame.
3,071/8,633 stage samples (35.6%) were attributed to that stage overall.
Optimized/inlined-away owning frames cannot be attributed exactly, hence
these are observed sample counts only. Native count instrumentation above
remains the authority for actual entry calls. No new parser fusion is
authorized by this profile alone. Aggregate-only evidence `parallel-prior-pipeline-profiles.json`
SHA-256 `586be87bb6a07a68bca247bf28490ff631d3184065e8fe475697b479f5c5a099`.

The selected structure runtime additionally supports explicit
`preserve-join-controls: true`. The `*-all` benchmark aliases enable this
alongside headerless GFM and span projection; `*-spans` retains only the
first two options so join-control cost can be isolated. Actual authored
Persian join-control and table fixture checks passed exact selected
structure runtime `a6d860b` with all three flags. No default changes are
inferred from these opt-in tests. The optional CLI structure gates expose
the same flags through real V3 registrations and, where supported in the
combined runtime, exercise manifest crash/recovery and downstream ownership
with the opt-in options.
