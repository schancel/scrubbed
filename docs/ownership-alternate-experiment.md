# Ownership architecture lane C — alternate representation evidence

## Contract and limits

Base c8be4df03e4064805eea87a62df5916d1b2da1fd, previous frozen runtime
aa4d4b72d60068e8ec5c735970c7ba5a191eb280. Tier 3: the previous republish
control experiments were rejected because treating a duplicate assertion
as a removal instruction lost unique source corrections. This lane has
an additive experimental evidence contract instead. No default selector
writes, no changes to legacy ranking, no inferred editorial ownership
from text similarity, no release or FairGazette deployment.

Public library entry: `collectAlternateRepresentations(tree, roots)`
recomputes structural analysis against the actual caller's tree.
Package-trusted entry `collectAlternateRepresentationsTrusted(tree, facts,
roots)` shares same-parse immutable facts with the effects integration.
Both return `AlternateEvidenceResult` with valid/limit/records; malformed
source/fact topology rejects. Result strings and arrays are retained
D-owned; no native backing or scratch pointers escape.

`alternate-representations:v1` is an additive structured source-evidence
section, not rendered content or an authority for deduplication. Each
record contains a source-node ordinal, explicit evidence-root ordinal,
accepted structured-object ordinal where relevant, representation kind,
an independently proved sourceArticleRoot by enclosure (nullable),
presentationHidden (explicit alternate display control), comparedRoot
(a diagnostic comparison witness, not an owner claim), relation
(unresolved, partialParagraphText, exactParagraphText), and verbatim
parser-observed inert payload. Paragraph spans are UTF-8 byte intervals
with exact source paragraph witness ordinals or null. Uncorroborated
ranges are the complete complement of matched byte intervals, including
opaque/unknown markup; this is not a classification of uniqueness or
editorial authority. Never render/execute the raw string. No synthesized
text or mutation of primary content at this interface.

Caps: sixteen records, 128KiB each and 192KiB aggregate raw; sixteen
editorial roots, 128 candidate paragraphs and 256 visible witnesses per
root, fixed parser depth/node bounds. No partial records on a data limit;
oversize or malformed proof cannot authorize a primary projection change.
Serialization is deterministic and bounded by the existing structured
section cap. Parent combined-only option may route an explicitly proved
hidden republish control out of editorial selection only if its entire
raw payload is atomically retained and enclosure independently agrees;
otherwise preserve the legacy result.

## Research and motivating evidence

