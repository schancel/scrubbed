# Fresh ownership-architecture benchmark protocol

Source and reference data reside in the coordinator's private cache and are
never committed. Admission uses the SHA-256 of the exact manifest bytes; every
HTML and gold artifact is independently hashed. Development and validation
are separate publisher families. The final set was sealed before candidate
selection; no extraction output informed its labels. No final extraction has
occurred at this checkpoint.

| Partition | Editorial pages | Complete captured threads | Total pages | Families |
|---|---:|---:|---:|---:|
| Development | 11 | 16 | 27 | 4 |
| Blind validation | 13 | 9 | 22 | 4 |
| Untouched final | 17 | 9 | 26 | 5 |

The fresh editorial cohorts include investigative news, official statistics,
local news and independent nonprofit news. Discussion cohorts include separate
Discourse families and a development-only phpBB family. A full captured thread
means all source-visible posts in the admitted HTML, not later, deleted, or
dynamic posts. Development has 65 posts, validation 33, final 29. Gold distinguishes
source body, source-known author, posted time, separate modified time, known
parent, unknown values, and complete-vs-partial capture. The explicit modified
labels were derived from source-only annotation after original manifests; the
superseding manifests preserve the same HTML and reference hashes.

Editorial gold uses explicit source body containers, preserving paragraphs,
headings, tables, quotations and captions. Structural grid gold counts exact
anchors separately from text correspondence; incomplete grids cannot claim
exact positions. Alternate gold describes publicly offered republish controls
separately from editorial body. The source payload, source role and normalized
residual paragraphs are evidence, not permission to merge alternate content
into primary editorial output. The development alternate cohort has six
explicit controls; fresh blind validation has five and an explicit negative in
the local newsroom cohort. Final gold includes twelve explicit controls.

Source acquisition used ordinary public pages and checked published site terms,
robots and license policy. All raw captures, URLs, source terms, robots,
capture dates and exact hashes stay private with deletion support. No paywall
or access-control circumvention. Disallowed republish/login endpoints were
not accessed. An early discovery pass selected two unrelated off-site links;
they were discarded before admission and the selector was corrected to
same-site destinations. No content was published or supplied to candidate
workers from blind cohorts. The fresh multilingual sample remains limited;
historical non-final multilingual reserves provide additional validation,
but this campaign cannot establish fresh Arabic, Persian, Russian or Chinese
generalization. Historical final reserves must not be reused.

## Fresh manifest seals

| Role | Seal |
|---|---|
| Editorial development | 7967529c810fc5f7f028d007eb31d4313a7b0ca681643c57515982167f6c8c8f |
| Forum development with modified labels | 7687fc40cce5d4b4a7093d701c7d937ad21001bf27306e9051677d0e6285f938 |
| Forum development supplement | 82fb6871c077d3c8c2ec8da7c7421fb07e62be444e6a204bda55cf7276babb67 |
| Editorial blind validation | 7dbf8fc28572f7c1546b9173aa37bcefaa6bd38512959b774339945a0919e3f1 |
| Editorial blind validation supplement | c23c13b0a4ac78590c9af4afb7f9988d98ca0088bbdb41a9958bd274bd1eba9e |
| Editorial local-news blind validation | f93cfdc719e9f74779d011004e11cfafa2f88ff491ae8fac07cba3476ce354d3 |
| Forum blind validation with modified labels | 67a60ac7a9a3fd5259c20d5510a71bef2c5f83d339601fee60c8f1b0d3d8bac5 |
| Editorial final | 3982635f1ab0bbb759fbed1ccf44f64748fcee0939732d1ee9ca717a65f2c477 |
| Editorial final supplement | e25a6b15b3d5df16f54caaf01ab294171f9cd5b5017a72387bd13ea601a80acb |
| Forum final with modified labels | 2b226bb7ac8677c56e2b10bcadf62947d46dcf8add6d6564f26d760eb65e8be9 |

## Independent intermediate decisions

- Region R3: fresh statistical and local-news validation showed no selection
  and no text score movement; local-news macro P/R/F1 94.514/98.162/96.296%.
- Alternate R3: no emitted control on five known local-news explicit controls;
  not sufficient evidence for generalization.
- Graph metadata candidate: source-observed modified time 33/33, exact on
  31 identified bodies, zero incorrect present values. Baseline/candidate
  discussion macro F1 91.938/91.947%. Exact bodies 12/33, parent 8/9, author
  and posted time 31/33; no new body/author/time regressions.
