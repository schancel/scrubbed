# Semantic page classifier experiment

Disposition: **keep experimental, do not route extraction exclusively based
on primary class, and do not enable it by default**. This lane evaluates
page-level evidence, not region boundaries or a replacement for extraction.
The generated native model is frozen from the first experiment; subsequent
development alternatives were **not** tuned on validation.

## Reproduce

Feature schema: `scrubbed.semantic-dom.v1`, 48 floats, final foundation
contract commit `93c160dd4126ca48a60578accb694332b41dcffc`.
Build the feature probe from the foundation lane. The private corpus is
resolved by the independent corpus preparation lane; manifests and HTML
must remain outside the repository. Recorded manifest hashes:

- Development: `ffa311842b512a01aebce2b5533e0c296a9462511d9bd24dc1b890a471dddc29`
- Validation: `510f15d9ccdbb59cd0c80dd43192d60a3ec5e4affb72b1ca455f35213626659d`
- Authored mixed validation: `f4c896bb9aea8155beb98e9d941b685ab0e022bd574543e6ca1f005809861ead`

Run on Python 3.12 with scikit-learn 1.7.2 (`OPENBLAS_NUM_THREADS=1
OMP_NUM_THREADS=1`) and LDC 1.43.0. In each command, point paths at local
private inputs; never share raw report/manifests as public artifacts:

```sh
python experiments/html_semantic/classifier_test.py
python experiments/html_semantic/classifier_train.py --dev "$DEV" --validation "$VAL" \
  --probe "$FEATURE_PROBE" --out "$PRIVATE_OUTPUT_DIRECTORY"
python experiments/html_semantic/classifier_export.py \
  "$PRIVATE_OUTPUT_DIRECTORY/model.json" source/effects/html_semantic_classifier_model.d
ldc2 -O2 -unittest -main -Isource -i -of=/tmp/semantic-classifier-unit \
  source/effects/html_semantic_classifier.d
/tmp/semantic-classifier-unit
ldc2 -O2 -Isource -i -of=/tmp/semantic-classifier-probe \
  experiments/html_semantic/classifier_probe.d
python experiments/html_semantic/classifier_parity.py \
  "$PRIVATE_OUTPUT_DIRECTORY/parity.npz" /tmp/semantic-classifier-probe \
  "$PRIVATE_OUTPUT_DIRECTORY/model.json"
python experiments/html_semantic/classifier_mixed.py --manifest "$MIXED_VAL" \
  --feature-probe "$FEATURE_PROBE" --classifier /tmp/semantic-classifier-probe
python experiments/html_semantic/classifier_alternatives.py --dev "$DEV" \
  --probe "$FEATURE_PROBE"
```

## Experimental method

Disjoint registrable-domain and HTML-hash manifests; supervised examples
without a primary label or known domain excluded. Development 8,889
records, 8,820 parsed, 4,185 known-primary parsed. Validation 2,201 records,
2,164 parsed, 1,045 known-primary parsed. The same deterministic three-fold
stratified group split (seed 20261205) selects among four initial candidates,
using raw macro F1 across the seven declared classes. Balanced training
weights mitigate but do not resolve rare classes. Threshold is frozen from
development out-of-fold predictions: first predefined confidence threshold
giving >=80% accuracy on at least 20 selected pages. Scores are not
calibrated probabilities; reliability bins are reported by the runner.
Validation extraction begins only after writing the frozen model.

## Initial development comparison

| Candidate | Raw macro F1 | Raw accuracy | Selective coverage | Threshold |
|---|---:|---:|---:|---:|
| Structural rules | 24.00% | 60.33% | 71.57% | 0.00 |
| Logistic regression | 37.82% | 70.20% | 67.38% | 0.70 |
| Depth-six tree | 26.80% | 50.99% | 17.95% | 0.90 |
| 16 depth-six trees (selected) | 43.35% | 78.35% | 92.02% | 0.25 |

Raw rules already abstain where their structural conditions lack evidence.
For the learned models raw scores are normalized and raw coverage is 100%.

## Frozen independent validation

| Method | Macro F1 | All-page accuracy | Coverage | Selected accuracy |
|---|---:|---:|---:|---:|
| Rules | 21.11% | 50.81% | 56.94% | 89.24% |
| Forest raw | 47.22% | 85.17% | 100% | 85.17% |
| Forest selective | 48.80% | 83.35% | 94.55% | 88.16% |

