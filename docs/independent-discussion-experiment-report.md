# Independent discussion extraction — development/validation ledger

Status: candidate experiment, not a shipped default. No release or FairGazette deployment.

The prior semantic experiment's article selection and reply recovery were
coupled. This path instead keeps the supported main-content-Markdown selector,
removes only independently identified discussion roots before ranking, and
emits separate source-owned discussion children. No recognized discussion
means exact legacy Markdown, not semantic article re-selection. The original
semantic mode remains separately opt-in for comparative experiments.

## Evidence protocol

- Reference runtime: v1.1.0 (`806f4048322520c831135d17389ecf6e5aff7a8d`).
- Starting experimental draft: `dadb70fe2e1ca58f3507a985bc8d38ce1c2c7998`.
- Historical partial development audit: 10 real pages / 28 independently
  annotated selected replies. Partial gold cannot determine whole-thread
  precision/recall, and unlabelled replies are not false positives.
- Fresh whole-visible-capture dev: 5 pages / 16 replies; supplemental dev:
  6 pages / 31 replies, including three standalone forum families and three
  attached comment layouts, one Russian. Supplemental manifest SHA-256:
  `c27c1238f35a9b442ac3e59d826702ffc1199b734d92c9bb50846b88bf6f8089`.
- Blinded complete-visible-capture validation: 15 pages on 15 domains
  (5 positive regions and 38 replies; 10 form-only negatives). Manifest hash
  `f66d695fd393c2bea25f0975823ee04f95bc131e606815a6701bfd50ca063693`.
  Independent corpus worker inspected/annotated and scored validation. The
  rule worker received only aggregate metrics, never validation content.
- Fresh final discussion reserve SHA-256
  `b254fbb674705b9941d3836fc993d814508d1a71f7a00ee01dcb99d1faa2e83c`,
  8 captures / 4 domains / 3 families / 15 visible replies. No final content
  or scores consulted during rule design. Global coordinator runs it once
  after freezing the integrated candidate.
- Entire historical general validation: 2,201 pages, 952 article-labelled;
  actual visible Markdown, paired domain-clustered intervals. The earlier
  2,044-page final is historical and never tuned on.

The separate corpus worker owns complete-thread and paired evaluators.
`evaluate_partial_replies.py` is used for quick dev diagnostics; its
reply-weighted F1 does not equal the complete-capture page-macro metric.
Reports contain aggregates only; source HTML, gold, and names remain private.

## Candidate/round ledger

Blinded validation metrics are counts on the same fixed positive/negative
cohort. Body F1 values below are complete-capture structured-body page-macro
values with missing regions/replies counted as absent. "Identified" means
matched body F1 >= 0.5, not exact content.

| Round | Candidate | Hypothesis | Regions /5 | Identified /38 | Author /37 | Known machine date /3 | Parent /37 | Body F1 | False /10 |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|
| Legacy | bounded comments | no structured posts; broad comment extension | not comparable as owned regions | 0 | 0 | 0 | 0 | 0% structured | 10 |
| 1 | `025fa61` | independent legacy selection and discussion channel | 1 | 9 | 0 | 0 | 8 | 15.60% | 0 |
| 2 | `ece69ab` | fold both operands of class-token comparisons | 1 | 9 | 0 | 0 | 8 | 15.60% | 0 |
| 3 | `1347ac1` | a typed outer page shell cannot revoke a proven thread boundary | 2 | 32 | 23 | 0 | 31 | 34.92% | 0 |
| 4 | `881013a` | paired explicit username/content fields in verified reply wrapper | 2 | 32 | 23 | 0 | 31 | 34.92% | 0 |
| 5 | `8bf3654` | exclude proven interactive controls from unresolved replay body, retain prose | 2 | 32 | 23 | 0 | 31 | 34.92% | 0 |
| 6 | `af5f5d5` | repeated, ID-distinct, explicitly authored sibling post roots corroborate unmarked forums | 3 | 33 | 24 | 1 | 32 | 46.10% | 0 |
| 7 | `1789152` | marked nested list sibling of unique parent body supplies source hierarchy | 3 | 33 | 24 | 1 | 32 | 46.10% | 0 |
| 8 | `57a5400` | short or link-heavy reply owner accepted only with independent low-link body + author/type | 3 | 33 | 24 | 1 | 32 | 46.10% | 0 |
| 9 (rejected) | `c5b7893` | explicit author h-card evidence | 3 | 33 | 24 | 1 | 32 | 46.10% | 0 |
| 10 | `115b65c` | disambiguate named author display fields and composite bylines | 3 | 33 | 24 | 1 | 32 | 46.10% | 0 |
| 11 | `c667edc` | independently owned machine posting date in a separate attribution header | 3 | 33 | 24 | 1 | 32 | 46.10% | 0 |

