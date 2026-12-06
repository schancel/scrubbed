# Post-release extraction/columnar campaign — contracts

Exact released baseline v1.2.0 / 6ee56064ec72394d6288608ffb031edc62208dee.
User explicitly requests continued improvement and Arrow/Parquet capability.
See post-release-sample-columnar-goal.md; independent private corpus custody,
no consumed final reuse, no default changes/automatic release/deployment.
All workers own isolated branches/worktrees from exact baseline. Tier 3 for
source ownership, durable schema/metadata, output bounds, replay and privacy.

| Lane | Exclusive semantic/file scope |
|---|---|
| A corpus | new experiments/html_semantic post-release corpus/evaluator private capture and public aggregate |
| B editorial | html_editorial_clusters, html_main_content, semantic feature/block selection (coordinate C/D) |
| C alternate | html_alternate_representations and unique probes |
| C discussion | html_discussion_graph and unique probes |
| D structure | html_owned_regions, html_ownership_projection and unique probes |
| D metadata | html_metadata*, metadata-specific tests/evidence |
| E columnar | parquet-d package, separate transport adapter modules and tests; negotiate source/job/stages/CLI edits before crossing |
| F resource | unique benchmark tooling and aggregate, actual native compatibility |
| coordinator | shared stage/registry/pipeline integration, review, release/consumer boundary |

Do not turn evidence into asserted facts; unknown remains unknown. Source
and reader/alternate payloads isolated, exact native fingerprints; bounded
source/reply/capture storage, no private data exposure. New Arrow/Parquet
schema must preserve null vs omission, capture/child identity, version and
column type, with interoperable exact round trips and bounded memory.
Separate Arrow IPC from Parquet storage; never claim nested support if flat
package cannot prove it. User authorization is improving code and testing,
not production ingestion, deployment, release or changing defaults.
Preserve rejected prototypes and measure independent validation; coordinator
owns exact final freeze and no post-final tuning.

