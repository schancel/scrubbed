# Independent extraction follow-up: actual executor resource evidence

Scope: the resource experiment, no candidate runtime changes. The performance
boundary is the compiled V3 job's real `runCompiledJob`, including parser,
selector, renderer, decision, metadata construction by the selected stage,
and child lineage materialization. The input Document/Content is prepared
before this timer, and the complete event replay digest is computed after it.
A separate real V3 ownership probe adds actual metadata and similarity
signature stages to verify downstream contracts. This is not a microbenchmark
of an alternative allocator or a proxy for content quality.

## Reproduction

Compile the same probe from each frozen runtime checkout using the same
compiler/options/archive:

```sh
ldc2 -O2 -gline-tables-only -preview=dip1000 -Isource -i \
  -of=/private/tmp/legacy /path/to/followup_resource_probe.d \
  "$HOME/repos/scrubd/.dub/lexbor/liblexbor_static.a"
```

For builds containing the experimental discussion stage, include
`-d-version=FollowupDiscussionStage`; its module initializes both opt-in
semantic and discussion stages. For the historical draft use
`-d-version=PriorSemanticStage` and `html-semantic-split`.

The four-way benchmark admits development-only manifests and strictly
requires all four mode labels. It hashes each chosen full input against its
manifest, hashes the ordered parser-visible byte slices, and records binary
identities. A complete balanced block rotates the four modes once through
each execution position. Each of 1 or 4 threads gets each selected input
exactly `cycles` times, with deterministic order. Each timed attempt verifies
the actual emitted content, metadata, ordered identities, quarantine/reject
reasons and parent/ordinal event provenance against a full-cohort replay
oracle. The cohort event digest must match across repeated trials and worker
counts. Only aggregates are printed.

```sh
C="$HOME/Library/Caches/scrubd-semantic-corpus-v1"
python3 experiments/html_semantic/followup_resource_evaluation.py "$C/labels/dev.json" \
  --mixed "$C/mixed-fixed/dev.json" \
  --mixed "$C/mixed-development-supplement-v1/dev.json" \
  --mixed "$C/real-mixed-development-annotations-v3/dev.json" \
  --mode legacy /private/tmp/legacy html-main-content-markdown \
  --mode article /private/tmp/article html-main-content-markdown \
  --mode discussion /private/tmp/discussion html-discussion-split \
  --mode combined /private/tmp/combined html-discussion-split \
  --cycles 4 --repetitions 4
```

`--baseline-only` explicitly accepts only a legacy mode for initial
measurement. The baseline from main `9781f21` is runtime-identical to v1.1.0
`806f404` (only release verification prose differs).

Resource figures are medians of trial-level p50/p95 and peak RSS. Candidate
relative metrics are paired by repetition; median and observed min/max ratio
are reported without misrepresenting four trials as a confidence interval.
Throughput
is wall throughput **including** the deterministic verifier and input copy;
the probe also reports the verifier time separately. Stage GC bytes measure
the per-thread GC allocation counter at the exact timed boundary. Full-loop
GC bytes include input creation/verification; GC cycles and pause time are
process-wide. LDC 1.43.0 does not support `-profile=gc`, and its public
`GC.Stats` does not expose allocation call count. The separate experiment-only
`followup_gc_counter.d` registers an instrumented subclass of the *same*
conservative collector, recording count-only thread-local public GC
allocation requests (malloc/qalloc/calloc), realloc requests, and extend
requests/successes. We validate event digest parity with the ordinary
collector; timings from the counted build do **not** enter the normal resource
assessment. The counters track the actual GC API requests, not physical
heap pages or live objects. The counted build also installs the pinned
Lexbor allocator callbacks before starting workers, delegates to identical
libc malloc/calloc/realloc/free, and records its per-thread requested bytes,
alloc/realloc/free calls at the same stage boundary. Lexbor requested bytes
include realloc request size, not net live memory growth; other C-library
allocations are not covered (process RSS includes all).

