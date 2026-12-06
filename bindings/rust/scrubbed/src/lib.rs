//! Safe, idiomatic Rust bindings for `libscrubbed`.
//!
//! Runtime initialization is performed automatically and idempotently on first
//! use via [`std::sync::Once`]. Foreign OS threads (including `std::thread`,
//! Tokio blocking threads via `tokio::task::spawn_blocking`, and Rayon workers)
//! are lazily attached to and detached from the underlying D runtime by
//! `libscrubbed` itself.

use std::error::Error;
use std::ffi::{c_char, c_int, c_void, CStr};
use std::fmt;
use std::ptr;
use std::slice;
use std::sync::atomic::{AtomicI32, Ordering};
use std::sync::Once;

use scrubbed_sys as sys;

static INIT_ONCE: Once = Once::new();
static INIT_STATUS: AtomicI32 = AtomicI32::new(sys::SCRUBBED_ERR_INIT);

/// Error codes returned by `libscrubbed`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ScrubbedError {
    /// Invalid argument (e.g. malformed custom field specs JSON).
    InvalidArg,
    /// Input or output contained invalid UTF-8.
    InvalidUtf8,
    /// Input or output exceeded a configured safety limit (e.g. >1 MiB HTML).
    Limit,
    /// HTML or data parsing failed.
    Parse,
    /// Memory allocation failed.
    Oom,
    /// Runtime initialization failed.
    Init,
    /// Unexpected internal error inside `libscrubbed`.
    Internal,
}

impl fmt::Display for ScrubbedError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::InvalidArg => write!(f, "invalid argument"),
            Self::InvalidUtf8 => write!(f, "invalid UTF-8"),
            Self::Limit => write!(f, "resource limit exceeded"),
            Self::Parse => write!(f, "parse error"),
            Self::Oom => write!(f, "out of memory"),
            Self::Init => write!(f, "runtime initialization failed"),
            Self::Internal => write!(f, "internal libscrubbed error"),
        }
    }
}

impl Error for ScrubbedError {}

/// Outcome of main-content extraction.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ExtractOutcome {
    /// Main content was selected and extracted.
    Selected(String),
    /// No main content was selected (boilerplate-only or below threshold).
    Abstained,
}

/// Result of scanning UTF-8 text for PII.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PiiScanResult {
    /// Output text (redacted when `redact == true`, original text otherwise).
    pub text: String,
    /// `true` if one or more PII matches were detected.
    pub flagged: bool,
}

/// RAII guard for a C-heap buffer allocated by `libscrubbed`.
///
/// Frees the pointer via `scrubbed_free` on drop, guaranteeing zero leaks even
/// on early returns or panics.
struct OwnedCBuffer {
    ptr: *mut c_char,
    len: usize,
}

impl OwnedCBuffer {
    /// # Safety
    /// `ptr` must be null or a buffer allocated by `libscrubbed` with at least
    /// `len` initialized bytes.
    unsafe fn from_raw(ptr: *mut c_char, len: usize) -> Self {
        Self { ptr, len }
    }

    fn as_bytes(&self) -> &[u8] {
        if self.ptr.is_null() || self.len == 0 {
            &[]
        } else {
            // SAFETY: `ptr` is non-null and valid for `len` bytes until drop.
            unsafe { slice::from_raw_parts(self.ptr as *const u8, self.len) }
        }
    }

    fn into_utf8_string(self) -> Result<String, ScrubbedError> {
        let s = std::str::from_utf8(self.as_bytes()).map_err(|_| ScrubbedError::InvalidUtf8)?;
        Ok(s.to_owned())
    }
}

impl Drop for OwnedCBuffer {
    fn drop(&mut self) {
        if !self.ptr.is_null() {
            // SAFETY: `ptr` was returned by `libscrubbed` and has not been freed.
            unsafe {
                sys::scrubbed_free(self.ptr as *mut c_void);
            }
            self.ptr = ptr::null_mut();
            self.len = 0;
        }
    }
}

