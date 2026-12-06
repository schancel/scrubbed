# Post-release optimization completion audit

Scope is the exact goal file in `docs/post-release-sample-columnar-goal.md`.
The executable source candidate is immutable
`9c60052021b691cdd98ba458edc0d0b75ebfb2be` (no new tuning after final
admission). Evidence-only commits and packaging notice repairs are separate.
No default change, merge, release or FairGazette deployment is authorized.

| Goal requirement | Concrete evidence / boundary |
|---|---|
| Verify actual released v1.2.0 baseline | `docs/post-release-runtime-performance.md`; release 6ee5606, signed platform artifact checks and actual shared-parser + all-nine-option smoke. |
| Source-only diverse corpus with family/hash separation | `experiments/html_semantic/post-release-corpus.md`, exact registry and source label tests; 151 unique captures and reference hashes, 22 families; dev70 / validation37 / final44, zero cross-partition raw/reference/URL/domain/family overlap; private rights/provenance/deletion custody. |
| Independently reviewed final admission | Exact evaluator 745b2dd; 11 synthetic tests and independent concurrent/overlap/TOCTOU/kind review. Authorized exact plan and registry; final marker 1, 44 identities. One-shot final success aggregate SHA b440373c96d21688b6cdd51b03900b017ba3e33d4511df3007e37b7619b9ca04. No post-final tuning. |
| General extraction/localization | Exact reviewed 01b0fef tie and native-list recovery; 952 historical + 59 fresh development pages, exact retained source map and no inferred owner. `docs/post-editorial-extraction-experiment.md`. Additional nested-card prototype is reviewed standalone and preserved, not integrated without atomic auxiliary retention. |
| Ownership/alternate/discussion | af83fda two alternate opt-ins, 7c4894a conventional discussion, native source/graph/MinHash checks; final corroboration improvement; unsupported new forum protocol conservatively rejected, typed alternate prototype rejected on known residual conflict. `docs/post-release-alternate-experiment.md`, `docs/post-discussion-experiment.md`. |
| Structure/metadata/source provenance | 30ccc25+b4f5367 explicit scoped table geometry; 74dff4a lazy-image authority; metadata 4d9916b exact role-aware reconciliation. `docs/post-release-structure-experiment.md`, `docs/post-release-metadata-experiment.md`; no invented owner, date, author or publisher. |
| Native columnar transport and privacy | #683 12afa2f + portable package fixes; #684 ab8e035 distinct generalized profile, 7 native references, 28 reciprocal Parquet files, 7 external Arrow IPC streams, 7 DuckDB checks, 42 negative cases, exact prior-profile parity. Licensed all-standard-key metadata, typed binary/UTC timestamps, approved region and MinHash, withheld raw reader/alternate/unclassified events. Native IPC and richer internal source-metadata relation documented as distinct future contracts. `docs/columnar-transport.md`. |
| Streaming bounds and reciprocal scaling | 162 exact package process comparisons per version; 100k entropy uncompressed peak RSS 213.9→9.6 MiB, ZSTD 113.4→11.9 MiB, nine native serialized file hashes exact. Root typed transport synthetic throughput evidence and exact final-profile scaling are tracked separately in resource report. |
| Compatibility, gates and downstream | Actual #683 5ecf622 / #684 c124228 all applicable CI green on x86_64 + arm64 + macOS; 150 Python tests (11 skipped); exact frozen source composition independently reviewed. Offline FairGazette 22/22 tests, 30/30 v1.2.0 envelopes, 16/16 earlier envelopes, Parquet privacy gates 2/2. Test-only consumer commit 6b9cc26, no production changes. RPM buildroot bytes verified; archive construction unverified due stalled disposable container, no release claim. |
| Exact native resource / replay gate | PASS: 174,000 provisional and 266,700 exact final balanced native timing attempts; all 28 unchanged-profile comparisons exact; 38 resource tests, seven native and eight CLI configurations passed. See final resource and scaling receipts below. |
| Reviewed small PRs and rejected experiments | [#683](https://github.com/schancel/scrubbed/pull/683) standalone native transport, [#684](https://github.com/schancel/scrubbed/pull/684) stacked extraction and generalized profile, both explicitly draft. Exact reviewed lane refs and rejected prototype refs preserved on origin. |
| Convergence decision | No further tuning after admitted final. Narrow rounds and independent negative/positive evidence expose concrete source/custody/auxiliary representation boundaries; no unbounded rewrite or unproven classifier. Record final resource decision and honest remaining limits before declaring campaign complete. |

## One-shot result (30 editorial, 14 forum pages)

Released all-nine options and frozen all-seventeen options: editorial
macro precision 94.25%, recall 93.93%, F1 93.30%; micro F1 98.14%, all
unchanged. EN F1 97.25%, FA 99.62%, AR 75.12%; news-only 92.58%,
civic/statistical documents 99.77%. This is a convenience cohort, not a
population estimate. Final independent alternate payload/format/text 6/6
and required residuals 28/28 retained. Known-corroborated residual errors
126→73 of 222; runtime asserted witness spans 96→149 (not independently
gold-labeled individual source spans). Single positive family precludes a
cross-family uncertainty interval. Two unseen forum families 0/68 posts
both profiles. All other final scored metrics unchanged. Native grids
10/10; exact physical spans 951/951; rendered full grids 10/10; headings
251/261, paragraphs 612/859, list items 239/309, images 44/44. Title 25/30,
author 25/25, canonical and site 30/30, language 24/30, published calendar
day 21/27, modified day 12/20, publisher 0/12. No lazy positives in final.
The candidate therefore does not claim broad final editorial improvement,
universal forum support, or complete source metadata recovery.

Independent coordinator cross-check after final: all three published aggregate,
freeze and SUCCESS checksums match the custodian's reported hashes; public
aggregate 1,811 rows confirms 30 editorial pages, prior and combined macro
F1 0.9329903959674773 and micro F1 0.9813550666486018, 14 forum pages and 68
expected bodies with none recovered, exact alternate payload 6/6 and residual
28/28, false-known-residual count 126→73, witness spans 96→149. Re-reviewed
exact frozen runtime 9c60052 is composed of byte-identical independently
reviewed stage/transport/package code and no unreviewed material feature
changes. Final admission is consumed and must not be repeated.

## Final performance and convergence decision

Exact frozen runtime 9c60052 completed all five balanced resource phases
(266,700 timed attempts) and the full native/CLI functional gate. All 28
unchanged-profile event/content/metadata/failure/counter comparisons match;
ordinary and counted outputs match. Default GC and RSS remain stable;
full opt-in GC increases 55–57%, primarily lazy-image recovery (+50% alone).
Full opt-in median stage latency increased 17–57% in matched candidate
comparisons; noisy shared-host tails do not establish a production SLA.
One parse remains one parse; sequential annotation/extraction uses two.
Keep features explicit opt-in and optimize the redundant render in a future
campaign, not by modifying the already evaluated candidate.

The three native columnar profiles passed 27 exports, 27 native verifies,
27 independent PyArrow and DuckDB checks, exact semantic and byte replay.
2048 short roots generalized median 4.848s / 43.1MiB; 512 larger roots
6.260s / 59.5MiB. Matched writer 72 writes: exact file hashes; at 100k
entropy rows peak RSS 113.5→12.8MiB ZSTD and 213.9→8.5MiB uncompressed.
Elapsed ratios 1.54 and 1.61 respectively; this is a memory improvement,
not a universal speed improvement. Full per-mode p50/p95/throughput/RSS/
GC/parse counts and scale receipts: docs/post-release-runtime-performance.md.
Exact performance lane evidence tip 14c8c240f9ad75c584ca733f92867d07e17bb3ae.

Future-only corpus reserve is separately documented in
experiments/html_semantic/post-release-future-reserve.md: 20 source-labelled
FAQ pairs, never extracted, independently deduplicated, historical documentation/
listing coverage and actual liveblog acquisition/access/rights boundary.
No changes to the consumed final registry.

The bounded extraction iterations, independent reviews, source/context
architecture limits and single final admission justify stopping this research
campaign. Retain the eight reviewed opt-ins, not default-promote them.
Native Arrow IPC and richer private/typed auxiliary relations remain distinct
future contracts. No new release, merge or deployment.
