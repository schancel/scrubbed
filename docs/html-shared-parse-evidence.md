# Shared HTML parse adoption

This is a narrow main-native adoption of the independently reviewed parsing
seam from experiment #673. Main at 9781f21 has no semantic split and the
experimental stack is not a dependency. Only the existing plain and Markdown
main-content stages gain an explicit bool option, false by default. The
metadata annotator and both extractors call one internal tree-based metadata
helper. Selection, rendering, CLI aliases, presets, wire formats, and default
behavior remain unchanged. No new stage or experimental ownership feature is
registered. Removing/disabling the option restores the previous caller
contract; separate stages remain available indefinitely for independent
commit boundaries or different parser settings.

## Evidence contract

The compiled job unit tests cover successful DOM and structured fallback in
each route, prior metadata preservation, exact emitted content and terminal
sidecar bytes/provenance, explicit false/default parity, selector abstention
and pre-parse guard parity, and duplicate selected-field error precedence.
On selector quarantine the fused stage preserves original rather than newly
annotated metadata, an expected transactional distinction; on parse guards
both routes preserve original source bytes and metadata.

The native V3 probe compiles registered stage chains before timing and
alternates A/B order by iteration and document. It measures the two real
executor pipelines, enforcing content, success metadata bytes/provenance,
event kind and quarantine reason parity for every pair, and preservation of
original fused metadata on each failure. The checked-in benchmark cohort
contains 20 real pages under its existing corpus notice plus three synthetic
cases (metadata-bearing selector abstention, over-limit input and malformed
UTF-8). There is no private or held-out data in this adoption evidence.
The counted build interposes the actual C Lexbor parse entry via a renamed
static archive; ordinary timings come from the separate uninstrumented build.

Reproduce on a release-built checkout (macOS arm64 example; on ELF remove
the leading underscores in the symbol names):

```sh
mkdir -p /tmp/shared-parse-check
ldc2 -O2 -preview=dip1000 -i -Isource -I. \
  -of=/tmp/shared-parse-check/ordinary \
  experiments/html_main_content/shared_parse_probe.d .dub/lexbor/liblexbor_static.a
llvm-objcopy --redefine-sym _lxb_html_document_parse=_scrubd_bench_lexbor_document_parse \
  .dub/lexbor/liblexbor_static.a /tmp/shared-parse-check/counted.a
ldc2 -O2 -preview=dip1000 -i -Isource -I. -d-version=SharedParseCount \
  -of=/tmp/shared-parse-check/counted \
  experiments/html_main_content/shared_parse_probe.d /tmp/shared-parse-check/counted.a
for mode in ordinary counted; do
  for stage in html-main-content html-main-content-markdown; do
    /tmp/shared-parse-check/"$mode" 12 "$stage" examples/pipeline-benchmark/corpus/*.html
  done
done
python3 experiments/html_main_content/check_shared_parse_cli.py ./scrubbed
```

## Measured results

Runtime/test commit `cf85a13f1dd9d0b2262f2ed645b4a86632b1c6a3`; macOS arm64
LDC -O2 single-worker execution (checks enabled). The paired runs measured 276
attempts for each sequential/fused path, stage and instrumentation mode
(2,208 timed attempts total). For each path there were 240 successful events
and 36 quarantines: 20 real inputs, one selector abstention, one raw guard,
one decode guard, repeated 12 times.

| Actual V3 stage route | Sequential p50 / p95 (ms) | Fused p50 / p95 (ms) | Sequential / fused GC allocated bytes (276 attempts) | Native parser entries, separately counted |
|---|---:|---:|---:|---:|
| Plain main content | 2.524 / 39.332 | 1.385 / 28.306 | 414,353,280 / 233,288,000 | 504 / 252 |
| Markdown main content | 2.726 / 42.442 | 1.455 / 17.843 | 500,668,352 / 324,379,008 | 504 / 252 |

Several other native builds and independent benchmarks were running on the
host; timings are intra-campaign paired observations, not an isolated
latency forecast. The counted builds are not used for latency comparisons.
They independently prove 2→1 native C parse entries on every successful
input; the synthetic selector abstention also parses twice vs once, and
raw/decode guards perform neither parse. Exact native parity passed on
every attempt for emitted content/metadata bytes and failed content/reason.
Twelve failure metadata differences per stage are precisely the deliberate
atomic selector-quarantine scope distinction.

Aggregate evidence:
[shared-parse-adoption.jsonl](../experiments/html_main_content/evidence/shared-parse-adoption.jsonl).
Binary SHA-256 identities used for this measurement:

- ordinary: `a30c495ef26b35ddf823d241a8dfa1d5bb80e194726916cb163d32f1805452d6`
- counted: `3c1d8116c645a28113c023eedd91c1cec3d2a7ca0ac4509324099bd08c931520`
- ordinary Lexbor archive: `f4a49309f08baef20aea28db103bac8f8df8424aaee7b52672c4fb81ee84ab32`
- counted Lexbor archive: `39bdbf0fd4b9e470dab678e2554e6beb9e5df1300ab1c5ed30f098e7c144069d`

The counted archive was checked with `nm -g`: exactly one renamed native
parse definition and no original definition. No shipping-native changes
were made to count parser entries.

## Native and CLI gates

- `dub test --compiler=ldc2 --build=release-unittest`: **103 modules pass**.
- `ldc2 -of=<checker> scripts/check_modules.d; <checker> source`: module check passes.
- `dub build --compiler=ldc2 --build=release`: passes; release-shaped local
  binary SHA-256 `654bcbdc7b69831bb166e61e8c96c8a2f21e0dab1e3dc878e6e385f0fa75dd28`.
- Real CLI checker against that binary: eight successful jobs have exact
  sequential/fused and omitted/disabled artifact parity; four selector
  quarantine jobs exit without content or metadata output.
  [Aggregate CLI result](../experiments/html_main_content/evidence/shared-parse-cli.json).
- No release, default activation, experimental-stack merge, or deployment
  performed. The separate PR must still pass independent review and applicable
  repository CI before landing.
