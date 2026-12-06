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
