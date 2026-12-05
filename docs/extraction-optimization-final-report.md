# Extraction optimization: converged source and final evaluation

Source frozen at `14ee6107e875a977da9ed15dc73deb57dc652438`; initial
`06271ab9dbfdd578259f17ea84ebe01517426c9b`. The final evaluation campaign
ran only after the three subthreshold convergence rounds. No extraction source
change was made after observing its results. This report contains aggregates
only. See the [experiment ledger](extraction-optimization-ledger.md) for exact
candidate/merge identities, rejected alternatives and reviewed regressions.

## Corpus and protocol

The admitted inventories total 14,363 records: 8,890 development, 2,203
validation, 2,745 historical holdout and 525 freshly reserved final records.
These are the deduplicated, domain-separated admitted sets (not the sum of all
raw dataset imports). Private snapshots include WebMainBench, its supplement,
Zyte, WCXB, ISPRAS multilingual news, DAnIEL Chinese and the 2023 news
article corpus. Languages include Arabic, Persian, Russian, Chinese, Japanese,
Somali, Swahili and Urdu; some have too few independent domains to form a
separate validation or final set. Geographic locality, liveblog and civic-notice
labels are not consistently available, so no regional/page-subtype coverage
claim is inferred from language alone. Existing dataset labels do not identify all
272 news-2023 languages, so they are grouped as unknown rather than assumed
English. The new Chinese corpus has 2011–2012 temporal-domain shift. No raw
publisher HTML or article references are committed.

Final reserve: 525 articles, 157 registrable domains, five source manifests;
all raw source hashes verified at admission, combined manifest SHA-256
`2e4bf5071d1af18364a5b6bfac82c6a73ce9767a6a1a5ded7712e2ef593c81df`,
ordered gold-byte digest
`8d469d07ed1ba4847a9a1cdfb5ca9ff98268760be7aa78808718e1e42019dd55`.
Initial and final probes were rebuilt against the same native Lexbor library.
Token multiset overlap measures lexical extraction fidelity, not semantic
truth or exact DOM alignment. Chinese/Japanese scripts use character tokens.

## Untouched final news evaluation

| Extractor | Macro precision | Macro recall | Macro F1 | Micro F1 | Nonempty |
|---|---:|---:|---:|---:|---:|
| Initial Scrubbed | 74.87% | 73.52% | 71.43% | 75.97% | 443/525 |
| Final Scrubbed | **84.71%** | 86.55% | **83.61%** | 84.16% | 503/525 |
| Trafilatura 2.2.0 | 80.95% | 96.70% | 84.73% | 86.42% | 525/525 |
| Readability 0.6.0 | 78.22% | 96.51% | 81.90% | 81.72% | 525/525 |
| rs-trafilatura pinned 2a4f56e | 77.47% | 96.96% | 81.88% | 85.94% | 525/525 |

Paired domain-clustered bootstrap: +12.175 pp macro F1, 95% interval
+1.817 to +28.428 pp. Uneven corpus/domain sizes explain the broad interval;
Arabic has only five independent final domains despite 154 records. Of 157
final domain means, 25 improved, two declined and 130 tied. The
aspirational 97% precision / 98% recall / 97.5% F1 targets were **not met**.

| Final article group | Pages | Initial F1 | Final F1 | Trafilatura | Readability | rs-trafilatura |
|---|---:|---:|---:|---:|---:|---:|
| News-2023 (unknown language) | 272 | 76.24% | 80.71% | 90.71% | 88.94% | 91.23% |
| Arabic | 154 | 58.95% | 91.97% | 74.34% | 67.49% | 71.60% |
| Russian | 72 | 73.18% | 73.18% | 81.44% | 81.17% | 75.29% |
| Chinese | 23 | 92.45% | 92.45% | 92.03% | 94.29% | 60.40% |
| Somali | 4 | 72.62% | 95.11% | 95.90% | 100% | 84.40% |

