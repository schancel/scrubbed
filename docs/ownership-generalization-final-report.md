# Ownership generalization campaign

Research [#674](https://github.com/schancel/scrubbed/issues/674), draft
[#677](https://github.com/schancel/scrubbed/pull/677) stacked on draft #673.
Exact experimental runtime/test candidate
`b34b951037d4b382ec0486130d827344b183014a`. No experimental default switch,
release, FairGazette production ingestion, schema, or deployment.

## Separate main-native adoption (complete)

[PR #676](https://github.com/schancel/scrubbed/pull/676) landed on main
`6d72b1d9f5bf6ad7d978d330c9a770bdabf3830e`. Exact tree equals reviewed
evidence `9b8d952`; runtime/test `cf85a13`. Existing plain and Markdown
stages now support explicit default-off shared source annotation, using one
parse. No change to default extraction. Actual successful sequential/fused
content, metadata, stage provenance and sidecar bytes are equal; fused
selector quarantine intentionally retains original input atomically.
Two independent native reviews, 103 full unit modules, actual release CLI
and five applicable GitHub Actions passed. 2,208 timed attempts; native
parser entries 504→252 each route; p50 plain 2.524→1.385 ms, Markdown
2.726→1.455 ms; GC allocation requests −43.7% / −35.2%.
This is a genuine parse-reuse improvement, not a change to Lexbor.

## Feature-specific evidence

All new features remain explicit, separately gated and experimental. See
[option contract](html-ownership-generalization.md), [ledger](ownership-generalization-ledger.md),
and detailed lane reports.

| Feature | Positive non-final evidence | Independent validation boundary |
|---|---|---|
| Fragmented explicit owner | Historical 8 Persian F1 14.918→99.857% with matched join-control preservation | Fresh blind 35 no new recovery positives; broad historical 952 no remaining material measured regression |
| Unclassified fragmented recovery | Fresh 4 Persian F1 55.724→99.981% (matched joins); all 26 image refs and 22 headings exact | No new fresh independent positive family; source title/wrapper/visibility authority required |
| Native table header repair | 54 omitted historical headers recovered; 18 selected grids complete; 10/17 exact full gold, 1,065/1,078 matched nonempty anchors and 1,081/1,094 spans | Fresh blind 8 grids already exact |
| Document support | New source-only dev 1/7 complete grid, 40/40 anchors and spans; historical two pages +4 table roots and mean +5.044pp F1 | Active-tab role unknown, no false completeness; no fresh blind gain |
| Alternate widget | 7/7 fresh dev exact inert raw; 17/17 previously missed historical controls | 0/8 fresh blind widget; no generalized discovery claim |
| Structured alternates | 7/7 independently source-labelled historical generic bodies | Fresh blind structured positives all legacy-covered; no independent gain |
| Conventional discussion | 30/30 phpBB and 21/21 bbPress identified, 48/51 exact bodies, body macro F1 100%, 51 authors, 30 known posted dates | Typed fresh blind unchanged. Optional SMF trial 13 historical replies, unintegrated due no fresh independent source |
| Metadata | Historical independent validation exact title +8/974, +0.821pp (family CI +0.296..+1.654); all other historical fields unchanged | Fresh blind 35 unchanged; no invented dates/authors or foreign metadata |
| Map reuse | Exact public event parity, compiler projection traversals 18–33% lower | Rejected deeper index sharing after replicated peak RSS +48% single-worker; no universal wall-speed claim |

Prior broad/rejected experiments are preserved on dedicated branches or
ancestor revisions. The strict documented source-evidence boundaries and
lack of further new source-only positive families are stopping criteria,
rather than tuning against consumed final cases or weakening authority.

## Exact registered-stage prospective evaluation

Revised independent scorer `c2667e9`. Actual candidate `b34b951`, matched
`preserve-join-controls:true` for primary quality (selected prospectively
from language fidelity evidence). 46 distinct dev pages across 11 families
(35 article-like + 11 forum); 41 independent blind pages across six families
(35 editorial + six discussion). Three further independent sealed final
cohorts (not reused from any earlier campaign). Private labels, URLs and
captures retained only locally with provenance/deletion support; see
[corpus protocol](../experiments/html_semantic/generalization-corpus.md).

| Development metric | Prior | All nine experimental options |
|---|---:|---:|
| Editorial macro F1, 35 | 81.018% | 86.599% |
| Persian editorial F1, 4 | 55.724% | 99.981% |
| English editorial F1 | 88.639% | 89.946% |
| Exact source grids (7 gold) | 0 | 1 |
| Exact source spans on recovered grid | 0 | 40 |
| Conventional forum identified replies (51) | 0 | 51 |
| Exact raw alternate controls (7) | 0 | 7 |
| Independently expected residual chunks (46) | 0 | 46 |
| Known titles correct | 25 | 30 |
| Known authors correct | 17 | 19 |
| Known publication days correct | 19 | 21 |

All 149 known corroborated chunks on seven emitted alternates were assessed;
60 also remain in conservative complements on four widgets. This is not
unique factual residual precision, despite exact payload retention. Preserve
raw inert source, do not merge/delete or treat unresolved ranges as novel
editorial evidence. Independent validation: prior and candidate all ablations
identical aggregate editorial F1 96.970%; discussion body F1 93.094%; 6/14
alternate raw exact, 12/110 expected residual exact, 97/237 known corroborated
chunks assessed, 31 false-known; eight exact native grids /171 exact spans;
title28/28 and author20/20, canonical35/35, publication/modification day21
each and publisher7. Missing alternate is unscored, not precision success.
Revised dev aggregate SHA `f5d5c399387b9cb55d2a6bfa1272caaed4327aec95e1ddd0f0eaf5881407a69d`;
validation SHA `7fcbf2e03e290963635d34cb5145f84bf9873ab3c93a3ba40559b8cff535e27f`.

Full exact integrated runtime native release-unittest 112 modules passed.
Nine native registered feature-specific positive witnesses in isolation and
combined, old-option exact parity. Independent interaction review discovered
the combined A+C route omitted C's sibling table, fixed at `b34b951`;
actual fallback 75 words → A187 / C86 / combined198 with both recovered
prose and a complete four-anchor grid; 13 independent synthetic cases pass,
including foreign/related/hidden/control table negatives. D residual
route recovers exact conventional sources and actual editorial fingerprint
invariance under reader mutations, preserving old primary on ambiguity.
The full final candidate is now frozen; only docs/evidence can follow.