No candidate emitted wrong known authors/dates, invalid reply topology or
article/discussion marker contamination on this cohort. At final round 11,
33 of 35 emitted posts identified, 0 exact bodies on this blind cohort.
Rendered visible discussion-region F1 43.06% (metadata and controls count as
extra text). The older plain bounded comments output had rendered-body
75.46% but 10/10 false form regions and zero structured replies. These are
different channels; the plain output must not be described as a structured
0%-quality extractor merely because it lacks records.

### Development diagnostics and acceptance reasoning

1. Round 1 establishes actual native split/metadata/MinHash seam. Historical
   partial discussion 9/10 regions and 24/28 identified, matching prior
   semantic discussion; primary visible article F1 on 7 historical mixed
   pages 82.63%, approximately the supported plain selector's 82.68%.
   Entire historical validation: visible Markdown 67.2806% → 67.5519%,
   +0.2712pp domain-clustered 95% CI [0.0195, 0.6500]; article n=952:
   83.7279% → 84.0706%, +0.3428pp CI [0, 1.2392]; forum n=18
   +5.7672pp CI [-0.8661,15.8634].
2. Round 2 fixes an asymmetric ASCII fold: the imported tree helper assumes
   its expected tag is lower-case; discussion conventions had camel-case
   strings. Historical partial 9→10/10 regions, 24→28/28 identified,
   reply-weighted body F1 80.90→93.49%, authors24→26 and dates15→16.
   Fresh validation unchanged. Kept as a reproduced correctness fix
   (non-material independent round).
3. Round 3 fixes ownership across a typed outer Blog/WebPage shell, not a
   foreign scope between reply and thread. Whole dev 3→5/5 regions,
   13→16/16 identified, 3→6 known authors, 2→5 dates, 3→6 parent,
   forbidden marker checks 6→10/10. Blind gain +19.32pp.
4. Round 4 requires local explicit sibling username/content fields within
   a known reply or direct named presentation wrapper. Author 6→16/16 in
   fresh dev, body F1 +0.81pp, no historical regression. Blind unchanged.
5. Round 5 removes proven interactive controls from an unresolved body's
   replay when outside substantive/explicit body context. Exact 0→2/16,
   body F1 +1.96pp on fresh dev, +0.89pp on historical partial; short
   correction and marked in-body reference remain. Blind unchanged.
6. Round 6 requires a repeated direct sibling collection of strongly
   identified, ID-distinct posts, with no substantive unrelated sibling.
   Compound role class matching uses delimiter/case boundaries rather
   than publisher identity. Supplement 4→6/6 regions, 15→27/31
   identified, 10/31 authors, 19/29 explicit dates. First prototype
   incorrectly interpreted a presentation wrapper as body, losing 10
   known authors; rejected and revised to distinguish the wrapper.
   Final candidate retained earlier dev evidence, blind +11.18pp.
7. Round 7 structural nested-list parent: supplement nested 0→8/8 exact,
   known overall parent 8→16/19, no invalid topology. Blind unchanged.
8. Round 8 initial shorter-body threshold alone was ineffective on
   supplement; source facts demonstrated link-heavy attribution controls
   caused whole-root rejection. Revised candidate checks independent
   low-link body, explicit author/type, and an already supported
   discussion boundary. Supplement 27→30/31 identified, exact2→5,
   authors10→13, dates19→22, parent16→18; earlier dev unchanged.
   Blind unchanged.
9. Round 9 evaluated actual Microformats h-card author evidence and
   authored tests; the apparent h-card in one real forum belonged to the
   story header, not a reply. No development or blind gain. Retain the
   prototype only on `experiment/followup-discussion-hcard-rejected`
   (`c5b78932e69fd741eaa694ebe966a984232ad90b`); not integrated.
10. Round 10 distinguishes explicit display-name anchor/strong child
    from punctuation-only badges and a named reply byline's composite
    profile/time data. The profile is unique among visible non-time links
    and corroborated by an avatar in the same local field; an aria-hidden
    avatar link must supply the same href as the visible profile. Extra
    profile/control links make the author ambiguous. Supplement exact
    authors13→30/31; no earlier regression. Blind unchanged.
11. Round 11 actual source facts demonstrated six machine dates were
    suppressed because a compound-named presentation wrapper was a
    tentative body. A named posting attribution header plus a separate
    direct sibling body supplies independent evidence. Never override
    an exact conventional or typed text field, and preserve in-body
    event dates and unrelated ambiguous header details. Supplement
    known dates22→28/29, body +0.57pp, earlier development unchanged.
    Blind unchanged.

Five consecutive substantive optimization rounds after round 6 failed the
material independent gain threshold (rounds 7–11; round 9 rejected).
Remaining known development failures are a single missing forum post,
imperfect body exactness from deliberately retained ambiguous ancillary
detail, and one missing source parent. The blind cohort still lacks two
attached regions and has no strict exact body matches. More independently
labelled diverse complete threads, source-aware fine-grained ancillary
labels and a separately reviewed ownership model are needed before further
broad rule growth. Do not tune against this validation cohort or the final
reserve. Preserve the explicit-only capability for independent review and
the new final campaign; this report does not claim readiness for default or
production use.

