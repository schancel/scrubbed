# Security Policy

## Supported Versions

Security fixes are maintained for the latest minor release in the `v1.x` line.
Older minor releases and untagged development builds (`0.0.0-dev`) do not
receive backported security patches.

| Version | Supported |
| --- | --- |
| `v1.6.x` (latest `v1.x`) | Yes |
| `< v1.6.0` | No |

## Reporting a Vulnerability

Please report suspected security vulnerabilities privately through
[GitHub Security Advisories](https://github.com/schancel/scrubbed/security/advisories/new).

Do **not** open a public GitHub issue, pull request, or discussion thread for
an undisclosed vulnerability.

When submitting a report, please include:

- The `scrubbed` version (`scrubbed --version`) and platform/architecture.
- A minimal reproducer (input document, CLI flags, or stage pipeline).
- Expected vs. observed behavior and impact assessment.

We aim to acknowledge new reports within **3 business days** and coordinate
remediation and disclosure timelines with the reporter once the issue is
reproduced.

## Vendored and Runtime Dependency Tracking

`scrubbed` statically links a small set of pinned C libraries from
`third_party/` and dynamically links select host libraries. Security advisories
against these components are tracked as follows:

- **Vendored C libraries (statically linked)**:
  - **Lexbor** (`v3.0.0`, HTML parser) — tracked in `third_party/lexbor/`.
  - **Zstandard** (`v1.5.7`, decompression + level-19 compressibility) — tracked in `third_party/zstd/`.
  - **SQLite** (`3.53.4`, local manifest store, compiled with `SQLITE_OMIT_LOAD_EXTENSION`) — tracked in `third_party/sqlite/`.
- **System dynamic libraries**:
  - `libcurl` (linked via `-lcurl`) and `zlib` (loaded via `dlopen` for gzip/DEFLATE paths) are provided by the host OS or container runtime image and inherit the host's security updates.
- **Optional operator-supplied libraries**:
  - `libpdfium` is never bundled, fetched, or loaded by default. Operators who opt into PDF extraction supply and verify their own `libpdfium` artifact.

See [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) for exact pinned
commits, file hashes, and license provenance, and run
`ldc2 -run scripts/generate_sbom.d --output sbom.cdx.json` to generate a
CycloneDX 1.5 SBOM.

## Compiler and Linker Hardening

- **Vendored C libraries (SQLite, Lexbor, Zstandard):** compiled with `-fPIC`, `-fstack-protector-strong`, and `-Wp,-U_FORTIFY_SOURCE,-D_FORTIFY_SOURCE=2`; SQLite is additionally built with `-DSQLITE_THREADSAFE=1 -DSQLITE_OMIT_LOAD_EXTENSION`.
- **Linux ELF binaries & `libscrubbed.so`:** linked with Full RELRO (`-z relro -z now`); CLI binaries enable `-pie`, and `libscrubbed.so` enables `-z nodelete`, explicit SONAME (`libscrubbed.so`), and symbol-version hiding (`source/ffi/libscrubbed.map`).
- **D compiler flags:** `-preview=dip1000` across CLI and FFI targets; `libscrubbed` statically links druntime (`-link-defaultlib-shared=false`) with zero `libcurl` dependency.
- **Container image:** `Dockerfile` verifies the pinned `ldc2` compiler tarball SHA-256 before extraction and executes the runtime image as non-root `USER 65532:65532`.

## Security Boundaries and Non-Goals

- **PII detection and redaction (`pii-four-class`)**: `scrubbed` provides
  deterministic, pattern-based L1 PII detection and redaction (email addresses,
  phone numbers, payment card numbers, and IPv4 addresses). It is **not** a
  machine-learning NER system and is **not** a HIPAA, GDPR, or PCI-DSS
  compliance guarantee. Do not rely on it alone where zero false negatives on
  free-form personal names, street addresses, or unstructured medical/financial
  text are required.
- **Untrusted input parsing**: HTML, WARC, DOCX, and JSONL inputs are treated
  as untrusted data and processed under explicit bounded memory, depth, and
  byte caps (such as `--max-jsonl-line-bytes`, `--max-jsonl-output-bytes`, and
  bounded decompression/tree budgets). Memory-safety bugs, unbounded memory
  growth, or crashes triggered by malformed input are in scope for security
  reports.
- **Local file & HTTP fetch stages**: Pipeline stages that read local files or
  fetch URLs execute with the invoking user's OS privileges. Run `scrubbed` as
  an unprivileged user (for example, the non-root `65532:65532` user in the
  provided `Dockerfile`) when processing untrusted corpora.
