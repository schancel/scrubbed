# Lane E: explicit source metadata generalization

Outcome: preserve the existing metadata default and wire while experimenting
with independently witnessed document titles and explicit typed source roles.
Requested strong implementation lane, inherited model. Tier 3 (authority and
metadata attribution). Base `5eb24db6abfe59112c043c47b4f8d6ea3fa6ca49`.
No release, default activation, main merge, or FairGazette production changes.

## Contract

The explicit `reconcile-source-evidence` boolean is off by default on
`html-metadata-annotate`; the shared borrowed-tree helper accepts a trailing
default-false boolean so the coordinator can activate the same opt-in authority
path on `html-ownership-split`. Source URL context and source identity remain
separate existing opt-ins. Standard title/author/date/URL keys, day-normalized
publication and separate modification extension, site display versus publisher
name, declared versus inferred language and existing source-stage provenance
are unchanged. No new structured section or extension key; the internal
metadata field tracks selected rule/node, competing title candidates and
conflict. The actual stage still projects selected values and stage provenance,
not a full per-node evidence ledger on the wire.

Opt-in title reconciliation admits an exact literal visible H1 only with
independent corroboration: matching document title against a decorated OpenGraph
title; a disjoint self-document link against a decorated document title using
explicit trusted source URL; or primary landmark plus explicit head description
or social title. Ambiguous head titles resolve only when a unique eligible
primary H1 exactly corroborates a best-priority explicit title candidate.
No title generated from URL slugs, unsupported proximity or token overlap.
Preserve original candidates and conflicting values; reject hidden/inert/
foreign/reader/masthead/control text, overlapping same-witness H1/link, role
contradictions, unrelated self-links and ambiguous primary headings.

Structured metadata uses explicit Article types and bounded JSON-LD traversal.
A competing typed entity can be rejected only when exactly one source owner in
the same graph is independently corroborated by captured document or unique
explicit canonical alias. `mainEntityOfPage` indicates the containing page;
`Article.url` can designate another exposed representation of the work.
Fragment-bearing page IDs corroborate ownership only and cannot create a
canonical candidate. A lone mismatching locator may be an unresolved canonical
alias; do not newly drop its prior metadata without a proven competing owner.
Recognize Schema.org `Report` as an Article subtype, not arbitrary Event/
Comment/CreativeWork. Actor URI is not a name. Never infer an author or date.
Explicit context remapping to foreign vocabulary is ineligible; absent-context
legacy declarations remain supported within the existing scope constraints.

## Research basis

