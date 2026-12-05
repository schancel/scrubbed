# One-shot frozen final extraction and discussion quality

The coordinator authorized the frozen final campaign on 2026-12-05 after
independent runtime correctness review and convergence. No final record-level
predictions were exposed, and **no final case was used to select or retune a
candidate**. The single campaign completed successfully; its canonical
seal-keyed admission marker is retained. A later exact validation replay is
separate historical validation, not a second final campaign.

## Immutable inputs and runtime ablation

| Mode | Exact immutable revision |
|---|---|
| Legacy article/old bounded comments | `9781f210c10af8adc7ce6fde159676425d81dae3` |
| Article-only | `84344ee3862d6742e554e5ad23b634e78e825b62` |
| Independent discussion-only | `55941e137ea32cd8eff1e4b57eafa3628effc9bd` |
| Combined | `ddee73b14a59c09fbdea030ca51ee798b559fdb0` |

Evaluator integrity hardening is `ad5a92c`; execution worktree revision
`381e49a0c96fac25a512d9ecb42eafac59240211` additionally records prior validation.
Probe and evaluator SHA-256 and the Lexbor archive hash are in the frozen
campaign record below. Each ablation was compiled against an immutable source
archive. The actual V3 source-metadata and extraction stages supplied article
Markdown and independently owned discussion output; the old comments channel
is the auxiliary plain-text `extractMainContent(parsed.tree, true).comments`
library return, not an emitted stage child, not the <=512-byte metadata
extension, and not structured reply output. Runtime
resource accounting is a separate native workstream, not inferred here.

New article reserve: 607 independently labeled articles, 31 registrable
domains, 11 previously unused ISPRAS source languages; seal
`10b4d258afa7cd74af6efcc40a4d61524a0ceb6fc302f2cb2444c6c8121513b4`.
New complete-visible mixed reserve: eight real source captures, four PSL
domains, three publisher families, seven positive discussion targets with
a total of 15 independently enumerated visible reply bodies and one explicitly
negative form-only capture; seal
`b254fbb674705b9941d3836fc993d814508d1a71f7a00ee01dcb99d1faa2e83c`.
Every retained source/reference byte was verified before and after compilation,
then before each candidate native batch. Private capture URLs, bodies and
record identities were not emitted to the repository or public reports.

## Editorial main-content results

The primary editorial metric is visible text of actual emitted Markdown,
compared to independently labeled editorial text. An absent editorial document
is a zero score, not omitted. These are **new held-out** results on the cohort
above; do not compare absolute values to older Zyte/WCXB or prior semantic final
cohorts as if they are the same inputs.

| Metric, same 607 final articles | Legacy | Article only | Discussion only | Combined |
|---|---:|---:|---:|---:|
| Macro precision | 73.4865% | 74.6349% | 73.4865% | 74.6349% |
| Macro recall | 73.8447% | 74.8827% | 73.8447% | 74.8827% |
| Macro F1 | 72.0747% | 73.1677% | 72.0747% | 73.1677% |
| Micro precision | 89.5096% | 89.8779% | 89.5096% | 89.8779% |
| Micro recall | 86.0247% | 86.3743% | 86.0247% | 86.3743% |
| Micro F1 | 87.7326% | 88.0913% | 87.7326% | 88.0913% |
| Nonempty editorial extraction | 553 | 552 | 553 | 552 |
| Nonempty with zero token overlap | 0 | 0 | 0 | 0 |
| Nonempty with precision <10% | 79 | 72 | 79 | 72 |
| Approximate retained reference blocks / 8,275 | 6,774 | 6,825 | 6,774 | 6,825 |
| Ordered retained blocks / 8,275 | 4,412 | 4,448 | 4,412 | 4,448 |
| Begin/middle/end ordered hits | 1,638/1,436/1,338 | 1,651/1,448/1,349 | 1,638/1,436/1,338 | 1,651/1,448/1,349 |

Article-only and combined show +1.0930 percentage points macro F1 versus legacy;
95% paired domain-cluster bootstrap interval (5,000 draws, n=31 domains)
**[-0.0287,+3.2869] pp, includes zero**. Discussion-only versus legacy and
combined versus article-only have exact aggregate deltas zero on this reserve.
The point estimate is encouraging in light of the prior independent validation
and low-precision false-success reduction, but this final cohort does not prove
a precise positive generalization effect or exclude substantive per-page loss.
One additional candidate output is empty compared to legacy; we do not diagnose
or retune from that individual final record. Absolute aspirational quality
targets are not met on this harder, language-skewed cohort.

### Language and input-size strata

Article-only equals combined and legacy equals discussion-only on all reported
cohort aggregates. Exact public aggregate strata:

| Language | n pages | Domains | Legacy F1 | Combined F1 | Legacy/combined nonempty |
|---|---:|---:|---:|---:|---:|
| ca | 6 | 2 | 92.4577% | 92.4577% | 6/6 |
| fi | 50 | 1 | 98.7585% | 98.7585% | 50/50 |
| lo | 49 | 1 | 88.8142% | 88.6199% | 49/48 |
| mk | 105 | 5 | 86.8492% | 92.5464% | 105/105 |
| nl | 96 | 1 | 19.2763% | 19.2763% | 96/96 |
| no | 82 | 11 | 93.2128% | 93.2128% | 81/81 |
| si | 46 | 1 | 99.1596% | 99.1596% | 46/46 |
| sk | 57 | 4 | 89.9582% | 89.9582% | 57/57 |
| sl | 47 | 2 | 6.3637% | 6.3637% | 3/3 |
| sq | 59 | 2 | 78.0890% | 79.3559% | 52/52 |
| tl | 10 | 3 | 69.6316% | 69.6316% | 8/8 |

The Lao cohort has a small negative point estimate (-0.1944 pp) and one
additional empty extraction. Gains are concentrated in Macedonian and Albanian.
Small-domain buckets are descriptive; the near-zero overall lower CI and
unresolved very low Dutch/Slovenian scores caution against claiming broad
coverage. Arabic, Persian, Russian and Chinese are not in this new article
reserve; Arabic/Russian/Chinese results on historical validation have a
separate report. No final-by-case diagnosis or tuning is authorized.

| Input size | n | Legacy macro F1 | Combined macro F1 |
|---|---:|---:|---:|
| <64 KiB | 147 | 92.3059% | 92.2411% |
| 64 KiB–<1 MiB | 460 | 65.6095% | 67.0724% |

The paragraph metric uses approximate >=90% token coverage of a reference line
against a rendered Markdown inline block; the ordered variant consumes the
next matching block. This is a retention/ordering signal, not a claim of exact
DOM structure or sentence alignment.

### Strict metadata and richer structure

The ISPRAS archive supplies editorial title, publication date, and some author
labels. It has no independent modification-date, canonical URL, language
metadata or rich-structure gold for these 607 rows. Counts are strict normalized
literal equality of actual stage output against supplied labels, not inferred
canonical dates or guessed authors:

| Field | Known labels | Legacy exact/emitted | Article-only exact/emitted | Discussion-only exact/emitted | Combined exact/emitted |
|---|---:|---:|---:|---:|---:|
| Title | 607 | 381/548 | 381/547 | 381/548 | 381/547 |
| Author | 302 | 18/136 | 18/136 | 18/136 | 18/136 |
| Publication date | 607 | 0/269 | 0/269 | 0/269 | 0/269 |

No metadata quality improvement is demonstrated here. Literal date mismatches
may reflect format/normalization as well as missing/wrong content; these data
alone do not establish semantic date equivalence. The missing title output
tracks the article emission difference; do not claim metadata parity on every
record from aggregate counts. Unknown labels were not scored as negatives.

The eight fresh mixed captures contain four independently DOM-annotated
editorial bodies, from two publisher families. All four ablations have exactly
99.1025% visible macro F1 and 100.0% recall on those four editorial bodies;
micro F1 99.5951%, no missing/zero/low overlap outputs and 64/69 ordered blocks
(begin/middle/end 24/21/19). This tiny article subset, rich enough to label
structure independently, supplied the following **count-overlap** measures,
unchanged by all ablations (not one-to-one structural alignment):

| Rich feature | Gold | Output/visible count evidence | Count overlap |
|---|---:|---:|---:|
| Paragraph | 51 | 96 | 51 |
| Heading | 10 | 12 | 10 |
| List item | 27 | 27 | 27 |
| Image reference | 2 | 2 | 2 |
| Figure caption | 2 | 2 visible literal matches | 2 |
| Quote | 1 | 1 | 1 |
| Table | 3 | 0 rendered Markdown table tokens | 0 |
| Table row | 359 | 0 rendered Markdown table-row tokens | 0 |

The table text may remain in the visible output, but default Markdown structural
fidelity is not demonstrated for these complex tables. This is an unresolved
structural output gap, not grounds to tune on the newly revealed final cases.
Future independently sampled table-rich research should test structure rather
than infer success from body-text F1. The existing optional table modes remain
unchanged by this work.

## Fresh complete-visible discussion results

Every visible reply in each admitted static capture was enumerated independently;
these labels do not describe deleted, hidden, dynamically unloaded, or later
pages on the live site. All eight captures are English and cover only three
publisher families; final generalization power is substantially limited.

