# Development comparator: rs-trafilatura

This is an offline experiment, not a production dependency or a final-holdout
evaluation. No publisher requests were made, no raw corpus content is
committed, and no options were tuned against validation or final data.

## Exact versions and adapter

- [rs-trafilatura 0.2.2][rs] source revision
  `2a4f56eef84cca2d319d27c9108373d593110355` (MIT OR Apache-2.0).
- Scrubbed initial `06271ab9dbfdd578259f17ea84ebe01517426c9b`, current
  `5376d28e8c490e7db8b9e7037b30f22018783a4b`. Both content probes built
  with LDC release optimization against the unchanged native Lexbor library.
- The Rust adapter built locally on arm64 macOS with Rust 1.93.0, release
  optimization and `RUSTC_WRAPPER=""`. The source had no checked-in
  Cargo.lock; the private generated lock SHA-256 is
  `8dbd979d72a56b1e35352e57ed4e07a67c378be120f81271e133b873edb7f7dc`.
  Resolved dependencies include web-page-classifier 0.1.0, dom_query 0.24.0,
  html-cleaning 0.3.0 and quick_html2md 0.2.1.

The adapter accepts local UTF-8 files as arguments and emits one JSON line
per file. It uses default extraction options (no URL context, no forced page
type, no network feature, plain content, default comments false). The forum
profile can override comment handling internally. It catches extraction
panics without printing source text; none occurred on the measured pages.

The standalone evaluation adapter and dependency lock are in
[`experiments/html_main_content/rs_trafilatura_probe`](../experiments/html_main_content/rs_trafilatura_probe).
The Git dependency is pinned to the exact source revision above; the
committed lock uses the measured dependency resolution with the equivalent
Git source identity, SHA-256
`8745bdf70dd6107b5cffdbeb6cd05acbd0f381beea12eb473aacffbd81635c04`.
The locked Git-source build was verified to emit identical JSON objects on
all 514 development inputs against the measured local-source build. It is
not part of the D application or release build. Build in a private
cache using the locked manifest:

```sh
umask 077
cache=$(mktemp -d "$HOME/Library/Caches/scrubd-rs-trafilatura.XXXXXX")
RUSTC_WRAPPER="" CARGO_TARGET_DIR="$cache/target" cargo +1.93.0 build --locked --release \
  --manifest-path experiments/html_main_content/rs_trafilatura_probe/Cargo.toml
```

Use the existing private `compare_corpus.py MANIFEST --split dev --probe`
interface for each of the three binaries, against identical HTML inputs.
Do not save the adapter's content-bearing stdout outside the private bench
environment.

## Actual implementation design

At the pinned revision, [extract.rs][extract] runs classification before
cleaning, combining URL heuristics, HTML signals and an embedded model via
[web-page-classifier 0.1.0][classifier]. The latter reports 200 trees,
81 numeric features plus 100 TF-IDF features, and training on 1,497 pages.
Agreement with non-article URL/HTML heuristics yields fixed 1.0/0.95
classification confidence; otherwise the model's classification result
wins. These values are not necessarily calibrated probabilities for novel
languages.

The seven [static extraction profiles][profiles] adjust semantic selectors,
boilerplate filters, comments, preserved tags and paragraph density.
Forums treat comments as content; documentation, product and forum
profiles accept comparatively low paragraph density; article, product and
service profiles can aggregate sections; listing profiles can collect
repeated items. Initial DOM extraction is followed by conditional recovery
for short/under-extracted/navigation-like content, with structural and
relative-size guards. The fallback also retains an uncleaned DOM backup.
These are useful architectural patterns, not evidence every heuristic
preserves the editorial article boundary.

**The returned extraction confidence is not the README's ML quality
prediction.** The exact build's result assignment calls
`compute_extraction_quality_heuristic`; the 27-feature
`compute_extraction_quality_ml` function is present but unused (also
reported by the compiler). The actual heuristic starts at 1 and adjusts
using extraction/HTML byte ratio, page-type length expectations, paragraph
structure, link-density and early boilerplate words, then clamps to [0,1].
This is quality evidence, not a validated estimate of expected F1.

## Development-only measurement

Use all 118 Zyte rows in the established globally disjoint development
partition. For WCXB, take the first 20 per labeled type after sorting by
SHA-256 of the recorded HTML SHA string (140 balanced-type rows). For
modern ISPRAS Chinese and DAnIEL Chinese, take the first 128 development
rows ordered by the same hash. No validation or final manifest rows enter
these subsets. The WCXB subset is deliberately type-balanced, not
representative of natural traffic. Upstream uses WCXB development data in
its reported benchmark and the classifier training count matches that
development size; independence of this competitor from WCXB dev is not
established. The Zyte set is also an upstream-reported benchmark.

Same macro token-multiset F1 and micro overlapping-token F1 as the existing
comparator. Percentages below retain parse failures/abstentions as zero;
Han/Japanese are character-tokenized. Timing is elapsed batch subprocess
wall time including file reads, startup and JSON (not per-doc parser
latency); rs also performs metadata/classification, while Scrubbed's probe
does content selection. Scrubbed enforces a 1 MiB input limit and bounded
parser, rs adapter has no equivalent explicit input cap. Neither timing nor
quality comparison implies equivalent resource contracts.

