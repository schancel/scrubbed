# Rich HTML-to-Markdown behavior baseline

This document records the authored whole-tree `HtmlTree`-to-Markdown
behavior with all seven fidelity options explicitly enabled (formatting,
links, images, tables, lists, quotes and code). It is a regression pin, not a
proposed format or a main-content selection test. The original pin from
#241 predated intentional renderer changes; the checker and goldens were
refreshed against revision `812f3ec` without altering production code.

The reviewed byte changes are attributable to #491 (headered GFM tables,
caption handling and padded cells), #559 (whitespace cleanup), #599
(ordinary periods stay literal) and #635 (figure/caption block boundaries).
The fixtures contain authored synthetic data only. The MathML fixture and
all parser/output cap checks are unchanged.

The authored fixtures are deliberately Wikipedia-like and ordinary-page
examples rather than downloaded pages, so their exact `.md` files pin the
output without importing third-party page content:

- `wikipedia-like.html` covers an infobox, merged-cell metadata, a figure,
  image attributes, internal IDs/fragments, citation-like markup, a hatnote,
  navigation-like content, and image-fallback mathematics.
- `ordinary-page.html` covers an aside-like notice, figure, rectangular and
  non-rectangular rows, internal fragments, and unsafe link/image targets.
- `malformed.html` records the parser-repaired table and unclosed
  caption/box result.
- `mathml.html` pins foreign-namespace subtree pruning (the surrounding page
  still renders). `oversized-depth.html` pins a typed parser abstention.

## Current gap matrix

| Structure | Current exact behavior | Information retained | Gap or abstention |
| --- | --- | --- | --- |
| Rectangular tables | Whole-tree rich mode writes padded pipe rows; a first row containing a `th` supplies a GFM delimiter row. With `tables=false`, retain the established linear `- cell \| cell` fallback. | Cell visible text, source row order and first-row header evidence. | No alignment; headerless handling is outside these four fixtures. |
| Merged/non-rectangular tables | `rowspan` and `colspan` are ignored; rows are padded to the largest observed field count, not expanded from spans. | Visible text in each parser-repaired row. | Span relationships and a trustworthy merged-cell interpretation are lost. |
| Figure/caption | Ordinary figures and captions have separate block boundaries; figures inside active link/emphasis contexts use an inline fallback to keep valid Markdown. | Image Markdown, caption text, safe caption links and source order. | No machine-readable caption-role or image/caption association is emitted. |
| Image attributes | A safe `src` plus escaped `alt` becomes `![alt](<src>)`. An unsafe or absent source emits alt text only. | Safe source and alt text. | Width, height, `srcset`, loading/referrer attributes, title, file identity, and provenance are dropped. |
| IDs and fragments | Every `id` is dropped. A safe `href="#id"` is emitted unchanged. | Fragment spelling on source links. | No target anchor is emitted, so an otherwise preserved fragment can dangle. |
| Citation-like markup | `sup` and citation spans unwrap; a safe fragment link remains an ordinary link; a references `ol` remains an ordinary numbered list. | Label text, reference text, source order, and safe fragment destination. | Citation identity, backlink/target semantics, and source/reference association are lost. |
| MathML | A real MathML namespace is pruned as a whole subtree at parse time (`ns != 2`); the rest of the page still parses and renders normally. A common image fallback (outside the pruned subtree) is treated as an ordinary image. | Sibling content outside the pruned MathML subtree; for an image fallback, safe source and alt text only. | Native MathML structure has no Markdown result at all -- it disappears rather than degrading to any textual/alt fallback; display/inline role and formula semantics are unavailable. |
| Box-like regions | Unknown `aside`/span wrappers unwrap; `div` creates a generic block. Classes such as hatnote, notice, navbox, and infobox are not classified. | Visible children, including navigation-like text. | Content boxes cannot be distinguished from page chrome; box identity and role are lost. |
| Malformed structure | Lexbor repairs the tree, then the converter renders the repaired order deterministically. | Visible repaired-tree text. | The Markdown does not signal that repair occurred or recover discarded span/role information. |
| Oversized structure/input | The depth fixture abstains with `depthLimit`; a raw input of `maxRawBytes + 1` abstains with `rawLimit`. | Typed failure reason only. | No partial Markdown or structural fallback is returned. |
| Oversized Markdown | Escaping a synthetic owned text node past 4 MiB throws `HtmlMarkdownOutputLimit`. | No partial output. | There is no truncated Markdown fallback. |

