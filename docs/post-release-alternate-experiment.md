# Post-release alternate evidence investigation

Base: v1.2.0 (6ee56064ec72394d6288608ffb031edc62208dee).
Frozen runtime candidate: af83fda354b188b4b155fb36cd59c13949832a6f.
Two independent default-off collector options, not a body replacement
or a semantic equivalence claim.

## Source and hypothesis

R1 (markup corroboration): prior controls retain verbatim serialized HTML,
but compare only narrow literal text spans against editorial witnesses. A
single conservative decoding of standard [HTML character
references](https://html.spec.whatwg.org/multipage/named-characters.html)
may provide additional exact correspondences. Explicit known entity
references only; numeric replacements and ambiguous references abstain.
The native raw byte intervals remain unchanged; unique source/witness
correspondence and prior proof preservation are mandatory. Opaque
markup and foreign/dependent reader regions do not provide witnesses.
A `decodedSerializedText` marker identifies this comparison method.

R2 (UI control evidence): historical Arabic article pages expose a
source-declared copy lightbox linked through an exact module token,
but no explicit physical editorial root. The published [Beaver Builder
button module](https://kb.wpbeaverbuilder.com/beaver-builder/layouts/modules/button/)
and [public module lightbox binding](https://plugins.svn.wordpress.org/beaver-builder-lite-version/trunk/modules/button/includes/frontend.js.php)
provide protocol context, not editorial ownership. An exact unique
module/trigger/container relation, inactive shape, one substantial
textarea, conservative decoded text shape, and no foreign/active
control paths support only `declaredUiControl`. The record retains the
raw textarea with null article root. It is never eligible for the
protected route. An unresolved legacy record remains inert if the proof
fails. No publisher allowlist, runtime scripting, or dependency.

## Native evaluation

The aggregate evidence file `experiments/html_semantic/evidence/post-alternate-dev.json`
pins hashes, flags, and all counts. Raw source/case identifiers stay private.
All 43 development/historical development documents agree byte-for-byte
with the released probe in all four prior option combinations.

| Development only | Pages | Exact raw | Exact residual | Exact witness spans | UI markers |
|---|---:|---:|---:|---:|---:|
| Fresh negative/control-placeholder set | 19 | 0/0 | 0/0 | 0→0 | 0 |
| Fresh static-control/negative set | 18 | 9/9→9/9 | 85/85→85/85 | 280→362 | 0 |
| Historical Arabic source observation | 6 | same six raw records | unlabeled | 0→0 | 0→6 |

Fresh 18 pages are independently source-annotated before candidate
evaluation; 9 positives and 9 statistical negatives. Zero unmatched
records, known false residuals or invalid byte ranges in either fresh
set, all modes. Additional 82 exact witness spans are not a claim
of 82 independently annotated factual sentences, article compression
or recall improvement. Historical Arabic observation was used to form
the UI hypothesis and is not independent validation. None of the six
UI markers carries a physical owner or protected route. Earlier
historical dev source labels (13 HTML controls) retain all 52/52
residual labels and exact raw, witnessed spans 530→571,
known-corroborated complement count 86→60; not holdout evidence.

Independent archived-source review: exact af83fda, 9 native unittest
modules, 155 synthetic pages in all four old flag combinations byte
identical to baseline, 37 separate positive/negative cases passed.
Prior review found dependent reader witnesses and false hidden,
foreign, active, encoded or inflated shape signals; these are rejected
by authored regressions. Raw evidence stays intact.

## Reproduction

Use a private development manifest only, with the native prior and
candidate probes built from the respective commits:

```
ldc2 -O2 -release -i -Isource -I=. -preview=dip1000 \
  experiments/html_semantic/post_alternate_evidence_probe.d \
  .dub/lexbor/liblexbor_static.a -of=/tmp/post-alternate-probe
python experiments/html_semantic/evaluate_post_alternates.py \
  /private/dev/manifest.json /tmp/released-probe /tmp/post-alternate-probe
```

Dependencies are the existing private benchmark Python environment.
The evaluator verifies each source hash and refuses non-development
manifests. It writes aggregate counts only. Independent validation
is the corpus custodian's responsibility, never an input to tuning.
No fresh held-out results are claimed here.

## Resource observation

Native parse, semantic facts and optional alternate evidence encoding,
10 interleaved cyclic rotations of 43 unique development pages per
mode (430 per mode; all admitted). These are not full CLI timing or RSS
measurements. Concurrent host activity makes tail estimates noisy.

| Mode | p50 ms | p95 ms | Encoded bytes over 430 observations |
|---|---:|---:|---:|
| No alternate collector | 1.503 | 16.045 | 0 |
| Released alternate options | 1.575 | 32.987 | 2,633,380 |
| Plus lexical only | 1.694 | 40.079 | 2,668,040 |
| Plus UI only | 1.587 | 25.908 | 2,641,780 |
| Plus both | 1.645 | 40.474 | 2,676,440 |

Relative to enabled prior options, lexical median increases 7.55%
and p95 21.50%; both median increases 4.47% and p95 22.70%. Do not
claim a resource-gate pass based on this isolated noisy sub-pipeline
run. Retain default-off and require full integrated resource evidence.

## Independent post-freeze validation

The corpus custodian ran the exact af83fda native probe with the
released options, lexical only, UI only, and both:

- 25 fresh pages across three independently acquired publisher families,
  with no statically present alternate source payloads: zero emitted,
  invalid, or unmatched evidence and exact disabled parity.
- Four additional fresh pages in a disjoint fourth family with three
  independently source-proven payloads and 31 residual paragraph labels:
  all modes emitted zero; no wrong emission, no matching evidence, and
  exact disabled parity. The missed payloads and residuals remain
  unresolved; these are not successful extractions.

Neither result establishes an independently positive gain. Do not use
the private validation pages, identifiers, or protocol information to
tune. New protocol work requires a distinct admitted development family.

## Prospective development replay

A distinct publisher family with six original editorials and six
independently source-labeled native static republish payloads was
admitted **after** af83fda froze. It is development only, not an
independent final or validation partition. The existing exact
runtime, without tuning, recorded:

| Metric | Released options | + lexical |
|---|---:|---:|
| Exact raw payload | 6/6 | 6/6 |
| Required residual labels retained | 33/33 | 33/33 |
| Known-corroborated markers left in residual | 80 | 18 |
| Exact witness spans | 81 | 143 |
| Invalid ranges / unmatched records | 0 | 0 |

All four prior option combinations remained byte-identical.
This is positive prospective development evidence for the lexical
comparison, not evidence of additional representation discovery.
The remaining 18 markers have no exact source paragraph match
under independent DOM observation. Corresponding source text occurs
in captions, headings and inline regions; the paragraph-only
comparison must not upgrade those into paragraph or ownership
proofs. Typed cross-structure evidence is a distinct future question,
not grounds to erase residuals or expand authority. The newly
admitted family uses the existing declared tracker protocol;
it does not establish a new protocol-discovery hypothesis.
