/// Stable C ABI (`libscrubbed`) exposing stateless text-cleaning, HTML
/// extraction, PII scanning/redaction, and language identification entry points.
///
/// Every exported symbol catches all `Throwable`s at the FFI boundary, lazily
/// attaches foreign OS threads to druntime with a `pthread_key_create`
/// destructor for clean `thread_detachThis()` on thread exit, and returns
/// C-heap (`malloc`) buffers freed by `scrubbed_free`.
module ffi.c_api;

import core.atomic : atomicLoad, atomicStore;
import core.runtime : rt_init;
import core.stdc.stdlib : free, malloc;
import core.stdc.string : memcpy;
import core.sys.posix.pthread : PTHREAD_MUTEX_INITIALIZER, PTHREAD_ONCE_INIT,
    pthread_getspecific, pthread_key_create, pthread_key_t, pthread_mutex_lock,
    pthread_mutex_t, pthread_mutex_unlock, pthread_once, pthread_once_t,
    pthread_setspecific;
import core.thread : Thread, thread_attachThis, thread_detachInstance;
import domain.language_id : LanguageAbstentionReason, LanguageDetectionStatus,
    detectLanguage;
import domain.pii_patterns : InvalidUtf8ScanException, PiiScanException,
    scanPii;
import domain.pii_policy : InvalidUtf8PolicyException, PiiPolicy,
    PiiPolicyException, applyPiiPolicy;
import effects.html_main_content : HtmlMainContentOutputLimit,
    MainContentStatus, extractMainContent;
import effects.html_main_content_markdown : extractMainContentMarkdown;
import effects.html_markdown : HtmlMarkdownOutputLimit;
import effects.html_structured_extract : CustomFieldSpec,
    StructuredExtractOptions, StructuredExtractOutputLimit,
    extractStructuredFields, parseCustomFieldSpecs;
import effects.html_tree : HtmlFailure, HtmlFailureReason, HtmlTree,
    defaultExtractHtmlBytes, withParsedHtml;
import filters.mojibake : fixMojibake;
import std.conv : to;
import std.utf : UTFException, validate;

enum int SCRUBBED_OK               =  0;
enum int SCRUBBED_ABSTAINED        =  1;
enum int SCRUBBED_ERR_INVALID_ARG  = -1;
enum int SCRUBBED_ERR_INVALID_UTF8 = -2;
enum int SCRUBBED_ERR_LIMIT        = -3;
enum int SCRUBBED_ERR_PARSE        = -4;
enum int SCRUBBED_ERR_OOM          = -5;
enum int SCRUBBED_ERR_INIT         = -6;
enum int SCRUBBED_ERR_INTERNAL     = -7;

enum size_t minFfiHtmlBytes = 1024;
enum size_t maxFfiInputBytes = 16 * 1024 * 1024;
enum size_t maxFfiFieldSpecsBytes = 64 * 1024;

private string stripAsciiWhitespace(string s) pure nothrow @safe {
    size_t start = 0;
    size_t end = s.length;
    while (start < end && (s[start] == ' ' || s[start] == '\t' || s[start] == '\r' || s[start] == '\n'))
        ++start;
    while (end > start && (s[end - 1] == ' ' || s[end - 1] == '\t' || s[end - 1] == '\r' || s[end - 1] == '\n'))
        --end;
    return s[start .. end];
}

private immutable string gVersionZ = stripAsciiWhitespace(import("VERSION")) ~ "\0";
private shared size_t gMaxHtmlBytes = defaultExtractHtmlBytes;

private __gshared pthread_once_t gInitOnce = PTHREAD_ONCE_INIT;
private __gshared int gInitStatus = SCRUBBED_ERR_INIT;
private __gshared pthread_key_t gThreadKey;
private __gshared pthread_mutex_t gAttachMutex = PTHREAD_MUTEX_INITIALIZER;

private extern (C) void detachForeignThread(void* threadPtr) nothrow {
    try {
        // Use thread_detachInstance with the saved Thread handle rather than
        // thread_detachThis(): on macOS, TLS (including Thread.getThis()) may
        // already be torn down before pthread_key destructors execute.
        if (threadPtr !is null)
            thread_detachInstance(cast(Thread) threadPtr);
    } catch (Throwable) {
        // Never allow an exception to escape a pthread key destructor.
    }
}

