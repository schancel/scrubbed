# Semantic HTML experiment corpus protocol (v1)

This evaluation-only corpus workstream does not change production extraction,
train a model or invoke a Scrubbed extractor. The reference is v1.1.0
(`806f4048322520c831135d17389ecf6e5aff7a8d`); the earlier 525-page final
reserve and all previous development/validation/historical-holdout sets
are historical for this experiment, not a newly untouched test.

## Fixed development and validation views

The existing frozen global domain/content partitions and private ISPRAS,
DAnIEL and further news datasets are retained. The sole exclusions from
these views are three records without a reliable registrable domain. All
source paths in the new views are absolute and are not moved or duplicated.
Each source HTML byte hash must match the source manifest before the view
is admitted (including excluded unknown-domain rows).
The source manifest identities are retained in private `view-report.json`.
The script refuses a new output if the directory exists; replay into a new
location and compare manifest hashes.

| Partition | Rows | Registrable domains | Known primary types | Unknown primary | Manifest SHA-256 |
|---|---:|---:|---:|---:|---|
| Development | 8,889 | 4,576 | 4,235 | 4,654 | ffa311842b512a01aebce2b5533e0c296a9462511d9bd24dc1b890a471dddc29 |
| Validation | 2,201 | 1,141 | 1,077 | 1,124 | 510f15d9ccdbb59cd0c80dd43192d60a3ec5e4affb72b1ca455f35213626659d |

The views have zero common domain or exact HTML identity. Primary labels
are WCXB's existing labeled page types (not claimed to be all-manual
annotation; the benchmark uses model-generated initial annotations and
human review) or the article labels of Zyte, ISPRAS and DAnIEL. WebMainBench
Normal/Conversational/raw style is not an independent primary page-type
label, so its primary label is unknown rather than negative. Primary
type counts dev/validation: article 3,797/952; forum 77/18; listing 66/17;
collection 50/27; documentation 59/12; product 67/16; service 119/35.

Each row preserves the old `split` field (dev or heldout) for existing
evaluation tools and adds:

- `partition`: dev or validation; final is used only for the fresh reserve.
- `page_type`: article, forum, listing, collection, documentation, product,
  service, or null (unknown).
- `presence`: map of article, discussion, listing, collection,
  documentation, product, service, liveblog, table to true, false or null.
  For existing exclusive primary labels, **only the positive corresponding
  presence is known** (forum maps to discussion); all other labels remain
  unknown. No negative attached-discussion examples are inferred from article
  data.
- `label_basis`: provenance category for the label.

Any supervised classifier or calibration must mask unknown labels, treat
the exclusive primary task separately from the presence task, and avoid
disclosing document content. The development manifest is not an independent
test and the validation manifest must not be used to fit thresholds or
repeat the same hypothesis until it passes.

## Independently authored mixed-document labels

We authored a small, synthetic, redistributable fixture slice separately
from the runtime implementation and before inspecting candidate outputs.
Each document's content and ordered source units are specified by its
author, then embedded into the authored HTML. No extractor or model
produced these labels. Distinct development, validation and final source
templates, content and synthetic family identities are used. The
fixture authoring script and source files are in private corpus storage to
avoid showing validation/final markup to implementation workers. Synthetic
content is not publisher content, and no real user identity is intended.

| Partition | Rows | Manifest SHA-256 |
|---|---:|---|
| Development | 12 | c2caca5e86a5307f550cf53addb70d344b697b3fc7ced51267ef789f6934e3b9 |
| Validation | 8 | f4c896bb9aea8155beb98e9d941b685ab0e022bd574543e6ca1f005809861ead |
| Sealed final | 8 | 88f7a783b8b6f0a219c7f425795acc6f2bdd5617d5e5e707f53148961eb7684f |

Cases include standalone forums, nested and flat attached discussions,
editorial quotations and interview responses that must stay in the article,
empty composer controls that are not discussions, articles with table and
caption structure, liveblogs, distinct articles in one page, documentation,
and listing content. Languages include English, Arabic, Persian, Russian
and Chinese. Source order, per-document gold, region markers and explicit
reply IDs/parent evidence/author/timestamp are independently authored:

