# `scrubbed` Python Bindings

Zero-dependency Python `ctypes` bindings for `libscrubbed` (mojibake repair, HTML main-content extraction, structured HTML extraction, PII scanning/redaction, and language detection).

## Building `libscrubbed`

From the repository root:

```bash
dub build --compiler=ldc2 --build=release --config=ffi
```

This produces `libscrubbed.dylib` (macOS) or `libscrubbed.so` (Linux) in the repository root.

## Library Discovery

At runtime, `scrubbed` searches for the native shared library in the following order:

1. `SCRUBBED_LIB_PATH` — full path to `libscrubbed.dylib` or `libscrubbed.so`
2. `SCRUBBED_LIB_DIR` — directory containing `libscrubbed.dylib` or `libscrubbed.so`
3. The installed `scrubbed` package directory
4. Standard system library search (`ctypes.util.find_library("scrubbed")`)

## Usage

```python
import scrubbed

# 1. Mojibake repair
print(scrubbed.fix_mojibake("schÃ¶n"))  # "schön"

# 2. Main-content extraction (returns None on abstention)
html = "<article><h1>Title</h1><p>Substantive article text...</p></article>"
text = scrubbed.extract_main_content(html)
md = scrubbed.extract_main_content(html, markdown=True)

# 3. Structured extraction (returns parsed dict)
specs = [{"name": "lot_id", "selector": "span.lot", "regex": r"Lot #(\d+)", "type": "text"}]
data = scrubbed.structured_extract(html, field_specs=specs)

# 4. PII scanning & optional redaction
cleaned, flagged = scrubbed.scan_pii("Email alice@example.com", redact=True)

# 5. Language detection
lang = scrubbed.detect_language("The quick brown fox jumps over the lazy dog...")
```

## Running Tests

```bash
SCRUBBED_LIB_DIR=/path/to/repo \
PYTHONPATH=/path/to/repo/bindings/python \
python3 -m unittest discover -s bindings/python/tests -v
```
