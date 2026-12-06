# Multilingual editorial recovery — independent experiment ledger

Parent experiment: ownership generalization, base
`5eb24db6abfe59112c043c47b4f8d6ea3fa6ca49` (#673 evidence head).
Runtime experiment is separate from narrow shared-parser adoption. No legacy
default selector changes. The only modification to the old main-content
module is a package-only visibility guard reusing the exact existing
inline-style parser; the ordinary code path does not call it.

## Source problem, research and outcome contract

Historical source-annotated Persian sample (eight pages, one publisher) had
an editorial recall of only 6.42%. Native output consisted of an isolated
paragraph group, with high precision, while independent source annotations
marked dozens of ordered sibling blocks. The lowest common body wrapper is
a generic div inside a native article. Each real paragraph is generally
inside its own sibling wrapper, with some headings, quotes, images, lists,
and tables; interspersed asides and independently marked nested articles
cannot confer editorial authority. Legacy direct-paragraph sibling scoring
cannot see this structure. With join controls preserved in the renderer, the
same isolated-body error remains (8.17% recall), so script normalization
alone is not the problem.

A newly acquired Persian development family has a different generic
component-layout structure: substantial prose groups are siblings, but no
explicit local article owner occurs on the body path. Its page declares
article type, an OpenGraph title, and a unique, visibly matching H1. This
justifies testing a better **unclassified compatibility selection**, not
an assertion of author/source ownership. All changes remain explicit
experimental opt-ins: `recover-fragmented-editorial` and
`recover-unclassified-editorial` in the integrator, separately ablated.
Their selection returns an exact source-node projection. The latter is
`SemanticRegionKind.other` and `compatibilityFallback=true`, not article
authority; the coordinator renders the projected root rather than the
old fallback Markdown when the option succeeds. A prior authored
discussion, source owner or richer retained evidence may not be displaced
by an unrelated candidate.

[Barbaresi, 2021](https://aclanthology.org/2021.acl-demo.15/)
and the [Trafilatura extraction overview](https://trafilatura.readthedocs.io/en/stable/extraction-overview.html)
motivate conditional recovery when the first body misses structural prose.
Local installed Trafilatura 2.2.0 implementation was inspected
(`main_extractor.extract_content`, `recover_wild_text` and
`readability_lxml.Document.summary`); its rule-based extraction and
fallbacks motivate structural alternatives rather than a script-specific
keyword list. It is used only as an offline comparison, not copied or
linked into Scrubbed. [Bournonville et al., SIGIR 2025](https://doi.org/10.1145/3726302.3730234)
document language-dependent extraction quality, structural variation and
the limitations of English-dominant evaluation. The candidate therefore
counts actual retained Unicode scalar evidence (excluding whitespace,
control, and format characters), not solely UTF-8 byte lengths as
substantive paragraph evidence. No external code, language model,
language-specific class name or runtime dependency was introduced.

## Exact design

`effects.html_editorial_clusters` is a package-only experimental leaf.
It borrows the same parsed tree and trusted semantic facts. Legacy
selection root is evidence of locality, not authority. The explicitly
owned route locates one unambiguous source article and finds the nearest
generic div/section cluster with three or more substantial direct prose
wrappers, linked text bound, and meaningful gain over the actual retained
legacy subtree. It retains real source nodes including their exact order,
parent relation, attributes/text, and connective ancestors to the owner.
The existing shared strict owner validator confirms final source map.

The separately gated unclassified route requires:

- exactly one source head OG:type article declaration and one OG:title;
  exact normalized equality to the unique visible, substantially unlinked
  H1, with all contributing title descendants and its path free of foreign
  ownership, reader/control/modal/feed or independently typed scopes;
- close common non-body context for title and candidate cluster;
- no explicit source owner or articleBody path on the baseline; three
  matching repeated direct div prose witnesses anchored to the baseline
  group's source class shape, actual retained low-link paragraphs and a
  material gain;
- no independent section/presentation-copy ambiguity. A compact image
  context or explicit quotation can remain, but never contributes a
  repeated prose witness;
- intersect with the mature legacy retained-body pruning; preserve exact
  visible original baseline map, preserve source order, and never synthesize
  text or remove a separately owned source by similarity.

Both routes reject independent articleBody siblings, detached generic
foreign-language blocks and ambiguous presentation copies (responsive
marker segments or display utility patterns), rather than infer CSS
visibility or erase content. Explicit same-owner language-labelled
paragraphs and foreign-language quotations remain valid; language alone
does not establish independent ownership. Native dialog/interactive role
and modal/popover scopes cannot lend evidence. If supplied independently
proven excluded roots overlap the baseline or the selected map is not a
superset of its actual renderable evidence, abstain to the prior route.
Do not equate semantic facts.hidden with the legacy renderer's behavior:
bare hidden/ARIA can contain previously rendered SSR text; only known
native renderer-hidden tag paths (script/style/template/head) are skipped
when checking the old map. The integrated stage additionally checks
its exact prior *projected* source map after discussion exclusions. Source
indices are capture-local; no native pointers or borrowed scratch arrays
escape. The parser and decoding guards remain unchanged.

## Meaningful rounds and review findings

| Exact revision | Experiment / evidence | Decision |
|---|---|---|
| `fffef39` | Initial owned sibling cluster: historical Persian 8/8 selected, F1 11.846→85.111%; with existing join-control flag 14.918→99.857%. Historical 18+18 multilingual controls unchanged. | Positive hypothesis; review blocked foreign modal/interactive/body/language scopes. |
| `be2de3d` | Added independent scope, modal/popover/role and detached-language fences. 24 independent authored fixtures no newly introduced unrelated text. One Persian legitimate short language-labelled paragraph caused conservative abstention (7/8). | Repair. |
| `6b32bce` | Distinguish source-owned paragraph/quotation language from detached generic alternative container. Restore 8/8 without weakening detached generic rejection. | Restore meaningful source evidence. |
| `aaf2ca3` | Unique exact page-level title and actual retained generic cluster, separately **unclassified**; 3/4 new Persian dev, F1 49.225→83.287%; joins 55.724→93.304%. | Positive new hypothesis. Independent review found foreign H1 path and historical presentation-copy regressions. |
| `c7d362d` | Reject foreign/article/toolbar/feed/modal title ancestor paths and linked title witness. Native and 38 authored scratch cases pass. | Safety repair. |
| `9dc5542` | Do not expand CSS responsive ambiguity (do not infer representation visibility). Unknown route requires matching repeated direct div groups; independent section/pagination groups do not qualify. | Eliminated all measured large historical harms; no lost Persian gain. |
| `e71850a` | Threshold-only unclassified actual-retained gain 2×→1.5×. Authored fixture passes and fails-before on R6, but no real 19/9/952 cohort changed. | **Reject**, branch `experiment/gen-multilingual-gain-threshold` retained. |
| `bf25fe6` | Reject foreign typed/control descendants of H1 and utility-style responsive presentation ambiguity; all 49 independently authored review fixtures pass both modes. Exact dev/control results unchanged. | Safety repair. |
| `322b2e5` | R9: match cheap raw prefilter and actual retained gain at 1.5× only for unclassified; retain 3 matching wrappers, same exact title and role fences. The remaining Persian moderate-gain page recovers. Full 19/9/952 + historical ISPRAS controls show no new unknown-route harms. Authored moderate-gain regression fails on exact R8 and passes R9. | Candidate for independent integration/holdout review; not default. |
| `ffbbba2` | R10 self-review repair: old Markdown may retain bare hidden/ARIA source text even though semantic facts mark it hidden. Preserve all old retained source nodes except truly non-rendered native tag paths; authored hidden/ARIA correction fails-before on R9 and passes R10. Exact Persian gains unchanged. | Candidate runtime to integrate; no default change. |

The R4 historical 952 labeled control audit found one owned presentation-copy
harm (precision .352→.142, F1 .330→.248, despite recall .310→1.000) and
two Japanese unclassified pagination/active-section harms (precision
.932→.253 and .887→.302, F1 .965→.404 and .940→.463 with no recall
gain). These were caused by insufficient source/visibility boundaries,
not evidence that substantive original text should be removed. All three
now abstain; previous selected output remains untouched. Do not accept a
globally tiny mean regression as justification for these individual
contamination failures. Two other explicitly owned broad-control cases
retain major recall gains (.129→.993 and .143→.998). Reviewer-authored
foreign title, nested article, body-language, dialog, reader, typed
scope, utility responsive duplication, and independent-section fixtures
were replayed on exact candidate. Both modes across all 49 fixtures (98
comparisons) introduced zero new unrelated marker text.

## Results (native standalone candidate, exact matched inputs)

These are actual native parser + selector + Markdown renderer probes
mirroring the registered route's independent discussion exclusions before
legacy winner discovery. They evaluate the individual helper ablations,
not claims about the coordinator's final registered V3 integrated output.
Actual combined stage, CI, cancellation and downstream tests are separate
coordinator gates. Values below are macro P/R/F1 (%); join-control option
is explicit, matched on both sides.

| Cohort | n | Legacy default F1 | Candidate default F1 | Legacy joins P/R/F1 | Candidate joins P/R/F1 |
|---|---:|---:|---:|---|---|
| Historical Persian, explicit owner | 8 | 11.846 | 85.111 | 100.000 / 8.173 / 14.918 | **99.738 / 99.978 / 99.857** |
| New Persian dev, unclassified | 4 | 49.225 | 89.134 | 100.000 / 39.844 / 55.724 | **99.987 / 99.974 / 99.981** |
| New Arabic dev | 5 | 96.547 | 96.547 | 93.372 / 100 / 96.547 | unchanged |
| New English dev | 7 | 78.307 | 78.307 | 98.731 / 75.765 / 78.307 | unchanged |
| New Chinese dev (raw binary controls) | 3 | 0 | 0 | 0 / 0 / 0 | quarantine unchanged |
| New Chinese clean supplement | 2 | 94.530 | 94.530 | 97.134 / 92.120 / 94.530 | unchanged |
| New Russian clean supplement | 7 | 100 | 100 | 100 / 100 / 100 | unchanged |

The raw developer gold for these authentic Persian pages preserves source
join controls. A **secondary** join-neutral F1 (remove U+200C/U+200D from
both strings for comparison, not runtime) distinguishes normalization
from meaningful body loss. On historical Persian, raw 85.111 and
join-preserved 99.857 both have join-neutral 99.845, compared with
14.692 prior. On new Persian, raw 89.134 and join-preserved 99.981 both
have join-neutral 99.953, compared with 55.833 prior. This is not an
argument to erase original join controls. Conversely, older ISPRAS
Persian reference normalization differs: preserving join controls lowers
raw score there. Keep the renderer option explicit and report literal
structural/metadata fidelity separately.

| Exact structural correspondence (matched joins) | Legacy | Retained candidate |
|---|---:|---:|
| Historical Persian images | 0/3 | 3/3 |
| Historical Persian headings | 0/34 | 34/34 |
| Historical Persian paragraphs | 7/311 | 308/311 |
| Fresh Persian images | 0/26 | 26/26 |
| Fresh Persian headings | 9/22 | 22/22 |
| Fresh Persian paragraphs | 38/132 | 107/132 |

Images, headings and paragraph counts use existing literal structural
alignment, not merely tag counts. Table/quote/caption denominators differ
by source; no claim is made about unlabeled positive structural roles.

Historical 952 independently annotated *article-label* validation
(not all noisy original split records): baseline P86.036/R87.391/F85.341,
explicit owner P86.031/R87.572/F85.498 (2 selected, paired family
95% interval [0,+0.456] pp); unclassified 0 selected, exact aggregate
parity. Earlier historical nonfinal 18 multilingual development pages
and 18 multilingual validation remain unchanged, including Russian,
Southern African local English and Persian/Arabic development. Existing
ISPRAS nonfinal development includes 146 Persian, 85 Somali, 71 Swahili,
50 Urdu and 47 Japanese pages; baseline/candidate default macro F1
92.269%, 95.745%, 94.751%, 99.387%, and 92.414% respectively, no new
selected output. The additional 91 historical validation pages (Swahili
42 and Japanese 49) likewise remain unchanged. Those are historical
language coverage, not evidence of newly acquired independent African
local-language source families.

Independent 35-page fresh blind evaluation by the corpus owner on
earlier safe-candidate `9dc5542` found no activated recovery or change:
three editorial cohorts F1 93.419/95.200/98.766% raw,
93.419/99.641/98.766% with explicit joins. This is no-regression evidence,
not independent positive recovery generalization. It was not opened
or tuned from by this lane. The corpus owner attempted additional
source-only fragmented validation collection; no admissible distinct
family was found (rights or historical overlap). That is a concrete data
boundary. Final untouched and later independent exact
integrated evaluation remain coordinator responsibility.

### Reference competitor

Trafilatura installed 2.2.0, plain visible text, same exact source bytes,
comments disabled. Historical Persian raw F1 83.749%, join-neutral 97.556%;
fresh Persian raw 86.284%, join-neutral 96.222%. Clean Russian 95.073%,
clean Chinese 93.207%, fresh Arabic 95.723%, fresh English 97.040%.
The three malformed Chinese captures have competitor F1 86.585%;
Scrubbed rejects the raw input because each contains two literal U+0008
control bytes. Competitor and Scrubbed admission policies differ; do not
silently rewrite those raw inputs or weaken decoder guarantees.

## Remaining boundary and convergence rationale

The earlier single-publisher Persian loss is now accurately diagnosed and
recovered, including true source paragraph structure; a distinct new
no-owner Persian family also recovers on all four dev positives.
Neither is sufficient evidence to promote the experimental options as
a production default. Independent fresh validation had high prior recall
and no positive recovery denominator; generalized recovery is not yet
proven across new source families. The next bounded experiment requires
new source-only labels for fragmented body contexts from independent
families, or untouched final evidence against frozen candidates—not
more threshold tuning on these now recovered dev positives.

Remaining poor Arabic historical precision (6 articles, P65.27%, R99.98%,
F1 78.92%) occurs in nonsemantic generic component layouts with no
verifiable local articleBody ownership. Narrowing ambiguous substantive
text merely via template scores would risk deletion and is outside the
accepted source-authority contract. This requires independent source-role
annotations/authority evidence. Chinese raw binary-control failure is a
distinct input-admission boundary, not a ranking problem; it is preserved
and explicitly measured. New clean Chinese and Russian source coverage
validates coverage on eligible inputs, but is narrow. No fresh African
local-language positive corpus in this lane could establish generalized
recovery; historical evidence is explicitly nonfinal.

The threshold-only R7 no-gain experiment was rejected. R9 recovered
the last bounded dev positive without introducing new historical control
harm. Further arbitrary relaxation of language, presentation or
ownership guards is not a high-value credible hypothesis. Keep the
limitations visible; collect new family evidence before wider activation.

## Verification / reproduction

Exact candidate runtime `ffbbba2ce3c31113e1fb406707c648f7dd32a149`
and aggregate evidence tip are separate. Targeted native
`-unittest -main` compilation: 11 modules pass; actual authored
moderate-gain and hidden/ARIA source-evidence assertions fail on their
respective prior exact revisions. Python secondary evaluator and
nonfinal-admission guards 4/4 pass. Native review fixture replay:
49 independently authored cases × owned and unclassified modes,
98/98 no unrelated marker introduction. Test baseline is not an
uncontrolled broad selector substitution.

Read-only approved nonfinal manifests, exact source/reference hash checks
where available, no final admission. Build the actual native standalone
probe from the exact source revision:

```sh
ldc2 -O2 -preview=dip1000 -Isource -i \
  -of=/tmp/fragmented-editorial-probe \
  experiments/html_semantic/fragmented_editorial_probe.d /path/to/liblexbor_static.a
PYTHONPATH=experiments/html_semantic:experiments/html_main_content \
  python experiments/html_semantic/evaluate_fragmented_editorial.py \
  "$APPROVED_NONFINAL_MANIFEST" /tmp/fragmented-editorial-probe --label authorized-dev
```

Use `--article-labels` for historical mixed label reports; optional
`--modes baseline,cluster,unclassified,baseline-joins,cluster-joins,unclassified-joins,trafilatura`.
Evidence under `experiments/html_semantic/evidence/gen-multilingual-*.jsonl`
contains only anonymous cohort/family aggregates, exact manifest hashes,
language/page-type/size slices, paired intervals and observed denominators.
No private source URL, body, gold text or local path is committed. Prior
final cohorts, fresh blind cases and the untouched final seal were not
accessed by this lane.
