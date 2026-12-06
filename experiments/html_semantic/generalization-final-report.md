# Ownership generalization — exact sealed final

**Final is consumed. Do not reuse it for tuning, candidate selection, or a
second final evaluation.** The independently source-annotated development,
validation and final partitions and their limitations are described in
[generalization-corpus.md](generalization-corpus.md). This result evaluates
the nine explicit candidate generalization flags, not a default behavior
change or a proven downstream adoption profile.

## Freeze and admission evidence

| Item | Exact identifier |
|---|---|
| Runtime candidate | `b34b951037d4b382ec0486130d827344b183014a` |
| Matched full prior | `5eb24db6abfe59112c043c47b4f8d6ea3fa6ca49` |
| Legacy comparator | `9781f210c10af8adc7ce6fde159676425d81dae3` |
| Reviewed evaluator | `c2667e96caa71e4d794889f3e321d9eb1ef28491` |
| Sealed registry SHA-256 | `c7dcfb6c19523a59a685ef5c111c3a37ccee7525ad384164e76dcfea2deafe22` |
| Plan SHA-256 | `b8b3ada353b978d589f836c2df8667e49468f6c751decdc51ae80f57b2965929` |
| Freeze SHA-256 | `4b1f87f57990439219a20df3f33c73b92505c1c65e092ac8d5f9b8edec8175dd` |
| Success SHA-256 | `9ef80c91fb271dadb785cfb9b4078c981e1c21a08a4c02fb8e3c0db7b0551463` |
| Aggregate SHA-256 | `6207abefe512c7d398633586b6d1993185cbd3210e7f4cbb29974f5c7f97ecdd` |
| Canonical admission key | `a0baf574eb9b1c5efe5866829cc9cf8367e3bcbd51282745eb518dd6af0bcecd` |

The [aggregate-only evidence](evidence/generalization-final/) copies the exact
plan, freeze, SUCCESS and 1,688 aggregate rows. No raw source text, URLs,
publisher identity, or private paths are contained in these artifacts.
The canonical exclusive admission ledger contained exactly one marker for this
seal set; its stored bytes have the freeze digest above. The runner completed
successfully. It built exact native registered-stage binaries for legacy,
prior, and candidate; binary hashes and Lexbor archive hash are in the freeze.
The authored cross-channel preflight produced 651 aggregate rows. Each of nine
enabled features independently produced its expected positive native
evidence when isolated and combined; old candidate options matched exact
prior outputs on those synthetic fixtures.

The predeclared matched renderer profile preserves join controls in both
prior and candidate. Legacy remains an unmodified distinct comparator.
Thirteen modes comprise legacy, prior, candidate-old-options, nine flag
ablations and all-new combined (the primary-column ablation includes its
required document-support dependency). All exact final manifests were
source-sealed before this evaluation: 30 editorial pages (five publisher
families), eight complete forum pages (one additional family), 38 total.
Three separate final seals correspond to 22 editorial, eight statistical
editorial and eight complete discussion captures.

## Prospective evidence before final

With the exact final candidate and reviewed denominator scorer, aggregate
development SHA-256 is
`f5d5c399387b9cb55d2a6bfa1272caaed4327aec95e1ddd0f0eaf5881407a69d`;
independent validation SHA-256 is
`7fcbf2e03e290963635d34cb5145f84bf9873ab3c93a3ba40559b8cff535e27f`.
The previous scorer aggregates remain retained (development
`a8a850b1d3fc134a25548802e12ecbf3a01f21706cb68e0cb618c42d786324bd`,
validation
`a23b9789f85f8e4dff3235f5b6ca0b1f471977dcf3c9d8fcf8ec40e40cc702b5`).
Only the explicit independent corroborated-chunk denominator was added;
the native candidate and source labels did not change.

On 35 fresh development editorial pages, joined-profile F1 improved
81.018% → 86.599% (unknown-editorial only 86.076%, primary-column only
81.541%); four Persian pages 55.724% → 99.981%. Source blocks exact
497 → 626; headings 62 → 75, images 20 → 46, paragraphs 421 → 490.
One of seven known grids was restored, with all 40 anchors and spans.
Metadata exact title 25 → 30, author 17 → 19, publication day 19 → 21,
known incorrect-title count 5 → 0. All 51 development forum posts were
identified (48 exact), author 51, known parent 11, known posted 30,
body macro F1 0% → 100%. All seven development alternate payloads
were exact, all 46 independently expected residual markers recovered;
149 independently known corroborated chunks were assessable and 60
remained falsely unresolved. This is conservative unresolved evidence,
not unique claims. Prior had no alternate emission, so its residual
precision was not scored. Three additional development source controls
had no falsely unresolved chunks (3 known-corroborated). The combined
mode preserved each measured individual gain. For all 41 prospective
validation pages, every matched new mode was unchanged from prior:
35 editorial F1 96.970%, six discussion body F1 93.094%, six of
14 exact alternates, 12 of 110 residual markers, 31 of 97 assessed
known-corroborated chunks falsely unresolved (237 known in all labels),
eight exact grids/171 exact spans and no known field regression.

