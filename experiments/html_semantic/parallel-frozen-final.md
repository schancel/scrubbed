# Parallel quality convergence: frozen one-shot final

The coordinator independently froze exact integration
`aa4d4b72d60068e8ec5c735970c7ba5a191eb280` after the prospective
validation, independent review, native tests (106 modules), and downstream
compatibility gate. The code changes since prospective validation were
test/documentation-only. The untouched final was admitted once after eight
native builds, byte verification of every source and gold, exact plan
validation, and authored fixtures checking all routes and metrics. There
was no final access or extraction by candidate workers, and no subsequent
inspection of individual final results, tuning, or second evaluation.

## Integrity and scope

| Artifact | SHA-256 |
| --- | --- |
| [Frozen plan](evidence/parallel-frozen-plan.json) | `636828b5c47365417b8ce17ab232ec0d9f4b093393d012c1bfbdddc9133637c4` |
| [Freeze record](evidence/parallel-frozen-final-freeze.json) | `342b77a4903b1a3dc1853b791e4b7473fe8b0aed05b17942a97fcf72476f55e1` |
| [Aggregate JSONL, 1,737 rows](evidence/parallel-frozen-final-aggregate.jsonl) | `12e4871d329a3b180ab6a4442855a0cc23c518019fe8615a14bc908c763dba97` |
| [Success record](evidence/parallel-frozen-final-success.json) | `7f28ad62460e6412b025ad47e8dc60d57f8a33e6c03d9e93a3bbb66bc28451cd` |

Private exclusive admission key
`af46523baddae51c877c44a91ab6431cc2e0c87f49cde50a3c9845fd4bf86a90`
exists exactly once. The freeze records actual immutable code refs, probe
and evaluator hashes, Lexbor hash and all eight native binary hashes.
Evaluation commit `3996a564136b582dc71ca18b6f3ca7446ea98fbe`.
Aggregate output contains no private paths, URLs, reference article text,
source HTML, thread content, or named publisher-level metrics. Anonymous
family-level aggregates, language, page type, size, micro counts, paired
intervals and all ablations are available in the JSONL.

| Sealed cohort | Pages | Families | Manifest SHA-256 |
| --- | ---: | ---: | --- |
| Complete forum captures, 40 visible posts | 10 | 2 | `a512e48dd8106332a4a3362b2090b297a5c1467b6c2f3e266df6896c27ba92ea` |
| Multilingual editorial (ar/fa/ru/zh) | 31 | 1 | `a3c30924d8eeccd50b27fa3f077ed71b60b23a3f80ff8a7bc47bc3a416b4633d` |
| Editorial structural reference | 1 | 1 | `15f9231201d48bcc83f92df96d572dc63491d4e99939b08089f91e9ba40020df` |
| Statistical releases, 35 visible tables | 4 | 1 | `9fc407c532fe0318d41d3d8c48787a44ae6479ff0b2c984d3c87c95e5b4a3afb` |

Total: 46 fresh pages, five families; none from the previously consumed
round. All source and reference bytes verified against sealed hashes.
Publisher/domain families from prior dev/validation/final histories
were excluded and new cohorts were exact/near duplicate audited. See
[corpus report](parallel-corpus.md) for limitations, and
[validation](parallel-blind-validation.md) for independent pre-freeze
experiments. The statistical-release and standalone forum final inputs
are not interchangeable with the previous Zyte news benchmark.

## Editorial content and discussion

Native editorial visible Markdown lexical P/R/F1, 36 pages, and native
structured discussion metrics, complete 10-page capture/40-post gold:

| Mode | Editorial P | R | Macro F1 | Micro F1 | Identified posts | Exact bodies | Thread macro F1 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Legacy | 90.638% | 83.682% | 81.617% | 58.409% | 0/40 | 0 | 0% |
| Prior | 90.638% | 83.682% | 81.617% | 58.409% | 5/40 | 0 | 16.487% |
| Article only (default route) | 90.638% | 83.682% | 81.617% | 58.409% | 5/40 | 0 | 16.487% |
| Discussion only | 90.638% | 83.682% | 81.617% | 58.409% | 26/40 | 11 | 59.553% |
| Metadata only (opt-in identity/context) | 90.638% | 83.682% | 81.617% | 58.409% | 5/40 | 0 | 16.487% |
| Structure only (editorial renderer options) | 90.975% | 84.587% | 82.153% | 58.662% | 5/40 | 0 | 16.487% |
| Combined default | 90.638% | 83.682% | 81.617% | 58.409% | 26/40 | 11 | 59.553% |
| Combined opt-in | 90.975% | 84.587% | 82.153% | 58.662% | 26/40 | 11 | 59.553% |

- All 36 editorial outputs nonempty; no extra editorial documents across
  all eight modes. This does not imply complete article extraction.
- Combined actual ordered split route matches combined opt-in editorial
  P/R/F1; standalone structure-only opts into editorial renderer, not
  the separate split renderer. Article-only default preserves prior
  behavior; join-control option is exercised by the renderer ablation.
