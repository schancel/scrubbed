# Mechanical HTML-to-Markdown converter

`effects.html_markdown.renderMarkdown(const ref HtmlTree)` converts the
D-owned selected tree from `effects.html_tree.parseHtml` to an owned UTF-8
string. It does not parse HTML or select main content.

The self-registering `effects.html_markdown_stage` consumes the bounded
selected tree and exposes `extract --format=markdown` through the same
per-destination atomic route as `tree-json`. Directory outputs append `.md`;
explicit single-file paths are used as supplied. A quarantined file retains
its prior output and exit status is 1; path or write failures are fatal exit
2. This is not a directory-wide transaction.

## Conversion rules

- Selected visible text is preserved in document order; one trailing newline
  is emitted for nonempty output.
- Whitespace in ordinary text collapses to single spaces; block elements are
  separated by one blank line.
- Markdown-significant punctuation and literal `<`, `>`, `&` in ordinary
  text are escaped. Ordinary periods remain literal; periods after ASCII
  digits stay escaped so text cannot become accidental ordered-list syntax.
- By default Unicode control and format characters, including NUL and bidi
  overrides, are omitted from ordinary text, code, and alt text. Both
  Markdown stages accept opt-in `preserve-join-controls: true`, which retains
  explicit U+200C (ZWNJ) and U+200D (ZWJ) in visible DOM text, code, and alt
  text; all other control/format characters are still omitted. This preserves
  Persian orthography and joined emoji without accepting directional controls
  or changing URI validation. Structured-data editorial fallbacks already
  normalized upstream cannot reconstruct discarded joining controls. Persisted
  consumers should version this output option as part of configuration identity.
- `script`, `style`, `template`, and the non-visible `head` subtree are
  omitted; unknown elements unwrap their visible children.
- HTML parser repairs determine malformed tree structure; the converter
  never synthesizes missing words.

## Element mapping (v1)

Maps `h1`–`h6`, `p`, `br`, `em`/`i`, `strong`/`b`, `ul`, `ol`, `li`,
`blockquote`, `code`, `pre`, `a`, `img`, `figure`, `figcaption`, and tables.

- **Lists** — list continuations are indented by the full marker width,
  preserving blank lines between paragraphs inside an item. An ordered list
  uses a positive integer `start` attribute or starts at 1; zero, negative,
  overflowed, and invalid starts use 1.
- **Inline code** — chooses a backtick delimiter longer than its content's
  longest run; normalized to one line so it cannot break into active
  Markdown. Empty inline code emits nothing.
- **Fenced code** — chooses at least three backticks, likewise longer than
  any run. Whitespace inside fenced code is retained, apart from CR
  normalization and omitted controls.

- **Figures and captions** — establish block boundaries around each figure
  and its caption. Inline image syntax (or escaped alt text when images are
  disabled) remains unchanged; captions are separated from neighboring text
  without synthetic labels or raw HTML. When a safe link or preserved inline
  emphasis wraps a figure, use space-separated inline content so Markdown
  paragraph boundaries cannot break the enclosing link/emphasis.

## Tables

With table rendering enabled (the default), rows use GFM-style pipe syntax.
A first row containing `th` cells gets a delimiter row. Every row, including
the header, is padded to the widest row's column count, and the delimiter uses
that width. A table without a first-row header still uses pipe rows but does
not invent a header or delimiter. Literal cell pipes are escaped.

Both Markdown stages accept an opt-in boolean `gfm-headerless-tables`,
default `false`. With `true`, a headerless table gets an empty syntactic
header row and a GFM delimiter row. Every original HTML row remains a
data row; no heading labels or source words are invented. Tables with
a real first-row header are unchanged. The existing default and explicit
`false` preserve legacy pipe-row bytes, and all writes still obey the
4 MiB Markdown output cap.

To enable in a main-content Markdown job:

```json
{"version":3,"stages":[{"id":"extract","implementation":"html-main-content-markdown","options":{"gfm-headerless-tables":true},"filters":[]}]}
```

