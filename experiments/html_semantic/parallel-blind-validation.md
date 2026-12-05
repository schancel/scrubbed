# Independent blind validation: parallel quality lane experiments

All scores below use existing approved historical validation or genuinely new
source-backed validation; none uses final cases. Only aggregate values and
candidate identities were sent to extraction workers. Same private manifests
and scoring contracts were used within each comparison; source-only metadata
identity supplemental labels are scored separately, not counted as new pages.

## Discussion

Fresh baseline 13 complete forum captures / 43 post owners / three publisher
families. Historical blind baseline 15 mixed captures / 38 visible posts (five
positive discussion targets, ten form-only negatives). Both use the actual
registered independent discussion stage from #669 as reference.

| Candidate | Fresh region correspond /13 | Identified /43 | Exact bodies /43 | Body macro F1 | Known author/time exact | Known root-parent exact |
|---|---:|---:|---:|---:|---:|---:|
| Prior | 4 | 10 | 0 | 17.3844% | 10 / 10 | 0 |
| R1 `7b39cd0` | 4 | 10 | 0 | 17.3844% | 10 / 10 | 0 |
| R2 `a69a071` | 4 | 10 | 0 | 17.3844% | 10 / 10 | 0 |
| R3 `536ccb4` | 4 | 14 | 0 | 30.2561% | 14 / 14 | 4 |
| R4 `2d4fa52` | 9 | 25 | 0 | 68.4844% | 25 / 25 | 9 |
| R5 `386d4fe` | 9 | 25 | 18 | 69.0295% | 25 / 25 | 9 |
| R6 `2549c2d` | 9 | 25 | 18 | 69.0295% | 25 / 25 | 9 |
| R6c `3a68dc1` | 9 | 25 | 18 | 69.0295% | 25 / 25 | 9 |
| R7 `807e24a` | 9 | 25 | 18 | 69.0295% | 25 / 25 | 9 |
| R7c `fb361fc` | 9 | 25 | 18 | 69.0295% | 25 / 25 | 9 |

Fresh R5 onward emitted exactly 25 structured posts, all identified at the
predeclared body correspondence threshold, 18 strict exact body matches.
No known incorrect-present author or posting date, invalid actual topology,
false region or observed contamination in the measured cohorts. No fresh
negative-capture denominator here (all 13 are positive standalone forums).
Fresh paired domain-cluster interval vs prior on structured body macro F1
R3 +12.8717pp [0,+41.833], R4 +51.1000pp [0,+99.3936], R5–R7c +51.6451pp
[0,+100]. Small three-family interval includes zero; do not overstate broad
generalization. Exact strict body improvements are substantial observed
capability gains. R6/R7 guard candidates retained development-only benefit
and exact validation aggregate parity.

Historical all R1–R7c: 3/5 region correspondence, 33/38 identified (35
emitted), strict exact 0, author24/37, posting date1/3, topology32/37,
body macro F1 46.4371% vs prior46.1027%; delta +0.3343pp, cluster interval
[0,+1.0030]pp. Zero false form-only discussions (10 negatives), observed
visible cross-region markers or incorrect-known author/date. No validation
record identities were revealed for hypothesis selection.

## Article and structure

Actual visible Markdown source-backed new multilingual validation 18/2
families: prior macro P99.7579%, R95.1045%, F1 95.6282%, all nonempty.
Fresh structural editorial validation 4/1 family: P92.9282%, R71.2917%,
F1 75.9397%, all nonempty. R3, R6 provisional, and exact narrowed R6-final
`7bb9df9` were byte-identical to prior on both cohorts, paired delta and CI
[0,0]. This does not negate a synthetic/development fix, but no fresh blind
article gain is demonstrated by those candidates.

Selected renderer/table structure candidate `3093009`, default and opt-in
headerless/span/join-control flags, exact aggregate parity on new structure
and multilingual validation. New structure table correspondence1/4,
nonempty source-anchor correspondence79/374, exact anchor0, shape/grid0,
headings54/75,list items16/44,captions1/4,4 nonempty. Note independent
raw physical anchor count379 includes five empty anchors excluded by
structural evaluator. Multilingual structure validation paragraphs279/293,
headings13/25,list39/53,captions36,18 nonempty; all options unchanged. The
source selector may not retain most source-owned tables, so renderer-only
option gains are bounded by actual stage ownership. Do not describe a
whole-tree rendering diagnostic as actual selected-stage extraction. Fresh
existing multilingual validation is Russian and English, not Persian.

## Metadata

Exact metadata candidates R2–R4 unchanged on the new dev/validation labels.
Fresh multilingual validation18: title15/18, author15/15, canonical18/18,
site-name18/18, publication/modified Gregorian day15/15 each; date labels
include exact timestamp text, so legacy literal date equality0/15 each
(the native stage emits day). Fresh structural validation4: title0/4,
canonical0/4 prior, declared language4/4 direct probe. R6 source-record URL
context improves relative canonical literal exact 0/4→4/4, multilingual
canonical18/18 unchanged. No site-name substitution for publisher.

Independent source-only unique typed Article publisher entity labels reused
same dev/val captures, not added to final. R7 publisher exact multilingual
validation 0→18/18, multilingual dev0→12/12; structural validation0/4 both
(absent, not wrong-present). Declared language direct extraction 22/22 val
and31/31 dev; no case-insensitive equivalent language marked incorrect.
No known wrong-present publisher. R9 exact aggregate parity R7 on all four
fresh identity manifests and language/type groups; no new validated gain.

