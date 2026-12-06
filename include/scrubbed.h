#ifndef SCRUBBED_H
#define SCRUBBED_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

/**
 * Status codes returned by libscrubbed functions.
 *
 * 0 indicates success. Positive values indicate non-error abstention
 * (e.g. SCRUBBED_ABSTAINED). Negative values indicate errors.
 */
enum scrubbed_status {
    SCRUBBED_OK               =  0,
    SCRUBBED_ABSTAINED        =  1,
    SCRUBBED_ERR_INVALID_ARG  = -1,
    SCRUBBED_ERR_INVALID_UTF8 = -2,
    SCRUBBED_ERR_LIMIT        = -3,
    SCRUBBED_ERR_PARSE        = -4,
    SCRUBBED_ERR_OOM          = -5,
    SCRUBBED_ERR_INIT         = -6,
    SCRUBBED_ERR_INTERNAL     = -7
};

/**
 * Return the NUL-terminated library version string (static storage; do not free).
 */
const char* scrubbed_version(void);

/**
 * Get the current maximum HTML input byte cap for HTML extraction functions
 * (default: 1 MiB / 1,048,576 bytes).
 */
size_t scrubbed_get_max_html_bytes(void);

/**
 * Set the maximum HTML input byte cap for HTML extraction functions.
 * Valid range: [1024, 16777216] (1 KiB .. 16 MiB). Pass 0 to reset to 1 MiB.
 * Returns SCRUBBED_OK (0) on success or SCRUBBED_ERR_INVALID_ARG if out of range.
 */
int scrubbed_set_max_html_bytes(size_t max_bytes);

/**
 * Initialize the libscrubbed runtime (idempotent, process-lifetime).
 *
 * Safe to call multiple times or concurrently from multiple threads.
 * There is intentionally no shutdown/teardown function: the underlying D
 * runtime remains active for the lifetime of the host process.
 *
 * Threading & Signal Notes:
 * - Foreign OS threads (e.g. pthread_create / Go / Rust / Python workers)
 *   are lazily attached to the D runtime on their first call into any
 *   scrubbed_* function and cleanly detached on thread exit via a
 *   pthread_key_create destructor.
 * - The D garbage collector suspends and resumes attached threads during
 *   stop-the-world collection cycles using Mach thread_suspend/thread_resume
 *   on macOS and real-time signals (SIGRTMIN/SIGRTMIN+1, or SIGUSR1/SIGUSR2
 *   fallback) on Linux. Host processes on Linux must not override or block
 *   those GC signals on threads calling into libscrubbed.
 *
 * Returns SCRUBBED_OK (0) on success, or SCRUBBED_ERR_INIT on failure.
 */
int scrubbed_init(void);

/**
 * Free a buffer allocated and returned by a libscrubbed function.
 * Passing NULL is a safe no-op.
 */
void scrubbed_free(void* ptr);

/**
 * Repair UTF-8 mojibake (Latin-1/CP1252 or Windows-1251 mis-decodings).
 *
 * On SCRUBBED_OK, *out_ptr receives a NUL-terminated buffer of *out_len
 * bytes that must be freed with scrubbed_free().
 */
int scrubbed_fix_mojibake(
    const char* input,
    size_t input_len,
    char** out_ptr,
    size_t* out_len
);

/**
 * Extract main content from an HTML document, discarding boilerplate.
 *
 * Input HTML is bounded by scrubbed_get_max_html_bytes() (default 1 MiB,
 * configurable up to 16 MiB via scrubbed_set_max_html_bytes()); larger inputs
 * return SCRUBBED_ERR_LIMIT.
 * Set as_markdown != 0 to render Markdown; set as_markdown == 0 for plain text.
 *
 * Returns:
 *   SCRUBBED_OK (0)        on selection (*out_ptr / *out_len populated; free with scrubbed_free)
 *   SCRUBBED_ABSTAINED (1) when no main content was selected (*out_ptr = NULL, *out_len = 0)
 *   negative error code    on invalid input, parse failure, or resource limit
 */
int scrubbed_extract_main_content(
    const char* html,
    size_t html_len,
    int as_markdown,
    char** out_ptr,
    size_t* out_len
);

/**
 * Extract structured fields (JSON-LD, Microdata, OpenGraph/meta, heuristics,
 * and optional custom declarative CSS/regex field specs) from an HTML document.
 *
 * Input HTML is bounded by scrubbed_get_max_html_bytes() (default 1 MiB,
 * configurable up to 16 MiB via scrubbed_set_max_html_bytes()); larger inputs
 * return SCRUBBED_ERR_LIMIT.
 * field_specs_json may be NULL (with field_specs_len == 0) when no custom
 * field specs are needed.
 *
 * On SCRUBBED_OK, *out_ptr receives a canonical UTF-8 JSON buffer of *out_len
 * bytes that must be freed with scrubbed_free().
 */
int scrubbed_structured_extract(
    const char* html,
    size_t html_len,
    const char* field_specs_json,
    size_t field_specs_len,
    char** out_ptr,
    size_t* out_len
);

/**
 * Scan UTF-8 text for four-class PII (email, phone, card, IPv4) and
 * optionally redact matches.
 *
 * Set redact != 0 to redact detected PII spans; set redact == 0 to report
 * without modifying the text.
 * If out_flagged is non-NULL, *out_flagged is set to 1 if any PII was found
 * and 0 otherwise.
 *
 * On SCRUBBED_OK, *out_ptr receives the output text buffer of *out_len bytes
 * that must be freed with scrubbed_free().
 */
int scrubbed_scan_pii(
    const char* text,
    size_t text_len,
    int redact,
    char** out_ptr,
    size_t* out_len,
    int* out_flagged
);

/**
 * Detect the language of UTF-8 text.
 *
 * On SCRUBBED_OK, *out_ptr receives a NUL-terminated ASCII string of *out_len
 * bytes containing either an ISO 639-1 language code (e.g. "en", "es", "fr",
 * "de"), "unsupported_script", or "abstained". Free with scrubbed_free().
 */
int scrubbed_detect_language(
    const char* text,
    size_t text_len,
    char** out_ptr,
    size_t* out_len
);

#ifdef __cplusplus
}
#endif

#endif /* SCRUBBED_H */