fn status_to_error(code: c_int) -> ScrubbedError {
    match code {
        sys::SCRUBBED_ERR_INVALID_ARG => ScrubbedError::InvalidArg,
        sys::SCRUBBED_ERR_INVALID_UTF8 => ScrubbedError::InvalidUtf8,
        sys::SCRUBBED_ERR_LIMIT => ScrubbedError::Limit,
        sys::SCRUBBED_ERR_PARSE => ScrubbedError::Parse,
        sys::SCRUBBED_ERR_OOM => ScrubbedError::Oom,
        sys::SCRUBBED_ERR_INIT => ScrubbedError::Init,
        _ => ScrubbedError::Internal,
    }
}

fn slice_to_c_ptr(bytes: &[u8]) -> (*const c_char, usize) {
    if bytes.is_empty() {
        (ptr::null(), 0)
    } else {
        (bytes.as_ptr() as *const c_char, bytes.len())
    }
}

fn ensure_init() -> Result<(), ScrubbedError> {
    INIT_ONCE.call_once(|| {
        // SAFETY: `scrubbed_init` is idempotent and thread-safe.
        let rc = unsafe { sys::scrubbed_init() };
        INIT_STATUS.store(rc, Ordering::Release);
    });
    let rc = INIT_STATUS.load(Ordering::Acquire);
    if rc == sys::SCRUBBED_OK {
        Ok(())
    } else {
        Err(status_to_error(rc))
    }
}

/// Return the version string compiled into `libscrubbed`.
pub fn version() -> &'static str {
    // SAFETY: `scrubbed_version` returns a static NUL-terminated ASCII string.
    let ptr = unsafe { sys::scrubbed_version() };
    if ptr.is_null() {
        ""
    } else {
        unsafe { CStr::from_ptr(ptr) }.to_str().unwrap_or("")
    }
}

/// Return the current maximum HTML input size (in bytes) accepted by HTML
/// extraction functions (default: 1 MiB).
pub fn get_max_html_bytes() -> usize {
    // SAFETY: atomic read with no preconditions.
    unsafe { sys::scrubbed_get_max_html_bytes() }
}

/// Set the maximum HTML input size (in bytes) accepted by HTML extraction
/// functions. Valid range: `1024..=16_777_216` (1 KiB..16 MiB), or `0` to
/// reset to the 1 MiB default.
pub fn set_max_html_bytes(max_bytes: usize) -> Result<(), ScrubbedError> {
    // SAFETY: atomic store with range validation inside `libscrubbed`.
    let rc = unsafe { sys::scrubbed_set_max_html_bytes(max_bytes) };
    if rc == sys::SCRUBBED_OK {
        Ok(())
    } else {
        Err(status_to_error(rc))
    }
}

/// Explicitly initialize the `libscrubbed` runtime (optional; all functions
/// initialize lazily on first call).
pub fn init() -> Result<(), ScrubbedError> {
    ensure_init()
}

/// Repair UTF-8 mojibake (Latin-1/CP1252 or Windows-1251 mis-decodings).
pub fn fix_mojibake(input: &str) -> Result<String, ScrubbedError> {
    ensure_init()?;

    let (in_ptr, in_len) = slice_to_c_ptr(input.as_bytes());
    let mut out_ptr: *mut c_char = ptr::null_mut();
    let mut out_len: usize = 0;

    // SAFETY: pointers and lengths are valid for the duration of the FFI call.
    let rc = unsafe { sys::scrubbed_fix_mojibake(in_ptr, in_len, &mut out_ptr, &mut out_len) };
    // SAFETY: `out_ptr` is null or allocated by `libscrubbed` with `out_len` bytes.
    let buf = unsafe { OwnedCBuffer::from_raw(out_ptr, out_len) };

    if rc == sys::SCRUBBED_OK {
        buf.into_utf8_string()
    } else {
        Err(status_to_error(rc))
    }
}

fn extract_main_content_impl(html: &[u8], as_markdown: bool) -> Result<ExtractOutcome, ScrubbedError> {
    ensure_init()?;

    let (html_ptr, html_len) = slice_to_c_ptr(html);
    let mut out_ptr: *mut c_char = ptr::null_mut();
    let mut out_len: usize = 0;

    // SAFETY: pointers and lengths are valid for the duration of the FFI call.
    let rc = unsafe {
        sys::scrubbed_extract_main_content(
            html_ptr,
            html_len,
            if as_markdown { 1 } else { 0 },
            &mut out_ptr,
            &mut out_len,
        )
    };
    // SAFETY: `out_ptr` is null or allocated by `libscrubbed` with `out_len` bytes.
    let buf = unsafe { OwnedCBuffer::from_raw(out_ptr, out_len) };

    match rc {
        sys::SCRUBBED_OK => Ok(ExtractOutcome::Selected(buf.into_utf8_string()?)),
        sys::SCRUBBED_ABSTAINED => Ok(ExtractOutcome::Abstained),
        other => Err(status_to_error(other)),
    }
}

