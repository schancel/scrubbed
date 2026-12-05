# Extraction optimization ledger
Base: 06271ab. Start: 2026-12-05. Existing benchmark observations are historical, not untouched final tests.

## Research hypotheses
- [Trafilatura extraction overview](https://trafilatura.readthedocs.io/en/latest/extraction-overview.html): independent metadata extraction, primary rule-based path and conditional alternatives using paragraph length/link density. Test explicit publication metadata fallback before adding expensive inference.
- [Web2Text](https://arxiv.org/abs/1801.02607): adjacent DOM blocks provide correlated evidence. Test deterministic structural aggregation instead of adopting a neural runtime.
- [Trafilatura evaluation](https://trafilatura.readthedocs.io/en/latest/evaluation.html): compare against robust baseline and multiple benchmark categories, not selected news examples.

## Iteration 0
Existing corpora are private, observed previously at aggregate level. New group-held validation is useful but cannot be called wholly untouched; reserve fresh independently annotated data for final evaluation.

### Partition v1
9,882 unique HTML digests: development 5,730; validation 1,407; historical holdout groups 2,745. Linked registrable domains, exact normalized reference text and HTML digest are grouped across corpora. Previously observed holdout groups cannot enter tuning. Uses publicsuffix2 2.20191221; publisher aliases/near-duplicate templates and fresh final test still outstanding.

### Iteration 1 — explicit JSON-LD publication evidence
Candidate 14e0460. WCXB global development partition: exact dates 191/513 -> 212/513, exact titles 374/958 -> 375/958. Validation: dates 49/137 -> 53/137 (+2.92 points), titles 98/265 -> 99/265. Author and snippet scores unchanged. Candidate passed targeted unit tests; independent review and full gate pending. Keep dateModified separate; no inferred publication dates.

Baseline replay of global split: development macro F1 57.30% (5,730 records); Zyte validation macro F1 97.17%, recall 99.97%, precision 94.63% (18 records, small sample). Extend evaluation by corpus and HTML size, plus micro overlap. Prior news holdout remains historical; new final corpus acquisition in progress.

Iteration 1 accepted: PR #618 merged 3fac819175beb417ef4d63aae258504abdd34499. Full 103-module gate and independent correctness/test review passed.

### Iteration 2 — timestamp syntax
Candidate 6357168. Explicit fractional seconds / numeric offsets without colon, calendar and timezone bounds retained. Development date matches 212/513 -> 239/513; validation 53/137 -> 57/137 (+2.92 points). Author/title and content-snippet counts unchanged. Rejected separate itemprop time/meta fallback after zero development improvement, without consulting validation. Correctness review clean; full release gate pending.

### Fresh final test reserve
[Article extraction dataset](https://github.com/AndyTheFactory/article-extraction-dataset), checkout cf3e2959ffc4fde13e0714d2b6d50c2bd220ed3b (Apache-2.0 repo, private HTML/reference storage). 424 source records; after excluding domains, exact HTML and normalized references overlapping existing partitions, 272 records /135 domains reserved. No extraction evaluation performed. Final holdout directory optimization-final-news-v3. Do not tune against this set.

Iteration 2 accepted: PR #619 merged a7d8e72178d67e36b66ab658dde65613f01036ef; independent correctness/test reviews and full forced 103-module gate passed.

### Iteration 3 — explicit editorial subtypes
Candidate 4f1b806. Global validation authors 57/121 -> 60/121, dates 57/137 -> 59/137, title unchanged 99/265. Development authors 207/498 -> 231/498, dates 239/513 -> 249/513. No snippet changes; both reviews clean, full gate running.

### Content iteration 1 — coherent enclosing article expansion
Candidate 2898550. Global WCXB article validation F1 76.98% -> 81.69%, recall 78.01% -> 83.90%; Zyte validation unchanged (18 records). Development Zyte F1 90.03% -> 92.02%. Independent verifier reproduced unrelated nested article included by promotion: confirmed blocker, repair pending. Independent performance repeat p95 15.77 -> 26.29 ms; worker's interleaved test 14.10 -> 15.62 ms, so tail cost needs remeasurement/optimization. Do not land uncorrected candidate.

### Structural measurement
Markdown AST count comparison (markdown-it-py 3.0.0) plus approximate reference-block retention. Development 945 WCXB records with gold Markdown: 36,828/69,550 reference inline blocks matched; heading count overlap 6,078/11,426, tables 90/204, quotes 50/348. Counts are not semantic one-to-one fidelity; no gold image annotations. Candidate measurement in progress.

Further research:
- [Mozilla Readability source](https://github.com/mozilla/readability): scored paragraph ancestors, sibling aggregation, link-density discount. Our experiment uses semantic article containment rather than copying implementation; independent nested-article boundary must be retained.
- [Boilerplate detection using shallow text features](https://www.khoury.northeastern.edu/home/vip/teach/IRcourse/6_ML/other_notes/Boilerplate%20Detection%20using%20Shallow%20Text%20Features.pdf): text/link density and neighboring blocks provide signals without language-specific token lists. Candidate guarded by retained prose and link-density evidence.
- [Resiliparse HTML2Text](https://resiliparse.chatnoir.eu/en/stable/api/extract/html2text.html): independent formatting, comments, metadata and content selection controls; maintain shared tree for plain and Markdown output.
- [Multilingual evaluation SIGIR 2025](https://doi.org/10.1145/3726302.3730234): performance varies by language and structural complexity; DAnIEL provides a useful Russian/Chinese/Polish/Greek/English future reserve. Current final news reserve is mostly English; do not claim multilingual coverage from it.

Final reserve regenerated from original, non-deduplicated manifests in optimization-final-news-v4; still 272/135 domains and no extraction evaluation. Structural development prototype candidate matched 38,956/69,550 blocks vs 36,828 baseline, but nested-article blocker prevents acceptance pending repair.

Iteration 3 accepted: PR #620 merged a333e1246a79aee3b88884fe70d7e29e62cd21da, independent review and 103 modules passed.

### Content iteration 1 repaired and accepted
f34c9fa vetoes promotion encompassing independent nested articles, retains safe lower ancestor, reuses original sibling arrays. Independently reproduced prior leak and verified exclusion. Global WCXB article validation F1 81.69% (baseline 76.98%) retained; overall validation F1 55.93 -> 56.86%; no selection coverage change. Interleaved p95 17.21 -> 18.33ms (+6.5%); independent serial p95 15.86 -> 20.94ms (+32%, absolute +5ms), median and RSS essentially unchanged. Meaningful recall benefit justifies measured tail tradeoff; continue optimizing. PR #621 merged 8afdb6843b2d519b8afd71af54ba5fe942b9645a, combined full 103-module gate passed.

### Iteration 4 — corroborated title heading
b31158f: use sole H1 only when selected ambiguous-free title exactly equals observed H1 + separator + independently selected site name. Preserve evidence/provenance. WCXB development titles 375/958 -> 414/958; validation 99/265 -> 110/265 (+4.15 points). Other fields/snippets unchanged. Both independent reviews clean; combined release gate running.

### Content iteration 2 — visibility (working)
Development Zyte ties contained duplicate hidden articleBody nodes and separate visible text. Explicit inline display:none pruning hypothesis; rejected indiscriminate hidden attribute pruning after development article regression (streamed DOM suspense). No hidden-content extraction or paywall access. Pending validation and review.

Iteration 4 accepted: PR #623 merged 2382714145888a2c597c7d91317db34ac9e12060; combined full gate passed.

### Iteration 5 — explicitly scoped author microdata
892b3ac, repair b31a63b excludes item-valued name properties; independent verifier reproduced wrong employer attribution and confirmed repair. Dev author 231/498 -> 235/498; validation 60/121 -> 61/121, no other field/snippet changes. Rejected OGP profile URL reconciliation after no validation gain. PR #624 merged 80f8fd863a4ea38aa345f2a517b74df0e4a3576b; full combined 103-module gate passed.

### Content iteration 2 repaired
1266b72 + 7762f42. Explicit inline display:none only, no hidden DOM extraction. Broad validation macro F1 56.86 -> 57.12%, recall 55.327 -> 55.301% (small decrease), coverage 1162 -> 1155. Zyte dev F1 92.02 -> 93.68 and two ties resolved; validation unchanged. Independent CSS false-hidden regression repaired by rejecting braces/brackets; hidden structured scripts cannot rescue; marked unrelated chrome can permit separate visible JSON-LD, ambiguous classless hidden article still conservatively abstains. Independent reviews clean; combined gate running. Rejected blanket hidden attribute removal due streamed article DOM loss.

### Additional multilingual evidence
[ISPRAS Russian annotated news](https://github.com/ispras/news-page-dataset), public research download of 722 pages, private local storage. After excluding missing body labels/overlap: 510 dev, 132 validation, 72 final; domain separation enforced, final untested. Original baseline dev macro F1 81.40%, micro F1 89.36%, 500/510 nonempty. Title exact 256/503, author 34/186; raw Russian date labels are not comparable to ISO outputs (0/499 exact is not a useful date quality estimate); use separate normalized-reference metric in future. Public dataset also lists Arabic, Persian, Somali, Swahili, Urdu, Japanese, Chinese; acquiring these seven annotated files, no live scraping or redistribution.

### Iteration 6 — separate modified date
83a2e9d adds distinct bounded internal modification-date evidence and an optional selected modified-date annotation extension; frozen standalone v2 format unchanged, no publication date substitution. 24 targeted modules and release-active document metadata integration passed, independent tier3 reviews clean. PR #626 merged 2699dda13890e0de7fe1d3487415f1b9940a35ca; full gate 103 modules passed.

### Iteration 7 — scoped multilingual publication-date recovery
01cb049 with independent locale metric baab65f, explicit editorial microdata only when no valid prior evidence. Comparable Russian dates: dev 87/406 -> 176/406, validation 12/111 -> 23/111 (+9.91 points). 21 unsupported validation labels excluded independently of output. Somali dev 3/83 -> 83/83; no comparable Somali validation; WCXB unchanged validation. Independent reviewers and full 103-module gate passed; PR #627 merged 151ae5a2e8cc7207bb4c9ca905bd8aaecc7fe11d.

### Expanded multilingual data
Private ISPRAS multilingual public share: Persian 146 dev; Japanese 47 dev/49 validation; Somali 85 dev/4 final; Swahili 71 dev/42 validation; Urdu 50 dev; Chinese 333 dev/250 validation; Arabic 1714 dev/286 validation/154 final. Excluded cross-corpus domain/HTML/reference matches. Some languages have too few domains for independent within-language validation; no artificial page-level splits. Russian 72 and multilingual 4 and Arabic 154 reserved final records untouched, alongside 272 fresh news records.
Chinese development F1 60.27 -> 94.50% (114 -> 0 ties) from landed visibility changes; Russian 81.40 -> 81.78%; Arabic 76.54 -> 76.63%; Russian exact author 34/186 -> 88/186, title 256/503 -> 278/503. Explicit metadata probe measures capture URL agreement and declared lang, not canonical identity/language inference ground truth.

### Controlled native timing and structure
Five interleaved 118-page Zyte dev repetitions (590 observations each, disk read excluded): initial/current parser+selector p50 1281/1338 us; p95 3938/3965 us; 628.7/613.9 docs/s. Distinct from process-startup-inclusive tail. Ordered Markdown text-block matching on 945 WCXB dev pages improved 30,840 -> 32,758 of 69,550; beginning 10,965 -> 11,639; middle 10,047 -> 10,685; ending 9,828 -> 10,434. Approximate intersection threshold 90%, one output block used at most once.

### Content iteration 3 — typed forum scopes, repaired
88b9dac initially improved forums but leaked unrelated nested Article/Product comments and untyped widgets; repairs 69e3133 and b658237 fence arbitrary intervening item scopes, allow only typed reply paths. Independent verification of all leak regressions passes. WCXB validation forum F1 27.94 -> 32.29%, recall 18.34 -> 24.65%; global 57.12 -> 57.18%; article quality and coverage unchanged. Full combined gate running.

### Content iteration 4 — qualified candidate below short winner (pending)
87a1ab9: only when winning candidate clears score but fails minimum length, consider qualifying visible semantic candidate from existing top16, actual retained floor, uniqueness and low link density; precision mode unchanged. Chinese dev 94.50 -> 94.80%; WebMainBench validation 57.03 -> 57.85%; Russian validation 78.57 -> 79.27%; Arabic validation unchanged. Independent review pending.

Research: [Dragnet](https://github.com/dragnet-org/dragnet) combines block classifiers and density/structural features; [dom-smoothie](https://github.com/niklak/dom_smoothie) provides processed DOM and metadata independently of rendered strings; [Dripper](https://arxiv.org/abs/2511.23119) constrains semantic-block labels against original tree. These support independent block evidence and retained-tree fidelity, not an LLM runtime dependency.

Content iteration 3 accepted: PR #628, c3e2b71f35de923a55d882e2e07823245c9126d6. Content iteration 4 repaired (73d11b5): negative root/ancestor context veto, independent regression and benchmark reviews confirmed no subgroup F1 regressions across 14 reports. Accepted PR #629, c416b255620b0e9e44f455be767d21a65f798fe0; full forced 103-module gate passed.

Partition audit: 8,686 development, 2,166 validation, 2,745 historical, 502 fresh final across 153 domains; exact HTML hashes verified. Missing-domain/URL sentinels and empty gold references exist in historical WCXB partitions; no nonempty cross-partition domain, URL or reference matches. No final extraction. Extended metadata probe requires product main with modifiedDate; compile against >=2699dda. Cluster bootstrap intervals use domain resampling (record fallback for missing domains), page-weighted macro differences, and omit intervals for singleton clusters; empty gold pages retain the historical score convention. Development-only paired delta at 2699dda vs initial: +1.16 pp overall (95% interval approximately +0.91 to +1.41), +3.66 pp Zyte (+0.67 to +7.95); not final generalization evidence.

Post-#629 independent corpus comparison against initial 06271ab: 1,407 global validation records macro F1 delta +1.908 pp (domain-clustered 95% interval +1.335 to +2.517); WCXB +3.205 pp (+1.646 to +5.082); primary Zyte small validation unchanged, 18 records. Ordered reference-block retention on 261 WCXB validation pages improved 5,632 -> 6,248 of 18,941 (begin 2,126 -> 2,329; middle 1,814 -> 1,998; ending 1,692 -> 1,921). Heading count overlap 1,249 -> 1,449; paragraph 5,720 -> 6,282; table and quote count overlap unchanged. This identifies structural fidelity as a remaining independent optimization target.

- [jusText algorithm](https://github.com/miso-belica/jusText/blob/main/doc/algorithm.rst): combines length, link density and language-specific stopword density; revises uncertain blocks using surrounding confident blocks. Our multilingual guard favors link and structural evidence over mandatory language dictionaries.
- [Web2Text (ECIR 2018)](https://arxiv.org/abs/1801.02607): jointly classifies adjacent textual DOM blocks with unary and pairwise potentials. A bounded deterministic equivalent could use strong adjacent prose and shared ancestry as corroboration, rather than import neural runtime costs. Existing ancestor promotion experiments are partial structural analogues; independent unrelated article boundaries remain essential.
- [Simplified DOM Trees for Transferable Attribute Extraction](https://arxiv.org/abs/2101.02415): transferable attributes benefit from neighboring DOM context, relevant to scoped author/date evidence. No implementation copied.

Post-#629 resource remeasurement (paired interleaved 118-page Zyte dev, current c416b25 vs initial 06271ab): parser+selector p50 1,569.5 -> 1,494 us, p95 5,141 -> 5,190 us, 490.4 -> 512.6 docs/s, five repetitions. Process-inclusive paired single-page wall p50 14.337 -> 14.511 ms, p95 35.565 -> 34.795 ms, max RSS 9.859 -> 9.891 MiB. Concurrent development activity means absolute tail timing is noisy, but paired resource change remains below 10%.

### Content iteration 5 — duplicate score ties (not accepted yet)
ff48fb0 recovers identical retained prose in shared semantic scope, with candidate/size limits and existing structured rescue precedence. Arabic development F1 76.697 -> 80.430%, 64 of 67 ties recovered; independent full validation 2,166 pages F1 66.8622 -> 66.9528%, 9 new selections, no negative subgroup. Correctness reviewer reproduced different image assets with equal plain-text ties; this violates retained structure equivalence. Candidate blocked pending repair and rebenchmark; original will not land. See Trafilatura's [deduplication documentation](https://trafilatura.readthedocs.io/en/latest/deduplication.html) for context; we resolve selection ambiguity without removing substantive repeated article text.

### Template recurrence feasibility (issue #632)
Reused prior frozen-profile Stage 0 design, tested an evaluation-only exact text+DOM-ancestry signature on 148 development domains with at least five pages, 1,910 profile training pages and 1,044 within-domain test pages (not cross-domain final validation). Proxy: leaf text token multiset containment in whole reference >=90% suggests content, <=10% suggests chrome, otherwise ambiguous. Of 63,985 leaves, 23,827 ambiguous. Recurrence alone marks 21,055 proxy chrome but 1,196 proxy content, including 804 protected repeated-content leaves: unsafe as a removal rule. Existing independent semantic cue identifies 12,400 chrome and 707 content; semantic OR recurring high-link block identifies 15,227 chrome and 785 content (+2,827 candidate chrome, +78 candidate content, +3,405 ambiguous). Recurrence plus link/semantic evidence identifies 14,076 chrome and 334 content, with semantic safeguards. These are not actual production extraction precision/recall: whole-document lexical reference labels can confuse repeated tokens and ordering, and the independent lxml tree is not the bounded Lexbor retained tree. No production template removal accepted. A stateful parser-backed profile would require independently annotated contextual blocks, deterministic profile identity/versioning/rollback and a separate architectural contract; not justified by this proxy alone. Keep as documented future research rather than unbounded rewrite.

Independent review found same-URL crossings before deduplication. Replayed after globally excluding seven duplicate URL/HTML identities, deterministic input manifest order; results above use corrected replay. Inputs are optimization-{split-v1,arabic-v1,chinese-v1,russian-v1}/dev.json (8,287 source rows); probe emits manifest SHA-256 hashes.

Content iteration 5 accepted after repair 57004c1: retained structural equivalence includes attributes affecting links/images/lists and preformatted whitespace. Arabic development gain reduced to +3.441 pp (59 recoveries instead of 64); independent validation 66.8622 -> 66.9269% (7 selections, all changed subgroups positive). Dense 15-way synthetic tie median 11.48 -> 16.98ms, bounded by candidate/byte/parser limits. Full gate 103 modules passed; PR #633 merged 3a2d7dbb8f35d1cc46ad8f6a91c1cc85730116e0.

### Structure iteration 1 — figure/caption paragraph boundaries
Candidate 8d4a4b0 corrected separators but reviewer reproduced invalid blank lines inside linked figure Markdown. Repaired c61e880 preserves inline anchor/emphasis contexts and plain fallback when links/images disabled. Independent authored 128 option-combination checks preserve ordinary figure blocks; 72 nested/flag cases show zero link/strong/image mismatch after repair (30 unique failures before repair). WCXB dev ordered block +1, validation unchanged; gold lacks image annotations. Full 103-module gate passed. PR #635 merged 812f3ec5418d7643889668b6df6dc82018629a23. Legacy rich_structure_baseline checker already failed at the parent; separate audit queued.

### Failure and publisher metrics
New compare_corpus aggregate fields distinguish raw empty output, token-empty reference, nonempty output with zero reference-token overlap and nonempty output with precision below 10%; latter two exclude empty references. Optional private per-domain report, disabled by default. Independent synthetic tests pass. Initial vs c416b25 global validation: nonempty 1162 -> 1169, empty output 245 -> 238; low-precision nonempty 45 -> 37; zero-overlap nonempty 5 -> 7 (failure-class investigation underway); empty reference 4 in both. Token overlap only approximates irrelevant-content failure and cannot establish semantic relevance.

### Metadata iteration 8 — explicit local publication timestamp
ae0edd9 and evaluator 7c63bab. Validated explicit local datetime calendar day without timezone conversion; generic date and modification-date validators unchanged. Arabic dev 255 -> 378/1132, validation 106 -> 107/158; Russian validation 23 -> 31/111, WCXB validation 59 -> 61/137. No other metadata counts changed. Arabic title reconciliation alternative improved dev only (50/1694) but no validation gain, rejected. Independent reviews and 103-module forced gate passed; PR #637 merged cb0d1aed8d2d9913b695513e972919cc27e3e6b0.

### Multilingual comparator replay
Same independent validation partitions and pinned offline adapters; initial 06271ab vs 812f3ec, macro F1 (%). No final reserve used.

| Corpus | Pages | Initial | Current | Trafilatura 2.2.0 | Readability 0.6.0 |
|---|---:|---:|---:|---:|---:|
| Arabic | 286 | 94.50 | 94.76 | 95.64 | 87.04 |
| Chinese | 250 | 64.48 | 72.48 | 77.16 | 92.19 |
| Russian | 132 | 78.73 | 79.27 | 83.70 | 78.97 |
| Other multilingual | 91 | 85.27 | 85.27 | 78.34 | 82.91 |

Chinese development contains only five registrable domains, with strong dev quality but much weaker validation. Seek an independently sourced additional development corpus, not validation-specific tuning. Arabic current precision 96.29%, recall 94.16%; Chinese precision 71.73%, recall 74.13%; Russian precision 77.35%, recall 83.26%; other multilingual precision 86.54%, recall 89.84%. These are not final holdout outcomes.

### Structure iteration 2 — compatible opt-in headerless tables
13939d0, independent Tier 3 reviews: default and explicit false preserve legacy bytes; opt-in syntactic empty header, actual source data rows never promoted to headings, bounded writer and typed stage options. All 1,407 validation pages: default unchanged; opt-in changes 67, no token multiset/status differences. WCXB 261 comparable Markdown labels: table overlap 14 -> 34/44, rows 85 -> 289/377, ordered blocks 6,248 -> 7,149, approximate unordered matches 8,214 -> 8,212. Independent 1,223 WCXB page replay default bytes identical, no opt-in token/status differences, additional parsed tables dev +113/validation +39 (counts include nested tables). Full 103-module gate passed. PR #640 e5cae66a372361a7962b8726ec603dc57b33bff3. Rich authored checker repaired separately PR #639 28b5bf0dd46584c5002868fee35e4014b28eb156; exact old failure/new pass, no source changes, four fixtures retain identical visible words/references.

### Metadata iteration 9 — named publication head metadata
b679894 only considers an explicit unscoped head meta itemprop=datePublished when higher authority absent. Arabic dev 378 -> 404/1132, validation unchanged 107/158; WCXB dev 254 -> 261/513, validation 61 -> 62/137; Russian unchanged. Independent tests verify conflict abstention, typed editorial scope, invalid/modified exclusion. Full 103-module gate; merged #641 8390e89f4a125dec12a2e2d9b3189e0c2aa3c44e. Small validation improvement, interpreted cautiously.

### Metadata iteration 10 — rejected global datetime grammar expansion
Explicit publication-only minute-resolution timezone and space delimiter (WHATWG datetime grammar) prototype: Arabic dev 404 -> 427/1132, WCXB 261 -> 266/513, but no independent validation date gains (WCXB 62/137, Arabic 107/158, Russian 31/111 unchanged). Seven targeted modules passed but rejected and reverted. Author aliases, identity graph reference and nested JSON-LD survey found too few independently corroborated missing labels to justify broader identity inference; canonical/publisher/language gold unavailable beyond previously documented proxies. Explicit metadata opportunities now show diminishing returns; no final reserve accessed.

### Chinese corpus breadth
Located original [DAnIEL v2.1 source](https://github.com/rundimeco/waddle/tree/master/corpora/Corpus_daniel_v2.1) (WADDLE commit be875ce12ad9e23ef68ef7f3b0605db6d06bcdb1), manually annotated news from 2011–2012. Private import 401 paired of 446 listed; after excluding 136 existing-domain pages and one duplicate, dev 204/55 domains, validation 37/12, final 23/4. Full original URL not available in upstream filenames; host derived from filename, explicit null URL, capture year temporal shift. No article text redistributed. Importer provenance/test review pending, final reserve not evaluated.

### Resource scaling and repeatability (8390e89 vs initial 06271ab)
Three interleaved global validation repetitions, 1,407 documents/4,221 observations each. All 2,814 independent repeat comparisons per version byte-identical canonical output; all timed/status and UTF-8 length checks agree. Parser + selector timing excluding input read/process launch:
| HTML size | Documents | Initial p50/p95 (us) | Current p50/p95 (us) |
|---|---:|---:|---:|
| <64 KiB | 424 | 515/867 | 520/884 |
| 64 KiB–<1 MiB | 954 | 1642/4885 | 1667/4913 |
| >=1 MiB | 29 | default limit rejected | default limit rejected |
| All | 1,407 | 1197/4199 | 1230/4259 |
Throughput 609.8 -> 601.1 attempts/s, all include existing 35 parse failures per repetition. No throughput estimate for zero-duration limit rejection. Four independently authored synthetic evaluator tests pass.

Large-document opt-in diagnostic: 48 development HTML files >=1 MiB and <=8 MiB; same current code, changed probe parameter only to existing 8 MiB maximum configured cap (no product cap changed). Default all rejected; 8 MiB admits 29 selected, 19 still reject/abstain, macro F1 26.64% (micro F1 11.08%), process p50 22.70 ms/p95 42.15 ms, peak RSS 46.875 MiB. Useful bounded opt-in but >4x memory vs normal benchmark, not a blanket default change. Existing FairGazette draft extractor explicitly sets 1 MiB; no automatic increase recommended.

### Content iteration 6 — explicit fragmented editorial wrappers
c9cc432 initially improved Arabic dev markedly but independent reviewers reproduced newly retained form, aside and nested independent marked wrappers. aeae398 restored those boundaries; 160f233 added explicit ARIA chrome/control veto, and 7e83977 defines a bounded explicit widget taxonomy using [WAI-ARIA 1.2 roles](https://www.w3.org/TR/wai-aria-1.2/#widget_roles), protecting content-bearing roles and actual visible prose. Independent final review reproduced 47 authored fixtures, all prior leaks resolved; 7 targeted modules and integrated 103-module gate pass. Exact final Arabic dev F1 80.1381 -> 85.3310%, P 86.1679 -> 86.1584, R 81.1248 -> 87.6747 across several distinct publishers; WCXB dev +0.2574 pp, WMB +0.1258 pp, Zyte +0.112 pp. Independent validation essentially unchanged (WCXB +0.0036 pp, WMB -0.0005 pp; other language/news sets unchanged), so no claim of heldout generalization gain. DAnIEL dev unchanged 90.28%. PR #643 merged 068b372974e5e350e627b73b2ed6787fdd9d38ba. Current supplementary main-content exact, nested chrome, comment, precision/recall, Markdown and rich authored checkers all pass.

### Content iteration 7 — explicit consent overlay hypothesis (not yet accepted)
Issue #638; ac63e5c masked false successful cookie consent overlays, WMB dev 4 fewer selections with effectively flat F1, independent validation unchanged. Review found nonmodal cookie-marker wrappers can contain legitimate main/ARIA article/editorial subtype descendants that were incorrectly discarded. Blocked for repair; no original merge.

DAnIEL import and reserve independently audited: pinned source revision and private actual HTML hashes checked; no domain, exact raw/normalized HTML or normalized-reference overlap with original manifests or among new partitions. Frozen exclusion-report replay verifies original 24 exclusion manifest identities and reproduces all three partitions byte-identically even after combined reserve exists. Remaining caveat: referenced private underlying files must remain unchanged. Combined final manifest now 525 pages/157 domains across 272 fresh news, 72 Russian, 154 Arabic, 4 Somali, 23 Chinese; source manifests and actual hashes independently audited, all heldout, no extraction evaluated. Private combined manifest SHA256 2e4bf5071d1af18364a5b6bfac82c6a73ce9767a6a1a5ded7712e2ef593c81df. The 272 news records lack explicit language labels and will be reported as unknown, not assumed English.

### Content iteration 7 accepted — explicit consent overlay
Final e3ca9f4 repairs contradictory modal/schema evidence, nested document roles and inherited consent context terminating at genuine editorial ownership. Independent 20 synthetic cases, exact paired corpus replay and 103 integrated modules passed. Dev 5730 low-precision nonempty 164 -> 159, zero-overlap 25 -> 24, nonempty 4916 -> 4912; global F1 59.5793 -> 59.5803%, all 1407 validation metrics identical. Targeted false-success improvement, not material primary F1 or validation gain. PR #646 merged 0eecf5a06ddd9b2376b5a2f759e83b760034fbdb.

### Content iteration 8 — documentation-specific recovery
0b3bdbe initially recovered multi-section docs under a unique main landmark but allowed unrelated form/aside and empty heading/code shells to corroborate. Repaired 3088d27 shared structural safety predicate; acfb0af requires meaningful visible retained Unicode heading, code/definition text evidence. Integrated 05b1ae8 preserves consent filtering; independent 38 authored fixtures across all three modes and grouped news tests pass, precision output exact unchanged. Exact global dev F1 59.5803 -> 59.6358%, docs 61.4414 -> 65.2688; validation overall 57.9399 -> 58.0426%, documents 55.8239 -> 67.8604 (12 pages, 2 improved), news unchanged; zero negative groups. 103-module full gate; merged #649 71d0990fafa07f9e93ebf3a84bbafb808c3dac6d. This is material generic/structural improvement, not a news F1 improvement.

### Raw score and abstention diagnostic
At 0eecf5a on global development 5,730 pages minus 14 empty references, probe statuses and UTF-8 byte lengths agree (not exact text identity). Top-score margin is computed from the initial highest two diagnostics, not necessarily the promoted winner. For selected outputs, top margin <0.1 (747 pages) F1 40.53%, recall 35.98%; margin 0.1–<0.5 (1,596) F1 53.89%, recall 48.95%; margin >=0.5 (2,512) F1 88.61%, recall 88.24%, but 236 still below F1 0.6. Ties (43) F1 50.18%. Selected score <150 can be a recovered candidate (30 selected pages F1 85.25%), so a single threshold is not a calibrated quality probability. Scores/margins useful diagnostic feedback for future context-aware multi-block selection, not a safe deletion or abstention rule alone. Seven independently authored tests cover development-only gate, malformed diagnostics, boundary and privacy behavior. No validation tuning or final extraction.

### Primary news convergence denominator
For subsequent convergence rounds use the fixed pooled independent validation
news-only manifest (952 distinct records, SHA256
`5ce4d75ada5996a04cd9562c65cfeb79317514ec4eec5a566d697081f023f8e5`;
private optimization-news-validation-v1/manifest.json). Membership: Zyte 18,
WCXB article 138, Arabic 286, Russian 132, Chinese 250, other multilingual 91,
DAnIEL Chinese 37. This includes all available explicit article-style validation
labels, not the generic WebMainBench Normal/Conversational records or final
reserve. Macro F1 is page-weighted; report language/domain distribution and
material subset gains separately. A valuable narrowly scoped repair can be
accepted while still counting as a sub-0.25 pp pooled optimization round.
The initial 06271ab vs 49dd8e5 paired replay: precision 82.65 -> 84.99%,
recall 82.68 -> 85.69%, macro F1 81.11 -> 84.06%, micro F1 81.56 -> 87.97%,
nonempty 906 -> 925, zero-overlap nonempty 2 -> 0, low-precision nonempty
35 -> 34. Final reserve remains untouched. Aspirational news targets are not
demonstrated by these validation results.

Legacy runner-up candidate 7c10f49 / repaired 90a3dd5 requires existing top-16
qualified root, two independent complete retained prose blocks, no foreign
microdata ancestor/hidden/control scope, preserves score/length floors and
successful structured fallback precedence. Original review reproduced Product
ancestor selection and inline-fragment duplicates; repaired complete normalized
block evidence (up to 32 owners) fixes both without deduplicating ordinary
selected article output. Integrated 210c903 exact independent pooled replay:
84.063895 -> 84.126920% macro F1 (+0.063025 pp), precision 84.9868 ->
85.0863%, recall 85.6916 -> 85.7377%, one new successful Russian selection,
zero/low-precision failures unchanged. Russian validation +0.4545 pp, DAnIEL
dev +0.806 pp, modern Chinese dev +0.300 pp; other news validation unchanged.
This counts as one **sub-0.25 pp pooled round** since the last material
structural gain, while remaining a useful targeted repair. Final merge/gate
record pending.

Legacy repair accepted in #652, `6741b838cb81dde5b41338635f6f90274101aca8`.
Independent 25 integrated synthetic cases and full forced 103-module gate
passed, preserving earlier documentation and consent behavior.

### Explicit metadata evidence audit
See [audit and reproducible procedure](explicit-metadata-development-audit.md).
Independent parser identifies supported valid head/typed top-level JSON-LD
values before reading extractor outputs; conditional denominators are
gold-matching, unconflicted evidence, not universal metadata accuracy.
All 3,182 dev pages and exact baseline/current probe results independently
reproduced. WCXB author 189/222 -> 213/222 (85.1 -> 95.9%);
publication date 189/266 -> 257/266 (71.1 -> 96.6%); title 169/176 both
(96.0%). Arabic publication date 41/379 -> 378/379 (10.8 -> 99.7%);
Russian 77/87 -> 87/87. Missing, conflicting, unsupported evidence
and small denominators below remain explicitly disclosed. No runtime changes,
no final or validation extraction in this audit. Metadata improvements are
now measured on supported explicit evidence rather than claimed from
favorable aggregate availability alone.

### Final convergence rounds
After the material documentation structure improvement, the subsequent three
meaningful content rounds on the frozen pooled validation denominator were:

| Round | Candidate | Pooled news F1 delta | Decision |
|---|---|---:|---|
| 1 | Bounded legacy qualifying runner-up (reviewed integration 210c903) | +0.0630 pp | Accept targeted repair (#652); subthreshold |
| 2 | Malformed anchor navigation evidence (scratch, reverted) | 0.0000 pp | Reject |
| 3 | Corroborated direct-sibling prose ownership (scratch, reverted) | 0.0000 pp | Reject |

Round 2 tested only already-visible prose, not extracting or decoding link
attributes. Arabic dev 85.3310 -> 86.2423%, but all matches came from 18
pages of one publisher, every independent corpus and validation unchanged.
Seven targeted modules passed, p95 Zyte unchanged within noise. Rejected
single-domain evidence. Round 3 required three direct same-tag siblings,
individual score/length floors, independent retained prose, complete member
retention and bounded scope. DAnIEL dev 91.0861 -> 92.0105%, two remaining
below-threshold pages from one publisher recovered; all other dev and pooled
validation unchanged, low-precision count 34 -> 34. Seven modules pass;
DAnIEL process p95 +8.6%, not justified by no generalization. Reverted.
Neither experimental candidate landed.

Further meaningful gains likely require explicitly segmented visible DOM blocks,
contextual scores, ownership-constrained aggregation and independently calibrated
abstention. Enlarging top-16 roots or broadening ancestor heuristics risks merging
independent article scopes; repeated independent review found that boundary.
Do not undertake a runtime model or unbounded architecture rewrite within this
iteration. Metadata opportunities likewise tapered after publication evidence
recovery; no new significant known regression from accepted candidates.

### Performance-only bounded consent index
Issue #651 found repeated nested consent subtree traversal; exact combined
candidate b4b7936 replaces it with a linear immutable per-tree index, max
one byte/node (64 KiB at existing cap), no new selection heuristic. Independent
reviews and 103-module full gate pass. Exact combined parity 11,130 dev and
validation path comparisons (some overlap) across all three modes, including
status, text, comments, Markdown and candidate representation. Deep consent
2,070-node/depth64 selection 6.309 -> 2.133 ms; smaller 870-node example
2.767 -> 0.912 ms. Neutral largest 2.093 -> 2.173 ms; Zyte p95 421 -> 424 us,
median process RSS 18.44 -> 17.10 MB (noisy measurements). PR #654 merged
`14ee6107e875a977da9ed15dc73deb57dc652438`.

**Optimization frozen:** 14ee610 is the exact final extraction source.
Three consecutive subthreshold quality rounds, no unresolved significant
review regression, performance-only accepted refactor preserves bytes.
Final 525-document reserve admitted once against its frozen manifest and
raw source digests. No further tuning from held-out results. Final report
to follow from actual evaluation and release checks.
