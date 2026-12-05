# Experimental semantic HTML splitting (v1)

The explicitly selected `html-semantic-split` stage is **not the default**
`extract` format or a replacement for `html-main-content-markdown`. It requires
raw HTML, parses once with the existing bounded parser, selects evidenced
regions, and renders each retained region with the existing Markdown renderer.
It emits a `StageDecision.split` even for one child. Downstream document-level
stages process the children independently; no child receives another child's
content or text fingerprint.

Example configuration for a directory or single file `run` invocation:

```json
{"version":3,"stages":[{"id":"semantic-v1","implementation":"html-semantic-split","options":{"discussion-policy":"retain"},"filters":[]}]}
```

Options: `charset` and `max-html-bytes` use the same parser contract as existing
HTML stages (1 MiB default, 8 MiB maximum configurable raw bytes).
`discussion-policy` accepts `retain` (stage default) or `omit`. Omit drops
both attached discussion and standalone forum children, not editorial
quotations; if no permitted region remains, the source is quarantined. The
explicitly configured stage retains visible source reply author/timestamp
evidence by default; **this is not a privacy guarantee or permission to
publish discussion**. Do not include raw private discussion data in logs,
public fixtures, unrestricted datasets or exported metadata. The optional
existing `pii-four-class` stage can run on each child after split, but
its content-report/mask/redact behavior does not redact previously attached
metadata (such as reply authors). Configure omission for workflows that cannot
retain discussion safely. Future public discussion publication needs a reviewed
PII policy for both content and metadata.

## Identity and bounds

Semantic regions are ordered by strictly increasing source-tree root ordinal.
Reply records likewise use increasing source-tree root ordinal; a parent
reference indexes an earlier reply within that thread. All source positions
refer to this parsed version, not durable DOM IDs. Child order is assigned by
the existing executor after option filtering, starting at zero. The output
name appends `.semantic-v1-<ordinal>-<kind>.md` to the parent's output name.
Names are presentation only. The actual identity is
`Document.derivedChild(parent, compiledStage.id, ordinal, outputName)`
and the existing event carries immediate parent ID, child ordinal and child
flag. Replay of the same source, job and bytes reproduces the same IDs and
content. Reordering/replacing logical regions, changing omit policy or changing
the selector may assign different meaning to an ordinal; callers must not
treat ordinal IDs as cross-version semantic equivalence. Use a versioned stage
instance ID and canonical job identity when comparing processing versions;
revision hashes bind the independently emitted child bytes, not source identity.

The stage checks at most 16 children, 512 total replies and 4 MiB of aggregate
Markdown plus newly written section payloads; author and timestamp evidence
has a per-field 512-byte cap, and each normalized reply body a 64 KiB cap,
never silently truncated. Existing HTML parser,
Markdown output and document metadata caps still apply. Invalid order,
duplicate roots, forward/self reply references, malformed input, limits and
metadata conflicts quarantine the entire root before emitting any children.
Prior metadata is retained unchanged (its original provenance remains),
and not claimed as independently observed on each child. Put content-bound
annotations after, rather than before, splitting. Metadata inherited from a
root can refer to the root (e.g., editorial title or authors); it must not
be interpreted as a discussion author claim.

On selector abstention without limit exhaustion or explicit discussion
evidence, the stage may use the existing conservative main content Markdown
selector and emit a single `other` child. Its section explicitly marks
`compatibility-fallback`, not a verified article. No fallback is allowed on selector overflow. The stage itself never invokes
legacy fallback following a detected discussion boundary; the semantic selector
may separately emit an explicitly marked legacy region only when its exact
source-node provenance proves disjointness from every recognized discussion
and already emitted region (and hidden nodes are excluded). It uses the same
root Markdown renderer and section normalization as legacy. A valid legacy
structured-data fallback carries no DOM root ordinal. If no selector safely
returns content, the root is quarantined.

Child metadata uses extension key `semantic-document-kind` (one of
`article`, `discussion`, `forum`, `other`, `documentation`, `listing`) and structured section
`semantic-document:v1`, a fixed-field-order JSON object with `version`,
`kind`, `sourceRoot` (nullable), `selection` (`semantic` or
`compatibility-fallback`), `kindEvidence` and `replies`. Kind evidence is
`structural-inference` for typed regions (a heuristic, not an authoritative
document classification or inferred author/date claim) and
`unclassified-compatibility` for `other`. Each reply includes
`sourceRoot`, `parentReply` (nullable zero-based index), `author` and
`timestamp` (nullable strings; supplied visible evidence only), plus nullable
`authorSource`, `timestampSource` and `bodySource` source-node ordinal provenance.
Body source is nullable when no unique explicit retained body root is
independently evidenced; whole-reply replay remains available. `body` (nullable normalized visible
reply-owned plain text, excluding nested replies and author/timestamp fields).
The body field permits independent reply replay without the original HTML;
Markdown is retained as the primary discussion content.

