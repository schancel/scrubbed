# Ownership generalization corpus and independent evidence

The new reserve was acquired and annotated from raw source-visible DOM roles
before candidate evaluation. The private snapshots retain the timestamp, source
URL, normalized publisher family, terms and robots evidence hashes, raw HTML
hash, independent reference hash, source XPath provenance, and explicitly
labelled source metadata, tables, republish controls, or complete visible
forum posts. Source rights were inspected before capture; no paywall, login,
robots denial, or anti-bot barrier was bypassed. Raw data, source identities,
URLs, policy captures, and capture/annotation scripts containing publisher
identity remain private, outside the checkout. Remove private snapshot,
associated manifest record, and derived reference together if deletion is
needed; an altered manifest invalidates its seal and cannot enter an already
admitted reserve.

## Corpus

| Partition | Editorial | Complete forum pages | Publishers | Languages | Alternate records | Tables | Forum posts |
|---|---:|---:|---:|---|---:|---:|---:|
| Development | 35 | 11 | 11 | ar, de, en, fa, ru, zh | 7 | 7 | 51 |
| Independent validation | 35 | 6 | 6 | en, fa, ru, zh | 14 | 8 | 31 |
| Sealed final (unextracted) | 30 | 8 | 6 | en, fa, zh | 20 | 7 | 25 |
| Total | 100 | 25 | 23 | ar, de, en, fa, ru, zh | 41 | 22 | 107 |

The public `experiments/html_semantic/generalization-corpus-seals.json`
records all 13 homogeneous manifest digests, counts and language totals.
An aggregate independent re-audit rehashed all 125 raw/reference pairs and
found zero repeated raw hashes or normalized URLs, zero historical source
identity matches, zero normalized exact or near-reference duplicates against
the old inventory and earlier new cases, and zero cross-partition domains or
publisher families. The historical exclusion inventory contained 8,356 domains,
7,728 family proxies, 23,486 raw hashes, 21,644 normalized reference digests,
21,565 reference sketches, and 20,041 normalized URLs. Screening reuses the
existing 128-minimum-hash five-token shingle algorithm and 0.80 Jaccard
threshold, including non-admitted historical raw datasets and prior consumed
holds. Publisher-family proxy is an exclusion heuristic, not a definitive
ownership determination; labels were also manually source-grouped.

Three Chinese development captures retain the original malformed control
bytes and native decode quarantine rather than erasing a safety denominator.
An additional lawful source family made clean Chinese records available.
Editorial labels include complete source-owned visible paragraphs and
independently annotated structure; source XPaths are evidence, not reparsed
with a potentially different HTML recovery parser. A source-visible forum
is admitted only after visible body counts reconcile with listing counts;
unknown parent/author/date fields are not inferred. Structured alternates and
controls record exact source payload, payload format, and residual source
chunks. Metadata disagreements remain unknown unless independently explicit.
Some pages have no independently known publisher, modification, or graph
parent fields: no accuracy claims are made for those cells. 
Source policy restrictions and inaccessible robots policies exclude pages.
Recent attempts also rejected overlapping historical publisher families,
dynamic report shells, missing explicit original-content republication rights,
and insufficiently supported conventional forum source permissions. This
leaves independent conventional forum validation limited to a single
Discourse family; separate conventional positive family remains in the sealed
final. Independent fragmented editorial and new canonical Article/BlogPosting
activation positives proved unavailable; only existing source-owned positives
and historical/development evidence support those opt-ins.

## Independent lane observations before integrated freeze

All results below used sealed **validation**, not final. Exact lane candidate
commits and native binary digests are retained in the private run evidence.
These are aggregate effects, not permission to change source labels or tune
on a validation case.

- Editorial strict/unclassified `9dc5542`: three validation cohort macro F1
  values 93.419%, 95.200%, 98.766%, identical with each new option in isolation.
  The already-existing join-control preservation profile yields matched
  baseline/option F1 values 93.419%, 99.641%, 98.766%; report this renderer
  profile separately from the extraction change.
- Source table header repair `2fd5664`, source support `4d865c5`: 35 editorial
  pages with eight labelled native grids. All tested modes 95.3% macro F1,
  8/8 exact source grids, 159 exact source cell anchors, 171 exact source span
  anchors; rendered exact table grids 3, headings 33, paragraphs 466.
- Alternate controls and canonical structured bodies `6b61d936` and
  `4c0ea40`: 35 independently labelled pages, 14 records (8 declared
  republish controls and six canonical structured bodies). All modes exactly
  recover the six baseline structured payloads; no control additions
  independently validated. 12/110 independently expected residual chunks
  were recovered, 31 false known-residual chunks and no invalid range or
  unmatched emissions. The separate flattened candidate `62a5e214` likewise
  did not improve the validation measure. New development families and
  synthetic activation positives are necessary but not independent validation
  gains.
- Metadata `235e455`: 35 independently labelled editorial pages, no measured
  improvement or regression across the matched prior full-metadata and
  candidate profiles; prior had already achieved largely complete known
  title/canonical/author metadata on this narrow reserve.
- Discussion integrated `18f1211`: six complete pages, 31 posts; all modes
  6/6 page reply counts, 29/31 identified, 16/31 exact rendered replies,
  body F1 93.094%, rendered visible F1 86.452%, raw F1 75.844%; graph
  corresponding 29/31, explicit body exact 17/31, author and posted exact
  29/31 each, known parent exact 6/6, zero invalid graph/thread or false
  discussion pages. No independent gains/losses and only one positive family.

## Admission

The exact runner pins the legacy reference, prior full-ownership reference
`5eb24db6abfe59112c043c47b4f8d6ea3fa6ca49`, reviewed descendant, immutable
flag list and matched renderer controls. For each new enabled flag, the native
authored fixture must produce a known activation-specific positive in its
isolated and combined profiles, absent in the prior; candidate old options
must be exact prior output. The previously reviewed full-channel synthetic
smoke remains required. Family uncertainty on new source-label ratios uses
paired family bootstrap; zero or one positive family produces an explicitly
unavailable interval rather than a misleading confidence claim. All output
remains aggregate only. Final admission is one-shot by the *set of sealed
manifest hashes* (not output paths); initial final seals must not be reused
after consumption. Candidate runtime, Lexbor, evaluator, options, seals and
synthetic preflight evidence are frozen before opening the final extraction
gate.

The complete registered prospective all-options runner at candidate
`4901e399c97180ecbcf2e6987b145f9b4cbe684e` passed both authored preflights
and 41 independent validation cases, aggregate digest
`a23b9789f85f8e4dff3235f5b6ca0b1f471977dcf3c9d8fcf8ec40e40cc702b5`.
All nine isolated new modes and combined were unchanged versus the matched
full prior at editorial macro F1 96.970%, forum body F1 93.094%, 6/14 exact
alternates, eight exact native grids and 171 exact source spans. Candidate
old-options scored identically. The parent predeclared the matched
`preserve_join_controls=true` primary profile before any final extraction,
based on development linguistic fidelity; the legacy comparator remains
unmodified and must not be conflated with that matched prior.