- Independent family-cluster paired editorial macro F1 +0.536 pp
  [0,+0.623] (three families; 5,000 draws), same for combined split.
- Discussion +43.066 pp [0,+71.777] (two families; 5,000 draws), region
  matches 2→6/10 and author/timestamp exact 5→26/40 for both fields.
  No wrong-known author/timestamp, invalid thread, or order/topology
  issue recorded by the evaluator. The wide intervals reflect small
  publisher family sample sizes and cannot establish population-wide
  statistical significance. Four final threads still lacked matching
  regions and 14/40 expected posts were missed.

### Editorial language, page type, HTML size

| Stratum | Pages | Prior P | R | F1 | Combined opt-in P | R | F1 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Arabic | 8 | 92.931% | 98.032% | 95.394% | 92.931% | 98.032% | 95.394% |
| Persian | 4 | 61.343% | 90.494% | 72.897% | 64.379% | 98.636% | 77.724% |
| Russian | 10 | 89.651% | 100.000% | 94.010% | 89.651% | 100.000% | 94.010% |
| Chinese | 9 | 99.445% | 76.969% | 82.779% | 99.445% | 76.969% | 82.779% |
| English, incl. statistical releases | 5 | 96.524% | 34.724% | 39.670% | 96.524% | 34.724% | 39.670% |
| Article | 32 | 90.011% | 89.317% | 86.627% | 90.390% | 90.335% | 87.231% |
| Statistical release | 4 | 95.655% | 38.603% | 41.531% | 95.655% | 38.603% | 41.531% |
| HTML <64 KiB | 2 | 93.548% | 53.866% | 60.015% | 93.548% | 53.866% | 60.015% |
| HTML 64 KiB–<1 MiB | 34 | 90.467% | 85.436% | 82.887% | 90.824% | 86.394% | 83.455% |

All four non-English strata share a single publisher family, so the
independent Persian supplemental validation from a different family
provides additional evidence of join-control fidelity but also showed
a major unresolved main-content selection failure. No target of
97.5% news F1 / 98% recall is established by this final.

## Metadata accuracy and structure

Independent metadata-only stage, explicit source authority labels
(not fallback article text; unknown values excluded, normalized day
comparison restricted to supported evidence):

| Field | Known | Prior exact | Combined opt-in exact |
| --- | ---: | ---: | ---: |
| Canonical URL | 32 | 29 | 29 |
| Declared language | 5 | 0 | 5 |
| Literal title (and normalized title) | 36 | 0 | 0 |
| Publication Gregorian day | 8 comparable / 27 known | 7 | 7 |
| Modification Gregorian day | 1 comparable / 1 known | 0 | 0 |

No source-backed independent author/publisher denominator in this final;
do not impute metadata presence or claim general publisher accuracy.
Independent validation did measure explicit publisher 18/22 and canonical
30/30 with options; these are not final statistics. All 36 title labels
were wrong-present already in the baseline under strict source-title
authority (not necessarily equivalent to poor semantic title coverage).
Publication output was present for 14/27 known, including seven values
incomparable to gold under the conservative Gregorian-day normalizer.
There is no new wrong-present title/URL/date/language on the final.
Strict authority vs site/SEO title reconciliation and date coverage
remain actionable future research, with only new dev/validation gold.

| Structure | Prior | Combined opt-in |
| --- | ---: | ---: |
| Exact paragraphs / source paragraphs | 224/319 | 241/319 |
| Exact headings / source headings | 12/47 | 12/47 |
| Exact list items / source | 73/184 | 73/184 |
| Exact captions / source | 13/19 | 13/19 |
| Exact image references / source | 0/158 | 0/158 |
| Corresponding tables / source tables | 2/35 | 2/35 |
| Output tables | 2 | 5 |
| Table correspondence precision | 100% | 40% |
| Exact cell anchors / nonempty source anchors | 280/7,979 | 292/7,979 |
| Cell anchor precision/recall F1 | 6.756% | 7.043% |
| Exact table grids | 0 | 0 |

Source-anchor labels retain 8,341 physical raw cells; the evaluator
excludes empty/unmatchable anchors for its 7,979-cell denominator.
On statistical releases alone table output count stayed two, matched
shape count stayed two, and anchor F1 6.756→7.045%. The combined
headerless/span/joiner options also emitted three unaligned tables with three total nonempty
cell anchors in the separate multilingual cohort with zero gold tables. Treat
this as a real measured correspondence precision limitation (aggregate
table F1 decreases 10.811→10.000%, paired family-cluster interval
[-1.508,0] pp); this cannot be explained away as a net improvement,
and the default remains unchanged. No final-case inspection or
individual option retuning took place. The modest anchor and paragraph
gains do not establish adequate table coverage for complex documents.

The combined candidate's option-level tradeoffs are explicit. Preserve
these negative results; future changes require new independent dev,
validation and untouched final evidence. The finalized corpus lane does
not authorize a release or deploy FairGazette.
