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
