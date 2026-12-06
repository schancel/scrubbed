/// Experimental source-owned parse and structural observations.
/// Reuse the existing bounded flat tree and semantic facts, rather than
/// invent a second DOM representation or assign region ownership here.
module effects.html_document_analysis;

import effects.html_tree : HtmlOutcome, HtmlTree, HtmlFailure, parseHtml,
    withParsedHtml, defaultExtractHtmlBytes;
import effects.html_semantic_features : SemanticAnalysis, analyzeSemanticHtml;
import std.exception : enforce;

/// An analysis owns the parse outcome and facts together. Consumers borrow
/// const views while the analysis lives; node indices are source ordinals,
/// not stable cross-document or native DOM identifiers. No native handle or
/// raw input allocation is retained by HtmlOutcome. The existing renderer
/// and metadata writer own their projected content, not this context.
struct HtmlDocumentAnalysis {
    private HtmlOutcome outcome;
    private SemanticAnalysis facts;

    bool isParsed() const pure { return outcome.isParsed; }
    ref const(HtmlTree) tree() const pure { return outcome.tree; }
    ref const(HtmlFailure) failure() const pure { return outcome.failure; }
    ref const(SemanticAnalysis) semantic() const pure {
        enforce(isParsed, "HTML document analysis is quarantined");
        return facts;
    }
}

/// Use the same bounded decode/parser as the mature paths, then the same
/// structural facts. Invalid structural analysis is separate from parser
/// quarantine; callers must continue to honor SemanticAnalysis.valid.
HtmlDocumentAnalysis parseHtmlDocument(const(ubyte)[] raw,
        string charset = null, string sourceKey = "",
        size_t byteLimit = defaultExtractHtmlBytes) pure {
    HtmlDocumentAnalysis document;
    document.outcome = parseHtml(raw, charset, sourceKey, byteLimit);
    if (document.isParsed)
        document.facts = analyzeSemanticHtml(document.tree);
    return document;
}

/// Scoped zero-copy variant of `parseHtmlDocument` backed by `withParsedHtml`.
/// `onParsed(const ref HtmlTree, const ref SemanticAnalysis)` borrows both the
/// Lexbor-backed tree and its semantic facts for the duration of the callback;
/// neither may escape.
auto withParsedHtmlDocument(alias onParsed, alias onFailed)(const(ubyte)[] raw,
        string charset = null, string sourceKey = "",
        size_t byteLimit = defaultExtractHtmlBytes) {
    return withParsedHtml!(
        (const ref HtmlTree tree) {
            auto facts = analyzeSemanticHtml(tree);
            return onParsed(tree, facts);
        },
        onFailed
    )(raw, charset, sourceKey, byteLimit);
}

unittest {
    import effects.html_tree : HtmlFailureReason;
    import std.exception : assertThrown;
    // Independent legacy source/analysis reference. The new result must
    // exactly preserve all source facts, including hidden text and ordinals.
    auto data = cast(ubyte[]) "<main><article><p>Edited report.</p><p>Another paragraph.</p><div hidden>Hidden text</div></article></main>"
        .dup;
    auto reference = parseHtml(data, "UTF-8");
    auto previousFacts = analyzeSemanticHtml(reference.tree);
    auto document = parseHtmlDocument(data, "UTF-8");
    assert(document.isParsed && document.semantic.valid);
    assert(document.tree.nodes == reference.tree.nodes);
    assert(document.semantic.nodes == previousFacts.nodes);
    assert(document.semantic.page == previousFacts.page);
    data[] = 0; // Input backing can be overwritten or released after parse.
    assert(document.tree.nodes == reference.tree.nodes);
    assert(document.semantic.nodes == previousFacts.nodes);
    // Preserve exact parse failure rather than manufacture empty analysis.
    auto failed = parseHtmlDocument(cast(const(ubyte)[]) "oversized", "UTF-8", "", 1);
    assert(!failed.isParsed && failed.failure.reason == HtmlFailureReason.rawLimit);
    assertThrown(failed.semantic);
}
