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

Historical R1 campaign: 105-page development cohort, six balanced repetitions,
six modes, one/four workers; 18,900 ordinary and 18,900 instrumented timed
attempts. Full exact event digests (including output lineage, IDs, emitted
and failed metadata, side-effect-free replay, bytes) and event totals match
across candidate/reference at both worker counts:
`gen-resource-mapped-historical-refactor-parity.json`. Ordinary/counted
runtime parity also verified.

| Same-profile candidate/reference | Matched ordinary p95 ratio 1/4 | Matched throughput ratio 1/4 | Matched stage GC bytes/doc ratio 1/4 | Counted D GC alloc request ratio 1 worker |
|---|---:|---:|---:|---:|
| Full architecture | .825/.981 | 1.206/1.109 | .996/.995 | .991 |
| Region-only | 1.016/1.022 | .907/.901 | .996/.988 | .988 |
| Fused control (no map) | 1.102/1.013 | .923/1.054 | 1.000/1.002 | 1.000 |

Absolute p95 and wall throughput highly variable because other workers were
active. Full improves in this session, region throughput worsens, and the
unchanged fused control itself varies around parity. Do not claim a uniform
speed improvement. Native parse counts remain exactly the same for every
same-stage pair (92/105); counted D GC requests decrease ~0.9% full, ~1.2%
region-only, unchanged fused one-worker control.

Compiler front-end counters, exact independent native run on 105 inputs
twice (preflight verification plus one-worker timed pass). Full ordinary
event digests of these separately instrumented binaries match the ordinary
campaign; invocation counts are not elapsed time, allocation counts or
sampled partial stacks.

| Tracked function | Full prior→candidate | Region-only prior→candidate | Fused prior→candidate |
|---|---:|---:|---:|
| selectedContentTreeWithSiblings | 748→614 | 474→332 | 332→332 |
| linkSiblings | 656→522 | 428→286 | 286→286 |
| consentOverlayIndex | 736→602 | 468→326 | 326→326 |
| selectedContentTree | 144→0 | 142→0 | 142→142 |
| selectedContentTreeWithSourceNodes | 222→232 | 142→142 | 0→0 |

Actual selection-projection calls drop 134 (full) or 142 (region-only), a
~18–30% reduction in calls to the retained-subtree pruning function across
that mode. Map entry count increases slightly for full because the mapped
primary may be discarded when a separate independently owned region wins;
this is the bounded tradeoff. The fused control is completely unchanged.
Evidence: `gen-resource-mapped-historical-profile.json` and companion
normal/counted/refactor parity files.

Independent fresh development replication on all 34 admitted captures (20
medium, 14 small), eight modes/eight complete balanced repetitions. 10,880
ordinary + 10,880 counted timed attempts. Complete event identities match
all four same-stage comparisons, both worker counts, both binary types.

| Fresh same-profile candidate/reference | Matched p95 ratio 1/4 | Matched throughput ratio 1/4 | Matched GC bytes/doc ratio 1/4 | GC alloc requests ratio 1 worker |
|---|---:|---:|---:|---:|
| Full architecture | 1.050/.656 | .950/1.160 | .979/.985 | .994 |
| Region-only | 1.038/1.458 | 1.015/.890 | .980/.964 | .992 |
| Fused no-map control | 1.124/1.223 | .925/.943 | 1.000/.991 | 1.000 |
| Full explicit source/render | .946/1.113 | .982/.980 | .975/.968 | .994 |

Compiler entry counts on both fresh passes across 34 selected documents:

| Tracked function | Full + full-source prior→candidate | Region-only prior→candidate | Fused prior→candidate |
|---|---:|---:|---:|
| selectedContentTreeWithSiblings | 268→208 | 184→124 | 124→124 |
| linkSiblings | 260→200 | 180→120 | 120→120 |
| consentOverlayIndex | 264→204 | 182→122 | 122→122 |
| selectedContentTree | 60→0 | 60→0 | 60→60 |
| selectedContentTreeWithSourceNodes | 80→80 | 60→60 | 0→0 |

