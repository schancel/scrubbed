# Follow-up article extraction/chrome experiment (workstream A)

## Contract and evaluation

Reference commit `9781f210c10af8adc7ce6fde159676425d81dae3`, native D selector,
standard extraction mode, 1 MiB existing parser cap, comments disabled.
No change to output schema, default mode, metadata extraction, rendering
contract or standalone discussion path. This is a trial candidate for review,
not an automatically published default. Prior final cohorts are historical;
they were not accessed by this worker.

Private development and validation manifests are the pre-existing semantic-v1
partition labels, filtered only by `page_type == article` and a gold path.
They contain 3,797/780 domains and 952/193 domains, respectively. An independent
new final cohort has been sealed, with no access by this workstream
(SHA-256 `10b4d258afa7cd74af6efcc40a4d61524a0ceb6fc302f2cb2444c6c8121513b4`,
607 pages / 31 domains / 11 previously unused languages, coordinator-provided).
No final measurements or individual final examples informed selection. Source
HTML, gold, domains and per-page differences remain private.

Reproducibility: build `experiments/html_main_content/corpus_probe.d` in
the two exact revisions using LDC `-O2 -Isource -i` and the same static
Lexbor archive; run `compare_corpus.py` on filtered labels (map dev
to its dev split and validation to heldout). The existing
`paired_quality.py` performs paired domain-clustered bootstrap.
Use `markdown_probe.d` and `evaluate_general_pages.py` from the prior
experiment for visible Markdown, and `evaluate_structure.py` for WCXB
Markdown structure. This is extract-and-render fidelity, not a new
classifier or replacement parser.

## Diagnosis and hypothesis tickets (retain these as draft evidence, related #614)

An aggregate private dev audit found 665/3,797 pages with F1 below .85:
306 precision-dominant, 294 recall-dominant, and 65 empty.
Of those failures, 90 selected roots inside a footer and 59 inside a form;
about 54/59 form-root cases are whole-page ASP.NET wrapper forms, not
independently evidenced signup chrome. Generic form removal would be unsafe.
119 recall failures selected a lone paragraph; around half were footer
descendants, not genuinely split article prose. Thus a correctness-first
ownership fence is a better hypothesis than another broad paragraph/ancestor
expansion. Do not equate publisher-specific class patterns with general proof.