News-2023 gain +4.468 pp (95% domain-clustered interval +1.810 to +7.725).
Russian and Chinese final outputs unchanged in F1; the Somali group is a
single four-page domain and cannot estimate cross-domain uncertainty. No
claim of a universal victory over competing extractors.

Failure tradeoff: nonempty coverage 443 -> 503, empty output 82 -> 22,
zero-overlap nonempty 1 -> 0; low-precision (<10%) nonempty **10 -> 17**.
The additional low-precision outputs are a real limitation despite the
major aggregate precision/recall gain: Arabic 1 -> 11, news-2023 5 -> 2,
Russian 4 unchanged. One domain contributes +11 to low-precision counts;
these aggregates cannot identify case-level transitions. This was observed
only after source freeze, not used to
tune. Further work must use independent new development evidence.

## Independent validation and page types

Fixed news-only validation (952 articles): precision 82.65 -> 85.09%,
recall 82.68 -> 85.74%, macro F1 81.11 -> 84.13%, micro F1 81.56 -> 87.97%,
selected 906 -> 926; zero-overlap 2 -> 0, low precision 35 -> 34.

The original grouped generic validation (1,407 documents; not the untouched
final set) had the following page-style macro F1:

| Style | Pages | Initial | Final |
|---|---:|---:|---:|
| All | 1407 | 55.93% | 58.15% |
| Zyte news | 18 | 97.17% | 97.17% |
| WCXB article | 138 | 76.98% | 81.81% |
| Documentation | 12 | 50.81% | 67.86% |
| Forum | 19 | 27.94% | 32.29% |
| Listing | 17 | 24.09% | 26.32% |
| Product | 16 | 6.30% | 6.68% |
| Service | 36 | 27.05% | 27.15% |
| Collection | 27 | 19.85% | 19.84% |
| WebMainBench Normal | 1024 | 58.63% | 60.51% |
| Conversational | 96 | 31.57% | 32.73% |
| Unlabelled supplemental | 4 | 25.26% | 46.85% |

General web performance remains notably behind strong specialized page-type
approaches for product, collection, service and forums. Collection change is
a small negative; generic validation zero-overlap nonempty 5 -> 7 although
low-precision nonempty 45 -> 38. New high-value improvements require a different
ownership-constrained multi-block architecture rather than unchecked root
promotion.

## Metadata and structure

Untouched final reserve exact normalized raw string labels:

| Field | Expected | Initial matches | Final matches |
|---|---:|---:|---:|
| Title | 500 | 301 (60.2%) | 375 (75.0%) |
| Author | 300 | 170 (56.7%) | 185 (61.7%) |
| Publication date | 500 | 78 (15.6%) | 184 (36.8%) |
| Modification date | 6 | 0 | 0 |

Separate explicitly comparable Gregorian date normalization (reference
only): Arabic 14 -> 49/115; Russian 29 -> 35/60; news-2023 78 -> 183/270;
Somali 0/4 unchanged; Chinese no date labels. Arabic comparable date
presence 14 -> 65/115, exact 14 -> 49, so 16 additional nonexact outputs
are a reference-mismatch tradeoff, not proof of invented dates. Unsupported/missing labels
excluded before matching. Publication and modification dates remain separate;
the modification-date feature has synthetic explicit-source proof but no
matching final labels among six cases, so no accuracy gain claimed there.

Canonical URL available 416/525 unchanged; exact capture URL match 240/502
unchanged (not canonical truth). Site name available 425/525 unchanged.
Declared HTML language available and agrees with gold primary subtag 165/253
unchanged (not inferred language accuracy). Authored explicit-source fixtures
verify no author/publisher fabrication in those cases; aggregate metrics cannot
establish absence of errors across the corpus.

On fixed WCXB validation, title 98 -> 110/265, author 57 -> 61/121,
publication date 49 -> 62/137; required markers 506 -> 552/1175,
forbidden markers 991 -> 987/1012 correct. Conditional supported explicit
metadata fidelity on development is separately measured in
[explicit metadata audit](explicit-metadata-development-audit.md): WCXB
unconflicted title 96.0%, author 95.9%, publication date 96.6%; Arabic
publication date 99.7%, Russian 100% (small conditional denominators, not
overall accuracy).

