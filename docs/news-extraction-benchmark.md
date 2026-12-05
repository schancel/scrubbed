# News extraction evaluation (#614), round 1

Private corpus root: `~/Library/Caches/scrubd-bench` (not part of this repository).
FairGazette catalogue inventory at data-foundation 568a86a: 445 feed entries,
441 distinct homepage URLs. The article pipeline retains permitted normalized
Markdown revisions, not a general raw HTML snapshot corpus; URLs and extracted
metadata alone cannot reproduce DOM selection.

## Reproduction
- WebMainBench: https://huggingface.co/datasets/opendatalab/WebMainBench
  (Apache-2.0 dataset card). Downloaded the full 7,809-line JSONL and the
  separate 545-line subset. Full import 7,809 pages, 5,853 normalized host
  identifiers, 6,317 development / 1,492 held-out; observed language labels
  in the full file are en/zh. Host split hashes normalized hostname; not a
  guaranteed publisher ownership split. Dataset-level licensing does not
  imply unrestricted redistribution of all third-party source HTML.
- Zyte: https://github.com/scrapinghub/article-extraction-benchmark at
  4a3bc979f76c0df73cb95fe272e2fc1b96f9f010, 181 pages (146 dev / 35 held-out).
- Import with `import_webmainbench.py` / `import_zyte.py` into a new private
  directory. Both preserve provenance and digest. No article text is committed.
- Build `corpus_probe.d` with LDC against base 1878a0e and candidate.
- Run `compare_corpus.py MANIFEST --split dev|heldout --probe baseline BASE
  --probe candidate CANDIDATE --trafilatura --readability PATH`.
  Competitors pinned to trafilatura 2.2.0, @mozilla/readability 0.6.0,
  jsdom 31.0.1. Set NODE_PATH to private install node_modules.
- Metric: macro page token multiset P/R/F1 (Han/Japanese character tokens,
  words elsewhere). Empty results score zero. Scrubbed input cap 1 MiB,
  competitors unrestricted; timing includes batch subprocess overhead and
  concurrent machine load, not latency or peak RSS guarantees. Gold HTML
  rendered as space-separated text nodes; 545 subset uses supplied reference
  text. No claim of exact structural equivalence.

## Development evidence
Zyte 146 dev: initial base F1 88.71%, recall 90.27%; candidate with explicit
articleBody expansion F1 89.67%, recall 91.70%, precision 90.15%. A broad
unique-article expansion recovered more body text but also swallowed irrelevant
material; rejected in favor of explicit schema.org articleBody ancestry.
Full WebMainBench 6,317 dev: base F1 58.04%, candidate 58.10%; all-site
selection remains challenging. The first 545-subset dev comparison shows
competitors outperform current Scrubbed on aggregate quality. Subset is not
counted as independent from the full dataset.

## Frozen news holdout (35 pages)
| Tool | Precision | Recall | Macro F1 |
|---|---:|---:|---:|
| Scrubbed base | 92.10% | 91.73% | 89.65% |
| Scrubbed repaired candidate | 94.25% | 96.82% | 94.70% |
| Trafilatura | 97.23% | 99.47% | 98.27% |
| Mozilla Readability | 92.69% | 99.54% | 95.77% |

Independent review reproduced empty success for an article body containing only chrome. The repair excludes explicit chrome descendants from candidate selection, qualifies expansion on filtered content, and abstains rather than publishing empty content. The final candidate selected all 35 news holdout pages. On the 20-page existing corpus all 20 select; one output changed (scienceblogs-de, previously selected a comment subtree). The final full WebMainBench holdout candidate F1 is 59.68%, precision 74.52%, recall 57.68%; 1,253/1,492 nonempty.

The candidate improves independent news recall and precision; no quality superiority claim. Native extraction remains
fast. Further evaluation of structural/metadata fidelity, per-document
latency and peak RSS, representative multilingual publisher snapshots, and
private FairGazette snapshot retention remain follow-ups.

## Additional independent corpus and metadata audit
WCXB (https://webcontentextraction.org/, CC-BY-4.0 dataset, Hugging Face
commit be72432cfa012ac918af47010bf106a2801afeef) adds 2,008 annotated
pages and provided split (1,497 dev, 511 test). Together the four local
imports hold 10,543 records, 9,882 unique raw-content digests and 7,576
nonempty normalized host identifiers. Cross-dataset records are not pooled
into a single score. WCXB supplied splits share 155 hosts; six test gold
files are empty and score zero by the current metric.
On WCXB's 511-page holdout, base/candidate macro F1 = 64.02%/64.73%,
recall = 61.64%/62.44%, precision = 84.01%/84.05%, with 462 nonempty
results each. The metadata/snippet audit on this same candidate reports
title 240/509 exact, author 78/188 exact, publication date 103/265 exact,
required snippets 1,168/2,052 retained and forbidden snippets 1,621/1,710
excluded (including abstentions). Publication date comparison uses the first
ten characters of the normalized date. Missing fields count against the accuracy denominators. Exact
title comparison is strict (e.g. suffixes may differ). Metadata accuracy
remains a major improvement opportunity independent of article selection.

Full WebMainBench holdout comparison (1,492 pages; all-site, not news-only):
base 59.85% F1, repaired candidate 59.68%, Readability 80.06%, Trafilatura
77.60%. The narrow news-focused changes slightly regress aggregate broad-web
accuracy (-0.17 percentage points), consistent with the unresolved distinction
between editorial articles and conversational pages. Measured batch wall time
3.88 s candidate, 4.43 s base, 80.35 s Trafilatura, 217.94 s Readability on this
machine; not controlled peak-memory or per-page latency measurements.

## Per-page process resource measurements
On the 35-page Zyte holdout, measured with `measure_probe_resources.py`
and macOS /usr/bin/time -l, one new process per page (startup included):

| Tool | p50 | p95 | Maximum RSS |
|---|---:|---:|---:|
| Scrubbed native probe | 15.9 ms | 21.8 ms | 7.2 MiB |
| Trafilatura | 229.2 ms | 363.5 ms | 76.7 MiB |
| Mozilla Readability | 474.0 ms | 745.6 ms | 183.0 MiB |

These are adapter/process results on one machine, not pure library timings,
and should not be extrapolated to production or to the complete corpus.

### Locale-labelled publication-date evaluation

The optional `experiments/html_main_content/evaluate_locale_dates.py` measures
normalized publication-date accuracy separately from the existing strict metadata
exact-match evaluator. It accepts explicit modern Gregorian (1900–2100) labels
with Unicode decimal digits, ISO-shaped dates, supported Russian month/dotted
forms, Japanese Gregorian 年/月/日, English month forms used in Somali,
Swahili and Urdu labels, and explicit Persian Gregorian month loanwords or
dual-calendar labels with a separate Gregorian date. Arabic Gregorian
month names, explicit publication labels (including separately named update
labels), year-first slash dates, and validated optional clocks are also
supported. Calendar conversion,
incomplete years, impossible dates and ambiguous slash ordering are excluded
and counted by reason and language. No source metadata is rewritten and the
extractor output must itself equal the canonical date. This intentionally
conservative evaluation does not measure conversion of Solar Hijri or other
calendars. Use only the reserved development or validation manifest when tuning.