private extern (C) void initRuntimeOnce() nothrow {
    try {
        if (!rt_init()) {
            gInitStatus = SCRUBBED_ERR_INIT;
            return;
        }
    } catch (Throwable) {
        gInitStatus = SCRUBBED_ERR_INIT;
        return;
    }
    if (pthread_key_create(&gThreadKey, &detachForeignThread) != 0) {
        gInitStatus = SCRUBBED_ERR_INIT;
        return;
    }
    gInitStatus = SCRUBBED_OK;
}

private int ensureThreadRegistered() nothrow {
    if (pthread_getspecific(gThreadKey) !is null)
        return SCRUBBED_OK;
    try {
        Thread self = Thread.getThis();
        if (self is null) {
            pthread_mutex_lock(&gAttachMutex);
            scope (exit) pthread_mutex_unlock(&gAttachMutex);
            self = Thread.getThis();
            if (self is null)
                self = thread_attachThis();
        }
        if (self !is null) {
            if (pthread_setspecific(gThreadKey, cast(void*) self) != 0) {
                thread_detachInstance(self);
                return SCRUBBED_ERR_INIT;
            }
        }
    } catch (Throwable) {
        return SCRUBBED_ERR_INTERNAL;
    }
    return SCRUBBED_OK;
}

private int ensureRuntimeAndThread() nothrow {
    if (pthread_once(&gInitOnce, &initRuntimeOnce) != 0)
        return SCRUBBED_ERR_INIT;
    if (gInitStatus != SCRUBBED_OK)
        return gInitStatus;
    return ensureThreadRegistered();
}

private int copyOut(const(char)[] data, char** out_ptr, size_t* out_len) nothrow @nogc {
    auto buf = cast(char*) malloc(data.length + 1);
    if (buf is null) {
        *out_ptr = null;
        *out_len = 0;
        return SCRUBBED_ERR_OOM;
    }
    if (data.length > 0)
        memcpy(buf, data.ptr, data.length);
    buf[data.length] = '\0';
    *out_ptr = buf;
    *out_len = data.length;
    return SCRUBBED_OK;
}

private int mapHtmlFailure(HtmlFailure f) pure nothrow @nogc {
    final switch (f.reason) {
        case HtmlFailureReason.none:
            return SCRUBBED_ERR_PARSE;
        case HtmlFailureReason.rawLimit:
        case HtmlFailureReason.decodedLimit:
        case HtmlFailureReason.nodeLimit:
        case HtmlFailureReason.depthLimit:
        case HtmlFailureReason.attributeLimit:
        case HtmlFailureReason.observationLimit:
            return SCRUBBED_ERR_LIMIT;
        case HtmlFailureReason.invalidUtf8:
            return SCRUBBED_ERR_INVALID_UTF8;
        case HtmlFailureReason.decode:
        case HtmlFailureReason.nativeCreate:
        case HtmlFailureReason.nativeParse:
        case HtmlFailureReason.nativeData:
        case HtmlFailureReason.unsupportedNamespace:
        case HtmlFailureReason.injectedFault:
            return SCRUBBED_ERR_PARSE;
    }
}

/// Return the NUL-terminated library version string (static storage; do not free).
export extern (C) const(char)* scrubbed_version() nothrow @nogc {
    return gVersionZ.ptr;
}

/// Get the current maximum HTML input size (in bytes) for HTML extraction calls.
export extern (C) size_t scrubbed_get_max_html_bytes() nothrow @nogc {
    return atomicLoad(gMaxHtmlBytes);
}

/// Set the maximum HTML input size (in bytes) for HTML extraction calls.
/// Valid range: [1024, 16_777_216] (1 KiB .. 16 MiB). Passing 0 resets to the 1 MiB default.
export extern (C) int scrubbed_set_max_html_bytes(size_t max_bytes) nothrow @nogc {
    if (max_bytes == 0) {
        atomicStore(gMaxHtmlBytes, defaultExtractHtmlBytes);
        return SCRUBBED_OK;
    }
    if (max_bytes < minFfiHtmlBytes || max_bytes > maxFfiInputBytes)
        return SCRUBBED_ERR_INVALID_ARG;
    atomicStore(gMaxHtmlBytes, max_bytes);
    return SCRUBBED_OK;
}

/// Idempotent, process-lifetime runtime initialization.
export extern (C) int scrubbed_init() nothrow {
    return ensureRuntimeAndThread();
}

/// Free a C-heap buffer returned by any `scrubbed_*` function.
export extern (C) void scrubbed_free(void* ptr) nothrow @nogc {
    if (ptr !is null)
        free(ptr);
}

