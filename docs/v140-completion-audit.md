# Scrubbed v1.4.0 Completion Audit

Baseline: released `v1.3.0` (`d29dfabe5934989eb3c27ccd53a34d57835a410a`, workflow run `47611793754`, signed assets and SLSA v1 attestations verified).
Frozen executable runtime candidate: **`b51cfa7a8a8a8983da133d860218aaf08254d8f9`** (`git diff --quiet b51cfa7 HEAD -- source parquet-d dub.json`).
No post-final tuning, no default promotion outside `#681`, no merge, no `v1.4.0` release, and no FairGazette deployment without separate authorization.

## Summary Matrix

| Workstream | Branch / Commit | Independent Review | Verified Outcome |
|---|---|---|---|
| `#681` Default-path table header bug | `fix/v140-table-header-681` (`9076216`) | PASS (after fixing `discussionReplyMask` + invariants) | Exempted `th`/`td` from boilerplate id/class substring pruning in `excludedFromText` and `discussionReplyMask`. Preserved `display:none`, `nav`, consent overlays, `<table class="sidebar">`, `<tr class="footer">`. 114/114 modules pass. |
| `#682` Ownership wire cleanups | `fix/v140-ownership-wire-682` (`cd74ea1`) | PASS | Unified `alternate-representations:v1` `"version"` from integer `1` to `"alternate-representations:v1"`; excluded `<time>` metadata labels (e.g. `"edited"`) from `semantic-document:v1` `replies[].body`; documented & test-pinned `child:v1:` producer+profile keying, all 7 status-only shapes, and `anchor.text` string `""` invariant. 114/114 D + 150/150 Python pass. |
| `#680` CLI split-fanout + per-child sidecar | `feat/v140-cli-split-sidecar-680` (`056371a`) | PASS (after pre-cap sidecar check, embedded-newline/duplicate-key rejection, reserved key quarantine) | Added opt-in `--jsonl-split-fanout` and `--max-jsonl-children-per-record` (default 64) emitting per-child stdout JSONL (`documentId`, `parentId`, `childOrdinal`, content) + matching `document-metadata:v2` sidecar records with all 4 sections and atomic per-root quarantine. Default non-splitting CLI/JSONL/sidecar unchanged. 115/115 modules + release CLI smoke + side-output proof pass. |
| `#685` Plain `<article>` classification & recall | `feat/v140-article-classification-685` (`21e9af3`) | PASS (after `<body>` fallback for wrapped multi-article cards without `<main>`) | Fixed `ownedArticleOwnerFromFacts` so unique `<article>` under `<main>` (or `<body>`) with heading + substantial prose classifies as `article` while rejecting nav-only, stubs, forums, and multi-article index/card feeds. Fixed JSON-LD `NewsArticle` subtypes (`declaredCanonicalPage`), underscore `lang="de_DE"` -> `de-de`, `publisher-name` (`WebPage.mainEntity`, `Organization` subtypes, parameterized `ld+json`), optional `-modal-content` republish wrapper, and diagnosed `no-source-map` (`selectedStructuredData`). 114/114 D + 150/150 Python pass. |
| Lazy-image GC hotspot (`recover-source-lazy-images`) | `perf/v140-lazy-image-hotspot` (`c8966c8`) | PASS (after flake-resistant 3-run min alloc test + 64-image upper-bound test) | Stack-allocated witness pre-check skips redundant legacy Markdown render when 0 (or >64) eligible lazy images exist. 100% byte-exact parity against `v1.3.0`; cuts `ownership-post-source-131071` GC/doc by **21.6% (1w) / 20.5% (4w)** and p50 by **10.1% (1w) / 11.8% (4w)**. |
| Columnar v2 (`parquet-d` streaming + `internal-source-metadata:v1` + `nanoarrow` eval) | `experiment/v140-columnar-v2` (`cd4cdd7`) | PASS | Bounded `128 KiB` streaming write buffer + `ColumnBuffer.reset()` cuts 100k-row `entropy/uncompressed` elapsed ratio from `1.61×` to **`0.915×`** at **`5.14 MiB` RSS** (vs `228.8 MiB` buffered), `entropy/zstd` **`1.024×`** at **`9.03 MiB` RSS**, 100% byte-identical SHA-256. Implemented 45-column `internal-source-metadata:v1` Parquet relation (6/6 PyArrow repacks, 14/14 negative rejections, DuckDB roundtrip; licensed v1 profiles untouched). Documented honest **NO-GO / defer** for `nanoarrow` in `docs/columnar-arrow-ipc-evaluation.md`. |
| Opt-in architecture carriers & liveblog updates | `experiment/v140-carriers` (`46283e0`) | PASS (after fixing direct-parent foreign `itemscope` check in `html_liveblog_updates.d:230`) | Added three strictly opt-in `html-ownership-split` flags with atomic fallback on cap/budget overflow: `carry-unassigned-discussion-context` (SMF-style forums + bounded `unassignedContext`), `recover-nested-article-cards` (`nested-article-cards:v1` with exact disjoint retained-node union), and `recover-liveblog-updates` (`liveblog-updates:v1`). 116/116 D + 150/150 Python pass. |
| Fresh fair-use corpus custody | `experiment/v140-corpus-custody` (`1d9e537`) | Verified via `test_v140_corpus_custody.py` (154 Python tests) | 117 fresh disjoint pages across 28 families (`dev` 36 / 10 fam, `validation` 37 / 8 fam, sealed `final` 44 / 10 fam), zero overlap with 8,401 historical+v1.3.0 domains and 23,821 raw hashes. Integrates staged 20-pair FAQ reserve (`faq-dev`) and fair-use rolling liveblogs (FR/DE/ES). |