- Projection c97c808: source selected-node evidence gives 17/17 corresponding
  tables and 1024/1078 corresponding nonempty cells; outputs 18 tables/1046
  cells, compared to current GFM 36/2092. All selected grids incomplete
  (positions unknown); diagnostic whole-tree projection is explicitly not a
  selected-output completeness claim. Aggregate evidence JSON is stored here.

All measurements use actual native candidate probes, not human inspection of
candidate outputs. Per-record source-bearing evidence is never published.

The retained region candidate 9b7c118 was independently evaluated on all 13
blind editorial pages (three families): zero selections, unchanged scores.
The stricter graph metadata authority candidate retained 24/33 observed
modified timestamps, exact 23 on 31 identified bodies and zero incorrect,
with unchanged body, posted, author and parent measures. This deliberate
abstention avoids awarding untyped time anchors source authority.

## Fully integrated prospective candidate 4699dba

Ten actual V3 ablations (legacy, prior split, analysis-only/default plus
independent flags and combined) were executed on fresh development and blind
validation, plus historical non-final validation. Each combined output used
all five explicit activation flags. The untouched final was not evaluated.

| Cohort | Prior editorial F1 | Regions only | Combined F1 |
|---|---:|---:|---:|
| Fresh development 11 | 56.534% | 63.381% | 64.921% |
| Fresh blind validation 13 | 87.059% | 87.059% | 87.059% |
| Historical validation 30 | 70.661% | 70.939% | 70.939% |
| Historical Persian 8 | 11.846% | 12.888% | 12.888% |
| Historical Russian 3 | 73.769% | 73.769% | 73.769% |

The severe absolute prior Persian failure remains unresolved; the measured
improvement is not a claim of acceptable Persian extraction. The fresh
development combined route changed one extra editorial primary beyond the
regions-only mode, with six of six independently labeled alternate texts
and six residuals retained in both alternate-only and combined modes.
Development combined projection recovered all 9/9 complete grid positions
and 591/591 corresponding nonempty table cells, while projection-only
could not recover those source tables. Fresh blind validation projection
retained 17/17 matching tables and 1024/1078 corresponding text cells,
with no exact positions claimed (18 incomplete grids); historical rich
structure retained one of four matching tables and 79/374 cells.
Fresh blind alternate evidence remained zero of five controls, despite
the development positives, so general alternate discovery remains incomplete.

The independent graph evidence added 34/44 exact modified times in fresh
development and 23/33 in fresh blind validation (zero incorrect).
Rendered discussion body macro F1 stayed 60.724%, 91.938%, and 69.030%
in the fresh dev, fresh validation and historical validation cohorts.
Graph evidence is separate from the prior rendered discussion body;
the legacy body score does not claim to measure a graph-only improvement.

Aggregate all/language results are in
`evidence/arch-integrated-4699dba.json`, with private full-report SHA-256
for each independently evaluated campaign.

## Reviewed evaluator correction and routing marker candidate

The independent reviewer found the original authored smoke was
subthreshold and could pass with an empty native output, and that prior
editorial block scoring had not resolved sealed XPath labels. The corrected
preflight rejects empty/quarantined output or missing requested source
sections, requires actual substantial article and forum emission, exact title,
one positive republish payload, source table anchors and exact graph modified
and posted times. It checks disabled sections remain absent. One-to-one
editorial *content correspondence* is now distinguished from source ownership
identity (which cannot be established by comparing XPath with native ordinals).
The scorer maps exact sealed reference blocks and requires non-overlapping
native candidate matches. Residual score credits only verified UTF-8 byte-range
complement of exact witnessed spans and records corroborated source text
remaining in uncorroborated ranges. Synthetic fail-before/pass-after tests
cover merged regions, contradictory residual intervals, output-limit and
missing-section failures.

Exact candidate b3934a7 repeated all 92 previously admitted dev/validation
pages with the corrected evaluator: 27 fresh development, 22 fresh blind,
43 historical non-final validation. The earlier quality and structural metrics
reproduced. Fresh editorial dev: 5/11 corresponding regions and 442/656 exact
blocks prior, 6/11 and 468/656 combined. Fresh blind: 13/13 corresponding
regions and 343/401 exact blocks unchanged. Combined development emits exactly
one valid protected alternate routing marker, none in blind validation.
All six known development residual chunks are retained, but 26 independently
corroborated source chunks appear in uncorroborated ranges. These conservative
ranges are explicitly not unique editorial claims or proof of conflict.
The corrected aggregate evidence is `evidence/arch-integrated-b3934a7.json`.

