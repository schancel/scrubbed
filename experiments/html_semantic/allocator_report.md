# Semantic extraction scratch allocation experiment

## Scope and contract (Tier 3 if used at a production boundary)

This is an offline prototype, not a runtime dependency or a recommendation to
replace the existing D-owned flat tree. The base is Scrubbed source
`9781f21`, and only this experiment directory is modified. Existing parser,
Lexbor ownership, document/sink contracts and default extraction are unchanged.

Compared allocation strategies over the same feature-like reduction:

- **Append**: two D GC appenders, incrementally accumulating fact arrays.
- **Exact**: two exact-length D GC arrays, with a block-count prepass.
- **Arena**: exact-length reservation in a private worker malloc region,
  reused below a 512 KiB high-water cap, same block-count prepass.
- **Grow fresh**: a checked offset-based bump allocator, geometric growth,
  explicitly copying the old region on resize, freed after each document.
- **Grow reuse**: same offset-based allocator, retaining at most 512 KiB
  between documents; larger regions are freed.

All use the actual existing parser and flat tree. The representative POD
layout is 48 bytes per node (matches foundation's SemanticNodeFacts layout),
32 bytes per block (matches the block lane's SemanticBlock layout), and 48
fixed-size result features. The operation computes ownership-like parent
indices, subtree ends, depths, visible/link byte totals, counts, and block
flags, then reduces every field to a returned by-value feature vector and
fingerprint. It is a layout/workload surrogate, not the exact production
semantic classifier or region selector; it does not measure rendered content
or language model quality. The user-facing stage and output-cap enforcement
remain outside this experiment, so no claim is made about their performance.

The arena is private to one worker, noncopyable, and never retains strings or
GC-managed pointers. Typed views are temporary across growth; only offset,
length and generation handles survive relocation. Reusable state resets after
all consumers finish; generation mismatch invalidates stale handles even
after reuse. Checked bounds include alignment, multiplication/offset
overflow, 65,536 nodes, 8,192 blocks, 8 MiB absolute arena cap, 512 KiB
retained cap. The actual maximum requested fact bytes are 3,407,872
(48×65,536 + 32×8,192), rounded to at most 4 MiB by growth. During growth the
old and new allocations can temporarily coexist; this is included in process
RSS, not the capacity-only high-water counter. Allocation failure leaves
existing live handles valid; failure returns no feature output. No GC is
disabled, no source tree escapes into scratch, and the benchmark exports
only aggregate metrics.

**Acceptance:** identical pass/fail, exact returned feature arrays and
fingerprints on all compared pages and across concurrent workers. Reject
arena adoption over ordinary preallocated arrays unless sustained mixed-size
pipeline p95 and/or RSS/throughput materially improve (roughly 10%, with no
opposing material regression). A scratch-only reduction is evidence of
potential, not sufficient for adoption. The current source contracts stay
unchanged even if this prototype wins; separately reviewed integration
would be required.

## Reproduction

Build on the canonical parser's existing Lexbor static library:

```sh
ldc2 -O2 -unittest -Isource -i -of=/tmp/allocator-unit \
  experiments/html_semantic/allocator_probe.d /absolute/path/to/liblexbor_static.a
/tmp/allocator-unit
python3 experiments/html_semantic/allocator_benchmark_test.py

ldc2 -O2 -Isource -i -of=/tmp/allocator-probe \
  experiments/html_semantic/allocator_probe.d /absolute/path/to/liblexbor_static.a
/tmp/allocator-probe lookup 8192 512
python3 experiments/html_semantic/allocator_benchmark.py /tmp/allocator-probe \
  /private/dev-manifest.json --workers 4 --documents 2000 --repeats 3
```

Driver accepts exclusively development manifests, deduplicates path inputs,
chooses up to twelve seeded samples per size bucket (<16 KiB, <64 KiB,
<256 KiB, <1 MiB, ≥1 MiB), and shuffles once. The last bucket deliberately
exercises default 1 MiB parser rejections (not a naturally weighted traffic
distribution). Input bytes are read outside the timed interval. Each worker
reparses every page; analysis-only and complete in-process parse+analysis
times are separate. A canonical exact-mode by-value result is precomputed
outside timing for each input and asserted on every processed document.
Fresh process per trial and rotated trial orders; OS peak RSS is measured
with `/usr/bin/time`, including loaded inputs, GC and Lexbor. D runtime
per-thread allocated-byte counts include actual GC overhead but exclude
manual malloc; GC collection/pause deltas are global process metrics during
the timed period. Appender capacity-growth event/byte counts and an upper
estimate of copied bytes are **not** actual allocator calls or copy
instrumentation (in-place growth may occur). Exact mode counts the array
allocation requests; manual malloc count/bytes/copies are directly tracked.
High-water sums are per-worker maxima, not simultaneous process peaks.

The lookup microbenchmark uses 8,192 fixed records and a deterministic
pseudo-random order. Each timed loop runs 4,194,304 checked lookups; three
balanced orders compare direct typed array indexing, checked generation
offset handles, and a generic table of handles. It isolates lookup cost
without parsing; same digest required for all measurements. No private
article text, URLs, source paths or corpus files are committed.

## Results

Host: macOS arm64 Apple M5, LDC 1.43.0 (DMD 2.113.0), optimization level
2 with assertions enabled. Source manifest SHA-256
`b6b32a1d688337241bc38f9a2e223c53498a37264f5d5c1e3c5df74edc27f79f`;
ordered input-content SHA-256
`289043e65d1a5704dfac4d73e7833cee012d719773d0fee21cafa1b35b68c611`.
60 distinct paths, 12 per size bucket, no validation/final reserve accessed.
An early multithread trial captured a loop-local worker index in a shared
D closure: adding per-worker assertions reproduced failure on an authored
fixture. It was **discarded**, then repaired with one factory invocation
per worker and independently asserted worker result cardinalities. No numbers
from that invalid run are used here. The fixed unit test exercises four
independent workers; the measured workload checks each worker's result
count and exact per-page result.

### Four workers, 2,000 documents each

Each of three fresh-process trials: 8,000 attempts (6,401 accepted, 1,599 rejected), exact result identity across all policies. Timings and memory below are medians; wall range reveals concurrent host variation.

| Policy | Wall s (range) | Docs/s | Analysis p50/p95 µs | Pipeline p50/p95 µs | Peak RSS MiB | GC cycles / pause ms |
|---|---:|---:|---:|---:|---:|---:|
| append | 5.858 (5.819–6.093) | 1365.6 | 80/381 | 1253/10574 | 152.2 | 171/116.37 |
| exact | 6.503 (5.762–8.590) | 1230.1 | 54/305 | 1235/11710 | 168.9 | 128/91.19 |
| arena | 6.236 (5.977–6.707) | 1282.9 | 47/294 | 1215/11295 | 155.2 | 110/95.28 |
| growfresh | 6.582 (6.108–6.601) | 1215.5 | 47/265 | 1212/11087 | 185.0 | 108/82.64 |
| growreuse | 7.344 (5.685–14.032) | 1089.3 | 41/277 | 1177/14304 | 171.0 | 109/90.40 |

| Policy | Scratch GC MiB | Total GC MiB | GC array events | Logical request MiB | Arena malloc count / MiB | Arena copy MiB | Sum worker peak / retained peak MiB |
|---|---:|---:|---:|---:|---:|---:|---:|
| append | 1378.5 | 7414.6 | 94479 | 2274.2 | 0/0.0 | 0.0 | 0.00/0.00 |
| exact | 704.2 | 6563.4 | 12802 | 681.9 | 0/0.0 | 0.0 | 0.00/0.00 |
| arena | 0.0 | 5758.5 | 0 | 0.0 | 809/237.8 | 0.0 | 3.31/1.48 |
| growfresh | 0.0 | 5879.5 | 0 | 0.0 | 7200/1058.8 | 97.9 | 4.00/0.00 |
| growreuse | 0.0 | 5617.2 | 0 | 0.0 | 674/260.0 | 17.1 | 4.00/2.00 |

Appender estimated maximum copied bytes: 1401.4 MiB (not measured copy traffic).

### One worker, 1,000 documents

Each of three fresh-process trials: 1,000 attempts (799 accepted, 201 rejected), exact result identity across all policies. Timings and memory below are medians; wall range reveals concurrent host variation.

| Policy | Wall s (range) | Docs/s | Analysis p50/p95 µs | Pipeline p50/p95 µs | Peak RSS MiB | GC cycles / pause ms |
|---|---:|---:|---:|---:|---:|---:|
| append | 2.486 (1.231–2.905) | 402.3 | 46/290 | 690/7975 | 85.5 | 27/4.39 |
| exact | 1.963 (1.285–3.999) | 509.3 | 44/280 | 689/7274 | 80.9 | 27/4.45 |
| arena | 2.183 (1.606–4.311) | 458.1 | 41/267 | 696/8048 | 83.3 | 27/6.05 |
| growfresh | 1.988 (1.959–4.034) | 503.1 | 40/250 | 689/7470 | 78.7 | 27/6.43 |
| growreuse | 3.020 (2.568–3.886) | 331.1 | 40/308 | 700/14671 | 80.8 | 27/4.90 |

| Policy | Scratch GC MiB | Total GC MiB | GC array events | Logical request MiB | Arena malloc count / MiB | Arena copy MiB | Sum worker peak / retained peak MiB |
|---|---:|---:|---:|---:|---:|---:|---:|
| append | 156.9 | 715.9 | 11792 | 281.7 | 0/0.0 | 0.0 | 0.00/0.00 |
| exact | 87.7 | 655.3 | 1598 | 84.9 | 0/0.0 | 0.0 | 0.00/0.00 |
| arena | 0.0 | 587.9 | 0 | 0.0 | 99/29.2 | 0.0 | 0.83/0.37 |
| growfresh | 0.0 | 587.9 | 0 | 0.0 | 897/131.6 | 12.1 | 1.00/0.00 |
| growreuse | 0.0 | 587.9 | 0 | 0.0 | 82/31.8 | 2.2 | 1.00/0.50 |

Appender estimated maximum copied bytes: 173.4 MiB (not measured copy traffic).

### Handle lookup overhead

| Access strategy | Median µs / 4,194,304 lookups | Approx ns per lookup | Relative to typed index |
|---|---:|---:|---:|
| Typed array index | 4,957 | 1.18 | 1.00× |
| Checked offset + length + generation | 5,837 | 1.39 | 1.18× |
| 24-byte generic handle-table entry | 8,551 | 2.04 | 1.73× |

All three orders/strategies returned equal digest. This uses a warmed
8,192-record footprint, deterministic pseudo-random indices, and optimized
compiled loops; absolute nanoseconds are hardware/cache specific rather than
a prediction for arbitrary graph lookups. A generic handle table adds a
dependent load and extra storage; direct typed offsets are preferable when
records are contiguous. Resolve stable spans once between growth points
rather than adding a handle lookup to every traversal operation.

### Decision

Keep exact-size contiguous D allocations as the initial runtime policy.
Eliminating scratch GC accounting is real, and appenders incur considerable
extra logical growth, but the full parse+analysis pipeline is dominated by
parser work. Four-worker exact-reserve arena improves median pipeline p95
only 3.5%, throughput 4.3%, and RSS 8.1% versus exact GC allocation. Grow-on-
demand has no repeatable material advantage: fresh growth copies about
98 MiB of live-prefix bytes over 8,000 attempts and increases RSS; reuse
reduces copy volume and allocation events but has materially worse median
p95 in the noisy concurrent trial. Exact reserve avoids all growth copies.
The single-worker comparison similarly lacks clear material full-pipeline
benefit. Wall ranges are broad in the shared development environment, so
this is not proof every arena would always be slower.

Reject production allocator integration on this evidence; preserve the
reproducible experiment for future actual semantic-stage profiling. If
profiling finds many small independently sized scratch allocations or
unknown-cardinality regions dominate, consider this bounded per-worker
region with offset handles, or a simpler reusable typed vector, behind a
separate reviewed contract. No global GC policy, parser caps, public CLI,
content identity, or release changed.

Gates: four D unit modules passed, including alignment, max block/node
and parser limits, overflow, forced allocation failure, retained memory,
UTF-8/malformed HTML, duplicate result parity, generation/lifetime and
four-thread isolation. Two Python tests passed (development-only selection
and parity failure). The benchmark's per-input exact result checks were
enabled in all 15×8,000 + 15×1,000 measured attempts.
