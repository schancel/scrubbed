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