Exact goldens also pin literal prose periods and the current whitespace
around blocks. Renderer-emitted terminal spaces on table rows are intentional
fixture bytes (a local `.gitattributes` preserves their distinction from
accidental trailing whitespace errors). Do not trim the goldens.

## Evidence

The optimized checker compares all four successful conversions (including
the MathML fixture, whose foreign-namespace subtree is pruned rather than
aborting the parse) byte for byte, renders each twice, and asserts the
expected typed failure for excessive nesting. It additionally checks:

- unsafe `javascript:` and `data:` destinations remain inert while visible
  link labels and image alt text survive;
- the authored exact outputs contain no unrecorded/invented prose;
- caller input can be overwritten after parsing without changing the owned
  tree's output;
- raw-input cap+1 and escaped-output cap+1 fail without partial Markdown;
- rich attributes and box/ID roles remain absent rather than silently
  gaining semantics;
- headered tables, padded cells, and figure caption boundaries match their
  intentionally changed authored outputs; and
- the explicitly disabled-table mode still retains cells in linear rows.

Run it from the repository root after DUB has built the native Lexbor
library:

```sh
ldc2 -O3 -release -Isource -i \
  -of=.dub/rich-structure-baseline \
  experiments/html_markdown/rich_structure_baseline.d \
  .dub/lexbor/liblexbor_static.a
.dub/rich-structure-baseline
```

This checker is manually invoked; no current release or CI configuration
references it. The D unit-test gate separately covers the production
renderer.

## Remaining representation limits

The headered table, linear table fallback, and figure block choices have
already shipped. The authored fixtures do not make a new compatibility or
format policy. Additional structure or metadata support requires its own
production design and tests.

1. For tables, what additional semantic information (alignment, spans,
   header scope) is needed beyond the current padded rows?
2. For `rowspan`/`colspan`, should a bounded raw HTML table preserve the
   spans, should cells be expanded/duplicated into a grid, or should the
   table explicitly fall back to linear rows? Which malformed span values
   force abstention rather than repair?
3. Which structural and attribute evidence makes an infobox/aside/callout
   content rather than chrome? What exact representation identifies a kept
   box, and does ambiguous or over-bound content unwrap, disappear, or cause
   the containing document to abstain?
4. The parser now silently prunes MathML (and any other foreign-namespace
   element) as a whole subtree rather than aborting the document; should
   bounded MathML instead be emitted as raw `<math>`, translated to a
   selected math syntax, or reduced to authored alternative text? Define
   inline/display handling plus byte, depth, node,
   and attribute bounds and the exact over-bound fallback.
5. Beyond the current image-and-caption blocks, where should width, height,
   selected source/`srcset`, title, original URL, and capture provenance live,
   and which should be omitted when untrusted or over-bound?
6. Should source IDs become raw `<a id="...">` anchors, an explicitly
   chosen Markdown attribute syntax, or a deterministic rewritten
   identifier? How are collisions and unsafe IDs handled, and must local
   fragment links be rewritten or dropped when their target is absent?
7. Do citation-like source/target pairs become a selected footnote syntax,
   remain ordinary links and anchors, or retain bounded HTML? What happens
   to duplicate labels, missing targets, backlinks, nested markup, and
   citations beyond the configured bound?

Rollback of this maintenance change is a test/document-only revert. No
production compatibility or migration promise is created by these baselines.