`followup_stack_profile.py` samples the same executable at the worker
executor boundary on Darwin; it reports exclusive stack samples classified
by actual nested function/module and overlapping allocation- and copy-related
sample counts. It excludes setup and main thread join wait. This is approximate
wall-stack attribution, not exact CPU time. It never treats recursive frames
as independent work invocations. Raw stack data is temporary/private and
only totals are published.

## Initial native measurement

Mac arm64, LDC 1.43.0. 99 previous development pages: 51 under 64 KiB,
28 from 64 KiB to 1 MiB, 20 exceeding 1 MiB (deliberately included raw-limit
guard cases). Includes 29 authored mixed and 10 real partial discussion
development cases, deduplicated by HTML hash. Ordered parser-input digest
`43af6aa1ffaca6ce971a6c2d0cc87a8f68061df2e3c1a6cde7e0065827c5ae0d`.
Initial baseline binary hash
`7027516f1ff3d069bcad9d2333f33c164f9eb832fe5d3d43fa54b0616a62bd06` (see local JSON aggregate for exact build digest).

| Baseline | p50 ms | p95 ms | docs/sec incl verifier | RSS MiB | stage GC B/doc |
|---|---:|---:|---:|---:|---:|
| 1 worker | 0.227 | 3.957 | 723 | 108.3 | 2,302,647 |
| 4 workers | 0.538 | 11.739 | 1,190 | 133.6 | 2,396,214 |

Each trial has 396 attempts per worker, 280 emits and 116 quarantines
per worker (zero rejections). All 7,920 timed attempts verified, with
identical output digest across trials/threads:
`ea2200abfd47680229a9817ec78d658e1e7d4d0f7ef407989332292cddf41f22`.

| Input size | single p50/p95 ms | four p50/p95 ms |
|---|---:|---:|
| <64 KiB | 0.063/1.804 | 0.214/5.744 |
| 64 KiB–1 MiB | 2.324/15.019 | 4.481/34.827 |
| >1 MiB (raw limit) | 0.001/0.003 | 0.001/0.012 |

A preceding run under concurrent host activity was substantially noisier:
single p95 20.693 ms, four p95 26.427 ms. This is why interleaved, paired
measurements at the same time on identical inputs are necessary; the
initial baseline alone cannot support a candidate slowdown assertion.

## Actual stage stack evidence

A separate ten-second one-worker stack sample on the same cohort:

| Phase | main baseline observations | historical semantic draft observations |
|---|---:|---:|
| Parse/tree | 4,882 | 3,313 |
| Legacy article selection | 2,123 | 1,486 |
| Shared semantic facts | 0 | 685 |
| Semantic discussion selection | 0 | 440 |
| Markdown rendering | 1,344 | 1,589 |
| Materialize | 0 | 32 |
| Metadata | 0 | 77 |
| Other executor | 241 | 150 |
| Total | 8,590 | 7,772 |

Baseline parse/tree consumed 56.8% of observed stage stacks, legacy selection
24.7%, rendering 15.6%. Historical semantic draft is `dadb70f` with the
reviewed runtime from previous experiment. This is not candidate perf
evidence and is not a reason to reintroduce a shared-facts/allocator
rewrite. Historical allocation-related stack sightings: baseline 1,864
versus draft 1,858; these are overlapping subsets of sampled paths, not
absolute allocation counts or causally comparable time measurements.

Reproduction:

```sh
python3 experiments/html_semantic/followup_stack_profile.py "$C/labels/dev.json" \
  /private/tmp/legacy html-main-content-markdown \
  --mixed "$C/mixed-fixed/dev.json" \
  --mixed "$C/mixed-development-supplement-v1/dev.json" \
  --mixed "$C/real-mixed-development-annotations-v3/dev.json" \
  --duration 10
```

## Independent ownership gate

