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
