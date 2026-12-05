# Ownership-first architecture experiment ledger

Base `c8be4df03e4064805eea87a62df5916d1b2da1fd` (#671, unmerged). Legacy reference `9781f21`; preserved default selector. Explicit experimental V3 stage only; no release or production changes. Source parse and semantic flat facts remain stage-owned, borrowed const views to pure consumers. Emitted evidence and children must independently own durable bytes; source ordinals only valid for this capture. No final access until exact review freeze.

| Lane | Exclusive scope | Interface |
|---|---|---|
| A arch_analysis | additive analysis, metadata from-tree helper | borrowed HtmlTree/SemanticAnalysis, exact prior metadata stage provenance |
| B arch_regions | html_owned_regions | OwnedEditorialProjection (SemanticRegion, roots, descriptors), strict fallback |
| C arch_alternates | html_alternate_representations | bounded separate alternate evidence, no automatic replacement |
| D arch_discussion | discussion graph and block extraction | DiscussionGraphV1 with explicit source topology/metadata |
| E arch_projection | html_ownership_projection | additive ownership-region:v1, source map and actual table grid |
| F arch_corpus | independent fresh corpus/labels/evaluation | domain/family seals, blinded development/validation, one-shot final |
| G arch_perf | actual runtime resource/compatibility probes | native parse/GC/ownership/CLI, no runtime edits |
| coordinator | integration stage registration, final review | additive fused metadata/ownership split, exact default/reference paths |

All lanes isolated at /tmp/scrubd-arch-<lane>; shared contract negotiated before edits. Source authority independent of role/classification; unknown remains unknown. Alternate text stays separate from article fingerprints. Each meaningful round measured before selection; preserve rejected trials. Prior final cohorts consumed; no final case reuse. See goal file for full specification.

Tracker [#672](https://github.com/schancel/scrubbed/issues/672). Initial fused runtime `bc2bc68`, shared analysis/helper `c043545`, test seam `3e62950`; existing paths untouched except reuse of exact same from-tree metadata helper. Analysis micro-ablation 60 dev inputs, 360 attempts/path, native calls 576→288, exact metadata/facts parity, D GC bytes -46.2%. Actual registered stage resource ablation pending.
