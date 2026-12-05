# Prospective four-way validation (not frozen final)

Exact source archive revisions: baseline `9781f210c10af8adc7ce6fde159676425d81dae3`,
article-only `84344ee3862d6742e554e5ad23b634e78e825b62`, discussion-only
`c667edc2d00c70a39ed6c048ba1fb93a3b2c09fc`, combined
`109bcc012a789eccc623987103179588d18efde4`. This is a provisional interaction
measurement; review-triggered candidate repairs may change the latter two.
No final input or admission ledger was accessed. All four archives compiled
and the actual V3 `html-metadata-annotate` + extraction stage adapter ran on
identical private historical validation inputs (952 known article pages, 193
domains) and 15 independently complete-visible mixed captures (15 domains).
Markdown visible text, not raw wire Markdown, is the editorial quality channel.

| Validation article metric | Legacy | Article only | Discussion only | Combined |
|---|---:|---:|---:|---:|
| Macro P | 84.4333% | 85.6869% | 84.7828% | 86.0364% |
| Macro R | 85.7710% | 87.0653% | 86.0966% | 87.3910% |
| Macro F1 | 83.7279% | 84.9985% | 84.0706% | 85.3412% |
| Micro F1 | 87.2961% | 87.4450% | 87.3329% | 87.4819% |
| Nonempty | 926 | 926 | 926 | 926 |
| Zero-overlap nonempty | 0 | 0 | 0 | 0 |
| Nonempty with P<10% | 34 | 25 | 31 | 22 |
| Ordered retained reference blocks (of 15,949) | 10,305 | 10,330 | 10,305 | 10,330 |

Paired domain-clustered macro F1 deltas versus legacy (5,000 draws): article
only +1.2706pp, 95% descriptive interval [+0.0394,+3.0836]pp; discussion only
+0.3428pp [0,+1.2455]; combined +1.6134pp [+0.2258,+3.6086]. The combined
increment vs article-only equals the standalone discussion increment in this
aggregate cohort, with no detrimental interaction observed. Ordered block
counts beginning/middle/end 3835/3345/3125 → 3849/3349/3132 for article-only
and combined. Strict actual stage metadata matches were identical in all four
ablations: author 118/368 (263 emitted), publication date 59/825 (291 emitted),
title 388/847 (817 emitted). Literal date format differences are not normalized
into speculative equivalence. Unknown/unlabeled metadata is unscored.

| Article language group | n | Legacy F1 | Combined F1 |
|---|---:|---:|---:|
| ar | 286 | 94.51% | 96.73% |
| ru | 132 | 79.27% | 85.85% |
| ja | 49 | 81.27% | 81.27% |
| sw | 42 | 87.74% | 87.74% |
| zh | 37 | 95.82% | 95.82% |
| zh-cn | 250 | 72.48% | 72.48% |
| unlabelled | 156 | 82.59% | 82.79% |

Mixed validation editorial text (14 independently labeled article pages):
legacy and discussion-only macro F1 83.6101%; article-only and combined
90.3506%, +6.7404pp paired interval [0,+20.2213]pp. The four-way overlap is
consistent with article-only and discussion-only changes remaining independent
on this small cohort.

| Complete visible mixed validation | Legacy | Article only | Discussion only | Combined |
|---|---:|---:|---:|---:|
| Body-evidenced region correspondence / 5 | 5 | 5 | 3 | 3 |
| False form-only auxiliary/child output / 10 | 10 | 10 | 0 | 0 |
| Identified structured replies / 38 | 0 | 0 | 33 | 33 |
| Emitted structured replies | 0 | 0 | 35 | 35 |
| Strict exact reply bodies / 38 | 0 | 0 | 0 | 0 |
| Exact authors / 37 known | 0 | 0 | 24 | 24 |
| Machine datetime / 3 known | 0 | 0 | 1 | 1 |
| Parent links / 37 known | 0 | 0 | 32 | 32 |
| Known incorrect present author/date | 0 | 0 | 0 | 0 |
| Visible cross-ownership marker contamination | 0 | 0 | 0 | 0 |
| Structured raw body macro F1 | 0% | 0% | 46.10% | 46.10% |
| Rendered visible body macro F1 | 75.46% | 75.46% | 43.06% | 43.06% |

The legacy `extractMainContent(parsed.tree, true).comments` auxiliary library
return can retain visible text but has no structured reply records or emitted
child; it returns form controls as comments on every explicit negative.
The independent path emits structured records and avoids those false regions,
but misses two positive source regions. The rendered body score includes
legitimate metadata and any leaked controls. It is not structured body score.
Paired structured body macro F1 increase vs legacy +46.10pp, descriptive
five-positive-domain interval [11.18,81.03]pp. The two structured ablations
have identical metrics here. This is diagnostic validation, not final proof.

Aggregate report SHA-256 identities:
- `articles.jsonl`: `ca54906602eaba687b95467d92f16ad98942f2eae0b59e13075d838535d7f311`
- `mixed.jsonl`: `eb558b18ef13391e5a1055edb307670edc53e8e1000cc7d71e8f7e94dfb46c0e`
- private derived validation input manifest: `57b492842ae80c2e2de12a45e620487672b95535d4ae327b78874e949003f9c9`

The native binary digests and exact source identity are recorded in private
freeze evidence. The aggregate artifact contains per-language, type, and input
size rows; no private source content or source identifiers are in this document.

## Correctness repair replay

After independent review-triggered runtime corrections, the complete four-way
validation campaign was repeated with discussion-only
`e67dd2cc1e73732c51f5e59f4b0882c09008638a` and combined
`9f6af10e1670abe274190664ca6bd3c0a5b9bba2`. Baseline and article-only immutable
revisions did not change. Both aggregate report files are byte identical to the
prior campaign (108 article rows, 143 mixed rows), with the same SHA-256 values
above and same private derived input manifest hash. The new binary hashes
record the corrected exact native builds; no final rows were extracted. The
later graph ownership correction also passed a standalone blind mixed replay
with all aggregate group metrics unchanged.

## Frozen exact validation replay

The same historical validation campaign was rerun against the final frozen
runtime revisions discussion-only `55941e137ea32cd8eff1e4b57eafa3628effc9bd`
and combined `ddee73b14a59c09fbdea030ca51ee798b559fdb0`, using the same
verified source manifest hashes and identical baseline/article-only revisions.
Both aggregate report files again match the original campaign **byte for byte**
(108 article rows and 143 mixed rows), with the same report and private input
manifest SHA-256 identities above. This is an exact-revision check on historical
validation only, not a rerun of the sealed final reserve. The fresh final
result is separately preserved in `followup-frozen-final.md`.
