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

## Exact selected standalone structure performance

Reviewed standalone `a6d860bc92ec8661b270b558e4000f954460cb94`, prior
`40a4fa3`. Combined historical 96 table-rich development pages with 13
fresh independent structure development captures (109 rows; 39 small,
70 medium). Eight complete mode rotations per worker count. All 34,880
ordinary **and** 34,880 counted attempts verified, 16 mode/worker complete
event parity checks; counted timings excluded. Explicit old GFM, span option
and three-option modes use the actual registrations, not renderer mocks.

| Mode | Workers | p50 ms | p95 ms | docs/s incl verifier | peak RSS MiB | GC req/attempt | Lexbor bytes/attempt | native parses/attempt |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| prior-full-gfm | 1 | 5.644 | 86.775 | 44.7 | 81.5 | 9878.0 | 2,175,798 | 1.0000 |
| structure-full-gfm | 1 | 5.190 | 68.456 | 55.5 | 81.6 | 9878.1 | 2,175,798 | 1.0000 |
| structure-full-spans | 1 | 5.868 | 107.142 | 36.6 | 81.7 | 9944.0 | 2,175,798 | 1.0000 |
| structure-full-all | 1 | 5.257 | 51.975 | 79.5 | 84.8 | 9944.2 | 2,175,798 | 1.0000 |
| prior-article-gfm | 1 | 5.768 | 55.385 | 72.0 | 91.1 | 14951.7 | 4,351,596 | 2.0000 |
| structure-article-gfm | 1 | 5.565 | 43.862 | 81.2 | 90.9 | 14951.6 | 4,351,596 | 2.0000 |
| structure-article-spans | 1 | 5.785 | 57.897 | 74.2 | 90.3 | 14981.5 | 4,351,596 | 2.0000 |
| structure-article-all | 1 | 6.151 | 96.077 | 44.7 | 89.1 | 14981.4 | 4,351,596 | 2.0000 |
| prior-full-gfm | 4 | 7.855 | 261.789 | 75.6 | 102.6 | 9880.0 | 2,175,798 | 1.0000 |
| structure-full-gfm | 4 | 8.295 | 238.181 | 74.9 | 103.0 | 9880.1 | 2,175,798 | 1.0000 |
| structure-full-spans | 4 | 8.463 | 251.670 | 73.0 | 112.8 | 9945.9 | 2,175,798 | 1.0000 |
| structure-full-all | 4 | 7.114 | 245.795 | 79.8 | 106.9 | 9946.0 | 2,175,798 | 1.0000 |
| prior-article-gfm | 4 | 6.823 | 235.217 | 87.6 | 105.3 | 14956.4 | 4,351,596 | 2.0000 |
| structure-article-gfm | 4 | 7.797 | 217.905 | 88.0 | 105.6 | 14956.7 | 4,351,596 | 2.0000 |
| structure-article-spans | 4 | 8.014 | 217.586 | 92.3 | 103.7 | 14986.2 | 4,351,596 | 2.0000 |
| structure-article-all | 4 | 7.282 | 238.925 | 83.6 | 104.5 | 14987.1 | 4,351,596 | 2.0000 |

| Candidate/reference feature | Workers | matched p95 median | matched throughput median | stage GC byte ratio | RSS ratio |
|---|---:|---:|---:|---:|---:|
| structure-full-gfm / prior-full-gfm | 1 | 1.103 | 0.972 | 1.001 | 0.996 |
| structure-full-gfm / prior-full-gfm | 4 | 0.937 | 0.992 | 1.000 | 1.034 |
| structure-full-spans / structure-full-gfm | 1 | 0.886 | 1.068 | 1.000 | 1.025 |
| structure-full-spans / structure-full-gfm | 4 | 0.998 | 0.983 | 1.000 | 1.025 |
| structure-full-all / structure-full-spans | 1 | 0.925 | 1.132 | 1.001 | 1.000 |
| structure-full-all / structure-full-spans | 4 | 1.007 | 1.083 | 1.000 | 0.993 |
| structure-article-gfm / prior-article-gfm | 1 | 0.910 | 1.098 | 0.992 | 0.996 |
| structure-article-gfm / prior-article-gfm | 4 | 1.038 | 0.968 | 1.000 | 0.989 |
| structure-article-spans / structure-article-gfm | 1 | 1.150 | 0.881 | 1.009 | 0.980 |
| structure-article-spans / structure-article-gfm | 4 | 0.962 | 1.012 | 1.000 | 0.999 |
| structure-article-all / structure-article-spans | 1 | 0.838 | 1.048 | 1.000 | 0.996 |
| structure-article-all / structure-article-spans | 4 | 1.107 | 0.922 | 1.002 | 1.025 |