| Development subset | Tool | Macro precision | Macro recall | Macro F1 | Micro F1 | Nonempty | Batch seconds |
|---|---|---:|---:|---:|---:|---:|---:|
| Zyte 118 | Initial | 91.110 | 91.961 | 90.026 | 91.250 | 115 | .381 |
| | Current | 92.496 | 96.436 | 93.796 | 94.311 | 117 | .361 |
| | rs-trafilatura | 92.857 | 99.120 | 95.205 | 96.364 | 118 | 1.050 |
| WCXB 140 | Initial | 65.773 | 38.867 | 41.578 | 58.018 | 105 | .252 |
| | Current | 65.361 | 45.220 | 46.316 | 66.439 | 107 | .263 |
| | rs-trafilatura | 76.108 | 82.076 | 74.775 | 85.368 | 140 | 3.747 |
| Modern Chinese 128 | Initial | 64.959 | 67.977 | 66.159 | 69.847 | 88 | .153 |
| | Current | 93.852 | 96.883 | 95.058 | 98.931 | 125 | .130 |
| | rs-trafilatura | 72.899 | 99.893 | 81.865 | 79.520 | 128 | 1.385 |
| DAnIEL Chinese 128 | Initial | 92.207 | 87.847 | 89.689 | 94.475 | 123 | .115 |
| | Current | 92.207 | 87.847 | 89.689 | 94.475 | 123 | .095 |
| | rs-trafilatura | 69.370 | 92.101 | 76.386 | 78.017 | 128 | .854 |

WCXB macro F1 by type (20 records each; current / rs-trafilatura):
article 80.71 / 83.64, collection 48.06 / 67.64, documentation
68.39 / 94.99, forum 46.12 / 72.83, listing 20.22 / 51.81,
product 26.79 / 65.11, service 33.93 / 87.41.

WCXB contains 13 Scrubbed parser failures (both revisions); Zyte one;
modern Chinese zero; DAnIEL two. The pinned Rust comparator returned
nonempty content on every measured row, but greater coverage is not always
greater precision.

## Confidence and classification audit

Using the same subsets, compare returned *extraction* confidence to gold F1:

| Development subset | Pearson correlation | Confidence >=.8 | Of those, F1 <.6 |
|---|---:|---:|---:|
| Zyte | .022 | 103 | 3 |
| WCXB balanced | .616 | 113 | 15 |
| Modern Chinese | .039 | 125 | 11 |
| DAnIEL Chinese | -.091 | 123 | 22 |

No fitting or calibration was performed. The WCXB type-classification result
matches the provided type label on 114/140 rows. Modern Chinese news is
classified as listing on 85/128 pages; historical DAnIEL news on 57/128.
These are strong reasons not to route multilingual article ingestion or
accept/reject decisions using this scalar confidence alone.

## Lessons and limitations

- Distinguish page type and extraction quality. A type-specific profile can
  protect documentation, support/forum messages and legitimate repeated
  list items; it must not silently change an article-only consumer into a
  listing aggregator.
- Conditional recovery is more promising than globally weakening the
  selection floor. Use independent retained-content evidence and preserve
  original order and semantic boundaries.
- Measure quality/coverage tradeoffs by language and type, including false
  confident output. Our modern Chinese precision advantage is meaningful
  on this development subset, but does not establish universal superiority.
- The comparison shows a large broad-web development gap for Scrubbed,
  not a reason to adopt a new runtime dependency. Benchmark on independent
  reserves only after freezing a future candidate; none were accessed for
  extraction in this experiment.

[rs]: https://github.com/Murrough-Foley/rs-trafilatura/tree/2a4f56eef84cca2d319d27c9108373d593110355
[extract]: https://github.com/Murrough-Foley/rs-trafilatura/blob/2a4f56eef84cca2d319d27c9108373d593110355/src/extract.rs
[profiles]: https://github.com/Murrough-Foley/rs-trafilatura/blob/2a4f56eef84cca2d319d27c9108373d593110355/src/page_type/mod.rs
[classifier]: https://crates.io/crates/web-page-classifier/0.1.0

### Private derived manifest identities

These checksums identify the exact private derived JSON manifests used above,
including machine-local absolute paths (regenerating on another root may change
the serialized hash without changing record membership):

- Zyte dev: `467f959e33516a37302f3bdd5925c8c63939f0716789f0895395d80289565924`
- WCXB stratified: `c2f7531a54940aae1455f0b0b59e4da7441a8e0a2716534228b4283da65b6211`
- ISPRAS Chinese: `129eb7c235b10a549395a3abf997be38ce0b8a52a4e304a5e625bec1eb4ffd13`
- DAnIEL Chinese: `103bc12ed0369c54b343d68ec11aeed2e1b6a211cb33828de0d21c14bb451489`
