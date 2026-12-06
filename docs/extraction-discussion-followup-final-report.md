# Independent article extraction and discussion recovery: final report

**Disposition:** retain the separately reviewed article improvements for explicit
acceptance; keep `html-discussion-split` experimental and opt-in. Do not use the
current discussion quality as the basis for a production FairGazette reader-
reaction summary. Neither existing default nor production deployment is changed.

- Tracker [#668](https://github.com/schancel/scrubbed/issues/668); draft integration
  [#669](https://github.com/schancel/scrubbed/pull/669), not merged.
- Legacy `9781f210c10af8adc7ce6fde159676425d81dae3`, runtime of v1.1.0.
- Reviewed standalone article `84344ee3862d6742e554e5ad23b634e78e825b62`.
- Reviewed standalone discussion `55941e137ea32cd8eff1e4b57eafa3628effc9bd`.
- Exact combined frozen runtime `ddee73b14a59c09fbdea030ca51ee798b559fdb0`.
- [Ledger](extraction-discussion-followup-ledger.md) and scoped reports:
  [article](followup-article-experiment.md), [discussion](independent-discussion-experiment-report.md),
  [corpus](../experiments/html_semantic/followup-corpus.md),
  [four-way validation](../experiments/html_semantic/followup-prospective-validation.md),
  [sealed final](../experiments/html_semantic/followup-frozen-final.md),
  [performance](extraction-followup-performance.md),
  [opt-in usage](html-independent-discussion-split.md).

## Quality: independent validation and sealed final

The four modes evaluate identical inputs and the actual V3 stage output, with
missing editorial documents scored as zero. See separate reports for all
precision/recall/micro/structure/metadata strata, confidence intervals, raw
hashes and the complete-visible thread metric's scope.

| Editorial visible Markdown macro F1 | Legacy | Article-only | Discussion-only | Combined |
|---|---:|---:|---:|---:|
| Independent validation, 952 articles/193 domains | 83.7279% | 84.9985% | 84.0706% | 85.3412% |
| Fresh sealed final, 607 articles/31 domains/11 unused languages | 72.0747% | 73.1677% | 72.0747% | 73.1677% |
| Fresh mixed editorial, 4 bodies | 99.1025% | 99.1025% | 99.1025% | 99.1025% |

Validation combined gain +1.6134pp, domain-clustered interval
[+0.2258,+3.6086]pp. Final article-only/combined gain +1.0930pp, interval
[-0.0287,+3.2869]pp: **includes zero**; one additional abstention and a small
Lao subgroup decline. Final micro F1 87.7326→88.0913%; ordered retained blocks
4,412→4,448/8,275; low-precision (<10%) nonempty outcomes 79→72. Historical
four-way validation reports byte-identical after review repairs and final
freeze. Final was opened once and not used for tuning.

| Complete visible discussions | Validation: 15 pages, 38 replies | Final: 8 captures, 15 replies |
|---|---:|---:|
| Body-evidenced regions, candidate | 3/5 | 3/7 |
| Identified structured replies, legacy→candidate | 0→33/38 | 0→5/15 |
| Candidate emitted replies | 35 | 7 |
| Structured body macro F1 | 46.10% | 41.24% |
| Known authors exact | 24/37 | 5/15 |
| Machine timestamps exact | 1/3 | 2/12 |
| Known parent relationships exact | 32/37 | 2/8 |
| Strict body exact | 0/38 | 0/15 |
| Form-only false regions, legacy auxiliary→candidate | 10/10→0/10 | 1/1→0/1 |
| Known incorrect-present author/date, invalid topology, visible marker contamination | 0 measured | 0 measured |

Legacy auxiliary is the plain library comments return, not a structured
child. Fresh attached article replies identified 4/4, but standalone forum
recall only 1/11; three English-language publisher families and wide paired
interval [0,+80]pp for structured body F1 mean this is exploratory, not broad
reliability. Zero measured marker contamination is not proof of perfect
ownership. The stricter native ownership and actual fingerprint tests are
separate from these quality estimates.

No metadata improvement is demonstrated on the final article reserve. Strict
known matches: titles 381/607, authors 18/302 and publication date 0/607
(literal dates may differ in format; no semantic equivalence claim). On the
four mixed editorial pages, rich structure counts unchanged; table and row
structure 0/3 and 0/359 despite retained visible text. Other layout/language
limitations appear in the scoped report. No final-case tuning is authorized.

## Evidence and reviewed changes

Article: page footer selection and hidden metadata fences retained. Three
subthreshold rounds followed the first meaningful gain; typed articleBody
ranking and chrome-adjusted density candidates rejected. Discussion: eleven
substantive rounds, with meaningful blinded gains through R6 and five
consecutive subthreshold rounds thereafter; an h-card experiment rejected.
Post-convergence independent review found and verified structured article/forum
coexistence, explicit modification versus posting date, invalid explicit parent
and typed foreign JSON-LD graph issues. Corrections were independently
reproduced, targeted-tested, and replayed before freezing. Evaluation review
also found and repaired visible Markdown scoring, topology credit, region
correspondence, private diagnostics and sealed admission integrity. No final
record-level data were exposed.

Native full suite at exact combined runtime: 106 modules passed. Separate
legacy, article and discussion candidates retained remotely. Authored and
actual executor tests verify child identity, replay, cancellation, malformed
source isolation, retained child ownership after original backing release,
and article bytes/native MinHash invariance when discussion text changes.
See performance report for exact timing and CLI/manifest gates.

## Actual native performance

Same 99 size-stratified development/mixed pages, balanced ordinary and
separate instrumented allocation trials. Median trial-level figures:

| Mode | 1 worker p50/p95 ms | 4 workers p50/p95 ms | docs/s 1/4 incl verifier | peak RSS MiB 1/4 |
|---|---:|---:|---:|---:|
| Legacy | 0.258/4.184 | 0.594/10.392 | 672/1211 | 107.4/146.7 |
| Article | 0.262/4.113 | 0.526/9.281 | 705/1229 | 109.2/141.3 |
| Discussion | 0.303/6.363 | 0.730/11.538 | 571/1161 | 109.2/148.9 |
| Combined | 0.317/5.951 | 0.733/12.649 | 558/1083 | 108.8/144.2 |

Combined matched-trial p95 ratios 1.40× single and 1.20× four; absolute
median increases 1.77ms and 2.26ms. This exceeds the 10% review trigger and
is not a zero-cost capability. Opt-in only, not default. Article-only has no
clear attributable slowdown. Actual timed executor boundary; wall throughput
includes verification. 79,200 attempts (ordinary and separately instrumented)
independently replay-verified. GC allocation requests increased from ~2,899
to ~3,089 per attempt; Lexbor allocation/reallocation/free request counts
and requested bytes are identical across all modes, consistent with one
shared bounded parse. Full resource tables, size slices, matched timing ranges,
GC cycles/pauses, and allocation limitations appear in the performance report.

## FairGazette handoff

Branch [`experiment/reader-reactions-followup`](https://github.com/schancel/fairgazette/tree/experiment/reader-reactions-followup),
exact evidence tip `1877ab780641364a8900ebd68a5fc0fef658e2e8`, base `f046e94`
(v1.1.0 pin experiment). Independent review and repaired test-only adapter at
`40c223e433f6f659bba30fdebe3c4917b3940202`. Four compatibility tests passed
using an immutable archive of frozen combined runtime and the published
v1.1.0 editorial executable. Actual article-only Markdown, SHA and 512-byte
native MinHash identical on authored mutations; separately routed discussion
revision changes. Historical private development shape audit 7/7 eligible
article scopes, 18 admitted replies, 3 standalone forums excluded. These
are compatibility counts, not accuracy, permission or production safety.
Worker lib gate 23 passed/22 existing ignored.

The contract specifies capture/revision identity, replay and deletion,
permission/retention, dedupe, async cached enrichment with sample counts and
observation period, uncertainty and no population-representativeness claim.
The adapter is a test-only contract, not a production transport or atomic
DB implementation. No schema migration, production ingestion, merge or
FairGazette deployment.

## Stopping reason and next research boundary

Both quality lanes independently converged, and the exact final consumed
once. A bounded absence-preflight optimization was tested and rejected despite
complete event parity: benefit was modest/inconsistent across worker counts,
and it would add coupled selection predicates. Further material discussion
gains require a larger, independently labelled multi-family real-thread corpus
and more reliable ownership/body boundaries, particularly standalone forums.
Likewise investigate article metadata normalization and table-rich structure on
newly sampled evidence, not the revealed final. Keep stable defaults and do not
publish a Scrubbed release without separate acceptance.