`followup_ownership_probe.d` compiles and invokes the actual V3 chain
`html-metadata-annotate → html-discussion-split →
similarity-signature-annotate` against separately authored source-owned
comments with controlled mutation and an editorial-only legacy baseline.
It validates native canonical MinHash keys (not a simulated digest),
source order, different article/discussion IDs, stable parent/ordinal/child
identity across comment changes, deterministic replay, exact article bytes
and exact native MinHash versus legacy and across edits, changed discussion
bytes and native MinHash, retained source editorial metadata. The actual
configured extraction transform is also tested through cancellation before
and after an entire split, an invalid UTF-8 second source (only that input
quarantines), and a borrowed input backing overwritten on owner close.
Child content and encoded metadata must remain identical afterwards, even
after an explicit GC collection. Initial
discussion-only `025fa619592ecd35ac54201c0901028de1bcd45b` passed all checks.
Repeat this from frozen discussion/combined candidates.

The Python harness unit tests include strict cohort partition rejection,
mutation detection, deduplication, balanced schedules, equal attempts,
cross-trial output identity checks, sample tree attribution and a real native
one-/four-worker authored article plus oversized-input guard smoke. Run:

```sh
cd experiments/html_semantic
SCRUBD_FOLLOWUP_PROBE=/private/tmp/legacy \
  python3 -m unittest test_followup_resource_evaluation test_followup_stack_profile
```

10 tests passed after adding native counted-collector output and allocated-byte
parity. The accepted-candidate ablations and final reserve evidence are still
pending; this document does not claim accepted runtime changes.

## Allocation-request count experiment

Compile the same probe with an additional source import path to the perf
harness root and explicit instrumentation version:

```sh
ldc2 -O2 -gline-tables-only -preview=dip1000 -Isource -i \
  -d-version=FollowupAllocationProbe -I/path/to/perf/worktree \
  -of=/private/tmp/legacy-counted /path/to/followup_resource_probe.d \
  "$HOME/repos/scrubd/.dub/lexbor/liblexbor_static.a"
```

Pass `--gc-requests` to the runner with counted binaries; it adds the
`--DRT-gcopt=gc:scrubd-bench` runtime option and rejects a mismatched build.
No collector change is compiled into normal probes or production.
Baseline-only count run with 2 cycles/repetitions on the same 99 inputs:

| Workers | attempts/run | allocation requests/doc | realloc requests/doc | extend requests/doc | extend successes/doc |
|---|---:|---:|---:|---:|---:|
| 1 | 198 | 2,899.2 | 0 | 37.95 | 15.28 |
| 4 | 792 | 2,899.6 | 0 | 35.99 | 12.87 |

The additional Lexbor callback count run has exact equal per-attempt counts
at one and four workers: 128.53 malloc/calloc requests, 0.263 realloc
requests, 128.53 frees, and 1,191,557 requested bytes. Counted and ordinary
fixture output digest and D GC allocated-byte counter matched exactly.
Cohort event digest exactly matches the ordinary baseline across all counted
trials. Request counts are medians divided by equal trial attempts. Recount
the final four modes separately; do not mix instrumentation timings into
ordinary ablation speed/RSS judgments.

## Provisional separate-lane comparisons (not accepted candidates)

Each pair was executed interleaved in four balanced trials, same development
cohort and 4 cycles. Do not compare unrelated pair baselines: host load varied
substantially. All attempts replay-verified.

| Candidate pair | Workers | baseline/candidate p50 ms | baseline/candidate p95 ms | baseline/candidate docs/sec | RSS MiB baseline/candidate |
|---|---:|---:|---:|---:|---:|
| Initial discussion `025fa61` | 1 | .230/.295 | 7.207/10.928 | 482/419 | 110.4/109.7 |
| Initial discussion `025fa61` | 4 | .490/.679 | 16.694/17.214 | 939/887 | 142.5/156.8 |
| Article-only `84344ee` | 1 | .226/.240 | 6.958/6.801 | 535/484 | 108.8/108.7 |
| Article-only `84344ee` | 4 | .303/.269 | 43.308/42.340 | 448/459 | 146.0/143.7 |

Initial discussion stage increased per-document GC allocated bytes by about
5.5% (single and four-worker) while materially increasing emitted documents
(280→372 emits per 396 attempts). Article-only left emit/quarantine counts
unchanged, removed 0.26% of output bytes, and had essentially unchanged GC
bytes. The article-only p95 times do not show persuasive slowdown, given the
larger timing variation from host load. All timings are provisional.

