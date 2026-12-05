# Parallel discussion quality: ongoing experimental ledger

Parent experiment #670; related data/ownership follow-up #667. Base exact prior
reviewed draft evidence tip `40a4fa33b920300efce8989cda190a469bea79b6` (runtime
`ddee73b14a59c09fbdea030ca51ee798b559fdb0`). Explicit V3 discussion-only path
changes; the existing default, source fingerprint authority, and release remain
unchanged. Worktree `experiment/parallel-discussion`. Strong lane requested,
inherited. Tier 3 source ownership; no production deployment, no final access.

## Evaluation and evidence

Prior complete-visible dev cohorts: 5 captures/16 replies and 6 captures/31
replies. Prior independent closed validation: 15 captures, 5 positive regions,
38 replies and 10 form-only negatives; baseline 33/38 identified, 0 exact,
46.10% structured body macro F1. These are historical development/validation
only, not fresh final. New independently authored complete visible discussion
dev: 8 captures/40 replies on two publisher families, initial manifest
`cca8978ef11b1150946acdaa6cd2c43a1d5da147fe891390d8bec7edccf30a42`.
Corpus owner independently corrected one source posting-time label from outer
page publication to explicit owner-local machine datetime. HTML/reference
bytes unchanged; corrected manifest SHA
`6c13a13917cc32efa25e2070e9cb1895173bed3634b230d1d1131819857ccd41`.
New blind validation: 13 captures/43 replies/three publisher families. Corpus
owner runs probes and sends aggregate only. New final is sealed and remains
unopened; historical final is not used.

Native stage probe: compile `experiments/html_semantic/stage_probe.d` against
pinned Lexbor; invoke `--independent-discussion`. Complete evaluator uses
visible Markdown and independently enumerated source bodies, not raw links or
count overlap. Candidate tests use actual parser/registered stage and authored
synthetic cases. All native focused gates through R3 passed 42 modules; actual
fail-before/pass-after verified with predecessor probes. No private source text,
URLs, identities or raw predictions are committed.

## Measured rounds

| Round | Exact SHA | Hypothesis | Prior dev exact /47 | Prior dev body F1 (5/6-page) | New dev identified /40 | New dev body F1 | New blind identified /43 | New blind body F1 |
|---|---|---|---:|---|---:|---:|---:|---:|
| Base | 40a4fa3 | previous reviewed candidate | 7 | 95.63 / 91.24% | 8 | 18.79% | 10 | 17.3844% |
| R1 | 7b39cd0 | source-local attribution permalinks and independently owned author label | 11 | 97.62 / 96.81% | 8 | 18.79% | 10 | 17.3844% |
| R2 | a69a071 | independently paired username/content, compact date/rating field | 21 | 98.63 / 96.81% | 8 | 18.79% | 10 | 17.3844% |
| R3 | 536ccb4 | separately identified initiating post within typed forum container | 21 | 98.63 / 96.81% | 12 | 49.42% | 14 | 30.2561% |

R1 improves old blinded body F1 to 46.4371%, all other metrics unchanged.
R2 old blind same as R1. R3 new blind improvement +12.8717 pp, family
cluster interval [0,+41.833] pp. All emitted identified, author/date 14/43,
known parent four exact, no wrong-present metadata, invalid topology or
observed contamination. New region evidence remains four. R3 old dev and
blind unchanged. R1 and R2 are provisional correctness/body boundary
improvements; retain only after independent safety/review gates. R3 resets
nonmaterial convergence counter; next independent bound is QAPage owner
semantics. No final-driven design.

R1 source-informed hypothesis: explicit source reply-local metadata role +
permalink fragment targeting an ancestor owner establishes auxiliary date
link; separately marked author label must be in the field that actually
provided selected author. Foreign link and substantive header corrections
remain. No timestamp invention. Region Markdown unchanged.

R2 numerical field hypothesis: a unique direct paired username/content
layout, independently selected author, and compact numeric date/rating
field make separate auxiliary data distinct from body. In-body rating prose,
ambiguous paragraphs and source metadata remain. No date inference, no
publisher/domain matching.