No systematic allocation increase, added native parse entry, or consistent
latency penalty appeared for the explicit renderer options. Host contention
remains visible; do not read the paired variation as precise speed gains.
These opt-in measurements do not claim improved default performance.
Aggregate evidence verified against actual trial rows:
- `parallel-structure-final-counted.jsonl` SHA-256 `912c5b95226f16b4f727034c9afbbb3aab97359cb413a5b17603e91d1feadcaa`
- `parallel-structure-final-normal.jsonl` SHA-256 `8cf7683e07c35105be9821bca3c38840a255b3390bf0428179b57b6495ab2a75`
- `parallel-structure-final-parity.json` SHA-256 `4627cffc7763df6a386698ae29a1dbd7e6536f739045cad18f7d31fb0352091f`

## Exact prospective native ownership and CLI compatibility

Article `988a9edf0b90b2bacdc8d2d65d30732b52d3fb52`, discussion
`8e29fbcfbbbe7e0c4c96acf36a7d189ff7409dd4`, and combined
`da238f449150a4e51cddb8a9651db7e4b961f421`. From exact private source
archives, independent actual V3 source metadata→extraction→native MinHash
proof passed six authored paths: standalone article, standalone discussion,
combined ordinary article/split, and combined article/split with both source
identity booleans plus all three structure booleans. The latter verified
root-relative canonical resolution against a synthetic trusted capture URL,
explicit publisher and declared language, real table column alignment and
Persian joining-control retention. Under fixed options, comment body, author
and date mutations preserve exact editorial Markdown/native MinHash and
source metadata; independent reply values and body/author/time source
indices map within the original parsed reply subtree. Stable child ordinals,
lineage, deterministic replay, cancellation before/after entire fanout,
malformed-next isolation and retained backing after release+GC all passed.

The actual combined release and separate ManifestCliHarness builds passed.
Actual local CLI default independent split, historical semantic split, and
full structure-opt-in independent split all passed separate child ownership,
exact no-discussion equivalence under matching options, ordinary overwrite
refusal, manifest/journal replay, deterministic crash after first child
publication and explicit retry, terminal side-output guard, JSONL refusal
before partial output, and V4 raw pass/bad route restrictions. The actual
ordinary Markdown and main-content Markdown stage option tests also passed
authored default-byte equivalence vs prior, explicit aligned table plus
joining-control opt-in, invalid boolean type refusal, and retained data/
caption. No release published. Exact local binaries:
- release CLI SHA-256 `5f372fc25888eeb408c4921e63b9d3fd90e021cf460dbea2ac32f2d726a63240`
- ManifestCliHarness SHA-256 `cfe4b8681c6bce960b472e1df3bd9ee502a606447a81ce389600bcd65ead8040`
- article ownership probe SHA-256 `32b19a34ea9d3958ba3d464d6fcb5b434b7fe80873a98a770bf27385f902ebd0`
- discussion ownership probe SHA-256 `d336a27e0961d0092af01eaaad142989a7a52fa6e4b9284e782a95250786d4f8`
- combined ownership probe SHA-256 `43e3ebd1f94231ce7659b78b9fd54de69ccb266fc9883e93ecf06eb631a35c0e`

Aggregate ownership checks `parallel-final-ownership-results.jsonl`
SHA-256 `19f4a839cca7d0a2263b4c5499e54fcf1554e4fdd98048c88ea2de86bd854991`.

## Source identity option cost measurement