The article-only mode of the native ownership probe verified stable root
document identity and exact editorial content and native MinHash when source
comments changed (and compared to a comment-free version). Passed on both
main and exact article-only candidate `84344ee3862d6742e554e5ad23b634e78e825b62`.
The discussion ownership probe retains stricter child lineage checks.

## Native CLI fanout/recovery gate

`check_followup_stage_cli.py` adapts the existing authored CLI checker to
the independent stage; it keeps a separate legacy-semantic mode (with its
existing omit contract). For the independent discussion stage it asserts a
substantive editorial marker rather than enforcing the semantic selector's
heading selection; it additionally compares exact plain-page Markdown to the
legacy article stage and verifies the unsupported omit option fails closed.
No private HTML or benchmark rows are used.

From frozen discussion candidate `025fa619592ecd35ac54201c0901028de1bcd45b`,
build the ordinary CLI and a separate local `ManifestCliHarness` binary:

```sh
dub build --compiler=ldc2 --build=release
cp scrubbed /private/tmp/discussion-cli
dub build --compiler=ldc2 --build=release --d-version=ManifestCliHarness
cp scrubbed /private/tmp/discussion-cli-manifest
python3 experiments/html_semantic/check_followup_stage_cli.py /private/tmp/discussion-cli \
  --stage html-discussion-split --manifest-hook /private/tmp/discussion-cli-manifest
```

Actual results on that initial frozen commit: split into separately owned
files without reader/editorial cross-contamination; ordinary overwrite
refusal; unsupported option refusal; exact no-discussion legacy output;
manifest replay and root committed state; journal replay; deterministic
crash after first child publication, ledger uncertainty then explicit retry
to same files; terminal side-output incompatibility rejected before output;
unsupported JSONL fanout refused without partial stdout; V4 HTML pass
preserved unchanged bytes, incompatible raw route refused. All gates
passed. The same adapted checker in historical `html-semantic-split` mode
passed the original option/omit, replay, crash, terminal, JSONL and V4
contracts. Repeat both on the exact combined candidate.

## Preliminary four-way resource comparison (superseded runtime)

Exact prospective runtime before independent-review corrections: main
`9781f210`, article `84344ee`, discussion `c667edc`, combined `109bcc0`.
Discussion-only includes the earlier additive selected-content source-node
provenance helper with its null mapping branch, but no ordinary article
mapping allocation or changed legacy selection policy. The combined runtime
adds the article patch to the same discussion revision.

8 ordinary balanced repeats, four complete cohort cycles per worker:

| Mode | Workers | p50 ms | p95 ms | docs/s incl verifier | RSS MiB |
|---|---:|---:|---:|---:|---:|
| Main | 1 | .218 | 3.008 | 852 | 108.2 |
| Article | 1 | .215 | 3.347 | 807 | 108.5 |
| Discussion | 1 | .270 | 4.934 | 708 | 109.9 |
| Combined | 1 | .275 | 5.000 | 687 | 109.9 |
| Main | 4 | .395 | 6.792 | 1757 | 130.8 |
| Article | 4 | .410 | 7.408 | 1694 | 145.1 |
| Discussion | 4 | .522 | 8.423 | 1580 | 148.4 |
| Combined | 4 | .514 | 8.425 | 1550 | 149.4 |

Matched block ratios: article p95 .98x single / 1.01x four; combined p95
1.63x single (observed range 1.43–1.91) / 1.20x four (.96–1.59);
combined throughput .84x / .88x, stage GC bytes +6%. The single-worker
increase is a real review trigger (~2 ms absolute), not evidence for
silently adopting the new stage as an ordinary default. Four counted
repeats with two cycles yielded exact ordinary/counting cohort digest parity.
GC requests/attempt were ~2,899 main, 2,898 article, 3,090 discussion,
3,089 combined. Lexbor requests/bytes were **identical in all four modes
and both worker counts**, consistent with one native parse, not two.
Combined emitted 376 children/396 attempts vs main 280 outputs/396 attempts,
with 104 vs 116 quarantines. Quality and ownership still require separate
evidence. These measurements precede correctness review repairs and are
not used as final accepted-candidate numbers.

