# Contributing to scrubbed

Thank you for your interest in contributing to `scrubbed`.

## Supported Platforms and Prerequisites

`dub.json` currently targets:

- **macOS arm64**
- **Linux x86_64** and **Linux aarch64**

To build and test from source, install:

- **LDC** (`ldc2`, tested with `1.43.0`) and **DUB** (bundled with LDC)
- **CMake**, **Make**, and a C/C++ compiler (`cc` / `gcc` / `clang`)
- **libcurl** development headers (`libcurl4-openssl-dev` on Debian/Ubuntu, or Xcode Command Line Tools on macOS)

## Building

```sh
dub build --compiler=ldc2 --build=release
./scrubbed --version
```

The DUB `preBuildCommands` automatically compile the vendored static C
dependencies (`third_party/sqlite`, `third_party/lexbor`, and
`third_party/zstd`) without network access.

## Running Tests and Verification Gates

Run all applicable checks before opening a pull request:

```sh
# 1. Architecture & module-layer checker
ldc2 -run scripts/check_modules.d source

# 2. Full unit test suite (disable ANSI color for deterministic logs)
NO_COLOR=1 TERM=dumb dub test --compiler=ldc2

# 3. Whitespace and diff hygiene
git diff --check
```

Optional verification commands when touching packaging, notices, or SBOM
generation:

```sh
# Generate and inspect a CycloneDX 1.5 SBOM
ldc2 -run scripts/generate_sbom.d --output /tmp/sbom.cdx.json
```

## Module Layering Conventions

`scripts/check_modules.d` enforces module naming, documentation, and dependency
direction across `source/`:

- Every module must declare a `///` module doc comment or be documented in
  `source/README.md` or its directory's `README.md`.
- `domain`, `content`, and `stages` must stay pure and may not directly import
  `effects` or concrete I/O modules (`std.file`, `std.stdio`, `std.socket`,
  `std.net`, `std.process`, `std.mmfile`).
- `effects` owns concrete I/O and FFI bindings.
- `pipeline` must not import `cli` or `filters`.

See [`scripts/README.md`](scripts/README.md) for the full rule set and fixture
runner commands.

## Pull Request Guidelines

- Keep pull requests focused, minimal, and free of unrelated edits.
- Add or update `unittest` blocks for behavioral changes and bug fixes.
- Do **not** add new third-party or vendored dependencies without updating
  [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) and verifying the notice
  closure.
- For security vulnerabilities, follow [`SECURITY.md`](SECURITY.md) instead of
  opening a public issue or PR.