The full source metadata lane also introduces explicit
`source-url-from-record-key: true` and `include-source-identity: true`.
Resource aliases `metadata-article-source` / `metadata-discussion-source`
pass both options to the preceding actual metadata stage;
`metadata-article-source-all` / `metadata-discussion-source-all` enable
those plus all three extraction rendering options. To exercise actual
root-relative canonical normalization, every mode in the core campaign uses
an identical deterministic synthetic absolute record key
`https://resource.invalid/capture/<ordinal>.html` (no network access,
no actual source URL exposure). Earlier reference/structure campaigns used
numeric synthetic keys; compare cost only within the same campaign.
Runtime quality evaluations use the independently annotated source URLs,
not these resource-only synthetic keys. Synthetic actual article/split
checks prove enabling source identity changes complete metadata/event
digests while preserving extraction byte counts and exact deterministic
repeatability. The independent ownership probe additionally asserts exact
canonical/publisher/language values. All 21 resource/profile/harness tests
passed with real ordinary/counted/structure/source-capable binaries.

Explicit gate-to-revision/flag/binary mapping in `parallel-final-compatibility.json`
SHA-256 `2b2845f2c2d5254e145c97ab271734fbe7a04021a4c0ae75900996f5527f108b`; authored CLI
aggregate output `parallel-final-cli-checks.txt` SHA-256
`56d7084b2a5477cf849000400ed50653a0f06b9ff9e5a5e9018840509f1c49b9`.

## Exact combined and independent lane resource ablations

Ten modes on the same 126 development pages (72 small, 41 medium, 13 raw-limit guard inputs), selected historical size cap13, prior mixed and fresh forum, phpBB, SMF, structure and multilingual development captures. Ten complete balanced rotations; 63,000 ordinary and 63,000 counted attempts, 20 exact event-parity mode/worker comparisons.

| Mode | Runtime commit (short) | Actual registration/alias |
|---|---|---|
| legacy-article | `9781f210c10a` | `metadata-article` |
| prior-article | `40a4fa33b920` | `metadata-article` |
| prior-discussion | `40a4fa33b920` | `metadata-discussion` |
| article-only | `988a9edf0b90` | `metadata-article` |
| discussion-only | `8e29fbcfbbbe` | `metadata-discussion` |
| metadata-only | `3b8bef9f2f28` | `metadata-article` |
| metadata-source | `3b8bef9f2f28` | `metadata-article-source` |
| structure-default | `a6d860bc92ec` | `metadata-article` |
| combined-article | `da238f449150` | `metadata-article` |
| combined-discussion | `da238f449150` | `metadata-discussion` |

| Mode | Workers | p50 ms | p95 ms | docs/s incl verifier | peak RSS MiB | GC req/attempt | Lexbor bytes/attempt | native parses/attempt |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| legacy-article | 1 | 1.293 | 6.642 | 421.6 | 84.1 | 7279.2 | 2,745,952 | 1.7937 |
| prior-article | 1 | 1.290 | 6.684 | 424.5 | 85.1 | 7278.4 | 2,745,952 | 1.7937 |
| prior-discussion | 1 | 1.479 | 7.822 | 352.6 | 83.9 | 7438.8 | 2,745,952 | 1.7937 |
| article-only | 1 | 1.290 | 7.519 | 373.7 | 84.3 | 7278.4 | 2,745,952 | 1.7937 |
| discussion-only | 1 | 1.597 | 10.429 | 319.8 | 84.9 | 7481.3 | 2,745,952 | 1.7937 |
| metadata-only | 1 | 1.339 | 7.672 | 345.1 | 84.7 | 7595.6 | 2,745,952 | 1.7937 |
| metadata-source | 1 | 1.354 | 8.765 | 351.7 | 83.4 | 7604.1 | 2,745,952 | 1.7937 |
| structure-default | 1 | 1.320 | 7.436 | 376.0 | 82.8 | 7278.4 | 2,745,952 | 1.7937 |
| combined-article | 1 | 1.361 | 8.003 | 355.9 | 84.5 | 7595.5 | 2,745,952 | 1.7937 |
| combined-discussion | 1 | 1.625 | 8.275 | 334.2 | 83.9 | 7798.5 | 2,745,952 | 1.7937 |
| legacy-article | 4 | 2.855 | 16.251 | 710.1 | 128.1 | 7282.4 | 2,745,952 | 1.7937 |
| prior-article | 4 | 2.847 | 16.834 | 705.3 | 126.6 | 7282.0 | 2,745,952 | 1.7937 |
| prior-discussion | 4 | 3.108 | 20.137 | 594.6 | 127.2 | 7442.0 | 2,745,952 | 1.7937 |
| article-only | 4 | 2.765 | 17.220 | 661.5 | 130.4 | 7282.0 | 2,745,952 | 1.7937 |
| discussion-only | 4 | 3.210 | 20.956 | 577.4 | 127.7 | 7485.2 | 2,745,952 | 1.7937 |
| metadata-only | 4 | 2.788 | 23.912 | 558.8 | 126.9 | 7599.0 | 2,745,952 | 1.7937 |
| metadata-source | 4 | 2.897 | 30.409 | 494.9 | 132.1 | 7607.7 | 2,745,952 | 1.7937 |
| structure-default | 4 | 2.674 | 22.239 | 607.2 | 126.8 | 7281.4 | 2,745,952 | 1.7937 |
| combined-article | 4 | 2.677 | 21.988 | 615.0 | 128.4 | 7598.9 | 2,745,952 | 1.7937 |
| combined-discussion | 4 | 3.397 | 23.678 | 567.6 | 126.5 | 7801.7 | 2,745,952 | 1.7937 |

