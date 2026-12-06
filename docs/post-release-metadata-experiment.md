# Post-v1.2.0 metadata reconciliation experiment

Baseline `6ee56064ec72394d6288608ffb031edc62208dee` (released profile). Candidate is a separate opt-in `reconcile-owned-metadata=true`, requiring `reconcile-source-evidence=true`; default and previous opt-in outputs are byte-identical in matched evaluations. Source identity and annotation remain independent. No inference of missing author/publisher/date. All probes use the actual native metadata stage, not a Python approximation. Private source records and URLs are not published.

## Experiment ledger

| Round | Exact implementation | Hypothesis | Decision |
|---|---|---|---|
| R1 | `36f7238` | Resolve typed Article author/publisher @id links among complete direct-head JSON-LD | Reject: 46 prior publisher values became missing on broader development corpus; global ambiguity was too aggressive. |
| R2 | `1d22efa` | Resolve cross-head actor only when local Article role cannot resolve; keep existing local provenance | Retain: restores all 46; 74 Arabic development additions, later source-literal audit verifies all. |
| R3 | `9281ac4` | Preserve a unique complete strongest direct-head author tier when weaker candidates overflow bounded collector | Retain: 3 fresh known authors recovered; fourth recovered on subsequent independent development supplement. No known loss. |
| R4 | `593110f` | Explicit qualified direct-head DCMI title-role-independent publisher, issued/modified, language fallbacks; never generic date, creator, or empty publisher | Retain subject to independent validation: source-only audit confirms 4/4 previous civic development publishers recovered, seven fresh empty values remain empty. |

## Matched results

53 fresh development pages (19 EN +16 AR/ZH +18 EN in newly acquired families): title 53/53→53/53, canonical 53/53→53/53, normalized language 53/53→53/53, author 24/28→28/28, publisher 7/7→7/7, site 41/41→41/41, publication calendar-day 28/28→28/28, modification calendar-day 21/21→21/21. Date literals differ by normalized formatting; not reported as exact string wins. No wrong-present among known fresh metadata. Default and previous profile parity 53/53.

Historical development 3914 and non-final historical validation 1024 are pinned prior campaign manifests. R4 has 76 additional unscored publisher outputs in broad development, no removed publisher outputs, known-field metrics unchanged. These additions alone are not quality outcomes. Separate conservative source-literal diagnostic labels derived from direct source declarations before comparing native outputs confirm 0→74/74 cross-head Arabic development publisher references, 0→4/4 direct civic publisher labels, and 7/7 explicit empty fresh publisher labels remain empty. These source-self-consistency audits are not independent blind ground truth.

## Scope and limitations

Retained evidence is explicit typed source metadata. Missing publisher is not inferred from site name/domain, and generic page timestamps are not publication dates. Arbitrary linked JSON-LD graphs, external contexts, and body scripts are out of scope. No new title/author heuristics without evidence. The corpus custodian alone owns new validation/final inputs. Family-level bootstrap and exact per-field gains/losses accompany aggregate outputs. Production profile is unchanged unless explicitly enabled by the integration coordinator. No release recommendation follows solely from development improvement.

## R5 explicit Article headline

`87089d6404871a9171aa70303797f8f72b6f1b46` adds the source-owned microdata headline only if a unique visible primary H1 belongs to a unique typed primary Article and its explicitly scoped headline declaration agrees. Identity if given must resolve to the trusted source/canonical document; related/hidden/foreign ownership and conflicting values prevent replacement. A prior selected document/OG title must contain the complete headline rather than just approximate similarity. Both candidate title and disagreement remain observable in provenance.

| Population | Known title | Literal exact before → after | Normalized exact before → after | Incorrect present before → after |
|---|---:|---:|---:|---:|
| Historical development | 3887 | 2161→2296 (+135, +3.47 pp) | 2166→2301 | 1645→1510 |
| Historical non-final validation | 974 | 430→440 (+10, +1.03 pp) | 439→449 | 498→488 |
| Fresh development | 53 | 53→53 | 53→53 | 0→0 |