/// Repair UTF-8 mojibake.
export extern (C) int scrubbed_fix_mojibake(
    const(char)* input,
    size_t input_len,
    char** out_ptr,
    size_t* out_len
) nothrow {
    if (out_ptr is null || out_len is null)
        return SCRUBBED_ERR_INVALID_ARG;
    *out_ptr = null;
    *out_len = 0;
    if (input is null && input_len > 0)
        return SCRUBBED_ERR_INVALID_ARG;
    if (input_len > maxFfiInputBytes)
        return SCRUBBED_ERR_LIMIT;

    auto initErr = ensureRuntimeAndThread();
    if (initErr != SCRUBBED_OK)
        return initErr;

    try {
        const(char)[] raw = input_len == 0 ? "" : input[0 .. input_len];
        try validate(raw);
        catch (UTFException) return SCRUBBED_ERR_INVALID_UTF8;

        auto repaired = fixMojibake(raw.idup);
        return copyOut(repaired, out_ptr, out_len);
    } catch (Throwable) {
        return SCRUBBED_ERR_INTERNAL;
    }
}

/// Extract main content from HTML (plain text or Markdown) via `withParsedHtml`.
export extern (C) int scrubbed_extract_main_content(
    const(char)* html,
    size_t html_len,
    int as_markdown,
    char** out_ptr,
    size_t* out_len
) nothrow {
    if (out_ptr is null || out_len is null)
        return SCRUBBED_ERR_INVALID_ARG;
    *out_ptr = null;
    *out_len = 0;
    if (html is null && html_len > 0)
        return SCRUBBED_ERR_INVALID_ARG;

    auto initErr = ensureRuntimeAndThread();
    if (initErr != SCRUBBED_OK)
        return initErr;

    try {
        const(ubyte)[] raw = html_len == 0 ? null : cast(const(ubyte)[]) html[0 .. html_len];
        return withParsedHtml!(
            (const ref HtmlTree tree) {
                try {
                    if (as_markdown != 0) {
                        auto res = extractMainContentMarkdown(tree);
                        if (res.status == MainContentStatus.selected ||
                            res.status == MainContentStatus.selectedStructuredData) {
                            if (res.markdown.length == 0)
                                return SCRUBBED_ABSTAINED;
                            return copyOut(res.markdown, out_ptr, out_len);
                        }
                        return SCRUBBED_ABSTAINED;
                    } else {
                        auto res = extractMainContent(tree);
                        if (res.status == MainContentStatus.selected ||
                            res.status == MainContentStatus.selectedStructuredData) {
                            if (res.text.length == 0)
                                return SCRUBBED_ABSTAINED;
                            return copyOut(res.text, out_ptr, out_len);
                        }
                        return SCRUBBED_ABSTAINED;
                    }
                } catch (HtmlMainContentOutputLimit) {
                    return SCRUBBED_ERR_LIMIT;
                } catch (HtmlMarkdownOutputLimit) {
                    return SCRUBBED_ERR_LIMIT;
                }
            },
            (HtmlFailure f) => mapHtmlFailure(f)
        )(raw, null, "", atomicLoad(gMaxHtmlBytes));
    } catch (Throwable) {
        return SCRUBBED_ERR_INTERNAL;
    }
}

/// Extract structured fields from HTML as canonical JSON via `withParsedHtml`.
export extern (C) int scrubbed_structured_extract(
    const(char)* html,
    size_t html_len,
    const(char)* field_specs_json,
    size_t field_specs_len,
    char** out_ptr,
    size_t* out_len
) nothrow {
    if (out_ptr is null || out_len is null)
        return SCRUBBED_ERR_INVALID_ARG;
    *out_ptr = null;
    *out_len = 0;
    if ((html is null && html_len > 0) ||
        (field_specs_json is null && field_specs_len > 0))
        return SCRUBBED_ERR_INVALID_ARG;
    if (field_specs_len > maxFfiFieldSpecsBytes)
        return SCRUBBED_ERR_LIMIT;

    auto initErr = ensureRuntimeAndThread();
    if (initErr != SCRUBBED_OK)
        return initErr;

    try {
        immutable(CustomFieldSpec)[] specs;
        if (field_specs_len > 0) {
            const(char)[] specsRaw = field_specs_json[0 .. field_specs_len];
            try validate(specsRaw);
            catch (UTFException) return SCRUBBED_ERR_INVALID_UTF8;

            try specs = parseCustomFieldSpecs(specsRaw.idup);
            catch (Exception) return SCRUBBED_ERR_INVALID_ARG;
        }

        const(ubyte)[] raw = html_len == 0 ? null : cast(const(ubyte)[]) html[0 .. html_len];
        return withParsedHtml!(
            (const ref HtmlTree tree) {
                try {
                    auto opts = StructuredExtractOptions(true, specs);
                    auto extracted = extractStructuredFields(tree, opts);
                    auto encoded = extracted.encode();
                    return copyOut(cast(const(char)[]) encoded, out_ptr, out_len);
                } catch (StructuredExtractOutputLimit) {
                    return SCRUBBED_ERR_LIMIT;
                }
            },
            (HtmlFailure f) => mapHtmlFailure(f)
        )(raw, null, "", atomicLoad(gMaxHtmlBytes));
    } catch (Throwable) {
        return SCRUBBED_ERR_INTERNAL;
    }
}