```json
{
  "documents": [
    {"type": "article", "gold": "<private-file>", "required": ["<source unit>"],
     "forbidden": ["<foreign or chrome unit>"], "replies": []},
    {"type": "discussion", "gold": "<private-file>", "required": ["<source unit>"],
     "forbidden": ["<foreign or chrome unit>"], "replies": [
       {"id": "source-id", "parent_id": null, "author": "<authored name>",
        "timestamp": null, "text": "<source unit>"}
     ]}
  ]
}
```

All authored presence labels are explicit booleans. For contextual block
training, exact matching of a source text unit to one unique authored
required/forbidden category is an independent label. Unmatched or
ambiguous text (including neutral headings) remains unknown; do not
invent a negative label, and do not use whole-document token overlap
as block ground truth. The small scale of these fixtures cannot establish
real-world mixed-document prevalence or statistical generalization.

## Fresh reserve admission protocol

The old campaign's public WCXB checkout already contains all 2,008 rows,
including its upstream 511 test rows; all are historical and not available
as fresh evidence. Instead, the new reserve uses independent public research
archives not previously evaluated in the old campaign. Public corpus
repository licensing is not a transfer of rights in third-party publisher
HTML or references. No new publisher access was attempted; no live article
fetch, paywall bypass, hidden-content recovery, or final extraction was
performed. Pages with an explicit machine-readable
`isAccessibleForFree: false` marker are excluded conservatively. Absence of
this marker does not prove rights or access status; no restricted extraction
is authorized.

Sources (immutable upstream identity where available):

