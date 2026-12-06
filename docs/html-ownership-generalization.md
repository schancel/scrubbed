# Experimental ownership generalization

This research extends the explicit `html-ownership-split` V3 profile only.
It is not the default selector, not a release, and not a production ingestion
contract. See [the previous ownership contract](html-ownership-split.md)
and [experiment ledger](ownership-generalization-ledger.md).

Each independent option defaults **false**; existing options retain their
previous meanings when the extensions are disabled. Never infer signed source
or publisher identity from page-provided fields, or treat an alternate string
as equivalent simply from text similarity.

| New option | Requires | Intended evidence |
|---|---|---|
| `recover-fragmented-editorial` | `owned-editorial` | Explicit same article owner, repeated coherent source fragments, baseline source map superset |
| `recover-unclassified-editorial` | `owned-editorial` | Unique visible source headline and matching declared article context, repeated groups; **unclassified compatibility** only |
| `repair-source-table-headers` | `owned-editorial`, `include-region-evidence` | Omitted native header with unique retained IDREF or exact retained same-source-column witness |
| `include-document-support` | `owned-editorial`, `include-region-evidence` | Native main-landmark table support on unclassified compatibility fallback |
| `include-primary-column-support` | `include-document-support` | Narrow explicit primary-column alternative when no native landmark, independent headline/document/table evidence |
| `generalize-alternates` | `include-alternates` | Explicit same-post declared republishing widget, inert raw HTML/plain text and residual byte ranges; no new replacement |
| `generalize-structured-alternates` | `include-alternates` | Explicit head canonical and typed same-page Article/BlogPosting identity, no physical source owner or routing inferred |
| `generalize-discussion` | `include-discussion-graph` | Independent conventional phpBB/bbPress repeated owner structures; graph source evidence and unknown roles; context retained separately from reply body |
| `reconcile-source-evidence` | `annotate-source-metadata` | Independently source-corroborated visible title and explicit structured metadata; original metadata default unchanged |

Prior successful source-map and legacy metadata routes are comparison
references. A protected prior alternate reroute is still allowed only for
the original proven hidden read-only path, not newly generalized evidence.
When new conventional forum recovery leaves an independently selected residue
without explicit editorial authority, the stage retries the old discussion
route on the same parsed facts rather than silently discarding a prior primary.
When two editorial expansions conflict, an explicit same-owner extension
requires the exact prior source map as a subset; uncertain ownership stays
on the prior route. Unclassified compatibility recovery cannot assert a
publisher or editorial role. Document support is applied to the compatibility fallback or the independently
recovered unclassified map, retaining both proven gains. It never automatically
merges conflicting owner projections.

For each candidate, consumers must use an explicitly pinned producer commit and
profile because even additive evidence can change the selected body or source
metadata. Old producer admission is not permission to accept new source fields.
FairGazette integration is test-only and will require separate versioned
admission, privacy, retention/deletion, rollback and operational validation.

For CLI JSONL split-fanout and per-child `document-metadata:v2` sidecar
transport, see [CLI JSONL split-fanout and per-child sidecar transport](html-ownership-split.md#cli-jsonl-split-fanout-and-per-child-sidecar-transport).

## Wire contract and invariants

### Child identity (`child:v1:`)
Derived child IDs (`Document.derivedChild` / `child:v1:<sha256>`) are computed
strictly from `(parentId, stageId, ordinal)` and do **not** depend on the stage
option profile. Running `html-ownership-split` on the same source document with
the same stage ID under different option profiles yields identical `child:v1:`
IDs even when the emitted Markdown or structured sections differ. Consumers
**MUST** key caches, deduplication, and downstream storage on
`(producerCommit/version, profile/options, childId)` rather than `childId` alone.

### Section `version` typing
Every opt-in ownership structured section carries its canonical section-ID
string in the top-level `"version"` field (never an integer), on both full
payloads and status-only payloads:
- `semantic-document:v1` -> `"version": "semantic-document:v1"`
- `ownership-region:v1` -> `"version": "ownership-region:v1"`
- `alternate-representations:v1` -> `"version": "alternate-representations:v1"`
- `discussion-graph:v1` -> `"version": "discussion-graph:v1"`

### Status-only section shapes
When additive evidence abstains or exceeds bounds without quarantining the
child, the stage emits a canonical two-field status-only JSON object
`{"version":"<section-id>","status":"<reason>"}`:

| Section ID | Status-only values | Meaning |
|---|---|---|
| `ownership-region:v1` | `no-source-map` | Source tree, semantic facts, or region source-node map unavailable |
| `ownership-region:v1` | `invalid-source-map` | Region source-node map failed strict topology validation |
| `ownership-region:v1` | `limit-exceeded` | Projection cap (blocks/tables/anchors/payload) or metadata budget exceeded |
| `alternate-representations:v1` | `unavailable` | Alternate evidence unavailable (invalid/incompatible facts or serialization cap) |
| `alternate-representations:v1` | `limit-exceeded` | Alternate payload/aggregate/root cap or metadata budget exceeded (non-protected route) |
| `discussion-graph:v1` | `invalid-source-map` | Discussion graph builder rejected invalid region source map |
| `discussion-graph:v1` | `unavailable-or-limit` | Source/facts unavailable or graph encoding exceeded remaining metadata budget |

### Empty strings vs `null`
- Absent or unknown fields in `semantic-document:v1`, `discussion-graph:v1`,
  and `ownership-region:v1` `regionMetadata` use JSON `null`.
- `ownership-region:v1` `tables[].anchors[].text` intentionally uses JSON
  string `""` (never `null`) for empty table cells (`<td></td>` / `<th></th>`),
  paired with `ownedTextComplete: true|false`. This distinguishes a known empty
  cell from an absent/unknown coordinate (`row: null`) and is required by
  `columnar_transport.d`'s strict `inspectRegion` string validation.

### Reply body `<time>` metadata exclusion
In `semantic-document:v1`, `replies[].body` excludes non-prose `<time>`
metadata labels (including `itemprop="dateModified"` labels such as `"edited"`),
even when `bodySource` is `null`, matching `discussion-graph:v1`
`vertices[].explicitBody`. Inline `<time>` elements inside authored prose
containers (`<p>`, `<blockquote>`, `<code>`, `<table>`) remain part of the
reply body.
