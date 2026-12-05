# Extraction and discussion follow-up: experiment ledger

## Solution contract (tier 3)

Base `9781f210c10af8adc7ce6fde159676425d81dae3`; supported runtime reference
`806f4048322520c831135d17389ecf6e5aff7a8d`. Prior experimental reference
`dadb70fe2e1ca58f3507a985bc8d38ce1c2c7998` (draft #666, unmerged).
The goal spec is `extraction-and-discussion-followup-goal.md`.

The article selector remains the default; the separate opt-in discussion mode
must preserve editorial ownership, independently owned outputs, and native
fingerprints. No release, default switch, FairGazette production ingestion,
schema migration, or deployment. Final reserve must be newly sealed before
candidate selection. Accepted production work must earn independent review
and ablation evidence. Preserve dissenting/negative experiment results.

| Scope | Owner | Worktree | Authority |
|---|---|---|---|
| Article quality | followup_article | /tmp/scrubd-followup-article | legacy article selector and scoped tests |
| Discussion | followup_discussion | /tmp/scrubd-followup-discussion | opt-in split stage and its supporting semantics/tests; no legacy selector edits |
| Corpus | followup_corpus | /tmp/scrubd-followup-corpus | private manifests and quality evaluators; no runtime edits |
| Performance | followup_perf | /tmp/scrubd-followup-perf | performance harness and evidence; no runtime edits |
| Downstream | followup_fairgazette | separate FairGazette worktree | reader-reaction design and authored compatibility tests only |
| Coordination | root | /tmp/scrubd-followup-integration | shared contract, integration and freeze; no parallel edits to claimed scope |

Each candidate can be reversed by dropping its isolated commit; no durable
production records change. Opt-in wire identities are a compatibility boundary,
not a default format change. Candidate review must test actual ownership,
identity, bounds, replay, cancellation, partial failure, and fingerprints.

## Iteration evidence

| Lane / round | Candidate | Baseline / candidate metrics | Decision |
|---|---|---|---|
| Setup | 9781f21 / prior draft dadb70f | Verify current main and open draft #666; previous reserve historical only | Independent worker scopes dispatched |

Tracker: [#668](https://github.com/schancel/scrubbed/issues/668), linked to #614 and #667.

### Initial measured baseline and sealed article reserve

- Fixed development 3,797 articles: macro F1 86.9446%, precision 88.7147%, recall 88.3632%.
- Fixed validation 952 articles: macro F1 84.1269%, precision 85.0863%, recall 85.7377%.
- New article reserve sealed before selection: 607 pages, 31 domains, 11 unused languages; manifest SHA-256 `10b4d258afa7cd74af6efcc40a4d61524a0ceb6fc302f2cb2444c6c8121513b4`. Corpus owner independently byte-verified; no extraction performed. Records excluded: 63 historical-domain, 22 alias, 53 explicit restriction, 3 reference duplicate. Final input remains private with corpus owner.
- Round A1 provisional: page-level footer root guard; dev +0.5543pp, validation +1.2717pp (84.1269→85.3987%); all 14 changed validation outputs improved. Targeted 7 native modules pass. Final acceptance awaits general-page guard and paired review; do not treat provisional result as released.
- Discussion provisional stage `html-discussion-split`: existing partial 10-page development annotation reproduced prior discussion quality, 9/10 regions, 24/28 replies, 80.897% partial body F1, 24/28 author, 15/16 timestamp, 4/4 nested topology. Whole-thread and fresh final evidence pending.

### Article lane convergence (reviewed standalone candidate)

| Round | Exact candidate | Evidence | Decision |
|---|---|---|---|
| A1 | `cbae731` | dev +0.5543pp; validation +1.2717pp (95% domain-clustered CI +0.0359..+2.9917pp); visible Markdown +1.2706pp; nonarticle validation +0.0718pp | retain |
| A2 | `84344ee` | authored hidden head-title failure repaired; dev/validation unchanged | retain narrow correctness guard |
| A3 | `037398e` | typed articleBody tie rescue +0.1317pp dev, 0 val; five changes on one domain | reject |
| A4 | `c76d261` | chrome-free ranking link density +0.01795pp dev, 0 val; two unittest-module regressions | reject |

Three consecutive subthreshold rounds A2/A3/A4. Independent correctness
and test-quality reviews of `84344ee3862d6742e554e5ad23b634e78e825b62`
pass seven native modules, independently reproduce both new regressions
fail-before/pass-after, and preserve scoped local editorial footers.
Validation F1 84.1269→85.3987%, micro 87.9741→88.1251%; no negative
validation subgroup (18). Small development negatives disclosed: Arabic
-0.123pp, WCXB -0.0111pp. WCXB validation ordered blocks 5542→5549/9448,
paragraph +4, list +5, no structural decline. Provisional p95 +3.36%,
throughput -2.2%, deterministic repeats. Preexisting role-list/invalid-role
footer gaps are not introduced by this candidate and remain follow-up scope.
Transport commits `f3eb497`, `b1d01bb` preserve both mapping and article tests;
full combined revision will be reviewed independently again.

### Discussion validation and holdout

Fresh sealed discussion reserve: 8 captures, 4 domains, 3 publisher families,
7 positives/1 explicit negative, 15 visible posts; manifest SHA-256
`b254fbb674705b9941d3836fc993d814508d1a71f7a00ee01dcb99d1faa2e83c`.
Limited static visible captures only, not representative of the live web.
Independent validation: 15 captures/15 domains/38 replies, 10 form-only
negatives, SHA-256 `f66d695fd393c2bea25f0975823ee04f95bc131e606815a6701bfd50ca063693`.

| Candidate | Positive regions | Identified replies | Body F1 | Attribution/topology | Decision |
|---|---:|---:|---:|---|---|
| `025fa61` | 1/5 | 9/38 | 15.60% | author 0; topology 8/37 | weak baseline; continue |
| `ece69ab` | 1/5 | 9/38 | unchanged | historical partial 10/10 regions and 28/28 replies | continue |
| `1347ac1` | 2/5 | 32/38 | 34.92% | author 23/37, topology 31/37 | meaningful independent gain; continue |

All three: 0/10 false positive form-only regions, no known marker contamination.
Standalone forum and exact reply-body quality remain poor; no acceptance yet.

### FairGazette downstream contract

Separate branch `experiment/reader-reactions-followup` at
`40c223e433f6f659bba30fdebe3c4917b3940202` (base `f046e94`).
`docs/reader-reactions-integration.md` and test-only adapter/native bridge;
no production schema, transport, routes or deployment. Independent review of
prior `1932a8a` identified unchanged-comment test coverage, impossible source
node ordinals, and same-capture operation conflict gaps. Separate verifier
confirmed; repaired exact tip passed independent re-review. Authored suite
4/4 including private development audit, worker lib 23 passed/22 ignored.
Verified immutable v1.1.0 editorial bytes, SHA and native 512-byte MinHash
match article-only baseline and comment-mutated inputs; candidate discussions
have distinct ownership/revision. Re-run against frozen combined Scrubbed.
Dev audit (compatibility, not extraction quality): seven article scopes, 18
admitted replies, three standalone forums excluded. Production atomicity and
permissions remain explicit future integration prerequisites.

### Prospective combined validation (before review corrections)

Prospective exact runtime `109bcc012a789eccc623987103179588d18efde4`,
discussion-only `c667edc2d00c70a39ed6c048ba1fb93a3b2c09fc`, article-only
`84344ee3862d6742e554e5ad23b634e78e825b62`. Actual V3 rendered visible
Markdown and metadata from the same 952 articles /193 domains and 15 mixed
captures /15 domains:

| Mode | Article macro F1 | Micro F1 | Mixed editorial macro F1 (14) | Positive discussion regions | Structured body F1 |
|---|---:|---:|---:|---:|---:|
| Legacy | 83.7279% | 87.2961% | 83.6101% | type overlap only (plain comments) | unavailable |
| Article | 84.9985% | 87.4450% | 90.3506% | type overlap only (plain comments) | unavailable |
| Discussion | 84.0706% | 87.3329% | 83.6101% | 3/5 | 46.10% |
| Combined | 85.3412% | 87.4819% | 90.3506% | 3/5 | 46.10% |

Combined editorial macro delta +1.6134pp, paired domain-bootstrap 95% CI
[+0.2258,+3.6086]pp. All modes nonempty 926/952; no zero-overlap successes.
Ordered paragraphs 10305→10330/15949. Both discussion modes 33/38 identified
(35 emitted), 24/37 authors, 1/3 dates, 32/37 topology, rendered body F1
43.06%; zero false regions among 10 negatives, no incorrect-present known
attribution or visible contamination. Legacy *library* plain comments (not
independently emitted children) rendered F1 75.46% but 10/10 false regions and
no structured posts. Strict body exactness remains a weakness.
Aggregate evidence SHA-256: article
`ca54906602eaba687b95467d92f16ad98942f2eae0b59e13075d838535d7f311`, mixed
`eb558b18ef13391e5a1055edb307670edc53e8e1000cc7d71e8f7e94dfb46c0e`.
Prospective hardware measurement and tests are not final acceptance.

Independent evaluator review found topology credit, visible Markdown,
region correspondence, admission, and error privacy issues; verified by
separate reviewer; fixed in `b73a490`, strengthened exact sealed bytes in
`ad5a92c`, re-reviewed authored counterexamples. Historical structured
metrics reproduced unchanged. Final reserve remains untouched.

Prospective native full suite 106 modules passed. Independent combined
review found three material authored edge cases: structured NewsArticle
alongside standalone forum loses compatibility article; modified reply date
misattributed as posting time; unresolved explicit parent ignored by inferred
sibling topology. Correct these on the discussion branch before re-review,
resource remeasurement or final admission. Downstream four tests passed on
prospective combined (`e73e007` FairGazette evidence-only commit); rerun final.

### Final freeze and gates

Post-review corrections `e67dd2c` and `55941e1` independently verified on
combined exact `ddee73b14a59c09fbdea030ca51ee798b559fdb0` (structured NewsArticle
plus forum, strict posting/modified date authority, ambiguous explicit parent,
foreign/conflicting JSON-LD graph ownership). Full native test 106 modules
passed on that runtime. Actual normal and ManifestCliHarness release builds,
CLI in both opt-in modes including manifest crash/recovery, journal replay,
terminal, JSONL and V4 checks passed. Exact native MinHash, source-root
ordinal, mutable/released backing ownership and cancellation checks passed.

Frozen validation aggregate reports byte-identical to prospective and repaired
runs. New article and discussion reserves consumed once; both verify report
and probe hashes in `experiments/html_semantic/followup-frozen-final.md`.
Final article gain +1.0930pp (95% CI [-0.0287,+3.2869]), discussion structured
body F1 41.24%, identified 5/15 (7 emitted), no measured false form-only
region or visible marker contamination. No runtime edits after freeze.

Performance prototype `53aa82e` rejected: 8,918 exact complete event parity
but inconsistent gains and coupled predicate cost. Exact corrected four-way
normal/count probes 79,200 attempts deterministic, single/four p95 combined
5.951/12.649ms vs 4.184/10.392 legacy; paired ratios 1.40/1.20. Actual D GC
allocation requests +~6%, Lexbor counts and bytes equal. Full report and
aggregate-only resource rows/profiles retained. Discussion remains opt-in.

Final FairGazette contract exact runtime rerun 4/4 PASS, separate non-main
branch `experiment/reader-reactions-followup` tip `1877ab780641364a8900ebd68a5fc0fef658e2e8`.
No final cases accessed by downstream. Draft PR #669 remains open; no merge,
release, or FairGazette deployment. Final summary: `extraction-discussion-followup-final-report.md`.
