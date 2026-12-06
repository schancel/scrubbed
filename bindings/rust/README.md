# Rust Bindings for `libscrubbed`

This Cargo workspace provides two crates:

- **`scrubbed-sys`**: Raw `extern "C"` bindings matching `include/scrubbed.h`.
- **`scrubbed`**: Safe, idiomatic Rust wrapper with automatic `Once`-guarded
  runtime initialization, RAII buffer cleanup (`scrubbed_free` on `Drop`), and
  typed results/errors for all 5 engines.

## Building `libscrubbed`

From the repository root, build the shared library (`libscrubbed.dylib` on
macOS, `libscrubbed.so` on Linux):

```bash
dub build --compiler=ldc2 --build=release --config=ffi
```

## Running Tests

Point `SCRUBBED_LIB_DIR` at the directory containing `libscrubbed.{dylib,so}`:

```bash
SCRUBBED_LIB_DIR="$(pwd)" cargo test --manifest-path bindings/rust/Cargo.toml
```

## Library Discovery

`scrubbed-sys/build.rs` locates `libscrubbed` in the following order (no network
downloads):

1. `SCRUBBED_LIB_DIR` environment variable (emits `-L native=<dir>`,
   `-l dylib=scrubbed`, and `-Wl,-rpath,<dir>` on Unix).
2. `pkg-config --libs scrubbed` (if installed and `scrubbed.pc` is on
   `PKG_CONFIG_PATH`).
3. Standard system library search paths.

## Usage

```rust
use scrubbed::{
    detect_language, extract_main_content, extract_main_content_markdown,
    fix_mojibake, scan_pii, structured_extract, ExtractOutcome,
};

let repaired = fix_mojibake("Hello â€” donâ€™t stop")?;
assert_eq!(repaired, "Hello — don’t stop");

if let ExtractOutcome::Selected(md) = extract_main_content_markdown(html_bytes)? {
    println!("{md}");
}

let json = structured_extract(html_bytes, None)?;
let pii = scan_pii("Email alice@example.com", true)?;
let lang = detect_language("The quick brown fox jumps over the lazy dog.")?;
```

## Threading

`scrubbed` initializes `libscrubbed` once via `std::sync::Once`. Foreign OS
threads (`std::thread`, Tokio, Rayon) are lazily attached to and cleanly
detached from the underlying D runtime by `libscrubbed` via `pthread_key_create`.
