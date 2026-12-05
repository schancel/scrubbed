# Independent Chinese development corpus (DAnIEL v2.1)

## Provenance and limits

The authors' [WADDLE repository](https://github.com/rundimeco/waddle), pinned at
`be875ce12ad9e23ef68ef7f3b0605db6d06bcdb1`, contains
[`corpora/Corpus_daniel_v2.1`](https://github.com/rundimeco/waddle/tree/be875ce12ad9e23ef68ef7f3b0605db6d06bcdb1/corpora/Corpus_daniel_v2.1)
with raw HTML, manually cleaned text/paragraph reference files, and a language
map. See [Lejeune & Zhu (2018)](https://cys.cic.ipn.mx/index.php/CyS/article/view/3062)
and [Barbaresi & Lejeune (2020)](https://aclanthology.org/2020.wac-1.2/).
This is a deliberately published research benchmark. The source repository
carries GPL-3.0; that is **not** a transfer of third-party publisher rights.
Keep source HTML, cleaned references, manifests, and per-domain reports private.
Do not redistribute this content, revisit the live article URLs, or treat
dataset availability as a permission to collect new publisher pages.

The available checkout lists 446 Chinese captures and contains 401 actual
UTF-8 HTML/reference pairs across 91 registrable domains. The paper's count
and the available source pair count are not interchangeable. Captures date
from 2011–2012, overwhelmingly older HTML layouts; this is useful as additional
development breadth, not proof about current Chinese news pages. Source
filenames encode the capture date and hostname; full original URLs are not
available in this checkout. The importer records those URLs as null, not a
fabricated article URL. Language is `zh`, with no unsupported claim about
Simplified or Traditional script.

## Reproduce privately

Use a private cache outside the Git tree. For example, with the previously
established `~/Library/Caches/scrubd-bench` corpus root and an isolated
destination cache:

```sh
umask 077
cache=$(mktemp -d "$HOME/Library/Caches/scrubd-daniel.XXXXXX")
git clone --no-checkout https://github.com/rundimeco/waddle "$cache/waddle"
git -C "$cache/waddle" checkout --detach be875ce12ad9e23ef68ef7f3b0605db6d06bcdb1
# Reuse the private benchmark virtual environment, or install equivalent pins:
# lxml==6.2.1 publicsuffix2==2.20191221 trafilatura==2.2.0
python experiments/html_main_content/import_daniel_chinese.py \
  "$cache/waddle" "$cache/import" \
  --existing-root "$HOME/Library/Caches/scrubd-bench"
python -m unittest discover -s experiments/html_main_content \
  -p 'test_import_daniel_chinese.py'
```

The `--existing-root` command above creates a **new** corpus from the current
exclusion inventory. Provide additional exclusion manifests outside the original
cache using repeated `--existing PATH`. The importer rejects an unpinned or
modified source checkout and existing output directories.

For an exact replay of this existing corpus, use the original private import
report rather than rediscovering the live cache:

```sh
python experiments/html_main_content/import_daniel_chinese.py \
  "$cache/waddle" "$cache/replayed-import" \
  --exclusion-report "$original_import/import-report.json"
```

The frozen mode verifies the original report's source revision, all 24 manifest
and original-reserve source SHA-256 hashes, row counts, and resulting exclusion
domain count before importing. It refuses missing/changed sources, duplicate
entries, or additional exclusions. The original absolute paths and their
underlying private reference files must still be available and unmodified.
Keep the report private and preserve it with the original split. If the cache
has acquired a combined final manifest (including DAnIEL reserve domains),
live discovery would incorrectly exclude that corpus's own domains on replay.
Exact frozen replay was verified after `optimization-final-combined-v1` existed:
all three split manifests remain byte-identical. No final extraction was run.

The importer excludes every registrable domain from
existing manifest host/domain/URL evidence, exact HTML digests (including
older newline normalization), and casefolded/whitespace-normalized reference
digests, including the original final-news reserve source. This does not
assert fuzzy duplicate, ownership, or publisher-group independence.
Reference markup is reduced to text and paragraph boundaries; the manual
annotation is not replaced with an extractor. Hashing reserve references is
only for exclusion, never an evaluation. No source article is fetched live.

Domain split uses SHA-256(domain) first 32 bits modulo ten:
0 final, 1/2 validation, 3–9 development. Exact source/reference duplicates
are eliminated before assigning partitions so they cannot cross splits.
A deterministic import excluded 136 existing-domain pages and one internal
duplicate; 45 listed captures lacked a paired file.

| Partition | Pages | Domains | Use |
|---|---:|---:|---|
| Development | 204 | 55 | Tuning/diagnostics only |
| Validation | 37 | 12 | Reserved; not evaluated in this round |
| Final | 23 | 4 | Frozen; no extraction or evaluation |

The private import report records 24 exclusion sources (26,561 rows counting
duplicate manifests/partitions), 7,371 excluded domains, and SHA-256 of each
manifest. The reproduced split manifests are byte-identical:

- dev: `c9bddbc5dff12cd7882a572dfcab2e1c714b29c80d91f330417b44bbfc5fbe1f`
- validation: `93de3ab89f390e5333bc5bc1035f42f9d5c78481e0570e6cc36cc43b8bd49bb2`
- final: `c2970c4e0f07a7f9798034d3a0e6b52b1c82ef5d0d43b80c9e18567583d01e08`

The new corpus is disjoint from these existing manifest domains, exact HTML
identities and normalized references. All 264 retained source hashes and
cross-partition domain/reference identities were rechecked. No validation
or final output has been generated.

## Exact development comparison

Build the same `corpus_probe.d` against initial `06271ab` and current
`e5cae66a372361a7962b8726ec603dc57b33bff3`, using the native Lexbor archive
(the Lexbor sources did not change between these revisions). For each isolated
product checkout, with `src` its root and `out` a private binary path:

```sh
ldc2 -O3 -release -I"$src/source" -of="$out" \
  "$src/experiments/html_main_content/corpus_probe.d" \
  "$src/source/effects/html_main_content.d" \
  "$src/source/effects/html_tree.d" "$src/source/effects/lexbor_ffi.d" \
  "$src/source/text/decoding.d" "$lexbor_archive"
```

Run the existing comparator with `@mozilla/readability@0.6.0`,
`jsdom@31.0.1`, `trafilatura==2.2.0`, and private `NODE_PATH`:

```sh
python experiments/html_main_content/compare_corpus.py "$cache/import/dev.json" \
  --split dev --probe initial "$initial" --probe current "$current" \
  --readability experiments/html_main_content/readability_probe.cjs --trafilatura
```

The same character-token treatment of Han/Japanese and word-token treatment
elsewhere is used by the existing comparator. Empty output scores zero; the
metric does not establish ordering, structure, or semantic relevance.

| Tool | Macro precision | Macro recall | Macro F1 | Micro F1 | Nonempty |
|---|---:|---:|---:|---:|---:|
| Scrubbed initial | 92.416% | 88.768% | 90.280% | 94.457% | 198/204 |
| Scrubbed current | 92.416% | 88.768% | 90.280% | 94.457% | 198/204 |
| Mozilla | 91.551% | 95.773% | 92.535% | 93.814% | 204/204 |
| Trafilatura | 81.520% | 96.404% | 86.582% | 87.357% | 204/204 |

Initial/current produced identical status and text for every development
case. Unlike the modern Chinese corpora, the broad historical corpus does
not show a large initial/current delta. Mozilla leads macro F1 by 2.255 pp,
primarily recall; current leads aggregate token-weighted micro F1. Do not
use this distribution to override worse results on modern Chinese sites.

For text-free failure diagnostics, build `daniel_candidate_probe.d` against
the **current** product checkout with the same LDC invocation (substitute
the probe source and output). Then:

```sh
python experiments/html_main_content/analyze_daniel_dev.py "$cache/import/dev.json" \
  --initial "$initial" --current "$current" --diagnostic "$diagnostic" \
  --readability experiments/html_main_content/readability_probe.cjs
```

The diagnostic refuses held-out or mixed manifests, reports aggregate
categories only, and uses a separately parsed lxml tree for an approximate
reference-token visibility and best-whole-node proxy. This is not the native
retained DOM or a semantic oracle; it is useful for proposing, not accepting,
general selection hypotheses.

## Development failure diagnosis

- Six empty current outputs: two fail native decoding with `binaryControl`,
  four are `abstainedBelowThreshold`. All four scored short `p` winners had
  score >=150 but text <200 bytes; lower-ranked `font`, `span`, or `td`
  candidates exceeded the text floor. Existing semantic-only alternate rescue
  cannot cover these historical generic structures. Do not globally reduce
  thresholds or bypass binary control rejection. A possible bounded
  alternative is corroborated contiguous/adjacent prose, independently low
  link density, and nonnegative ancestry, rather than domain-specific rules.
- Mozilla leads by >20 pp on 12 development pages (current mean F1 7.5%,
  Mozilla 78.6%). All reference tokens are visible in the lxml proxy; best
  whole-node F1 averages 94.0% (6 div, 2 td, 2 table, 1 article, 1 body).
  The broadest useful target is legacy body structure, not language-specific
  keyword tuning. Only 6/204 documents have article/main elements; 79 have
  at least ten table cells.
- Five selected current outputs have precision below 10% (including two
  zero-overlap). The native winners are 3 p, 1 font, 1 iframe. An independent
  synthetic iframe/non-content candidate negative test is appropriate;
  don't infer from tag alone that every failed case is recoverable.
- Nine selected cases have precision >=80%, recall <80% (mean 99.1%/67.7%;
  Mozilla 97.3%/86.4%). Cautious adjacent-prose recovery constrained by shared
  wrapper/table scope may improve recall. Blind ancestor promotion is not
  equivalent. Six cases favor current over Mozilla by >20 pp and would
  constrain such recovery.
- Two cases have low reference visibility in the independent proxy, and
  both tools agree. Do not tune around apparently unobservable references.

Alternative data leads: the publicly listed
[Chinese extraction corpus](https://github.com/wwwxmu/Dataset-for-web-main-content-extraction)
has manually annotated HTML on ten sites but lacks an explicit repository
license; it was not imported. [HPLT's annotated extraction research](https://hplt-project.org/HPLT_D3_2_Clean_and_filtered_data_sets_augmented_with_metadata.pdf)
describes a 20-language dataset but the report does not give a released
annotated corpus endpoint. Neither automatically extracted monolingual
corpora nor title-only annotation sets provide independent HTML/body gold.

No product extraction source changes, validation/final evaluations, live
publisher fetches, raw-content commits, or claims of future-site parity were
made in this round.
