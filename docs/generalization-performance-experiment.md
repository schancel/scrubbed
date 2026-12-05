# Ownership generalization: native resource experiment

Research lane G; experimental-only, no release/default switch. Immutable
architecture evidence reference `5eb24db6abfe59112c043c47b4f8d6ea3fa6ca49`
has the prior frozen `b5747bf` runtime; source equality verified. Older
sequential metadata/discussion reference `c8be4df03e4064805eea87a62df5916d1b2da1fd`.
Only previously approved *development* material and separately admitted
fresh development is used by performance probes. Sealed validation and
final are not inspected. All published evidence is aggregate only.

## R0: remeasure reference on historical development

Use existing exact-archive V3 executor campaign (`parallel_resource_campaign.py`)
and independent summary/instrumentation parity verifier. Same 105 selected
historical development pages as previous campaign, one cycle per trial, six
balanced repetitions, one/four workers; 9,450 timed attempts each ordinary and
counted, 18,900 total. Actual ordinary p50/p95 and throughput including verifier;
host highly contended by concurrent extraction experiments and builds.

| Mode | p50 ms 1/4 workers | p95 ms 1/4 workers | docs/s 1/4 workers | peak RSS MiB 1/4 workers | parser entries / 105 attempts |
|---|---:|---:|---:|---:|---:|
| Sequential metadata then discussion | 1.399/1.749 | 18.041/82.976 | 240/259 | 83/122 | 184 |
| Shared parse, no additional evidence options | 0.955/1.260 | 12.372/50.931 | 308/388 | 78/116 | 92 |
| All architecture flags | 1.163/1.535 | 18.337/83.899 | 207/248 | 79/116 | 92 |

Four-worker p95 values are inflated relative to the prior, less contended
run. Do not interpret them as stable absolute costs or cross-session speed
regressions. Matched same-block ratios are preferable. 13 pre-parse guards
account for fewer eligible parser entries than attempts; exactly one parse
per eligible architectural input, two sequential. Full ordinary/counted
event identities match per mode, including failed payloads; this is not an
assertion of equivalent output between the full architecture and sequential
reference. Evidence:
`gen-resource-historical-{normal,counted}.jsonl` and
`gen-resource-historical-parity.json`.

## R1: eliminate repeated selected-subtree projection

Hypothesis from prior profile + source inspection: when an opt-in ownership
path renders a legacy primary then needs its source map for supporting region
evidence, it traverses/prunes/copies the retained subtree twice in addition
to the selector's own scoring/retained text work. Both public projection paths
rebuild sibling and consent indexes. Protected alternate routing separately
also needs this mapping for strict ownership validation. No change to
selection thresholds, ownership, fallback or protected admission is warranted.

Isolated runtime candidate `91e22088e9520116c8f06814cbb4210390926c48` adds
a package-only mapped companion using a single existing
`selectedContentTreeWithSourceNodes` pass for Markdown plus source projection.
Render normalization adapts only node names on a shallow local copy; the
returned mapping/tree retains the original names, structure and attributes.
No default caller requests the mapping. Protected reroute candidate map
retains exact accepted source ordinals once translated from the projected
tree; ordinary mapped results translate only at the existing stage boundary.
No attempt to skip the primary selector entirely when owned editorial
regions are available; that would risk changing existing limit/quarantine
and reroute decisions.

Proof before resource acceptance: targeted 47 native modules passed (all
three selector modes, renderer options, source ordinal/section retention,
structured and abstained outputs, existing protected-route positive/negative
tests). A dedicated compiler front-end diagnostic collects only counts for
five exact private/public main-content function identities on one worker,
without source code counter instrumentation or timing claims. Unlike sampled
wall stacks, these source-level counters measure actual function entry.
Ordinary event digest parity is required against the exact same mode and
cohort. The probe also executes an untimed initial verification pass, so
counts include two visits per development input.

Matched ordinary and counted campaigns and compiler profile are pending.
