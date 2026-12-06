# Generalization lane B — independent alternate representations

Tier 3, base `5eb24db6abfe59112c043c47b4f8d6ea3fa6ca49`, candidate
branch `experiment/gen-alternate`. Keep the registered ownership split
options experimental. The coordinator owns stage registration and primary
routing; the collector alone cannot remove primary text. Keep the v1
representation kind and verbatim payload; optional format and owner-evidence
fields distinguish source declarations without retroactively interpreting
older records. No raw corpus contents or source identifiers published.

## Experiment R1: same-post declared republish protocol

Observed failure: prior opted-in prototype had 0/5 blind and 0/12 final alternate
control recall. The prior final is now consumed and is **historical regression
only**. Source-only inspection found a different public republish widget
protocol: an explicit modal post identifier and exact matching article ID,
separate HTML/plain readonly source fields, and presentation sometimes in
the article header outside physical article containment. A header or
`display:none` is not evidence of source authority by itself.

Research: [WordPress Republication Tracker Tool plugin description](https://wordpress.org/plugins/republication-tracker-tool/)
documents a reusable per-post widget for Creative Commons article HTML.
The [archived plugin source](https://github.com/Automattic/republication-tracker-tool/blob/9799d6a394500204b2bc7d4dba842d8057c74a13/includes/class-widget.php#L111-L123)
shows the dialog's current-post field, and
[the source-field template](https://github.com/Automattic/republication-tracker-tool/blob/9799d6a394500204b2bc7d4dba842d8057c74a13/includes/shareable-content.php#L125-L165)
shows independently declared readonly HTML and plain-text fields. These
signals form a source protocol rather than a publisher allowlist. No plugin
code copied. The [HTML textarea specification](https://html.spec.whatwg.org/multipage/form-elements.html#the-textarea-element)
distinguishes parser-observed textarea default value from rendered surrounding
prose. [ARIA in HTML](https://www.w3.org/TR/html-aria/) supports native readonly
semantics for textarea; readonly alone is not an alternate source declaration.

Bounded collector requires the exact nested widget identities and readonly
field, unique label/modal/content IDs, exact positive decimal post identifier,
a unique explicit article owner on a nonforeign visible path, and shared
explicit main when detached. Only the declared widget shells may be hidden.
Unknown, ambiguous and conflicting source scopes abstain. A nested foreign
article, related/reader/chrome scopes, duplicate IDs, unrelated masthead,
hidden owner, mutable textarea, mismatched post identity, malformed dialog
or unknown field cannot lend authority. Canonical/tracking fields are not
article representations. The exact payload is inert and retained independently
from comparison; declared HTML and plain text remain separate records.
`sourceOwnerEvidence: declaredPostIdentifier` distinguishes declaration
from physical containment, and `payloadFormat: plainText` prevents interpreting
literal markup in source plain text. The opt-in collector argument defaults
false. New records are never primary routing authority:
`protectedRoutingEligible` defaults false and is true only for the old
independently reviewed hidden source widget path. The
coordinator must gate protected routing on this member.

R1 implementation `262050ac75adef4325b2864506fcad7c6fdbd5a1`. The authored
fixture requires both formats and exact residual correction; fails at base,
passes candidate. 9 native modules passed, including source ownership,
format, UTF-8 offsets/complement, and hard negatives. The same native
probe binary, toggled on/off, gave:

| Historical cohort | Gold controls | Off→on correspondence | On exact source payload | Residual labels off→on | Unmatched emitted |
|---|---:|---:|---:|---:|---:|
| Old development (11 pages) | 6 | 6→6 | unlabelled raw; text exact 6/6 | 6→6 of 6 | 0 |
| Old validation (6 pages, now historical) | 5 | 0→5 | 5/5 | 0→46 of 46 | 0 |
| Consumed old final supplement (16 pages) | 12 | 0→12 | 12/12 | 0→93 of 99 | 0 |

All 17 previously missed labels have byte-exact payload retention. The six
remaining residual misses are the six plain-text controls, each historical
gold residual is a single chunk equal to the whole normalized payload.
Native comparison matches multiple visible paragraphs, so a chunk spanning
matched and unmatched intervals does not fit wholly into the complement.
Do not rewrite historical gold or claim all 99 residual labels matched.
Fresh plain-text labels must separate source paragraph boundaries and
distinguish literal text from HTML. Also 77/21 previously known-corresponded
chunks in the old validation/consumed supplemental cases remain in conservative
complements; residual is not proof of unique content. New source metadata
binding is not justified by similarity even when the witness matches.
Historical-only evidence: `experiments/html_semantic/evidence/gen-alternate-historical-262050a.json`.
`evaluate_gen_alternates.py` accepts normal development/validation only and
one explicitly consumed published final-manifest digest for regression.
Fresh final admission and independent candidate assessment remain corpus-owner
responsibility. No independent fresh generalization claim yet.

## R2: ambiguity-aware monotone comparison (rejected)

An early duplicate occurrence in a serialized alternate can steal a later
source witness in the greedy matcher. Tested bounded forward/backward
longest-common-subsequence alignment: credit a paragraph only if every
optimal exact alignment assigns it to the same visible source ordinal.
Authored out-of-order/duplicate fixtures failed before and passed after
(9 native modules). No source authority or raw payload changes. Exact
experimental commit `54dd9a17c8bb393f407cb14da47d0abd5801172f`, preserved
on `experiment/gen-alternate-monotone-rejected`. All historical and
fresh initial dev aggregate counts remained unchanged; additional DP
work is not justified by the independent outcomes. Reject the runtime.

## R3: document-envelope authority and independent widget families

Fresh development introduced four source-labeled HTML-format controls
from a distinct publisher family. The exact same-post protocol was
present, but a sole explicitly typed schema.org Blog document shell
enclosed the article. [Schema.org Blog](https://schema.org/Blog) is a
publication/collection type, distinct from an individual Article or
BlogPosting. Under the exact same-post identity proof only, the new
adapter allows one sole typed outer html/body Blog envelope lacking a
dependent property. It still rejects nested, mixed/foreign and duplicate
outer typed scopes, and never widens default source paths.

Authored document-envelope positive failed before and passed after
`55509dfed022750ee4625d067adbb4c942684985`; four new development
controls 0→4 exact raw, 17/17 residual labels, zero unmatched.
Nineteen additional fresh dev editorials had seven known negative labels
(all zero emitted) and 12 unknown; three raw parser abstentions, unchanged.

Independent authority review and repairs:
- `9c85876`: reject open/closed native dialogs, alertdialog roles, foreign
  articleBody ancestry and foreign/hidden/duplicated label identity.
- `14abca7`: label heading must contain visible text, not script or
  whitespace; closed details scopes cannot lend source-owner authority.
- `4549436`: require at least one Unicode letter/non-mark or number in
  label; isolated format/control/combining marks rejected, Arabic valid.
- `98b37a7` and `00af20f`: reject multiple typed document envelopes,
  form/fieldset/control groups and opaque fallback scopes for owner,
  widget and label. Native nine modules pass on each final repair.
All changes confined to generalized source proof, not default paths.

## R4: explicitly canonical-bound structured Article/BlogPosting body

A source-only audit of 2,145 unique admitted development HTML files
from three historical benchmark manifests found 15 supported generic typed
articleBody declarations: 7 unambiguous head+canonical source labels,
5 outside head, and 3 missing/conflicting identity claims; 7 foreign
typed bodies also observed. No fresh validation or final source opened.
[Schema.org Article](https://schema.org/Article) and
[BlogPosting](https://schema.org/BlogPosting) explicitly define
articleBody as text. Generic type alone is insufficient source identity.

The additional structured body route requires one explicit absolute
HTTP(S) canonical link in the actual document head and a direct-head
JSON-LD script with exact supported schema context, explicit Article
or BlogPosting type, and unambiguous exact url, mainEntityOfPage or
absolute canonical-bound @id claim. Conflicting/mixed/foreign object
types, nested context remappings and unmapped identity properties,
duplicate canonical claims, malformed percent bytes/UTF-8, opaque URI
syntax, or invisible/nonmeaningful fragment declarations abstain.
Parent graph page identities, when present, must not disagree either.
This is self-declared source page identity—not verified origin or a
physical editorial owner. Exact raw payload remains inert. Optional
`sourceOwnerEvidence: declaredCanonicalPage`,
`sourcePageCanonicalNode` and `sourceObjectType` record provenance;
`sourceArticleRoot` remains null, no routing authority, no kind change.

Initial prototype `65a4baef391a1172c3f518770f450e5157f6bad4`.
Seven independently source-annotated historical dev raw payload labels
0→7 exact, zero unmatched emitted, zero erroneous physical owner claims
(22 diagnostic cases, 3 parser abstentions unchanged). Fresh widget4/4
unchanged. Native fixture fail-before/pass-after includes generic Article,
BlogPosting, expanded/context conflicts, foreign typed object, missing/
duplicate canonical, malformed/foreign/conflicting identities, exact
query and localized fragment positives. Independent review corrections:
`6b61d93` nested unmapped compact property conflicts and URI syntax;
`3581a50` strict UTF-8 check and correct UnicodeException handling for
percent-decoded invalid byte, overlong, surrogate and truncated fragments.
Nine native modules pass exact corrected runtime. Source-only labeling
tool `gen_structured_article_history.py` emits raw annotations only to
the private caller path, published aggregates only.

Separate opt-ins `571e468`: trailing `generalizeDeclaredControls` and
`generalizeStructuredBodies` default false, both independently ablated.
Default-off entire emitted artifact byte-identical to prior native probe
across 78 development/historical rows at R4. Neither option makes the
other active. Source metadata annotations and publisher tags are not
modified by either path.

## Independent validation and R5 flattened comparison (rejected)

Corpus custodian executed blinded 35 fresh independent editorial pages,
14 known typed positives (6 structured and 8 widget). Baseline,
widget-only, structured-only at `571e468` and corrected `6b61d93`:
6/14 exact raw/text/format (all six structured already base), 0/8 widget
all routes, residual12/110, 31 false-known residual chunks, zero unmatched
or invalid. No independent generalization benefit established despite
historical and new dev positives. Retain explicit opt-in experimental
prototypes and disclose boundary, not a default/adoption recommendation.

R5 separate prototype: historical source-only investigation showed six
of seven canonical bodies contained >=2 exact long ordered visible
paragraph strings, potentially worth measuring without ownership
inference. Added bounded whitespace map with UTF-8 raw offsets,
linear exact unique boundary occurrence search, independently visible
ordered witnesses, duplicate/root-tie abstention, no raw or ownership
changes. Only operates if existing paragraph comparison unresolved;
marks comparison method and incomplete projection, never exact structural
equivalence. Separate prototype
`1d66eea` / `62a5e214` / `1e3f6507ab628bd764e36a79f0a9fad9c240ca4c`
on `experiment/gen-alternate-flat-prototype`. All nine native modules passed.
On seven historical generic bodies, 109,350 raw bytes and all identity
claims unchanged; witnessed spans39→110, witnessed bytes8,222→23,978,
two additional flat records, no invalid complement. Independent blind
aggregate unchanged on all labeled measures; no independent gain.
Reject runtime; do not cherry-pick the branch merely for historical
span improvement. Preserve source and results.

## Exact guarded resource ablation

Guarded runtime `3581a50b505b163f6006ee9072887c0b25174050`.
56 distinct dev inputs, ten balanced interleaved rotations across five
actual native parse+facts+collector+serializer modes, 560 attempts/mode,
530 raw-admitted/mode, 2,800 attempts. Stage durations include parsing
and actual serialization, not external process startup; independently
instrumented integrated campaign is separate. Host contention may
affect absolute latency.

| Mode | p50 ms | p95 ms | emitted records (all iterations) |
|---|---:|---:|---:|
| None | 1.550 | 3.612 | 0 |
| Old alternate evidence | 1.643 | 5.423 | 60 |
| Declared widget only | 1.783 | 5.610 | 100 |
| Canonical structured only | 1.718 | 5.496 | 130 |
| Both | 1.825 | 5.607 | 170 |

Exact guarded aggregate development/historical proof:
`evidence/gen-alternate-guarded-3581a50.json`; resource
`evidence/gen-alternate-resource-3581a50.json`. No private HTML,
text, URLs or source identifiers published. The fresh final remains
sealed and independent custody belongs to the corpus lane.

## R6: source-declared widget in an exact per-post sidebar (experimental)

A second new development publisher family supplied three independently
source-labeled controls; the exact widget and post ID were present but
its modal was nested in a complementary sidebar within the owner article.
The public plugin documents per-post sidebar installation. Sidebar
presentation alone cannot establish source authority, but an exact source
owner relation already independently established by the earlier adapter
can narrowly allow the one enclosing complementary aside and exact
sidebar div wrappers between the modal and that aside. External/detached
asides, nested asides, role conflicts, hidden ancestors, another article,
typed foreign scope, reader/related/advertising markers remain forbidden;
ordinary selectors and protected primary routing do not change.

Exact `4c0ea40a5e0b25b04b3fa7da3df7a22e80e087b0`: standalone native
fixture failed before and passes after; nine modules pass, fresh additional
dev 0→3/3 exact raw and 29/29 residual, zero false-known residuals or
unmatched/invalid records. Fresh previous dev4/4, historical17/17 and
structured typed dev7/7 all unchanged. Independent blind replay at exact
R6 remained 6/14 total exact, eight widget misses and residual12/110,
31 false-known residuals unchanged, zero matchup or range errors.
Do not generalize from the two development publisher families; new
protocol work beyond the explicit source layout evidence would require
additional independently labeled developer data without leaking blind
identities.

R4 authority repair `6968e35` additionally rejects mixed canonical rel
roles, dependent canonical link/script itemprop/categories, conflicting
mainEntity spellings and unmapped compact articleBody authority; actual
synthetic negative initially reproduced, then nine native modules pass,
historical raw/metrics unchanged. Independent review and freeze belong
to coordinator.

R6 final local ablation: 59 distinct development inputs, ten balanced
rotations, 590 attempts/mode, 560 admitted/mode (2950 total; 150
preparse/quarantine outcomes). Same actual parse+facts+collector+
serializer probe, host contention disclosed.

| Mode | p50 ms | p95 ms | records |
|---|---:|---:|---:|
| No evidence | 1.467 | 4.562 | 0 |
| Old alternate evidence | 1.586 | 6.009 | 60 |
| Widget only | 1.769 | 6.919 | 130 |
| Structured only | 1.628 | 6.621 | 130 |
| Both | 2.149 | 8.739 | 200 |

This is not a performance-equivalence guarantee or an adoption claim;
independent validation is still the deciding boundary. Exact aggregate
`evidence/gen-alternate-guarded-4c0ea40.json`, standalone resources
`evidence/gen-alternate-resource-4c0ea40.json`. No prior or current
fresh validation/final identity disclosed. The previous consumed final
appears only in historical regression numbers.

## Final authority guard and convergence

Independent review of R6 established that the complementary presentation
waiver must not also waive a separately typed/dependent Microdata object.
`ef0934e` and `ff5aacedb1403bed1621e6c458eed3601173dd3e` veto any
itemscope/itemtype/itemprop claim within the exact widget and intervening
sidebar presentation shell; the independent owner remains separately
proven. Authored WebPage/relatedLink and dependent label/intervening wrapper
negatives pass all nine native modules. Actual new dev7/7, historical
17/17 and generic typed historical7/7 exact raw remain unchanged.
See `evidence/gen-alternate-guarded-ff5aace.json`.

**Convergence boundary:** independent validation showed no material gain
in three substantive rounds R4 (new structured declarations), R5 (flat
text corroboration), and R6 (owned sidebar presentation), despite real
developer-source positives. Repeated independent widget failures cannot
authorize a broader hidden/foreign inference; the remaining work is a
new corpus/source protocol boundary, not more threshold tuning. Keep both
new protocols explicitly experimental and independently gated or reject
for adoption. R2 and R5 runtime variants are rejected and preserved as
separate branches. Do not interpret the 7/7 newly obtained development
controls or the 17/17 previously consumed historical controls as fresh
validation. Do not claim general alternate discovery or enable either
option by default without separately validated evidence.

Exact post-guard local resource replay `ff5aace`, same ordered 59 dev
sources, 2,950 attempts and output/byte counts identical to R6 above.
During simultaneous agent/native benchmarking host contention was much
higher (p95 tens of milliseconds even without evidence); do not compare
absolute timings across the two runs. Within the guarded run p50 for
none/old/widget/structured/both was 2.048/2.132/2.354/2.252/2.746 ms;
p95 was 56.939/53.310/51.967/48.027/68.631 ms. This variation reinforces
the independent integrated matched-campaign requirement; no claim of a
guarded performance improvement from these raw times.
Artifact `evidence/gen-alternate-resource-ff5aace.json`.

Exact default-off native collector output remained byte-identical to
frozen b574 on 81 development/historical rows, digest
`4ec20f687fc8b8154ac379dc2e58ac45dc5e54ba889f481ed87b2254d50b7c4a`.
Four authored Python diagnostic tests pass (source-only annotation,
canonical conflicts, duplicate keys, and refusal to admit an unknown
final manifest). No actual fresh final source opened by this lane.
