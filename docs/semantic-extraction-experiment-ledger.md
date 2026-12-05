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

Additional diagnostics:
- Actual stage vs legacy Markdown on 517 development WCXB articles with
  reference Markdown: 506/489 nonempty (legacy/initial), ordered reference
  blocks 28,737/28,892 of 43,063. Heading count overlap 5,746/5,702; tables
  66/70; quotes 47/49; list items 5,251/5,698. Initial over-emits many blocks;
  these count overlaps are not a license to accept article precision loss.
  No gold images; caption fidelity requires independent authored evidence.
- Independently reviewed exact stage 0b09de5+0d11566+054c9e3+f0d71f6+d31d8e6:
  34 module units, real CLI partial child publication/SIGKILL/uncertain
  recovery/explicit retry passed. Identical source and revised comments:
  stable IDs and article bytes/actual MinHash payload, different discussion
  bytes/MinHash. Original title/date/byline/license provenance inherited;
  it is not a discussion-author claim. No SimHash implementation found.
- Independent review found reply-inline time erroneously treated as metadata,
  and Persian ZWNJ stripped. e2cf954 repairs both; independent original
  fail-before fixtures now pass, 34 units green.
- Contextual block research 148389b: 12 authored dev/8 validation, exact
  independent units 80/80 and 47/48, unknown masked. Validation macro F1
  rules .6294, local logistic .6497, contextual .7532, Viterbi .7325.
  Reject DP; contextual classifier promising but too few independent real
  labels to route/delete content. Same-document contradictions masked in
  a94aea8 (6 tests pass). No runtime learned block model.
- Allocator 0afe7ad, independently reviewed corrected 135,000 attempts;
  five modes identical outputs. Four-worker p95 ms append/exact/reserved/
  grow-fresh/grow-reused 10.57/11.71/11.30/11.09/14.30; peak RSS MiB
  152/169/155/185/171. Single-worker reserve p95 +10.64% vs exact.
  Lookup direct/checked byte offset/table 1.18/1.39/2.04ns. Custom arena
  eliminates scratch GC but no reliable end-to-end gain; reject production
  adoption pending actual-stage profiling. Use direct indices/contiguous
  exact buffers; retain experimental implementation.

## Round 1: conservative legacy selection + conventional discussion

Development-only incremental scopes:
- 5e141d8 established article chrome policy within owned trees, with exact
  source-node mapping. 2d2b665 proved disjoint compatibility selection
  beside observed discussion markers. Independent legacy probe parity across
  8,889 dev pages is byte-identical after provenance seam f9e52f6.
- Safe compatibility known-news dev F1 .862359 (vs .869446 legacy, -0.709pp);
  135 recovered safe compatibility outputs, 1,574 article, 2,025 ordinary
  legacy, 5 no article, 4 cap. P .878912, R .883441.
- 7661262 conventional discussion and explicit linked forum support: mixed
  dev actual stage matched 15/18 docs, 9/12 exact ordered; article F1 .897,
  discussion .974, 6/6 thread topology, 9/9 reply count.

Frozen first independent validation candidate c01f801c38dc97b48319346c73784194a4a27295:
| Metric | v1.1.0 | R1 |
|---|---:|---:|
| Known news n=952 F1 | .841269 | .825867 |
| Precision | .850863 | .829567 |
| Recall | .857377 | .854373 |
| Mixed n=8 article F1 | .671790 | .658986 |
| Mixed discussion F1 | 0 | .236111 |
| Mixed typed matches / expected | 6/12 | 6/12 |
| Mixed exact ordered sets | 1/8 | 4/8 |
| Reply topology exact | 0/4 | 1/4 |

News paired delta -1.540pp, 193 domain clusters, 95% interval
[-3.987,+0.031]pp. Material discussion gain on small set but inadequate
generalization and news regression: not accepted. Only aggregate validation
feedback relayed to implementation, not cases. Development fixes continue.