/// Scan UTF-8 text for four-class PII and optionally redact matches.
export extern (C) int scrubbed_scan_pii(
    const(char)* text,
    size_t text_len,
    int redact,
    char** out_ptr,
    size_t* out_len,
    int* out_flagged
) nothrow {
    if (out_ptr is null || out_len is null)
        return SCRUBBED_ERR_INVALID_ARG;
    *out_ptr = null;
    *out_len = 0;
    if (out_flagged !is null)
        *out_flagged = 0;
    if (text is null && text_len > 0)
        return SCRUBBED_ERR_INVALID_ARG;
    if (text_len > maxFfiInputBytes)
        return SCRUBBED_ERR_LIMIT;

    auto initErr = ensureRuntimeAndThread();
    if (initErr != SCRUBBED_OK)
        return initErr;

    try {
        const(ubyte)[] raw = text_len == 0 ? null : cast(const(ubyte)[]) text[0 .. text_len];
        auto findings = scanPii(raw, "US");
        auto policy = redact != 0 ? PiiPolicy.redact : PiiPolicy.report;
        auto res = applyPiiPolicy(raw, findings, policy, redact != 0);
        auto rc = copyOut(cast(const(char)[]) res.output, out_ptr, out_len);
        if (rc == SCRUBBED_OK && out_flagged !is null)
            *out_flagged = findings.length > 0 ? 1 : 0;
        return rc;
    } catch (InvalidUtf8ScanException) {
        return SCRUBBED_ERR_INVALID_UTF8;
    } catch (InvalidUtf8PolicyException) {
        return SCRUBBED_ERR_INVALID_UTF8;
    } catch (PiiScanException) {
        return SCRUBBED_ERR_LIMIT;
    } catch (PiiPolicyException) {
        return SCRUBBED_ERR_LIMIT;
    } catch (Throwable) {
        return SCRUBBED_ERR_INTERNAL;
    }
}

/// Detect the language of UTF-8 text; returns ISO 639-1 code, `"unsupported_script"`, or `"abstained"`.
export extern (C) int scrubbed_detect_language(
    const(char)* text,
    size_t text_len,
    char** out_ptr,
    size_t* out_len
) nothrow {
    if (out_ptr is null || out_len is null)
        return SCRUBBED_ERR_INVALID_ARG;
    *out_ptr = null;
    *out_len = 0;
    if (text is null && text_len > 0)
        return SCRUBBED_ERR_INVALID_ARG;
    if (text_len > maxFfiInputBytes)
        return SCRUBBED_ERR_LIMIT;

    auto initErr = ensureRuntimeAndThread();
    if (initErr != SCRUBBED_OK)
        return initErr;

    try {
        const(ubyte)[] raw = text_len == 0 ? null : cast(const(ubyte)[]) text[0 .. text_len];
        auto res = detectLanguage(raw);
        if (res.status == LanguageDetectionStatus.detected)
            return copyOut(res.language.to!string, out_ptr, out_len);

        final switch (res.reason) {
            case LanguageAbstentionReason.invalidUtf8:
                return SCRUBBED_ERR_INVALID_UTF8;
            case LanguageAbstentionReason.oversizeText:
                return SCRUBBED_ERR_LIMIT;
            case LanguageAbstentionReason.unsupportedScript:
                return copyOut("unsupported_script", out_ptr, out_len);
            case LanguageAbstentionReason.none:
            case LanguageAbstentionReason.emptyText:
            case LanguageAbstentionReason.tooShort:
            case LanguageAbstentionReason.mixedOrAmbiguous:
            case LanguageAbstentionReason.belowConfidenceThreshold:
                return copyOut("abstained", out_ptr, out_len);
        }
    } catch (Throwable) {
        return SCRUBBED_ERR_INTERNAL;
    }
}