## Rejected bounded discussion-absence preflight

Hypothesis: most ordinary news/web pages have no potentially recognized
discussion root. Avoid the full shared semantic facts plus selector passes
when no *necessary initial discussion evidence* is syntactically possible.
Prototype retained only on isolated branch `experiment/followup-perf-preflight`
commit `53aa82ed9c6eb5c666826bf3d065225c9cb0c843`, based on `109bcc0`.
Coordinator explicitly rejected integration after measurements.

Proof scope: the discussion-only initial loop has an early empty return
unless it sees direct schema/reply/marker evidence, an additional conventional
marker, an explicit forum post with source ID, or a linked feed / labelled
collection. Direct cue function reuses existing schema and marker lists,
additional marker and forum predicates are shared, and both linked collection
paths require at least one nonempty `data-parent-id` linked to a prior source
ID. Inline typed reply roots require direct reply flags. False positives
fall through to unchanged full analysis; this gate is used only with
parser-owned valid trees, whose bounds/preorder are already checked. The
test-only absence probe independently runs full analysis/selector on every
skipped input and asserts it emits no evidence/regions/limit failures.
42 native targeted modules passed, including authored cue tests.

Full prior dev + authored/real mixed input cohort, deduplicated by HTML hash:
8,918 attempts, 8,849 parsed, 7,502 proven absent (84.8%), 1,347 potential.
Mixed-heavy resource cohort had 79 parsed, 49 proven absent (62%).
Complete actual executor event parity across **all 8,918** inputs, including
ordered child/root identities, content, metadata and terminal reasons:
8,145 emits, 937 quarantines, 0 rejects, 52,239,533 emitted bytes in both
modes, aggregate ordered-batch digest
`7beccb099d0b21997569b150ab0af4d747d6cce0671113572b80d4021b8c81e5`.
No old/new final reserve was accessed.

Reproduce actual parity with the ordinary combined and prototype probes
compiled against their exact refs, using the same resource harness:

```sh
python3 experiments/html_semantic/verify_followup_output_parity.py \
  "$C/labels/dev.json" "$C/mixed-fixed/dev.json" \
  "$C/mixed-development-supplement-v1/dev.json" \
  "$C/real-mixed-development-annotations-v3/dev.json" \
  --baseline /private/tmp/combined --candidate /private/tmp/preflight
```

Six interleaved paired repetitions per mode/worker count, four cycles,
mixed-heavy cohort 99 pages and separately ordinary development
40 admitted-size pages:

| Cohort | Workers | preflight/reference matched p95 ratio | wall ratio | stage GC bytes ratio |
|---|---:|---:|---:|---:|
| Mixed-heavy | 1 | .969 (range .737–2.066) | .975 | .988 |
| Mixed-heavy | 4 | .995 (.601–1.077) | .943 | .988 |
| Ordinary | 1 | .824 (.461–1.856) | .898 | .987 |
| Ordinary | 4 | 1.007 (.638–3.304) | .932 | .986 |

Although the ordinary single-worker point estimates improved and event
parity was exact, mixed/concurrent latency gain was weak or absent, GC bytes
fell only ~1.2–1.4%, and host timing was variable. This did not establish a
sustained enough resource gain to earn maintaining another predicate coupled
to every future root-detector family. Reject rather than jeopardize recall
or broaden review scope. No classifier, arena or runtime rewrite proposed.
Further work would need a genuinely shared/fused traversal (not a duplicate
standalone detector) and fresh independent evidence.

## Final corrected exact-runtime resource ablation

The independent-review corrected runtime revisions measured here:

