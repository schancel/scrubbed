# Exact prospective ownership generalization evidence

These aggregate-only files retain the revised denominator-aware, pre-final
prospective evaluation of the same exact candidate and evaluator used for
the later single-admission final. They contain no raw content, source URL,
publisher identity or private source path. Family group labels are opaque,
partition-local pseudonyms and are not comparable across partitions.

- Runtime candidate: `b34b951037d4b382ec0486130d827344b183014a`.
- Reviewed evaluator: `c2667e96caa71e4d794889f3e321d9eb1ef28491`.
- Sealed registry SHA-256:
  `c7dcfb6c19523a59a685ef5c111c3a37ccee7525ad384164e76dcfea2deafe22`.
- Matched option profile: nine experimental options, join controls preserved;
  exact plan and each ablation are recorded in `freeze.json`.

| Artifact | Rows | SHA-256 |
|---|---:|---|
| `dev.jsonl` | 2,507 | `f5d5c399387b9cb55d2a6bfa1272caaed4327aec95e1ddd0f0eaf5881407a69d` |
| `validation.jsonl` | 1,906 | `7fcbf2e03e290963635d34cb5145f84bf9873ab3c93a3ba40559b8cff535e27f` |
| `freeze.json` | — | `1bfa787da54da01b6c47391532d35a4a125eccb8a1812d1334c726a5857898ec` |
| `SUCCESS.json` | — | `d1674c6d8fa18c37b53010bcc9bb1b3945c361d46ea5ce7e8b57639c9213a70b` |

The JSONL row counts include paired family uncertainty. The development
partition comprises 46 pages (11 families); independent validation comprises
41 pages (six families). These are the already executed prospective
aggregates, copied without modification after checking exact hashes. No
evaluation was repeated and no source or final cases were opened in order
to publish these files.

See [the final report](../../generalization-final-report.md) for the
interpretation of these aggregates, including the conservative unresolved
alternate evidence limitation and the distinction between measured
development gains and independent generalization.
