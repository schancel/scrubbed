# Detached native article card evidence (prototype, not a production route)

Reviewed standalone source prototype: `8e3994f6868a3837b2cfbd554e60bbf6fadff5c5` on
isolated experiment/post-nested-card, parent `01b0fef2fb8a41248d55eeedf7eb408184a6d12a`.
No stage registration, public output contract, default/profile change, deployment,
or release on this branch. Independent native review of this exact source passed as a standalone evidence seam.
It is not review-approved as a production route; integration requires a separate
carrier and stage review.

## Source observation and contract

A native selected article-body subtree can contain separately native
`<article>` card regions, frequently bearing direct links to different articles.
A scratch deletion-only projection demonstrated substantial precision recovery,
but deleting previously retained data is not a valid shippable result.

The package-only `detachNativeArticleCardsFromFacts` returns an atomic
`DetachedNativeArticleEvidence`:

- `primary`: the exact **legacy retained map** minus the disjoint qualifying
  card subtrees. It is explicitly **other/compatibility**, with no new source
  article owner authority.
- `cards`: each is a bounded auxiliary record containing source root and
  heading ordinals, the exact literal declared heading href, an exact retained
  card projection and a complete observed parsed source-card subtree. None is
  a fetched, verified or independently ingested document.
- The retained map of primary plus cards has an exact ordered, disjoint union
  equal to the old retained map. Names, node kinds, text, attribute order/values,
  parent topology and source ordinals are checked. The projected card's observed
  map contains every original parsed DOM node in the exact source range.
- The parsed HTML tree does not expose original HTML byte offsets; the
  observed tree is **not** raw HTML bytes or a promise to reconstruct the
  original document's entity spelling/attribute quoting. Callers retain
  original raw input independently.
- No fallback that drops only cards exists. Empty output means no candidate;
  retain the old extraction. Respect bounds: at most 16 cards, 4,096 nodes
  each, 16,384 raw nodes and 2 MiB raw observed accounting combined.

Require actual legacy selected root within one native top-level article,
explicit unique head canonical and OG article/title statements; a matching
visible native h1 (inside owner or direct native-main sibling header).
The native main may contain other article elements only under a direct
role-clean native complementary aside. It does not lend ownership outside
that independent scope. Normalize only HTML whitespace for title comparison;
no case/fuzzy similarity/translated title matching.

Cards must be distinct native article scopes, compact link-rich, not
paragraph/report/table/list content, have one independently visible heading
fully linked to a strict absolute same-origin literal distinct canonical
path, ordinary heading hyperlink or single bookmark; no author/license/mixed/download
relation. All nonheading visible text must be bounded; unlinked text only tiny
source byline marker or valid native literal time/date. No URL alias resolution
or ambiguous query/fragment/dot/percent forms,
no role/scope/interactive/presentation ambiguity. A declared inaccessible
duplicate thumbnail link can be kept only when same-target, aria-hidden=true,
tabindex=-1, exactly one img and no substantive descendant text; it cannot
supply title authority. All retained actual cards must qualify atomically.
The primary must still contain independent substantive retained paragraphs.

## Matched standalone native evaluation

Actual native parser, selector, facts, prior map, atomic candidate, render;
baseline and candidate preserve join controls. Not the registered stage or
a complete metadata/auxiliary serialization pipeline. Source and reference
hashes checked; no fresh validation/final data accessed. All outputs here are
aggregate anonymous slices and paired results, without raw text/urls.
Fresh development labels and source rights are controlled by independent
corpus coordinator. Page count does not imply statistical independence;
the final positive is a single development family, not final validation.

| Cohort | Pages | baseline P/R/F1 (%) | candidate P/R/F1 (%) | activations |
| --- | ---: | --- | --- | ---: |
| Historical nonfinal | 952 | 85.689 / 87.069 / 85.001 | unchanged | 0 |
| Fresh A (local) | 19 | 82.942 / 96.237 / 88.182 | unchanged | 0 |
| Fresh B (ar/zh) | 16 | 99.974 / 96.235 / 97.296 | unchanged | 0 |
| Fresh C (stats/local) | 18 | 90.845 / 99.496 / 94.693 | 93.147 / 99.496 / 96.021 | 4 |
| Fresh D (local) | 6 | 82.760 / 100 / 90.479 | unchanged | 0 |

Fresh C F1 +1.328 pp (cluster-bootstrap CI [0,2.656]). No measured macro
recall change. Four total activations in 1,011 examined pages. The stricter
reviewed candidate no longer activates on Fresh A's opaque generic text. This is useful evidence for a future auxiliary carrier,
not sufficient to enable a new production extraction path.

