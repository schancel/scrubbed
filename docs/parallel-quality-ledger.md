# Parallel quality convergence ledger

Base `40a4fa33b920300efce8989cda190a469bea79b6` (draft #669). Prior runtime `ddee73b14a59c09fbdea030ca51ee798b559fdb0`. Scope: explicit experimental candidate, no release/default change/FairGazette deployment. New final sealed before selection, no reuse of consumed final. Local corpus private, only aggregate evidence public.

## Exclusive work claims

| Lane | Owner | Branch/worktree suffix | Authority |
|---|---|---|---|
| Discussion | parallel_discussion | parallel-discussion | discussion ownership/selection and split path |
| Article | parallel_article | parallel-article | legacy content selector/ranking |
| Metadata | parallel_metadata | parallel-metadata | metadata evidence/normalization |
| Structure | parallel_structure | parallel-structure | Markdown and table renderer |
| Corpus | parallel_corpus | parallel-corpus | independent corpus, evaluation, seals |
| Performance | parallel_perf | parallel-perf | probes, resource and compatibility evidence |
| Coordinator | root | parallel-quality | integration, independent review, final freeze, tracker |

No worker merges sibling code. Changes touching shared interfaces require coordinator agreement. All rejected experiments retain evidence; quality over marginal latency. See full goal in parallel-quality-convergence-goal.md.

Tracker [#670](https://github.com/schancel/scrubbed/issues/670); relates #614, #667, #664 and #662.

## Initial execution evidence

- Discussion R1 `7b39cd0`: prior blinded body F1 46.10→46.4371%, historical dev exact 7→11 replies; no attribution, ownership, topology or contamination change. 42 native modules and fail-before/pass-after. Continue fresh forum experiments.
- Article development failure audit after prior fixes: 642/3,797 under .85 F1 (123 empty, 232 recall-dominant, 287 precision-dominant); unique coherent article-body rescue R1 running.
- Metadata R1 `42be9d5`: explicit JSON-LD authority fixes; historical dev exact unchanged; validation author -1/121, date exact unchanged (one emission removed). Review tradeoffs after subsequent rounds.
- Structure S1: opt-in GFM spans implemented in two V3 Markdown stages; default unchanged, authored row/column span and bounded failure gates, 28 modules and six evaluator tests pass. Four mode historical benchmark running.
- New discussion reserve independently sealed: 10 captures/40 posts/2 families, SHA-256 `92008d29d468a822649d9b1b259db62b3ce9451af88e419e15513b02a60690d5`. Fresh dev 8 captures/40 posts/2 families, blinded validation 13/43/3 families. No final extraction. Historic dedup screened 8,322 domains/21,432 reference hashes; zero admitted collisions.
- Native harness `7bc6d25` adds actual metadata pipeline and exact C parse-entry counters. 18 tests pass; parse count measures one extraction parse and two for metadata+extraction, no extra parse for oversize guard. Integrated transport `43a7e0f`.
- FairGazette prior exact native suite 5/5 on new test-only branch (`9402724`); review requests stronger table/quote/caption assertions; repair underway. No production or main changes.

Source-only annotation audit before final extraction: standalone discussion starter timestamps corrected to owned local machine time (not containing topic publication time). Initial seal retired; new SHA-256 `a512e48dd8106332a4a3362b2090b297a5c1467b6c2f3e266df6896c27ba92ea`, same corpus source bytes / 10 captures / 40 posts. Dev correction 1 row, final 2 rows; validation unchanged. No final candidate output or case exposed.