Further reviewed defect (not validation-derived): generic short leading
markup such as "Correction:" is not supplied author evidence. 90fadd6
abstains unless explicit byline/schema evidence; preserves ambiguous lead
in reply body. This intentionally reduces exact-author score on authored
ambiguous-lead labels (9/9 -> 0/9) without fabricating facts. 6ae2cb6 direct
stage test verifies null author/source and preserved body.
cf37ba0 generic editorial wrapper requires source and retained headline +
substantive coherent paragraphs; mixed dev article F1 .986798. Neither
candidate evaluated on validation before freeze.

Actual sustained stage executor benchmark (safe pre-7661262, f339c5e):
three interleaved trials of 150 attempts/worker, identical input cohort,
determinism checked each attempt vs same-mode sequential digest.
| Workers | legacy p95 ms | semantic p95 ms | legacy peak RSS bytes | semantic peak RSS bytes |
|---:|---:|---:|---:|---:|
| 1 | 3.651 | 4.001 | 101122048 | 101924864 |
| 4 | 7.086 | 7.726 | 115310592 | 115965952 |
This is near the +10% latency guard; later frozen candidate must be remeasured.

Corpus reserve admission repaired and independently reviewed pre-extraction:
2044 pages/770 domains; explicitly labelled news 1526, generic unknown 518;
8 separate authored final mixed pages. Corrected manifest byte-identical SHA
05a600aceac2ebeb1aeee691334945fcfee515e697e6b07dd99d7f523ae25598.
No features/extraction on final yet. Procedural seal, not OS isolation.

## Round 2: corroborate genuine independent editorial regions

Frozen R2 f0a0b37da1f69bde68070e2bdc4989e45ea11c2b (ff6749a):
ordinary single article retains safe exact old winner; multiple article
children require distinct substantive retained headlines and paragraphs
under coherent independent scopes. Unqualified teaser cards no longer
displace the main story. On dev this recovered essentially all article
quality regression; R2 validation (952 news) P .849423, R .860774, F1 .841118
vs .841269 old. Delta -0.015pp, 193 domain clusters, 95% interval
[-0.051,+0.005]pp. R1->R2 recovery +1.525pp exceeds meaningful threshold.
No material news degradation demonstrated. Mixed validation unchanged
6/12 typed matches, 1/4 exact reply topology, article .659, discussion .236;
generalization remains weak. Independently reviewed actual authored dev
article .986798, discussion .973625, 16/18 types, 10/12 exact ordered,
6/6 topology and 2/2 timestamps; author 0/9 deliberate unknown, body .88918.

Independent R2 review found one explicit recommendation cue corner case:
a long two-paragraph article root marked singular recommendation was
incorrectly emitted as a separate article. Repair required before acceptance.
Stage fixture bf8f172 confirms separate genuine editorial and discussion
children, stable ordered lineage and no short teaser contamination.

Page-conditioned extraction c8d61b1: independently reproduced 3,797 dev
news, 248 eligible, 21 changed (3 better/18 worse), F1 .862359→.862170
(-0.019pp), recall -.310pp, cluster interval [-.0849,+.0247]pp. Reject
classifier routing; source ownership and old winner remain authoritative.
No validation/final used for this hypothesis.

General real-page actual Markdown primary projection (R1, nonarticle/unknown
dev, 5092): macro F1 .563798→.560770. Collections .392632→.347656,
documentation .648339→.648441, forum .498992→.499323, listing
.174690→.183541, product .298245→.310762, service .322823→.320678.
Known primary labels only select evaluation channel, never classifier input.
R2 repeat under way.

V4 common-stage fanout explicitly unsupported (a6882da): rejects both
single derived child and multi-child; HTML pass bypasses common unchanged.
Actual child structured chunking/reconstruction/JSONL roundtrip works as
separate transformation. V3 local output, journal, durable retry pass;
JSONL field maps and terminal side-output stages remain guarded.

