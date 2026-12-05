# Owned editorial regions: independent experiment ledger

Base: `c8be4df03e4064805eea87a62df5916d1b2da1fd`. This experiment adds an opt-in
selector, not a replacement for the existing content extractor. Legacy behavior
remains untouched. Final reserve material was not accessed by this lane.
The independent corpus lane kept the new validation and final captures reserved.

## Scope, authority and research

A source-declared editorial container is independent ownership evidence.
The baseline text-score winner establishes a useful starting point, not a
license to merge unrelated DOM siblings. The HTML article/figure/table elements
and an exclusively Schema.org Article-family microdata scope provide narrower
evidence than generic class substrings. Foreign typed scopes, nested article
owners, reply/navigation/chrome paths and hidden content are ambiguity boundaries.
The projection retains source ordinals, original nodes and connective ancestors;
it never joins unrelated roots by a similarity score or manufactures content.

[Mozilla Readability 0.4.4 sibling handling](https://chromium.googlesource.com/external/github.com/mozilla/readability/%2B/refs/tags/0.4.4/Readability.js)
motivated evaluating sibling additions, but its score-based expansion is not
independent source ownership evidence. [Bevendorff et al., 2023](https://downloads.webis.de/publications/papers/bevendorff_2023c.pdf)
comparison of text extractors motivates separate news and general document
evaluation rather than tuning on a single favourable template. No external
implementation was copied; no dependency or runtime model was added.
Readability is Apache-2.0 licensed; these links are research only.

## Experiments

The native article-path baseline removes independently proven discussion roots,
then uses existing main-content extraction. It is **not** identical to every
prior semantic stage route, so the exact registered prior stage is additionally
measured by running the existing `stage_probe.d` executable. All percentages below
are macro token F1 unless specified; figures are calculated on private references.
Source/order/table metrics use the existing structural evaluator.

| Round | Hypothesis and source | Result | Decision |
|---|---|---|---|
| R1 | Strict same-owner captioned figure and header/caption table (`abe90b0`); also adjacent prose and explicit-body prototype | 11 new editorial development pages: 56.5339→63.3806, 9/9 complete grids and 591/591 cell anchors recovered, 3 projections. Support remains independently corroborated on Persian validation. Adjacent/explicit no incremental improvements on initial development subsets. | Retain strict supporting roles, reject weak prose variants. |
| R2 | Accept uncaptioned native figure when it has image alt text, and anchored section variants | 18 multilingual development pages: 87.0790→85.7420 with broader alt variant, 12 changed; no image gain; anchored section recovers 7 additional headings and F1 66.7690 on fresh development, but no added validation gains. | Reject broad alt and general section ownership. |
| R3 | Test explicit empty-alt single image, sibling sections and bare main owner (`9b4fbfe`) | Empty figure restores 6/6 image URLs on 13 structure development pages without changed token scores; independent Persian images 0→3/3. Siblings fresh development 73.0214 and headings 29→49, but independent validation has no meaningful gain beyond strict support, and ordinary adjacent sections are not proven same-role. Main variant historical F1 +0.003766pp, no material validation gains. | Retain tightened empty-alt, reject siblings/main. |
| R4 | Hidden-inline table projection while preserving visible grid (`02d7b40`) | No incremental metric change on fresh development or older structure/multilingual/Persian validation. | Reject, avoid partially representing uncertain table. |

Rejected experimental source preserved on `experiment/arch-regions-rejected-variants`
at `02d7b40e45878d7160f18f49e8226dd857d0ab95`. Aggregate evidence records variant
scores separately; no private source/reference markup or per-page text is
included.

## Retained conservative candidate

Runtime `9b7c118`: retain captioned figure, explicit single unlinked empty-alt image
with no visible text, and native header/caption table with at least two rows;
require each added fragment disjoint from the baseline, safe and wholly retained.
Exclusion ordinals must already be independently proven by an internal lane;
separate alternate retention is atomic with exclusion. `73b8ce69c17122f0c20dbe9932cb64fe32210ab0`
changes the trust boundary only: public tree-only entry recomputes facts;
the package-internal entry accepts borrowed facts and independently protected
roots. Same-name overload leakage is avoided.

| Cohort | n | Prior registered semantic stage | Article-path baseline | Owned candidate | Changed vs path baseline |
|---|---:|---:|---:|---:|---:|
| Historical validation | 952 | 84.9780 | 85.3412 | 85.3436 | 4 |
| Persian validation | 8 | 11.8462 | 11.8462 | 12.8878 | 2 |
| Multilingual validation | 18 | 95.6282 | 95.6282 | 95.6282 | 0 |
| Structure validation | 4 | 75.9397 | 75.9397 | 75.9397 | 0 |
| Structure development | 13 | 86.8157 | 86.8157 | 86.8157 | 6 |
| Multilingual development | 18 | 87.0790 | 87.0790 | 87.0790 | 0 |
| Fresh editorial development | 11 | 71.7901 | 56.5339 | 63.3806 | 3 |

The historical paired family bootstrap delta +0.002372pp has 95% interval
[-0.002615,+0.011382] pp: negligible, not a general news accuracy breakthrough.
Persian reference ordered retained blocks 1→8, exact image references 0→3/3,
and +1.041609pp F1, but recall remains only 7.05%, and the set has narrow
publisher scope. One labelled table and four labelled row roles lack a full
reference grid; exact grid evaluation is therefore unavailable, not an exact
grid failure. Structure development strictly matches 6/6 labelled image
references; 12 render images appear, including unlabelled references, so image
precision is not claimed. Fresh development labelled 9 explicit tables and 591
anchors, all recovered versus none in the path baseline, but that cohort has
two publisher families, and its prior registered stage has higher total text
F1 due to differing selection paths. Integrated stage evidence is needed; one
cannot infer benefit over the true prior semantic stage from this experiment
alone.

Independent new validation (corpus lane, pinned candidate runtime `9b7c118`
probe SHA `c840685d60bcaac662bf7c305284f2748fd428c78522d695a01d0b4676458847`):
13 editorial pages, zero selected, no output changes. Six statistical pages
P62.134/R97.612/F75.698; six local news pages P94.514/R98.162/F96.296; supplemental
one page P99.613/R100/F99.806. This validates abstention on independent families,
not adoption or demonstrated structural improvement there.

Native targeted compile/run gate: 10 modules passed unittests. The positive
synthetic fixture verifies exact ownership and source map across distinct
editorial text, figure and table roots. Negative cases cover nested and foreign
typed owners, discussion, navigation, protected missing roots, malformed facts,
hidden inline grid material, uncaptioned nonempty/missing-alt and linked image
ambiguity. These are authored fixtures, not private third-party excerpts.

## Convergence boundary

Beyond retaining strict structures, adjacent prose, semantic section, sibling,
bare main and partial-table hypotheses do not independently substantiate
additional gains. Broad figure-alt regresses. The fresh editorial development
improvement must not obscure actual stage routing and remaining low-recall
fragmented documents. Material further progress calls for independently proven
main-content roles (rather than general adjacent-section score expansion),
broader source families, and alternate/projection reconciliation, which other
ownership lanes investigate. No further expansion justified from these
measurements. No claims about performance, release, final validation or metadata
improvement are made by this independent lane.

## Reproduction

Build the selected probe using the existing static Lexbor archive and
`ldc2 -O2 -Isource -i -of=owned-probe experiments/html_semantic/owned_editorial_probe.d <lexbor.a>`.
Build prior registered stage probe with `ldc2 -O2 -preview=dip1000 -Isource -i -of=prior-probe experiments/html_semantic/stage_probe.d <lexbor.a>`.
Run `evaluate_owned_editorial.py <manifest> --partition dev|validation --binary owned-probe --prior-semantic-binary prior-probe`
within the benchmark Python environment. The evaluator accepts development and
validation partitions only, verifies capture/reference hashes and outputs numeric
aggregates by page type, language, and size; historical reference hashes absent
from the old manifest are snapshotted and explicitly counted. Probe stdout is
private and must not be logged or committed. Prior-stage output is selected from
article/compatibility documents using the existing evaluation rules. This lane
does not run the reserved final evaluator.
