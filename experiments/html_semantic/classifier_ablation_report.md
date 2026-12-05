# Page-conditioned article projection ablation

**Reject page-conditioned selection.** The measured classifier remains
optional research evidence; it should not influence document ownership or
extraction. No runtime change or model retuning.

Fixed exact dependency: content branch commit
`cf37ba0129825bb8ec4406b0f92a8350b010fa87`, including discussion
corroboration `7661262c43e7b6cfe658f0ad62f0aa6b22bf8d09`, the explicit
legacy provenance seam, and the shared feature implementation. Frozen
classifier SHA-256
`f80c285a6263a978290c28d6353e503e881ac70d015aee52ecc695cb3470e6cc`.
Evaluated only the original fixed development manifest (digest
`ffa311842b512a01aebce2b5533e0c296a9462511d9bd24dc1b890a471dddc29`),
3,797 known article records. No validation/final reserve accessed.

## Predeclared intervention

Compare semantic plain article projection to the same projection with
conservative page-classifier tie-break:

- Require one independently evidenced article region only, no discussion
  evidence, no compatibility fallback and no limit.
- Require model primary not article (including abstention). The model
  does not override evidence of separate regions.
- Require an ordinary selected legacy winner (not structured-data
  rescue), with exact source-index proof: root and every retained visible
  text node already belong to the current independently evidenced article
  region. Reject any discussion/reply scope evidence in the legacy view.
- Render legacy's proven retained subtree only, filter all hidden source
  nodes, preserve source order. Do not use potentially untracked legacy
  body expansion. Model failure leaves unchanged output.
- All other projections identical. The unchanged semantic projection
  emits the first source-ordered article or safe compatibility document, or
  falls back only on no-discussion, no-limit abstention, consistent with
  the shared article projection diagnostic.

This is deliberately one narrow, conservative hypothesis, not an
arbitrary classifier-driven deletion policy. Retain only for >=0.25
percentage-point improvement in paired macro F1, nondecreasing recall and
a domain-clustered 95% paired bootstrap lower bound above zero. Bootstrap
1,000 replications, seed 20261205. Dev evaluation is diagnostic because
the model was fit to development groups; it is not independent model
generalization evidence.

## Measured development results

Plain-text token-overlap macro precision/recall/F1, using the existing
Han/Japanese character and other-language word tokenizer:

| Projection | Macro P | Macro R | Macro F1 |
|---|---:|---:|---:|
| Unconditioned | 87.8912% | 88.3441% | 86.2359% |
| Page-conditioned | 87.8914% | 88.0343% | 86.2170% |
| Difference (pp) | +0.00016 | -0.30977 | -0.01889 |

Domain-clustered 95% interval for paired macro-F1 delta:
[-0.08487, +0.02466] percentage points. Retention criterion fails for all
three required conditions.

Of 3,797 pages, 248 eligible, 227 identical and 21 changed (3 improved,
18 worsened). Reasons: model article 1,149; not an ordinary single
article 2,382; parse/unavailable 14; unproven ownership 3; no selected
legacy winner 1; legacy identical 227; changed 21.

| Language slice | Pages | Changed | F1 delta (pp) | Recall delta (pp) |
|---|---:|---:|---:|---:|
| ar | 1,714 | 18 | -0.06293 | -0.68538 |
| unknown | 637 | 3 | +0.05674 | -0.00229 |
| all other language slices | 1,446 | 0 | 0 | 0 |

Zyte slice 118 pages, one changed, +0.28070 F1 pp, no recall change.
WCXB 519 pages, two changed, +0.00582 F1 pp. ISPRAS-multilingual 2,446
pages, 18 changed, -0.04410 F1 pp. Other corpus slices unchanged.

Interpretation: provenance constraints already make independent
semantic selection conservative. The classifier contributes no useful
selection evidence on this intervention; it would drop some legitimate
Arabic article content. It must not route or delete extraction based on
uncertainty or disagreement with structural evidence. No additional
threshold sweeps or validation tuning is warranted.

## Reproduction and safety checks

```sh
ldc2 -O2 -I="$EXACT_CONTENT_WORKTREE/source" -I=source -i \
  -of=/tmp/semantic-classifier-ablation \
  experiments/html_semantic/classifier_ablation_probe.d "$LEXBOR_STATIC_LIBRARY"
python experiments/html_semantic/classifier_ablation.py \
  --dev "$PRIVATE_DEV_MANIFEST" --probe /tmp/semantic-classifier-ablation
```

With LDC 1.43.0, native tests (including imported suites) pass for 11
modules. Explicit foreign visible text and discussion evidence reject
tie-break; hidden fixture text is excluded before rendering. The paired
scoring runner mechanically checks projections reported unchanged have
byte-identical private output and changed rows have eligibility proof,
nonarticle model primary and article status. Outputs are aggregate only;
the native probe's paired text must stay in captured private subprocess
output. No production default, public API or release change.