| Mode | Exact runtime | Stage |
|---|---|---|
| Legacy | `9781f210c10af8adc7ce6fde159676425d81dae3` | html-main-content-markdown |
| Article | `84344ee3862d6742e554e5ad23b634e78e825b62` | html-main-content-markdown |
| Discussion | `55941e137ea32cd8eff1e4b57eafa3628effc9bd` | html-discussion-split |
| Combined | `ddee73b14a59c09fbdea030ca51ee798b559fdb0` | html-discussion-split |

Same 99 private prior-development inputs and manifest identities; no final
reserve accessed. Ordinary 8 balanced repeats, 4 complete cycles per worker;
counted 4 balanced repeats, 2 cycles per worker. All 63,360 ordinary and
15,840 separately counted timed attempts individually replay checked. All
ordinary/counting event digests match for each mode and worker count. Raw
aggregate-only trial rows (input/output/binary digests and counts, no corpus
paths, text or individual records) are retained in:

- `experiments/html_semantic/evidence/followup-resource-normal.jsonl`, SHA-256 `1dc909c9e44a30691cac5c5337855ca108b9c05e9135b9c7aedfc145eb3aa16b`.
- `experiments/html_semantic/evidence/followup-resource-counted.jsonl`, SHA-256 `252f94acd16315fa210dc1228ae89a1c443f0a03bddcc2429b98f5cbb54a1b56`.

| Mode | Workers | p50 ms | p95 ms | docs/s incl verifier | peak RSS MiB | stage GC bytes/attempt |
|---|---:|---:|---:|---:|---:|---:|
| legacy | 1 | 0.258 | 4.184 | 672 | 107.4 | 2,302,647 |
| article | 1 | 0.262 | 4.113 | 705 | 109.2 | 2,302,170 |
| discussion | 1 | 0.303 | 6.363 | 571 | 109.2 | 2,443,892 |
| combined | 1 | 0.317 | 5.951 | 558 | 108.8 | 2,442,303 |
| legacy | 4 | 0.594 | 10.392 | 1211 | 146.7 | 2,413,902 |
| article | 4 | 0.526 | 9.281 | 1229 | 141.3 | 2,425,024 |
| discussion | 4 | 0.730 | 11.538 | 1161 | 148.9 | 2,564,602 |
| combined | 4 | 0.733 | 12.649 | 1083 | 144.2 | 2,555,922 |

Matched same-repetition relative metrics (median; observed min–max;
ratios below 1 for latency/RSS are reductions):

| Mode | Workers | p95 ratio | wall ratio | throughput ratio | RSS ratio |
|---|---:|---:|---:|---:|---:|
| article | 1 | 0.98 (0.82–1.44) | 1.00 (0.89–1.13) | 1.00 (0.88–1.13) | 1.01 (0.98–1.04) |
| discussion | 1 | 1.39 (1.22–1.80) | 1.17 (1.10–1.38) | 0.86 (0.73–0.91) | 1.01 (0.97–1.03) |
| combined | 1 | 1.40 (1.29–2.15) | 1.25 (1.08–1.79) | 0.80 (0.56–0.92) | 1.01 (0.98–1.03) |
| article | 4 | 0.96 (0.70–2.15) | 0.99 (0.77–1.43) | 1.01 (0.70–1.30) | 0.96 (0.81–1.07) |
| discussion | 4 | 1.18 (0.79–1.62) | 1.08 (0.82–1.45) | 0.92 (0.69–1.22) | 1.03 (0.95–1.08) |
| combined | 4 | 1.20 (0.99–1.65) | 1.11 (1.00–1.49) | 0.90 (0.67–1.00) | 0.98 (0.93–1.11) |

Input-size stratification (p95 ms, trial medians; large input is an
intentional raw-limit guard bucket, not successful large-document extraction):

| Mode | Workers | <64KiB | 64KiB–1MiB | >1MiB guard |
|---|---:|---:|---:|---:|
| legacy | 1 | 1.827 | 13.616 | 0.004 |
| article | 1 | 1.944 | 13.599 | 0.004 |
| discussion | 1 | 2.240 | 16.637 | 0.004 |
| combined | 1 | 2.232 | 17.365 | 0.004 |
| legacy | 4 | 4.642 | 30.891 | 0.029 |
| article | 4 | 4.261 | 28.604 | 0.022 |
| discussion | 4 | 4.649 | 29.680 | 0.017 |
| combined | 4 | 5.486 | 32.170 | 0.020 |