Replicated source-level reduction (22–33% fewer actual projection/index
calls), ~1.5–3.6% lower matched ordinary stage GC allocation bytes/document
and exact event parity support accepting the small mapped helper after
independent review. Tail wall latency remains contended/noisy; region-only
4-worker p95 was worse, but the unchanged fused control also showed 22%
tail increase. No universal wall speed improvement is claimed. There is no
basis for a larger scoring/cache/allocator rewrite from these results.
Evidence: `gen-resource-mapped-fresh-{normal,counted}.jsonl`,
`gen-resource-mapped-fresh-profile.json`, and
`gen-resource-mapped-fresh-parity.json`.

Exact correction `757259f262f3a908df0baf6dcedcd7ea8eb6fb9b` addresses the
independently reproduced internal helper issue where an out map could remain
populated if Markdown rendering throws its output bound. Actual admitted
synthetic 3.6MB article with 600,000 repeated escaped words reaches the
renderer bound; regression failed before at empty-map assertion, passed
after scope(failure) clear (47/47 targeted native modules). Production
quarantine was already atomic. On all 34 fresh development captures,
2,720 ordinary + 2,720 counted attempts across same-stage full and
region-only reference/corrected profiles preserve complete event identity
and totals, both worker counts; no quality behavior change.
Evidence: `gen-resource-map-correction-{normal,counted,parity}.*`.

## R2: reuse selector-owned sibling/consent indexes

Hypothesis: the accepted R1 path still rebuilds sibling and consent
indexes to generate mapped final projection, even though the same internal
legacy selector owns those exact indexes while evaluating its actual
winner. The proposed package-only mapped companion routes through the
existing selection core; at each of the two selected DOM return points,
it materializes the winning subtree with the original sibling/consent
arrays. No attempt to reuse a speculative candidate's subtree or mask:
final selection and pruning semantics remain unchanged. Public/default
callers pass no map and must not regress. The already-authored R1
structured fallback, abstention, renderer-limit and stage fidelity tests
continue to apply; additionally, target the generic short-winner recovery
early selected return independently so its mapping cannot be omitted.
Measure actual full event parity, compiler invocation counts and fresh
same-stage resource cost before deciding; if no practical gain or contract
complexity outweighs it, preserve rejection and retain R1 alone.

## Exact generalization mode harness

The final cost campaign does not silently enable every experimental route.
Each specific stage alias supplies the precise registered V3 prerequisites;
the combined mask aliases `ownership-gen-all-MASK` and
`ownership-gen-source-MASK` enable all five previously experimental
architecture options plus only the separately accepted new flags. Source
variant also enables explicit source identity and all renderer options.
Bit assignments (decimal): 1 fragmented editorial, 2 table-header repair,
4 alternate discovery, 8 discussion discovery, 16 metadata reconciliation,
32 unclassified editorial, 64 document support, 128 primary-column
support (requires bit64), 256 structured alternate (requires only the
existing include-alternates option, independent of bit4). Mask0 is exact
prior full profile; D runtime and
Python admission checks enforce these finite bounds. Unsupported stage
options fail through actual compileJob, not fallback. The final mask is
chosen by coordinator after independent quality/review evidence.

The exact local authored gate runner builds runtime from an immutable Git
archive, not a mutable worker checkout. It separately compiles ordinary,
counted, native evidence/MinHash and release-shaped CLI/manifest-hook
binaries; pins tool/fixture source hashes and checks each gate. Harness
preflight against corrected R1 `757259f` with mask0 passed 30 resource tests
(no skips), five real native evidence configurations, and six actual
CLI configurations including manifest crash after first child/replay and
terminal, JSONL, V4 and collision refusals. Zero-mask alias outputs match
prior profile digests in actual native executor. This is preflight proof,
not evidence about future generalized flags; final gates must rerun exact
accepted runtime and mask. Evidence: `gen-resource-native-preflight.json`.

R2a `5a41a4c53d1a80cb99205af109f4aa71d9f6591c`: targeted all
47 native modules pass, including a real generic short-winner early
recovery (top candidate 84 bytes, untyped and zero-keyword winner) and
exact mapped versus separate projection, precision abstention reset.
Fresh cohort now all 43 separately approved development captures; 13,760
ordinary and 13,760 counted timed attempts across full, full-source,
region-only and fused-control same-path comparisons. Every whole emitted
and failed event digest and total identical.