| Candidate/reference | Workers | matched p95 median (range) | matched throughput median | stage GC byte ratio | RSS ratio |
|---|---:|---:|---:|---:|---:|
| prior-article / legacy-article | 1 | 0.946 (0.613–1.990) | 1.004 | 1.001 | 1.018 |
| prior-article / legacy-article | 4 | 1.045 (0.520–1.398) | 0.964 | 0.999 | 0.989 |
| article-only / prior-article | 1 | 1.178 (0.467–1.510) | 0.963 | 1.002 | 0.988 |
| article-only / prior-article | 4 | 0.993 (0.690–1.947) | 1.020 | 0.996 | 1.044 |
| discussion-only / prior-discussion | 1 | 1.055 (0.578–1.976) | 1.027 | 0.999 | 1.013 |
| discussion-only / prior-discussion | 4 | 0.820 (0.588–7.629) | 1.126 | 1.009 | 1.006 |
| metadata-only / prior-article | 1 | 1.085 (0.937–1.551) | 0.866 | 1.005 | 0.992 |
| metadata-only / prior-article | 4 | 1.068 (0.710–6.175) | 0.968 | 0.998 | 1.008 |
| metadata-source / metadata-only | 1 | 0.968 (0.690–1.896) | 0.930 | 1.006 | 0.996 |
| metadata-source / metadata-only | 4 | 1.080 (0.755–2.198) | 0.924 | 0.997 | 1.032 |
| structure-default / prior-article | 1 | 1.036 (0.774–1.659) | 0.984 | 1.001 | 0.971 |
| structure-default / prior-article | 4 | 1.080 (0.690–7.497) | 0.928 | 0.984 | 1.004 |
| combined-article / prior-article | 1 | 1.126 (0.550–2.410) | 0.926 | 1.007 | 0.984 |
| combined-article / prior-article | 4 | 0.952 (0.672–3.258) | 0.956 | 1.002 | 1.018 |
| combined-discussion / prior-discussion | 1 | 1.018 (0.455–1.772) | 0.990 | 1.004 | 1.020 |
| combined-discussion / prior-discussion | 4 | 1.096 (0.535–2.138) | 0.938 | 1.004 | 0.994 |
| combined-discussion / combined-article | 1 | 1.034 (0.588–1.475) | 0.952 | 1.053 | 1.002 |
| combined-discussion / combined-article | 4 | 1.220 (0.507–1.731) | 0.893 | 1.056 | 0.983 |

The full combined source metadata→article pipeline p95 is 8.003 ms /
21.988 ms (single/four) vs prior 6.684 / 16.834 ms. Matched ratio medians
1.126× / .952×, because trial-to-trial host load varies. Combined metadata→
discussion 8.275 / 23.678 ms vs prior 7.822 / 20.137 ms, matched 1.018× /
1.096×. Actual article-only and structure-default event digests exactly
match prior on this development sample; combined article byte totals are
identical while source metadata changes. Discussion-only/combined emit 125
children/roots and quarantine 22 per 126 attempts, unchanged totals versus
prior, higher emitted bytes (706,609 versus 694,520). Do not infer quality
from counts alone.