Historical development gains by language: 56 Russian, 78 Somali, 1 Swahili. Historical validation gains: 10 Russian. All known gains have zero paired losses. One additional historical development title changed without an exact-match gain; do not count it as a correctness improvement. Unsupported or ambiguous fields remain unavailable. Historical validation is an older independent cohort, not newly acquired blind validation. No new final input accessed. The source role diagnostic and new fresh validation are separate from these results.

Actual native probe SHA-256: baseline `6d09dfa357265be8449ab34bebc711540f9fe6b1eaeee834b0a2d03c172f3ae3`; R4 `77061fd8cc94c9e7ea2b0602c0fa9539af9336c37476e31ca1d20ec01e044c33`; R5 `6a0da1022286660e9e19635cb25e0af1f19ab1f7333c881a24aba15f749ccc01`. Native targeted 30 modules passed; Python evaluator/audit suite 19 tests passed. All aggregate group outputs are retained under `experiments/html_semantic/evidence/post-metadata-*`.

Exploratory native process wall-time measurement (53 fresh development pages per process; 11 measured rotated repetitions after warmup; includes startup, file I/O, parsing, annotation, and output serialization; other campaign workers active): released median 314 ms/53 (169 docs/s), candidate disabled 255 ms/53 (208 docs/s), candidate enabled 350 ms/53 (151 docs/s). Nearest-rank p95 772/503/463 ms respectively. These noisy process-level results suggest +11.5% enabled median cost relative to released and are not an isolated throughput or memory gate; coordinator must use its separate integrated resource benchmark before any release. No performance claim based on the anomalously faster disabled timing.

Fresh independent corpus custodian replay on exact R5 binary: 18 pages from two anonymized families, title literal/normalized 18/18 unchanged; language literal/normalized 9/9 unchanged; all emitted; zero wrong-present, no gain/loss; default and previous-profile parity 18/18; title family bootstrap interval [0, 0]. Remaining fields have no known denominator in this first sparse validation cohort and are not scored. Custodian did not access fresh final.

## Independent R6 authority repair and replay

Independent reviewer compiled exact R5 from archive and found three explicit mixed-role H1 cases: author, publisher, and publication-time attributes on H1 could incorrectly be used as a title witness when separate headline metadata repeated the text. R6 `4d9916bfbc3e6c5308ce0635077b51f37310fc5c` adds uniform role compatibility to H1 itself; all three fail-before/pass-after regression fixtures preserve the original decorated title. A legitimate bare H1 and separate matching explicit headline declaration still works. Independent review rebuilt exact R6 and replayed actual registered V3 stage across all prior positive and adversarial overflow, cross-head JSON-LD, DCMI and owned headline fixtures: PASS, no new material findings. Native 30 modules passed. Probe SHA-256 `04fd9e7f50f1cb0013549f9982c4449fae97bc5e838222c8adf9a3f9e3b1282f`.

Expanded independent fresh validation R6 (25 editorial pages, 3 families): title25/25, language16/16, author6/6, canonical7/7, site7/7, publisher7/7 exact both; published and modified calendar day7/7 both, literal datetime0/7 both. Wrong-present 0. Emitted25, default and previous profile parity25/25, no paired exact gain/loss; title/language family interval [0,0], other known labels restricted to one family for which no interval is reported. This validation does not independently demonstrate a new gain because released extraction was already correct; historical validation provides title gains and fresh development provides author evidence. No final accessed.

Re-running the actual native R6 stage on all approved fresh development53, prior development3914, and prior non-final validation1024 yields byte-identical aggregate JSONL versus R5 across every group and mode. The existing R5 evidence files thus also represent the exact R6 aggregate results; no need to duplicate them. Independent blind25 also passes. Candidate is handoff-ready for coordinator's feature-option wiring and integrated resource gates, not a release or final holdout admission. Further changes require new labeled evidence (e.g. missing dates with explicit date roles or publisher names with scoped identity), not merely a looser title/actor fallback. Round R6 is corrective review, not an optimization round for global convergence.