R3 [Schema.org DiscussionForumPosting](https://schema.org/DiscussionForumPosting)
describes a forum post; source HTML in the fresh dev shows untyped initiating
post wrapper directly under a typed discussion, and separately typed comment
siblings. Exact source ID, direct explicit itemprop body, and same local
attribution subtree with author and visible machine posting time are required.
Mixed foreign parent is not a new starter owner. Never infer topology from
the surrounding forum collection; only source-local evidence. For Q/A,
[Question](https://schema.org/Question) and [Answer](https://schema.org/Answer)
are Comment subtypes, while [QAPage](https://schema.org/QAPage) alone may
describe FAQs. Therefore a later independently measured candidate needs
source-owned user posts rather than classification from schema type alone.

| Round | Exact SHA | Hypothesis | Prior dev exact /47 | New dev identified /40 | New dev exact /40 | New blind identified /43 | New blind exact /43 | New blind F1 |
|---|---|---|---:|---:|---:|---:|---:|---:|
| R4 | 2d4fa52 | Exact QAPage mainEntity Question with separately owned starter and Answer posts | 21 | 40 | 0 | 25 | 0 | 68.4844% |
| R5 (review repair and body metadata) | 386d4fe | source-local explicit positional and interaction-count metadata, tightened R1/R2 and foreign Q/A ancestry | 19 | 40 | 38 | 25 | 18 | 69.0295% |
| R6 | 2549c2d | independently corroborated conventional forum cards under explicit topic/main | 19 | 40 | 38 | 25 | 18 | 69.0295% |
| R6 review repair | 3a68dc1 | date ranges, source base/unique fragment, exact unique typed count action and display match | 19 | 40 | 38 | 25 | 18 | 69.0295% |
| R7 | 807e24a | link-heavy explicit body with independent local author plus unique posting time | 19 | 40 | 38 | pending | pending | pending |

R4 independent gain +51.10pp over baseline, domain/family uncertainty very
wide [0,+99.3936]pp for three families. 9/13 regions, 25/43 identified,
all emitted independently body-identified, author/time 25, known parent 9,
zero observed contamination, wrong present attribution or invalid topology.
R5 further improves strict exact body 18/43 and new blind structured F1
+0.5451pp from R4, no coverage/metadata regression. Fresh dev macro body F1
98.99→99.94% and exact 0→38/40, all 40 authors/time and 8 known root ancestry.
R1/R2 safety review identified substantive data loss for ordinary correction
text masquerading as auxiliary, including foreign/local permalink labels,
.says, date fields and numeric rating. R5 replaced broad predicates with
local source canonical/fragment and explicit lexical grammar; unknown prose
is retained. Foreign Product/mixed typed Q/A ancestor is rejected. R6 review
further tightened source-base/duplicate IDs, actual valid calendar/clock
ranges, and exact unique supported schema interaction action/count/display
role. Actual stage reproduced fail-before/pass-after for malformed time and
foreign count. Old dev conservative body exact 19/47 versus unsafe 21/47;
body F1 98.63/94.81%, still above prior baseline. Do not trade substantive
body for exact scores.

R6 new independently authored `forums-dev-phpbb` supplemental dev: 5 captures,
19 replies, separate publisher family, source manifest SHA
`e00074c2327ae7c105753abc1074b82235aab36f7244158c8f6596fdae6fec00`.
Prior candidate emitted no structured replies. R6 emits 5 regions /19 posts,
18 independently identified, body F1 83.12%, 18 matching authors/time and
5 known starter parents. The one under-threshold match carries all source
body words but extra profile/UI content. R6 does not improve on either blind
cohort, so remains provisional and counts as first subthreshold round.
Conventional ownership requires source-local `postbody` and `postprofile`
with matching independently provided profile href, body/author/time sibling
fields, repeated distinct direct posts inside a main/topic-title collection,
and no independent editorial or foreign typed siblings. Unknown ancestry
remains unknown. Layout roles, not domain/site identity, are used.

R7 direct explicit source body may consist mostly of a substantive source
link. Prior dev one such reply missed despite independent body, author
and posting timestamp. Only a stable exact reply role in an actual
discussion, explicit body and independently shared author/date attribution
container authorize high-link recovery. In-body event time and generic
cards remain negative. Actual dev supplement 30→31/31 identified,
author/time/known parent all exact; F1 94.81→94.93%, other dev unchanged.
42 modules and actual registered stage fail-before/pass-after. Blind pending.
