# Semantic multi-document extraction — completed experiment, negative adoption decision

**Recommendation: retain Scrubbed v1.1.0 as the public default. Do not
merge the experimental runtime or deploy it to FairGazette based on this
evidence.** Preserve the reviewed implementation and reproducible research
on the experimental branch. Seek independent real contextual-region labels
and a better ownership architecture before a subsequent adoption decision.

The opt-in prototype emits separate article, discussion, forum, documentation,
listing, and compatibility-other documents with source ownership and replay
metadata. It works on independently authored scenarios, but broad mixed-page
generalization does not justify the complexity and latency.

- Immutable reference: `806f4048322520c831135d17389ecf6e5aff7a8d` (v1.1.0).
- Reviewed final runtime/test candidate: `9fb2ca03ab6bf629574a5695da9346478802fb20`.
- Frozen evaluation commit (documentation-only changes since runtime):
  `0e5de4b173960eaae390fae1c6bfb47466dcaa40`.
- Tracker: [#660](https://github.com/schancel/scrubbed/issues/660).
- Exact iterations and meaningful rejected hypotheses: [ledger](semantic-extraction-experiment-ledger.md).
- Corpus admission/provenance: [protocol](semantic-corpus-protocol.md).
- Runtime lineage and compatibility: [stage contract](html-semantic-split.md).

## Corpus and one-shot final evaluation

| Partition | Real pages | Domain groups |
|---|---:|---:|
| Development (fixed) | 8,889 | 4,576 |
| Validation (fixed) | 2,201 | 1,141 |
| Newly sealed final | 2,044 | 770 |

The final reserve contains 1,526 explicitly labelled articles from 337
domain groups (ten known languages), and 518 general-web records whose
primary type is unknown. Authored mixed partitions are distinct: 12 dev,
8 validation, 8 final. A separately authored 17-page development supplement
and independent partial reply annotations on 10 real development pages
were added without modifying the fixed partitions. Real attached discussion
annotations are partial, not whole-thread gold. The earlier v1.1 final
reserve is historical and was never reused as new final evidence.

All final source/reference bytes and manifest hashes verified by
`corpus_verify.py` before extraction. Corrected final real SHA
`05a600aceac2ebeb1aeee691334945fcfee515e697e6b07dd99d7f523ae25598`,
authored final SHA
`88f7a783b8b6f0a219c7f425795acc6f2bdd5617d5e5e707f53148961eb7684f`.
No final interpretation was used to change source, model, thresholds,
or policy. The one-shot final campaign completed all six aggregate reports.

## Article fidelity, plain lexical projection

| Slice | n | Legacy P | Legacy R | Legacy F1 | Semantic P | Semantic R | Semantic F1 |
|---|---:|---:|---:|---:|---:|---:|---:|
| Fixed dev baseline/initial prototype | 3,797 | 88.715% | 88.363% | 86.945% | 79.082% | 86.746% | 80.339% |
| Fixed validation R1 | 952 | 85.086% | 85.738% | 84.127% | 82.957% | 85.437% | 82.587% |
| Fixed validation final | 952 | 85.086% | 85.738% | 84.127% | 84.942% | 86.077% | 84.112% |
| **Untouched final** | **1,526** | **89.676%** | **90.999%** | **88.807%** | **88.892%** | **90.268%** | **88.057%** |

Final paired delta **−0.750 percentage points**; 337 domain clusters,
95% domain-bootstrap interval **[−2.236, −0.00056] pp**. Micro F1
91.401→90.962%. Nonempty 1,517→1,504; old parser failures 8, candidate
parser failures 8. Candidate also recorded 11 semantic-limit outcomes and
3 no-article outcomes. This is a bounded extraction quality cost, not
permission to relax caps. Do not inspect/tune final cases. The result
contradicts broad parity from the earlier validation sample.

| Final news language | n | Legacy F1 | Semantic F1 | Delta (pp) |
|---|---:|---:|---:|---:|
| Amharic | 50 | 100.000% | 100.000% | 0.000 |
| Bulgarian | 196 | 97.217% | 91.514% | −5.702 |
| Greek | 187 | 90.705% | 90.615% | −0.090 |
| English | 286 | 91.139% | 91.140% | +0.001 |
| Polish | 226 | 82.397% | 82.352% | −0.045 |
| Russian | 253 | 81.528% | 81.528% | 0.000 |
| Thai | 131 | 81.447% | 81.447% | 0.000 |
| Ukrainian | 47 | 99.980% | 99.980% | 0.000 |
| Vietnamese | 100 | 93.854% | 93.854% | 0.000 |
| Traditional Chinese | 50 | 88.695% | 88.695% | 0.000 |

Final corpus slices: DAnIEL new-language (932) 86.208→86.179%; Fundus
(20) 96.481→96.488%; ISPRAS new-language (574) 92.758→90.811%.
Final size slices: <64KiB (523) 87.836→87.851%; 64KiB–<1MiB
(1,002) 89.402→88.252%; >=1MiB (1) both abstained. These are aggregate
failure slices, not final-case tuning hypotheses.

## Actual Markdown and semantic split

| Final actual visible Markdown primary | n | Legacy F1 | Semantic F1 |
|---|---:|---:|---:|
| All | 2,044 | 86.766% | 86.201% |
| Known article | 1,526 | 88.498% | 87.741% |
| Unknown type | 518 | 81.665% | 81.665% |

All-page paired delta −0.565pp, 770 domain clusters, interval
[−1.671, −0.00787]pp. Macro P/R 89.749/88.489→89.157/87.939%;
micro F1 87.187→87.013%; nonempty 2,022→2,009. Known primary labels only
select the evaluation channel, not the extraction input; unknown selects
first source-ordered document. No claims about specific unlabelled page types.

Independent validation actual Markdown (2,201 pages) showed +0.139pp
overall, small forum slice +13.44pp (18), but listing −3.12pp (17).
Collection/documentation/product/service essentially parity. WCXB
structure validation n=138: ordered reference blocks 5,542→5,543
of 9,448, heading overlap 1,305→1,305, tables 9→9, quotes 8→8, lists
1,161→1,161. Beginning/middle/end ordered matches 2,045/1,791/1,706
→2,046/1,791/1,706. Explicit structural tests cover captions, quotations,
headings, lists, tables, images and original language. No final full
structure/image/caption gold for all 2,044 pages; no fabricated score.

| Authored mixed final (8 pages, 12 expected documents) | Legacy | Semantic |
|---|---:|---:|
| Matching type count | 7/12 | 7/12 |
| Exact ordered type sets | 2/8 | 3/8 |
| Article macro F1 (7) | 76.804% | 77.212% |
| Discussion macro F1 (4) | 22.000% | 23.684% |
| Article required markers | 23/33 | 24/33 |
| Article forbidden markers absent | 21/25 | 21/25 |
| Discussion required markers | 1/17 | 5/17 |
| Discussion forbidden absent | 4/21 | 7/21 |
| Emitted/expected reply count overlap | 0/7 | 1/7 |
| Exact reply topology | 0/4 | 0/4 |
| Known timestamps exact | 0/1 | 1/1 |

Matched discussion channels empty or absent: 3 of 4 under each;
documentation F1 zero both. Author exact 0/7 both; the aggregate does
not establish why every author was missed.
Final mixed authored corpus is small, but neither this nor independent
validation supports broad reliable separation.

Development-only results show the capability but not generalization:
original authored 18/18 typed and 12/12 exact order; supplement 24/27 and
14/17, 10/11 exact topology, 19/20 explicit authors. Real partial audit
improved 4→9/10 detected discussion regions, 11→24/28 substantially
identified bodies, 3→24/28 explicit authors, 3→15/16 timestamps,
5→18/19 known parent and 0→4/4 nested positions. Strict preservation
retains ambiguous attribution: exact bodies 3/28, partial mean body
F1 80.897% vs R4 37.295%. Do not interpret unannotated output as false
positives or partial body references as complete discussion F1.

## Metadata, identity and downstream contract

Verified actual V3 split events, deterministic immediate parent and ordinal,
stable existing child IDs under comment-only revision, independently owned
content and source node mapping. Actual article bytes and native MinHash
signature are unchanged after attached-comment revision; discussion bytes
and signature change. No SimHash algorithm exists in current source;
byte identity supports deterministic fingerprints but no measurement claim.

Bounded per-reply normalized body, own author and timestamp evidence and
source provenance; unknown is null. Nearest-reply guard rejects sibling and
nested provenance assignments. Strict replay protects all meaningful outside
explicit-body text unless it belongs to exact accepted metadata or actual
evidenced interactive controls. Per-child type is structural inference,
not externally verified fact. Independent multi-article metadata uses
retained source provenance, separate explicit publication/modification
dates, and does not replace inherited original-source fields. Inline event
dates, nested foreign identity, conflicting or unstated evidence abstain.
No broad final metadata exact-match corpus beyond explicit available
labels; metadata improvement claims limited to these regression/audit cases.

Opt-in discussion retain or omit, no automatic PII redaction or source-rights
grant. V3 local file/journal/durable manifest replay and real interrupted
first-child recovery pass; per-file atomicity not multi-child atomicity.
V4 common-stage fanout, JSONL field maps and terminal side-output-after-split
remain guarded (explicitly unsupported). Child structured chunking uses
separate existing contract and reconstructs bytes/lineage exactly. No
guard relaxation, no FairGazette production work.

## Classifier and contextual model decisions

Native fixed 48 floats, immutable model, no runtime Python/LLM. Development
rules/logistic/shallow tree/small forest OOF macro F1 .240/.378/.268/.434;
16-tree depth-six forest validation .472 raw macro F1, .931 article F1,
85.17% overall. Additional tiny MLP/forest alternatives evaluated. Model
generated bytes and 1,045 native-vs-offline predictions independently
verified; post-seal fixed retrain byte-identical. Explicit missing presence
negatives not invented; unsupported heads remain unknown.

Final real labels only article: 1,518/1,526 parsed, 1,316 correct selected
article predictions, 58 abstentions, raw top class correct 1,348;
selected accuracy 1,316/1,460=90.14%. Remaining selected false categories:
forum 8, collection 48, service 52, listing 17, product 13, documentation 6.
Final mixed primary 3/8 correct, 3 abstained, 1 forum/1 article cross-error.
Feature/inference speeds do not justify unsafe routing. All-domain paired
page-conditioning ablation on 3,797 dev articles changed 21 pages,
F1 −0.019pp, recall −0.310pp; reject. Numeric-only final inference
median/p95 300/700ns (includes probe context, not full HTML pipeline).

Independent authored block classifier (12 dev/8 validation, unknown masked):
rules .6294, local logistic .6497, contextual .7532, bounded four-state
Viterbi .7325 macro F1. Reject DP; contextual research promising but
insufficient independent real labels for runtime deletion. No runtime
learned block model.

Template recurrence parser-backed prototype 2/3/5/10/20 independent pages,
2,734 dev attempted, 2,526 usable. Common k20 cohort structural context
and context-only both flag five proxy chrome with no reference content loss.
Recurrence-only flags 692 reference-overlapping blocks. Authored separate
fixture proves preservation of recurring civic/editorial prose; no
demonstrated profile assistance benefit. Reject runtime template removal.
Profile identities, scoped layout, immutable canonical counts, training
dedup and replay tools retained.

## Allocation and native execution

Actual stage 72-page fixed development mixed cohort, 3 fresh process trials
per mode/worker count, 1,000 attempts per worker; all 30,000 ordered
lineage/content/metadata results verified against same-mode sequential
digests. Shared unrelated host build load, interleaved orders and median of
trials; results are wall-time diagnostics.

| Workers | Legacy median / p95 | Semantic median / p95 | Legacy RSS | Semantic RSS |
|---:|---:|---:|---:|---:|
| 1 | .476 / 4.004ms | .570 / 4.477ms | 99.19 MiB | 99.81 MiB |
| 4 | .936 / 9.894ms | 1.070 / 11.538ms | 118.92 MiB | 118.91 MiB |

p95 overhead +11.8%/+16.6%, exceeds desired 10% guard. Wall attempts/sec
662→630 single, 1036→990 four; GC allocated bytes 8.309→8.415GB and
33.724→34.131GB, includes verification and content materialization.
GC pause totals 39.1→37.3ms and 565.4→542.7ms. No material RSS regression.
Actual p95 only times runCompiledJob, not verification.

| Native phase (380 dev x3) | Legacy median/p95 ms | Semantic median/p95 ms |
|---|---:|---:|
| Parse | 1.160/4.455 | 1.194/4.424 |
| Features | — | .202/.643 |
| Selection | combined below | .154/.977 |
| Render (legacy combined selection) | .349/1.619 | .165/1.070 |
| Total | 1.569/5.459 | 1.921/6.468 |

Optional observational classifier in paired phase mode uses 1.5/2.8µs
median/p95 including phase timer. Never routes extraction. Actual model
inference itself <1µs on original numeric benchmark. Parse dominates,
but extra passes add measurable total cost.

Allocator experiment five policies, 135,000 document attempts equal
output. Four-worker p95 append/exact/reserved/grow-fresh/grow-reused
10.57/11.71/11.30/11.09/14.30ms and RSS 152/169/155/185/171MiB. Scratch
GC reduction with arena did not produce robust end-to-end benefit.
Direct typed index / checked byte offset / generic table approximate
1.18/1.39/2.04ns. Prefer exact contiguous buffers and direct IDs; no
slab or general arena runtime change. Allocation ownership/cap/overflow/
resize/lifetime/concurrency tests passed. Facts-only specialization and
skip-reply pass both rejected for insufficient stable improvement; original
single analysis path and simpler bounded allocation restored. No global GC
or Lexbor ownership changes.

## Test gates, exact evidence and stopping reason

- Independent final runtime review: 42 linked targeted modules; all
  known material source-scope findings repaired. All-field parity during
  no-skip restoration: 8,928 dev attempts. Legacy selector provenance
  seam parity: 8,889 fixed dev.
- `dub test --compiler=ldc2 --build=release-unittest`: **107 modules pass**.
  An interim unchanged PDF timing fixture failed under external build
  load, then exact final rerun passed. Existing release and separately
  instrumented manifest-harness builds pass. Existing gallery closure and
  all eight pipeline checkers, CLI/version goldens and experimental
  split/omit/replay/crash recovery/guards pass. No release published.
- Research Python protocol, classifier, allocator and evaluator tests passed.
  Independent evaluation review corrected raw calibration vs selective
  score, failed-input denominator and malformed reply topology scoring.
  Final campaign script tested only on synthetic smoke before actual final.
- R3/R4/R5 consecutive independent validation rounds did not improve
  primary metric by 0.25pp or material split/structure; real dev-specific
  improvement did not generalize. Final safety/listing fixes did not
  alter this evidence. Listing cap/ambiguous forum grouping, inadequate
  independent contextual labels, latency and final Bulgarian quality
  loss remain. Further heuristic expansion would require a larger
  architecture/data change; stopped by convergence boundary, not time cap.

No final case tuning occurred after the one-shot campaign. Machine load
affected performance precision; repeated prior rounds also exceeded the
latency guard, so the uncertainty is not a basis for claiming a pass.

Final aggregate report digests (private files, no raw third-party text):
- `news-quality.jsonl`: `795e09ad020059e6bbfe58dd3bd913572938201f4c40444b32a37b3e9d6478e8`
- `news-paired.jsonl`: `4eb32128868689e68b8b22a5316ab2292713a35767da5ce81c8144a803fc56ac`
- `general-markdown.jsonl`: `8245b2c972cf11d261c471153ec1a1a94ef35094dbcf935ecb538dacb8333fb5`
- `mixed-splits.jsonl`: `a21fd6d7252e435c80472d2591e6e57e35622b08d07a3de4a9a3c7c55745c5c7`
- `real-classifier.jsonl`: `965b41099fb70a86e1e81fb886f4bb3272903727ec3e622a1d5b82c7c9f15d08`
- `mixed-classifier.jsonl`: `54b212d9cdc16d5d6978d21afdaea5b865e5b0b5ac4f9be8d5921a9d2ae1359a`

The [v1.1.0 release](https://github.com/schancel/scrubbed/releases/tag/v1.1.0)
remains the supported FairGazette dependency. Do not promote this prototype
or publish a new release. A separate reviewed opt-in adoption decision
would need new independent contextual labels and resource evidence.

### Post-freeze compatibility-only check

Draft PR CI initially passed production package/tests, all advertised
examples, and the existing legacy corpus per-page outcome pin. Native
arm64/x86 SHA proof caught a test-only direct hash call in the semantic
chunk regression outside the frozen production caller inventory. No
production hash call was added. Test-only `b07fa59` reuses the existing
`ShardDocument.contentDigest()` API over the identical event bytes;
independent review and native harness self-test pass with the original
inventory unchanged. The 42 linked tests pass. No runtime code,
benchmark, model or final-data result was changed or rerun.