Native process benchmark of exact R10: 59 documents × 3 repeats per mode,
deterministic shuffled cases and separate per-mode process resource accounting,
process startup and HTML parsing included. Median 68.278→73.729 ms (+8.0%);
p95 199.673→222.161 ms (+11.3%); peak child RSS 13.640→14.797 MiB (+8.5%).
The host was running sibling builds and other benchmarks, so speed figures are
noisy, not production gates. Earlier paired R7 median 17.811→17.930 ms under
different load; do not compare absolute timings across runs. Current p95
does not establish the 10% release gate. Future carrier can use a cheap
actual-map preflight for pages with no nested articles before title scans.
No performance-release certification is claimed.

## Experiment ledger

- **Deletion-only diagnostic:** 9 of 18 activations, fresh local 9 P82.126
  to 91.491, R99.992 unchanged, F1 90.106 to 95.508. Rejected because source
  records were discarded, no actual auxiliary contract.
- **R1:** strict exact raw/retained/union source contract and distinct native
  canonical link. Zero fresh C activation: explicit aria-hidden same-link
  thumbnail duplication was rejected (not allowed to lend title authority).
- **R2:** bounded inaccessible thumbnail preservation, same actual href and
  no textual subtree; all observed nodes remain exact auxiliary data. Six
  fresh C activations, P90.845→93.945, R99.496 unchanged, F1 94.693→96.449.
  Superseded; outer source identity insufficient.
- **R3:** require matching source article's own visible h1, positive native
  fixture, zero fresh C activation. On the actual source the internal h1
  is a hidden republish-UI title; visible title is direct native-main header.
- **R4:** unique direct native-main sibling header route, exact body paragraph
  witnesses. Zero fresh C activation. Matching source H1 has ordinary
  pretty-print tabs and old Unicode whitespace helper does not classify
  ASCII TAB. Do not treat hidden duplicate h1 as alternative authority.
- **R5:** normalize the five HTML ASCII whitespace characters only; title
  matches exact source. Zero fresh C activation because other articles
  in native-main's outside complementary ASIDE correctly block generic
  uniqueness. Explicit source complementary semantics provide a narrow
  independent context distinction.
- **R6:** distinguish explicitly native subordinate aside from ambiguous
  multiple outer articles; add authored same-main direct header and aside
  positive, unrelated generic/sibling and foreign role negatives.
- **R7:** require direct parent native main, role-clean aside (e.g. aside
  role=main is not complementary), safe exact title path, no mixed foreign
  roles. Native 17 modules passed; source union + complete parsed DOM,
  two positive constructors and rejection matrix. Fresh positive two
  families, 952 historical no activations. Source 7b7a0f2. Superseded after
  independent review found semantic heading link relations and unlinked span
  reports still could classify as cards.
- **R8/R9:** deny author/license/download/other conflicting heading link roles;
  ordinary native hyperlink or single bookmark only. Require all nonheading
  visible text compact and any unlinked text a tiny byline marker or explicit
  native time declaration; substantial generic spans never detached. R8
  considered requiring bookmark alone; R9 preserves source ordinary hyperlinks
  and refuses all explicitly conflicting relations. Source e989008, four
  fresh C positives retained and four fresh A activations intentionally lost
  (opaque unlinked spans with no strong source role, some 55 characters).
  No publisher-specific class list or weaker threshold added to retain them.
- **R10:** validate the complete literal native datetime clock/calendar/offset
  rather than date prefix alone. Reject malformed suffix, invalid date, hour,
  minute, second and offset. Reviewed exact 8e3994f, 17 native modules pass;
  independent archived native 12 fixture replay verified only the two genuine
  positives recover, all 10 negatives refuse. Repeat 952+59 confirmed same
  four fresh C activations, all other cases unchanged. Standalone only.

## Integration is a separate engineering task

The production stage may select a different source map than legacy
(owned editorial, split regions, alternates, lazy media, tables, etc.). Do not
reuse this legacy map or silently overwrite such prior evidence. A future
versioned auxiliary carrier must receive the actual accepted previous source
map, prove a disjoint exact union over that specific selection, retain
independent discussion/alternate/metadata channels and respect their existing
bounds, and atomically fall back if any auxiliary record cannot be represented
or validated. The carrier needs inert parsed-source fields with explicit
non-ingestion semantics, separate raw-input provenance, private storage/licensing,
deletion support, serialization/spill bounds, downstream consumers and staged
compatibility tests. Never label card evidence as a separate primary article
or publish third-party full parsed raw text merely for extraction.

This is a material measured precision opportunity, but its architecture and
independent validation are required. It does not belong in the current
eight-flag candidate. Other generic related paragraphs remain ambiguous;
class-name/style-based removal was not accepted.