All ten modes have identical Lexbor allocations/requested bytes and exactly
226 native parse entries per 126 attempts (113 admitted × 2, 13 raw-limit
guards), with exact worker scaling. Default combined D GC allocation
requests rise ~4.4% (7,595.55 vs 7,278.43 article; 7,798.50 vs 7,438.79
discussion), attributable to metadata/selection work rather than more
native parse entries. Stage allocated-byte ratios and RSS near parity.

Aggregate-only artifacts independently checked against every trial row:
- `parallel-core-final-counted.jsonl` SHA-256 `bb2492471f257d384ce219082cdfca3ee7dc1406ba0fb02d93c3d5d4c10fc4e6`
- `parallel-core-final-normal.jsonl` SHA-256 `387fdeccb8cc6bbc45b5235745c3a2ed4597799993c679bb35c9dec680e76fae`
- `parallel-core-final-parity.json` SHA-256 `4c1c6eb8767b57fe1afd3ef4084203ce0a2031a112ae347acc15901c9f405376`

## Fixed full source-identity and structure options

Four modes on the same 126 development pages and same exact combined runtime, four complete balanced rotations. 10,080 ordinary and 10,080 counted attempts, eight exact full event-parity mode/worker comparisons. This separate run had substantial four-worker host contention; do not compare absolute latency to the core run.

| Mode | Runtime commit (short) | Actual registration/alias |
|---|---|---|
| combined-article | `da238f449150` | `metadata-article` |
| combined-article-all | `da238f449150` | `metadata-article-source-all` |
| combined-discussion | `da238f449150` | `metadata-discussion` |
| combined-discussion-all | `da238f449150` | `metadata-discussion-source-all` |

| Mode | Workers | p50 ms | p95 ms | docs/s incl verifier | peak RSS MiB | GC req/attempt | Lexbor bytes/attempt | native parses/attempt |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| combined-article | 1 | 1.264 | 5.618 | 441.3 | 83.8 | 7595.5 | 2,745,952 | 1.7937 |
| combined-article-all | 1 | 1.260 | 5.593 | 431.5 | 84.5 | 7605.5 | 2,745,952 | 1.7937 |
| combined-discussion | 1 | 1.507 | 6.247 | 405.4 | 84.2 | 7798.5 | 2,745,952 | 1.7937 |
| combined-discussion-all | 1 | 1.510 | 6.894 | 377.9 | 85.6 | 7808.7 | 2,745,952 | 1.7937 |
| combined-article | 4 | 2.767 | 48.871 | 359.9 | 124.9 | 7599.1 | 2,745,952 | 1.7937 |
| combined-article-all | 4 | 2.939 | 55.541 | 303.7 | 123.0 | 7608.7 | 2,745,952 | 1.7937 |
| combined-discussion | 4 | 3.979 | 75.727 | 222.5 | 124.6 | 7801.5 | 2,745,952 | 1.7937 |
| combined-discussion-all | 4 | 3.038 | 85.220 | 211.8 | 125.9 | 7812.3 | 2,745,952 | 1.7937 |

| Candidate/reference | Workers | matched p95 median (range) | matched throughput median | stage GC byte ratio | RSS ratio |
|---|---:|---:|---:|---:|---:|
| combined-article-all / combined-article | 1 | 1.063 (0.927–1.229) | 0.973 | 0.994 | 1.008 |
| combined-article-all / combined-article | 4 | 1.325 (0.834–1.624) | 0.869 | 1.004 | 0.984 |
| combined-discussion-all / combined-discussion | 1 | 1.078 (1.067–1.145) | 0.943 | 1.013 | 1.015 |
| combined-discussion-all / combined-discussion | 4 | 1.314 (0.461–2.010) | 0.911 | 0.994 | 1.026 |

All options remain opt-in. Their cost is measured separately from default
lanes. Matched p95 ratios ~1.06–1.08 single and ~1.31–1.33 four; the loaded
four-worker runs are variable. No extra native parse entries; stage GC
allocated-byte and RSS near parity. The explicit capability gain earns
review, not an automatic latency rejection threshold.

