# Parallel structure and multilingual renderer experiment

Scope: independent structure lane of [#670](https://github.com/schancel/scrubbed/issues/670).
No production merge, release, FairGazette deployment, or final reserve access.
Evidence base: prior reviewed draft tip `40a4fa33b920300efce8989cda190a469bea79b6`.
Selected runtime source is `3093009462c37c43453e6481a06c28cea4b813e7`
(the subsequent `a6d860b` changes only comments). The standalone branch
`experiment/parallel-structure-selected` retains S1, S2 and S5; S3/S4/S6 were
not adopted. No candidate modifies the article selector or discussion extractor.

## Hypotheses and dispositions

| Round | Exact experimental commit | Result | Disposition |
|---|---|---|---|
| S1 | `13e3d4fde3eca9920c1c99ac061770c97622993e` | Opt-in rectangular source-cell anchor projection for colspan/rowspan; real dev +1 exact grid/+1 exact cell vs previously existing headerless option; fresh blind val selector-limited and unchanged | Retain opt-in capability, not default/general quality claim |
| S2 | `9435ce382ab5f0b7f8db5f3b51723fbaa92821c4` | Real GFM code/target pipes had split cells and silently discarded following columns. Authored fail-before/pass-after and independent historical val +12 exact cell anchors, +2 corresponding tables and +2 exact grids with default options | Retain narrow correctness fix |
| S3 | `4eefb93731e6cd6938df55e0d27f730686b49fff` | One HTML heading split by BR was two Markdown blocks; authored repair, historical dev +38 exact heading labels, validation −1/3,040, fresh unchanged | Reject: no independent gain; preserve prototype |
| S4 | `a7cf31792dd5b9b4588d4bbbb65e8ebab38ffc42` | A sole anchor-wrapped heading emitted invalid multiline link instead of heading; authored repair, historical dev +16 exact headings, validation and fresh unchanged | Reject: no independent gain |
| S5 | `ad38832c003f469d819763e15150e2ae91b33c97` (selected cherry-pick `f38d329`) | Preserve explicit U+200C/U+200D only in visible DOM text/code/alt; fresh Persian/Arabic dev 60→152 exact paragraphs of 351 known; blind non-Persian validation unchanged | Retain opt-in and disclose independent coverage limitations |
| S6 | `1a66406681d5f0e4ad06e9776cee1fa31361ba77` | DL term/definition source boundaries glued words; authored repair but historical dev −1 exact paragraph with +34 output paragraphs; val exact unchanged, +7 output and tiny lower F1 | Reject: no material independent gain |
| S7 | `693c26683ddf543490efe79dc7f6bf9a4658e6ea` | Semantic flow section/address direct text can glue adjacent blocks; authored real whole-stage fix. Historical actual selected Markdown dev and validation structural aggregates identical across every metric, no improvement | Reject: no material independent gain |

Rejected experiments preserved together at `experiment/parallel-structure-extended-report`
(`0d555518b2e3cc4ee3d298045eaed6a7b1a9b055`), plus exact intermediate commits.
Existing project table behavior remains explicit and opt-in, and no candidate
was selected using consumed historical final-case data.

## Source research and scope

- [WHATWG HTML table formation model](https://html.spec.whatwg.org/multipage/tables.html#forming-a-table):
  source cells occupy explicit rectangular slots; rowspan zero is group-relative.
  Adopted only the relevant placement behavior; clipped spans to actual rows,
  not invented missing rows. Malformed overlaps or over-cap grids fall back
  to legacy linear projection without deleting real cells.
- [GitHub Flavored Markdown table extension](https://github.github.com/gfm/#tables-extension-):
  one syntactic header; no merged/nested cells. Source anchor positions and
  dimensions can be recovered, but span attributes and nested-table
  semantics cannot be represented directly. Continuation slots are blank
  rather than repeating data. Headerless synthesis was already opt-in before
  this work and remains separate.
- [cmark-gfm table scanner](https://github.com/github/cmark-gfm/blob/master/extensions/ext_scanners.re)
  and [table implementation](https://github.com/github/cmark-gfm/blob/master/extensions/table.c):
  table parsing precedes inline parsing, requiring a table-layer escape for
  code and link-target pipes. No external implementation code copied.
- [W3C Arabic and Persian Layout Requirements](https://www.w3.org/TR/alreq/#joining_control)
  and [Unicode 17, chapter 9](https://www.unicode.org/versions/Unicode17.0.0/core-spec/chapter-9/):
  joining controls are meaningful in Persian/Arabic orthography; stripping
  every Cf character is not text-faithful. Explicit option keeps only U+200C
  and U+200D. Bidi controls, NUL, other Cf and unsafe link/image targets remain
  blocked. No external runtime dependency; the evaluation parser dependencies
  stay offline-only.

No default use of span projection, headerless syntax, or joining-control
preservation is authorized. The latter changes article bytes when explicitly
enabled, so persisted consumers must version their extraction configuration.
Current standalone renderer only restores joining controls in selected DOM
content; structured-data fallback normalized upstream cannot reconstruct them.
The article lane's optional plain extraction overload and independent
structured-fallback overload provide a later integration seam, not an
unverified runtime claim.

## Native evaluation and independent structural alignment

`experiments/html_main_content/structure_probe.d` invokes actual configured V3
`html-main-content-markdown` or (diagnostic only) `html-markdown` whole-tree.
Both ordinary stages support boolean `gfm-table-spans`,
`gfm-headerless-tables`, and `preserve-join-controls`, all default false.

`evaluate_structural_alignment.py` parses actual emitted Markdown as
CommonMark+GFM. It matches tables by noncrossing, content-evidenced
correspondence (at least half the nonempty anchors on both sides agree);
matches coordinate and text per cell, exact shape and complete anchor grid.
It cannot claim full original span-attribute reconstruction. Empty source
anchors are excluded from exact text-anchor count; e.g. raw validation
grid cells379 become374 nonempty anchors. Synthetic blank header is omitted
from source row indexing only where the independently labelled first row is
headerless. Headings are level+visible-text exact, list/quote/paragraph
labels use ordered one-to-one content matching, images exact source target,
and captions literal paragraph recall only (not inferred semantic caption
or association). Unknown labels are not invented. Missing or additional
unlabelled structure limits interpretation of supplied-gold F1. Link targets
and Markdown syntax are never counted as visible words. Domain-bootstrap
intervals use 2,000 paired resamples; small-family cohorts are descriptive.

Historical WCXB supplied Markdown is a **projection reference**, not original
HTML span truth. The structural manifest owner supplied new DOM source
anchors, separately held validation, and explicit multilingual source roles.
This worker accesses dev only, requests blind validation aggregate replay,
and never reads final case-level data. See separate corpus protocol for
rights, source retention/deletion, and final seals. This worker did not add
private third-party HTML/reference text to Git.

### Historical exact selected structural replay (selected stage)

| Cohort | Mode | Output tables | Corresponding tables | Exact grids | Exact cell anchors | Anchor F1 |
|---|---|---:|---:|---:|---:|---:|
| Dev, 944 pages / 204 supplied tables | Baseline default | 123 | 92 | 78 | 3,758/8,028 | 56.866% |
| Dev | Selected default | 123 | 92 | 78 | 3,758/8,028 | 56.866% |
| Dev | Prior headerless opt-in alone | 236 | 126 | 79 | 3,821/8,028 | 49.348% |
| Dev | Selected all opt-ins | 236 | 126 | 79 | 3,821/8,028 | 49.348% |
| Independent val, 259 pages / 44 tables | Baseline default | 39 | 11 | 10 | 205/1,394 | 15.035% |
| Val | Selected default | 41 | 13 | 12 | **217/1,394** | **15.845%** |
| Val | Prior headerless opt-in alone | 78 | 30 | 10 | 233/1,394 | 12.859% |
| Val | Selected all opt-ins | 78 | 32 | 12 | 245/1,394 | 13.476% |

Selected-default val anchor F1 +0.810pp, paired domain-cluster CI
[0,+3.075]pp includes zero. Headerless syntax increases available table
correspondence but also emits more grids than the supplied Markdown gold
references; its precision tradeoff is not suppressed. The incremental pipe
fix also increases independent validation opt-in anchor F1 by +0.618pp
vs the same prior headerless option. Do not recommend blanket headerless
option default adoption based on these figures.

### Fresh DOM structural evidence

| Cohort | Mode | Corresponding tables | Exact grids | Exact nonempty anchors |
|---|---|---:|---:|---:|
| 13 dev pages / 3 domains / 2 families | Default baseline and selected default | 1/5 | 1/5 | 42/176 |
| Dev | Prior headerless only | 4/5 | 3/5 | 139/176 |
| Dev | Selected all opts | 4/5 | 4/5 | 140/176 |
| 4 separate blind val pages / 1 domain | All modes identical | 1/4 | 0/4 | 0/374 |

Selected stage still loses editorial structure upstream: on dev it recovered
25/47 heading labels, 15/42 list items, 0/6 image references, 0/1 captions.
Whole-tree diagnostic with S4/all table opts yielded 46/47 headings, 42/42
list items, 6/6 image references, 1/1 captions and all 5/5 table grids /
176/176 nonempty anchors — but also emitted 26 tables (3,202 cells) and 112
images, including unrelated chrome. This is an availability diagnostic,
**not a suggestion to run whole-tree as editorial content**.
Article selection owner received this evidence, and combined replay must
test the actual accepted article+renderer candidate. Remaining broad
structure loss is architectural/selection dependent, not fixable by
inventing fields in the renderer.

### Multilingual explicit-source evidence

Fresh 18 Arabic/Persian dev pages (2 domains/families) contain 439 explicit
Persian ZWNJ occurrences in labelled paragraphs. All stages produce 171
paragraphs, but exact known source paragraph matches jump **60/351→152/351**
when `preserve-join-controls` is enabled; default matches remain unchanged,
images 5/5 unchanged. Exact-paragraph F1 22.99→58.24%; two-domain interval
[0,+57.68]pp descriptive only. Independently held multilingual validation
(18 cases, no Persian) identical across selected options: headings13/25,
all known paragraphs279/293, lists39/53, no abstention changes.
A Persian-specific independent supplement was requested; do not infer
coverage from unrelated languages.

### Whole visible editorial retention on historical article partitions

Actual selected default output byte/status identical on **4,749** historical
articles. No hidden content loss in these page cohorts:

| Mode | Dev 3,797 articles macro P/R/F1 | Val 952 macro P/R/F1 |
|---|---|---|
| Base | 88.120/89.000/86.851% | 85.687/87.065/84.998% |
| Selected default | 88.120/89.000/86.851% | 85.687/87.065/84.998% |
| Selected all opts | 87.737/88.786/86.544% | 85.689/87.069/85.001% |

Nonempty counts 3,674 dev / 926 val all modes; status unchanged. Dev all
opts changed236 outputs, val16. Zero-overlap nonempty6/0, low precision
nonempty111/25 unchanged. The all-opt historical dev macro F1 −0.306pp
is concentrated in 146 Persian pages; the prior supplied text gold contains
zero ZWNJ (Persian F1 92.269→84.304%). That normalized lexical comparison
penalizes retaining original orthography, so no broad gain is claimed.
Keep option explicit and judge original-spelling fidelity using independently
labelled visible DOM text, not historical joiner-stripped references.
Val macro F1 delta +.00275pp CI [0,+.00889]pp, not material.

## Convergence and remaining bounded-research limit

S3/S4/S6/S7 each exercised an independently reproducible source shape and
actual stage, with no material held-out structural gain; S6/S7 were additional
rounds after the join-control hypothesis. S5 remains an explicit capability
with limited independent language coverage. The remaining large gap is
editorial structure availability to the renderer, as demonstrated by the
whole-tree diagnostic, not another renderer-wide fallback. A larger output
contract (e.g. sanitized, typed HTML table representation rather than GFM)
would be required to preserve exact nested tables, merged-cell semantics,
multiple header rows, or true caption association. That is a separate product
and compatibility decision, not a reason to inject raw HTML or infer missing
cells. The current candidate does not undertake that unbounded rewrite.

S7 rejected prototype branch `experiment/parallel-structure-block-boundaries`
contains the exact source and passing 28-module test, but the historical
dev/validation aggregate reports are identical to all selected structural
scores. Retain the measured negative. Further article retention changes
belong to the separate article lane and must be evaluated on the exact
combined candidate.

## Native checks and exact artifacts

- LDC 1.43.0, DMD2.113.0, LLVM23.1.0 and existing pinned Lexbor archive.
- Selected native probe binary SHA256
  `c67b72016224cc01ab5d387ec57b09920fa816bccf11c44b083cf73d44eeb651`
  from runtime source `3093009`; base binary
  `f4a972e57cc7649b0af1902b82a9d6c73f4ef93277f1a8d726d966e5f188df0f`.
- Focused renderer, metadata registration and actual Markdown stages:
  **28 modules passed** on selected exact runtime. Tests include explicit
  spans, group-relative zero span, overlap fallback, 4,096-column limit,
  unchanged disabled/headerless legacy options, pipe-in-code/URI,
  joiner-only opt-in and unsafe target/directional control negatives.
- **13 authored evaluator+native-stage tests pass** with
  `SCRUBD_STRUCTURE_STAGE=/tmp/scrubd-structure-artifacts/stage-selected`.
  Real GFM pipe test fails before against exact baseline (later source
  columns lost, prior literal backslash consumed) and passes after.
- Independent renderer cross-check with pinned evaluation-only
  cmarkgfm==2025.10.22 and Markdown-it: on authored actual-stage input both
  parses agree fixed code, URI percent-normalized target, literal existing
  backslash and next-column content are retained. No new shipped dependency.
- Evidence aggregate files under
  `experiments/html_main_content/evidence/parallel-structure/`.
  Private captures, per-record predictions and URLs excluded. Performance
  lane owns balanced native single/multiworker allocations/latency; no
  unsupported resource claim here.

## Reproduction

Compile probe on each exact checkout, same compiler and archive:

```sh
ldc2 -O2 -preview=dip1000 -Isource -i -of=/tmp/structure-probe \
  experiments/html_main_content/structure_probe.d \
  "$HOME/repos/scrubd/.dub/lexbor/liblexbor_static.a"
```

Historical structure (prior fixed development and independent validation
manifests, not any consumed final):

```sh
python experiments/html_main_content/evaluate_structural_alignment.py PATH_TO_DEV_OR_VALIDATION_MANIFEST \
  --partition validation --wcxb-checkout PATH_TO_WCXB \
  --mode base PATH_TO_BASE_PROBE '{}' \
  --mode candidate PATH_TO_CANDIDATE_PROBE '{}' \
  --mode opt-in PATH_TO_CANDIDATE_PROBE '{"gfm-headerless-tables":true,"gfm-table-spans":true,"preserve-join-controls":true}'
```

Fresh DOM structure omits `--wcxb-checkout`; require exact private manifest
SHA256 with `--expected-manifest-sha256`. Use `measure_structure_content.py`
with same modes and `--articles` for full visible retention and byte/status
changes. Do not expose final source rows to the optimizer.