Frozen dev/validation raw ordered reference digest side evidence:
936947c6a140caaa57f7c6ac8b83a5f0afff2e4af247cba4e8a2c9fe2cfb71d5
and 39409eaaf74f28ff8172cc4dc191a9f301806786b5c45b0079dbc4f67337e511;
zero nonempty NFC/whitespace-normalized exact reference hash overlap.
No manifest changes. Final corrected seal remains untouched.

R2 actual Markdown validation (2201 total, primary projection from independently
known type where available, first source-order otherwise):
| Type | n | Legacy macro F1 | R2 |
|---|---:|---:|---:|
| All | 2201 | .672806 | .674724 |
| Article | 952 | .837279 | .837077 |
| Unknown | 1124 | .578361 | .580607 |
| Collection | 27 | .187053 | .187053 |
| Documentation | 12 | .684418 | .684418 |
| Forum | 18 | .340668 | .475077 |
| Listing | 17 | .261027 | .229798 |
| Product | 16 | .066832 | .066832 |
| Service | 35 | .250787 | .250787 |

Forum delta +13.441pp, domain CI [+3.429,+25.694]pp; listing delta
-3.123pp CI [-7.437,-0.294]pp. Small class counts limit scope; listing
regression is actionable. R2 news Markdown structure on 138 reference-labelled
WCXB articles: exact nonempty parity 131, ordered reference blocks 5542→5543
of 9448, heading overlap 1305→1305, tables 9→9, quotes 8→8, lists 1161→1161.
No gold images; no image fidelity conclusion.

Recommendation review correction 076f2f3+43422ed retains genuine standalone
editorial article and ambiguous generic cards, but removes explicit
recommendation-marked sibling teaser from multi-emission. Exact independent
review pending. Additional authored dev-only corpus requested independently
to test new discussion/other layouts, without exposing validation/final cases.

## Round 3: documentation/listing shape and recommendation review repair

Frozen R3 d553d3a4272cdf59c23ad1cf90dadd0deb605743: recommendation repairs
independently verified, add uniquely corroborated documentation/listing
landmarks. Development fixed authored 18/18 typed, 12/12 exact ordered;
raw article .986798, discussion .973625, docs 1.0/listing .943396.
Secondary visible Markdown metric (raw metrics retained): article .988684,
discussion .954157, docs/listing 1.0. Independent reviewer found type
ambiguity in shape-only code-bearing news and account navigation; stage
metadata now marks `kindEvidence=structural-inference` (e58f739), never
presents structural classification as an externally verified fact.

Independent R3 952 article, 8 mixed, 1249 nonarticle/unknown validation
metrics exactly unchanged from R2. First consecutive subthreshold round.
Listing regression and mixed generalization still actionable.

Independent 17-case development supplement SHA
9cd79a61900ef978b33e890259a710c803e7b59020ae873942a762e02665fdd3:
27 expected docs, five languages, separate from original frozen sets.
R3 baseline on supplement 15/17 nonempty, 18/27 matching, 9/17 ordered;
article .905180, discussion .347452, docs 1.0/listing 0, topology 4.
Further structural hypotheses are developed only against dev/supplement,
not individual validation or final cases.

R2 actual longer 3x1000 attempts/worker executor workload with full lineage,
output bytes, ordered events, metadata wire and IDs verified (30,000
attempts total): legacy vs semantic p95 single 3.442→4.213ms (+22.4%),
four-worker 7.957→9.110ms (+14.5%); peak RSS +1.4%/+0.9%.
Wall throughput and GC include digest verifier/materialization overhead,
p95 isolates runCompiledJob. Not within desired +10% latency guard.
90f2020 lazy cached legacy rank and provenance mapping, exact block-output
parity on 3826 dev pages, paired batch time -4.7%; integrated executor
measurement pending. Do not count a narrower microbenchmark as pipeline win.

## Round 4: explicit typed and conventional threaded content

Frozen R4 b828989 (9e90f8f + 3811040): direct typed Article.comment without
wrapper, explicit body/author and conventional nested or linked reply
lists. Original authored dev remains 18/18 types. Supplement 24/27
typed matches, 14/17 ordered, article raw/visible .914825, discussion
raw .869381 / visible .872923, topology 10/11, 19/20 explicitly authored
authors, all four known timestamps, reply body F1 .897. No ambiguous lead
is promoted to supplied author. Validation 952 article and 8 mixed
exactly unchanged from R2/R3; second consecutive subthreshold round.
Real threaded generalization remains the highest-value hypothesis.