Save as `headerless.json` and use
`scrubbed extract --format=main-content-markdown --config headerless.json -i page.html -o page.md`
(or pass the job to `scrubbed run --config headerless.json`). Use
`implementation: "html-markdown"` and `--format=markdown` for whole-page
rendering. The explicit option participates in the existing canonical job
identity; callers retaining extraction results should version the selected
configuration accordingly. The offline Markdown probe also accepts
`--gfm-headerless-tables` before its input paths for benchmark comparisons.

Block whitespace inside a cell is flattened to spaces. By default rowspan and
colspan are not interpreted. Both Markdown stages also accept the independent,
opt-in boolean `gfm-table-spans` (default `false`). With `true`, source-cell
anchors are projected into a rectangular grid: the first occupied slot
contains the source text and continuation slots are blank. No source text
is copied across a span or interpreted as a new label. GFM has no merged-cell
semantics; this projection preserves anchor positions, not the original span
attributes. Rowspans are clipped to existing rows in their row group
(`rowspan=0` reaches the group's last row), and malformed overlaps or grids
exceeding 4,096 columns/262,144 slots fall back to the legacy linear rows.

Use both options for a span-aware, syntactically valid headerless table:
```json
{"version":3,"stages":[{"id":"extract","implementation":"html-main-content-markdown","options":{"gfm-headerless-tables":true,"gfm-table-spans":true},"filters":[]}]}
```

Parser-repaired malformed rows retain source tree order. Inside recognized
GFM tables, literal pipes in code spans and URI targets receive a table-layer
escape, so a renderer does not split the cell and discard later columns.
With table rendering disabled, each row degrades to a plain `- ` line with
cells separated by ` | `, and both GFM options leave that output unchanged.

## Links and images

- A target activates only for `http:`, `https:`, `mailto:`, or relative
  references. Protocol-relative, backslash-leading, control, whitespace,
  angle-bracket, overlong (more than 4096 bytes), and other-scheme targets
  are rejected, including Unicode control and format characters.
- Allowed destinations escape literal `&` as `&amp;` when written to
  Markdown, so a Markdown parser's entity decoding cannot turn an apparently
  relative target into an active scheme or alter a literal entity-looking
  path.
- Rejected links retain their visible label; rejected images retain escaped
  alt text. No raw HTML is passed through.

## Output cap

The writer throws `HtmlMarkdownOutputLimit` before exceeding 4 MiB and
returns no partial string. The upstream parser separately caps raw input,
decoded input, tree depth/count, and selected observation. This is a logical
output-byte cap, not an exact peak-memory guarantee.

## Proof

The release-active D check is `experiments/html_markdown/check.d`. After the
native static library is built by DUB, run:

```sh
ldc2 -O -release -Isource -of=/tmp/html-markdown-check \
  experiments/html_markdown/check.d source/effects/html_markdown.d \
  source/effects/html_tree.d source/effects/html_tree_walk.d \
  source/effects/lexbor_ffi.d \
  source/text/decoding.d .dub/lexbor/liblexbor_static.a
/tmp/html-markdown-check
# If pandoc is installed, also prove the malicious inline-code golden
# stays inert after CommonMark parsing:
/tmp/html-markdown-check --commonmark
```

It checks exact output, repeat determinism, unsafe targets, malformed
structure, control handling, and output expansion past the cap.

The shipping binary is checked separately with
`experiments/html_markdown/cli_check.d`:

```sh
dub build --build=release
ldc2 -O3 -release -of=.dub/html-markdown-cli-check experiments/html_markdown/cli_check.d
.dub/html-markdown-cli-check ./scrubbed
```

This actual-binary check covers exact Markdown output, malformed/unsafe
input, file and directory naming, quarantine, aliases, and a read-only-
directory sink-open failure with prior output and no temporary file. Nested
ordered lists with long `start` markers and repeated line breaks expand an
admitted input past 4 MiB; the stage reports `outputLimit` and preserves the
prior output. The existing HTML parser CLI checker pins unchanged
`tree-json` bytes and unknown-format behavior.
