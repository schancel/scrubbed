# Ownership generalization campaign

Research [#674](https://github.com/schancel/scrubbed/issues/674), draft
[#677](https://github.com/schancel/scrubbed/pull/677) stacked on draft #673.
Exact experimental runtime/test candidate
`b34b951037d4b382ec0486130d827344b183014a`. No experimental default switch,
release, FairGazette production ingestion, schema, or deployment.

## Separate main-native adoption (complete)

[PR #676](https://github.com/schancel/scrubbed/pull/676) landed on main
`6d72b1d9f5bf6ad7d978d330c9a770bdabf3830e`. Exact tree equals reviewed
evidence `9b8d952`; runtime/test `cf85a13`. Existing plain and Markdown
stages now support explicit default-off shared source annotation, using one
parse. No change to default extraction. Actual successful sequential/fused
content, metadata, stage provenance and sidecar bytes are equal; fused
selector quarantine intentionally retains original input atomically.
Two independent native reviews, 103 full unit modules, actual release CLI
and five applicable GitHub Actions passed. 2,208 timed attempts; native
parser entries 504→252 each route; p50 plain 2.524→1.385 ms, Markdown
2.726→1.455 ms; GC allocation requests −43.7% / −35.2%.
This is a genuine parse-reuse improvement, not a change to Lexbor.

## Feature-specific evidence

All new features remain explicit, separately gated and experimental. See
[option contract](html-ownership-generalization.md), [ledger](ownership-generalization-ledger.md),
and detailed lane reports.

| Feature | Positive non-final evidence | Independent validation boundary |
|---|---|---|
| Fragmented explicit owner | Historical 8 Persian F1 14.918→99.857% with matched join-control preservation | Fresh blind 35 no new recovery positives; broad historical 952 no remaining material measured regression |
| Unclassified fragmented recovery | Fresh 4 Persian F1 55.724→99.981% (matched joins); all 26 image refs and 22 headings exact | No new fresh independent positive family; source title/wrapper/visibility authority required |
| Native table header repair | 54 omitted historical headers recovered; 18 selected grids complete; 10/17 exact full gold, 1,065/1,078 matched nonempty anchors and 1,081/1,094 spans | Fresh blind 8 grids already exact |
| Document support | New source-only dev 1/7 complete grid, 40/40 anchors and spans; historical two pages +4 table roots and mean +5.044pp F1 | Active-tab role unknown, no false completeness; no fresh blind gain |
| Alternate widget | 7/7 fresh dev exact inert raw; 17/17 previously missed historical controls | 0/8 fresh blind widget; no generalized discovery claim |
| Structured alternates | 7/7 independently source-labelled historical generic bodies | Fresh blind structured positives all legacy-covered; no independent gain |
| Conventional discussion | 30/30 phpBB and 21/21 bbPress identified, 48/51 exact bodies, body macro F1 100%, 51 authors, 30 known posted dates | Typed fresh blind unchanged. Optional SMF trial 13 historical replies, unintegrated due no fresh independent source |
| Metadata | Historical independent validation exact title +8/974, +0.821pp (family CI +0.296..+1.654); all other historical fields unchanged | Fresh blind 35 unchanged; no invented dates/authors or foreign metadata |
| Map reuse | Exact public event parity, compiler projection traversals 18–33% lower | Rejected deeper index sharing after replicated peak RSS +48% single-worker; no universal wall-speed claim |

Prior broad/rejected experiments are preserved on dedicated branches or
ancestor revisions. The strict documented source-evidence boundaries and
lack of further new source-only positive families are stopping criteria,
rather than tuning against consumed final cases or weakening authority.

## Exact registered-stage prospective evaluation

Revised independent scorer `c2667e9`. Actual candidate `b34b951`, matched
`preserve-join-controls:true` for primary quality (selected prospectively
from language fidelity evidence). 46 distinct dev pages across 11 families
(35 article-like + 11 forum); 41 independent blind pages across six families
(35 editorial + six discussion). Three further independent sealed final
cohorts (not reused from any earlier campaign). Private labels, URLs and
captures retained only locally with provenance/deletion support; see
[corpus protocol](../experiments/html_semantic/generalization-corpus.md).

| Development metric | Prior | All nine experimental options |
|---|---:|---:|
| Editorial macro F1, 35 | 81.018% | 86.599% |
| Persian editorial F1, 4 | 55.724% | 99.981% |
| English editorial F1 | 88.639% | 89.946% |
| Exact source grids (7 gold) | 0 | 1 |
| Exact source spans on recovered grid | 0 | 40 |
| Conventional forum identified replies (51) | 0 | 51 |
| Exact raw alternate controls (7) | 0 | 7 |
| Independently expected residual chunks (46) | 0 | 46 |
| Known titles correct | 25 | 30 |
| Known authors correct | 17 | 19 |
| Known publication days correct | 19 | 21 |

All 149 known corroborated chunks on seven emitted alternates were assessed;
60 also remain in conservative complements on four widgets. This is not
unique factual residual precision, despite exact payload retention. Preserve
raw inert source, do not merge/delete or treat unresolved ranges as novel
editorial evidence. Independent validation: prior and candidate all ablations
identical aggregate editorial F1 96.970%; discussion body F1 93.094%; 6/14
alternate raw exact, 12/110 expected residual exact, 97/237 known corroborated
chunks assessed, 31 false-known; eight exact native grids /171 exact spans;
title28/28 and author20/20, canonical35/35, publication/modification day21
each and publisher7. Missing alternate is unscored, not precision success.
Revised dev aggregate SHA `f5d5c399387b9cb55d2a6bfa1272caaed4327aec95e1ddd0f0eaf5881407a69d`;
validation SHA `7fcbf2e03e290963635d34cb5145f84bf9873ab3c93a3ba40559b8cff535e27f`.

Full exact integrated runtime native release-unittest 112 modules passed.
Nine native registered feature-specific positive witnesses in isolation and
combined, old-option exact parity. Independent interaction review discovered
the combined A+C route omitted C's sibling table, fixed at `b34b951`;
actual fallback 75 words → A187 / C86 / combined198 with both recovered
prose and a complete four-anchor grid; 13 independent synthetic cases pass,
including foreign/related/hidden/control table negatives. D residual
route recovers exact conventional sources and actual editorial fingerprint
invariance under reader mutations, preserving old primary on ambiguity.
The full final candidate is now frozen; only docs/evidence can follow.

## Untouched one-shot final evaluation (consumed)

The exact frozen candidate and evaluator were admitted once after positive
native preflight (651 aggregate smoke rows + 9/9 option-specific positives).
The final has 38 distinct source documents, six independently sealed
families (30 editorial, eight complete conventional forum captures).
All nine individual options and the combined candidate produced **unchanged
aggregate metrics relative to prior**. This is a scoped no-regression result,
not independent evidence of new extraction gain across these final families.

| Final metric | Prior experimental | All nine |
|---|---:|---:|
| Editorial macro precision (30) | 94.978% | 94.978% |
| Editorial macro recall | 98.665% | 98.665% |
| Editorial macro F1 | 96.459% | 96.459% |
| Editorial micro F1 | 95.834% | 95.834% |
| English F1 (21) | 96.099% | 96.099% |
| Persian F1 (7) | 96.525% | 96.525% |
| Chinese F1 (2) | 100% | 100% |
| Article F1 (22) | 95.293% | 95.293% |
| Statistical release F1 (8) | 99.665% | 99.665% |
| Conventional forum replies identified (25) | 0 | 0 |
| Alternate exact payload (20) | 7 | 7 |
| Expected residual exact (129) | 7 | 7 |
| Complete table grids (7) | 7 | 7 |
| Exact cell anchors (716) | 716 | 716 |
| Exact spans (722) | 722 | 722 |

Legacy editorial macro P/R/F1 93.601/96.283/94.534%; legacy Persian
88.277% F1 (different previous reference, not a new-option gain).
Native structure exact counts: headings77/78, paragraphs623/716,
captions55/63, images78/78, lists6/6, quotation1/1. Metadata exact:
title16/24 (eight wrong present), author20/20, canonical29/30,
declared language30/30, publisher0/7, site20/20, publication day20/20,
modified day16/16; dates day-normalized, not literal timestamp equality.
The alternate corroboration denominator is 347, but matched exact records
assess zero known-corroborated chunks on this holdout; no residual precision
claim is identifiable. Multi-family paired intervals are zero-width
descriptive ([0,0]) because all observed pairs are unchanged, not population
certainty. Single positive table/forum/publisher family has no identifiable
family-level generalization interval. In particular, zero recovered
conventional posts is a material outstanding failure, despite the two
positive dev families; do not deploy the generalized forum route as if it
worked for the broader web.

Immutable plan `b8b3ada353b978d589f836c2df8667e49468f6c751decdc51ae80f57b2965929`;
freeze/one exclusive marker SHA `4b1f87f57990439219a20df3f33c73b92505c1c65e092ac8d5f9b8edec8175dd`;
SUCCESS `9ef80c91fb271dadb785cfb9b4078c981e1c21a08a4c02fb8e3c0db7b0551463`;
aggregate 1,688 rows SHA `6207abefe512c7d398633586b6d1993185cbd3210e7f4cbb29974f5c7f97ecdd`.
No re-admission, no source modifications or tuning after final. Aggregate
evidence is published, raw and per-case source evidence stays private.

## FairGazette offline adoption proof (complete)

[Test-only evidence branch](https://github.com/schancel/fairgazette/tree/experiment/reader-reactions-generalization),
exact `2608f019e8dbe7bc7e6f13324d6f8b8acac07d66`; pinned native Scrubbed b34
and released v1.1.0 signature reference. 17/17 offline compatibility tests
passed, independent fresh archive and native bridge rebuild passed all 16
authored tests (the remaining historical development audit was intentionally
excluded from independent review). 16/16 terminal envelopes for four authored
documents × four old profiles are byte-identical against previous b574.
All-nine fixture proves exact three alternate representations (HTML, plain
text, canonical structured), reconciled source title, typed and conventional
graph evidence, unclassified fragment and complete header recovery and actual
512-byte native MinHash unaffected by reader/alternate mutations. Conventional
standalone forum graph is rejected by article-associated reaction admission.
Strict exact producer/profile permit, required-null ownership markers,
unknown/malformed wire fields, exact root replay binding independent of
reader revision, expiry/revoke/deletion and stale async CAS held in the
test-only model; production storage/provider/deletion semantics remain
separate gates. The normal worker unit suite passed 27 (31 ignored).
Only test/bridge/docs changed; no production schema, job or deployment.
The branch's `docs/ownership-reader-adoption.md` contains the staged pinned
transport/admission, private namespace, sampling, pilot and materialized-read
migration/rollback contract. This is compatibility proof, not authorization
to ingest the experimental data in production.

## Adoption recommendation and convergence

1. **Adopted:** the separately reviewed, explicit shared-parser main-native
   option in #676. It has a measured native parse/allocator benefit and
   equivalent successful outputs. Keep the atomic failure distinction in
   the caller contract; enable downstream only via a future pinned release/
   dependency change and normal staging checks.
2. **Highest-priority future experimental validation:** Persian fragmented
   editorial recovery and narrowly corroborated source metadata. They show
   large two-family non-final Persian improvements and independent
   historical title gains, but fresh blind/final had no new qualifying
   improvement cases. No recommendation to switch defaults yet.
3. Keep exact selected-table repair and explicitly unclassified document
   support separate; preserve source grid, not guessed GFM geometry.
   Additional independent omitted-table/active-tab positives are needed.
4. Keep alternate raw evidence inert and scoped. No deletion based on
   similarity; the new independent final and blind families did not
   generalize the widget/control protocols. Conservative complement ranges
   are uncorroborated, not unique claims.
5. Conventional discussion is not launch-ready: both independent dev
   protocols recovered all 51 posts, but the holdout had 0/25 on a new
   family. Require new development/validation family owner labels,
   independent reader/primary attribution, and test-only consumer gates.
   SMF and unsupported source data are separate research, not default.
6. Do not adopt further selector-index optimization solely for fewer
   traversals; the replicated peak-RSS regressions warranted rejection.
   The measured map reuse and single-parse seam retained exact parity.

The campaign converged at independently documented ownership/data boundaries;
several bounded hypotheses did not generalize, and further adaptations
require new independently labelled families rather than another tuning pass
on consumed cases. The final candidate remains a draft, not a release
candidate or automatic FairGazette ingestion policy. Exact lane commits,
review counterexamples, rejected variants, and all aggregate results are
preserved; the final corpus is permanently consumed.

## Exact final native resource measurement

[Full resource report](generalization-native-resource-final.md), experimental
mask511; 46 hash-verified development-only inputs, 32 medium/14 small.
Balanced actual registered stages with one/four workers, 105,800 final
timed attempts (52,900 ordinary and 52,900 separately count-instrumented);
52 matched mode/worker complete event identities. Whole prior option
profiles exactly match prior reference emitted and failed events.
Earlier measured trials including rejected alternatives total another
146,680 attempts; do not combine them with the exact final timings.

| Actual mode | p50 ms 1/4 | p95 ms 1/4 | Docs/s 1/4 | Peak RSS MiB 1/4 |
|---|---:|---:|---:|---:|
| Prior sequential metadata pipeline | 4.636/6.403 | 9.280/11.467 | 213/625 | 52.2/75.6 |
| Candidate fused only | 2.691/4.408 | 5.292/7.965 | 342/904 | 52.7/70.9 |
| Candidate, previous full options | 3.144/4.807 | 6.845/9.244 | 282/781 | 52.5/70.8 |
| Candidate, all nine new flags | 3.925/6.599 | 8.609/12.424 | 234/604 | 52.1/70.7 |
| Candidate, all nine + source/render options | 3.900/6.583 | 7.609/13.049 | 254/586 | 51.2/69.7 |

Absolute trial latency reflects host contention; throughput includes event
verification. Matched full-generalized vs previous full p95 ratios
1.302/1.254, GC allocated bytes/doc 1.305/1.310; against old sequential
p95 0.905/1.029 and throughput 1.150/1.002. 43 of 46 attempts enter
Lexbor, 86 prior sequential calls vs 43 each fused/all option path;
requested native bytes/attempt 3,179,621→1,589,810, native allocation
requests 318→159. Distinct pre-native failures disclosed. Full generalized
single-worker D GC requests −19.3% compared to sequential, but stage GC
allocated bytes +3.7%; preserving evidence is not free. Isolated strict
fragment and conventional discussion showed +56.6% and +45.9% single-worker
RSS ratios; not a universal overhead claim, and no automatic adoption.
Further selector-index reuse R2a/R2b rejected after replicated RSS tradeoff.
Compiler direct profile confirms previous-full trim/sibling/consent entry
counts 394/386/390 → 320/312/316 with exact old output; generalized
profile changes selection behavior and is not a pure speed comparison.
Native wall-stack samples put full generalized parser/tree at 41.0%,
legacy selection 19.4%, alternates 8.3%; samples are approximate.

Exact native gate receipt SHA `73e14140d675677a5ebe93c0a1ae07d08de55ea2bb9f09d7c2e8b51cb156696b`:
34/34 resource tests, six native compatibility configurations, all nine
individual positive native stage witnesses, seven actual released-shape
CLI and separate ManifestCliHarness recovery configurations passed.
Native/CLI tests include content and metadata independence, fingerprints,
malformed-next-source isolation, backing lifetime, cancellation, V4/JSONL/
terminal, crash-after-first-child/retry, replay, collision and atomic
failure. Full receipt SHA `a3b036891bd2c7f7e56efc44a63f558497e66f6a69baa4c8b92b6b83d3a90dec`.
Exact aggregate data independently audited (all file hashes, medians,
matched ratios, parser counters, output parity, compiler and sampled-stack
profiles, generated report byte-for-byte). See evidence tip `9c2c78c`.

## Verification summary

- Exact integrated b34 full native release-unittest suite: **112 modules passed**.
- Python evaluation/resource discovery: **130 tests, nine skipped**, no failures.
- One-shot exact final public evidence `60a85bb` independently audited:
  all hashes, 1,688 aggregate rows, all 408 evidence uncertainty rows and
  single exclusive admission verified without any case access.
- Exact prospective public evidence `5c5c570` hashes match admitted dev
  and independent validation aggregate outputs (2,507 and 1,906 rows).
- Exact G native/resource/CLI local receipt passed; independent resource
  aggregate audit passed. FairGazette offline test branch independently
  reviewed and pushed, no production files/deployment.
- Draft #677's runtime-equal preliminary evidence head `1247722` passed all
  five applicable GitHub Actions; migration comparison intentionally skipped.
