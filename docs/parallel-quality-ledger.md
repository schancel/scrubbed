# Parallel quality convergence ledger

Base `40a4fa33b920300efce8989cda190a469bea79b6` (draft #669). Prior runtime `ddee73b14a59c09fbdea030ca51ee798b559fdb0`. Scope: explicit experimental candidate, no release/default change/FairGazette deployment. New final sealed before selection, no reuse of consumed final. Local corpus private, only aggregate evidence public.

## Exclusive work claims

| Lane | Owner | Branch/worktree suffix | Authority |
|---|---|---|---|
| Discussion | parallel_discussion | parallel-discussion | discussion ownership/selection and split path |
| Article | parallel_article | parallel-article | legacy content selector/ranking |
| Metadata | parallel_metadata | parallel-metadata | metadata evidence/normalization |
| Structure | parallel_structure | parallel-structure | Markdown and table renderer |
| Corpus | parallel_corpus | parallel-corpus | independent corpus, evaluation, seals |
| Performance | parallel_perf | parallel-perf | probes, resource and compatibility evidence |
| Coordinator | root | parallel-quality | integration, independent review, final freeze, tracker |

No worker merges sibling code. Changes touching shared interfaces require coordinator agreement. All rejected experiments retain evidence; quality over marginal latency. See full goal in parallel-quality-convergence-goal.md.

Tracker [#670](https://github.com/schancel/scrubbed/issues/670); relates #614, #667, #664 and #662.