The fixed input APIs and original semantic mode are retained for comparisons;
changes have no effect on the released default path.

## Source research and invariants

- [Schema.org Comment](https://schema.org/Comment) describes explicit comment
  content, author and parent relations. Treat typed source evidence as
  stronger than visual formatting, not a reason to infer unmarked facts.
- [Schema.org parentItem](https://schema.org/parentItem) permits parent
  creative-work/comment connections; current implementation preserves
  supplied backward IDs and source list nesting, abstaining on conflicts.
- [Microformats h-entry](https://microformats.org/wiki/hEntry) and
  [h-feed](https://microformats.org/wiki/h-feed) are explicit structured
  author/content/publication roles, not automatic evidence that any
  feed/card is a discussion. Use source-local scope corroboration.
- No dependency or verbatim external implementation imported.

Native regression fixtures use authored content. Targeted
`ldc2 -O2 -unittest -main -preview=dip1000 -Isource -i` on
`source/effects/html_semantic_split_stage.d` plus the pinned Lexbor
static archive has passed 42 modules on every retained exact runtime
candidate through round 11. In addition, native probe runs on authored
fixtures confirmed fail-before/pass-after for every retained optimization
round 2–8 and 10–11 against its immediate predecessor binary. The initial independent-stage fixture compares
emitted primary Markdown against direct legacy output both on comment-free
and changed-comment HTML, verifies native MinHash payload equality and a
changed discussion signature, stable child IDs/parent, and separate
source-owned reply metadata. A separate performance worker independently
replayed this on the frozen initial commit.

## Reproduction: stage mode

The stage is explicit-only, requires raw HTML, and may split. Example V3:

```json
{"version":3,"stages":[{"id":"discussion","implementation":"html-discussion-split","options":{"charset":"UTF-8"},"filters":[]}]}
```

The same versioned `semantic-document:v1` section and
`semantic-document-kind` extension as the prior draft carry source-node
ordinals and reply records. New stage provenance owner is
`html-discussion-split` and output paths end
`.discussion-v1-<ordinal>-<kind>.md`. The primary is unclassified
`other` with selection `compatibility-fallback` rather than an inferred
editorial article; consumers must independently know editorial context.
Discussion/forum records are always separate. A structured-data-only
primary may have null source root. Unknown author/time remain null or
literal source evidence; no inferred timezone or date.

Compile `experiments/html_semantic/stage_probe.d` alongside the pinned
Lexbor static archive; invoke the resulting binary with
`--independent-discussion <HTML paths>` to run the actual compiled V3 job. Without the flag, prior semantic mode remains
available. Probe record text is private; only aggregate evaluator output
may leave the cache.


## Frozen quality candidate and broad validation

Runtime candidate `c667edc2d00c70a39ed6c048ba1fb93a3b2c09fc`.
Re-running the complete historical general validation cohort on this exact
runtime (actual emitted Markdown through the registered stage, actual
legacy Markdown baseline) produced:

| Cohort | n | Legacy P / R / macro F1 | Independent P / R / macro F1 | Paired F1 delta (domain-clustered 95% CI), pp |
|---|---:|---|---|---|
| All | 2201 | 77.80 / 67.08 / 67.28% | 77.88 / 67.62 / 67.69% | +0.413 [0.120, 0.802] |
| Article | 952 | 84.43 / 85.77 / 83.73% | 84.78 / 86.10 / 84.07% | +0.343 [0.000, 1.239] |
| Forum | 18 | 80.58 / 26.02 / 34.07% | 71.25 / 55.19 / 49.74% | +15.668 [2.988, 29.753] |
| Arabic | 286 | 95.86 / 94.19 / 94.51% | 95.86 / 94.19 / 94.51% | 0 [0, 0] |
| Russian | 132 | 77.35 / 83.58 / 79.27% | 79.87 / 85.93 / 81.74% | +2.472 [0.000, 7.959] |
| Documentation | 12 | 88.97 / 62.48 / 68.44% | unchanged | 0 [0, 0] |
| Listing | 17 | 64.46 / 21.25 / 26.10% | unchanged | 0 [0, 0] |

All per-language, page-type, source-corpus and input-size aggregates and
precision/recall/micro-F1 counts, with paired domain-clustered estimates,
are preserved in
[`independent_discussion_general_validation.jsonl`](../experiments/html_semantic/independent_discussion_general_validation.jsonl).
They contain no source text, URLs or per-record outputs. Note the forum
precision/recall Pareto change is on only 18 pages; the separately audited
complete-thread validation is the authority for reply metadata/ownership.

Final development (historical partial / whole dev / supplement):
10/10, 5/5 and 6/6 regions; 28/28, 16/16, 30/31 identified;
26/28, 16/16, 30/31 authors; 16/16, 5/5, 28/29 machine dates;
4/4, 2/2, 8/8 independently known nested parents; strict exact bodies
3/28, 2/16, 5/31. Blind final reserve is still sealed and untouched.
Native resource/compatibility review belongs to the separate profiling
worker and exact integrated review; no default switch or deployment.
