# Experimental ownership-first HTML split (V3)

Explicit experimental stage `html-ownership-split`. Existing extractors and
registry keys remain unchanged; the default is not switched. Use a distinct
compiled stage instance/version in downstream identity and configuration.

```json
{"version":3,"stages":[{"id":"ownership-v1","implementation":"html-ownership-split","options":{"annotate-source-metadata":true,"owned-editorial":true,"include-alternates":true,"include-region-evidence":true,"include-discussion-graph":true},"filters":[]}]}
```

All five features default false. Shared parser/facts are stage-owned; the
no-feature option uses mature independent split projection with new producer
and child lineage. `charset`, `max-html-bytes`, and existing optional GFM
headerless/spans/join controls are supported. `source-url-from-record-key` and
`include-source-identity` require `annotate-source-metadata:true`.

- `annotate-source-metadata`: extracts source metadata from the same raw parse
  before splitting; metadata fields retain the existing annotation algorithm's
  provenance and are not reader author/posted evidence. Unlike two sequential
  stages, a fused quarantine is atomic and does **not** commit the annotation
  on the failed event. Successful emitted content/metadata values are paired
  against the sequential reference, not lineage IDs or failure-state metadata.
- `owned-editorial`: conservative explicit article-owner expansion of retained
  primary content with independently retained supporting figures/tables. If
  no provable expansion exists, keep the mature compatibility selector. Source
  role is not ownership; no score alone authorizes expansion.
- `include-region-evidence`: additive `ownership-region:v1` section on each
  output: exact mapped source structural nodes, cell anchors and declared span
  evidence, geometry only if complete, local explicit metadata with provenance.
  Unknown source map/invalid map/limits are explicit status; editorial content
  is not dropped merely because evidence abstains. Visible text without known
  coordinates remains useful, not proof of a complete source grid.
- `include-alternates`: additive `alternate-representations:v1` on the primary
  child only. Verbatim parser-observed inert source strings, source node/original
  article containment, paragraph-text witness matches, complement byte ranges
  of matched paragraph spans. Matches do not prove markup equivalence; unique
  links or information can exist inside matched spans. Never render/evaluate
  raw alternate markup; no automatic content merging. On forum-only/abstaining
  sources with no primary carrier, document-level alternate-only fanout is not
  implemented. The old fallback remains available.
- `include-discussion-graph`: independent source-owned discussion architecture
  on the explicit new path and additive `discussion-graph:v1` on reader/forum
  children only. Ordered reply vertices, explicit parent evidence, original
  retained body and separately evidenced body/outside-body text, source IDs
  only when globally unique, source-owned author/posted/modified fields with
  explicit metadata nodes. Invalid/over-limit graph reports status, not guessed
  values. Legacy `semantic-document:v1` reply wire unchanged.

## Protected alternate routing (combined-only)

When both owned-editorial and alternate evidence are enabled, a prior winner
that is itself an explicitly proven hidden readonly republish control may be
excluded only after successful complete encoding of that record and exact
explicit article containment. The rerouted retained primary must be proven
within the same nearest owner, with substantive visible non-link text and
strict source mapping. Only empty structural shells on the recorded control
ancestry, with known structural attributes and no other contentful children,
may also be excluded; any independent sibling or unknown attribute prevents
that pruning. The exact raw control remains inert in the alternate section.
`routing.excludedControl`, `routing.excludedShellRoot`, and
`routing.replacementOwnerRoot` record the decision. If the complete split
cannot commit, retry once without the protected exclusion; no silent partial
output. Similarity alone never proves source ownership or licenses deletion.

## Bounds, compatibility and deployment

New children carry existing `semantic-document-kind` / `semantic-document:v1`
with new producer key and `.ownership-v1-<ordinal>-<kind>.md` names. Derived
`child:v1:` IDs depend only on `(parentId, stageId, ordinal)` and do not encode
the option profile; consumers MUST key caches and deduplication on
`(producerCommit/version, profile/options, childId)`. Source
ordinals identify one parsed capture only, not stable DOM or publisher IDs.
Existing V3 lineage, atomic fanout, cancellation, manifest/journal, malformed
input and JSONL/V4/terminal restrictions apply. The 4 structured section cap
is respected by attaching alternate evidence only to primary and graph only
to reader children; small measurement section room reserved in evidence budgets.
Existing root metadata/section conflicts may quarantine atomically. No new
public consumer is implicitly authorized by a matching section name;
FairGazette's previous strict admission rejects the new stage producer until
separately reviewed and adopted. No production changes or release in this
experiment.
