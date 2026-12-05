# Parallel quality loop: article and chrome workstream

Base `40a4fa33b920300efce8989cda190a469bea79b6` (prior reviewed runtime
`ddee73b14a59c09fbdea030ca51ee798b559fdb0`), existing public-reference
v1.1.0 runtime `806f4048322520c831135d17389ecf6e5aff7a8d`.
Article-only scope: legacy selector and its retained-tree authority in
`source/effects/html_main_content.d`. No metadata wire, renderer,
discussion-stage or default/API change is authorized. New final cohort is
independent and withheld; neither historical consumed final nor new final
cases were accessed for tuning.

## Research and development diagnosis

Native parser+selector remeasured on historical development 3,797 articles,
validation 952 articles. Existing comparison scripts/strict article type
filters are used. Development failure audit (aggregate-only F1 < .85) shows
642 failures: 123 empty (69 tie, 40 below threshold, 14 parser rejected),
232 recall-dominant, 287 precision-dominant. Of the recall errors, 66 selected
a lone paragraph, 11 selected an H1 and 146 selected a div. Many severe
precision failures have no gold-like visible DOM subtree; adding a broad
selector exception in their absence cannot recover unavailable evidence.
The historical development root diagnostics remain private.

Research references: [Mozilla Readability](https://github.com/mozilla/readability)
separates title and body and uses visible body evidence; its redistribution
license is Apache-2.0. No implementation was copied. The prior selector
already used conditional sibling and ancestor recovery; this loop tests
narrower retained-evidence variants, not repeated class-specific exceptions.
[WAI/ARIA authoring practices](https://www.w3.org/WAI/ARIA/apg/practices/landmark-regions/)
documents equivalence of native nav and explicit navigation landmarks; this
is structural ownership, not an inferred publisher template.

## Bounded rounds and authored proof

Each round starts independently from base and uses exact native probes.
The corpus contains 3,797/952 historical dev/validation articles; no final
admission. Four substantive attempts below use the same source/reference
inputs, existing parser byte cap, standard mode and no comments. Candidate
branches preserve negative results; a later integration commit will include
only separately accepted changes.

| Round | Runtime commit | Dev F1 | Validation F1 | Native unit gate | Decision pending fresh validation |
|---|---|---:|---:|---|---|
| Base | `40a4fa3` | 87.498883% | 85.398653% | — | benchmark |
| R1 title-only root to sole explicit coherent body | `f148bc43bd5a00d71f1704535788db81f0520adc` | 87.644934% | 85.398653% | 7 pass | single-family dev gain; provisional reject |
| R2 broad adjacent prose branches | `97d2dce` | 87.869244% | 85.398653% | existing ownership gate fails | reject |
| R2b narrow malformed span group | `ba36fc79457bc814f641ac32ce8006bfe67d756d` | 87.845924% | 85.398653% | 7 pass | single-family dev gain; provisional reject |
| R3 declared nav/ARIA navigation equivalent exclusion | `f7ee1076e96770b85e8b7721c6a35430277aee1e` | 87.498958% | 85.398653% | 7 pass | correctness candidate, not material F1 gain |
| R4 delimiter-qualified namespaced role suffix | `f5611da47edaa5ff5101648cee7cef8efac9e9c3` | 87.498883% | 85.398653% | 7 pass | provisional reject |
| R5 nested paragraph score in editorial roots | `3abbb96877b9b7d800db4cfc09005f45377ac0cb` | 87.127893% | 85.427295% | existing ownership gate fails | reject |

R1 native fail-before fixture: long headline outranks disjoint explicitly
marked body; candidate recovers all three body paragraphs and abstains from
body substitution when multiple plausible wrappers exist. 6 historical
development changed outputs, all improve, one publisher family.
The candidate needs bounded speculative materialization and stronger
independent evidence before adoption; it is not merged.

R2 native fail-before fixture: invalid but parsed legacy span containing
three long div prose branches selected one; candidate recovers all. Broad
candidate fails existing test rejecting generic class=content promotion.
Narrow R2b only accepts structurally malformed span groups with independently
coherent retained branches; 29 development outputs improve, one family,
no changed historical validation output. No generic sibling merge accepted.

R3 authored fail-before/pass-after checks both outside-root navigation and
nested navigation subtree; native nav and exact role=navigation with casing
and surrounding whitespace must be excluded both as winner and inside a
retained article. Article marker retained and navigation text absent in both
plain and Markdown actual native output. Unknown role fallback lists are
not guessed. Native nav-only prior no-content status remains unchanged.

R4 accepts a complete known body-role suffix following delimiter, not
unanchored substring or role-prefix widget. Bounded backward scan prevents
quadratic long-class processing. Positive fixture recovers namespaced body;
negative widget/related classes unchanged. Actual output parity between the
initial algorithm and bounded rewrite verified on all 4,749 articles.
No aggregate gain on historical dev or validation.

R5 tests descendant paragraph evidence for explicit article/body ranking,
not generic roots. Authored example selects unrelated outside block before
and full article after, but existing ownership guard detects outer article
recommendations supplanting a directly owned articleBody. Historical dev
F1 falls 0.371pp and two more validation docs abstain. Reject; do not weaken
the regression guard.

A further diagnosis-only candidate considered typed independent NewsArticle
body when visible selected DOM content is non-substantive. Actual strict
existing helper across 642 dev failure cases returns usable structured text
on just 6: 1 improves >0.25 F1 and 1 worsens >0.25. None has selected weak
visible output below 200 bytes. No safe trigger supported by this historical
data; do not implement or bypass editor/reader ownership. New independent
development may identify a better bounded hypothesis.

No release, main merge or deployment. No private HTML, bodies, URLs, raw
per-record diagnostics or final cases are included here.

## Fresh independent development and validation

Fresh development arrived after the first five bounded rounds:
- 18 source-anchored Arabic/Persian news articles, two publisher families.
  Manifest SHA-256 `9119c5e2c7466cc7fd42e22680c685632343e58fdb10820c0a01bd61c9baedfa`.
- 13 independently annotated government/local/statistical articles, two
  publisher families, with source-anchored editorial and structure labels.
- New independent blinded validation: 18 multilingual articles, two families,
  and four structure articles from a separate family. The corpus owner ran
  these comparisons; individual validation records were not accessed.
- Fresh final 31 new multilingual articles, withheld from this worker.

On the new 18-page multilingual and 13-page structure development sets,
R1, R2b, R3 and R4 emitted no aggregate quality difference. They are not
accepted. R3's real old nonarticle guard showed macro F1 -0.0457pp on 5,092
dev pages (4 fewer nonempty outputs), +0.0165pp on 1,249 independent
validation; no demonstrated article quality gain. It remains an isolated
narrow correctness experiment, not part of accepted transport.

### R6: serialized republish control, not generic textarea removal

Fresh Arabic/Persian dev identified six articles selecting a mutable
`textarea` with serialized republish HTML in the default value. Each
contained 21–42 independently visible matching paragraph texts; baseline
precision roughly 0.59–0.72, ordinary body text recoverable. The [HTML
Standard textarea definition](https://html.spec.whatwg.org/multipage/form-elements.html#the-textarea-element)
distinguishes control default value from ordinary document prose. It also
explicitly gives a read-only textarea file sample example; generic form
values are not safe to discard.

Initial broad rule `1fefc06960457fafd6a3024d318120df6fe157d8` yielded +7.028pp
fresh multilingual plain F1 (87.3645→94.3926%) but independently discovered
real nonarticle losses: a sole editing-control document (old F1 .9995→0),
a long forum-spoiler document (.7696→.0309), and one message form
(.3145→0). Explicit disabled/inherited fieldset repair `7c6ba70` passes
native tests but does not repair arbitrary mutable-editor loss. Both are
preserved as rejected prototype branch
`experiment/parallel-article-r6-broad-rejected`, not accepted in isolation.

Narrow proof retains only explicitly republish-purpose mutable serialized
markup where independent visible sibling paragraphs cover at least three
quarters of the collapsed default value, source-ordered and nonoverlapping.
Native readonly/disabled booleans, inherited disabled fieldsets (first
legend exception) and pre/code sample contexts veto removal. Uncorroborated
serialized HTML and ordinary mutable editors remain. No second DOM parse;
reuse existing bounded structured-text projection for proof only. Cap
16 textareas/page, 96 candidate paragraphs/control and 128KiB/control
value. Existing per-tree chrome index holds a separate confirmed republish
bit; parser and structured authority unchanged. Document-wide body/html
classes and WebPage metadata are not treated as local chrome, while
local form/hidden/foreign scope/reader markers block the paragraph proof.

The first narrow variant `61f4c30` did not trigger on real dev due document
root flags, so it was not selected. After independent root scope diagnosis,
five of six Arabic republishing-widget pages recovered exact reference
tokens (F1 1.0 each); sixth remains conservatively unchanged after exact
matching below required overlap. Provisional narrow candidate
`7bb9df943d961738ae7a71f9cbd7d78096b913ee` (later rejected in review):

| Fresh multilingual plain macro | Baseline | Narrow R6 |
|---|---:|---:|
| Precision | 84.5292% | 93.8271% |
| Recall | 92.8130% | 92.8130% |
| F1 | 87.3645% | 92.9584% |
| Nonempty | 18/18 | 18/18 |
| Micro F1 | 85.2612% | 92.6983% |

Native authored test: actual plain and Markdown fail-before (serialized
markup/attribution leaks), pass-after (two distinct editorial paragraphs
retained), body-wide theme header/footer flags plus WebPage scope do not
veto actual source proof; readonly/direct and inherited disabled,
first/second legend semantics, sole editable documents, and uncorroborated
republish values stay intact. Exact seven native modules pass.

Fresh blinded actual Markdown validation of narrowed R6: all 22 outputs
byte-identical, no abstention or quality regression. Multilingual18
precision99.7579%, recall95.1045%, F1 95.6282%; structure4 precision92.9282%,
recall71.2917%, F1 75.9397%; paired delta [0,0] on both. This independent
neutral guard is not proof that the same republish failure generalizes
across publishers. Historical actual visible Markdown reports also had
zero aggregate delta across 3,797/952 article and 5,092/1,249 nonarticle
dev/validation pages. Fresh 18-page actual Markdown F1
87.0790→92.6730% (+5.594pp), precision83.914→93.212%, recall92.833%
unchanged, domain-cluster interval [0,+16.782pp] (two families).

**Independent review rejected the provisional narrow proof**: native
aside siblings and hidden descendants could be counted as visible duplicate
witnesses, and 75% overlap could discard an unmatched substantive correction.
The separate verifier reproduced actual authored loss. Strict replacement
`bd099d93248582c920db6e7a42084c3a051650cd` requires complete serialized text
corroboration by source-ordered same-owner visible paragraphs, exact
nonwhitespace projection preserving all source characters, no native
aside/footer/header witnesses or hidden/negative/foreign descendants,
and no opaque script/style/template. All seven native modules passed
including exact copy, unmatched correction and hidden/aside counterexamples.
Fresh 18-page F1 returns exactly to base (87.3645%); no justified gain. All
six real republish values contain an unmatched nonempty final paragraph
(two linked references), and opaque scripts. Those cannot be assumed
noneditorial merely because they look like attribution. Reject ALL R6
runtime changes. Future architecture must preserve republish-only metadata/
attribution/controls with independent provenance rather than discarding
or merging unmatched unique text into editorial content. This preserves
the evidence and explains the inability to accept the attractive but
unsafe 5.59pp dev gain.

### R7: orthographically significant join controls, opt-in only

The 12 Persian dev articles already select the correct body container,
but their orthographic spelling is altered by dropping U+200C/ZWNJ
and U+200D/ZWJ with generic Unicode Cf. [Unicode Standard 17 chapter 9](https://www.unicode.org/versions/Unicode17.0.0/core-spec/chapter-9/)
and [W3C Arabic/Persian Layout Requirements](https://www.w3.org/TR/alreq/)
identify these controls as needed for language spelling/joining.
This is a content-fidelity defect, not an alternative root ranking
hypothesis. The plain extractor retains the established 3-argument
API/default and adds a deliberate 4-argument preserveJoinControls option.
Opt-in preserves only these two controls, not bidi overrides, zero width
space or generic invisible formatting; DOM and JSON-LD fallback/companion
use the same output policy. Invisible join-only output cannot qualify,
and structured fallback floors exclude join-control bytes. Independent
renderer lane owns the corresponding Markdown opt-in option/seam.

Exact initial join experiment `d04d85eb10ab24056afd9d3408c45beeeaee36be`
(applied atop broad textarea prototype for measurement only) gave 12
Persian plain macro F1 91.5889→100%, precision94.157→100%, recall89.229→100%.
Default plain output parity exact across 4,749 historical articles. The
provisional combined experiment `fd172fdd8c6e7b679257f2f8407a958c60bfa489`
included narrowed R6 and is rejected as a combined transport. Only the
join-control option is independently retained on original base:
`988a9edf0b90b2bacdc8d2d65d30732b52d3fb52`,
branch `experiment/parallel-article-join-only`. Measure same-option actual
Markdown after coordinated integration; never compare default against
opt-in as if root ranking alone had improved.

### Remaining architecture boundary

Fresh structural development statistical pages include explicit editorial
sections whose class token contains "comment". Existing generic comment
filter drops such headings/paragraphs/tables; one page chooses an inner
section and loses the others. In these cases no explicit editorial DOM
ownership marker disambiguates these headings from actual attached reader
commentary. A rule based solely on the observed family-specific class
prefix would weaken editor/reader isolation; do not accept it. Further
recovery requires independent source-labelled block ownership evidence
across materially different publishers and a bounded richer block
selection architecture (multi-region editorial grouping with strict
forum/source fencing). Table renderer alone cannot restore nodes discarded
by selection. This is the recorded high-value architecture follow-up,
not permission to inspect consumed holdouts or tune final errors.

All prior five independent bounded rounds and R6 broad/narrow/strict failed
variants remain exact branches. Only opt-in language fidelity remains a
candidate requiring independent exact review and combined native/MinHash/
CLI/holdout gates by the coordinator. No general article selector ranking
change earns adoption. No release, main merge, or deployment.

### Exact join-only transport evidence

Runtime `988a9edf0b90b2bacdc8d2d65d30732b52d3fb52`, not any R6 chain.
Native seven modules PASS. Actual established default plain output replay
identical on all 3,797 historical dev and 952 historical validation
articles (zero changed text/status, no new abstentions). Fresh 18-page
Arabic/Persian native plain default vs explicitly enabled join preservation:

| Metric | Default | Opt-in |
|---|---:|---:|
| Macro precision | 84.5292% | 88.4245% |
| Macro recall | 92.8130% | 99.9939% |
| Macro F1 | 87.3645% | 92.9719% |
| Micro F1 | 85.2612% | 89.9204% |
| Persian12 macro F1 | 91.5889% | 100.0% |
| Persian12 micro F1 | 91.1879% | 100.0% |
| Nonempty | 18 | 18 |

The Arabic republish defect remains deliberately unresolved rather than
silently losing unmatched source content. The Persian source control
preservation improvement alone accounts for the full opt-in gain.
No historical/fresh final case accessed. Raw source and per-case data remain
private. Coordinator owns exact post-integration Markdown option replay,
schema/CLI wiring, resource tests and one-shot final validation.
