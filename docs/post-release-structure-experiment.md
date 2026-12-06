# Post-release selected structure experiments

Base: released v1.2.0, exact 6ee56064ec72394d6288608ffb031edc62208dee.
These opt-in ownership-stage experiments do not change stock extraction,
infer missing geometry, fetch images, or enable any FairGazette deployment.
All source HTML and URLs remain outside this repository.

## Selected source table geometry

Physical source diagnostics (3ddda0c): 214 historical nonfinal table articles,
170 family proxies, 219 already-selected complete grids, no omitted selected
cells. A 104-page targeted scope sample selected 15 complete grids in both
structural and full profiles; no directly declared active panel was omitted.
Six ambiguous CSS-only tab grids remain a negative case, not a license to
infer active state from class names. No new active-tab runtime heuristic.

One historical nonfinal development page was source-reviewed independently:
unique native main, no foreign/side/tab wrapper, 5 physical rows, 16 anchors
(14 nonempty), native first-row scoped column headers and explicitly labelled
row headings, one ragged trailing empty cell. Strict source geometry and
meaningful row/column coverage are checked before optional restoration.
Registered option `include-scoped-header-row-support` requires
`include-document-support`; source code 30ccc25, stage registration b4f5367.
Native full profile macro F1 36.077% → 50.744%; 0 → 1 exact full source grid,
14/14 nonempty anchors, 16/16 spans. Prior selected tokens, structures,
metadata, and classification unchanged except recovery of source content.
The 19-page new editorial development and 18-page new statistics development
samples were unchanged; do not claim broad generalization from one positive.

The new statistics sample has nine selected native grids. Original independent
annotation had 49 apparent anchor mismatches because label normalization
inserted spaces around inline sup/abbr/link elements absent from native source
concatenation. Source-only versioned correction (raw source and geometry
unchanged; original seal retained, custodian review separate) yields 9/9 full
grids, 836/836 exact nonempty cell anchors, 849/849 spans in the released baseline.
No extraction change was necessary; corrected labels are not an improvement.

## Source-declared lazy figure images

Separate option `recover-source-lazy-images` requires `owned-editorial` and
`include-region-evidence`. The source exact candidate is
861374a33f467f921fbd300433b5a8c804bca181. It recognizes a strictly empty
one-by-one SVG placeholder, explicit lazy loader marker, absolute safe
data-src, and exactly one corroborating unique bounded native width candidate.
Only a retained native figure within the same single native article owner
can authorize repair. Hidden, chrome, reader, related, control, foreign
typed scope, unsafe URLs, ambiguous responsive candidates, genuine SVG
content and multiple semantic-region routes abstain. No source attributes,
node ordinals, or selector map are modified. Ordinary rendering remains
unchanged unless the optional rendered copy and exact projected raw
placeholder/target/width evidence fit atomically, with alternate evidence
budget reserved. Legacy compatibility output must match the original
normalization before any optional rendering.

Fresh development 19 pages, three publisher families, independent source-only
meaningful lazy image label variant (raw original labels retained; seal
889d083810e4c2a53bb24dc6d66e978b4dd3cac6565bd13b154524a49899ae3f):

| Selected output metric | Released | Exact candidate |
| --- | ---: | ---: |
| Meaningful native figure references (independently labelled) | 0/18 | 18/18 |
| Actual Markdown image destinations | 0/18 | 18/18 |
| Unexpected source reference assertions | 0 | 0 |
| Positive cases | 0/3 | 3/3 |
| Macro editorial F1 | 88.18% | 88.18% |
| Prior visible tokens lost | — | 0 |
| Prior source structural nodes lost | — | 0 |
| Metadata/classification changed | — | 0/19 |

Source evidence equals the baseline after removing only the optional new
lazy-image field; all three selected positive pages gain references, no other
pages change. These labels deliberately score meaningful lazy references
separately from original raw placeholder image labels. Do not treat the new
label as an improved raw-placeholder exact-match metric.

Native registered-stage targeted tests: 49 modules PASS. Synthetic cases
exercise raw source preservation and exact width, invalid configuration
rejection, hidden/related/native nested article/foreign item scope, unsupported
loader marker, conflicting width, unsafe URL, malformed or real SVG. No
private fixtures were committed. Reproducible aggregate evaluator:
`experiments/html_semantic/evaluate_post_lazy_images.py`, with an exact
development manifest digest and matched native probe executables.
Separate independent blind comparison and integration review belong to the
coordinator; no final holdout was opened by this lane.

## Convergence boundary

No additional independently positive omitted grid or declared active panel
case has been identified in the new development cohorts. Ambiguous CSS-only
panels and caption formatting differences without substantive loss were
not promoted to runtime changes. Further broad heuristics need genuinely
new source-labelled positives and independent qualification.