Independent real development-only partial annotation set: 10 distinct
domains (7 attached, 3 standalone), 28 exact visible reply bodies, 28
explicit authors, 16 machine timestamps, 19 known parent positions incl 4
nested; 9 unknown parent positions. SHA
370ef24289c2810a2e635e0eb5ff3bed804fc94f5e98a6732d5a4d1e52450a5b.
Original source/independent primary gold inspected before candidate output,
not pseudo-labels. Attached discussion gold is partial, **not** whole-thread
F1. Evaluator matches body content first, weak overlap cannot establish
metadata identity, unknown parent/date not negative. R4 4/10 discussion
regions, 4/28 exact reply bodies, 11/28 substantially body-identified,
3/28 author, 3/16 timestamp, 5/19 known parent, 0/4 nested.
Article visible required 12/13 (legacy plain 10/13); article primary
visible Markdown F1 .834054 vs legacy plain .826924 on seven selected
pages; paired Markdown-only comparison preferred on full validation.
Discussion visible partial markers 15/29; no real whole-thread claim.
Current development evidence does not support reliable discussion adoption.

90f2020 lazy ranking/mapping independent all-field parity 8,901 dev;
actual stage parity all29 original+supplement. Actual longer workload still
p95 +15% single/+20% four under interleaved trials, RSS +3.4%/-2.0%;
timing variability, no material integrated improvement proved.
Facts-only specialization #665 ba681f4 rejected: exact facts parity on
8,820 accepted, full-vector JSON parity, analysis p95 -5.0%, selector
sample p95 -4.5%; insufficient added complexity. Isolated branch retained.
Further skip-reply-work hypothesis in development; do not count
microbenchmark-only speed as validation improvement.

One-shot final evaluation driver bfb601b successfully executed on a
strictly synthetic smoke-only two-page labelled input, all six reports
produced. Actual sealed final not accessed. Driver requires exact clean
frozen HEAD, verifies manifests/HTML/gold and compiles immutable 806f404
reference and candidate from frozen source; outputs private aggregates.

Scope-safety review follow-ups:
- 91dc5d7/81067dd/f471c97: typed Product or mixed author type is not an
  identity; typed or untyped explicit author wrappers resolve only a unique
  own name, never nested employer/foreign names. If ambiguous, abstain and
  retain body. Independent original fail-before Product/Person/untyped
  employer, two own names and foreign-without-name fixtures now pass;
  42 modules green.
- Multi-article stage 1c92f52 attaches bounded independent articleEvidence
  only where >1 editorial region; source mapping, distinct titles/bylines,
  explicit publication separate, no event-date inference. cfc95b4 augments
  strict own typed modification-date evidence without changing old extractor;
  independent review pending. Inherited root metadata retains original
  provenance and is not a child assertion.
- Evaluator review 3e1371d/004ca42: raw confidence calibration vs selective
  accuracy separated, failed feature parse counted in explicit presence
  denominator, invalid duplicate/forward reply topology cannot score exact.
  19 independent protocol/evaluation tests pass.
- 2a94e0d skip-reply-work paired actual stage before→after: 3x1000
  attempts/worker, single p95 3.823→3.886ms (+1.6%), four 9.260→8.564ms
  (-7.5%), GC bytes ~-.2%, four RSS 127.5→154.0MB (noisy). Not a
  compelling material benefit; preserve experimental evidence, prefer
  simpler original passes if reverting does not introduce regressions.
- Interim full release-unittest run failed one unchanged PDF execve timing
  fixture (`grandchild never started`, 800ms wall budget) under concurrent
  experiment load; all other modules passed. Earlier full run 107 modules
  green. Rerun exact frozen candidate on quiet host; do not change unrelated
  PDF source or consider a failed gate green.