| Mode candidate/reference | Matched p95 ratio 1/4 | Throughput ratio 1/4 | GC bytes/doc ratio 1/4 | Ordinary RSS ratio 1/4 |
|---|---:|---:|---:|---:|
| Full | 1.136/1.039 | .954/1.028 | .988/.983 | 1.486/1.138 |
| Region-only | 1.049/.702 | .937/1.240 | .973/.991 | 1.025/.971 |
| Fused control | 1.003/.916 | .985/1.010 | 1.000/1.003 | .995/.998 |
| Explicit full-source | .891/1.142 | 1.086/.892 | .982/.981 | 1.006/1.009 |

Compiler direct counts, 43 documents twice, verify ordinary event identity:
full and full-source sibling links 282→204, consent indexes 286→208;
region-only sibling 156→78, consent 158→80. Exact final retained subtree
pruning calls unchanged (290 full; 160 region), as intended. Fused has no
changes to any tracked entry. Counted GC allocation requests change only
~0.1%, consistent with avoiding three whole-document arrays but preserving
substantive projection/attribute work.

**Reject R2a as-is:** ordinary full-profile peak RSS shows a repeatable
material adverse shift within this session (all eight single-worker
reference trials 34–36 MiB vs candidate 52–53 MiB). The separately
instrumented run's full reference itself consumed ~52 MiB; full-source
ordinary and counted profiles were near parity. This is not evidence of
a universally higher RSS or a proved root cause. It does establish an
unnecessary risk absent a quality gain. The plausible lifetime issue is
constructing the final mapped subtree inside the selector while scoring
arrays still live, instead of after the original selection returns. R2b
`68fa1be12d783d4ece6d6a21a0f959afc405aa0e` returns only the private
sibling/consent index slices from selected paths and materializes the map
after the selector returns, retaining no scoring or speculative trees.
Targeted 47 modules pass; matched fresh remeasurement in progress.
Preserve R2a evidence `gen-resource-r2a-{normal,counted,parity,profile}.*`.

R2b `68fa1be` matched fresh 43-page remeasurement finished: another
13,760 ordinary + 13,760 counted attempts, full event digests and totals
exact for all eight candidate/reference worker-modes. Compiler counts
replicate the same 78 fewer sibling/consent index builds (full and region),
same retained pruning counts, exact ordinary event parity.

| R2b candidate/reference | Matched p95 ratio 1/4 | Throughput ratio 1/4 | GC bytes/doc ratio 1/4 | Ordinary RSS ratio 1/4 |
|---|---:|---:|---:|---:|
| Full | .986/.976 | 1.059/1.077 | .986/.987 | 1.482/1.097 |
| Region-only | .999/.992 | 1.007/1.000 | .973/.979 | 1.020/1.005 |
| Fused control | .978/1.035 | .999/.987 | 1.000/1.000 | .992/1.009 |
| Full-source | .954/1.063 | 1.002/.997 | .982/.985 | 1.004/.980 |

Despite removing overlap with temporary scoring arrays, the full ordinary
RSS shift replicates: baseline median 35.7 MiB vs candidate 52.5 MiB
(single worker). Full ordinary GC cycles 7→4, lower total stage GC
allocation, but higher peak RSS. Counted instrumentation also shifts the
baseline full GC behavior (~52.4 MiB both); full-source ordinary profiles
are near-parity. The exact causal GC threshold is not proven; ordinary
adverse resource behavior is sufficiently replicated to reject a
pure-perf change. No quality benefit from R2, and no allocator rewrite
or runtime GC policy change justified. Coordinator decision: retain
only R1 + failure reset, do not integrate R2a or R2b. Rejected source
branches `experiment/gen-perf-r2a-rejected` and
`experiment/gen-perf-r2b-rejected`; evidence
`gen-resource-r2b-{normal,counted,parity,profile}.*` retained separately.
This is a concrete resource/architecture boundary rather than arbitrarily
counting administrative rounds as convergence.

