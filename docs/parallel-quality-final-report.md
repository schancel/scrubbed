# Parallel extraction quality convergence — reviewed experiment

**Recommendation:** keep the independently validated discussion and metadata
improvements, GFM pipe repair, and explicit structure/join-control options
for separate acceptance. No new article ranking/chrome heuristic earned
adoption; preserving substantive content took precedence over development
score gains. Keep advanced reader extraction experimental and opt-in. Do not
switch defaults, release, or deploy FairGazette from this experiment.

Tracker [#670](https://github.com/schancel/scrubbed/issues/670), draft stacked
[PR #671](https://github.com/schancel/scrubbed/pull/671), base prior unmerged
[#669](https://github.com/schancel/scrubbed/pull/669). v1.1.0 reference
`9781f210c10af8adc7ce6fde159676425d81dae3`; prior reviewed evidence tip
`40a4fa33b920300efce8989cda190a469bea79b6`.

| Exact candidate | Revision | Scope report |
|---|---|---|
| Article | `988a9edf0b90b2bacdc8d2d65d30732b52d3fb52` | [Article experiment](parallel-article-extraction-experiment.md) |
| Discussion | `8e29fbcfbbbe7e0c4c96acf36a7d189ff7409dd4` | [Discussion ledger](parallel-discussion-quality-ledger.md) |
| Metadata | `3b8bef9f2f28135d36115ce28d65c4d3276d083f` | [Metadata experiment](parallel-metadata-experiment.md) |
| Structure | `a6d860bc92ec8661b270b558e4000f954460cb94` | [Structure experiment](parallel-structure-experiment.md) |
| Combined frozen | `aa4d4b72d60068e8ec5c735970c7ba5a191eb280` | same production runtime as prospective `da238f4`; final authored test-only corrections |

Full goal file, [experiment ledger](parallel-quality-ledger.md), independent
[corpus protocol](../experiments/html_semantic/parallel-corpus.md),
[blinded validation](../experiments/html_semantic/parallel-blind-validation.md),
[sealed final evidence](../experiments/html_semantic/parallel-frozen-final.md),
[performance evidence](extraction-parallel-performance.md). All private source
and reply contents remain private. New final reserves are distinct from prior
consumed cohorts; no final-driven candidate changes.

## Independent quality outcomes

Visible actual V3 article content; paired identical inputs and options.
Combined-default leaves renderer/source-identity options off. All-opt enables
explicit headerless GFM, span projection, join controls, source URL context,
source identity in their registered stages, including split rendering.

| Metric | Prior draft | New combined default | New combined opt-in |
|---|---:|---:|---:|
| Fresh blinded editorial macro F1, 30 pages | 70.661% | 70.661% | 71.480% |
| Fresh one-shot editorial macro F1, 36 pages | 81.617% | 81.617% | 82.153% |
| Fresh blinded discussion identified / 43 | 10 | 25 | 25 |
| Fresh blinded discussion strict exact / 43 | 0 | 18 | 18 |
| Fresh blinded discussion body F1 | 17.384% | 69.030% | 69.030% |
| Fresh final discussion identified / 40 | 5 | 26 | 26 |
| Fresh final discussion strict exact / 40 | 0 | 11 | 11 |
| Fresh final discussion body F1 | 16.487% | 59.553% | 59.553% |
| Final discussion regions / 10 | 2 | 6 | 6 |

The 46 final pages comprise four sealed cohorts, five publisher families:
36 editorial pages (three families) and ten complete-visible public forum
captures (40 posts, two families). New final editorial gain +0.536pp, paired
family interval [0,+0.623]pp; discussion +43.066pp [0,+71.777]pp, two families.
The 43-page blinded validation covered seven families; discussion gain
+51.645pp [0,+100]pp. These are encouraging independent measurements, not a
claim of universal forum or publisher-family generalization. Final still misses
14/40 replies and strict exactness only 11/40. No known incorrect-present
attribution or invalid topology observed, not a proof of all correctness.

Final rich structure: exact paragraphs 224→241/319; exact table anchors
280→292/7,979, F1 6.756→7.043%; corresponding tables only 2/35, not evidence of
complete table recovery. Combined opt-in emitted three additional unaligned tables in a zero-gold-table
multilingual cohort: correspondence precision 100→40%, table F1 10.811→10.000%
(paired family interval [-1.508,0]pp). This is a real measured precision tradeoff;
do not claim unqualified structural improvement or enable options by default.
Upstream editorial source selection, not just the renderer, remains a large gap.

Fresh blinded metadata: canonical 26→30/30; explicit publisher 0→18/22;
declared language 0→22/22, no newly wrong-known present field. Fresh final
canonical29/32 unchanged and declared language0→5/5, no publisher labels;
strict source title quality weak and unchanged (0/36, baseline already wrong-present);
publication day 7/8 comparable among 27 known labels. Historical independent
Chinese date semantic-day exact 0→108/203 (two domains, wide interval),
WCXB val title/date +1 each and author -1. Metadata role and authority guards
rather than guesses. See source-scope reports for normalized versus literal
metrics, labels and uncertainty.

## Why the loops stopped

- **Article/chrome:** isolated opt-in join-control native plain F1 Persian dev
  91.59→100%, independent 8-page Persian 11.846→14.918%, still severe selection
  loss. Old default outputs 4,749/4,749 exact. Multiple ranking prototypes
  subthreshold or failed ownership tests. Republish prototype improved fresh
  dev +5.59pp visible F1, but independent reviewers proved unique correction
  loss using hidden or aside witnesses; strict full-proof candidate eliminated
  the gain. All ranking/chrome prototypes rejected and branches preserved.
- **Discussion:** multiple independently material typed forum starter/QA body
  gains, then three consecutive nonmaterial conventional/forum variants.
  Retained only independently supported typed paths and strict evidence guards;
  dropped generic paired metadata removal and unvalidated forum/link prototypes.
  Independent review repaired meaningful correction suppression, malformed
  dates/actions, foreign ancestry, duplicate question owners and contradictory
  parent evidence. Historical 2,201-page actual visible aggregate unchanged.
- **Metadata:** explicit dates and source identity validated, then three
  subthreshold/false-attribution rounds; rejected expanded author/title/foreign
  traversal prototypes. Independent review repaired reader heading/author,
  case-folded discussion aliases, explicit foreign owners, contradictory date
  roles and incompatible actor type arrays.
- **Structure:** retained validated GFM literal pipe repair and opt-in spans/
  joining controls. Historical WCXB exact anchors205→217 and grids10→12,
  default 4,749/4,749 article outputs identical; independent Persian paragraph
  exact0→7/311. Four nonmaterial heading/list/block experiments rejected.

Further material improvements need independently annotated wider publisher
families and source-region ownership/selection architecture, especially
republish provenance, standalone forum controls, and table-rich statistical
editorial scopes. Do not retune against consumed final records.

## Native and downstream gates

Exact final native `dub test --compiler=ldc2 --build=release-unittest` passed
106 modules. Two independent combined reviews verified actual metadata→split→
MinHash, source/provenance, fixed-option editorial and reader separation; native
registered rowspan/headerless and structured fallback join-control tests pass.
Actual release CLI/default/opt-in both registered modes, terminal restrictions,
JSONL/V4, manifest crash and replay, cancellation, malformed next source and
retained backing ownership checks passed on production-identical `da238f4`.
No behavioral source change after reviewed production runtime; exact final
`aa4d4b7` includes authored test-only fixes.

## Native resource results

Actual raw-only same-input 99-document balanced campaign against prior draft;
median trial p95 under variable host load. Full metadata→extraction pipeline
separately compares 126 development-only documents across ten modes.

| Mode | Single-worker p95 prior→combined | Four-worker p95 prior→combined | Matched p95 ratios 1/4 |
|---|---:|---:|---:|
| Raw article default | 4.020→4.261 ms | 32.670→39.250 ms | 1.118×/1.015× |
| Raw discussion default | 6.215→6.779 ms | 34.751→35.912 ms | .970×/.983× |
| Metadata→article default | 6.684→8.003 ms | 16.834→21.988 ms | 1.126×/.952× |
| Metadata→discussion default | 7.822→8.275 ms | 20.137→23.678 ms | 1.018×/1.096× |

Raw all-structure opt-in single p95 7.205ms article, 6.940ms discussion;
matched option-only ratios 1.691×/1.073× single, .995×/1.111× four.
Full metadata/source-identity/all-structure option pipeline has matched
ratios ~1.06–1.08 single and 1.31–1.33 four under substantial contention.
These are measured costs, not stable service latency estimates. Report matched
trial medians and ranges as well as absolute tables rather than comparing
noisy runs across host conditions. See detailed resource report for p50,
throughput, RSS, per-size slices, actual GC requests/bytes, copy/stack profiles
and allocation counts. Across all campaigns 322,300 attempts independently
replay-verified, with ordinary/counted full-event parity in all paired modes.

Instrumented Lexbor native parser entry counts equal across modes: one parse
per admitted raw stage, two for the existing explicit metadata→extraction
pipeline. Native allocation request/count/byte parity, full pipeline D GC
requests +~4.4–4.8%, stage bytes/RSS near parity. Explicit extraction and
metadata stage fusion would require a separate authority/architecture decision;
not undertaken. Quality takes precedence over marginal latency gains.

## FairGazette compatibility

FairGazette test-only integration branch
[`experiment/reader-reactions-parallel`](https://github.com/schancel/fairgazette/tree/experiment/reader-reactions-parallel),
exact evidence `f215fdc82e0ea45a68dab11ef8ae01b8fe083d74`; independently reviewed
implementation `eaa1df7`. Six compatibility tests passed using the exact frozen
Scrubbed archive and immutable v1.1.0 reference. Validated explicit option
span/join rendering, source identity/canonical provenance, same-option article
Markdown and actual native signature invariance across reader author/body/time
mutations, changed reader signatures/revisions. Historical dev audit unchanged
10 verified inputs, 7 admitted article scopes, 18 replies, 3 forum exclusions;
compatibility counts only. Strict reader admission envelope unchanged. No
production code, schema, ingestion, UI, release or deployment.
