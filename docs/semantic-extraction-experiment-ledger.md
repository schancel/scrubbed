# Semantic extraction experiment — coordinator contract and ledger

Base: 9781f21 (v1.1.0 runtime unchanged; reference tag 806f404).
Goal: opt-in native multi-document extraction, compare quality and cost
against v1.1.0; keep existing selector/default, no release without approval.
The prior final set is historical, not fresh.

## Tier and interfaces
Tier 3 integration (derived identity, ownership, sinks); isolated enabling
feature/model/benchmark slices are Tier 2. No production FairGazette changes.
Use existing StageDecision.split, StageCardinality.maySplit and
Document.derivedChild/executor event lineage; terminal side-output restrictions
remain. Explicit opt-in retain discussion by default, omit policy available;
no implied PII redaction or rights expansion. No raw article/discussion output
in public logs. Preserve immutable ownership of emitted content across scratch
reset; resource bounds and deterministic source ordering.

Shared analysis facade: effects.html_semantic_features.analyzeSemanticHtml
returns tree-aligned node facts and fixed float[48] page vector, schema
scrubbed.semantic-dom.v1. Classifier uses independent presence probabilities
only for labels attested by data; unknown not negative. Block policy owns
region/ownership and rendering, not page classifier. Parser-backed template
profile is optional, immutable, bounded and only supplemental evidence.
No new runtime LLM or third-party ML framework. Use offline training/export.
Historical and new final remain separate, no evaluation before convergence.

## Work lanes
| Lane | Scope |
|---|---|
| Foundation | html_semantic_features.d and feature_probe.d |
| Corpus | private grouped manifests and new reserve; corpus tooling/report |
| Classifier | html_semantic_classifier.d, classifier training/evaluation |
| Blocks | html_semantic_blocks.d and block probes/tests |
| Split | html_semantic_split_stage.d, registration/CLI integration |
| Template | parser-backed profile prototype and tests |
| Allocation | allocator benchmark and optional private scratch representation |
| Coordinator | integration, exact reviews, baseline and paired ablation ledger |

Acceptance: synthetic visible mixed documents, complete article and attached
discussion separate, original order/links/metadata/rights preserved, bounded
failure and stable identity. Compare exact baseline/projected articles and
independent discussion labels; old default untouched. Predeclare paired
news macro F1 and all other measures; no final tuning. Three meaningful
subthreshold rounds or documented architectural boundary, and full gates.

## Frozen reference measurements (not optimization rounds)

Reference probe compiled from 9781f21, runtime and prior experiments identical
to 806f404. Private corpus manifests fixed by corpus lane (dev 8,889 and
validation 2,201; known article labels 3,797/952). No final reserve touched.

| Slice | n | Macro P | Macro R | Macro F1 | Nonempty |
|---|---:|---:|---:|---:|---:|
| known article dev | 3797 | .887147 | .883632 | .869446 | 3732 |
| known article validation | 952 | .850863 | .857377 | .841269 | 926 |

Baseline adapter 4a64be3 exposes old main and optional comment channels; main
label is deliberately always article because old output has no classification.
Authored mixed dev (12 pages, 18 expected docs): article macro F1 .877249,
discussion .641026, 13 matching types, 6 exact ordered sets, no reply identity
evidence. Explicit missing replies count against metadata denominators; invalid
reply parents fail topology (73f3853). These synthetic metrics are not generic
news quality. Private results remain outside repository.

Initial classifier experiment (pending exact candidate review): 48 feature
rules/logistic/shallow tree/forest OOF macro F1 .240/.378/.268/.434; forest
validation .472, article .931; mixed primary 3/8 correct. This does not justify
exclusive routing; preserve independent explicit ownership. Presence negatives
not annotated in real manifests, so unsupported heads must abstain.

Initial feature implementation 93c160d (pending review): exact 48B/node facts,
104–40,004 synthetic nodes median feature-only 4–1794us, p95 4–2306us.
Allocator experiments and pipeline-level comparisons pending. Neither these
setup measurements nor probes count toward convergence rounds.

## Initial ownership candidate — rejected on development evidence

Candidate 7105248 (integration 7a42ee1), plain projection b8fddef.
Known article dev 3,797: P .790822, R .867461, F1 .803394.
Paired delta vs v1.1.0 = -6.605pp, 780 domain clusters, 95% bootstrap
[-9.591,-4.056]pp. Direct article 1,611; safe legacy compatibility 1,990;
138 no article, 4 cap, 14 parse failed, 40 abstained.
Mixed authored dev article F1 .900, discussion F1 zero, 9/18 type matches;
legacy article .877, discussion .641. Stage integrated independent 32-unit
module test passed, but missing reply body and low discussion recall were
material review findings, not an accepted improvement.

Reply body scope repaired in 5ffab25 + stage 054c9e3 (review pending).
Structured reply body excludes nested replies/author/time, bounded 64KiB;
aggregate metadata and Markdown remain capped. Revision experiment under way.
Candidate uses owned DOM selector and legacy pruning provenance seam;
no validation admission until candidate frozen.

Initial native phase diagnostic (interleaved 3x380 development pages, schema
5fa7678/e64f50c, excludes stage metadata materialization):
| Mode | p50 total ms | p95 total ms | median GC bytes | p95 GC bytes |
|---|---:|---:|---:|---:|
| legacy Markdown | 1.813 | 7.261 | 862048 | 3682288 |
| initial semantic | 1.899 | 7.345 | 1033360 | 5483344 |
| initial + model observation | 1.865 | 7.043 | 1033848 | 5483344 |

Model observation does not influence selection; timing variation is not
classifier acceleration. Actual semantic analysis increases scratch GC bytes.
This is not an accepted runtime quality improvement.

## Parallel negative/experimental results

- Classifier cd6e2d7, reviewed exact reproduction of model and 1,045 native
  validation predictions, reliability-bin boundary repaired c3f4ba2.
  Mixed authored validation 3/8 primary correct, 3 abstentions. Do not use
  exclusive page routing; no demonstrated extraction improvement.
- Template 76124bd, independent review and authored checks pass; hardened
  integer evidence validation 4f053e7. Real development proxy 2,734 pages,
  2,526 usable, common k20 cohort 848 proxy content/23 chrome/128 ambiguous:
  independent context and structural k20 both remove 5 chrome, no content.
  Recurrence-only wrongly flags 692 reference-overlapping content blocks.
  Author fixtures preserve 30/30 content and correctly flag 15/15 chrome.
  Reject profile-assisted removal: no quality benefit, do not confuse
  token-overlap diagnostic with actual labeled block truth.