## Final editorial quality

All nine flag ablations, candidate-old and combined scored identically to
the matched prior on every aggregate quality slice. None of the new
features demonstrated a final quality improvement or regression. The
legacy comparator differs because it does not enable the existing ownership
and join-preservation profile; its difference is **not** attributable to
this campaign's new flags.

| 30 editorial pages | Macro precision | Macro recall | Macro F1 | Micro F1 |
|---|---:|---:|---:|---:|
| Legacy | 93.601% | 96.283% | 94.534% | 94.880% |
| Matched prior | 94.978% | 98.665% | 96.459% | 95.834% |
| Combined experimental | 94.978% | 98.665% | 96.459% | 95.834% |

All 30 editorial pages returned nonempty output. The matched combined
micro precision/recall are 92.100%/99.883%. Five-family paired macro-F1
delta is 0 percentage points, descriptive bootstrap interval [0, 0];
the small corpus and no observed delta do not establish population-level
equivalence. The aspirational 97.5% F1 and 97% precision are not met.

| Slice | Pages | Legacy F1 | Matched prior / combined P | R | F1 |
|---|---:|---:|---:|---:|---:|
| English | 21 | 96.099% | 92.826% | 99.956% | 96.099% |
| Persian | 7 | 88.277% | 100.000% | 94.410% | 96.525% |
| Chinese | 2 | 100.000% | 100.000% | 100.000% | 100.000% |
| Articles | 22 | 92.669% | 93.393% | 98.179% | 95.293% |
| Statistical releases | 8 | 99.665% | 99.336% | 100.000% | 99.665% |

No Arabic or Russian final pages were available in the source-only reserve.
They are covered by development/validation, not final. Full per-language,
size, type, and pseudonymous-family aggregate rows are retained.

## Final structure, metadata, and independent source evidence

All rows below are unchanged from matched prior in each new mode.

| Metric | Exact / independently labelled |
|---|---:|
| Editorial regions corresponding | 29 / 30 |
| Editorial blocks exact | 781 / 875 |
| Rendered headings | 77 / 78 |
| Rendered paragraphs | 623 / 716 |
| Captions | 55 / 63 |
| Image references | 78 / 78 |
| List items | 6 / 6 |
| Quotations | 1 / 1 |
| Full independently labelled native source grids | 7 / 7 |
| Exact source cell anchors | 716 / 716 |
| Exact source span anchors | 722 / 722 |

The seven positive table grids came from one publisher family, so no
independent-family confidence interval is identifiable for grid/span gains.
Legacy output had the same seven rendered grids but no source projection
section. Existing source grid capability, not new repair gain, is what
this final set validates.

| Independently known metadata | Exact |
|---|---:|
| Normalized title | 16 / 24 |
| Author | 20 / 20 |
| Canonical | 29 / 30 |
| Normalized language | 30 / 30 |
| Publisher | 0 / 7 |
| Site name | 20 / 20 |
| Publication day | 20 / 20 |
| Modification day | 16 / 16 |

Eight wrong-present known titles remain; no measured new wrong-present
values. Publisher labels came from one positive family and remained
unrecovered. Date comparison uses explicit normalized day, not exact
wire timestamp — see literal and known-field denominator counters in
aggregate rows. Six unknown titles, unknown other fields, and zero
publisher accuracy must not be conflated with hallucinated metadata.

## Final alternate and discussion failures

Prior and combined each emitted seven of 20 independently expected
alternate records, all seven exact raw bytes, normalized text and format.
The residual evidence captured seven of 129 expected source markers.
There were 347 independently known-corroborated chunks in all labels, but
none were assessable among the matched seven records; zero false-known
residual observations here are **not** residual precision evidence.
The other 13 independently expected records remain unrecovered. No invalid
ranges or unmatched emitted alternates were observed. Both alternate
generalization flags produced zero added records on final and prospective
validation. The three-family alternate payload/format/residual paired
intervals are descriptively [0, 0].

The eight independent conventional discussion pages contain 25 complete
visible posts (one unrelated family, 25 known authors and eight known
root-parent labels). **Zero** discussion posts/vertices were emitted
or identified in any mode; structured and rendered body F1 0%. No
independent final posted or modified timestamp labels exist. The newly
supported conventional protocol therefore did **not** generalize to this
unseen family despite perfect development token F1. The one-family legacy
discussion bootstrap's printed [0, 0] is mechanically degenerate, not a
generalizable confidence interval; new evidence uncertainty explicitly
marks the one-family and no-label intervals unavailable.

## Conclusion

The final data support retaining the optional changes as measured
experimental improvements on development and consumed historical cases,
while **withholding broad candidate generalization or automatic downstream
adoption claims**. Blind validation and final produce no measured positive
gain or loss in any new mode. Existing alternate protocols, final
conventional discussion recognition, publisher attribution, title
reconciliation and missing editorial paragraphs remain actionable failure
classes, but further optimization requires new independent development and
validation families or a separate architecture authorization; the final
reserve is consumed and cannot be used for those changes. No release or
deployment decision is made by this report.
