# scrubbed

A single native binary — and embeddable C/Rust/Python shared library
(`libscrubbed`) — that cleans web and corpus text for training, search,
and evaluation pipelines. `clean-web-document` bundles encoding repair,
HTML main-content extraction, and L1 PII scanning into one pass per
document; `scrubbed run` composes custom pipelines over local files,
JSONL streams, and WARC/1.1 archives (`.warc`, `.warc.gz`, `.warc.zst`).
Language ID, structured field extraction, ownership-aware HTML splitting,
and near-duplicate decisions are built-in stages; exact-byte dedup is
available through the document-shard overlay API. No interpreter runtime
is required for the CLI (it dynamically links the system's libcurl and
`dlopen`s libz at runtime when needed for WARC gzip or DOCX DEFLATE
entries; `libscrubbed` itself has zero `libcurl` or shared-druntime
dependencies). Fast to run, deterministic, and bounded-memory.

## Why

The usual way to clean a scraped corpus is a chain of separate Python
tools glued together with intermediate files: [ftfy](https://github.com/rspeer/python-ftfy)
for encoding repair, [trafilatura](https://github.com/adbar/trafilatura)
for extraction, langdetect for language ID, Presidio for PII, a dedup
script — each its own interpreter startup, each reading and writing the
whole document, each copying the string again.

scrubbed replaces that chain with one native pipeline: mojibake repair,
HTML main-content extraction, PII scanning, language ID, and dedup in a
single process per document, zero-copy where the data allows it, real
OS-thread parallelism across the whole corpus, no intermediate files
between stages. Where a case is covered, it's built and verified to match
the reference tool's output — see [Verified against the tools it
replaces](#verified-against-the-tools-it-replaces) below. Coverage is
still growing; the bar for anything shipped is drop-in correctness on
what it claims to cover, not "close enough."

## What it is — and what it is not

**`scrubbed` IS:**
- A fast, deterministic, bounded-memory static-HTML, WARC/1.1, and text-cleaning engine.
- Shipped as a single native CLI binary (`scrubbed`), a non-root container image (`Dockerfile`), and a self-contained C ABI shared library (`libscrubbed`) with zero-dependency Python (`bindings/python/`) and safe Rust (`bindings/rust/`) wrappers.
- Built for encoding repair (`fix-mojibake`), boilerplate-stripped HTML extraction (plain text, Markdown, CSV, XML, TEI XML), ownership-aware splitting (`html-ownership-split`), deterministic structured field extraction (`html-structured-extract`), L1 4-class PII audit/mask/redact (`pii-four-class`), model-free language ID (`language-id-detect`), MinHash near-dedup, and bounded native Parquet export/verify.

**`scrubbed` is NOT:**
- **Not a headless browser or JS renderer** (not a Firecrawl/Playwright replacement — it operates on static HTML/WARC/text).
- **Not an OCR or visual PDF layout engine** (not a Docling/Unstructured replacement for scanned PDFs or complex slide decks).
- **Not a neural NER or legal de-identification suite** (`pii-four-class` is deterministic L1 pattern/checksum matching for email, phone, payment card, and IPv4 — use it as a fast pre-filter or audit layer, not as a standalone HIPAA/GDPR NER guarantee).
- **Not a distributed cluster scheduler** (embed `libscrubbed` or invoke the CLI inside your Ray, DataTrove, Spark, Slurm, or Kubernetes workers).

## Quick start

```sh
dub build --build=release

# The whole pipeline in one command: mojibake repair -> main-content
# extraction -> PII scan, with an audit sidecar written automatically.
./scrubbed clean-web-document --input page.html --output page.txt
./scrubbed clean-web-document --input pages/ --output clean/ --threads 4

# Discover available filters and stages:
./scrubbed run --list-filters
./scrubbed run --list-stages

# Stream WARC/1.1 archives (.warc, .warc.gz, .warc.zst) directly into JSONL or a directory:
./scrubbed run --input shard.warc.gz --output - --stage main=html-main-content
./scrubbed run --input shard.warc.gz --output outdir/ --stage main=html-main-content

# Compose your own stage/filter pipeline (untyped KEY=VALUE stage options are supported):
./scrubbed run --input path/to/docs --output path/to/clean \
    --filters normalize-line-endings,strip-control
./scrubbed run --input - --output - --jsonl-fields text --jsonl-meta-field _scrubbed \
    --jsonl-on-quarantine passthrough --dataset-namespace jobs --source-key feed \
    --max-jsonl-line-bytes 65536 --max-jsonl-output-bytes 131072 \
    --stage clean=text-transform --filter fix-mojibake \
    --stage sf=html-structured-extract \
    --stage main=html-main-content \
    --stage lang=language-id-detect \
    --stage pii=pii-four-class --stage-option mode=redact

# Print the version and exit:
./scrubbed --version
```

See [docs/cli-commands.md](docs/cli-commands.md) for the full command and
flag reference (WARC/1.1 input, JSON config, JSONL streaming,
`--dry-run`/`--explain`, error journaling and resumable manifests, shell
completion, and more).

## Embed via C ABI, Rust, or Python (`libscrubbed`)

You can call `scrubbed`'s core engines in-process from C, Rust, Python, or
any FFI-capable language without subprocess startup overhead:

```sh
# Build the self-contained shared library (libscrubbed.dylib / libscrubbed.so):
dub build --compiler=ldc2 --build=release --config=ffi
```

- **C header**: [include/scrubbed.h](include/scrubbed.h) — 7 exported `scrubbed_*` symbols covering mojibake repair, HTML main-content extraction (text or Markdown), structured HTML extraction, L1 PII scanning/redaction, and language detection. Foreign OS threads are lazily attached/detached via `pthread_key_create`.
- **Rust**: [bindings/rust/README.md](bindings/rust/README.md) (`scrubbed-sys` + safe `scrubbed` crate with RAII buffer cleanup and `std::thread`/Tokio/Rayon concurrency support).
- **Python**: [bindings/python/README.md](bindings/python/README.md) (zero-dependency `ctypes` package, tested under `ThreadPoolExecutor`).

## Container, security, and supply chain

- **Docker**: [Dockerfile](Dockerfile) builds a minimal non-root `debian:12-slim` image with the full third-party license/notice closure.
- **Security & CVE policy**: [SECURITY.md](SECURITY.md) documents vulnerability reporting, response targets, C/ELF hardening flags, and vendored C dependencies.
- **SBOM**: `ldc2 -run scripts/generate_sbom.d --output sbom.cdx.json` generates a CycloneDX 1.5 JSON SBOM covering the binary and vendored dependencies.
- **Project metadata**: [CHANGELOG.md](CHANGELOG.md), [CONTRIBUTING.md](CONTRIBUTING.md), [CITATION.cff](CITATION.cff), and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Examples

Every gallery example runs against the release binary in CI:

- [Quickstart](examples/pipelines/quickstart/)
- [`clean-web-document`](examples/pipelines/clean-web-document/)
- [Extraction formats](examples/pipelines/extract-formats/)
- [Custom composition and language ID](examples/pipelines/custom-composition/)
- [Near-duplicate decisions](examples/pipelines/near-dedup/)
- [PII policies](examples/pipelines/pii-policy/)
- [Metadata routing](examples/pipelines/route-metadata/)
- [Local crawling](examples/pipelines/crawl/)

See [the task-example guide](docs/task-examples.md) for the checked fixture
shape. There are no S3, native Arrow IPC, native-Windows, or
distributed-execution examples because those are not shipped CLI
capabilities (bounded native Parquet export/verify is shipped as an
experimental opt-in command: `columnar-export` / `columnar-verify`).

## Installing a prebuilt binary

[`.github/workflows/release.yml`](.github/workflows/release.yml) builds
and publishes `.tar.gz` release archives (macOS arm64, Linux
x86_64/aarch64), Debian packages, and build provenance automatically on
every `v*` tag.

On Apple Silicon running macOS 15 (Sequoia) or later:

```sh
brew install schancel/scrubbed/scrubbed
```

Homebrew automatically adds the tap when the fully qualified formula is
installed; a separate `brew tap` command is not needed.

On Debian 12+ or Ubuntu 24.04+ (amd64 or arm64):

```sh
arch="$(dpkg --print-architecture)"
curl -fLO "https://github.com/schancel/scrubbed/releases/download/v1.5.0/scrubbed_1.5.0-1_${arch}.deb" &&
sudo apt install "./scrubbed_1.5.0-1_${arch}.deb"
```

Omit `sudo` in a root shell. Direct archives are available on the
[v1.5.0 release](https://github.com/schancel/scrubbed/releases/tag/v1.5.0).
`SHA256SUMS` is published for mirrors and reproducibility, not presented as
authentication when downloaded from the same release as the artifacts.
Signed workflow attestations are the release provenance mechanism. RPM
packaging remains tested build work, but is not published because the release
binary's libcurl linkage still needs a clean Fedora-native build path.

## Windows: via WSL2, not a native port

There's no native Windows `.exe` build, and none is planned as a drop-in
port -- POSIX-specific subsystems run throughout (`dlopen` for zlib, a
`sigaction`-based `SIGINT` handler, `mmap`-based zero-copy reads), none
of which map directly to Windows APIs.

WSL2 is a different story: it runs a genuine Linux kernel, not a
syscall-translation shim. The *existing* Linux x86_64 build and `.deb`
package (build, a real multi-file `clean-web-document` corpus run, and a
clean-machine `.deb` install) ran correctly end to end against a real
Linux kernel running the same way WSL2 does -- a real kernel inside a
lightweight VM, not native Windows hardware itself. That's strong
supporting evidence, not a genuine-WSL2-verified claim: the evaluation
couldn't reach an actual WSL2/Windows host. See
[docs/wsl2-evaluation.md](docs/wsl2-evaluation.md) for the exact commands
and output, including what's still unverified (a real `/mnt/c` mount).

## Verified against the tools it replaces

- **Encoding repair vs. ftfy** — on its Latin-1/Windows-1252 scope,
  scrubbed's mojibake repair matches ftfy exactly against ftfy's own test
  corpus: all 39 corrupted cases in scope fixed, all 48 clean cases left
  untouched. Other encodings and general mixed-encoding detection aren't
  covered yet.
- **Language ID vs. langdetect** — 100% classification agreement (11/11)
  on a real held-out fixture run, across scrubbed's 17 supported languages
  (11 Latin-script, plus 6 Brahmic-family: Hindi, Bengali, Tamil, Telugu,
  Gujarati, Punjabi). See [docs/language-id.md](docs/language-id.md).
- **Main-content extraction vs. trafilatura** — matches trafilatura's
  held-out gold answers on the pages it successfully parses today. Full
  methodology and the current, actively-tracked coverage gap are in
  [docs/html-main-content.md](docs/html-main-content.md).

## Performance

On a `-O3`/release build, an exact-output mojibake-repair run over
131,072 repeated lines: scrubbed at 0.152–0.156s vs. pinned ftfy at
3.698–4.076s (roughly 24–27x). This is one task-specific benchmark, not a
general corpus-speed claim — see [benchmarks/README.md](benchmarks/README.md)
and [examples/pipeline-benchmark/run.sh](examples/pipeline-benchmark/run.sh)
for the reproducible matched-pipeline harness and methodology.

## What it does

- **Mojibake/encoding repair** for Latin-1/Windows-1252, with a
  conservative badness scorer that only fixes evidenced spans and leaves
  ambiguous ones alone.
- **HTML main-content extraction** (link-density/tag-table heuristics,
  boilerplate/nav/ad/footer removal), with three bounded mechanical export
  formats from `extract --format=...`:
  - `main-content-markdown` — the boilerplate-stripped article **as
    Markdown** (headings, lists, links, emphasis), not just flattened
    plain text. Same selection as `clean-web-document`/`html-main-content`,
    rendered by the same converter as whole-page `markdown` below, scoped
    to only the winning subtree.
  - `markdown` — the *whole page*, unfiltered, converted to Markdown
    (nav/ad/footer included as-is; use `main-content-markdown` above for a
    clean article).
  - `tree-json` — the bounded selected parse tree as JSON.
- **Four-class PII scanner** (email/phone/card/IPv4) with report, mask,
  and opt-in redact modes, publishing a content-free audit sidecar. This
  is deterministic pattern matching, not complete de-identification, name
  recognition, or model-backed NER.
- **Exact-byte deduplication** across a corpus, via an overlay on the
  document-shard API.
- **Deterministic, model-free language identification** — no embedded
  model, no network call — reachable from the same generic pipeline as
  every other stage (`run --stage id=language-id-detect`).
- **Per-document quality signal**: order-0 token entropy plus compression
  ratio, for flagging degenerate/repetitive text
  ([docs/compressibility-annotate.md](docs/compressibility-annotate.md)).
- **HTML entity decoding** (all 2,231 WHATWG named references),
  smart-quote and line-ending normalization, and a JSONL streaming mode
  (`--input - --output -`) for pipelines that only need specific text
  fields touched.
- **Real parallelism** across files (OS threads, not green threads),
  zero-copy mmap reads, atomic output writes, and an opt-in SQLite-backed
  error journal/manifest for resuming interrupted local runs.
- **Crawling**: a `crawl` subcommand (fetch, discover links, and save raw
  HTML with a concurrent, resumable frontier) built on a bounded WARC/1.1
  reader (plain, gzip, and zstd-compressed; read-only), a durable crawl
  frontier with permanent duplicate-rejection, bounded HTTP fetch, and
  HTML link discovery. Fetch + discover + save raw only — no mojibake
  repair or metadata/main-content/PII stages; use `clean-web-document` as
  a separate later pass over the raw output.
- **Metadata, tags, rights, and chunking**: deterministic title/author/
  date/URL extraction, declared topical-tag extraction, a source-rights
  policy engine for permission/takedown decisions, and structured
  chunking with stable content-addressed chunk IDs and JSONL output
  (library-only; no CLI path yet for the last two).

## Status

Released (`v1.5.0`+, actively developed on `main`) and ready for local,
single-machine corpus runs as well as in-process C/Rust/Python worker
embedding via `libscrubbed`. Multi-terabyte cluster runs under Ray,
DataTrove, Spark, Slurm, or Kubernetes have not yet been benchmarked on a
representative cluster — see [TODO.md](TODO.md) for current priorities and
[CHANGELOG.md](CHANGELOG.md) for release history.

Deeper engineering write-ups (native HTML parser selection, S3
capability, WARC compression, packaging) live under [docs/](docs/).

## Support

scrubbed is free, MIT-licensed, and built in the open -- and also genuinely
costs real time, expertise, and money to build and maintain: compute for
development and benchmarking, and the hours that went into the pipeline,
the test suite, and the docs you're reading. If it's useful to you or your
team, saved you time, or just makes your data pipeline suck less, consider
chipping in:

- [GitHub Sponsors](https://github.com/sponsors/schancel)
- [PayPal](https://paypal.me/intentionallyblank)
- [Patreon](https://www.patreon.com/givelotus)
- [Newsletter](https://shablag.substack.com) -- free, if you'd rather just follow along

Every bit helps and is genuinely appreciated -- thank you to anyone who
does. None of it is required: the project stays MIT-licensed and fully
open either way, no paywalled features, no nagging.

## License

MIT.
