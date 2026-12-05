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