Aggregate-only artifacts independently checked against every trial row:
- `parallel-opt-final-counted.jsonl` SHA-256 `465f2f410157774833c48286b28cdbf6e363568c73651852f16e86432587b66d`
- `parallel-opt-final-normal.jsonl` SHA-256 `81446560b4fd135761d597ee293479110b7f9216f9627e43809ebc109673319e`
- `parallel-opt-final-parity.json` SHA-256 `4aee6a74245fa50420b077c185fffa6fee65a12e77691f3ac7df261658b41556`

The actual timed combined release source was `da238f449150a4e51cddb8a9651db7e4b961f421`.
Coordinator's final frozen `aa4d4b7` differs under `source/` only by ten
changed lines inside a `unittest` block in `html_semantic_split_stage.d`
(assertions/import); release behavior is identical. This was checked
independently with exact `git diff`, not assumed from commit labels.

## Direct raw-stage comparison against prior extraction runtime

Exact combined freeze `aa4d4b72d60068e8ec5c735970c7ba5a191eb280` vs prior
`40a4fa3`, same original 99 development pages as the previous direct raw
resource experiment. Six complete balanced rotations, 17,820 ordinary and
17,820 counted verified attempts, 12 exact full event-parity mode/worker
checks. All three structure flags together are distinct opt-in modes,
not enabled in ordinary defaults. No source metadata stage in this
comparison; the full V3 metadata→extract pipeline above is primary for
assessing source metadata work.

| Mode | Workers | p50 ms | p95 ms | docs/s incl verifier | peak RSS MiB | GC req/attempt | Lexbor bytes/attempt | native parses/attempt |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| prior-article | 1 | 0.264 | 4.020 | 714.9 | 104.0 | 2898.2 | 1,191,556 | 0.7980 |
| prior-discussion | 1 | 0.342 | 6.215 | 544.4 | 105.2 | 3089.0 | 1,191,556 | 0.7980 |
| combined-article | 1 | 0.245 | 4.261 | 664.4 | 105.8 | 2898.2 | 1,191,556 | 0.7980 |
| combined-discussion | 1 | 0.332 | 6.779 | 513.6 | 104.9 | 3089.9 | 1,191,556 | 0.7980 |
| combined-article-all | 1 | 0.271 | 7.205 | 541.2 | 103.5 | 2899.5 | 1,191,556 | 0.7980 |
| combined-discussion-all | 1 | 0.341 | 6.940 | 487.1 | 104.3 | 3091.3 | 1,191,556 | 0.7980 |
| prior-article | 4 | 0.388 | 32.670 | 595.6 | 131.8 | 2899.6 | 1,191,556 | 0.7980 |
| prior-discussion | 4 | 0.594 | 34.751 | 496.5 | 141.1 | 3090.6 | 1,191,556 | 0.7980 |
| combined-article | 4 | 0.475 | 39.250 | 482.3 | 128.7 | 2899.6 | 1,191,556 | 0.7980 |
| combined-discussion | 4 | 0.595 | 35.912 | 536.1 | 138.4 | 3091.6 | 1,191,556 | 0.7980 |
| combined-article-all | 4 | 0.473 | 31.475 | 598.7 | 114.2 | 2901.2 | 1,191,556 | 0.7980 |
| combined-discussion-all | 4 | 0.620 | 38.588 | 496.6 | 115.3 | 3092.5 | 1,191,556 | 0.7980 |

| Candidate/reference | Workers | matched p95 median (range) | matched throughput median | stage GC byte ratio | RSS ratio |
|---|---:|---:|---:|---:|---:|
| combined-article / prior-article | 1 | 1.118 (0.390–1.190) | 0.929 | 1.000 | 1.007 |
| combined-article / prior-article | 4 | 1.015 (0.688–1.829) | 0.890 | 1.001 | 1.016 |
| combined-discussion / prior-discussion | 1 | 0.970 (0.509–3.511) | 1.036 | 0.997 | 0.991 |
| combined-discussion / prior-discussion | 4 | 0.983 (0.641–1.530) | 1.036 | 1.007 | 0.986 |
| combined-article-all / combined-article | 1 | 1.691 (0.934–7.932) | 0.799 | 1.000 | 0.989 |
| combined-article-all / combined-article | 4 | 0.995 (0.532–1.203) | 1.088 | 1.000 | 0.941 |
| combined-discussion-all / combined-discussion | 1 | 1.073 (0.301–2.603) | 0.886 | 1.000 | 0.994 |
| combined-discussion-all / combined-discussion | 4 | 1.111 (0.389–1.534) | 0.893 | 0.997 | 0.903 |