## Unified Candidate Verification (`b51cfa7`)
- `ldc2 -run scripts/check_modules.d source`: `module check: ok`
- `(cd parquet-d && dub test --compiler=ldc2)`: `8/8 modules passed`
- `NO_COLOR=1 TERM=dumb dub test --compiler=ldc2`: **`118/118 modules passed unittests`**
- `dub build --compiler=ldc2 --build=release`: succeeded (binary SHA-256 `5de6c708d25431b36c225b4ac65b0b097956df35ffe6fc19276468133343b364`)
- Python suite (`experiments/html_semantic`): **`154 tests passed (11 skipped)`**
- `git diff --check d29dfab..HEAD`: clean

## Offline FairGazette Compatibility Gate
- Default `html-main-content-markdown` parity vs official released `v1.3.0` (`cd4c4c55...`) on FairGazette's 14 synthetic inputs: **13/14 byte-identical**; sole diff is `03-table-header-repair` where `#681` fixes `| Station |  |` → `| Survey year | Station |`.
- End-to-end CLI `--jsonl-split-fanout --sidecar-output` on FairGazette's 14 synthetic inputs: 12 roots emitted (14 children, 14 matching `document-metadata:v2` sidecar records, 2 atomically quarantined), **7/7** `<article>` fixtures classified as `article` (vs 2/11 previously), and 100% unified `"alternate-representations:v1"` version strings.

## Matched Counted Native Resource Benchmark (`v1.3.0` `d29dfab` vs frozen `b51cfa7`)
70 admitted development pages, 8 balanced rotations, 1 & 4 workers (`experiments/html_semantic/evidence/v140-b51cfa7-resource-counted.jsonl`):

