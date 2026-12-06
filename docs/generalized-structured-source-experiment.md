# Generalized selected source tables — lane C

Base: `5eb24db6abfe59112c043c47b4f8d6ea3fa6ca49` (#673 evidence, runtime
b5747bf). No change to legacy extraction or default option behavior. Experimental
options are additive and require explicit ownership/evidence mode. This lane
never opens fresh independent validation/final sources. Previous consumed
cohorts are explicitly historical regressions, not a new holdout.

## Source evidence and boundaries

The [WHATWG HTML table processing model](https://html.spec.whatwg.org/multipage/tables.html)
defines physical table membership, row groups, anchors, spanning cells and
explicit `headers`/scope relationships. Generic class/id boilerplate scores
cannot invalidate independent native cell ownership. But a source header
does not become a retained source label merely because some unrelated data
cell was kept. Scope requires a retained witness of its exact physical
column. A malformed/incomplete/hidden structural grid cannot establish that
implicit relationship. Exact IDREF by a retained same-table td remains a
separate direct source witness. Native row-header scope in tbody establishes
the column occupied by that retained row label; other th-to-th IDREFs are not
accepted. No inferred header association is written to the source map.

[WAI-ARIA document structure roles](https://www.w3.org/TR/aria-role/roles)
and [HTML native table semantics](https://html.spec.whatwg.org/multipage/tables.html)
motivate a second, explicitly **unclassified** document-support hypothesis.
A unique native main landmark is not an article owner; source-owned native
data tables may be attached within it only as compatibility content, without
borrowing other source articles or reader discussions. A narrower alternate
trial uses one exact source structural primary-column class plus independent
direct heading, prose/list and native table source evidence. The layout class
alone is not an article or table authority. New support is whole native data
tables only; connective ancestors preserve exact direct parent edges and
source order. No new arbitrary prose. Hidden, inactive or ambiguous panels,
native dialog/popover/control roots, explicit related/side/right-column
paths, foreign typed ownership, article descendants and incompatible control
roles are blocked. We do not execute CSS, JS or infer browser-computed state;
if explicit ownership and structural proof do not suffice, abstain.

## Observed failures and experimental rounds

Previous statistical historical validation had 18 selected source grids with
unknown geometry across six pages. The prior source selector retained native
table roots, rows and data anchors, but generic header keyword pruning removed
54 visible native th anchors. Those particular headings have explicit
scope=col and unique IDs; other header references in the same tables do **not**
directly target the omitted headings. This distinction rejected the original
IDREF-only recovery for the observed failure. Column-only reference authority
is measured independently from selected output completeness.

New independent development seal `8f6ecf4dac105eb2ce6d1dba7eb9fd449a213695145518263175af01d0c7fa2d`:
19 editorial pages, seven source table gold grids across two public statistics
pages in one family. The two reports lack native article/ARIA/main/itemtype
ownership and the prior native selection picks a small list descendant, omitting
all seven native data grids. One report has a unique exact structural primary
column, direct h1 and multiple textual lists plus one direct table with native
thead header cells and body data. The other has six deeply nested tab panels and
no direct source heading. No CSS active-state inference is allowed there.

| Round / exact runtime | Evidence | Decision |
|---|---|---|
| R1 `6f9f162` | Explicit same-table IDREF restoration; authored raw source map + real native stage passed. Old 24 editorial and fresh 19 unchanged. | Retain direct source proof as distinct route; insufficient for observed omitted scoped headers. |
| R2 `582dbf8` | One-slot scope=col header in retained thead + any retained td in same table: 54 restored old anchors, all 18 selected grids complete, F1 +0.463pp. Fresh 19 unchanged. | **Rejected on review:** unrelated-column td can wrongly confer support. Do not adopt. |
| R2a `ad51913` (stage regression `d2ef8b0`) | Exact physical source geometry, same occupied column of retained safe td, hidden/malformed grid abstention. Restores 44 old anchors, 10/18 complete grids, F1 +0.391pp. Wrong-column actual native proof. | Material recovery but row-label columns remain omitted. |
| R2b `2fd5664` | Also retained native th scope=row in tbody witnesses its occupied physical column, no header-to-header arbitrary reference. Restores remaining 10, no safety regression. | Prospective retained candidate, independent review/validation required. |
| R3 native `8da9d88` | Unique source-native main landmark plus full native semantic table, compatibility fallback only. Both fresh/old development unchanged; synthetic native positive and negatives. | Experimental, no demonstrated independent quality benefit yet. |
| R3 structural column `8da9d88` | Separate exact source class + independent direct heading, substantive sibling and direct native data table. One new fresh grid, exact 40 anchors/spans, F1 +0.963pp, no observed baseline token/structure loss or classification/metadata change. Six ambiguous tabbed grids left omitted. | **Superseded on review:** native dialog and explicit side/related paths insufficiently fenced. |
| R3 safety repair `4d865c5` | Added native dialog even open, popover/control tags/attributes, explicit side/right/related class and ARIA labels, and compatible native role guard. Actual stage fail-before/pass-after and authored negatives. Fresh and prior dev remeasure byte-identical full aggregate to pre-repair. | Prospective only; independent validation/review gate. |

## Exact actual native measurements

Baseline is prior #673 registered `html-ownership-split` with
`owned-editorial=true,include-region-evidence=true`, not whole-tree diagnostic
or a Python extraction proxy. Compare one new flag at a time. All source table
alignment comes from actual emitted selected-output structured evidence,
never hypothetical geometry. Physical full-source geometry is computed only
as an internal same-column witness; no score is awarded unless repaired source
nodes are actually retained and emitted in the selected region.

### Scoped-header repair

Historical six pages with independent gold (already consumed):

| Metric | Prior exact | Rejected table-wide witness | Exact td-only | Exact tbody row-label/td |
|---|---:|---:|---:|---:|
| Editorial macro F1 | 75.6977% | 76.1606% | 76.0887% | 76.1606% |
| Selected tables | 18 | 18 | 18 | 18 |
| Matching gold tables (17) | 17 | 17 | 17 | 17 |
| Complete selected grids | 0 | 18 | 10 | 18 |
| Full exact gold grids | 0 | 10 | 3 | 10 |
| Nonempty exact positioned anchors | 0 | 1065 | 419 | 1065 |
| Gold nonempty anchors | 1078 | 1078 | 1078 | 1078 |
| Exact source spans / headers | 0 | 1081 | 426 | 1081 |
| Gold source span anchors | 1094 | 1094 | 1094 | 1094 |
| Newly retained header roots | — | 54 | 44 | 54 |
| Source table identity or old anchor payload mutations | — | 0 | 0 | 0 |

The safe row-label/td result reproduces the weak-table-witness aggregate
exactly but uses a stronger direct physical source relation on every repair.
Unknown geometry remains unknown when any required row/cell is still missing,
hidden or malformed. Neither source coverage nor geometry is claimed perfect:
seven corresponding tables do not have exact full matching gold grids.
Fresh nineteen development pages unchanged for all header modes because the
prior selected maps include no table roots in the two table-positive reports.

### Document-support expansion

| Cohort / mode | Pages | Macro F1 | Full exact grid / source anchor proof |
|---|---:|---:|---|
| Fresh prior | 19 | 64.6200% | 0/7 / 0/256 nonempty |
| Native landmark | 19 | 64.6200% | 0/7 / 0/256 |
| Structural column, repaired guard | 19 | 65.5828% | 1/7 / 40/256, 40/267 spans |
| Prior dev | 11 | 63.3806% | 9/9 / 591/591, 598/598 spans |
| Both support trials, prior dev | 11 | 63.3806% | 9/9 / 591/591, 598/598 spans |

New support path restores one grid from only one statistical family. A
paired two-table-page or single-family effect is not cross-publisher
generalization. The native landmark mode changed zero pages. Structural column
mode changed exactly one page with zero old visible token losses, zero
lost baseline structural descriptors/table payloads, no classification or
source metadata change. Root provenance expands to the source landmark rather
than implying editorial article identity.

Initial R3 also tested old structural dev13/validation4, multilingual
dev18/validation18 and Persian8: every mode retained exact aggregate F1 and
zero changed outputs, lost tokens or lost baseline structures. These are
historical controls only, not independent fresh validation. The later
safety correction was remeasured on the actual fresh and prior development
positive cohorts; its aggregates match byte-for-byte.

## Tests and reproduction

Package proof: 15 native modules passed; real registry/executor stage proof:
47 modules passed. Includes source exact map payload/direct-parent retention,
invalid source maps and excluded roots, duplicate/foreign/case-mismatched IDs,
malformed/hidden/wrong-column geometry, legitimate spanning cells and native
row labels, control/dialog/popover/related/ambiguous tab/landmark negatives and
separately gated native/structural column positive. Source support remains
`SemanticRegionKind.other`, compatibility fallback, no editorial owner
assertion; old flag/default outputs stay unchanged.

Build the exact `architecture_quality_probe.d` with native ldc2 and bundled
Lexbor archive, `-O2 -preview=dip1000 -d-version=FollowupDiscussionStage -Isource -i`.
Use `evaluate_selected_table_repair.py` or `evaluate_document_support.py` with
a permitted sealed manifest, exact baseline/candidate binaries. Raw source and
probe text remain private. Evidence:
`experiments/html_semantic/evidence/gen-regions/`, with by-language/type/size,
paired family uncertainty, anonymous family groups where available, and only
aggregate counts. R1 and R2b fresh outputs identical. Rejected R2 and exact safe
R2b historical counts also identical, but rejected source revision is preserved
for review and never a shipping candidate. No final access.

Independent blind validation and exact source review are still pending at
this ledger checkpoint. Retain no broad adoption claim or default switch.

## Independent verification and wider historical negative coverage

The independent corpus lane executed the exact safe header candidate
`2fd5664d802dd4fc853599e2c65ad554829a6474` and exact repaired support
candidate `4d865c5b39a4d8000733eb426622504cbeaf6846` on **35 fresh blind
editorial pages**. Both were identical to the prior stage: F1 95.3%;
all eight explicitly labelled source grids already matched exactly,
159 positioned nonempty anchors and 171 exact spans; rendered Markdown
had three matching table grids, 33 exact headings, 466 exact paragraphs.
No validation regressions were observed, but there was no omitted-header
or omitted-support positive denominator in that independent cohort.
This is scoped no-regression evidence, not an adoption/generalization claim.

Independent review of exact support candidate `4d865c5` passed: 19 negative
native fixtures preserve exact emitted content/metadata, 19 previous default
fixtures remain byte-identical; valid native and primary-column cases recover
complete source geometry; source payloads and parent relations unchanged;
compatibility remains unclassified, and malformed geometry is ambiguous.

To broaden negative coverage without consuming fresh reserve, derive a
deterministic historical development sample of table-bearing article
captures, max two per registrable-domain family proxy, sorted by exact
source SHA, <=1 MiB raw source, with existing independent text gold.
The historical manifest digest was
`ffa311842b512a01aebce2b5533e0c296a9462511d9bd24dc1b890a471dddc29`;
the derived private manifest digest is
`487687f3be7a5eaab3f4abc230ff1e2910637b138aa80df731e538ac2f290fa3`,
214 pages, 170 family proxies and 214 source/reference pairs with previously
missing reference hashes snapshotted. Reproduce using
`snapshot_historical_table_regression.py`; a second snapshot independently
matched the exact manifest bytes. This sample has **no independent grid gold**.

| Actual native mode (214 historical table-bearing publications) | Editorial macro F1 | Changed pages | New table/header roots |
|---|---:|---:|---:|
| Prior | 83.93925% | — | — |
| Exact scoped-header repair | 83.93925% | 0 | 0 |
| Native main support | 83.98640% | 2 | 4 newly selected tables |
| Native + structural-column support | 83.98640% | 2 | 4 newly selected tables |

Both changed support pages were from one independent historical family
(mean F1 delta +5.044pp; individual text-gold F1 15.810→18.017% and
18.683→26.565%). Both increased recall. Overall paired family bootstrap delta
+0.0471pp, interval [0,+0.1448] pp. Zero old visible token loss, lost baseline
structural descriptors, changed old table payloads or source metadata /
classification changes across all 214. New table roots are actual selected
native output, but no independent geometry annotations exist on this sample;
do not claim source-grid exactness. No assumption that the registrable-domain
proxy represents every true publisher ownership family.

The exact safe header repair also reran the historical structure13+4,
multilingual18+18 and Persian8 controls: all prior text and source metadata
unchanged, zero new anchors. The native-support results extend the evidence
to one historical family beyond the fresh structural-column development
positive, not to broad fresh generalization.

## Decision boundary and reviewed handoff

Independent exact review of `2fd5664d802dd4fc853599e2c65ad554829a6474`
passed the explicit native tbody row-label column witness and 14 negative
cases. Independent exact review of `4d865c5b39a4d8000733eb426622504cbeaf6846`
passed the separately gated native/column compatibility support route and
19 negatives. These are reviewed opt-in research candidates only; the new
blind cohort's no-regression result does not demonstrate material general
improvement in that cohort. The renderer/metadata default remains untouched.

Preserved local refs:
- `experiment/gen-regions-header-idref` at `6f9f162` (narrow explicit-IDREF
  trial with no observed dev gain; retained as a separate proof path).
- `experiment/gen-regions-table-header-retained` at `2fd5664` (exact
  reviewed same-column repair; earlier weaker rejected source `582dbf8`
  and td-only `ad51913` remain in ancestry).
- `experiment/gen-regions-document-support` at `8da9d88` (pre-review
  rejected/superseded support prototype).
- `experiment/gen-regions` includes reviewed exact source runtime
  `4d865c5`, subsequent aggregate-only evidence and this handoff.

Further broadening is now bounded by source authority and labelled data,
not another generic class/neighbor score. Six fresh dev table grids are
inside ambiguous tab presentations without independent active-state authority;
do not bring them into source evidence by treating class or script presence
as visibility. Existing independent blind grids are already complete and
provide no omitted-header or omitted-support denominator. Rich table
header-association labels, explicit independent supporting-region ownership,
and additional genuinely omitted source-positive examples across distinct
families are required to justify further multi-column/group or document
support repair. The remaining Persian fragment/image recovery is independently
owned by the multilingual lane, not a second overlapping selector here.
No blind-driven tuning, no final access, no default switch or release.