The executable final campaign planner reserves three bounded balanced mode
groups: (1) core previous sequential/fused/full, candidate old-option
profiles, and candidate exact combined mask, both ordinary and explicit
source/render; (2) accepted editorial/region/support individual options
against identical candidate prerequisite profiles; (3) accepted
alternate/discussion/metadata individual options against identical
candidate prerequisite profiles. Each group rotates every mode through
every position once (one and four workers; same cohort and stage options;
separate ordinary and counted binaries). Prior-profile complete event
parity is an additional required gate; if it fails, the complete evidence
is retained with a failure receipt, never a success marker. The plan
also runs exact same-stage compiler counts and ordinary-sampled wall-stack
profiles for core modes, with preflight event digest parity and toolchain/
probe identity; allocator/copy stack observations remain approximate,
not actual total copy calls or bytes.

Typical invocation after coordinator freezes exact runtime and mask:
```sh
python3 experiments/html_semantic/run_generalization_resource_campaign.py "$DEV_EDITORIAL" \
  --mixed "$DEV_ADDITIONAL" --repo "$REPO" --lexbor "$LEXBOR_ARCHIVE" \
  --prior c8be4df03e4064805eea87a62df5916d1b2da1fd \
  --reference 5eb24db6abfe59112c043c47b4f8d6ea3fa6ca49 \
  --candidate "$FROZEN_RUNTIME" --mask "$FROZEN_FLAGS_MASK" --output-dir "$NEW_EVIDENCE_DIR" \
  --profiles --profile-runtime "$LLVM_PROFILE_RUNTIME" --llvm-profdata "$LLVM_PROFDATA"
python3 experiments/html_semantic/generalization_native_gates.py "$FROZEN_RUNTIME" \
  --repo "$REPO" --lexbor "$LEXBOR_ARCHIVE" --generalized-mask "$FROZEN_FLAGS_MASK"
```
No final or validation corpus is admitted by these resource/gate tools;
all benchmark manifests must be explicit dev-only, authored checks use
synthetic fixtures exclusively.

## Provisional integrated stage preflight (not final)

Exact provisional integration `ca2f64c` with mask495 (all enabled candidate
flags except metadata) passed combined actual native ownership, MinHash,
metadata invariance, cancellation, atomic failure, malformed second input and
backing-lifetime proof. Separate actual registered-stage positive probe
requires affirmative evidence of each enabled option, not simply a compiled
job or nonempty content: exact four independently owned editorial fragments
and role; restored same-table header/grid; exact declared widget payload and
canonical structured alternate separate from primary; conventional forum
bodies/author/posted role; document and primary-column support table grids
with unrelated notes excluded. Every positive contrasted against the relevant
prior prerequisite profile, including author/time unknown and editorial
invariance where applicable. All eight positive assertions passed.

On 43 fresh dev captures, 7,740 ordinary timed attempts on this provisional
runtime: prior-old full and full-source complete event identities exactly
match #673 at one/four workers. Generalized vs candidate prior-option full
matched ordinary p95 ratio 1.08/1.21, stage GC bytes/doc ratio 1.32/1.31;
explicit source variant 1.18/1.08 and 1.32/1.32. Quality-induced content
digest differences are intentionally not normalized away. These are
prospective measurements, not final accepted costs.

Newer exact provisional `9f05e5f` with all mask511 passed all nine authored
actual stage positives, adding explicit reconciled Chinese title, author,
published and modified times, publisher, canonical and declared language;
original source-stage provenance and editorial bytes remain unchanged.
Evidence: `gen-resource-provisional-ca2-{positive,ownership,normal,old-parity}.*`
and `gen-resource-provisional-meta-positive.json`. No final data used.

Full provisional `ca2f64c` mask495 native gate runner passed 34/34 resource
tests (no skips), six actual native compatibility profiles, all eight
enabled source-positive fixtures, and seven actual release-shaped CLI
profiles including the separately compiled ManifestCliHarness crash/retry.
Latest `a61baf8` candidate after the editorial guard (preserve every
legacy-renderable source node) still passes all nine actual positive
stage checks at mask511. These remain prospective gates; final exact
runtime must be independently frozen and rerun. Evidence:
`gen-resource-provisional-ca2-native-gates.json` and
`gen-resource-provisional-latest-positive.json`.

## Frozen candidate native gates

Exact reviewed runtime `b34b951037d4b382ec0486130d827344b183014a` and
all nine opt-in evaluation flags (mask511). Immutable harness
`16f21ca6b682f7967c9d474ffe4193cce1fc16d4`.
Actual native/CLI gates completed successfully:
- 34/34 ordinary/count-instrumented resource regression and harness tests,
  no skips.
