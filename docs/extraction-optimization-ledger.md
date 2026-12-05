# Extraction optimization ledger
Base: 06271ab. Start: 2026-12-05. Existing benchmark observations are historical, not untouched final tests.

## Research hypotheses
- [Trafilatura extraction overview](https://trafilatura.readthedocs.io/en/latest/extraction-overview.html): independent metadata extraction, primary rule-based path and conditional alternatives using paragraph length/link density. Test explicit publication metadata fallback before adding expensive inference.
- [Web2Text](https://arxiv.org/abs/1801.02607): adjacent DOM blocks provide correlated evidence. Test deterministic structural aggregation instead of adopting a neural runtime.
- [Trafilatura evaluation](https://trafilatura.readthedocs.io/en/latest/evaluation.html): compare against robust baseline and multiple benchmark categories, not selected news examples.

## Iteration 0
Existing corpora are private, observed previously at aggregate level. New group-held validation is useful but cannot be called wholly untouched; reserve fresh independently annotated data for final evaluation.
