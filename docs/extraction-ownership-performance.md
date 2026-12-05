# Ownership-first extraction: native resource and compatibility evidence

Scope: independent performance and actual compatibility probes only. The old
runtime is retained and no default/release/deployment is changed.

## Initial reference campaign

The exact-archive V3 executor benchmark reused the reviewed native counting
probe from the prior parallel experiment (ordinary and instrumented builds
separate). Same digest across repetitions, workers, and instrumented vs
ordinary builds for every mode. Balanced full rotations, two cycles per
worker, one and four workers; 78 historical development pages (44 small, 21
medium, 13 raw-limit guard), no fresh or consumed final pages.

Reference: v1.1.0 runtime 9781f210c10af8adc7ce6fde159676425d81dae3; prior
experimental evidence tip c8be4df03e4064805eea87a62df5916d1b2da1fd (same release
runtime as aa4d4b7). Development cohort identity, full commit/probe/archive
SHA-256 records and every aggregate trial are in the artifact headers.
Each ordinary and counted campaign verified 28,080 timed attempts; 12
mode/worker complete event digest parity checks.

| Mode | p95 1 worker ms | p95 4 workers ms | docs/s 1/4 | RSS MiB 1/4 | native parse calls per attempt |
|---|---:|---:|---:|---:|---:|
| v1.1.0 raw article | 4.333 | 14.495 | 630/1063 | 86.5/101.4 | 65/78 |
| v1.1.0 metadata→article | 8.433 | 24.551 | 407/633 | 92.8/110.3 | 130/78 |
| prior raw article | 4.401 | 15.257 | 637/961 | 86.7/101.9 | 65/78 |
| prior raw discussion | 6.070 | 18.842 | 515/810 | 87.4/121.4 | 65/78 |
| prior metadata→article | 7.593 | 27.623 | 413/608 | 92.7/111.8 | 130/78 |
| prior metadata→discussion | 9.366 | 31.394 | 378/559 | 93.4/123.6 | 130/78 |

Values are median trial ordinary p95, throughput including verifier and
process peak RSS. Native parse calls are actual instrumented routine entry
counts (not inferred allocation ratios); oversized raw-limit guards never
parse. Host includes concurrent experimental workers, so absolute latency
should not be compared to prior quiet campaigns. Remeasure on identical
inputs and balanced trial order with the exact integrated stage.

Artifacts in `experiments/html_semantic/evidence/`: 
- `arch-baseline-normal.jsonl`
- `arch-baseline-counted.jsonl`
- `arch-baseline-parity.json`