/// Extract main content from an HTML document as plain text, discarding boilerplate.
///
/// Input HTML is bounded to 1 MiB (1,048,576 bytes); larger inputs return
/// [`ScrubbedError::Limit`].
pub fn extract_main_content(html: &[u8]) -> Result<ExtractOutcome, ScrubbedError> {
    extract_main_content_impl(html, false)
}

/// Extract main content from an HTML document as Markdown, discarding boilerplate.
///
/// Input HTML is bounded to 1 MiB (1,048,576 bytes); larger inputs return
/// [`ScrubbedError::Limit`].
pub fn extract_main_content_markdown(html: &[u8]) -> Result<ExtractOutcome, ScrubbedError> {
    extract_main_content_impl(html, true)
}

/// Extract structured fields (JSON-LD, Microdata, OpenGraph/meta, heuristics,
/// and optional custom declarative CSS/regex field specs) from an HTML document.
///
/// Returns canonical UTF-8 JSON. Input HTML is bounded to 1 MiB.
pub fn structured_extract(
    html: &[u8],
    field_specs_json: Option<&str>,
) -> Result<String, ScrubbedError> {
    ensure_init()?;

    let (html_ptr, html_len) = slice_to_c_ptr(html);
    let (specs_ptr, specs_len) = match field_specs_json {
        Some(specs) => slice_to_c_ptr(specs.as_bytes()),
        None => (ptr::null(), 0),
    };
    let mut out_ptr: *mut c_char = ptr::null_mut();
    let mut out_len: usize = 0;

    // SAFETY: pointers and lengths are valid for the duration of the FFI call.
    let rc = unsafe {
        sys::scrubbed_structured_extract(
            html_ptr,
            html_len,
            specs_ptr,
            specs_len,
            &mut out_ptr,
            &mut out_len,
        )
    };
    // SAFETY: `out_ptr` is null or allocated by `libscrubbed` with `out_len` bytes.
    let buf = unsafe { OwnedCBuffer::from_raw(out_ptr, out_len) };

    if rc == sys::SCRUBBED_OK {
        buf.into_utf8_string()
    } else {
        Err(status_to_error(rc))
    }
}

/// Scan UTF-8 text for four-class PII (email, phone, card, IPv4) and optionally
/// redact matches.
pub fn scan_pii(text: &str, redact: bool) -> Result<PiiScanResult, ScrubbedError> {
    ensure_init()?;

    let (text_ptr, text_len) = slice_to_c_ptr(text.as_bytes());
    let mut out_ptr: *mut c_char = ptr::null_mut();
    let mut out_len: usize = 0;
    let mut flagged: c_int = 0;

    // SAFETY: pointers and lengths are valid for the duration of the FFI call.
    let rc = unsafe {
        sys::scrubbed_scan_pii(
            text_ptr,
            text_len,
            if redact { 1 } else { 0 },
            &mut out_ptr,
            &mut out_len,
            &mut flagged,
        )
    };
    // SAFETY: `out_ptr` is null or allocated by `libscrubbed` with `out_len` bytes.
    let buf = unsafe { OwnedCBuffer::from_raw(out_ptr, out_len) };

    if rc == sys::SCRUBBED_OK {
        Ok(PiiScanResult {
            text: buf.into_utf8_string()?,
            flagged: flagged != 0,
        })
    } else {
        Err(status_to_error(rc))
    }
}