Tracker: [#679](https://github.com/schancel/scrubbed/issues/679).

## Integrated prospective candidate (before final admission)

All source experiments remain independent opt-ins. Their dependencies are
validated by the native registered stage, and explicit false is compatible.
No final holdout has been evaluated in this campaign yet.

| Opt-in | Independently reviewed source | Measured development observation | Known limitation |
|---|---|---|---|
| corroborate-alternate-markup | af83fda | confirmed spans 280→362, exact raw 9/9 | fresh independent alternate positives not yet recovered |
| generalize-ui-controls | af83fda | six historical controls identified | no inferred article owner/routing |
| generalize-conventional-discussion | 7c4894a | 17/17 explicit bodies, 100% token F1, 16/16 known authors | single fresh family; new independent legacy layouts still unsupported |
| reconcile-owned-metadata | 4d9916b | author 24→28/28; historical title +135 dev, +10 validation | blind fresh already correct |
| include-scoped-header-row-support | 30ccc25 + b4f5367 | one historical grid recovered, F1 36.08→50.74 | narrow explicit native geometry, no inferred header |
| recover-equivalent-editorial-ties | 01b0fef | historical 952 F1 85.001→86.787; 17 exact recoveries | no fresh activation, remains unclassified |
| recover-complete-native-list | 01b0fef | fresh 16 F1 97.296→99.985; one exact list recovery | one family, no owner promotion |
| recover-source-lazy-images | 74dff4a | 18/18 independently source-labelled targets, zero unexpected | exact retained native article figure only; no fetch |

Each reviewed source boundary was independently reproduced and repaired:
mixed title roles and responsive carriers; malformed topic URLs and omitted
text/media; nested conflicting ARIA ownership, reader and side-column image
contexts. Source-only gold cell whitespace correction is separately reviewed
(0f44992); geometry and original label seals retained, no extraction-based
correction. New evidence is not equivalent to independent world facts.

The actual native combined stage tests passed 113 modules before the last
image guard repair, and the semantic Python suite passed 143 tests (11
skipped) in the pinned private benchmark virtual environment. Final gates
will rerun on exact candidate. Partial independent validation 33 sources:
no aggregate change across seven isolated/combined options, editorial macro
F1 96.7416%, complete region grids 14/14, 34 unsupported conventional posts
remain unrecognized; add independently acquired alternate positives and
additional source families before freeze.

The native columnar transport standalone prerequisite is draft
[PR #683](https://github.com/schancel/scrubbed/pull/683), exact reviewed
runtime 12afa2f, evidence head 33b7885. The integration branch records its
identical source tree as a parent solely for stacking; no merge to main.
The native package streaming and independent logical roundtrip proofs are
documented separately. Native Arrow IPC is still not claimed.

## Additional bounded rounds and architecture boundaries

- A second distinct conventional forum development family (six complete pages,
  16 posts) was tested on the native registered stage. The structural
  prototype recognized the ownership pattern but recovered 0/16: independent
  guest-help content cannot be silently discarded or assigned to a reply.
  Rejected source and reproducible aggregate evidence are preserved at
  `experiment/post-discussion-smf-rejected` (35fae7d); the earlier historical
  ProSilver prototype remains at `experiment/post-discussion-prosilver-rejected`.
  A versioned unassigned-context carrier with atomic fallback is required.
- The existing alternate lexical opt-in reduced known-corroborated residual
  errors from 80 to 18 on a second six-page development family without losing
  any of the 33 genuine residual labels. A separate typed heading/caption
  corroboration prototype produced 68 observations on 67 pages, but one
  conflicts with a source-known residual and 60 have no typed gold. Despite
  corrective review and exact prior-output parity, it is **rejected** for
  integration. Reproduction branch `experiment/post-alternate-typed-prototype`
  (d609fa9, exact reviewed runtime c567f48).
- The final registry independently pins 151 pages, 22 families, with zero
  cross-partition raw/reference/source URL/domain/family overlap. Final
  consists of 44 pages across seven families, including 12 Arabic/Persian
  editorials. No final admission as of this prospective record. Evaluator
  745b2dd independently passed one-shot subset/superset/concurrent-overlap,
  exact source read and semantic-kind scoring review.
- The integrated runtime 9c60052021b691cdd98ba458edc0d0b75ebfb2be is pinned
  for the next independent prospective evaluation and downstream resource
  gates. Additional package-notice and CI evidence-only fixes must be
  verified independently without changing this frozen extraction behavior.

- Additional nested native article-card research explicitly retained the
  complete parsed source subtrees and proved a disjoint exact retained-node
  union. The final reviewed standalone prototype (8e3994f) has four fresh
  activations in one 18-page cohort (F1 94.693→96.021, precision
  90.845→93.147, recall 99.496 unchanged); 55 other fresh and 952 historical
  pages unchanged. Earlier less conservative variants were rejected because
  authority was overbroad, including unrelated author/license links and
  generic substantive spans. Standalone review passed 12 authored fixtures
  and 17 native modules. It is *not* integrated: native stage selection can
  differ from the legacy selector, and a versioned atomic auxiliary evidence
  carrier, exact prior-map proof and downstream privacy contract are needed.
  Branch `experiment/post-nested-card` at e18e508 retains this experiment.
- Offline FairGazette exact frozen runtime compatibility independently passed
  all 22 tests, including 30/30 exact v1.2.0 prior-profile envelopes, 16/16
  earlier-reference envelopes, native fingerprint/ownership/metadata and
  private reader separation. Existing k-anonymous Parquet rollup roundtrip
  and suppression gates both pass unchanged. The isolated test-only consumer
  branch is `experiment/reader-reactions-post-release` at
  6b9cc26b5d9378abdc67777287d647fc217cebcb (no production changes/deployment).
  Exact 9c60052 bridge SHA256:
  8a2f042aacc893571b9474ed5bf088a02f3399f8dd17ca5d4e2835e83f96a8ec.

## Pre-final exact gate and admission

At the coordinator pre-admission checkpoint, actual GitHub checks for
standalone PR #683 head 5ecf622 and integrated PR #684 head c124228 were
all successful (the conditional production migration comparison skipped
as designed). The integrated source, parquet-d and root build dependency
tree match 9c60052 exactly. Linux x86_64/arm64 native build/unit/architecture
proof, the macOS production package/test gate, example suite and pinned
corpus outcome gates passed. Portable dependency repair was based on observed
GNU linker and frozen caller-evidence failures, not a bypass: Thrift's exact six
qualified objects are forwarded to the root executable; the two new SHA
facade callers were added to the inventory and native hardware evidence was
regenerated from successful actual Linux runners. Core and Debian, Homebrew
and RPM notice path closure independently reviewed. Actual isolated keg and
RPM buildroot five-file byte checks passed; the RPM archive itself was not
constructed because disposable Linux dependency provisioning stalled. There
is no release claim.

Final admission is authorized only for the exact immutable frozen runtime
9c60052021b691cdd98ba458edc0d0b75ebfb2be, reviewed evaluator
745b2dd0cd536bb2221c5ed68f55dd0959abf9a0, registry SHA256
e4a6a461d1bfa09b7b34072c532131fd29647c243ddb39d9bd2ad6d65caddbee and
plan SHA256 e99ef1a2b8ef9dc348c5b4ed74b391bf26228988b2cfdb61dbb21080342fa792,
after exact prospective validation and authored activation checks. No
candidate tuning after admission.