Single-worker direct article p95 4.020→4.261ms, discussion
6.215→6.779ms (same-path prior→combined). Matched ratios 1.118× and
.970×; four-worker same-path matched 1.015×/.983× despite elevated
absolute p95 under contention. Full structure-only opt-in single p95
7.205ms article/6.940ms discussion, matched ratios 1.691×/1.073×
against the exact combined defaults. This is a measurable option cost
under the varied host load; no arbitrary veto on quality. The count
evidence shows exactly 79 native parse calls per 99 attempts in all six
raw-stage modes, with 20 raw-limit guards and exact worker scaling.

Aggregate artifacts verified against raw rows:
- `parallel-raw-final-counted.jsonl` SHA-256 `11d61fd524f8ed553a89c8ec8a01dcdcda76a695d779df5178cac06ae451407f`
- `parallel-raw-final-normal.jsonl` SHA-256 `0e851cf9e41d9ffa7e8b7a5607c32ea3b6cafabd483cdf49134397acc0e092d1`
- `parallel-raw-final-parity.json` SHA-256 `a5ab373b7c41200562ab2074a6755a73114ea3fa95e77a297cd21fc4b6be3928`

## Actual combined stage and copy profiles

Ten-second single-worker sampled paths from the exact `da238f4` release
runtime probe (runtime-identical to `aa4d4b7` as verified above). Raw path
used the 99 historical development cases; metadata pipeline paths used
the 126 article/mixed/fresh development cases. Do not compare raw vs
pipeline sample counts as a paired same-input timing claim. These
are approximate wall-stack observations only; no raw stack paths are kept.

| Phase | Raw independent discussion | Metadata→discussion | Metadata→discussion full options |
|---|---:|---:|---:|
| discussion_select | 608 | 458 | 272 |
| executor_other | 145 | 190 | 110 |
| legacy_article_select | 1,436 | 1,059 | 762 |
| markdown_render | 1,364 | 1,541 | 1,410 |
| materialize | 27 | 8 | 20 |
| metadata | 56 | 99 | 258 |
| parse_tree | 3,418 | 4,205 | 4,891 |
| shared_facts | 836 | 344 | 476 |
| total | 7,890 | 7,904 | 8,199 |

| Observed stack attribution | Raw discussion | Metadata→discussion | Full options |
|---|---:|---:|---:|
| Overlapping allocation-related | 1,908 | 2,880 | 1,913 |
| Overlapping copy/retention-related | 572 | 1,283 | 625 |
| Source metadata owning frame total | 0 | 2,573 | 2,838 |

Actual metadata→discussion parser samples 4,205, of which 2,432 under
an explicit source annotation owning frame; full options 4,891 parser
samples, 2,555 under source annotate. Sampled metadata, copy and allocator
conditions are approximate; exact instrumented native requests/parse
entry counts remain authoritative. Artifact
`parallel-combined-final-profiles.json` SHA-256 `ac1157838527dde318679f12b0fbd32d21a7f16ee25843add52718bf143a0b15`.

## Resource disposition

Across reference, provisional structure, selected structure, core,
full options and direct raw campaigns: 322,300 actual timed attempts
verified in total; every instrumented final mode had complete ordinary/
counted output parity. No accepted production runtime changes originated
in this performance lane. Additional metadata/structure capability has
measured resource cost, but standalone structure options have no clear
systematic allocation increase and combined same-path relative default
cost is modest on measured cohorts. Preserve explicit options and native
quality/ownership evidence; do not optimize by weakening substantive
retention or guessing metadata. No final-corpus access, release, merge,
or deployment.