## Round 5: real annotated reply bodies and identity scope

Frozen R5 eb80bfe (c688874 on repaired author scope): explicit scoped body
through presentation wrappers, source-owned author priority and machine
timestamp, nested/linked reply evidence. Real partial dev 10 pages:

| Measure | R4 | R5 |
|---|---:|---:|
| Discussion regions detected | 4/10 | 9/10 |
| Exact reply bodies | 4/28 | 19/28 |
| Substantially identified bodies | 11/28 | 24/28 |
| Explicit author exact | 3/28 | 24/28 |
| Machine timestamp exact | 3/16 | 15/16 |
| Known parent exact | 5/19 | 18/19 |
| Positive nested parent exact | 0/4 | 4/4 |
| Article visible required | 12/13 | 13/13 |
| Article forbidden absent | 18/18 | 18/18 |
| Discussion visible required | 15/29 | 22/29 |
| Discussion forbidden absent | 6/13 | 13/13 |

Partial body reference is sampled, not whole-thread F1; actual reply records
36 include unlabelled data, not false positives. These 10 real development
pages informed the candidate, so not independent generalization evidence.
R5 independent 952 news and 8 mixed validation **exactly unchanged** quality
from R2/R3/R4 (.841118 news, .659 article/.236 discussion mixed, 6/12 typed,
1/4 topology). Third consecutive subthreshold validation round. Significant
real-dev diagnostic gain does not imply reliable generalization.

Independent review R5 identified two substantive omissions outside explicit
body: a short strong-text correction and nested candidate marker not
actually accepted as another reply. These must be retained by final
owner-aware evidence; repair before freeze. Stage f18a908 records nullable
bodySource only if retained original source mapping is valid.
Independent modification-date repair cfc95b4 verified seven authored
fixtures, unchanged legacy metadata output, 42 modules pass.

After the independent corrected reserve was sealed, rebuilt the fixed page
model from the original development and validation manifests only, without
changing model choice or thresholds. The canonical model JSON SHA
f80c285a6263a978290c28d6353e503e881ac70d015aee52ecc695cb3470e6cc and
generated D source SHA
7521795d56aa5c02c414d070ec5db05c4455c9640de3dc169e1b6f88add19f2b
are unchanged byte-for-byte. Initial model exploration occurred before
corpus admission completed; reserve selection was independent and never
inspected candidate output. The final artifact is reproducible after sealing.

Rejected skip-pass complexity removed on R5 composition (84fc4a1 /
3fb634e), while retaining the fingerprint research probe. Full all-field
digest parity before and after removal on 8,928 dev attempts (8,889 real
fixed, 12 authored original, 17 supplement, 10 real partial). All nine
targeted modules passed. Owner-completeness repair c5c811a composed without
skip wrappers as 3564532; pending independent final review. Fix is
conservative: exact real bodies may decrease because preserving substantive
outside-body claims takes priority over optimizing a partial benchmark.

## Convergence: stop heuristic expansion

Safety and bounded listing follow-ups after R5: c5c811a / 8d41430 preserve
all meaningful final-owner text outside candidate replay bodies unless it
belongs to the exact accepted author/time field or independently evidenced
interactive action. No arbitrary metadata-header sibling omission. Source
provenance guard dfae6b3 validates nearest retained reply for body, author
and timestamp, including sibling/nested rejection. Repeated linked teaser
mask 613ae1e recovers one of two dev cap failures; explicit ArticleBody or
typed itemscope root exempted after independent review. Genuine >16 editorial
regions still meet hard cap. It does not solve every listing or pre-existing
nested teaser selection. 9fb2ca0 independently reviewed exact 42 targeted
modules passed; no unresolved material safety/correctness finding for
experimental contract. No-skip restoration independently recompiled and
all-field digest parity 8,928 dev.

Final pre-freeze quality check (runtime content 8b83ca5; test-only
9fb2ca0):
- 952 known-news validation F1 .841118 vs legacy .841269 (unchanged).
- 8 mixed validation still 6/12 typed, article .659, discussion .236,
  topology 1/4 (unchanged).