- [Google Search Central Article structured data](https://developers.google.com/search/docs/appearance/structured-data/article)
  and [Schema.org Report](https://schema.org/Report): distinguish article
  headlines, typed authors/publishers, datePublished and dateModified; Report
  is specifically an Article subtype.
- [OpenGraph protocol](https://ogp.me/) and [Mozilla Readability JSON-LD metadata](https://github.com/mozilla/readability):
  explicit title/metadata are useful but different source title forms can
  disagree. Do not blindly prefer one transport.
- [Trafilatura extraction overview](https://trafilatura.readthedocs.io/en/stable/extraction-overview.html):
  titles can be supplied via browser title, OpenGraph, JSON-LD and H1.
- [JSON-LD 1.1](https://www.w3.org/TR/json-ld/) and
  [processing algorithms](https://www.w3.org/TR/json-ld-api/): local context
  assignments, vocabulary/import/base and term mappings affect what short
  properties and types mean. We apply a bounded compatibility guard, not a
  full RDF expansion/context-fetching engine.

## Rounds and objective observations

| Round | Revision | Evidence and disposition |
|---|---|---|
| R1 | `be29888` | Prior OG priority beats matching head title and H1 authored fixture; opt-in two-literal correction, native 28 modules. Historical dev42 unchanged. Keep as narrow witness; no independent quality claim. |
| R2 | `4bb6d95` | Historic civic titles actually decorated browser title, not OG; exact same-document link plus H1 fixes 2/4 wrong titles. 34/38→36/38 historical dev; 34 prior validation unchanged. |
| R3 | `a7f2f97` | Explicit incompatible structured locator veto; authored foreign typed metadata corrected, small historical/fresh sets unchanged. Broad scan later exposed over-rejection, superseded. |
| R4 | `688612c` | Visible primary H1 + exact independent description corrects 5 Arabic dev titles (9/18→14/18 all fresh initial). Broad 3914 actual stage found R3 regression: author normalized exact587→566, pub day1309→1252; this exact runtime is rejected, preserved branch `experiment/gen-metadata-r4`. |
| R5 | `f7386f2` | Require competing Graph owner proved by exact source/canonical page context; mainEntity role over Article.url, fragment-only identity corroboration. Restored all prior broad author/date/publisher output, +12 net dev titles. Subsequently review identified visibility and same-node witness gaps; not accepted exact runtime. |
| R6 | `5518292` | Reviewer repairs display:none/visibility:hidden !important, dialogs/closed details/control/foreign/masthead/overlapping links. Add Report subtype based on two Chinese source reports. Fresh dev32 +5 exact title,+2 author,+2 pub day; broad dev +6 exact title, validation +5 (zero losses). Fresh blind35 unchanged. |
| R7 | `998236d` | Source head name=og:title/Twitter alias corroborated by visible primary H1; explicit best-title ambiguity with matching H1; content-visibility:hidden reviewer repair. Broad dev +63 exact titles and validation +8, no exact loss; fresh blind35 unchanged. Re-review found mixed meta role itemprop/http-equiv risk, corrected in R8. |
| R8 | pending exact evidence | Explicit incompatible JSON-LD context/term remapping rejects foreign author/title/typed entities and nested actor/ID maps, no default change; mixed-role title/description and direct head authority repaired. |

The broad R3/R4 failure was not hidden by fresh dev gains. All 50 Urdu date
losses were due to primary page `mainEntityOfPage` matching the explicitly
declared canonical but Article.url describing a different same-origin path.
Many WCXB exact authors had same-document fragment-bearing page IDs. A strict
mismatching locator veto conflated identity roles; R5 supersedes it rather
than weakening foreign owner checks arbitrarily. The remaining sole-entity
alias issue is an unresolved ownership/evaluation boundary, not a new
foreign-author guarantee.

## Method

Use real registered V3 `html-metadata-annotate` via the same native
`architecture_quality_probe.d` executor for every comparison. Candidate flags
always explicitly include source-url-from-record-key and include-source-identity;
baseline gets identical existing flags; candidate disabled is rerun and must
have exact emitted metadata value/cardinality semantics. Unit tests additionally
prove full encoded standalone/shared-tree provenance equality for all three
boolean combinations and stable source-stage declaration. Inputs are read only
from approved non-final manifests, raw SHA-256 checked against each record, and
root containment enforced. Historical older `heldout` labels are accepted
as non-final validation only for the five prior pinned manifest hashes.

Quarantine/no emitted doc is counted as missing, not omitted from known
denominator. Date literal vs day-normalized exact is separate; standard output
intentionally retains written calendar day, no invented clock/timezone. Wrong
present and unknown/missing counts are reported separately. Existing
`evaluate_parallel_metadata` field rules retained; paired family/domain
bootstrap uses 2,000 deterministic draws from known-label clusters, unknown
families kept as a single unresolved cluster. No claim of generality from
small single-family gains.

Aggregate-only per-run results and recorded hashes:
`experiments/html_semantic/evidence/gen-metadata-experiment-index.json`.
Pseudonymous family group labels are local to each report; no source content,
URLs, paths, or per-case evidence is published. Fresh development includes
32 articles (Arabic, Persian, Russian, Chinese, English); 3 Chinese captures
are valid UTF-8 but rejected by the unchanged native binary-control decode
guard, retained in denominators. Two additional Chinese typed Report pages
emit normally and carry explicit author/date metadata. Do not preprocess or
strip binary-control content to inflate extraction metrics.

The previous 4,938 historical non-final pages (3914 dev/1024 validation) are
a broad regression and descriptive family uncertainty sample, not fresh
holdout. Fresh development and separately family-sealed blind validation
remain independent. No final corpus access by Lane E.

Reproduction with exact archived revisions, one shared pinned Lexbor archive:

```sh
ldc2 -O2 -preview=dip1000 -Isource -i -d-version=FollowupDiscussionStage \
  -of=/tmp/metadata-probe experiments/html_semantic/architecture_quality_probe.d /path/to/liblexbor_static.a
python experiments/html_semantic/evaluate_generalized_metadata.py <non-final-manifests> \
  --baseline <baseline-probe> --candidate <candidate-probe> --partition dev
```

Targeted native gate: 28 modules (metadata extraction and actual registered
annotator with shared-tree equivalence). Evaluator synthetic tests exercise
disabled parity, quarantine denominator, exact vs day, private hashes and
one-shot final boundary. Full native/CLI and integrated runtime/resource gates
belong to the coordinator. No separate production source metadata wire change.