| Metric, 8 captures / 7 positives / 15 visible replies | Legacy | Article only | Discussion only | Combined |
|---|---:|---:|---:|---:|
| Discussion outputs counted (legacy auxiliary, candidate child) | 4 | 4 | 4 | 4 |
| Type-count overlap / 7 | 3 | 3 | 4 | 4 |
| Body-evidenced region correspondence / 7 | 2 | 2 | 3 | 3 |
| False form-only auxiliary/child output / 1 | 1 | 1 | 0 | 0 |
| Identified structured replies / 15 | 0 | 0 | 5 | 5 |
| Emitted structured reply records | 0 | 0 | 7 | 7 |
| Strict exact reply bodies / 15 | 0 | 0 | 0 | 0 |
| Explicit known authors exact / 15 | 0 | 0 | 5 | 5 |
| Explicit machine timestamps exact / 12 | 0 | 0 | 2 | 2 |
| Explicit known parent relationships / 8 | 0 | 0 | 2 | 2 |
| Known incorrect-present author/date | 0 | 0 | 0 | 0 |
| Invalid actual topology | 0 | 0 | 0 | 0 |
| Visible cross-region marker contamination | 0 | 0 | 0 | 0 |
| Structured raw body macro F1 | 0% | 0% | 41.2355% | 41.2355% |
| Rendered visible body macro F1 | 5.5982% | 5.5982% | 25.6657% | 25.6657% |

Structured identified-reply precision 5/7=71.43%, recall 5/15=33.33%: incomplete
coverage, and two emitted records not independently identified at the declared
threshold. Source role evidence plus body correspondence is not proof of
perfect region ownership; zero contamination markers/known incorrect fields
is only the measured check, not absolute proof of no hallucination or content
leakage. Structured body F1 gains +41.2355pp relative to plain baseline's
nonexistent reply-record channel; domain/family-clustered paired interval
**[0,+80.0] pp** from only three positive publisher families. The wider interval
and incomplete coverage make this exploratory capability evidence, not a claim
of reliable production reaction summarization across the web.

By page type (discussion-positive samples in denominator):

| Type | Total captures | Positive targets | Expected replies | Legacy body-evidenced / targets | Combined body-evidenced / targets | Combined identified / emitted | Combined structured body F1 | Combined rendered visible body F1 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Attached/civic article | 4 | 3 | 4 | 2/3 | 2/3 | 4/6 | 76.9454% | 29.9547% |
| Standalone forum | 4 | 4 | 11 | 0/4 | 1/4 | 1/1 | 14.4531% | 22.4490% |

Attached exact authors 4/4, machine date 1/1 and parents 2/4; standalone forum
1/11 exact authors, 1/11 machine dates, 0/4 parent links. The forum reply
recall is only 1/11 despite meaningful improvement over a legacy mode with
no structured posts; preserve user-visible opt-in and unknown/abstention
semantics. On this mixed cohort combined and discussion-only are identical
on all aggregate discussion metrics. No final-driven candidate changes are
permitted. A future architecture/data investigation needs genuinely new
independent complete multi-family discussion annotations.

## Exact evidence and disposition

The final campaign `SUCCESS` recorded these aggregate report SHA-256 digests:

- `articles.jsonl`: `cd44ecfbd07d56af3947e1ed17d7aff285f6684a195efd71193a627449da31db`
- `mixed.jsonl`: `7f0147c51554120ca199d4809cb8e66d2bc3356e3d6527b8674425dc367ca2f8`
- native probe source: `7edd2f76bd4aea243c8064d600fb40b316a75283a4af519e89a20d543df1d751`
- evaluator source: `570ef884791643c69dd4f1e7a3cdbc3716a502e5c6717bb7865bfcb0942f9006`
- Lexbor archive: `8e84d0c40509f6b669542cbf247fd78abc6ae9800ec68ea7a2d7ba2e41d366ed`
- legacy probe: `646a1bd15eba86b21d4dc5841e62646bbe424cfa9d85843691efcbc8bde280a0`
- article-only probe: `5b7bff3cda81f25905259c5e63fe65c87588cb4be2775956751cf86e0023ad50`
- discussion-only probe: `3f02a553047805eea62b48463164317481a02ce0f91b51d7c6c7545907903767`
- combined probe: `c228812ccab26cdbb5e3d40f6c63c6a9fe872064836beeb6ae15a2d3168fe9e9`

The article candidate's prior validation improvement and encouraging final point
estimate merit retaining the separately reviewed branch; the final lower CI
crossing zero and one additional abstention preclude claiming unqualified
default-selector improvement. The independent discussion stage is a useful
opt-in experimental capability, not yet comprehensive or routine FairGazette
reader-summary ingestion. Strict exact reply fidelity, wide family coverage,
standalone forum discovery, and reliable metadata/shape remain open. Leave
existing public APIs/defaults stable until explicit acceptance. No release or
FairGazette deployment was authorized or performed by this evaluation.

The historical validation replay against these exact frozen discussion/combined
revisions completed separately and both aggregate outputs were byte-identical
to prior validation reports (952 known articles, 15 visible mixed captures).
See `followup-prospective-validation.md`; no final re-evaluation or runtime
changes resulted.