| Raw class | Support | Precision | Recall | F1 |
|---|---:|---:|---:|---:|
| Article | 944 | 98.69% | 88.03% | 93.06% |
| Forum | 18 | 66.67% | 88.89% | 76.19% |
| Listing | 16 | 8.33% | 6.25% | 7.14% |
| Collection | 14 | 17.95% | 50.00% | 26.42% |
| Documentation | 11 | 52.63% | 90.91% | 66.67% |
| Product | 8 | 9.26% | 62.50% | 16.13% |
| Service | 34 | 36.36% | 58.82% | 44.94% |

| Language bucket | Known primary pages | Selective all-page accuracy | Coverage |
|---|---:|---:|---:|
| ar | 286 | 97.55% | 97.55% |
| ja | 49 | 89.80% | 100% |
| ru | 130 | 93.85% | 96.92% |
| sw | 42 | 11.90% | 92.86% |
| zh | 37 | 91.89% | 94.59% |
| zh-cn | 250 | 90.40% | 92.80% |
| unknown | 251 | 64.14% | 90.84% |

Most explicitly language-labelled records are news; these slices do not
establish multilingual accuracy on non-news types. The WCXB multi-type
subsample (233 known pages) achieved selective 61.80% accuracy and 90.56%
coverage. Macro F1 is always across all seven classes (unsupported class
contribution zero), so unlike accuracy it is not comparable between
single-type and multi-type language slices.

## Multi-label presence

Real benchmark annotations supplied only positively observed labels,
never explicitly negative labels. Every head therefore remained unsupported:
article 3,783 positives; discussion 77; listing 61; collection 39;
documentation 57; product 53; service 115; liveblog 0; table 0. Negatives
zero for each. Unsupported outputs have mask 0; numeric zeros in their
score slots are **not absent content assertions**. The authored fixtures
are too small to infer generalization, and not used for training.

Eight independently authored mixed validation pages included attached
discussions, standalone forum, Arabic article, documentation and Chinese
article. Primary predictions: three correct, three abstentions, Arabic
article predicted forum, documentation predicted article. No presence heads
supported, as expected. This is direct evidence against exclusive routing
or treating page-type as region presence. Region candidacy remains
independent of this model.

## Native inference

Selected frozen numeric model identity:
`sha256:f80c285a6263a978290c28d6353e503e881ac70d015aee52ecc695cb3470e6cc`.
16 trees, 1,020 total nodes, depth <= 6. Tree tables use approximately
76 KiB immutable numeric storage. No parameter storage for unsupported
presence heads. Inference is `pure nothrow @nogc`, stack-only with bounded
traversal, and invalid non-finite input abstains. No allocator, I/O, model
runtime dependency or LLM. Scores and decision parity on 1,045 validation
vectors: max absolute error 3.22e-15, all decisions and masks matched.
Native stopwatch per call p50 200 ns, p95 400 ns (M-series local host, one
run; earlier observed 300/600 ns). This excludes DOM parsing, feature
extraction, JSON decoding, validation, and process startup; it does not
establish full-pipeline cost.

## Additional development-only round

The following were scored on the same development grouped folds after the
initial model had been frozen. Validation was not reused, and this does not
select a new winner against it.

| Candidate | Macro F1 | Accuracy |
|---|---:|---:|
| 8-hidden-unit MLP | 34.80% | 66.95% |
| 16-hidden-unit MLP | 41.08% | 80.07% |
| 32 trees, max depth 8 | 47.33% | 84.54% |
| Histogram gradient boosting, 32 rounds / 8 leaves | 45.54% | 81.03% |

Both MLPs use weighted samples and standardized inputs; three folds across
the two MLP candidates emitted the optimizer iteration-budget warning.
The 8/16-unit MLPs do not beat the smaller forest's development macro F1.
The larger forest offers a potential 3.98-point gain at greater parameter
and branch cost; no validation/export claim is made. Further material
work requires independent real-world mixed-region presence labels, more
minority page-type and Swahili examples, and an independently reserved
validation split for alternative models. No final reserve was accessed.
