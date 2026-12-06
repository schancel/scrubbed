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

## CLI JSONL split-fanout and per-child sidecar transport

To emit split children together with per-child `document-metadata:v2` sidecars
from the `scrubbed` CLI without linking the D library, opt in to bounded
split-fanout JSONL mode with `--jsonl-split-fanout`:

```sh
scrubbed run --input - --output - \
  --sidecar-output /path/to/sidecar.jsonl \
  --jsonl-fields html \
  --jsonl-split-fanout \
  --max-jsonl-children-per-record 64 \
  --dataset-namespace fairgazette --source-key batch-001 \
  --max-jsonl-line-bytes 4194304 \
  --max-jsonl-output-bytes 1048576 \
  --max-jsonl-sidecar-bytes 67108864 \
  --stage own=html-ownership-split \
  --stage-option annotate-source-metadata=boolean:true \
  --stage-option owned-editorial=boolean:true \
  --stage-option include-alternates=boolean:true \
  --stage-option include-region-evidence=boolean:true \
  --stage-option include-discussion-graph=boolean:true \
  --stage publish=document-metadata-publish
```

### Wire contract

- **Default behavior unchanged**: without `--jsonl-split-fanout`, splitting
  stages still fail JSONL mode with `unsupportedFanout` (exit 1) and
  `document-metadata-publish` after a splitting stage is still rejected at
  compile time (exit 2).
- **Single selected field & reserved identity keys**: `--jsonl-split-fanout`
  requires exactly one `--jsonl-fields` entry, which must not collide with
  `documentId`, `parentId`, or `childOrdinal`. Any input JSONL object that
  already contains a top-level `documentId`, `parentId`, or `childOrdinal` key
  is atomically quarantined (`reservedIdentityFieldCollision`) rather than
  overwriting user fields. `--jsonl-meta-field` and `--jsonl-on-quarantine` are
  unavailable in this mode.
- **Per-child stdout JSONL**: one JSONL line per emitted child in ascending
  `childOrdinal` order (`0, 1, ...`). Untouched top-level fields from the root
  JSON object are preserved, the selected field holds the child's transformed
  content, and child identity is attached as:
  - `documentId`: child `DocumentId` (`doc:v1:...`)
  - `parentId`: root record `DocumentId` (`doc:v1:...`)
  - `childOrdinal`: 0-based integer child ordinal
- **Per-child `document-metadata:v2` sidecar**: when `document-metadata-publish`
  is the terminal stage and `--sidecar-output FILE` is supplied, one
  `document-metadata:v2` JSON object line is written per emitted child in the
  exact same order as stdout, carrying its structured sections
  (`semantic-document:v1`, `ownership-region:v1`,
  `alternate-representations:v1` on primary children, `discussion-graph:v1` on
  reader/discussion children) plus matching `documentId`, `parentId`, and
  `childOrdinal`.
- **Atomic per-root quarantine**: every child stdout line and every child
  sidecar record for a root input record is buffered and checked against
  `--max-jsonl-children-per-record` (default 64), `--max-jsonl-output-bytes`,
  and remaining `--max-jsonl-sidecar-bytes` before any byte is written for that
  root. If a root record is quarantined/rejected/errors in a stage, exceeds the
  child cap, or overflows the output or sidecar byte caps on any child, **zero**
  stdout lines and **zero** sidecar lines are emitted for that root, a
  diagnostic is logged to stderr, and processing continues with the next root
  record.
- **Exit codes**: exit `0` when the stream completes to EOF and stdout/sidecar
  are committed (including when individual roots were atomically quarantined);
  exit `1` on fatal I/O or JSONL framing failure (sidecar is aborted and not
  committed); exit `2` on invalid CLI invocation or job plan.
