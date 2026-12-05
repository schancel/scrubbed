# Ownership-first extraction campaign — frozen experimental candidate

Draft [#673](https://github.com/schancel/scrubbed/pull/673), tracker [#672](https://github.com/schancel/scrubbed/issues/672). Runtime `b5747bf8f298ab5b91b76bc6f9cd450e0de2ebb6`, stacked on #671. No merge, default change, release or production deployment. See [contract](html-ownership-split.md), [ledger](ownership-architecture-ledger.md) and [corpus report](../experiments/html_semantic/architecture-corpus.md) for full evidence, limitations and frozen digests.

## Quality

| Cohort and metric | Prior semantic | Retained all-options |
|---|---:|---:|
| Fresh dev editorial macro F1 (11) | 56.534% | 63.381% |
| Fresh independent validation editorial macro F1 (13) | 87.059% | 87.059% |
| Historical non-final editorial macro F1 (30) | 70.661% | 70.939% |
| Untouched final editorial macro precision (17) | 90.686% | 90.686% |
| Untouched final editorial macro recall (17) | 98.609% | 98.609% |
| Untouched final editorial macro F1 (17) | 94.322% | 94.322% |
| Untouched final forum reply macro F1 (9 pages) | 93.281% | 93.281% |
| Final graph modification times exact | no graph | 18/29 |
| Final alternate controls recovered (12) | 0 | 0 |

The final reserve had 26 pages from five independent publisher families, all English-declared. It was opened once after review and full native validation; the exclusive admission and exact aggregate SHA are recorded in the corpus report. The 27 dev and 22 independent validation pages are separate. Historical evaluation includes Persian (8-page F1 11.846→12.888%, a serious remaining weakness), multilingual validation and previously consumed historical samples; do not combine those with untouched results. Final source metadata did not improve: author exact 16/16, title 11/17, publication day 16/16, modification day 9/9 (day-normalized, not literal), canonical and publisher 11/17. Complete table geometry was recovered on nine development positives (591/591 nonempty anchors, 598 exact spans); no positive complex source grid in final, so no final geometry generalization claim. Native exact block retention in final: 425/556, exact paragraphs 385/484, headings 25/36 and images 25/25. Final graph had 29 vertices, 20 modified times observed, 18 exact and no wrong present values among body-matched known replies (two unmatched vertices cannot be certified).

The gain is better explicitly owned evidence and shared processing, not a proven general extraction-quality breakthrough. Alternate retention works for six development positives, but fails across independent families (0/5 blind, 0/12 final), so keep it experimental. Similarity alone cannot authorize removal; every high-MinHash development alternate had unique residual text. Broad region and conventional forum recovery failed independent validation. The strict same-owner route drops a previously promising but insufficiently supported development reroute; preserving independent text takes precedence.

## Runtime and compatibility

- Explicit V3 `html-ownership-split`, five opt-in architecture flags; existing paths preserved. Shared parse and from-tree metadata authority, bounded source regions and source grid, inert alternates, explicit typed reply graph. Unknown remains unknown and archival raw alternate text stays outside editorial fingerprints.
- Full native release-unittest suite: 111 modules passed. Python evaluation discovery: 99 tests, eight skips, no failures. Actual native six CLI configurations including manifest crash recovery, V4, JSONL, collision and terminal modes passed. Instrumented resource tests 24/24.
- FairGazette test-only branch [experiment/reader-reactions-ownership](https://github.com/schancel/fairgazette/tree/experiment/reader-reactions-ownership) at `5068566aebec234d6913d6168a7c8dfe21d37171`: all eight tests passed; independent rerun of the five authored native tests passed. Native 512-byte/64-lane MinHash, editorial text, metadata and source evidence invariance verified under reader and alternate mutations. Legacy strict admission refuses the new producer; no schema changes.

## Next integration boundary

Consider the shared-parsing stage first, after separate acceptance and normal downstream review. Source region, graph and alternate interfaces remain explicitly enabled experimental options. Before wider use, collect independent multilingual and civic/statistical source-grid positives, explicit republish/structured alternate labels from publisher families not yet represented, and full thread authority labels for conventional/detached discussions. Extend the source ownership evidence contract rather than relaxing explicit authority, collapsing ambiguous text, or tuning against the consumed final. No allocator rewrite is warranted by the current results. Do not ingest experimental reader/alternate evidence in production without a versioned downstream admission, retention and privacy review.

## Exact native performance

105 development documents, balanced interleaved ordinary and counted actual V3 stages, one/four workers. 103,950 timed final attempts, in addition to 84,240 preliminary attempts. Values are median trial stage latency in ms and process peak RSS in MiB; throughput includes verifier. Host contention makes matched ratios preferable for comparison.

| Mode | p50 1/4 | p95 1/4 | docs/s 1/4 | RSS 1/4 |
|---|---:|---:|---:|---:|
| Prior sequential metadata pipeline | 1.289/2.398 | 10.907/16.724 | 373/847 | 84.2/122.7 |
| Fused parse | 0.824/1.449 | 7.042/11.069 | 521/1290 | 77.3/114.6 |
| All architecture flags | 1.114/1.653 | 12.839/15.670 | 354/983 | 79.8/114.0 |

Matched fused/prior p95 0.662/0.662, matched full/prior 1.184/0.973; full/fused 1.720/1.504. Full/prior matched throughput 0.933/1.139. Native parser entries 184→92 for 105 attempts; 13 were pre-parse guards. Native requested allocation bytes approximately halve, D GC request count drops 30.6%, full stage GC allocation bytes increase 1.1%. Fused successful emitted content and metadata value digests match prior; failed metadata intentionally differs because fused transactions are atomic. Full standalone and matched source/render ablation tables and per-size evidence: [resource report](extraction-ownership-performance.md).