For multiple independently evidenced article regions only, each article
may include `articleEvidence`: separate nullable `title`, `author`,
`publishedDate` and `modifiedDate` fields, each containing the value,
existing metadata rule (or literal unique visible `h1`) and the original
`sourceNode` ordinal. This scans the exact retained child tree, not the
whole parent, and declines conflicting, invalid or contextual inline
prose/quote evidence. It does not overwrite inherited source metadata or
create a title/author/date for discussion. The existing metadata extractor
supports explicit scoped publication dates. The opt-in multi-article path
additionally accepts explicit `time itemprop=dateModified datetime=...`
under its owned typed article scope, using the existing strict date
validator; conflicting or invalid evidence is null and never converted
into publication. No default metadata selector changes.

Source locator remains unchanged, and existing rights metadata/extension
fields remain unchanged. Existing pure `domain.source_rights` policy takes
caller-supplied derived-artifact relations; the split event provides the actual
parent and child IDs needed to register them. The stage does not grant any
rights or claim to create a persistent rights graph. A consuming system must
register the derived relationships, retain access controls, and propagate
takedown/retention across reachable child artifacts.

## Executor and sink compatibility

- V3 linear job executor preserves split lineage through later maps and
  quarantine, and nested generic splitting derives from the immediate parent.
  The semantic stage itself cannot be applied to its own Markdown output.
- V3 local-file/directory `run`: uses the existing child output names,
  collision preflight and atomic per-file writes. The bounded local worker
  coordination/runner already processes ordered root-event batches. Normal
  runs refuse existing derived destinations; `--manifest` (manifest v2)
  and `--error-journal` (failure journal v3) local routes share the existing
  root event ledger for intent/commit/retry. Authored CLI probes verify both
  replay routes and a separately compiled harness interrupts after the first
  published child, then requires an explicit retry. Per-file atomicity is
  **not multi-child publication atomicity** if later I/O fails. No changes to
  the publication contract.
- JSONL field-map execution rejects any child event (even a single child)
  as unsupported fanout in `effects.jsonl_job.checkedOutcome`; do not use
  this experimental stage in an inline field transformation.
- Terminal side-output producers (e.g. `document-metadata-publish`,
  `html-metadata`) are still rejected at compilation after a may-split
  stage by the existing compiler safety rule. A producer before split is
  rejected because it would not be terminal. The structured reply section
  is accessible in the library's in-memory events; the CLI does not publish
  it as a per-child metadata sidecar. A separate child-scoped publication
  contract with failure, identity and atomicity review would be needed.
- `html-metadata-annotate` is an HTML-preserving inline metadata stage that
  can precede split. `similarity-signature-annotate`, `pii-four-class` and
  other one-to-one, no-terminal-side-output stages may follow, subject to
  their own contracts/caps. Do not assume inline metadata is written to
  standard output or exported as a sidecar.
- V4 dispatch is **not split-compatible**. Common-stage compilation uses
  the linear compiler, but the actual dispatch executor admits exactly one
  terminal event and no child identity (even a singleton split is refused).
  A fixture-only raw HTML extractor test exercises both rejections through
  the real `runDispatchJobV1` path; no route was added. The shipped plain-text
  extractor does not accept the HTML outcome; an HTML pass action bypasses
  common processing and writes original bytes. Both behaviors are covered by
  authored CLI probes. A future fanout-aware v4 would need a separate plan,
  record, root-decision and durable event contract, not a removed guard.
- Corpus prune workflows requiring metadata sidecar publication cannot
  compose it after split with the current guard. The existing binary shard
  v1/overlay formats carry source-only IDs and cannot represent derived
  child identity without a separately versioned format and readers.
- No network/durable remote worker executing these compiled plans currently
  ships in this repository; the JetStream experiment is a separately scoped
  transport capability probe, not a dispatch worker. No remote queue,
  distributed lease or object-storage publication contract is modified or
  proven by this local test.
- Structured chunking remains a separate document transformation. The pure
  `chunkStructured` library accepts each actual semantic child ID and a
  caller-supplied span tree over child bytes, with its own 1 MiB input cap.
  Tests pass the child's exact SHA-256 revision, split each independently
  using a simple whole-document span, verify byte reconstruction and
  `encodeChunkJsonl`/decode round-trip of the child's identity. This does
  not infer HTML paragraph/page hierarchy, write a data shard or add a CLI
  structured chunk stage.

This is a versioned experiment, not a change to the default extraction or
production routing contracts.
