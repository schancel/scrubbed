# Facts-only semantic analysis ablation

**Reject runtime integration** on measured effect. Preserve the prototype on
its isolated experiment ref for reproducibility, not as a production
dependency. No content-selector, CLI, model schema, or default changes.

Base: `0fd086eb25a9138f2533a6c52de9763133a5c89c`; existing feature contract
`scrubbed.semantic-dom.v1`. The experimental
`analyzeSemanticHtmlFacts(tree)` uses a compile-time specialization of the
same implementation and produces the same node facts, validity and bounds.
Page slots are deliberately nonfinite, `hasPageVector=false`; the native
classifier fails closed on nonfinite input. Full analysis retains exactly
its existing feature vector. No extra per-node memory or traversal.
The alternate specialization omits page-only aggregate counters, OG/language
evidence, repeated-sibling evidence, prose-region proxies, and normalization.
All flags, visibility, scope IDs, factual sibling/child counts, text/paragraph
counts, subtree bounds, and parser/manual-tree checks remain unchanged.

## Method

Fixed development manifest SHA-256
`ffa311842b512a01aebce2b5533e0c296a9462511d9bd24dc1b890a471dddc29`.
One parse per input; warm both methods; six timed calls per method with
alternating order; compare exact facts and raw struct-array bytes after
every measured pair. Aggregate p50/p95 over each input's median. Native
assertions enabled. Mac arm64, LDC 1.43.0, -O3. Full feature probe compiled
separately for baseline and candidate; compare entire ordered JSONL bytes
per batch, including parser rejections. No validation or final input.

## Results

| Workload | Accepted / attempted | Full p50 | Facts p50 | Full p95 | Facts p95 |
|---|---:|---:|---:|---:|---:|
| Feature analysis alone | 8,820 / 8,889 | 143.425 µs | 134.800 µs | 539.600 µs | 512.550 µs |
| Initial analysis + shared selector overload | 1,191 / 1,200 | 257.350 µs | 247.300 µs | 1,155.800 µs | 1,103.350 µs |

Full analysis node-fact field and byte parity passed for every accepted
input. Full feature-probe JSONL output was identical to baseline for every
attempted input. Seeded selector subset sampled with Python
`random.Random(20261205).sample(rows,1200)`; each selector result (regions,
status, owned trees, source-node maps, block/reply fields) was compared as
a value for exact equality. The existing selector overload consumes either
analysis; its internal retained-subtree analyses were intentionally left
unchanged.

Feature-only gains are 6.0% median and 5.0% p95. Selector gain is 3.9%
median and 4.5% p95 before parsing. The largest analysis bucket had only 20
pages; p95 fell 8.8%. Smaller buckets were in the same several-percent
range. Measurements are noisy on a shared local host and do not establish
full pipeline or concurrent-worker gains. The modest speedup does not earn
the additional template branching and alternate API (roughly 10% sustained
pipeline/resource gain would be material). Keep one full analysis path;
revisit only if profiling establishes a real bottleneck.

## Reproduction

From prototype worktree, with the existing parser's Lexbor archive:

```sh
ldc2 -O3 -Isource -i experiments/html_semantic/facts_only_probe.d \
  "$LEXBOR_STATIC_LIBRARY" -of=/tmp/facts-only-probe
python3 experiments/html_semantic/facts_only_benchmark.py \
  --probe /tmp/facts-only-probe --dev "$PRIVATE_DEV_MANIFEST" \
  --baseline-feature "$BASE_FEATURE_PROBE" \
  --candidate-feature "$CANDIDATE_FEATURE_PROBE"
ldc2 -O3 -d-version=SemanticSelectorBenchmark -Isource -i \
  experiments/html_semantic/facts_only_probe.d "$LEXBOR_STATIC_LIBRARY" \
  -of=/tmp/facts-only-selector-probe
python3 experiments/html_semantic/facts_only_benchmark.py \
  --probe /tmp/facts-only-selector-probe --dev "$PRIVATE_DEV_MANIFEST" \
  --selector --sample 1200
```

The full feature probes are built from their respective revisions as
described in `feature-schema.md`. Five native test modules passed, including
explicit malformed/empty tree, multilingual, visibility and metadata
fact-equivalence cases.
