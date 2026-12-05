# Independent extraction and discussion follow-up corpus

This is an aggregate-only protocol record. No article bodies, forum posts,
source comments, URLs of final cases, or final identities beyond manifest
SHA-256 are embedded here. The evaluator worker did not implement extraction
rules and did not expose validation/final cases to rule workers.

## Article cohort

The existing `scrubd-semantic-corpus-v1/labels/{dev,validation}.json` domain-separated
manifests remain development and validation, not new holdouts. The already
used prior semantic final cohort remains historical. The new article reserve
is built before candidate selection, without invoking any extractor, from
previously unused languages in the [ISPRAS multilingual NewsPage dataset](https://github.com/ispras/news-page-dataset)
research archive, labeled by independent source-node annotations. ISPRAS
associated research: [Varlamov et al. 2022](https://doi.org/10.1109/ISPRAS57371.2022.10076872).
The WebDAV archive snapshot was last modified on 2024-12-17; download bytes
are pinned privately by SHA-256, rather than treating mutable URL content as a
revision. Capture dates not supplied by the source are unknown. The reserve
uses only labeled editorial body text and supplied metadata, not whole-page
semantic region labels.

| Cohort | Pages | Registrable domains | Note |
| --- | ---: | ---: | --- |
| Historical dev | 8,889 | 4,576 | inspectable |
| Historical validation | 2,201 | 1,141 | aggregate assessment |
| Fresh final editorial | 607 | 31 | sealed; not yet extracted |

Final editorial counts: ca 6, fi 50, lo 49, mk 105, nl 96, no 82, si 46, sk 57,
sl 47, sq 59, tl 10. Do not imply Arabic, Persian, Russian or Chinese final
performance from this cohort. Those languages are represented in historical
article dev/validation and need separate reports. Multiple records on the
same publisher are correlated; compute domain-clustered uncertainty, not
IID page confidence intervals. The previously used 2,044-page semantic final
is not treated as fresh.

The new editorial reserve's exact manifest SHA-256:

`10b4d258afa7cd74af6efcc40a4d61524a0ceb6fc302f2cb2444c6c8121513b4`

`followup_reserve.py` reuses the historical reserve's pinning, dedup and
source-access screen. It includes historic original dataset source rows,
existing benchmark manifests and semantic manifests (including the earlier
final for dedup only), and historical ISPRAS source languages, then compares
registrable domain, domain-label family proxy, normalized URL, normalized HTML
and reference digest, and conservative bottom-128 five-token near-reference
sketch similarity >= 0.80. It rejected 63 historical-domain, 22 domain-label
alias, 53 explicitly restricted-access and 3 normalized-reference duplicates.
The domain-label proxy is not a claim to resolve corporate ownership. No
extractor was used to admit or label records. Verify with `corpus_verify.py`
and an explicitly supplied manifest hash.

## Discussion cohorts and scope

A complete visible capture means all visible reply/post owners in the supplied
HTML snapshot were enumerated independently of extractor output, including short
contributions, order, nested evidence and explicit local author/time metadata.
It does not mean inaccessible, deleted, dynamic, or later paginated posts were
fetched. When supplied original source reference is whole editorial text, that
reference is kept separately from the independently annotated discussion. For
source dates without a machine-readable value, the literal is retained and
machine-date accuracy is not scored. Flat position/quotes alone do not show
parent linkage. Source attribution and body text remain private.

| Cohort | Captures | Visible posts | Positive/negative scope |
| --- | ---: | ---: | --- |
| Previous development partial | 10 | 28 audited subset | not complete gold |
| Additional whole-capture development v1 | 5 | 16 | all positive |
| Additional whole-capture development v2 | 6 | 31 | 3 attached, 3 forum |
| Independent complete visible validation | 15 | 38 | 5 positive, 10 form-only negative |
| Fresh complete visible final | 8 | 15 | 4 attached/civic articles, 4 forums; 1 negative |

Validation comprises independent complete snapshots from unused dev-separated
benchmark domain families; includes multilingual and nested cases. Neither
its source paths/records nor individual predictions were passed to rule authors.
Authors receive only aggregate per-round metrics. A fresh validation result
is diagnostic if repeatedly reused; it is not final evidence. The supplemental
dev cohorts are inspectable. Manifest hashes:

- Dev v1: `f93fbcc9eacd999111315b2eb9d6a7152a5645a0a61e9ac571567d39377e9c53`
- Dev v2: `c27c1238f35a9b442ac3e59d826702ffc1199b734d92c9bb50846b88bf6f8089`
- Validation: `f66d695fd393c2bea25f0975823ee04f95bc131e606815a6701bfd50ca063693`
- Final mixed: `b254fbb674705b9941d3836fc993d814508d1a71f7a00ee01dcb99d1faa2e83c`

The fresh mixed reserve consists of ordinary public static HTML responses
from four PSL registrable domains, explicitly grouped into three publisher
families. It includes two standalone forum source families, two attached
article/comment layouts, and a local civic source, with one form-only negative.
Every admitted source/reference byte has a manifest hash and private original
URL/capture provenance. Source-provider robots and terms were checked;
restricted/login-only content was not retrieved. The snapshot labels were
created by direct source-DOM audit, not produced by Scrubbed, a competitor, or
trained model. They have one independent annotation pass, not multiple human
adjudicators. All final discussion captures are English; do not generalize to
all languages/CMS families. The small family count warrants explicit caution.

## Metrics and privacy

`evaluate_complete_threads.py` requires an explicit complete-visible-capture
scope; partial labels are rejected and must use `evaluate_partial_replies.py`.
Reply matching is based on exact normalized body text or body token overlap,
not author/date/topology, so metadata cannot choose its own assignment. A
body overlap F1 >= 0.5 identifies a reply (diagnostic, not exact correctness);
count extra replies as false positives only on complete-visible scopes.
Structured-body macro precision/recall/F1 are computed on concatenated reply
bodies; region-rendered body coverage is reported separately and includes
headers/metadata/control noise. An old plain-text comments channel without
reply records may recover region text but has no structured reply credit.
Region type-count overlap is deliberately distinct from correspondence:
a separate body-evidenced region match requires a substantive normalized
source body in visible rendered output or substantial structured body overlap.
This is conservative diagnostic evidence, not proof of source identity. At most
one independently annotated target discussion region per complete page is
supported; multiple targets are rejected rather than flattening local IDs.
Cross-region checks and rendered body coverage report raw and Markdown-visible
channels independently. Structured reply body fidelity remains raw text, not
Markdown-rendered, to preserve the typed body contract. Invalid actual thread
topology receives no parent credit. Known incorrect present metadata is counted
separately from missing; unknown metadata is not a negative value. Explicitly
absent metadata can be scored as false attribution.
Use paired domain/publisher-family cluster resampling. A confidence interval
from very few independent families is descriptive, not broad proof.

All reports contain only aggregates. Source HTML, references, record-level
prediction output, private source paths, original authors and reply text stay
in the local user-owned cache (mode 0700 directories, source artifacts 0600).
Do not publish or commit them. The source data is held solely for authorized
local extraction research; upstream publisher or contributor rights remain
unchanged. No paywall bypass, hidden comment retrieval, login, or publication.

The private reserve report records original source identity, path, hashes and
capture/snapshot time. To process deletion or withdrawal, identify each record
by original source URL or digest in the private manifests, quarantine the
sealed cohort and derived per-record analysis, remove its source/root/reference
and duplicate original capture files (or the whole private source archive if
it is an aggregate JSON export), and regenerate selection excluding the
deleted identity. The old seal must never be reused after such a mutation;
revoke it and report a new independent manifest hash. Aggregate reports do not
contain private text. Temporary private worktrees contain only code, tests and
aggregate metrics. No deletion request has been received or executed.

## Reproduction

Use the existing private benchmark environment (lxml, publicsuffix2) and
pinned historical source paths. `followup_reserve.py` takes the private new
language directory, private output, historic benchmark cache, historic DAnIEL
manifest directory, pinned DAnIEL checkout, and semantic cache; fix the list
of source files before running it. `evaluate_complete_threads.py` accepts a
private manifest and ordered named native probe binaries. `--partition final`
requires the exact sealed manifest hash and verifies every reference before
invoking extraction. The final run is reserved for a frozen reviewed candidate.
The evaluator tests are redistributable authored cases; no private records in
tests. The corpus scripts and test entry points were checked with:

```
python -m unittest test_followup_reserve test_complete_threads \
  test_partial_replies test_evaluate_splits test_corpus_protocol
```

26 tests passed on the private evaluation environment (2026-12-05).

### Final four-way campaign

`run_followup_final.py` compiles `followup_quality_probe.d` against immutable
Git archives of the exact baseline, accepted article-only commit, frozen
independent-discussion commit, and combined commit. The probe invokes the
actual V3 source metadata and article Markdown or independent-discussion
stages, preserving child roles and structured reply records. For legacy
mixed comparisons it additionally invokes the legacy `extractMainContent(parsed.tree, true).comments` auxiliary library
return, which earns only rendered text coverage, not structured reply credit,
and is neither an emitted stage child nor a bounded metadata extension.
It verifies both sealed reserve hashes and every source/reference byte before
compile, after compile, and against the pinned row before each native batch.
The canonical private user-owned admission ledger is keyed by the two seal
identities rather than source or output path, so copying a reserve does not
admit a second campaign. This is operator-enforced, not protection against a
malicious local account owner. Subprocess failures suppress source paths and
private stdout/stderr. An immutable freeze report records code and binary hashes,
Lexbor SHA-256, source commits, and evaluator commit. Article content is scored
as actual visible Markdown, plus ordered block retention at beginning/middle/end,
strict labeled metadata, macro/micro quality, abstention and low-overlap false
success. On the four independently DOM-annotated article captures, rich structure
count overlap and literal caption retention are available; no rich structure
claim is made for ISPRAS text-only labels. Domain-cluster paired intervals and
per-language/type/size aggregates are emitted. No record-level text is logged.

### Metric review correction (before final)

Independent review found that type-count overlap did not establish region
correspondence, raw Markdown could hide visible contamination, invalid actual
thread topology could receive parent credit, and a copied reserve could bypass
a path-local run marker. The narrow repairs are tested with authored cases.
All validation candidates v1–v8b were replayed with the corrected evaluator;
structured raw body/author/date/exact/topology values and region count numerators
were unchanged, and every count overlap on this cohort had substantive body
evidence. No candidate emitted a known incorrect-present author/date or visible
contamination marker. Most recent validation v8b: 3/5 body-evidenced regions,
33/38 replies identified (35 emitted), 24/37 authors, 1/3 dates, 32/37 parent,
0/38 strict exact bodies, 46.10% structured raw body macro F1, zero/10 false
form-only regions. The separately rendered **visible** body macro F1 is 43.06%
(v1/v2 14.57%, v3–v5 32.84%, v6c–v8b 43.06%). The old auxiliary legacy library comments return
produces 75.46% plain rendered body macro F1 but falsely emit discussion on all
10 form-only pages and have no structured reply records. Earlier supplemental
region-body scores had been on raw text and must not be called visible scores.
Neither metric replays nor tests invoked the sealed final cohort.
