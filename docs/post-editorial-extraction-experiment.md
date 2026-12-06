# Post-v1.2.0 editorial extraction experiments

Base: `6ee56064ec72394d6288608ffb031edc62208dee` (Scrubbed v1.2.0).
The independently downloaded arm64 archive matched the published SHA-256;
both archive and checksum GitHub attestations verified against the existing
release workflow, and the artifact reported v1.2.0. This branch's native probe
uses the same exact base and subsequent source-local package experiments.
No release, default change or FairGazette deployment is performed here.

## Cohorts and methodology

Use independently source-annotated, rights-approved fresh *development* manifests,
plus explicitly historical nonfinal controls. Source and reference hashes are
checked before scoring; no fresh validation/final source data is admitted. The
corpus coordinator owns independent registered validation. No source text, URLs
or private corpus paths appear in the aggregate evidence.

| Cohort | Pages | Scope | Development seal |
| --- | ---: | --- | --- |
| Historical controls | 952 | historical semantic article labels; not final | in aggregate |
| Fresh A | 19 | three local news/Africa families | f20e976b039f06c6874639cf7c8fbd6cc8c40151a7f3c13c5272b1a491de819b |
| Fresh B | 16 | nine Arabic longform, seven Chinese civic | cd900145ddec0107bc342b5123cc6030e95705b8131f73fb7b1dc806c40a4b03 |
| Fresh C | 18 | nine statistical and nine local-news articles | fcf1754e160b9fe8f372fa46959194e12ff79f38cf15f5363f4fb2dcea871102 |
| Fresh D | 6 | additional independent local newsroom | 91a64d389fa246232fccd16c6f9b8f01fd4c999cc47932b9f3ac8d0091837328 |

The standalone native probe performs the real HTML parse, legacy selection,
semantic feature analysis, candidate source-map validation and Markdown rendering.
It preserves join controls in both arms. It does not exercise the registered
stage and its metadata pipeline; no metadata claims are made for these candidates.
The registered v1.2.0 stage was independently run to remeasure baseline (see
`evaluate_post_editorial_dev.py`). Historical standalone and registered scores
differ because old registered options already recover some prior failures;
the table below is matched *standalone* baseline versus experimental probe.
Trafilatura 2.2.0 used exactly the same source bytes, plain text without comments.
Macro token score is not a substitute for structural fidelity. Per-language,
page-type, size, anonymous families, exact structures and paired cluster-bootstrap
results are in the JSONL evidence.

| Cohort | Baseline P/R/F1 (%) | Exact tie F1 | Native list F1 | Trafilatura F1 |
| --- | --- | ---: | ---: | ---: |
| Historical 952 | 85.689 / 87.069 / 85.001 | 86.787 (17 activations) | 85.001 | not repeated |
| Fresh 19 | 82.942 / 96.237 / 88.182 | 88.182 | 88.182 | 92.374 |
| Fresh 16 | 99.974 / 96.235 / 97.296 | 97.296 | 99.985 (1 activation) | 81.955 |
| Fresh 18 | 90.845 / 99.496 / 94.693 | 94.693 | 94.693 | 96.917 |
| Fresh 6 | 82.760 / 100 / 90.479 | 90.479 | 90.479 | 97.153 |

## Iteration ledger

1. **Exact duplicate tie** (c79f5ef; review repairs 5109dc3 and 01b0fef).
   Historical 17-member Mandarin family declared a duplicate publication,
   with two byte/attribute/relative-parent-identical observed and retained
   bodies, one in an interactive form, one noninteractive. Legacy correctly
   abstained on the exact tie; an opt-in carrier may preserve the complete
   identical body only if unique visible local headline corroborates the
   explicit document publication evidence, and whole source path and roles
   are safe. The noncarrier can prove equality only; neither CSS visibility
   nor source ownership is inferred. No prior selected document is replaced.
   All 17 recover exact gold content, yielding +1.786 macro F1 percentage
   points over 952, clustered confidence interval [0, 5.070]. No fresh
   59-page activation: no independent positive generalization claim.
