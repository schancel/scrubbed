# Changelog

All notable changes to `scrubbed` are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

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