WCXB validation gold Markdown (261 annotated pages), approximate ordered
one-use text-block retention and count overlap (not exact DOM alignment):

| Metric | Reference | Initial | Final default | Final opt-in GFM headerless |
|---|---:|---:|---:|---:|
| Ordered blocks | 18941 | 5632 | 6367 | 7268 |
| Beginning | 6408 | 2126 | 2324 | 2573 |
| Middle | 6321 | 1814 | 2056 | 2409 |
| Ending | 6212 | 1692 | 1987 | 2286 |
| Paragraph overlap | 14542 | 5720 | 6501 | 6494 |
| Heading overlap | 3040 | 1249 | 1496 | 1496 |
| List-item overlap | 2643 | 1182 | 1264 | 1264 |
| Table overlap | 44 | 14 | 14 | 34 |
| Table-row overlap | 377 | 85 | 85 | 289 |
| Quote overlap | 302 | 13 | 15 | 15 |
| Code overlap | 149 | 80 | 94 | 94 |

The reference has no image markers; synthetic fixtures verify meaningful
image/caption boundaries and link preservation rather than claiming corpus
image accuracy. Opt-in GFM adds blank syntax headers only; existing source
data rows remain data and default behavior is unchanged.

## Resource and determinism guards

Interleaved exact probes on 1,407 global validation documents, three
repetitions (each 4,221 observations): initial/final parser+selector median
1.189/1.230 ms, p95 4.147/4.209 ms, 615.3/599.0 attempts/sec. Excludes file
read, process startup, serialization; includes fixed 35 parse failures per
repetition. All 2,814 independent repeat comparisons per version identical
serialized content, all timed status and length checks agree. Normal size
bins and rejected >=1 MiB inputs are reported by the resource evaluator.

Paired individual process measurement on 118 Zyte development pages:
median 9.506 -> 9.616 ms, p95 13.555 -> 12.862 ms, maximum RSS
9.875 -> 9.859 MiB. Timing is host-dependent, not a universal benchmark.
Resource changes stay within 10% default guard. Separate stress experiment
showed ~66% less selection time on nested consent wrappers with exact output;
bounded index adds at most 64 KiB. Existing configurable 8 MiB input option
can recover larger pages at higher memory, no default cap increased.

## Convergence and release

Last three meaningful pooled quality rounds: +0.0630, 0.0000, 0.0000 pp.
First accepted targeted legacy repair, two latter reverted. No significant
known review regression unresolved at freeze. Remaining gains likely require
a separately specified DOM block-sequence architecture, context-aware
ownership and independently calibrated abstention rather than broadening
the existing heuristic. Fixed final reserve was evaluated once, no further
runtime tuning. The next release is intended to be v1.1.0 after package
and platform gates; release verification is recorded separately.

### Local release preflight (frozen source, macOS arm64)
Isolated Git archive of 14ee610, build-time VERSION stamped 1.1.0:
- Forced DUB release-unittest: 103 modules passed.
- Evaluation Python unit tests: 32 passed.
- Six independent extraction/Markdown checkers: exact main content, nested
  chrome, comments, precision/recall, Markdown bounds, rich authored goldens
  all passed.
- Release-optimized CLI build and `--version`: 1.1.0.
- Metadata route actual-binary path-safety checker: 25 calls passed.
- Package create/verify/negative controls: passed.
- Packaged binary extracts authored split-article body: 1 published, 0
  quarantined. Local binary SHA-256
  `7f2e0203f0d9a6c171a0af393368a5f057ff59ca273153253ca346cdb66ab489`
  (not the published artifact).
- Final resource guard and independently reviewed output parity passed.

Publishing will use the existing tag-triggered GitHub Actions workflow;
all platform assets, metadata and checksums must pass before release is
considered verified. FairGazette production is not part of this release.