- [Fundus evaluation, 2024](https://github.com/dobbersc/fundus-evaluation/tree/d43db54b2b393ae10a5114a2bddc512b11bf3227):
  80 manually extracted English articles with original paragraphs and known
  publisher identities/URLs, MIT repository; SHA-pinned source checkout.
- [DAnIEL v2.1 multilingual news](https://github.com/rundimeco/waddle/tree/be875ce12ad9e23ef68ef7f3b0605db6d06bcdb1/corpora/Corpus_daniel_v2.1):
  unused English/Russian/Greek/Polish source pairs from 2011–2012, manually
  cleaned reference text, repository GPL-3.0. Chinese pairs were used in
  the earlier campaign and are historical exclusions. Original full URL
  is not supplied; host and capture date are explicit in archive filename.
- [ChatNoir Web Content Extraction Benchmark, SIGIR 2023](https://github.com/chatnoir-eu/web-content-extraction-benchmark/tree/36be6d9c4f96d3c613c21144c4d39e5d0cce93af):
  combined reference archive, Apache-2.0 repository; independently
  human-labeled legacy extraction datasets. Archive LFS SHA-256
  `ed4e57ecad343cdce51d06fa560c1f50965367ea6714cd08e85a439102bc4b1a`.
  Only CleanEval and CleanPortalEval records with known source domains are
  eligible. Other subcorpora either overlap the previous Zyte corpus or
  lack explicit URLs; do not guess domains by parsing arbitrary source links.
  Primary page types and languages remain unknown; no new genre annotation
  was inferred.
- [ISPRAS annotated multilingual news](https://github.com/ispras/news-page-dataset):
  additional untouched language source files from the official public
  research share. Local source-file SHA-256 anchors the upstream file
  identity; publisher rights remain separate.

Admission uses all historical cache manifests (including raw imported and
partition manifests), the earlier entire original news reserve source,
original WebMainBench and ISPRAS source files, and original Chinese
DAnIEL pairs. This screens even previously rejected imports where their
source identity is available. Exclude by registrable domain, conservative
domain-label alias proxy (not verified common publisher ownership), canonical
URL identity (scheme/fragment disregarded), raw and newline-normalized
HTML SHA-256, and normalized reference SHA-256. Within reserve admission,
exclude repeated URL/HTML/reference identities as well.

A deterministic bottom-128 sketch of unique hashed five-token shingles
adds an approximate near-reference screen (estimated Jaccard >=0.80).
Han and Japanese characters are individual tokens; other languages use
Unicode word tokens. Small references with fewer than ten distinct shingles
are only screened exactly. A hash inversion index makes the check practical;
its candidate lower bound is ceil(0.80 × max(sketch sizes)), which includes
short sketches with nine shared hashes among eleven combined hashes.
The sketch is a content similarity exclusion, not proof of no near-duplicate
template: related domains with unrelated names, shared CMS templates and
publisher aliases may remain. No fitting against future extraction output
is permitted. Domain-clustered uncertainty should be reported in evaluation.

No content or page-level classification gold is generated from extraction.
No final extraction or feature analysis may occur before the coordinator
declares the candidate and evaluation protocol frozen. The same final
manifest and source bytes must be supplied to the baseline and candidate,
and conclusions must not lead to tuning against it.

## Sealed reserve inventory (before any extraction)

Manifest SHA-256:
`05a600aceac2ebeb1aeee691334945fcfee515e697e6b07dd99d7f523ae25598`.
After independent review, the short-sketch prefilter was corrected and the
full admission rerun before any extraction. The corrected seal lives at
`final-reserve-sealed-v2`; both manifest and admission report remained
byte-identical to the superseded, never-evaluated v1 seal.
The newly untouched real reserve has 2,044 pages across 770 registrable
domains, including 1,526 annotated news articles across 337 domains.

| Source | Admitted pages |
|---|---:|
| Fundus 2024 English articles | 20 |
| DAnIEL new-language archive articles | 932 |
| ISPRAS new-language articles | 574 |
| ChatNoir CleanEval | 478 |
| ChatNoir CleanPortalEval | 40 |
| Total | 2,044 |

Known language counts: English 286; Polish 226; Greek 187; Russian 253;
Amharic 50; Bulgarian 196; Thai 131; Ukrainian 47; Vietnamese 100;
Traditional Chinese (zh-tw) 50; unknown 518 (legacy generic datasets).
The archive and language distribution are deliberately different from the
old final set, not a natural-traffic sample. Only annotated article rows
are eligible for the primary news retention metric. Generic legacy
records support content quality only, not primary type confusion.
The fresh real corpus does not independently label attached discussions;
that task is covered by the small sealed authored reserve, not inferred
from the real articles' primary labels.

The historical exclusion inventory covers 40 source identities, 7,443
registrable domains, 15,415 unique normalized reference hashes, and 15,359
near-reference sketches. Of the 3,193 selected raw source records, 1,149
were rejected or unavailable:

| Reason | Records |
|---|---:|
| Historical domain | 401 |
| Domain-label alias proxy | 126 |
| Unknown domain | 160 |
| Unpaired DAnIEL source | 355 |
| Invalid reference | 1 |
| Exact HTML duplicate | 3 |
| Exact normalized reference duplicate | 26 |
| Approximate near-reference duplicate | 17 |
| Explicit restricted-access marker | 60 |
| Total | 1,149 |

The six newly downloaded ISPRAS source files came from the official
[public multilingual share](https://nextcloud.ispras.ru/index.php/s/gkttoE637s9kxfJ);
their pinned local source SHA-256 identities are:

| Language | Original rows | SHA-256 |
|---|---:|---|
| Amharic | 50 | 95270e1e6fe080f4e619e06d88ff205aed78568998a3e69b514a4e78040e113b |
| Bulgarian | 247 | 502ab1dba6e1e6065e0ea66db58f7f505d53450243cf3a2c19b7ce2b68da5189 |
| Thai | 131 | 55a2ed55625434e2956057e12e4cef2897e8369556c36db4c97c53df3e7b003e |
| Ukrainian | 47 | 1fbfb679dc4ccb95d4011e72d0cb7943bd2fccd4a5c4f20135cf891d901c53dd |
| Vietnamese | 101 | ea28c870a9c86b5ef748aeac43d51f499eb17bc879ffcd7c03ec4175b636bf20 |
| Traditional Chinese | 85 | 95c6ebfb685c8cbae66dd6ec6b9c170d133f4b807ba28e948926e7ff2449ca70 |

Raw HTML and reference bytes were verified against every admitted row and
the sealed manifest hash using the independent `corpus_verify.py` tool;
the eight authored final records were also verified. Both checks emit
only aggregates and no extraction. The fixed dev/validation views were
independently replayed byte-identically. No implementation/model result
was inspected to select final records.

## Reproduce and private storage

The private cache is `~/Library/Caches/scrubd-semantic-corpus-v1/` with
mode 0700 directories, mode 0600 generated files, immutable split manifests,
and provenance reports. This is a **procedural seal**, not a separate
OS access-control identity: cooperating workers run under the same user
account and could technically read these paths. Implementation lanes are
not given the final inputs and must never inspect/use them. Only the
coordinator's designated final evaluator may access them after candidate
freeze, with the recorded manifest/hash and verified source bytes.
Generate the views with:

```sh
python experiments/html_semantic/corpus_manifest.py \
  "$old_cache" "$old_daniel_split" "$private/new-label-view"
```

Reconstruct the reserve only from the pinned private checkouts/archive and
the recorded original cache; use the new output directory and compare its
manifest SHA and aggregate report. The importer never invokes an extractor
and never logs private text. It was run with Python 3.12.14, lxml 6.2.1 and
publicsuffix2 2.20191221 (the same registrable-domain library version as
the historical partitioning). For example:

```sh
python experiments/html_semantic/corpus_reserve.py \
  "$old_cache" "$old_daniel_split" "$fundus_checkout" "$daniel_checkout" \
  "$chatnoir_tar" "$private/new-reserve" \
  --ispras-source "$sources/am.json" --ispras-source "$sources/bg.json" \
  --ispras-source "$sources/th.json" --ispras-source "$sources/uk.json" \
  --ispras-source "$sources/vi.json" --ispras-source "$sources/zh-tw.json"

python experiments/html_semantic/corpus_verify.py \
  "$private/final-reserve-sealed-v2/manifest.json" \
  05a600aceac2ebeb1aeee691334945fcfee515e697e6b07dd99d7f523ae25598
```
 The combined tar is checked against its known
LFS SHA-256 before extracting a private temporary source tree. No extraction
outputs are stored here. Third-party HTML and reference files remain outside
Git, and the final synthetic source material is never exposed to developers
before final evaluation.

Each record retains source corpus, source identity/URL or explicit null,
capture date where supplied, HTML/reference content digests and private
file paths. For deletion, use the private manifest to identify the affected
source and derived HTML/gold pairs; remove any private copies including the
downloaded upstream archive if required. Changing any frozen manifest or
source invalidates the corresponding identity and results; do not silently
re-use an old metric after deletions. Public commits/reports contain no
private source/reference text or personal user discussions.

The synthetic protocol test suite is run with the existing private evaluation
venv (`lxml`, `publicsuffix2`):

```sh
python -m unittest discover -s experiments/html_semantic -p 'test_corpus_protocol.py'
```

## Subsequent development-only annotation supplements

These are separate from all originally fixed manifests. They do not
redefine the original validation or the sealed final reserve.

- Independently authored multilingual mixed supplement: 17 pages, 27
  explicitly expected documents, EN/AR/FA/RU/ZH. Private manifest
  identity `9cd79a61900ef978b33e890259a710c803e7b59020ae873942a762e02665fdd3`.
  Authors are synthetic; no actual publisher or private article text.
  Independent authoring was completed before candidate output inspection.
- Real partial reply audit: 10 existing development pages in 10 domains
  (7 attached article discussions; 3 standalone forums). Manifest identity
  `370ef24289c2810a2e635e0eb5ff3bed804fc94f5e98a6732d5a4d1e52450a5b`.
  Audited raw source SHA and original DOM source XPath evidence, independently
  supplied primary gold, 28 exact normalized visible reply bodies, 28
  explicitly marked author values, 16 machine-readable timestamps, 19 known
  source parent positions (four nested edges); nine parent positions unknown.
  Source language attributes EN8/RU2; Persian candidates did not contain
  auditable visible replies. Excluded explicit restricted-access markers and
  no restricted source recovery was attempted.

Real attached discussion annotation is deliberately **partial**, not a full
discussion reference. `annotation_scope`, `gold_basis`, source XPath and
`author_known` / `timestamp_known` / `parent_known` distinguish auditable
evidence from unknown; unknown flags are neither negatives nor fabricated
roots. Unannotated output replies cannot be counted as false positives.
For attached threads, only selected visible body markers and known metadata/
topology can be scored. A standalone forum's independent supplied full
primary reference supports a separate primary-content diagnostic, but its
reply annotations remain partial. Do not use this sample to claim unbiased
real-world split recall or precision.

The evaluator `evaluate_partial_replies.py` is explicitly development-only.
It scores one-to-one body overlap (exact first), requires substantial identity
before scoring metadata, rejects ambiguous topology and reports original raw
and optional visible Markdown marker channels. No article, reply, source XPath,
publisher URL, or per-page result is emitted to public logs.