Event shape per ordinary single-worker (396 input attempts in each trial;
split mode can emit more than one event per input):

| Mode | emits | quarantines | rejects | total output bytes |
|---|---:|---:|---:|---:|
| legacy | 280 | 116 | 0 | 1,884,384 |
| article | 280 | 116 | 0 | 1,879,512 |
| discussion | 376 | 104 | 0 | 2,036,692 |
| combined | 376 | 104 | 0 | 2,031,820 |

Actual allocated-request counts are from separately instrumented native/GC
builds with exact output digest parity, not inferred from sampled stacks.
D GC allocation/extend methods count requests, not live objects; Lexbor
requested bytes include realloc request sizes.

| Mode | Workers | GC alloc req/attempt | GC extend req/attempt | Lexbor alloc req/attempt | Lexbor req bytes/attempt |
|---|---:|---:|---:|---:|---:|
| legacy | 1 | 2,899.2 | 37.96 | 128.525 | 1,191,556 |
| article | 1 | 2,898.2 | 37.89 | 128.525 | 1,191,556 |
| discussion | 1 | 3,090.0 | 54.20 | 128.525 | 1,191,556 |
| combined | 1 | 3,089.0 | 54.16 | 128.525 | 1,191,556 |
| legacy | 4 | 2,900.4 | 33.06 | 128.525 | 1,191,556 |
| article | 4 | 2,899.4 | 32.58 | 128.525 | 1,191,556 |
| discussion | 4 | 3,091.4 | 48.55 | 128.525 | 1,191,556 |
| combined | 4 | 3,090.3 | 49.11 | 128.525 | 1,191,556 |

Median ordinary process-wide GC activity (full timed loop, including
verification/setup per attempt; not stage-only pause attribution):

| Mode | Workers | GC cycles | GC pause ms | summed verifier wall spans ns |
|---|---:|---:|---:|---:|
| legacy | 1 | 19.0 | 4.881 | 2,018,800 |
| article | 1 | 19.0 | 4.911 | 1,964,200 |
| discussion | 1 | 20.0 | 4.824 | 5,900,700 |
| combined | 1 | 20.0 | 4.304 | 5,592,650 |
| legacy | 4 | 81.5 | 59.137 | 23,514,350 |
| article | 4 | 84.0 | 54.438 | 29,310,200 |
| discussion | 4 | 81.0 | 55.227 | 50,707,500 |
| combined | 4 | 84.0 | 61.317 | 56,926,750 |

Interpretation: article-only has no attributable resource regression in
matched trials. The combined explicit discussion capability adds ~6% stage
allocated GC bytes and ~6.5% GC allocation requests; native Lexbor alloc,
realloc, free request counts and requested bytes are identical across all four
modes. Source inspection confirms exactly one parse and legacy editorial
selection in the independent path, with an additional shared structural
analysis, discussion ownership selection, and projection/remapping only
where a thread is recovered. Native parse is not repeated; the experimental
semantic article ranker is not adopted. The remaining overhead is additional
D ownership/selection/metadata work, not another parser.

Combined ordinary p95 increases from 4.184 to 5.951 ms at one worker and
10.392 to 12.649 ms at four, matched p95 ratios 1.40x and 1.20x. Both are
review triggers. These absolute additions (~1.77/2.26 ms), measured extra
throughput cost, and substantial independent discussion capability should
be traded explicitly; keep the stage opt-in and the ordinary legacy path
unchanged. Do not imply discussion extraction is free. The additional
preflight and earlier facts-only experiments did not earn integration.

## Final corrected actual stage stack and copy profiles