- [HTML Living Standard textarea](https://html.spec.whatwg.org/multipage/form-elements.html#the-textarea-element)
  treats textarea content as the source default value, distinct from ordinary
  surrounding prose. A generic textarea or even a mutable/readonly document
  editor is not automatically page chrome.
- [Schema.org Article](https://schema.org/Article) and
  [NewsArticle](https://schema.org/NewsArticle) define a source-provided
  articleBody property; an explicit body under a foreign Product/Comment
  or conflicting @type object is not independent editorial authority.
- [Republication Tracker Tool](https://wordpress.org/plugins/republication-tracker-tool/)
  describes source-provided republishing widgets carrying serialized article
  HTML, sometimes including tracking artifacts. This confirms why a raw
  representation and any uncorroborated residual need separate provenance,
  rather than a boilerplate deletion rule. No plugin code copied.
- Prior #671 article experiments found six serialized controls whose text
  largely matched visible editorial but retained unmatched final attribution
  paragraph and opaque script content. A 75%-match removal rule was rejected
  after independent hidden/aside witness and unique correction loss
  counterexamples; strict whole-value corroboration eliminated the gain.

## Experiments (private inputs, aggregate reports)

| Round | Exact implementation/measurement | Aggregate evidence | Decision |
|---|---|---|---|
| R1 visible-only additive role proof | 6560d1af76451d7e62c1ba5ce037054be85ab11d | 9 native modules pass; development 11 pages, source labels 6, recovered 0 | reject visible-only role criterion as incomplete |
| R2 explicit source-owned hidden republish dialog | 24b4454a602d480ccf8b165ba3487d5f89c878d7 | dev labels 6/6 exact source text, 19,216/19,216 tokens, 410/410 comparable exact paragraphs; six residual labels retained, 5 negatives no records; 9 modules | provisional capability, no generalization claim |
| R3 complete complement and lazy witness cache | d17a7928ecccf1ceadf830b8a803f7c9802a1747 | all six residual labels recovered from 9,712 complement bytes /129,992 payload bytes, 416 ranges; exact matching unchanged; 9 modules | keep bounded evidence |
| R4 readonly/aria-hidden modal proof, topology and opaque nested template | b1101e34f08bb557db70af179650ce9552f5965a | native 9 modules, dev outputs byte-identical R3/R4 | retain correctness guard |
| Shared trust/source containment seam | c4c8f5954dc066c2ec684d04f5b91311c4bfe0fd | 9 modules; public recomputation equivalence, exact sourceArticleRoot (not comparedRoot) | integration seam, not a quality round |
| Native MinHash diagnostic | e4a076c7b10cf89cd682658ef3ea56831927a603 | six labeled dev editorial/alternate pairs, all exceed existing .8 near-duplicate threshold; mean estimate .929688, range [.828125,1.0] despite unique residual in each | explicitly reject similarity-based deletion/merge |
| Flattened articleBody exact reconciliation investigation | dev-only deterministic 500 article sample | 8 explicit NewsArticle body source objects independently discovered; exact payload capture 8/8, relation unresolved 8; no source body equals visible gold or any complete native article/main paragraph concatenation after whitespace normalization | reject flattening rule before expanding runtime |
| Direct resource diagnostic | 6a111cc4841ed19b96115ddbf31c58ff84e53cd1 | same 11 dev pages, 12 cycles, 132 attempts per mode, no parse failures: p50 parse+facts 3.342ms →4.060ms with alternate evidence; p95 8.657→13.565ms, 1,974,732 aggregate wire bytes; host variability, single described probe not full integrated stage | measured cost, no arbitrary veto |

Source gold text compared with lxml visible serialization projection
(each text node joined with whitespace, script/style/template excluded),
not count-only identity. Role/raw fields retained in native output;
projection only diagnoses. Resource probe executes the actual native
parse, semantic analysis, explicit root selection, alternate evidence and
serializer in candidate mode (baseline identical first three operations).
Interleaved order per page/cycle; one parse invocation each attempt,
actual integrated parser/resource instrumentation owned by performance lane.

Fresh independent local-news validation of R3: 6 pages/5 annotated
republish payloads/46 residual paragraphs — 0/5 emitted, 0 false on the
negative. This exposes family-specific role gap; no claim of generalization.
Prior #671 approved multilingual dev18 contains six explicitly declared
republish-control source candidates; current runtime emits 6/6, comparison
unresolved due lack of independent paragraph correspondence with explicit
roots. No labels from new or prior consumed final opened.

## Convergence and limits

The corpus custodian confirmed no further admissible distinct development
republish family was acquired during the campaign. Validation identities
remain blinded; the independent 0/5 recall failure is retained, not tuned away.
The strongest safe architecture remains separate source-evidence preservation
with source authority distinct from diagnostic similarity. A broader generic
hidden-data grammar without independent source authority is not justified;
retain the conservative opt-in prototype and report the limitation. No final
access, no default behavior change, no merge/release.

Independent review identified three material authority defects: foreign typed
document roots, an incorrectly case-folded discussion marker, and JSON-LD
context remapping. Fixed in ba7a394309fc0ec754a6c622659662e23baaabff.
Context authority now requires a literal supported schema.org context (or
explicit type and property IRIs without conflicting context); custom/array
contexts abstain rather than resolve external terms. Nine modules pass;
fresh dev 6/6 source labels and residuals unchanged, 0/5 false records.
The complement denotes unmatched paragraph span ranges, not proof that every
serialized byte of matched markup is supported by visible source witnesses.
