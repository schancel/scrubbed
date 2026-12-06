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
| R8 | `658a0e8` | Explicit incompatible context/remap and nested actor guards, mixed-role/direct-head repair. Fresh and historical validation gains preserved. Broad dev lost one previously exact author and one unscored publisher from exact legacy schema.org @vocab lacking a slash. Exact R8 superseded. |
| R9 | `235e455` | Permit that exact known schema lexical declaration with or without slash (not arbitrary host/path/query/fragment/foreign); reject explicit role remapping all the same. Restores prior author/publisher parity; full broad and fresh evidence unchanged from accepted R7 gains. Native28 and evaluator16 pass. |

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

## Frozen lane exact results

Candidate runtime `235e4552effa0d1bdc232fd9d9d357ca3d8d5809`, optimized native
probe SHA-256 `b09458b30ba865eedb0fc13c94b8b34296fe0f54d597440a44311e76fb0b095d`;
baseline probe SHA-256 `186459c24adb2e33f223270d8dc898e287912c2c79f8c3d79504b4f9ae7038ab`.
All candidate-disabled paired emitted value/cardinality outcomes match baseline
on 4,938 broad historical pages, 32 fresh dev and 35 fresh blind. The same
fresh 32 with source identity disabled retain title/author/date gains and
do not emit the new publisher/language extensions. Source role guards act
only under the explicit reconcile-source-evidence profile.

| Cohort and field | Known or comparable | Reference → candidate strict literal | Reference → candidate normalized (or day) | Wrong present reference → candidate |
|---|---:|---:|---:|---:|
| Fresh dev title | 31 | 22→27 | 22→27 | 5→0 |
| Fresh dev author | 16 | 14→16 | 14→16 | 0→0 |
| Fresh dev canonical | 25 | 22→22 | 22→22 | 0→0 |
| Fresh dev site-name | 18 | 18→18 | 18→18 | 0→0 |
| Fresh dev declared language | 32 | 7→7 | 29→29 | 0→0 |
| Fresh dev publication day | 21 | 0→0 | 16→18 | 0→0 |
| Fresh dev modification day | 17 | 0→0 | 17→17 | 0→0 |
| Broad historical dev title | 3887 | 2098→2161 | 2103→2166 | 1705→1645 |
| Broad historical dev author | 1395 | 586→586 | 587→587 | 393→393 |
| Broad historical dev pub day | 2660 (3298 known) | 261→261 | 1309→1309 | 83→83 |
| Broad historical validation title | 974 | 422→430 | 431→439 | 504→498 |
| Broad historical validation author | 387 | 112→112 | 119→119 | 162→162 |
| Broad historical validation pub day | 559 (846 known) | 63→63 | 259→259 | 11→11 |

Rows do not pool date literal and normalized denominators. Unknown unsupported
date labels remain separate. Broad historical dev 3914 attempted/3867 emitted;
validation 1024 attempted/992 emitted; fresh dev32 attempted/29 emitted.
Historical exact-title gains have zero known exact regressions: 63 gains dev
(65 changed; 2 non-improving wrong-to-different/wrong), 8 gains validation
(8 changed). Normalized title paired family interval historical dev
+1.62pp [0.20,+4.51]pp, 977 known domain/family groups; historical validation
+0.821pp [0.296,+1.654]pp, 258 groups. Fresh dev title +16.1pp [0,+48.4]pp,
author +12.5pp [0,+54.5]pp, publication day +9.52pp [0,+42.9]pp. Small-family
intervals explicitly include zero; not evidence of general multilingual
improvement. Arabic historical development title 1181→1231/1694, historical
validation 163/236 unchanged; Russian historical validation 77→78/132,
unknown-language WCXB 111→118/265. Other historical language title groups
are unchanged (with per-field family/language/type evidence in full aggregates).

Independent corpus custody replay of R9 on 35 newly collected blinded
editorial pages confirmed unchanged metadata all groups, matching previous
R6/R7. All 35 emitted. Title 28/28, author20/20, canonical35/35, publisher7/7,
site28/28, declared language29/35 normalized (14 literal), publication and
modified day each21/21 comparable out of28 known (seven unavailable each),
literal date0, and no wrong present. Independent evaluator retains its
aggregate artifact separately. No fresh blind cases were exposed to this
lane. The two new Report publisher selections are explicit source
declarations but no fresh dev publisher gold was labeled; do not claim a
publisher accuracy increase. New typed Chinese author/date improvements
are development positives, not independently generalized.

## Next bounded work / convergence

The recent meaningful historical validation title gains justify retaining the
experimental option, not a default switch. We reached a source-annotation
boundary rather than claiming three non-improving rounds by counting review
repairs: all known title/author/canonical/publisher/site fields in new blind
were already exact; fresh development's remaining known gaps are 3 Chinese
native binary-control parse abstentions (upstream owner separately) plus
unsupported source roles with no safe independent witness. Previous Arabic
six visible bylines cannot reconcile typed Person names: literal visible
role label and profile links are insufficient to establish that those
actors are the same declared editorial owner; prior candidate work rejected
lexical/class/author-list heuristics. Historical broad author/date weaknesses
remain. Fresh blind declared-language six unavailable need independent dev
positives with explicit article/page language distinctions, not blind-case
tuning or inference from publisher geography. Preserve site display vs
publisher and do not substitute one for the other. Exact timestamp retention
would require a separately versioned downstream evidence contract; the
current day-valued standard keys remain intentional. Further authority
reconstruction requires source-owned article-region/typed-object identity
annotations, not more permissive generic metadata aliases.

No additional bounded high-value hypothesis on current dev evidence remains
without changing source ownership/decode contracts or constructing new
labeled independent source families. Stop this lane at documented
architecture/data boundary; keep all attempted revisions and aggregate
negative evidence. Coordinator owns final exact integration, source review,
fresh one-shot final and downstream compatibility.

Independent exact R9 source review: PASS. Separate verifier ran all 28 native
modules and verified eight accepted bare/slash Schema.org vocabulary variants
and 20 rejected unrelated path/query/fragment/lookalike-host variants,
previous foreign context/role guards, title witness visibility/disjointness
and default behavior. No material finding remains for the retained candidate;
no corpus sources or final evidence were accessed by reviewer. This verdict
covers exact `235e4552effa0d1bdc232fd9d9d357ca3d8d5809`; evidence commits
after it do not modify native runtime.