- 2201 general validation actual Markdown .672806→.674197 (+.139pp,
  domain cluster interval [-.225,+.471]pp); listing regression remains:
  listing delta -.031229 in unit fraction = -3.123pp, unchanged.
- Original authored dev 18/18 types,12/12 ordered; supplement 24/27 types,
  14/17 ordered, 10/11 topology,19/20 explicit authors.
- Real partial dev 9/10 discussions,24/28 identified,24/28 authors,15/16
  timestamps,18/19 parent,4/4 nested; strict replay exact body 3/28,
  mean partial body F1 .808974 (R4 .37295). Ambiguous attribution/header
  text is retained rather than dropped for exact-match scores. This is
  deliberate preservation, not a claim of exact body fidelity.
- Material remaining evidence gaps: independent authored mixed
  generalization, insufficient real full-thread gold, listing recall,
  ambiguous forum grouping, and latency overhead. A larger
  independently annotated contextual-region dataset and architecture
  for learned ownership may be needed; further small heuristic search
  did not generalize. Do not tune against sealed final.

R3, R4, R5 three consecutive subthreshold independent validation rounds;
pre-freeze safety/listing fixes did not move primary metric. Treat this as
the bounded experiment's convergence/architecture boundary. Candidate is
research-only unless the frozen final evidence and resource gate justify
a separate opt-in decision; default remains v1.1.0. No release authorized.

### Frozen candidate compatibility and resource evidence

Runtime 9fb2ca03ab6bf629574a5695da9346478802fb20 independently reviewed.
`dub test --compiler=ldc2 --build=release-unittest`: all 107 modules
passed (earlier unrelated PDF timing flake rerun passed). Existing release
build and separate ManifestCliHarness build pass; local CLI split/omit,
collision refusal, journal/manifest replay, real interrupted first-child
publication and explicit retry, JSONL/terminal guard and V4 inventory
pass. Legacy CLI and version goldens pass using an actual canonical
`scrubbed` executable path (first invocation used noncanonical /tmp/
renamed executable, causing expected completion-path golden failure).
Gallery closure and all eight pipeline checkers pass. No release or
deployment. 42 independent linked modules and all research Python tests
green. No actual final input accessed yet.

Exact current actual executor resource trial, same 72-page mixed ordered
cohort SHA f7c6a6230abe4aaf50d09120b856d4945f5c9747f20e04eda16451e641e8c34a,
3 interleaved trials x1,000 attempts/worker; full event/metadata/lineage
determinism verified, 30,000 total attempts. Shared host had unrelated
build load; measurements are wall-time diagnostics, not isolated hardware
microbenchmarks.

| Workers | Legacy p50 | Semantic p50 | Legacy p95 | Semantic p95 | Legacy peak RSS | Semantic peak RSS |
|---:|---:|---:|---:|---:|---:|---:|
| 1 | .476ms | .570ms | 4.004ms | 4.477ms | 104005632 B | 104660992 B |
| 4 | .936ms | 1.070ms | 9.894ms | 11.538ms | 124698624 B | 124682240 B |

p95 overhead +11.8%/+16.6%, beyond desired +10%; peak RSS roughly
unchanged. GC allocated bytes 8.309→8.415GB single and
33.724→34.131GB four (includes verification overhead). Median wall
throughput 662→630 attempts/s single and 1036→990 four (includes
verification). Native phase diagnostic 1,140 observations per mode:
legacy p50/p95 1.569/5.459ms; semantic 1.921/6.468ms; model observation
1.898/6.405ms (model never routes). Parse/feature/inference/selection/
render reported separately in private aggregate; no compulsory model.

Resource gate not met for a production recommendation. Together with
unchanged independent mixed validation, remaining listing regression and
lack of full real-thread labels, this is a negative adoption result,
not a pretext for unbounded further heuristics. Freeze exact runtime,
evaluate independently sealed final once for research evidence, and
do not change default or release.