2. **Native same-list completeness** (aa98398; repairs 5109dc3, 01b0fef).
   One fresh civic notice malformed paragraph/span/list nesting, repaired
   by HTML5 into an intact native list; legacy selects only one li. Native
   source membership is actual structural identity, not inferred article
   ownership. Expand only to immediate ol/ul, require all prior retained
   nodes exactly present, every direct item substantive inline phrasing with
   low link fraction, unique OG article/title and matching safe local heading
   before the list. Exclude foreign, interactive, hidden, responsive, mixed
   semantic roles and nonlocal title paths. Whole-document form wrapper is
   allowed solely as outer ancestor, not as an independent content source.
   Initial R1 source-list proof gained the same positive but lacked title
   corroboration and card-veto; retired in favor of R2. Fresh Chinese P
   stays 100%, macro recall 91.405->100%, F1 93.853->100%; fresh 16 overall
   +2.689 pp, CI [0,6.147], exact list items 52->55/91. No other activation in
   1,010 documents (952 historical + 59 fresh minus the one positive). Only one positive family; independent validation required.
3. **Rejected destructive republish reroute**: six historical Arabic pages
   selected mutable textarea republish representation. Scratch actual native
   rerun excluding only textarea produced 6/6 exact extraction (prior F1
   78.9). Source had no explicit native article identity. An auxiliary
   control proof is insufficient authority to remove representation and
   change primary. Retain prior selection; separate gated retention contract.
4. **Rejected malformed iframe deletion**: one fresh local page's invalid
   self-closing iframe absorbs subsequent bytes as HTML5 rawtext. Scratch
   rerun removing iframe changed F1 5.6 to 75.9, P3.1/R28.5 to P61.1/R100.
   Reference XPath parser treats malformed closure differently. The actual
   parsed raw payload may contain intended substantive content. Do not rewrite
   parser input, discard raw evidence, or weaken decoder; requires versioned
   inert embedded-source payload retention and separate reviewed routing.
5. **Nested native related card diagnostic**: from actual selected map on
   fresh 18, removing only foreign native article descendants in an outer
   article improved the nine local pages P82.126->91.491, R99.992 unchanged,
   F1 90.106->95.508. This deletion-only diagnostic is not shippable; proper
   auxiliary exact map/observed DOM and no ingestion semantics are separate
   contract experimentation. Generic related prose and card shells
   remain ambiguous, not removable by class.
6. **Unretained generic ownerless prose**: actual synthetic direct div/text,
   quote and section variants can lose content. The observed behavior alone
   supplies no evidence of original same-source ownership; no broad fallback
   over generic siblings was accepted. Existing strict source-owned
   fragmented route remains unchanged.

Independent review authored 13 initial and 17 subsequent cases. Both exact
sets replayed successfully after 01b0fef (overlap retained): good candidates
still recover, role/foreign/visibility negatives refuse. All 16 native modules
passed, including synthetic fail-before/pass-after Chinese and English ties,
native list missing items, exact map checks and refusal cases.
Reject mixed HTML/RDFa role evidence (author, publication date, http-equiv,
property/name conflicts) even if its literal string matches the title.
No final corpus accessed.

## Algorithmic research and limits

* [jusText algorithm](https://github.com/miso-belica/jusText/blob/main/doc/algorithm.rst)
  and [core](https://github.com/miso-belica/jusText/blob/main/justext/core.py):
  paragraph-level evidence, DOM block boundaries and contextual density
  propagation. Useful to detect coherent text; not ownership proof.
* [Mozilla Readability](https://github.com/mozilla/readability): candidate
  scoring and sibling assembly, bounded heuristics and character thresholds.
  Native source ownership and exact maps remain stronger constraints here.
* [Multilingual comparison](https://downloads.webis.de/publications/papers/bevendorff_2023c.pdf):
  independent extraction evaluation reveals extractor/domain variance; do
  not optimize on one family or generalize a single positive result.
* [Trafilatura](https://github.com/adbar/trafilatura): compared actual installed
  2.2.0 on identical fresh source bytes. On these cohorts performance varies:
  the Mandarin and Arabic source fidelity advantage is not universal local
  news precision superiority.

No third-party code copied. The new hypotheses use native exact structural
relationships and source-declared publication evidence rather than a single
domain-specific heuristic or benchmark wording. Existing parser guard failure
on malformed control bytes remains intentional; neither repair nor evaluation
weakens it.