| Mode | Workers | Paired p50 | Paired p95 | Paired GC/doc | Paired RSS | Content SHA equal |
|---|---:|---:|---:|---:|---:|:---:|
| `html-main-content-markdown` | 1 | `0.939×` | `0.936×` | `1.0000×` | `1.001×` | True (meta True) |
| `html-main-content-markdown` | 4 | `0.921×` | `0.732×` | `1.0132×` | `0.992×` | True (meta True) |
| `native-shared-article` | 1 | `0.956×` | `1.021×` | `1.0002×` | `1.004×` | True (meta True) |
| `native-shared-article` | 4 | `1.019×` | `1.004×` | `1.0008×` | `1.017×` | True (meta True) |
| `ownership-gen-source-511` | 1 | `1.046×` | `1.053×` | `1.0008×` | `1.004×` | True |
| `ownership-gen-source-511` | 4 | `0.982×` | `0.897×` | `1.0073×` | `0.980×` | True |
| `ownership-post-source-131071` | 1 | **`0.899×`** | `0.968×` | **`0.7845×`** | `1.017×` | True |
| `ownership-post-source-131071` | 4 | **`0.882×`** | `0.965×` | **`0.7946×`** | `1.018×` | True |

## One-Shot Sealed v1.4.0 Final Evaluation (44 pages, 10 families)
Admitted strictly once via `admit_v140_final_once` (admission identity `c8d3ac1b0ea8a94f7cd5eba2f92effdd5ac6c815adef53ffb333d6df4cb17719`; zero overlap with v1.3.0 final markers verified).
Evidence files:
- `experiments/html_semantic/evidence/v140-b51cfa7-dev-aggregate.json` (`efc3eb83...`)
- `experiments/html_semantic/evidence/v140-b51cfa7-validation-aggregate.json` (`f22789ce...`)
- `experiments/html_semantic/evidence/v140-b51cfa7-final-aggregate.json` (`5e7d3d99...`)
- `experiments/html_semantic/evidence/v140-b51cfa7-final-freeze.json`

| Final Cohort | Pages | Macro P / R / F1 | Micro F1 | Primary Kinds | Notable Wire / Evidence |
|---|---:|---:|---:|---|---|
| `editorial-final` | 15 | 79.38 / 98.97 / 87.77% | 89.01% | `other: 15` | 15/15 stdout↔sidecar exact, 0 `no-source-map` |
| `editorial-final-multilingual` | 15 | 58.83 / 94.27 / 67.30% | 68.75% | `article: 5, other: 10` | 5/5 `main/article/h1` pages classified `article`; 103 discussion vertices |
| `forum-final` | 12 | 90.79 / 47.46 / 52.71% | 55.61% | `forum: 3, other: 9` | 25 discussion vertices (Discourse/phpBB recovered; FluxBB abstained) |
| `liveblog-final` | 2 | 59.65 / 99.76 / 72.69% | 79.80% | `other: 2` | `recover-liveblog-updates` activated `0/2` (JSON-LD vs DOM microdata) |

Across all 117 pages (`dev` + `validation` + `final`): **125/125** exact stdout↔sidecar `documentId`/`parentId`/`childOrdinal` matches, **0** non-string `alternate-representations:v1` versions, **0** `no-source-map` regressions. `faq-dev` (20-pair official FAQ reserve): `1/1` `article`, macro F1 `96.57%`.

## Honest Remaining Boundaries (Next Campaign)
1. **Liveblog JSON-LD `liveBlogUpdate` support**: real FR/DE/ES rolling liveblogs in this corpus publish `LiveBlogPosting` in JSON-LD rather than DOM microdata (`itemscope`), so `recover-liveblog-updates` activated `0/8` on real liveblogs despite passing all authored microdata tests.
2. **Additional forum protocols**: FluxBB threads in `forum-final` abstained (`0` forum vertices), and no SMF threads passed privacy screening in this cohort (so `carry-unassigned-discussion-context` remains validated on authored SMF fixtures only).
3. **Editorial precision & non-`<article>` news layouts**: news publishers that wrap articles in `<div>` rather than `<article>` still classify as `other` under strict ownership rules (conservative by design; do not infer ownership from CSS classes alone).
4. **RPM archive construction**: `packaging/rpm/` notices were verified in v1.3.0; full `.rpm` archive build in disposable Linux CI remains a follow-up item.
