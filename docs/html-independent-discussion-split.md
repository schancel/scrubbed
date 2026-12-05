# Experimental independent HTML discussion extraction (v1)

`html-discussion-split` is an explicit opt-in V3 stage. It is not the default
extract format, and it does not require selecting the experimental article
ownership policy of `html-semantic-split`. The existing main-content Markdown
selector remains responsible for the compatibility primary; independently
corroborated discussion regions are excluded from its selection input. A
standalone forum may emit only a `forum` child. A missing primary is not a
permission to present discussion as editorial content.

```json
{"version":3,"stages":[{"id":"reader-v1","implementation":"html-discussion-split","options":{},"filters":[]}]}
```

For example, on a directory of locally retained HTML:

```sh
scrubbed run --input ./html --output ./parts --threads 1 \
  --stage reader-v1=html-discussion-split
```

The stage accepts the existing raw HTML `charset` and `max-html-bytes` options;
it does not accept the prior semantic stage's `discussion-policy` option.
Do not configure this stage when discussion retention is unauthorized. It is
an experimental extraction capability, not permission to retain or publish
private content or personal information.

## Consumer boundaries

- Each child uses the executor's existing stable derived identity, immediate
  parent ID and ordinal. Names use `.discussion-v1-<ordinal>-<kind>.md`.
- A legacy compatibility primary is marked `other` with
  `selection: compatibility-fallback` in its `semantic-document:v1` section.
  It is not independently established to be an article. Discussion and forum
  children carry their own kind and ordered reply evidence. Never route them to
  article fingerprinting, editorial metadata, or publisher profile analysis.
- Source node ordinals refer to one parsed input version, not durable DOM
  identities or references usable against a different capture. A missing
  author, date, or source ordinal remains null; source evidence is not an
  independently verified attribution. Child ordinals are not durable semantic
  identities across selector or source revisions.
- Existing parser and aggregate output bounds apply, including 16 children,
  512 total replies, and the bounded structured metadata section. A failed or
  overflowing root is quarantined rather than partly emitted.
- Downstream content measurements belong after splitting. Inherited root
  metadata is not evidence that each child has the original article's author.
- Terminal side outputs, JSONL, V4 restrictions and manifest/journal semantics
  remain governed by existing executor contracts. For tested cases see
  `experiments/html_semantic/check_followup_stage_cli.py`.

For a proposed downstream reader-reaction contract and test-only integration,
see FairGazette's `experiment/reader-reactions-followup` branch, file
`docs/reader-reactions-integration.md`. It deliberately excludes production
fanout, schema migrations, or publication until separately reviewed.

This stage is experimental. Strict reply fidelity, recognition of unseen
thread layouts, and data-ownership policy must be considered before adoption.
See `independent-discussion-experiment-report.md` for measured development
and validation outcomes and the follow-up ledger for final evidence.

## Explicit structural rendering options (parallel quality experiment)

`html-discussion-split` additionally accepts the same opt-in boolean options
as `html-main-content-markdown`: `gfm-headerless-tables`, `gfm-table-spans`,
and `preserve-join-controls`. All default to false; the historical
`html-semantic-split` experimental mode is unchanged. Span rendering projects
occupied continuation slots to blank GFM cells (not merged HTML structure),
and join-control preservation retains only U+200C/U+200D visible text/code,
not URI targets or bidi overrides. The selected editorial or structured-data
primary and separately rendered discussion children use the same option
configuration. Structured reply replay fields remain independently sourced.

Consumers must bind processing/version identity to the configured options.
Changing options may change article Markdown and its native fingerprint.
Within a fixed option configuration, changing a proven reader region must
not alter article output or fingerprint; authored actual V3 and downstream
compatibility tests exercise this invariant. Source identity options belong
to the separate `html-metadata-annotate` stage; root source metadata is not
reader authorship or posting evidence.
