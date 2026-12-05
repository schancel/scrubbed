# Ownership-first structured evidence — independent projection lane

Base: `c8be4df03e4064805eea87a62df5916d1b2da1fd` (draft #671). This is an additive experimental evidence projection; it is not a replacement primary selector, renderer, or public default. Source runtime `c97c8083ec6e60b4defb3ac829660a24b9262cb5`; standalone evaluator `762c6f92cb2ffe30fe0f8e86cf56943c9d381d60`. No consumed final data accessed, no release or deployment.

## Problem and bounded contract

Baseline Markdown renders source tables as GFM pipe rows. Unlike the [HTML table model](https://html.spec.whatwg.org/multipage/tables.html#table-model), [GFM's table extension](https://github.github.com/gfm/#tables-extension-) cannot retain native rowspan/colspan identity. It can place a literal cell in a row, but merged continuation slots and parsed source lineage are absent. Earlier optional span projection retained anchors as blanks in GFM; some captured pages emitted unmatched tables, and selection omitted many real tables. Do not infer source-grid identity from rendered text or table counts.

The new `effects.html_ownership_projection` exports:

- `projectRegionEvidence(const ref HtmlTree source, const ref SemanticRegion region)` publicly recomputes source semantic facts. The distinct package-only `projectRegionEvidenceFromFacts(source,facts,region)` requires the exact source's trusted parse-owned facts from effects integration. External selective import of the package function fails in LDC.
- `ProjectionEvidence { status, json }`. Status is `projected`, `invalidSourceMap`, or `limitExceeded`. A projected result is canonical fixed-order JSON for additive `ownership-region:v1`; an invalid/overflow result is empty (no partial evidence). Caller owns omission/quarantine policy and stage registration. Existing semantic/Markdown/default children remain independent.
- Original source-tree node ordinals, not publisher identifiers, prove provenance. The region root is visible, every mapped retained payload and direct parent edge matches source, and map indices are strictly ascending. Exact retained hidden nodes are admitted only as physical map members, never serialized as structural nodes, anchors, text or local metadata. No map means no invented region evidence.
- `structuralNodes` records source index, actual tag and role (paragraph, heading, list, list item, quotation, code, table, figure, caption, image). The primary Markdown remains the content projection; descriptors do not assert all source descendants were retained or duplicate image URLs/text. Source structural descriptors are not ownership classifications by themselves.
- `tables` records original table root, visible caption ordinals, physical source row groups and unique visible cell anchor node/row/group, declared spans, effective physical-row span, row/column and header evidence. Each source cell occurs once. Nested tables own distinct grids. `text` is retained visible source-node text, with explicit block/BR/HR/nested-grid boundaries, not a browser-computed layout or raw HTML serialization; `ownedTextComplete` means all relevant visible source text nodes were retained. Hidden or nested foreign text is never included.
- Geometry is `complete` only with every physical row/cell admitted and structurally assigned under the same source table. Missing/pruned/hidden rows/cells are `incomplete`, malformed explicit spans/overlap `ambiguous`, oversized geometry `bounded`; all omit coordinates and dimensions (null) while preserving known anchors and their visible retained text. Rowspan zero spans the remaining physical rows of its explicit row group; oversized declared row span clipped to physical rows has preserved declared and separately effective values. This is a physical source projection, not a claim of renderer layout, implicit phantom rows, computed CSS visibility, or accessibility header assignment.
- Region-local metadata only on independently classified, non-fallback typed `article` roots with explicit scope outside foreign typed/prose/reader ancestry: selected source-owned typed author/publication and explicit modification dates have value/rule/original source ordinal. Conflicting, hidden, unrepresented, foreign/prose or insufficient authority abstains. Publisher, canonical, language and document title remain independently determined by the existing source-level root pipeline, never borrowed from a discussion or invented as region metadata. An unclassified or discussion region has null local fields. Existing semantic child reply metadata is untouched.
- Caps: source parser/fact bounds; 8,192 structural descriptors/anchors, 256 tables, 4,096 grid columns and 262,144 slots, 64 KiB cell text and existing 2 MiB structured-section limit. Payloads/arrays are D-owned, no native backing references exposed.

## Review and measured iterations

| Candidate | Experiment / disposition |
|---|---|
| `f8ccf2a` | Initial source-grid projection with typed local metadata; parsed authored nested table/span, malformed/partial and map checks, 14 modules green. Independent review found text concatenation of block/BR content, whitespace-only explicit span incorrectly defaulting and unbound borrowed facts. |
| `32c6cd8` | Block/BR text boundary preservation and malformed explicit-span abstention; restricted borrowed facts function. Reviewer/verifier found D selective-import overload-set leak. |
| `1a96b17` | Trusted package function given distinct name; external selective-import compilation fails. Public overload only recomputes. 14 native suites. |
| `13003de` | Real dev compatibility mapping diagnostic: exact old retained trees included legitimate hidden mapped nodes, causing whole projection rejection on all table-rich maps despite no changed payload/parent edges. Allow physical exact remap, independently filter hidden source evidence; hidden/missing row/cell = incomplete. Native regression proves no hidden witness/grid/text emitted. |
| `c97c808` | Narrow same-contract nested-table/HR boundary repair; actual fixture preserves “Before After End”, with separate Nested cell in its own grid. 14 modules pass. No schema changes. |
| Evaluator `762c6f9` | Corresponding incomplete tables retain text multiset overlap but earn no coordinates. Native input cap aligned to default extraction stage (1 MiB); an earlier probe invoked the library's 64 KiB default and its zero-output measurement was invalid, discarded. Three authored evaluator tests pass (exact merged-cell provenance, incomplete/no coordinate credit, unrelated equal-count tables, duplicate anchor refusal). |

All runtime behavior is opt-in/additive. Independent parent integration review is required on exact source, not the ledger.

## Native aggregate evaluation (no final)

Commands build the actual D native parser, existing selection, Markdown and evidence projection; no synthetic Python extractor. The native probe's `selected-evidence` uses the same all-structural-opt-in ordinary legacy selector root and exact retained map as its baseline Markdown. `whole-diagnostic` maps all visible source nodes only as a diagnostic projection, never as editorial selection. The probe processes the same extraction raw-byte bound and reuses same options (including join controls) for root selection and rendering. The evaluator verifies sealed input bytes, independently annotated physical table anchors, and pairs corresponding tables by ordered content overlap, not count. No rows or URLs printed, only aggregate counts.

```sh
ldc2 -O2 -preview=dip1000 -Isource -i -of=/tmp/ownership-projection-probe \
  experiments/html_semantic/ownership_projection_probe.d \
  "$HOME/repos/scrubd/.dub/lexbor/liblexbor_static.a"
python experiments/html_semantic/evaluate_ownership_projection.py PRIVATE_MANIFEST \
  --expected-manifest-sha256 EXPECTED_SHA --partition dev \
  --probe /tmp/ownership-projection-probe
```

### Development (exact candidate)

| Cohort | Prior GFM corresponding / exact nonempty anchors | New selected evidence corresponding / exact nonempty anchors | Whole diagnostic corresponding / exact nonempty anchors |
|---|---:|---:|---:|
| Fresh 11 pages, 2 families, 9 tables | 0/9, 0/591 | 0/9, 0/591 | 9/9, 591/591 |
| Prior permitted 13 dev pages, 2 families, 5 tables | 4/5, 140/176 | 4/5, 140/176 | 5/5, 176/176 |

The prior dev source projection additionally preserves 169/205 exact source anchor/span/header records and 4/5 full source grids in the exact selected region. The corresponding whole diagnostic preserves 205/205 spans, 5/5 full grids (one unaligned extra table, not editorial). Fresh diagnostic preserves 598/598 source spans and 9/9 full grids. GFM has no span-equivalence encoding; do not turn these into a comparative GFM span recall claim. New selected projection does not repair primary selection on fresh development pages: the existing selector omitted all nine annotated tables; source map projection must not silently broaden editorial authority.

Fresh dev manifest hash `7967529c810fc5f7f028d007eb31d4313a7b0ca681643c57515982167f6c8c8f`, aggregate `237cde3a7c3e583a1f33963dd51da55e32a8cc53f60138ebf9119fa41b4e524b`. Prior dev manifest `8c4a9629116ed39778d2055ec346b010e6f262f1741d08feea73cd4bb916a25d`, aggregate `391d65eed747fd913ba355d5df8804da345ac99827c7759198c197a098f32593`.

### Independent validation (corpus owner, aggregate only)

The independent corpus owner ran repaired `13003de` against six pages from one publisher family, 17 labelled tables, 1,094 physical anchors and 1,078 nonempty source anchors (seal `7dbf8fc28572f7c1546b9173aa37bcefaa6bd38512959b774339945a0919e3f1`). Prior GFM emitted 36 tables, 17 corresponding, 153 exact coordinate anchors. New selected source evidence admitted 6/6 pages, 18 tables, 17 corresponding, 1,046 retained nonempty cells, with 18 unknown geometries because some source row/cell structural nodes were absent. Table correspondence F1 +32.992pp, position F1 -9.653pp because source coordinates explicitly abstained. Whole diagnostic projected 18 complete tables, 17 corresponding, 1,065/1,078 exact cells, 1,081/1,094 exact span/header anchors, 10 full exact grids. This is not a broad generalization claim: one publisher family and all mapped selected tables geometrically incomplete. Aggregate exact hash `18c6a6380b491209d73a1886cc199556ebc953704fe8452558de2e9a87c76d45` in independent corpus branch.

Final exact `c97c808` native projection only added nested-grid/HR boundary handling; corresponding incomplete cell text counts are measured separately from unknown coordinates. The corpus owner independently replayed the same sealed validation: 17/17 corresponding tables, 18 table outputs, 1,024/1,078 corresponding nonempty source-cell texts (same count as GFM), 1,046 retained nonempty outputs vs GFM 2,092; 18 unknown geometries, no coordinate credit. Whole diagnostic results and paired family intervals unchanged. Exact aggregate hash `af8d18f9706532b0affb7c7df7935a3dcb7b46c066c983f9cac26dc5e4a746bf` at corpus commit `f8aeb75`. Integrated region ownership is evaluated by the coordinator and must not treat whole diagnostic as accepted evidence.

## Convergence / next architectural boundary

The source-grid evidence implementation is independently useful and materially improves explicit table correspondence/anchor preservation without changing primary content. The major outstanding limitation is not more renderer span logic: prior selected regions omit complete structural rows/tables; broader source-owned editorial selection and source map completeness are owned by the region architecture lane. Real annotated header associations (`scope`, explicit `headers` ID edges), row-group accessibility semantics, colgroup/browser layout and independently labelled local article metadata from diverse typed scopes require additional annotation and explicit source authority (do not guess). Current projection cannot claim these semantics; do not add a larger table rendering or metadata rewrite on the limited observed data. Keep source grid evidence optional and preserve unknown geometry. No final-driven tuning.