unittest {
    import std.algorithm.searching : canFind;

    assert(scrubbed_init() == SCRUBBED_OK);
    assert(scrubbed_init() == SCRUBBED_OK);

    char* outPtr = null;
    size_t outLen = 0;

    // Mojibake repair + invalid UTF-8 rejection
    enum broken = "schÃ¶n";
    assert(scrubbed_fix_mojibake(broken.ptr, broken.length, &outPtr, &outLen) == SCRUBBED_OK);
    assert(outPtr !is null && outPtr[0 .. outLen] == "schön");
    scrubbed_free(outPtr);

    immutable ubyte[2] badUtf8 = [0xFF, 0xFE];
    assert(scrubbed_fix_mojibake(cast(const(char)*) badUtf8.ptr, badUtf8.length,
        &outPtr, &outLen) == SCRUBBED_ERR_INVALID_UTF8);
    assert(outPtr is null && outLen == 0);

    // Main content extraction (plain text, markdown, abstained)
    enum articleHtml =
        "<html><body><nav><a href='/'>Home</a></nav>" ~
        "<article><h1>Title</h1>" ~
        "<p>This is a substantial main article paragraph with plenty of real content " ~
        "so that the deterministic main-content scoring algorithm selects it cleanly " ~
        "without abstaining on length thresholds.</p>" ~
        "<p>Here is a second substantive paragraph with additional sentences discussing " ~
        "deterministic HTML extraction and clean Markdown rendering.</p>" ~
        "</article></body></html>";
    assert(scrubbed_extract_main_content(articleHtml.ptr, articleHtml.length, 0,
        &outPtr, &outLen) == SCRUBBED_OK);
    assert(outPtr !is null && outPtr[0 .. outLen].canFind("substantial main article paragraph"));
    scrubbed_free(outPtr);

    assert(scrubbed_extract_main_content(articleHtml.ptr, articleHtml.length, 1,
        &outPtr, &outLen) == SCRUBBED_OK);
    assert(outPtr !is null && outPtr[0 .. outLen].canFind("# Title"));
    scrubbed_free(outPtr);

    enum navOnly = "<html><body><nav><a href='/'>Hi</a></nav></body></html>";
    assert(scrubbed_extract_main_content(navOnly.ptr, navOnly.length, 0,
        &outPtr, &outLen) == SCRUBBED_ABSTAINED);
    assert(outPtr is null && outLen == 0);

    // Structured extraction
    enum jobHtml =
        "<html><head><script type='application/ld+json'>" ~
        `{"@context":"https://schema.org","@type":"JobPosting","title":"Engineer"}` ~
        "</script></head><body><span class='lot'>Lot #7</span></body></html>";
    enum specs = `[{"name":"lot_id","selector":"span.lot","regex":"Lot #(\\d+)","type":"text"}]`;
    assert(scrubbed_structured_extract(jobHtml.ptr, jobHtml.length, specs.ptr, specs.length,
        &outPtr, &outLen) == SCRUBBED_OK);
    assert(outPtr !is null && outPtr[0 .. outLen].canFind("Engineer") &&
        outPtr[0 .. outLen].canFind("lot_id"));
    scrubbed_free(outPtr);

    // PII scan + redact
    enum piiText = "Email alice@example.com for details.";
    int flagged = 0;
    assert(scrubbed_scan_pii(piiText.ptr, piiText.length, 1, &outPtr, &outLen,
        &flagged) == SCRUBBED_OK);
    assert(flagged == 1);
    assert(outPtr !is null && !outPtr[0 .. outLen].canFind("alice@example.com"));
    scrubbed_free(outPtr);

    // Language detection
    enum enText =
        "The quick brown fox jumps over the lazy dog while deterministic language " ~
        "identification measures character n-gram rank distances across English text.";
    assert(scrubbed_detect_language(enText.ptr, enText.length, &outPtr, &outLen) == SCRUBBED_OK);
    assert(outPtr !is null && outPtr[0 .. outLen] == "en");
    scrubbed_free(outPtr);

    assert(scrubbed_detect_language("hi".ptr, 2, &outPtr, &outLen) == SCRUBBED_OK);
    assert(outPtr !is null && outPtr[0 .. outLen] == "abstained");
    scrubbed_free(outPtr);

    scrubbed_free(null);
}