## Final prospective runtime b5747bf (before one-shot holdout)

The stricter protected-route admission was reevaluated on the same 92
non-final pages using the corrected scorer. Fresh blind validation and
historical validation aggregate JSONL reports were byte-identical to
b3934a7 (SHA-256 respectively
`658e7b8672c80857101db1c51e6026d6d65edb6abbbd3295fd8038696ffe4aa1`
and `199815b85ebab8b7bf0998b81ec7ff7f2f3a2e66a494eef71174f204de1d2530`).
Fresh dev report SHA-256
`a636aeb0341c6df612523b736654602e53b8e16e286c57cdb1d53b61713614c6`.
The stricter rule abstains on the previous one protected reroute, leaving
combined editorial development F1 63.381% (prior 56.534%).
It still retains all six alternate text/residual labels and all nine exact
source-table grids (591/591 nonempty anchors and 598/598 declared spans).
No fresh/old validation quality effect was observed. No final extraction
has occurred. The private final plan SHA-256 is
`b8c85bd5f94549e045091804ebbd33fd5519cd5142240cd8053a55696e337c84`;
the exact runtime ref is `b5747bf8f298ab5b91b76bc6f9cd450e0de2ebb6`.

## Final one-shot outcome (consumed seal; no tuning)

Coordinator explicitly authorized runtime
`b5747bf8f298ab5b91b76bc6f9cd450e0de2ebb6` and the exact plan above
after the 111-module native gate. The final runner built all exact refs,
passed 498 synthetic aggregate preflight rows including positive section
payloads, reverified all source and reference hashes, admitted the sealed
cohort exactly once and completed all ten ablations. The reserve is now
consumed and not eligible for further tuning or final rerun.

| Metric | Prior split | Combined |
|---|---:|---:|
| Fresh final editorial pages | 17 | 17 |
| Macro precision | 90.686% | 90.686% |
| Macro recall | 98.609% | 98.609% |
| Macro F1 | 94.322% | 94.322% |
| Nonempty | 17/17 | 17/17 |
| Exact source blocks | 425/556 | 425/556 |
| Image exact | 25/25 | 25/25 |
| Heading exact | 25/36 | 25/36 |
| Paragraph exact | 385/484 | 385/484 |
| Complete captured forum pages | 9 | 9 |
| Discussion body macro F1 | 93.281% | 93.281% |
| Identified replies | 27/29 | 27/29 |
| Exact body replies | 21/29 | 21/29 |
| Author / posted time exact | 27/29 | 27/29 |
| Known parent exact | 9/9 | 9/9 |
| Graph vertices | n/a | 29 |
| Graph modified time observed | n/a | 20/29 |
| Graph modified time exact (body-matched) | n/a | 18/29 |
| Graph wrong present modified times | n/a | 0 |
| Independent alternate controls retained | 0/12 | 0/12 |
| Independent residual chunks retained | 0/99 | 0/99 |

Source metadata remained unchanged: title exact 11/17 (six incorrect
present), author 16/16, publication day 16/16 and modification day 9/9.
The latter two are day-normalized matches, not literal timestamp equality.
Canonical URL and site name exact 11/17 (six missing each), declared
language absent on all 17 when source-identity options are not enabled.

This is a successful no-regression holdout and positive graph evidence,
not a declaration that alternate-source discovery is solved. Alternate
control recognition failed on all 12 known controls across the final
families. No table-positive source existed in this final reserve, so positive
table-grid evidence remains restricted to development and blind validation.
The five final families are English-declared; multilingual evidence remains
historical non-final. The severe prior Persian deficiency remains explicit.

Frozen report digests:

- Plan SHA-256: `b8c85bd5f94549e045091804ebbd33fd5519cd5142240cd8053a55696e337c84`
- Freeze SHA-256: `5c985c433d61486c7f55512067e3aece29428fb677b1bb7543c853b9dd81e850`
- Aggregate SHA-256: `724419136922eea9f21cdda3c43e86291ac6f79a042aab7101868f96f813ec8c`
- SUCCESS SHA-256: `59cef0ee64b70361aec28bf23eb6a8da2e0f9006562bb8631369bd298569c61b`
- Exclusive canonical admission ledger count: 1

All aggregate groups and frozen options/refs/binary digests are preserved in
`evidence/arch-final-b5747bf.json`. No source identities, article or forum
text, private paths, or per-case rows are published.
