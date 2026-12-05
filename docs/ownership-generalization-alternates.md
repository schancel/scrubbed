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
`protectedRoutingEligible` is false exclusively for new protocols and remains
true for the old independently reviewed hidden source widget path. The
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

## Next rounds

Measure fresh independent family coverage. Investigate ordered exact
paragraph alignments and structured source-body identities under the same
source authority boundary; reject any improvement that loses raw source
payload or borrows an editorial identity. Keep rejected evidence and native
resource costs separate from unrelated lanes.