Strict literal compares exact source label bytes as Unicode strings;
semantic normalization (whitespace/NFC and BCP47 case-insensitivity only
where appropriate) is a separate metric. Gregorian day comparison validates
calendar and clock/offset shape, does not guess unknown calendars or missing
roles. A non-comparable gold is excluded rather than interpreted as wrong
metadata. The contextual direct probe is separate from actual integrated V3
metadata-only stage with explicit source-url and identity options; combined
validation will score the actual registered stage.

## Remaining validation

Exact combined V3 plan is to be independently reviewed and replayed on the
fresh blind set before any coordinator-authorized final admission. The
sealed final remains untouched. All validation output is aggregate-only;
private labelled bodies, raw source and individual predictions are not in
this repository.

### Independent follow-up after repaired candidates

- Discussion R8 (`42a41a4`): both private validation collections were unchanged from
  R5–R7c, including 25/43 identified and 18/43 exact bodies on the fresh
  standalone cohort, macro F1 69.0295%, 9/13 matching regions; historical
  mixed F1 46.4371%. No additional wrong-known authors or timestamps.
- Metadata repaired final2 direct probe repeated all four identity-annotated
  dev/validation sets: same independently measured canonical 0→4/4
  structural validation and explicit publisher 0→18/18 multilingual
  validation (0→12/12 multilingual dev). No other field changes.

Separate Persian validation supplement, sealed before scoring (8 articles,
one distinct publisher family; manifest SHA-256
`e1eaab0d60f9fc89591060fcc27b3f506eafd6be07db0bff9b46f9b57b03f1c3`):
source-owned gold contains 1,799 literal U+200C join controls and 311
paragraphs. Native selected structural options, compared to both prior
and selected defaults, change exact paragraph matches 0→7/311 and
paragraph F1 0→4.389%; all other evaluated structural counts unchanged.
Actual native article join-only plain lexical comparison:

| Mode | Macro precision | Macro recall | Macro F1 |
| --- | ---: | ---: | ---: |
| Default | 88.414% | 6.424% | 11.846% |
| Preserve join controls | 100.000% | 8.173% | 14.918% |

Every Persian output changed; the original 4 structural and 18
multilingual validation outputs remained byte-identical in this same
plain comparison. This demonstrates fidelity for retained text, not
whole-article recovery: native extraction emitted only one paragraph per
page in this Persian collection, a substantial unresolved selection
failure. One family cannot establish cross-publisher uncertainty. The
table in this corpus lacks span-aware alignment gold and is not scored.
No final source or final result was opened for these comparisons.

### Exact combined eight-mode validation

Prospective integration `da238f449150a4e51cddb8a9651db7e4b961f421`
(pre-final): plan SHA-256
`342c48f36071510feb6c05b97fa88b783b43ab07e3a46f70f73140cc27952ac1`;
aggregate SHA-256
`aff2b6249939fd240e0bb7a6c4e211daaf2dfe5d1a198665cdcdaec421a2b1f5`.
All eight native builds and authored fixtures passed before validation. Four
sealed cohorts, 43 pages / 7 publisher families, including Persian
supplement. No final data was used.

| Mode | 30 editorial macro P | R | F1 | 43 expected replies identified | Exact reply bodies | 13 thread macro F1 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Legacy | 95.822% | 68.281% | 70.661% | 0 | 0 | 0% |
| Prior | 95.822% | 68.281% | 70.661% | 10 | 0 | 17.384% |
| Article only | 95.822% | 68.281% | 70.661% | 10 | 0 | 17.384% |
| Discussion only | 95.822% | 68.281% | 70.661% | 25 | 18 | 69.030% |
| Metadata only | 95.822% | 68.281% | 70.661% | 10 | 0 | 17.384% |
| Structure only (editorial opt-in) | 98.912% | 68.748% | 71.480% | 10 | 0 | 17.384% |
| Combined default | 95.822% | 68.281% | 70.661% | 25 | 18 | 69.030% |
| Combined opt-in | 98.912% | 68.748% | 71.480% | 25 | 18 | 69.030% |

Combined structural options were forwarded into the actual integrated split
route, which achieved the same +0.819 pp editorial F1; standalone structure
ablation only opts into its editorial renderer and its split output remains
baseline. Native editorial success 30/30, no extra editorial documents.
Discussion matching regions 4→9/13, no invalid threads or wrong-known author
and timestamp values. Cluster intervals are wide: editorial improvement
+0.819 pp [0,+2.633] (4 families), discussion +51.645 pp [0,+100]
(3 families). This is coverage-specific evidence, not a representative
population quality estimate.

| Metadata field (source-evidenced) | Prior/default exact | Combined or metadata-only opt-in |
| --- | ---: | ---: |
| Canonical | 26/30 | 30/30 |
| Publisher | 0/22 | 18/22 |
| Declared language | 0/22 | 22/22 |
| Author literal | 15/23 | 15/23 |
| Title literal | 23/30 | 23/30 |
| Publication and modification day (each) | 15/15 | 15/15 |

The other 8 known authors and 7 known titles remain wrong-present in both
prior and combined; no new wrong-present. Structure paragraphs 279→286/604
with opt-in, all other structural totals unchanged (1/4 tables corresponding,
0/374 exact anchors, 67/134 headings, 55 list items, 37 captions). No material
negative aggregate movement observed, but weak baseline editorial retention
in Persian, table selection and association remain distinct limitations.
