# Changelog

All notable changes to `scrubbed` are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- Self-contained `libscrubbed` C ABI (`include/scrubbed.h`, `source/ffi/c_api.d`) with 10 exported `scrubbed_*` symbols (`scrubbed_version`, `scrubbed_get_max_html_bytes`, `scrubbed_set_max_html_bytes`, `scrubbed_init`, `scrubbed_free`, `scrubbed_fix_mojibake`, `scrubbed_extract_main_content`, `scrubbed_structured_extract`, `scrubbed_scan_pii`, `scrubbed_detect_language`), SONAME/`install_name`, `-z nodelete`, `packaging/scrubbed.pc.in`, and automatic `pthread_key_create` thread attach/detach (#693).
- Safe Rust bindings (`bindings/rust/`: `scrubbed-sys` and `scrubbed`) (#695).
- Zero-dependency Python `ctypes` bindings (`bindings/python/`) with platform-wheel builder (#694).
- Direct WARC/1.1 archive input (`.warc`, `.warc.gz`, `.warc.zst`) on `scrubbed run`, `--list-stages`, and optional untyped `--stage-option KEY=VALUE` (#691, #696).
- Minimal non-root `Dockerfile` with verified `ldc2` SHA-256, `SECURITY.md`, CycloneDX 1.5 SBOM generator (`scripts/generate_sbom.d`), `CONTRIBUTING.md`, `CITATION.cff`, and site SEO/GEO metadata (`llms.txt`, `robots.txt`, `sitemap.xml`, OpenGraph, JSON-LD) (#692).

### Changed
- Overhauled `README.md` and `site/index.html` with explicit "What `scrubbed` IS / is NOT" scope, honest benchmark disclosures, and C/Rust/Python/WARC/Docker usage.
- Extended `.github/workflows/release.yml` to publish `libscrubbed` SDK archives, CycloneDX 1.5 SBOM, Python platform wheels, and multi-arch GHCR container images.

## [1.5.0] - 2026-12-06

### Added
- `html-structured-extract` stage for structured field extraction from HTML documents (#690).
- `pii-four-class` `mode=redact` option for deterministic in-place PII redaction (#690).
- Local fallback path in `fix-mojibake` (#690).

### Changed
- Zero-copy Lexbor-borrowing `HtmlTree` implementation for HTML parsing and extraction (#689).
- WARC gzip decompression now reuses `inflateReset` with bulk chunk feeding (#689).

## [1.4.0] - 2026-12-05

### Added
- Bounded CLI JSONL split-fanout and per-child sidecar transport with reserved-key collision hardening (#680).
- Owned editorial article classification, root/body peer-article scanning, and metadata/alternate recall improvements (#685).
- Columnar v2: bounded streaming Parquet write buffer, `internal-source-metadata:v1` relation, and nanoarrow IPC evaluation (#687).
- Opt-in versioned carriers for unassigned forum context, nested cards, and liveblog updates (#688).

### Changed
- Unified ownership wire contract and excluded `<time>` labels from reply bodies (#682).
- Optimized `recover-source-lazy-images` fast path to avoid redundant Markdown renders and GC allocations when no bounded lazy-image witnesses exist.

### Fixed
- Exempted table cells (`<th>` / `<td>`) from boilerplate keyword pruning and discussion reply masking (#681).

## [1.3.0] - 2026-12-05

### Added
- Bounded native Parquet columnar transport with binary and UTC timestamp columns and explicit CLI columnar extraction/verification commands (#684).
- Eight opt-in HTML extraction and metadata generalizations covering serialized alternate text, table-row discussion ownership, cross-head actor resolution, qualified Dublin Core roles, and owned article headline recovery (#684).

### Fixed
- Preserved nested Parquet third-party notices in Homebrew and RPM packaging (#684).

## [1.2.0] - 2026-12-05

### Added
- Shared HTML parsing and opt-in ownership-aware HTML extraction (#678).

## [1.1.0] - 2026-12-05

### Changed
- Converged bounded HTML extraction recovery, consent indexing, and metadata extraction improvements (#655).

## [1.0.0] - 2026-09-30

### Added
- Initial stable release of `scrubbed`: single native D binary combining mojibake repair, HTML main-content extraction, PII scanning, language identification, near-duplicate detection, and multi-threaded corpus processing (#600).
- Bounded HTML metadata and keyword scans with matched pipeline benchmarks (#600).

[Unreleased]: https://github.com/schancel/scrubbed/compare/v1.5.0...HEAD
[1.5.0]: https://github.com/schancel/scrubbed/compare/v1.4.0...v1.5.0
[1.4.0]: https://github.com/schancel/scrubbed/compare/v1.3.0...v1.4.0
[1.3.0]: https://github.com/schancel/scrubbed/compare/v1.2.0...v1.3.0
[1.2.0]: https://github.com/schancel/scrubbed/compare/v1.1.0...v1.2.0
[1.1.0]: https://github.com/schancel/scrubbed/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/schancel/scrubbed/releases/tag/v1.0.0
