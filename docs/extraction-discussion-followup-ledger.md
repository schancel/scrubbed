# Extraction and discussion follow-up: experiment ledger

## Solution contract (tier 3)

Base `9781f210c10af8adc7ce6fde159676425d81dae3`; supported runtime reference
`806f4048322520c831135d17389ecf6e5aff7a8d`. Prior experimental reference
`dadb70fe2e1ca58f3507a985bc8d38ce1c2c7998` (draft #666, unmerged).
The goal spec is `extraction-and-discussion-followup-goal.md`.

The article selector remains the default; the separate opt-in discussion mode
must preserve editorial ownership, independently owned outputs, and native
fingerprints. No release, default switch, FairGazette production ingestion,
schema migration, or deployment. Final reserve must be newly sealed before
candidate selection. Accepted production work must earn independent review
and ablation evidence. Preserve dissenting/negative experiment results.

| Scope | Owner | Worktree | Authority |
|---|---|---|---|
| Article quality | followup_article | /tmp/scrubd-followup-article | legacy article selector and scoped tests |
| Discussion | followup_discussion | /tmp/scrubd-followup-discussion | opt-in split stage and its supporting semantics/tests; no legacy selector edits |
| Corpus | followup_corpus | /tmp/scrubd-followup-corpus | private manifests and quality evaluators; no runtime edits |
| Performance | followup_perf | /tmp/scrubd-followup-perf | performance harness and evidence; no runtime edits |
| Downstream | followup_fairgazette | separate FairGazette worktree | reader-reaction design and authored compatibility tests only |
| Coordination | root | /tmp/scrubd-followup-integration | shared contract, integration and freeze; no parallel edits to claimed scope |

Each candidate can be reversed by dropping its isolated commit; no durable
production records change. Opt-in wire identities are a compatibility boundary,
not a default format change. Candidate review must test actual ownership,
identity, bounds, replay, cancellation, partial failure, and fingerprints.

## Iteration evidence

| Lane / round | Candidate | Baseline / candidate metrics | Decision |
|---|---|---|---|
| Setup | 9781f21 / prior draft dadb70f | Verify current main and open draft #666; previous reserve historical only | Independent worker scopes dispatched |

Tracker: [#668](https://github.com/schancel/scrubbed/issues/668), linked to #614 and #667.

### Initial measured baseline and sealed article reserve

- Fixed development 3,797 articles: macro F1 86.9446%, precision 88.7147%, recall 88.3632%.
- Fixed validation 952 articles: macro F1 84.1269%, precision 85.0863%, recall 85.7377%.
- New article reserve sealed before selection: 607 pages, 31 domains, 11 unused languages; manifest SHA-256 `10b4d258afa7cd74af6efcc40a4d61524a0ceb6fc302f2cb2444c6c8121513b4`. Corpus owner independently byte-verified; no extraction performed. Records excluded: 63 historical-domain, 22 alias, 53 explicit restriction, 3 reference duplicate. Final input remains private with corpus owner.
- Round A1 provisional: page-level footer root guard; dev +0.5543pp, validation +1.2717pp (84.1269→85.3987%); all 14 changed validation outputs improved. Targeted 7 native modules pass. Final acceptance awaits general-page guard and paired review; do not treat provisional result as released.
- Discussion provisional stage `html-discussion-split`: existing partial 10-page development annotation reproduced prior discussion quality, 9/10 regions, 24/28 replies, 80.897% partial body F1, 24/28 author, 15/16 timestamp, 4/4 nested topology. Whole-thread and fresh final evidence pending.