- Six real native source ownership/metadata/MinHash configurations,
  including full generalized source/render mode, replay, atomic failed
  metadata, cancellation, malformed next source, and backing lifetime.
- All nine independently authored actual registered-stage option positives;
  each has a matching prior-profile contrast, not merely feature
  compilation or nonempty output.
- Seven real release-shaped CLI configurations + distinct
  ManifestCliHarness binary: output collision refusal, crash after first
  child and explicit retry, manifest/journal replay, terminal guard,
  JSONL and V4 dispatch constraints.

Receipt SHA-256
`73e14140d675677a5ebe93c0a1ae07d08de55ea2bb9f09d7c2e8b51cb156696b`;
`evidence/generalization-runtime-b34b951/native-gates.json` stores exact
runtime, binary and harness source hashes. No release was performed.
Full balanced final resource campaign follows separately on 46 fresh
development captures (14 small, 32 medium); no final source cases admitted.

## Final measured resource outcome

Full exact frozen campaign completed: **105,800 actual native timed
attempts** (52,900 ordinary plus 52,900 separately counted), with 52
matched mode/worker full-event instrumentation parity checks. The six
prior-option candidate/reference worker-mode event identities are exact,
including failed metadata and output lineage. All 46 admitted dev
captures are independently approved; 43 reached the native parser,
86 parses on the sequential reference, exactly 43 in every ownership
profile. Native requested allocation bytes/attempt halve
3,179,621→1,589,810 compared to the sequential pipeline.

Ordinary core latency/throughput are summarized below; full generated
tables, individual option ablations, output/allocator counts, per-size
slices, observed ratio ranges and exact aggregate hashes are in
[the final native resource report](generalization-native-resource-final.md)
and `experiments/html_semantic/evidence/generalization-runtime-b34b951/`.

| Actual profile | Median trial p95 ms 1/4 workers | Median trial throughput docs/s 1/4 |
|---|---:|---:|
| Prior sequential metadata/discussion | 9.280/11.467 | 213/625 |
| Current fused no-extra-evidence | 5.292/7.965 | 342/904 |
| Current old full option profile | 6.845/9.244 | 282/781 |
| Current all-nine generalized | 8.609/12.424 | 234/604 |
| Current all-nine + explicit source/render | 7.609/13.049 | 254/586 |

Full generalized vs current old full matched p95 1.302/1.254,
throughput .823/.796 and stage GC bytes/doc 1.305/1.310. Against the
older sequential pipeline, generalized p95 .905/1.029, throughput
1.150/1.002 and stage GC bytes/doc 1.041/1.038. Thus added ownership
evidence has real cost compared to the already optimized fused route,
but full ordinary performance remains comparable to the older two-parse
pipeline. Full ordinary peak RSS remained near previous full, although
individual fragmented and discussion options showed single-worker heap
shifts (matched peak RSS 1.566 and 1.459); conventional discussion also
raised four-worker p95 ~46% and stage allocation ~25%. These are
experimental options, not an argument for production adoption absent
independent quality benefit. Explicit full source/render has +22%/+43%
matched p95 vs its old source/render profile. No universal speed claim.

Compiler-entry profile independently verifies ordinary full event
identity. Previous full→current old-option full pruning calls 394→320,
sibling indexes 386→312, consent 390→316 across two complete 46-input
passes, confirming integrated R1. Fused control counts unchanged.
Generalized modes alter selection and have 268/268/312; do not count
these as pure refactor savings. Six ordinary wall-stack profiles show
parser/tree remains the largest surviving category, ~41% full generalized;
legacy selector ~19%, alternate extraction ~8%. Allocator/copy stack
observations are overlapping approximate sampled stacks, not total copy
calls or bytes. Backing lifetime is independently verified by native gate.

Final receipt SHA-256
`a3b036891bd2c7f7e56efc44a63f558497e66f6a69baa4c8b92b6b83d3a90dec`.
All receipt artifact hashes and plan digest reverified; generated report
reproduced byte-identically. Across historical reference, R1/refinement,
rejected R2a/b, provisional and final resource campaigns, 252,480 timed
attempts were recorded; the final exact total is 105,800. No final corpus
access, release, default switch, or FairGazette deployment.