Ten-second single-worker samples on the same 99-page resource cohort,
same exact binaries as the ordinary four-way comparison. Aggregate-only
profile artifact (no raw stack paths/records):
`experiments/html_semantic/evidence/followup-stage-profiles.json`, SHA-256 `edb4e5718ba141aee144ec51c3de398346dbd70ad1141b37569b9fb9314ab3af`.

| Phase | Legacy | Article | Discussion | Combined |
|---|---:|---:|---:|---:|
| parse_tree | 3,348 | 3,467 | 3,532 | 3,136 |
| legacy_article_select | 1,511 | 1,817 | 1,551 | 1,300 |
| shared_facts | 0 | 0 | 712 | 741 |
| discussion_select | 0 | 0 | 792 | 929 |
| markdown_render | 2,093 | 2,674 | 1,439 | 1,648 |
| materialize | 0 | 0 | 26 | 32 |
| metadata | 0 | 0 | 54 | 35 |
| executor_other | 222 | 121 | 140 | 241 |
| total stage observations | 7,174 | 8,079 | 8,246 | 8,062 |

Overlapping sampled allocator/copy paths (not exact invocation count/time):

| Mode | allocator-related observations | copy/retention-related observations |
|---|---:|---:|
| legacy | 2,916 | 1,542 |
| article | 2,879 | 1,408 |
| discussion | 1,759 | 656 |
| combined | 2,323 | 828 |

Combined shared facts and discussion selection together account for
1,670/8,062 (20.7%) actual stage-stack observations. Parsing and D-owned tree
construction still account for 38.9%, legacy selection 16.1%, Markdown
20.4%. These are approximate wall-clock samples during a loaded host, not
precise phase latencies. The separate exact request-count experiment is
the allocation authority. Source-owned projection/remapping and copied
output ownership are required for the split; extra raw parsing is not.
The data does not justify a slab/arena or fused architecture rewrite in
this follow-up; a sound no-thread preflight was measured and rejected.

## Final corrected actual ownership and CLI compatibility

Exact independent discussion `55941e137ea32cd8eff1e4b57eafa3628effc9bd`
and combined `ddee73b14a59c09fbdea030ca51ee798b559fdb0` both passed the
independently authored actual V3 metadata→extraction→native similarity
signature ownership probe: exact article bytes and canonical 64-lane native
MinHash against clean legacy and changed comments, changed discussion bytes
and signatures, retained editorial source metadata, separate/stable child
identity and lineage, deterministic replay, cancellation before/after an
entire source fanout, a malformed next source quarantining without changing
the committed prior children, and retained child content+encoded metadata
after borrowed input backing was overwritten by the release callback and
GC collected. The combined candidate additionally reran the probe with an
explicit assertion of source-root order (article ordinal 0, discussion
ordinal 1). Main and article-only candidate also passed native MinHash and
visible article mutation invariance, with stable root identity. All 12
resource/evaluator/profile/native harness tests passed with the ordinary
and counted main probes supplied.

From the exact combined runtime, both full `dub build --compiler=ldc2
--build=release` and separate `--d-version=ManifestCliHarness` builds passed.
Local ordinary artifact SHA-256
`c6bd9294f9fcbfb0fe02e0a3c8628f11226a0591c37ffde15880eda9aa1483c7`;
local hook artifact SHA-256
`8f4ea6804929ecb471c3d87174b40f7b0e74fe002624bf780fe0c8f9e1c18583`.
These are test builds, not published artifacts or a release.

`check_followup_stage_cli.py` passed **both** opt-in independent
`html-discussion-split` and historical `html-semantic-split` modes against
the exact combined ordinary/hook pair:

- separately owned editorial and discussion files, no cross-contamination;
  exact no-discussion legacy output for the independent stage;
- ordinary overwrite refusal and stage-specific option contract;
- manifest and error-journal replay to identical bytes;
- deterministic crash after first child publication, uncertain local
  ledger state, explicit manifest retry into identical committed children;
- terminal side output guard and JSONL refusal before partial stdout;
- V4 HTML pass preserves bytes and incompatible route refuses fanout.

This evidence is separate from corpus quality and final-reserve evaluation.
It does not authorize a default stage change, release or downstream deploy.
