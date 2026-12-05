# Contextual atomic-block classifier and bounded sequence experiment

Ticket #661. **Reject the extra sequence selection complexity. Keep the
contextual classifier as a research direction, not an extraction policy.**
No production/native selector modifications or model promotion.

## Independent annotations

Use the independent corpus lane's fixed authored mixed manifests, never a
web reference corpus with inferred token-overlap labels:

- dev: 12 pages, SHA-256
  `c2caca5e86a5307f550cf53addb70d344b697b3fc7ced51267ef789f6934e3b9`
- validation: 8 pages, SHA-256
  `f4c896bb9aea8155beb98e9d941b685ab0e022bd574543e6ca1f005809861ead`

Domains and HTML hashes are disjoint. The authored units specify explicit
required/forbidden text for each independent article, discussion, or
other useful document. Match full normalized source text units to explicit
labels only; do not approximate by overlap. Only unique exact matches
to one known content class are positives. A unit forbidden by every
authored document and required by none is labelled chrome. Duplicate
occurrences, conflicts and unmatched units remain **unknown**, not negative.
The evaluator verifies the authored dataset and label-basis manifest
fields. No final reserve used. No original text or identifiers emitted
in aggregate results.

The native research adapter uses the shared DOM feature facts and
source-ordered visible text nodes (25 structural features). These atomic
units are deliberately more limited than production semantic blocks: inline
fragments and duplicate occurrences can be unknown, and same-class separate
articles do not yet have distinct class labels. This experiment cannot
assess complete rendering, structure, metadata, ownership, or lineage.
Manual block annotations on real independent pages and nested inline
structures are needed before a genuine deployed classifier.

Development: 99 visible text units, 96 known labels; 80/80 distinct
required units isolated by exact matching. Validation: 61 text units,
58 known labels; 47/48 distinct required units matched. These numbers
must not be interpreted as real-world matching or extraction recall.
All results below score only known units.

## Method and rejection criterion

Freeze four candidates before validation:

1. Structural ownership rules: hard chrome outside explicit substantive
   scopes, reply context, article scope, discussion scope, otherwise other.
2. Local balanced logistic regression (25 features).
3. Contextual balanced logistic regression (77 features): same-owner
   preceding and following atomic text-unit features and presence flags.
4. Contextual emissions plus bounded four-state Viterbi selection, with
   Laplace-smoothed transitions from consecutive independently known
   development labels. Unknown or owner-change transitions are not used
   during estimation. Sequence continuity resets at an explicit ownership
   change or hard chrome boundary. Transition contribution fixed at 0.5;
   maximum 8,192 units, O(16*n) state transitions and O(4*n) backpointers.

Learned candidates share hard out-of-scope explicit chrome constraint,
never treating broad model probabilities as proof of chrome or ownership.
These are offline class predictions, not authorization to delete content.
No page-type predictions used: an independent region can coexist with
another. No template profiles used. Logistic fit uses C=0.5, seed
20261205, standardization and balanced weights; same as page lane.

Sequence selection retained only if it improves macro F1 over **both**
context-only and rules by >=2 percentage points without decreased article
or discussion recall or added cross-contamination. That is a prototype
retention criterion, not permission to change extraction default; tiny
authored samples cannot establish deployment quality even if it passes.

## Results

| Validation method | Macro F1 | Accuracy | Article recall | Discussion recall | Article→discussion | Discussion→article |
|---|---:|---:|---:|---:|---:|---:|
| Rules | 62.94% | 65.52% | 75.00% | 53.33% | 0 | 2 |
| Local logistic | 64.97% | 68.97% | 79.17% | 53.33% | 0 | 1 |
| Neighbor contextual | 75.32% | 79.31% | 87.50% | 66.67% | 0 | 1 |
| Sequence DP | 73.25% | 77.59% | 87.50% | 66.67% | 0 | 1 |

Class support: article 24, discussion 15, other content 8, chrome 11.

| Validation method | Article F1 | Discussion F1 | Other F1 | Chrome F1 |
|---|---:|---:|---:|---:|
| Rules | 81.82% | 69.57% | 47.06% | 53.33% |
| Local logistic | 82.61% | 66.67% | 27.27% | 83.33% |
| Contextual | 87.50% | 80.00% | 42.11% | 91.67% |
| Sequence DP | 84.00% | 80.00% | 33.33% | 95.65% |

Development fit macro F1: 62.28% rules, 95.95% local, 100% contextual,
100% sequence. The perfect in-sample contextual fit and significantly
lower independent quality are a strong warning about overfitting.

DP improves chrome F1 at cost of other and article F1; editorial/discussion
recall unchanged relative to contextual, but macro F1 decreases 2.07
points. **Rejected** without retuning transition weight on validation.
No sequence model or classifier weights exported to production. Contextual
improvement over local is promising on these fixtures, but only 58
validation units from eight synthetic pages; no generalization claim.
A discussion→article error remains, violating desired fingerprint
isolation; use independent structural ownership rather than this model.

## Reproduce

Build from the combined foundation and classifier sources using pinned
Lexbor static library, LDC 1.43.0; Python 3.12, scikit-learn 1.7.2:

```sh
ldc2 -O2 -Isource -i -of=/tmp/semantic-atomic-block-probe \
  experiments/html_semantic/classifier_block_probe.d "$LEXBOR_STATIC_LIBRARY"
python experiments/html_semantic/classifier_block_test.py
OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 python \
  experiments/html_semantic/classifier_block.py \
  --dev "$PRIVATE_AUTHORED_DEV" --validation "$PRIVATE_AUTHORED_VALIDATION" \
  --probe /tmp/semantic-atomic-block-probe
```

Five regression tests cover explicit annotation masking, same-owner
neighbor context, hard chrome reset, skipped unknown transitions, and
block limits. D adapter compiles. Offline probe emits private text solely
to the evaluator's captured subprocess stdout; never publish raw probe
output. No separate runtime/performance claim: this experiment has not
earned native predictor or DP integration.
