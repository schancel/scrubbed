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

## Round evidence and new article seal

- Article R1 `f148bc4` +0.1461pp dev, one-domain changes, val unchanged; R2 `97d2dce` rejected ownership regression; narrowed R2b `ba36fc7` +0.3470pp dev, one domain, val unchanged. R3 `f7ee107` semantic nav correction tiny dev change; R4 `f5611da` exact historical parity, R5 `3abbb96` dev -0.371pp and ownership test failure, rejected. Strict typed structured fallback audited 642 failures, no viable weak-DOM candidate; no implementation. Fresh selection pending independent evidence.
- Discussion R3/R4: explicit independent forum starter and typed QAPage Question/Answer role, fresh dev 8→40/40 replies, fresh blind 10→25/43 replies and region 4→9/13, structured F1 17.38→68.48%, no measured false attribution, contamination or invalid topology. Family uncertainty wide [0,+99.39]pp. Prior body suppression R1/R2 undergoing independent review before acceptance.
- Metadata R2 `e09e9af`: explicit publication aliases/roles, Chinese validation normalized dates 0→58/153, dev 0→171/221; 50 additional emissions on unsupported gold excluded from comparable accuracy. WCXB validation +1/137 and Russian dev +10/406 with one wrong among new emissions. R3 headline corroboration development concentration, selection pending; R4 author identity URL suppression underway.
- Structure S2: GFM cell code/link literal pipes correction, prior validation exact anchors 233→245, 30→32 corresponding tables, F1 12.86→13.48%; old default headerless/disabled output unaffected. Fresh structural validation poor source selection, not just renderer; dev/val independently established.
- Fresh multilingual article reserve sealed before candidate selection, SHA-256 `c43207f38c74866ff6c58ed230435ec8191d84837be9712d663e423bc1cc8cf5`: dev 18 ar/fa across two publisher families; blinded validation 18 Russian/South African local-English across two families; final 31 ar/fa/ru/zh one held-out publisher family. No final extraction; limited family coverage to disclose.
- Fresh structure dev 13 editorial/civic/statistical captures, 2 families, 5 tables/205 anchors/5 spans; independent val 4 separate-family pages, 4 tables/379 anchors/3 spans. New final structure reserve acquisition continues.

Multilingual final rights-only manifest correction: exact linked BY-SA 4.0 for Arabic/Persian and robots SHA, no source or gold byte changes. Retired prior seal; replacement `a3c30924d8eeccd50b27fa3f077ed71b60b23a3f80ff8a7bc47bc3a416b4633d` verified before any extraction.

## Fresh structural seals and review repairs

- Additional structural final: four fresh statistical-release pages, one new family, 35 tables, 8,341 anchors and 221 spans, SHA-256 `9fc407c532fe0318d41d3d8c48787a44ae6479ff0b2c984d3c87c95e5b4a3afb`; separate one-article final (no tables) SHA `15f9231201d48bcc83f92df96d572dc63491d4e99939b08089f91e9ba40020df`. All final captures sealed, no extraction.
- Discussion review two independent exact-archive reviewers confirm R1/R2 body suppression can remove real short corrections (permalink including foreign same-fragment, date/rating labels, arbitrary `.says`) and R4 QAPage under foreign Product falsely admitted. Narrow repair required before selection. Fresh R4 blinded gain documented above. More independent phpBB dev: five captures, 19 replies.
- Article R6 `1fefc06`: mutable textarea control fences improve fresh 18-page dev 87.3645→94.3926% (+7.028pp); independent 18 article and 4 structure validation unchanged, historical dev unchanged. Exact independent review confirmed disabled controls lost despite mutable-only scope; fixed in `7c6ba70` pending re-review, native seven module suites pass. Preserve readonly/disabled/fieldset rules and code samples.
- Renderer S5 opt-in preserve U+200C/U+200D visible join controls (not bidi/URI controls), fresh dev exact paragraphs 60→152/351; default unchanged. No Persian blinded validation yet, no claim independent gain. Article selection/structured fallback and renderer options require integration seam, default untouched.
- Provisional same-option structure resource run 17,280 native attempts, no clear systematic degradation, agent commit `1ff6319`. FairGazette additional test-only structure assertions at `3fc7dea`, 5/5 prior native tests pass.

## Convergence and prospective integration

- Article lane selected only opt-in join controls `988a9edf0b90b2bacdc8d2d65d30732b52d3fb52`, ledger `99fb4ef`. Seven native modules, independent exact authored review and 4,749 historical default plain outputs identical. Persian dev12 F1 91.59→100%; independent Persian validation8 plain macro F1 11.846→14.918%. Severe source selection gap remains. All ranking/chrome prototypes rejected; narrow republish duplicate witnesses failed independent ownership review (hidden/aside and unique correction), stricter prototype `bd099d9` loses all gain; retain evidence, no source from these experiments integrated.
- Structure `a6d860bc92ec8661b270b558e4000f954460cb94` (reviewed runtime `3093009`), evidence `5c67768`, 28 modules/13 evaluator/native tests. Historical WCXB val anchor exact205→217, exact grids10→12; opt-in fresh dev grids3/5→4/5; default article output 4,749/4,749 identical. Persian independent opt-in paragraph exact0→7/311, F1+4.389pp. Retained GFM pipe fix plus opt-in spans/join controls; four nonmaterial S3/S4/S6/S7 rejected. Renderer does not solve upstream source retention.
- Metadata `3b8bef9f2f28135d36115ce28d65c4d3276d083f`, evidence `6b0e746`: Chinese semantic publication day 0→108/203, relative structure canonical0→4/4, source publisher0→18/18 validation; declared language22/22 unchanged. Independent review repaired reader author/H1, foreign typed owner, conflicting date roles, URI identity, case-folded discussion aliases and incompatible actor arrays. 26 native modules, exact final independent fixtures pass; no new wrong-known fresh fields. Reject R3/R5/R9/R10; opts source-url-from-record-key/include-source-identity default false.
- Discussion `8e29fbcfbbbe7e0c4c96acf36a7d189ff7409dd4`, evidence `8ff60d8`: fresh blinded regions4→9/13, replies10→25/43, exact0→18, raw F1 17.3844→69.0295%, no measured wrong field/contamination/invalid topology; historical 2,201 visible metrics exact aggregate parity. Three final nonmaterial forum experiments rejected; generic unsafe body suppression removed. Independent review and separate verifiers repaired arbitrary corrections, foreign scope, calendar/interaction evidence, contradictory parent, duplicate mainEntity, inline/foreign time, malformed absolute permalink. Final lane reviewer PASS, native 42 modules and ownership/MinHash gates. Rejected prototype branch 42a41a4.
- Prospective combined `da238f449150a4e51cddb8a9651db7e4b961f421`: exact integrated validation 43 pages, 7 families. Actual editorial 30 pages macro F1 70.661→71.480%, combined-default unchanged, split route same. Discussion 25/43 vs10/43; source metadata canonical26→30/30, publisher0→18/22, declared language0→22/22 with no wrong-known; structure exact paragraphs279→286/604, table selection gap unchanged. Report `parallel-blind-validation.md` and exact aggregate hash recorded. Two independent combined reviewers verified real V3 native source/reader metadata and fixed-option MinHash isolation; test-only const-ref binding fixed `92402d2`, 106 full native modules pass. Stronger actual registered span/headerless test `bc682a5` pending exact targeted gate. No production runtime change after da238f4.
