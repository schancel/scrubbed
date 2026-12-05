# News and general web extraction research

This is an engineering synthesis for the Scrubbed deterministic Lexbor/D
extractor. The [optimization ledger](extraction-optimization-ledger.md)
contains measured experiments, accepted/rejected candidates and the corpus
protocol. Competitor claims from papers are not directly comparable to our
token-overlap metrics. No third-party implementation was copied into runtime.

## Algorithm families and implications

| Source | Technique / license where known | Implication for Scrubbed |
|---|---|---|
| [Trafilatura paper (2021)](https://aclanthology.org/2021.acl-demo.15.pdf), [documentation](https://trafilatura.readthedocs.io/en/stable/index.html) | DOM filtering and heuristic extraction with alternative readability and paragraph-classification paths; current project Apache-2.0 | Bounded fallback for insufficient primary selection, without a second parser or runtime dependency. Preserve precision/recall modes and real source structure. Our comparator is pinned 2.2.0. |
| [Mozilla Readability](https://github.com/mozilla/readability) | Paragraph and ancestor scoring, linked-text penalty, sibling recovery; Apache-2.0 | Coherent enclosing-body recovery, not unconditional ancestor or sibling inclusion. Offline adapter does not run scripts or load resources. Comparator pinned 0.6.0. |
| [dom-smoothie](https://github.com/niklak/dom_smoothie) | Native Rust Readability implementation, retained DOM API, separate metadata and render policies; MIT | Keep selected tree separate from render format and measure parsing separately from process startup. Multiple attempts have memory costs; bounded static visibility is not a browser rendering model. |
| [Boilerpipe](https://www.ccs.neu.edu/home/vip/teach/IRcourse/6_ML/other_notes/Boilerplate%20Detection%20using%20Shallow%20Text%20Features.pdf) | Shallow text/link density and contextual text blocks, efficient single-document inference | Favor inexpensive language-neutral structural and density evidence, including neighboring blocks, not aggressive keyword lists or destructive stripping of repeated quotations. |
| [jusText algorithm](https://github.com/miso-belica/jusText/blob/main/doc/algorithm.rst) | Word length/link/stopword density, neighbor-sensitive revisions | Corroborate weak local text evidence with structurally adjacent substantive prose. Mandatory stopword dictionaries would undermine multilingual generalization. |
| [Resiliparse HTML2Text](https://resiliparse.chatnoir.eu/en/stable/api/extract/html2text.html) | Efficient rule-based HTML handling with separate formatting, content and comment controls | Maintain independent rendering and content selection, preserve tables/quotes/captions while controlling chrome; native speed objective. |
| [Dragnet](https://github.com/dragnet-org/dragnet) | Classifies text blocks with structural and shallow text features | Future block-level classification could replace coarse single-root decisions; requires genuine contextual block gold, not whole-document lexical proxy labels. |
| [Web2Text (2018)](https://arxiv.org/abs/1801.02607) | CNN-derived DOM block scores and neighboring sequence-label dependencies | A small deterministic approximation using positive adjacent retained prose and common ancestry is a useful current experiment; trained classifier is a separate architecture contract. |
| [rs-trafilatura](https://github.com/Murrough-Foley/rs-trafilatura) | Native Rust page-type classifier, specialized extraction profiles and confidence; MIT OR Apache-2.0 | Page-type evidence is important for articles vs documentation/forum/listing/product. Reported results require independent same-corpus comparison. Do not import a trained model or dependency just from headline F1. |
| [Dripper / MinerU-HTML](https://arxiv.org/abs/2511.23119), [implementation](https://github.com/opendatalab/MinerU-HTML) | Simplified semantic blocks, lightweight model selection with constrained output; implementation Apache-2.0 | Retain exact source nodes, separate selection from output and evaluate WebMainBench. Ordinary runtime LLM would violate the current constraint and introduce different cost/determinism tradeoffs. |
| [DAnIEL multilingual news corpus](https://github.com/rundimeco/waddle/tree/master/corpora/Corpus_daniel_v2.1), [ISPRAS corpus](https://github.com/ispras/news-page-dataset) | Independent annotated multilingual article references | Chinese domain diversity and older page layouts matter; corpus repository licenses do not transfer publisher copyright. Keep source/reference bytes in private storage and publish only aggregates. |

## Evidence-supported directions

- DOM score propagation and shared semantic ownership recovered coherent
  article sections. Independent markup scopes and UI widgets must not donate
  article evidence. Exact duplicate ties require structural equivalence,
  including meaningful linked/media attributes and preserved code whitespace.
- Visibility exclusion must be conservative: explicit inline display-none is
  a static signal, not a complete CSS/layout model. Hidden markup is never
  a new content-recovery path.
- Publication metadata comes from explicit corroborated sources. Date-only
  reporting of a validated explicit local publication timestamp does not infer
  timezone or an instant. Modification times remain separate, conflicts
  abstain, and absent names are not invented.
- Page-type evidence can improve legitimate discussions and documentation,
  provided article retention is checked independently. Broad generic root
  promotion was not justified by news evidence alone.
- Frozen publisher-template recurrence is a potential independent clue, not
  a deletion rule: the real-data feasibility test found repeated substantive
  content. A stateful profile would require parser-backed contextual block
  labels, rights-cleared data, immutable identity and a separate rollout
  contract. Not adopted in this optimization.
- Source fidelity and structure need independent metrics: multiset F1 can
  look good despite lost ending paragraphs, quotations or table semantics.
  Report ordered block retention, source markers, exact metadata and
  constructed cross-format fixtures alongside quality and abstention.

## Remaining architecture boundary

When small improvements stop generalizing, further gains may require
multi-block sequence selection with contextual labels, rather than continuing
to add global keyword exceptions. Keep the native bounded parser and output
contracts, preserve source provenance, and explore the alternative using a
separately specified, independently evaluated prototype. The current iteration
does not authorize a runtime model or unbounded rewrite.
