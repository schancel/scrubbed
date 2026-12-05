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