- **A1:** A page-footer legal paragraph can outscore the article even when
  complete visible prose is present. Authored minimal fixture: short bridge
  council article followed by long site-level footer, including explicit
  `role=contentinfo`. Before, body marker missing and footer marker retained;
  after, body retained and footer marker absent. Preserve scoped editorial
  footers and do not alter the selected-tree descendant filtering contract.
  The [ARIA-in-HTML footer mapping](https://www.w3.org/TR/html-aria/) and
  [WAI contentinfo landmark](https://www.w3.org/WAI/ARIA/apg/patterns/landmarks/examples/contentinfo.html)
  distinguish the page footer from article/section footers. This is
  explicit ownership, not a publisher-specific keyword.
- **A2:** A long `<head><title>` can itself win DOM article extraction;
  render/metadata extraction are different boundaries. Authored regression
  proved title-only selection before and article selection after. Explicitly
  non-visible tag ancestry is ineligible to win; this does not delete
  title/structured metadata.
- **A3:** A typed Article sometimes has equal-scored intro and articleBody
  siblings; test an authoritative directly owned microdata body resolving
  an otherwise abstained tie. Guard unrelated scopes. Evidence was confined
  to five dev pages in one family; no independent gain.
- **A4:** Existing [Boilerpipe density work](https://edocs.tib.eu/files/e01dh11/645039691.pdf)
  and [Readability sibling scoring](https://github.com/mozilla/readability)
  motivate scoring from the visible candidate, not its subsequently removed
  chrome links. Authored fixture with two body paragraphs and a large
  explicit comments link block previously lost the later paragraph; ranking
  on retained-link evidence restores both without retaining comment text.
  The experiment increases ranking arrays and changes established selection
  behavior, so it must generalize and pass compatibility. It did not.

## Iteration ledger and decisions

| Round | Exact runtime commit | Dev F1 delta | Validation F1 delta | Result |
|---|---|---:|---:|---|
| A1 | `cbae731fb4bad64d9084f59e3ee7a6b2c3a2b52a` | +0.5543pp | +1.2717pp | Retain, independently review |
| A2 | `84344ee3862d6742e554e5ad23b634e78e825b62` | 0.0000pp | 0.0000pp | Narrow correctness repair; subthreshold |
| A3 | `037398eb112b4717f83e496eb4dbe95a5ad938b9` | +0.1317pp | 0.0000pp | Reject single-family gain; branch experiment/followup-rejected-typed-tie |
| A4 | `c76d261820145e023c6e83db75e0631e25c4fcb8` | +0.01795pp | 0.0000pp | Reject independent flat metrics and two unit-module regressions; branch experiment/followup-rejected-rank-chrome |

Deltas are incremental relative to the previous retained runtime.
A1 changed 100 development outputs: 31 better, 1 small adverse selected
change and 68 newly abstaining pages, all prior F1 <=.2 (no significant
substantive loss observed). 59 of the new tie abstentions share one
publisher family where another weak newsletter widget is tied; improving
this further needs independently validated ownership of disjoint body and
widget regions. No frozen publisher-template rule was inferred from this
family. Independent validation changed 14 outputs, all better. Article
validation nonempty count stays 926/952.

A2–A4 are three consecutive tested subthreshold rounds. A3/A4 were not
accepted or included in the candidate. Existing research rejected broad
same-tag sibling grouping and generic template recurrence without
independent labels. Further selection gains likely need real contextual
block supervision plus ownership-constrained multi-region selection and
abstention, rather than more keyword exceptions or broad form removal.
No higher-value *bounded* candidate established by present evidence.
The candidate runtime is A1+A2, awaiting exact independent review and
the coordinator’s integration gates. No main merge, tag, release or deployment.

## Article quality (macro percentages)

| Partition | n | Precision before→after | Recall | F1 | Micro F1 |
|---|---:|---:|---:|---:|---:|
| dev | 3797 | 88.715→89.200 | 88.363→88.972 | 86.945→87.499 | 90.7424→90.8938 |
| validation | 952 | 85.086→86.341 | 85.738→87.030 | 84.127→85.399 | 87.9741→88.1251 |

Paired F1 differences, domain-clustered 95% interval: dev +0.5543pp
[+0.0206,+1.2936]; validation +1.2717pp [+0.0359,+2.9917].
Validation low-precision nonempty count 34→25; zero-overlap nonempty
0→0; nonempty 926→926. Dev low-precision nonempty 158→110; zero-overlap
5→5; nonempty 3732→3674. Oversize/parser failures remain separately
classified at 14/8; no cap change.

### Validation strata (before/after, %)

| Group | n | Macro P | Macro R | Macro F1 |
|---|---:|---:|---:|---:|
| Arabic | 286 | 96.290/98.512 | 94.161/96.341 | 94.756/96.972 |
| Russian | 132 | 78.070/82.129 | 83.595/87.674 | 79.725/83.831 |
| Japanese | 49 | 76.038/76.038 | 97.446/97.446 | 82.776/82.776 |
| Swahili | 42 | 98.796/98.796 | 80.957/80.957 | 88.186/88.186 |
| Chinese | 37 | 96.556/96.556 | 96.575/96.575 | 95.878/95.878 |
| Chinese (zh-cn) | 250 | 71.732/71.732 | 74.129/74.129 | 72.475/72.475 |
| Unknown language | 156 | 88.314/88.465 | 85.751/86.190 | 83.582/83.806 |
| DAnIEL-v2.1 | 37 | 96.556/96.556 | 96.575/96.575 | 95.878/95.878 |
| ISPRAS-Russian | 132 | 78.070/82.129 | 83.595/87.674 | 79.725/83.831 |
| ISPRAS-multilingual | 627 | 85.083/86.097 | 85.546/86.540 | 84.496/85.507 |
| WCXB | 138 | 87.491/87.662 | 83.896/84.392 | 81.810/82.064 |
| Zyte | 18 | 94.627/94.627 | 99.974/99.974 | 97.168/97.168 |
| <64 KiB | 324 | 73.904/73.904 | 77.397/77.397 | 74.625/74.625 |
| 64 KiB–<1 MiB | 621 | 91.879/93.803 | 91.056/93.037 | 90.033/91.982 |
| >=1 MiB | 7 | 0/0 | 0/0 | 0/0 |

General nonarticle guard, n=1,249 independent validation:
F1 54.9911→55.0630%, nonempty 1030→1026, false successes (zero
overlap) 7→7, low-precision nonempty 36→35. This is a regression
guard only, not a general-web quality claim. A2 separately repairs
an authored defect and shows no measurable article aggregate delta.

## Markdown and structure

Actual visible Markdown A1 (the same output contract; prior evaluator
names baseline and candidate legacy/semantic internally) validation
macro F1 83.7279→84.9985%, paired +1.2706pp, clustered 95% CI
[+0.0333,+2.9954]. Dev 86.2986→86.8506%, +0.5520pp.
A1 WCXB structure guard (candidate A2 adds no renderer changes):

| Validation count | Reference | Before | After |
|---|---:|---:|---:|
| Matched text blocks | 9448 | 7183 | 7190 |
| Ordered blocks | 9448 | 5542 | 5549 |
| Ordered begin | 3193 | 2045 | 2048 |
| Ordered middle | 3151 | 1791 | 1793 |
| Ordered end | 3104 | 1706 | 1708 |
| Paragraph count overlap | — | 5304 | 5308 |
| List-item count overlap | — | 1161 | 1166 |
| Heading count overlap | — | 1305 | 1305 |
| Table/row/quote/code count overlaps | — | 9/70/8/17 | 9/70/8/17 |

The WCXB subset has 138 actual labelled Markdown pages. The block match is
approximate words-overlap, ordered at 90% gold block coverage, not exact
DOM alignment. Header/caption structure is not inferred from lexical metrics.
Metadata extraction has not changed. Candidate tests are the actual native
module runner (7 modules) after A1+A2; authored fail-before/pass-after proofs
verified for each. A4 specifically failed original
`html_main_content` and `html_main_content_markdown` unit gates, another
reason to reject it.

## Resource and determinism gate (exact A1+A2)

On the same 952 article validation documents, three interleaved native
parser+selector runs (2,856 observations each; time excludes file read,
launch and JSON serialization):

| Sample | n | Baseline p50/p95 (ms) | Candidate p50/p95 (ms) |
|---|---:|---:|---:|
| <64 KiB | 324 | 0.790/2.407 | 0.830/1.917 |
| 64 KiB–<1 MiB | 621 | 1.933/6.173 | 1.929/5.972 |
| Overall | 952 | 1.552/5.145 | 1.545/5.318 |

Each native version had 1,904/1,904 byte-identical replay comparisons,
2,856/2,856 byte-length/status agreement across timed/actual output probes,
and the same 24 parse failures across repeats. Aggregate attempts/s
496.56→485.62 (~2.2% reduction); all-documents p95 +3.36%.
Oversized documents have no useful timing because they are rejected
at the identical configured cap.

A deterministic independent process sample (48 hash-ranked <64 KiB and
48 hash-ranked 64 KiB–1 MiB pages, alternate version order per page,
macOS time -l, startup included) measured p50 24.50→23.94ms,
p95 59.90→62.79ms (+4.8%), peak RSS 9,846,784→9,879,552 bytes (+0.33%).
These are workstation observations amid other active tasks, not
production guarantees. Coordinator's actual executor ablations remain
a separate required evidence boundary.

The A2-only change was independently replayed against A1's Markdown probe:
all 3,797 development and 952 validation complete Markdown output/status
pairs were byte-equal. Thus the A1 Markdown and structure metrics above also
describe the exact A1+A2 article candidate on these cohorts.
