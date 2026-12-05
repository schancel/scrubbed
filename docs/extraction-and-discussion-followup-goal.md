# Scrubbed — independent article extraction and discussion recovery optimization

## Goal

Improve Scrubbed's article extraction, chrome removal, and separately owned
discussion extraction through independently measured, parallel experiments.
Make it practical for FairGazette to obtain clean editorial text and useful
reader-reaction evidence without contaminating its article fingerprints,
fact comparisons, or publisher editorial profiles.

Execute the experiments autonomously; do not just return a plan. Work until
the meaningful improvement opportunities converge or 10 hours have elapsed.
The outcome is a reviewed implementation and comparative evidence, with
negative results retained rather than hidden.

## Starting state and constraints

Repository: `~/repos/scrubd` (GitHub `schancel/scrubbed`).
Verify actual main, worktrees, existing branches and repository instructions.
Read `~/repos/AGENTS.md`, applicable Software Factory skills, and use isolated
worktrees, exclusive scope claims, evidence-based tickets and independent
review. Scrubbed is exempt from the workspace TeamCity-only rule; existing
GitHub Actions are authorized. FairGazette is not exempt. Do not deploy it.

Read and reuse the work from [draft PR #666](https://github.com/schancel/scrubbed/pull/666),
especially its reviewed runtime, full report, evaluator, corpus protocol,
classifier/allocator/template experiments and split contract. See also
[follow-up #667](https://github.com/schancel/scrubbed/issues/667).

- Supported reference: v1.1.0, immutable commit `806f4048322520c831135d17389ecf6e5aff7a8d`.
- Prior reviewed semantic runtime: `9fb2ca03ab6bf629574a5695da9346478802fb20`.
- Prior frozen evaluation: `0e5de4b173960eaae390fae1c6bfb47466dcaa40`.
- Draft report/checks head: `dadb70fe2e1ca58f3507a985bc8d38ce1c2c7998`.
- Prior final news F1: 88.807% legacy vs 88.057% semantic, n=1,526.
- Prior actual visible Markdown F1: 86.766% vs 86.201%, n=2,044.
- Prior actual stage p95: 4.004→4.477 ms single worker and
  9.894→11.538 ms four workers, approximately unchanged RSS.
- Prior real partial discussion development audit: 4→9/10 discussion
  regions, 11→24/28 substantially identified replies, 3→24/28 explicit
  authors, 3→15/16 machine timestamps, 0→4/4 nested parent relationships.
  This is development evidence, not a whole-thread benchmark or independent
  generalization result.

The earlier final reserve has already been evaluated and is historical.
Do not tune against its individual cases or call it untouched. Reserve a new
independent cohort before fitting or selecting new candidates. Preserve existing
user edits and never publish source HTML, private comments, credentials or
private benchmark records. Respect rights, retention and deletion; do not bypass
paywalls. Use synthetic redistributable regression fixtures wherever practical.

## Run these workstreams independently

The coordinator must dispatch separate subagents with explicit scopes and
isolated worktrees. Do not serialize all research through one worker or have
unreviewed branches modify the same runtime files. Shared contracts should
be coordinated before integration.

### A. Article extraction and chrome removal

Keep v1.1.0's clean article selector as the reference and improve it on its
own merits, independent of changes to discussion extraction.

1. Re-measure independent development and validation article quality.
2. Identify the largest reproducible failure categories. Consider nested CMS
   wrappers, article continuation, sidebars, related-link cards, menus,
   bylines, editorial footers, embedded quotes, tables, captions, multilingual
   prose, liveblogs, short reports and legitimate recurring editorial content.
3. Evaluate conservative multi-block selection, contiguous editorial regions,
   contextual structural evidence, existing source-aware template experiments
   and lightweight learned block scoring where genuine labels justify it.
   Use published extraction research and relevant open-source approaches.
4. Preserve substantive text and source order; precision improvements must
   not hide recall loss. Keep metadata independently available.
5. Compare precision, recall, macro/micro F1, paragraph retention,
   beginning/middle/end retention, structural fidelity and false successes.
   Report per language, domain family, page type and input size.
6. Maintain determinism, existing parser limits and output contracts. Add
   fail-before/pass-after fixtures and independently review exact accepted
   candidates. Keep unsuccessful changes isolated or revert them.

Optimize this lane even if discussion extraction remains unchanged.

### B. Independent discussion extraction

Revive the useful discussion machinery from #666 without requiring adoption
of its experimental article selection policy.

1. Design an opt-in split or independent discussion extraction path which
   can coexist with the established article selector. Compare the old
   bounded comments extension, the prior semantic selector, and new candidates.
2. Identify real source-owned comment threads and standalone forums. Keep
   comments separate from editorial content, but retain legitimate reader
   contributions that are actually incorporated into the article.
3. Preserve reply bodies, source order, parent relationships, source node
   provenance, and explicitly supplied author/timestamp evidence. Unknown
   stays unknown. Do not infer an author from a short bold phrase, an inline
   event date as a posting timestamp, or a nested employer as an author.
4. Preserve substantive short corrections and any other meaningful text in
   the final reply owner. Prefer ambiguity/extra attribution to deleting
   evidence merely to improve exact-match scores.
5. Support independently evidenced discussion scopes rather than treating
   every comment widget, recommendation list or linked article as a thread.
6. Reuse existing StageDecision.split, deterministic child identity and
   provenance contracts; preserve current terminal side-output and V4/JSONL
   restrictions unless separately reviewed.
7. Evaluate complete thread and reply fidelity on independently labelled
   real pages, not solely authored synthetic fixtures. Score region detection,
   exact and partial body fidelity, contamination, reply order/topology,
   metadata accuracy and abstention. Do not treat unlabelled replies as
   false positives or partial body gold as whole-thread F1.
8. Demonstrate article-fingerprint invariance when comments change, including
   the actual native MinHash and independently owned article output.
9. Compare discussion extraction when article quality is held fixed,
   including the option of emitting legacy article text plus independently
   recovered discussion. Accept incremental capability gains even if the
   article extraction lane does not improve, provided safety/correctness
   invariants hold and the measured cost is explicit.

### C. Independent corpus, labels and evaluation

A worker who does not design candidate rules should establish the evidence
and evaluation protocol, including a fresh sealed final reserve.

- Reuse existing private Scrubbed caches and benchmark tools.
- Build independently annotated real mixed-document pages, including full
  article and discussion regions where source evidence permits, full reply
  hierarchy, explicit metadata, and labelled ambiguous/unknown cases.
- Prioritize local news, varied CMS families, Arabic, Persian, Russian,
  Chinese, African and other multilingual sources, detached comment lists,
  standalone forums, liveblogs, listings, civic notices and documentation.
- Use representative publisher-family/domain-separated splits; deduplicate
  exact HTML/reference content and near duplicates where practical. Record
  source provenance, access constraints, hashes and deletion mechanisms.
- Ensure real whole-thread gold supports the metrics being claimed. Partial
  annotation is useful, but label it honestly and keep it out of whole-thread
  precision/recall estimates.
- Use independent dev/validation partitions and strictly reserve new final
  input until candidate convergence. Do not expose final examples to workers.
- Compare articles and discussions separately and jointly, with paired
  domain-clustered uncertainty. Report counts as well as percentages.
- Keep private corpus content private and reports aggregate-only.

### D. Performance, integration and review

An independent performance worker should profile the actual extraction path,
not only a surrogate microbenchmark. A coordinator should integrate the
accepted lanes and obtain independent correctness/compatibility review.

- Prefer versioned shared flat DOM facts and exact-size contiguous arrays,
  direct integer IDs/offsets; do not introduce a slab/arena merely because
  allocation exists. Previous allocator experiment did not justify adoption.
- Evaluate one parse, shared structural traversal, redundant ranking/mapping,
  retention/copies, allocation bytes/counts, GC pauses and end-to-end native
  p50/p95/RSS/throughput under mixed sizes and multiple workers.
- Compare four explicit ablations: legacy baseline, improved article-only,
  independent discussion-only plus legacy article, and combined candidate.
  Use identical inputs, output formats and measurement boundaries.
- Verify actual runtime child identity, content ownership, cancellation,
  replay, partial failure, malformed input, bounds and deterministic
  fingerprints. No scratch reference may escape into emitted children.
- Independently review the exact candidate, verify findings, fix real
  defects and rerun measurements. Run full repository tests, existing CLI
  and compatibility checkers, and applicable Scrubbed GitHub Actions.
- A worker that returns without execution has not completed its assignment;
  replace, retry or take over the task.

Target native speed and memory comparable to v1.1.0. Treat a 10% latency or
memory regression as a review trigger, **not an automatic prohibition**.
A modest, measured cost can be warranted by substantial new functionality.
Report the Pareto tradeoff rather than blindly optimize a single metric.
Do not accept substantive article loss, false attribution or cross-region
contamination simply because another metric improves.

## FairGazette downstream design and validation

Prepare a separate integration contract, not an unsolicited production deploy.

FairGazette can use separately recovered reader discussions to produce
asynchronous, cached reader-reaction summaries for story pages. Do not change
article summaries, fact consensus, publisher editorial tags or article
fingerprints using reader-generated content.

Specify:

- Independently versioned discussion/thread and reply identities, source
  attribution, revision fingerprints and retention/deletion propagation.
- A bounded, opt-in ingestion path and independent discussion refresh cadence.
- Deduplication across reposts and repeated comments; separate source/editorial
  ownership; avoid counting duplicates as independent reactions.
- A summary of themes, disagreements, stated experiences and uncertainty
  with source counts, observed comment counts and observation period.
- No implication that self-selected commenters represent a population;
  distinguish reported claims from verified facts. Avoid exposing unnecessary
  personal information, identifying private individuals or leaking private
  comments. Prefer minimized, aggregated summaries.
- Asynchronous enrichment outside the extraction critical path, cached and
  invalidated by discussion revisions. Models may summarize already-extracted
  evidence in FairGazette, not perform ordinary Scrubbed chrome removal.
- Test using authored data and private development evidence; no production
  ingestion/publication, irreversible schema migration or deployment.

Design and verify the downstream contract, but keep Scrubbed implementation
and quality measurement independent of UI work.

## Improvement loop and stopping rule

For each lane, repeat independently:

1. Diagnose a specific reproducible development failure.
2. Research a plausible approach and file/update an evidence-backed ticket.
3. Implement the smallest coherent candidate in an isolated worktree.
4. Add authored regression tests and run fail-before/pass-after.
5. Measure baseline/candidate on identical development inputs and appropriate
   independent validation data that did not design that candidate.
6. Independently review the exact accepted candidate and verify material findings.
7. Retain improvements, reject/revert unsuccessful experiments, update a ledger
   with commits, metrics, uncertainty, resource cost and remaining failures.

Converge each quality lane separately: three consecutive substantive rounds
without a meaningful improvement (e.g. >=0.25pp article macro F1 or
material independently validated thread/metadata/structure fidelity gain),
no significant actionable regression, and no remaining high-value bounded
hypothesis. Count actual measured experiments, not administrative work.
Do not force a useful discussion lane to wait for article F1 to improve;
do not force article changes to accompany a useful discussion improvement.

Once lanes converge, freeze the integration and run the new untouched final
cohort once. Do not tune against it. If further progress requires a larger
architecture/data effort, document a concrete follow-up instead of an
unbounded rewrite. Hard stop: 10 hours.

## Deliverables

- Reviewed working article and discussion candidates or explicitly measured
  rejected prototypes, with separate acceptance decisions.
- Before/after and ablation tables on independent validation and new final
  cohorts; complete resource/identity/ownership/metadata evidence.
- Corpus manifest identities, provenance, tests, experiment ledger and
  exact commits/PRs.
- A reproducible opt-in mode where the useful discussion capability can
  coexist with the existing article selector.
- FairGazette reader-reaction enrichment contract and compatibility tests,
  with a clear distinction from article editorial analysis.
- Explain stopping reason and recommend which improvements earn integration.
  Retain existing API/default behavior. Do not publish a release or deploy
  FairGazette until explicitly accepted.

Start now. Execute the work, not merely the plan.