/// Detect the language of UTF-8 text.
///
/// Returns an ISO 639-1 language code (e.g. `"en"`, `"es"`, `"fr"`, `"de"`),
/// `"unsupported_script"`, or `"abstained"`.
pub fn detect_language(text: &str) -> Result<String, ScrubbedError> {
    ensure_init()?;

    let (text_ptr, text_len) = slice_to_c_ptr(text.as_bytes());
    let mut out_ptr: *mut c_char = ptr::null_mut();
    let mut out_len: usize = 0;

    // SAFETY: pointers and lengths are valid for the duration of the FFI call.
    let rc = unsafe { sys::scrubbed_detect_language(text_ptr, text_len, &mut out_ptr, &mut out_len) };
    // SAFETY: `out_ptr` is null or allocated by `libscrubbed` with `out_len` bytes.
    let buf = unsafe { OwnedCBuffer::from_raw(out_ptr, out_len) };

    if rc == sys::SCRUBBED_OK {
        buf.into_utf8_string()
    } else {
        Err(status_to_error(rc))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::thread;

    const ARTICLE_HTML: &[u8] = concat!(
        "<!doctype html><html><head><title>Deterministic Extraction</title></head>",
        "<body><header><nav><a href='/'>Home</a><a href='/about'>About</a></nav></header>",
        "<main><article><h1>Deterministic HTML Extraction</h1>",
        "<p>This is a substantial main article paragraph with plenty of real prose so ",
        "that the deterministic main-content scoring algorithm selects it cleanly ",
        "without abstaining on length thresholds.</p>",
        "<p>Here is a second substantive paragraph with additional sentences discussing ",
        "boilerplate removal, clean plain-text output, and structured Markdown rendering ",
        "for downstream indexing pipelines.</p>",
        "</article></main><footer><p>Copyright 2026</p></footer></body></html>"
    )
    .as_bytes();

    const NAV_ONLY_HTML: &[u8] = b"<html><body><nav><a href='/'>Home</a></nav></body></html>";

    const JOB_HTML: &[u8] = concat!(
        "<html><head><script type='application/ld+json'>",
        r#"{"@context":"https://schema.org","@type":"JobPosting","title":"Systems Engineer"}"#,
        "</script></head><body><span class='lot'>Lot #42</span></body></html>"
    )
    .as_bytes();

    const CUSTOM_SPECS: &str =
        r#"[{"name":"lot_id","selector":"span.lot","regex":"Lot #(\\d+)","type":"text"}]"#;

    const EN_TEXT: &str =
        "The quick brown fox jumps over the lazy dog while reading a long English article about software engineering.";
    const ES_TEXT: &str =
        "El rápido zorro marrón salta sobre el perro perezoso mientras lee un largo artículo en español sobre ingeniería.";
    const UNSUPPORTED_SCRIPT_TEXT: &str =
        "これは日本語のテキストです。文字体系がラテン文字ではないため、未対応のスクリプトとして判定されます。";

    #[test]
    fn test_fix_mojibake_punctuation_and_currency() {
        assert_eq!(fix_mojibake("Hello â€” world").unwrap(), "Hello — world");
        assert_eq!(fix_mojibake("donâ€™t stop").unwrap(), "don’t stop");
        assert_eq!(
            fix_mojibake("Senior Engineer â€” Remote, itâ€™s $150k Â$160k").unwrap(),
            "Senior Engineer — Remote, it’s $150k Â$160k"
        );
        assert_eq!(
            fix_mojibake("Price: Â\u{00a0}$10").unwrap(),
            "Price: \u{00a0}$10"
        );
        assert_eq!(fix_mojibake("schÃ¶n").unwrap(), "schön");
        assert_eq!(fix_mojibake("").unwrap(), "");
    }

    #[test]
    fn test_extract_main_content_and_markdown_and_abstention() {
        let plain = extract_main_content(ARTICLE_HTML).unwrap();
        match plain {
            ExtractOutcome::Selected(text) => {
                assert!(text.contains("substantial main article paragraph"), "got: {text}");
                assert!(text.contains("boilerplate removal"), "got: {text}");
            }
            ExtractOutcome::Abstained => panic!("expected main content selection"),
        }

        let md = extract_main_content_markdown(ARTICLE_HTML).unwrap();
        match md {
            ExtractOutcome::Selected(markdown) => {
                assert!(markdown.contains("# Deterministic HTML Extraction"), "got: {markdown}");
                assert!(markdown.contains("substantial main article paragraph"), "got: {markdown}");
            }
            ExtractOutcome::Abstained => panic!("expected markdown selection"),
        }

        assert_eq!(
            extract_main_content(NAV_ONLY_HTML).unwrap(),
            ExtractOutcome::Abstained
        );
        assert_eq!(
            extract_main_content_markdown(NAV_ONLY_HTML).unwrap(),
            ExtractOutcome::Abstained
        );

        let oversized = vec![b'a'; 1_048_577];
        assert_eq!(
            extract_main_content(&oversized),
            Err(ScrubbedError::Limit)
        );
    }

    #[test]
    fn test_structured_extract_jsonld_and_custom_specs() {
        let json_default = structured_extract(JOB_HTML, None).unwrap();
        assert!(json_default.contains("Systems Engineer"), "got: {json_default}");

        let json_custom = structured_extract(JOB_HTML, Some(CUSTOM_SPECS)).unwrap();
        assert!(json_custom.contains("Systems Engineer"), "got: {json_custom}");
        assert!(json_custom.contains("lot_id"), "got: {json_custom}");
        assert!(json_custom.contains("42"), "got: {json_custom}");

        let bad = structured_extract(JOB_HTML, Some("{not valid json"));
        assert_eq!(bad, Err(ScrubbedError::InvalidArg));
    }

    #[test]
    fn test_scan_pii_audit_and_redact() {
        let input = "Contact alice@example.com or 555-867-5309 for details.";

        let audit = scan_pii(input, false).unwrap();
        assert!(audit.flagged);
        assert_eq!(audit.text, input);

        let redacted = scan_pii(input, true).unwrap();
        assert!(redacted.flagged);
        assert!(!redacted.text.contains("alice@example.com"));

        let clean = scan_pii("No sensitive fields in this sentence.", true).unwrap();
        assert!(!clean.flagged);
        assert_eq!(clean.text, "No sensitive fields in this sentence.");
    }

    #[test]
    fn test_detect_language_en_es_unsupported_and_abstained() {
        assert_eq!(detect_language(EN_TEXT).unwrap(), "en");
        assert_eq!(detect_language(ES_TEXT).unwrap(), "es");
        assert_eq!(
            detect_language(UNSUPPORTED_SCRIPT_TEXT).unwrap(),
            "unsupported_script"
        );
        assert_eq!(detect_language("").unwrap(), "abstained");
    }

    #[test]
    fn test_multithreaded_concurrent_all_engines() {
        const THREADS: usize = 8;
        const ITERATIONS: usize = 16;

        let mut handles = Vec::with_capacity(THREADS);
        for tid in 0..THREADS {
            handles.push(thread::spawn(move || {
                for iter in 0..ITERATIONS {
                    let fixed = fix_mojibake("Hello â€” donâ€™t panic").unwrap();
                    assert_eq!(fixed, "Hello — don’t panic");

                    let plain = extract_main_content(ARTICLE_HTML).unwrap();
                    assert!(matches!(plain, ExtractOutcome::Selected(_)));

                    let md = extract_main_content_markdown(ARTICLE_HTML).unwrap();
                    assert!(matches!(md, ExtractOutcome::Selected(_)));

                    let structured = structured_extract(JOB_HTML, Some(CUSTOM_SPECS)).unwrap();
                    assert!(structured.contains("Systems Engineer"));
                    assert!(structured.contains("lot_id"));

                    let pii = scan_pii("Email bob@example.com now.", iter % 2 == 0).unwrap();
                    assert!(pii.flagged);
                    if iter % 2 == 0 {
                        assert!(!pii.text.contains("bob@example.com"));
                    } else {
                        assert!(pii.text.contains("bob@example.com"));
                    }

                    let lang = match (tid + iter) % 3 {
                        0 => {
                            let l = detect_language(EN_TEXT).unwrap();
                            assert_eq!(l, "en");
                            l
                        }
                        1 => {
                            let l = detect_language(ES_TEXT).unwrap();
                            assert_eq!(l, "es");
                            l
                        }
                        _ => {
                            let l = detect_language(UNSUPPORTED_SCRIPT_TEXT).unwrap();
                            assert_eq!(l, "unsupported_script");
                            l
                        }
                    };
                    assert!(!lang.is_empty());
                }
            }));
        }

        for handle in handles {
            handle.join().expect("worker thread panicked");
        }
    }
}
