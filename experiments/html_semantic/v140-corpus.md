# v1.4.0 independent source reserve

This fresh v1.4.0 source-only reserve was assembled by an independent Corpus Custodian before any v1.4.0 final extractor admission. It contains zero overlap with the consumed v1.3.0 44-page final holdout or any historical/v1.3.0 admitted partition. The public registry (`v140-corpus-seals.json`) publishes aggregate counts and exact manifest SHA-256 seals only; raw third-party HTML, extracted text, source URLs, domain/publisher identities, per-document references, raw labels, and local private paths remain private under restricted filesystem permissions (`0700`).

Retrieval used generic `ScrubbedBenchmark/1.0` headers, respected `robots.txt` per host and per URL, followed same-host redirects only, enforced bounded reads (`<= 2 MiB`) with polite per-host rate limiting, and recorded capture dates and `robots.txt` SHA-256 hashes for provenance and deletion. Private benchmark captures are fair-use research only, with no republication or syndication. No account login, paywall circumvention, CAPTCHA solving, or anti-bot challenge bypass was used.

## Partition summary

| Partition | Pages | Families | Editorial / liveblog / forum / FAQ | Languages | Native tables | Blockquotes | Liveblog updates | Complete forum posts | Q&A pairs |
|---|---:|---:|---|---|---:|---:|---:|---:|---:|
| Development | 36 | 10 | 27 / 3 / 5 / 1 | en 21, de 5, fa 5, fr 3, ar 2 | 0 | 1 | 51 | 58 | 20 |
| Validation | 37 | 8 | 30 / 3 / 4 / 0 | en 19, ar 5, fr 5, ru 5, de 3 | 0 | 121 | 60 | 16 | 0 |
| Final (sealed) | 44 | 10 | 30 / 2 / 12 / 0 | en 27, de 5, fa 5, ru 5, es 2 | 24 | 4 | 26 | 137 | 0 |
| **Total** | **117** | **28** | **87 / 8 / 21 / 1** | **en 67, de 13, fa 10, ru 10, fr 8, ar 7, es 2** | **24** | **126** | **137** | **211** | **20** |

## Coverage highlights for v1.4.0 gaps

- **Plain semantic news & metadata (`#685`)**:
  - `dev` includes 5 `<main><article><h1>` pages, 25 JSON-LD typed articles/liveblogs, 10 pages with JSON-LD `publisher.name`, and **5 pages with underscore `<html lang>` (`en_US`)**.
  - `validation` includes 9 `<main><article><h1>` pages, 18 JSON-LD typed articles/liveblogs, and 8 pages with JSON-LD `publisher.name`.
  - `final` (sealed) includes 12 `<main><article><h1>` pages, 27 JSON-LD typed articles/liveblogs, and 10 pages with JSON-LD `publisher.name`.
- **Multi-family Arabic and non-Latin / European editorials**:
  - Independent, disjoint families across Arabic (`dev` 2, `validation` 5), Persian (`dev` 5, `final` 5), Russian (`validation` 5, `final` 5), German (`dev` 5, `validation` liveblog 3, `final` 5), French (`dev` liveblog 3, `validation` 5), and Spanish (`final` liveblog 2).
- **Rolling liveblogs (source-visible updates)**:
  - Three disjoint publisher families with both `LiveBlogPosting` JSON-LD and static source-visible update blocks: `liveblog-dev` (3 pages, 51 updates), `liveblog-validation` (3 pages, 60 updates), and sealed `liveblog-final` (2 pages, 26 updates).
- **Unseen conventional forum threads (complete visible single-page captures only)**:
  - Disjoint families across three distinct forum engines in `dev` (`phpbb` + `discourse`, 5 pages, 58 posts), `validation` (`discourse`, 4 pages, 16 posts), and sealed `final` (`fluxbb` + `phpbb` + `discourse`, 12 pages, 137 posts).
- **Staged official FAQ reserve integration**:
  - The previously staged 1-page, 20-pair official FAQ reserve (original unadmitted manifest seal `702c7d98230b7dd8a8eb9a885ae7893337527eaa325bea61bb64f0c8a83357c8`) was verified against its original seal and all historical/v1.3.0 exclusions, then cleanly integrated into `dev` as `faq-dev` (seal `8f16d61061a08d5adacd8a014972535635930226cc631a6f30cd9238d26e4cd8`).
- **Tables, quotes, and lazy-image attributes**:
  - 24 native HTML tables (labelled using `post_release_source_labels.cell_text` physical grid geometry) in `editorial-final-multilingual`, 126 blockquotes across partitions, and 11 lazy-attribute (`data-src`/`data-lazy-src`/`data-srcset`) editorial images across `dev` and `validation`.

## Deduplication and custody verification

Every admitted page was screened against the combined historical + v1.3.0 exclusion ledger (8,401 registrable domains, 7,769 domain-label family proxies, 20,326 normalized URLs, 23,821 raw HTML hashes, and 21,920 reference hashes + MinHash sketches), including the consumed v1.3.0 final holdout without extracting it. Cross-partition disjointness is enforced across `dev`, `validation`, and `final` on registrable domain, domain-label family proxy, publisher family, normalized URL, raw HTML SHA-256, and reference text digest.

## Network, access, and quality boundaries encountered

- **HTTP 403 / robots.txt restrictions**: Several candidate editorial and forum hosts returned HTTP 403 on homepage or `robots.txt`, or disallowed `ScrubbedBenchmark/1.0` in `robots.txt`; all were skipped immediately with no retry or bypass.
- **Historical overlap screening**: Two candidate official statistical table hosts failed registrable-domain/family-proxy screening against the combined historical + v1.3.0 ledger and were excluded before capture.
- **JS-only shells & short/incomplete captures rejected**: One candidate Arabic publisher rendered a JS-only shell (zero static article paragraphs) and was rejected and replaced by a static-HTML Arabic investigative journalism family; another Arabic candidate yielded short landing fragments and was rejected by the source-only annotator. Paginated forum threads, single-post threads, and forum threads containing personal email addresses in post bodies were rejected.
- **Native tables in `dev`/`validation`**: Because the two candidate statistical table domains overlapped with historical exclusions, native HTML tables are currently concentrated in `editorial-final-multilingual` (24 tables), while `dev` and `validation` focus on semantic news, quotes, lazy images, liveblogs, forums, and the 20-pair FAQ.

## One-shot final freeze rule

`final` (44 pages, 10 families) is **sealed** and MUST NOT be extracted until the coordinator explicitly authorizes a one-shot final freeze. `v140_corpus_custody.admit_v140_final_once` enforces an exclusive `fcntl.LOCK_EX` admission ledger that checks both v1.4.0 and prior v1.3.0 admission markers, failing closed on any overlapping raw capture hash or legacy marker lacking an overlap inventory.
