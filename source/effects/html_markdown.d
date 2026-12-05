/// Bounded mechanical Markdown rendering of the D-owned selected HTML tree.
module effects.html_markdown;

import effects.html_tree : HtmlNodeKind, HtmlTree;
import effects.html_tree_walk : attribute, endOf, headingLevel, hiddenTag,
    safeTarget, singleLine, white;
import std.conv : to;
import std.exception : assumeUnique;
import std.uni : isControl, isFormat, isWhite;
import std.utf : encode;

enum size_t maxMarkdownBytes = 4 * 1024 * 1024;
private enum string maxListIndent = "                     "; // 19 digits plus ". "

class HtmlMarkdownOutputLimit : Exception {
    this() pure { super("Markdown output exceeds 4 MiB"); }
}

private struct Writer {
    char[] bytes;
    version (unittest) size_t putCalls;
    version (unittest) size_t lastPutLength;

    void put(scope const(char)[] value) pure {
        if (value.length > maxMarkdownBytes - bytes.length)
            throw new HtmlMarkdownOutputLimit;
        version (unittest) {
            ++putCalls;
            lastPutLength = value.length;
        }
        bytes ~= value;
    }

    size_t putDecimal(ulong value) pure {
        char[ulong.sizeof * 3] digits;
        size_t start = digits.length;
        do {
            digits[--start] = cast(char)('0' + value % 10);
            value /= 10;
        } while (value);
        auto length = digits.length - start;
        put(digits[start .. $]);
        return length;
    }

    // Issue #527 item 2: a text node's own leading collapsed-whitespace
    // space (from `clean()`'s "one or more whitespace chars at the run's
    // start collapse to a single space" rule) is a real, meaningful word
    // separator when it follows other TEXT (the existing ' '-vs-' ' dedup
    // below), but pure noise when it follows a NEWLINE already written to
    // `bytes` -- whether that newline came from a `<br>`'s own hard-break
    // marker or (via `block()`) a block-level separator. A newline already
    // visually separates the next line's content; a stray extra space
    // right after it is never meaningful. Real-corpus repro (world-kbs-
    // co-kr.html, a `<br>`-separated single paragraph, pretty-printed with
    // a newline after every `<br>`): "...colder.<br />\nMax Lee..." used to
    // render as "...colder.  \n Max Lee..." (bogus leading space on the
    // continuation line); with the '\n' case added below it renders as
    // "...colder.  \nMax Lee...".
    void putText(string value) pure {
        if (value.length && value[0] == '.' && bytes.length &&
            bytes[$ - 1] >= '0' && bytes[$ - 1] <= '9') put("\\");
        if (value.length && bytes.length &&
            (bytes[$ - 1] == ' ' || bytes[$ - 1] == '\n') &&
            value[0] == ' ') put(value[1 .. $]);
        else put(value);
    }

    void trim() pure {
        while (bytes.length && (bytes[$ - 1] == ' ' || bytes[$ - 1] == '\n'))
            bytes.length--;
    }

    // Issue #527 item 2: strips only trailing literal ' ' characters (never
    // '\n'), unlike `trim()`. Used right before a `<br>` writes its own
    // canonical two-space hard-break marker, so pre-existing trailing
    // whitespace collapsed onto the same line (e.g. a text node's own
    // trailing collapsed space, from pretty-printed source HTML with a
    // newline right before the `<br>`) doesn't inflate that marker past two
    // spaces. Never strips a preceding '\n' -- an immediately preceding
    // `<br>` (a "double <br>" blank line) must keep its own already-written
    // hard-break marker intact.
    void trimTrailingSpaces() pure {
        while (bytes.length && bytes[$ - 1] == ' ') bytes.length--;
    }

    // Mirror of `trim()` at the other end. Issue #516 follow-up: a list
    // item's own content buffer can pick up a leading collapsed space from
    // pretty-printed indentation between `<li>` and its first real child
    // (e.g. `<li>\n  Text</li>`) -- `trim()` alone never catches this,
    // since it only ever strips the END of `bytes`. Left uncaught, that
    // leading space lands between the list marker ("- "/"N. ") and the
    // item's real text, widening the marker+space prefix by one column
    // without widening the continuation-line indent (`maxListIndent`'s own
    // `prefixLength` slice below) to match, which is exactly what makes a
    // CommonMark parser misread the item as an indented code block instead
    // of list content.
    void trimLeading() pure {
        size_t start;
        while (start < bytes.length && (bytes[start] == ' ' || bytes[start] == '\n'))
            ++start;
        if (start) bytes = bytes[start .. $];
    }

    void block() pure {
        trim();
        if (bytes.length) put("\n\n");
    }

    // bytes starts empty, is only grown internally, and is consumed here.
    string finish() pure nothrow {
        if (!bytes.length) {
            bytes = null;
            return null;
        }
        return assumeUnique(bytes);
    }
}

unittest {
    Writer writer;
    writer.put("complete");
    auto storage = writer.bytes.ptr;
    auto finished = writer.finish();
    assert(finished == "complete");
    assert(finished.ptr == storage);
    assert(writer.bytes is null);
    writer.put("new");
    assert(finished == "complete");

    Writer splitNumericPunctuation;
    splitNumericPunctuation.putText("1");
    splitNumericPunctuation.putText(". Not a list");
    assert(splitNumericPunctuation.bytes == "1\\. Not a list");

    writer.bytes.length = 0;
    assert(writer.finish() is null);
    assert(writer.bytes is null);

    foreach (value; [ulong(0), 9, 10, 99, 100, cast(ulong)long.max]) {
        Writer decimal;
        auto length = decimal.putDecimal(value);
        assert(decimal.bytes == value.to!string);
        assert(length == decimal.bytes.length && decimal.putCalls == 1 &&
            decimal.lastPutLength == decimal.bytes.length);
    }
    Writer exactFit;
    exactFit.bytes.length = maxMarkdownBytes - 3;
    assert(exactFit.putDecimal(100) == 3);
    assert(exactFit.bytes.length == maxMarkdownBytes);
    Writer oneOver;
    oneOver.bytes.length = maxMarkdownBytes - 2;
    import std.exception : assertThrown;
    assertThrown!HtmlMarkdownOutputLimit(oneOver.putDecimal(100));
}

// Issue #516 follow-up: a text node consisting entirely of pretty-printed
// indentation/formatting whitespace (e.g. the "\n" between `<ol>` and its
// first `<li>`, or between successive `<li>`s) is structural noise, not
// inter-word content -- unlike an ordinary text node's whitespace RUN
// WITHIN real content (which `clean()` correctly collapses to a single
// space), a text node that is *nothing but* whitespace between block-level
// list siblings must contribute nothing at all. Byte-indexed ASCII check,
// matching `singleLine()`'s own existing convention for this exact
// question elsewhere in this file.
private bool isWhitespaceOnlyText(string text) pure {
    foreach (c; text) if (!white(c)) return false;
    return true;
}

// Exported (not just module-private) so `html_main_content_markdown.d` can
// apply this exact same literal-character escaping (backslash-escaping
// Markdown-significant punctuation, `&`/`<`/`>` entity-escaping, whitespace
// collapsing) to `selectedStructuredData`'s recovered plain text -- text
// that never passes through `renderNode`/`renderMarkdownFrom` at all
// (issue #411's JSON-LD fallback has no tree node to render from). Using
// this same helper, rather than a second hand-written equivalent, is what
// keeps escaping identical between the two Markdown-producing paths; see
// `html_main_content_markdown.d`'s own doc comment for that decision.
// Behavior is completely unchanged -- only the access modifier moved.
string clean(string input, bool code = false, bool preserveJoinControls = false) pure {
    Writer writer;
    bool pending;
    bool previousWasDigit;
    foreach (dchar c; input) {
        if (code) {
            if (c == '\r') c = '\n';
            if (c == '\n' || c == '\t' || c == 0x2028 || c == 0x2029) {
                writer.put(c == '\t' ? "\t" : "\n");
                continue;
            }
            if (isControl(c) || (isFormat(c) &&
                    !(preserveJoinControls && (c == 0x200c || c == 0x200d)))) continue;
            char[4] encoded;
            writer.put(cast(string)encoded[0 .. encode(encoded, c)]);
            continue;
        }
        // isWhite is checked before isControl: `\n`, `\t`, `\r`, `\f`, `\v`
        // are Unicode Cc (control) characters that are ALSO White_Space, so
        // an isControl-first check would drop them outright (issue #516)
        // instead of collapsing them into the same single space as an
        // ordinary run of ' '/NBSP. isWhite already covers 0x2028/0x2029
        // (previously special-cased here because isSpace alone does not),
        // so that OR-clause is now redundant and removed. A control
        // character that is not whitespace (NUL, ESC, other C0/C1 controls)
        // falls through to the isControl check below and is still dropped
        // exactly as before.
        if (isWhite(c)) {
            previousWasDigit = false;
            pending = true;
            continue;
        }
        if (isControl(c) || (isFormat(c) &&
                    !(preserveJoinControls && (c == 0x200c || c == 0x200d)))) continue;
        if (pending) writer.put(" ");
        pending = false;
        const escapePeriod = c == '.' && previousWasDigit;
        const currentIsDigit = c >= '0' && c <= '9';
        previousWasDigit = currentIsDigit;
        switch (c) {
        case '\\': case '`': case '*': case '_': case '{': case '}':
        case '[': case ']': case '(': case ')': case '#': case '+':
        case '-': case '!': case '|': case '~':
            writer.put("\\"); break;
        case '&': writer.put("&amp;"); continue;
        case '<': writer.put("&lt;"); continue;
        case '>': writer.put("&gt;"); continue;
        default: break;
        }
        char[4] encoded;
        if (escapePeriod) writer.put("\\");
        writer.put(cast(string)encoded[0 .. encode(encoded, c)]);
    }
    if (pending) writer.put(" ");
    return writer.finish();
}

// Issue #516 regression: `isControl` was checked before `isSpace` in
// `clean()`'s non-code path, and `\n`/`\t`/`\r` are Unicode Cc (control)
// characters, so they hit the isControl branch first and were dropped
// outright instead of collapsing into a single space -- silently gluing
// adjacent words together in the Markdown output. Fail before the fix
// (isControl checked first): `clean("first\nsecond")` produced
// "firstsecond". Pass after (isWhite checked first, replacing the narrower
// isSpace which does not cover these control-whitespace characters): words
// stay space-separated, using the same `pending`-flag run-collapsing an
// ordinary space run already got.
unittest {
    assert(clean("first\nsecond") == "first second",
        "a bare newline between words must collapse to a space, not glue them (#516)");
    assert(clean("third\tfourth") == "third fourth",
        "a bare tab between words must collapse to a space, not glue them (#516)");
    assert(clean("fifth\r\nsixth") == "fifth sixth",
        "a CRLF pair between words must collapse to a single space, not glue them (#516)");
    assert(clean("seventh\n\t\reighth") == "seventh eighth",
        "a run of mixed whitespace-classified control characters must still " ~
        "collapse to a single space (#516)");
    assert(clean("A sentence.") == "A sentence.",
        "ordinary periods are literal Markdown, not escape sequences");
    assert(clean("1. Not a list") == "1\\. Not a list",
        "a leading ordered-list marker still needs escaping");
    assert(clean("123456789. Still not a list") ==
        "123456789\\. Still not a list");
    assert(clean("1234567890. Numeric punctuation stays conservatively escaped") ==
        "1234567890\\. Numeric punctuation stays conservatively escaped");

    // A genuinely non-whitespace control character (NUL) must still be
    // dropped outright, not converted to a space -- this must not regress.
    assert(clean("ninth\0tenth") == "ninthtenth",
        "a non-whitespace control character (NUL) must still be dropped " ~
        "outright, not converted to a space (#516)");

    // The `code` path is a distinct, unaffected branch: it deliberately
    // preserves `\n`/`\t` literally (canonicalizing `\r` to `\n`) rather
    // than collapsing them, exactly as before this fix.
    assert(clean("first\nsecond", true) == "first\nsecond");
    assert(clean("first\tsecond", true) == "first\tsecond");
    // Issue #527 item 5, investigated and left as-is (won't-fix): a literal
    // CRLF pair here doubles into "\n\n" (each byte independently matches
    // the `c == '\r' -> '\n'` remap followed by the `c == '\n'` branch, so
    // the pair emits two newlines instead of collapsing to one). This is a
    // real, narrow oddity of `clean()`'s own code-mode contract in
    // isolation, but it is provably unreachable through this repository's
    // only two real callers (`nodeText(tree, index)` in the `pre`/`code`
    // branches of `renderNode`, both a few lines below): every one of
    // them is always parser-mediated text, and HTML5 tokenization (which
    // this repository's lexbor binding implements) mandates normalizing
    // every CR and CRLF to a bare LF during preprocessing, before a single
    // byte of text ever reaches a DOM text node -- confirmed empirically,
    // not assumed, by parsing `<pre>line one\r\nline two</pre>` through
    // this repository's own `parseHtml` and inspecting the resulting tree
    // node's raw bytes: no `\r` (0x0D) byte survives, only `\n` (0x0A).
    // This assert exists to PIN that specific, unreachable-in-production
    // edge case's current behavior (added by #516, unchanged here), not to
    // exercise something a real caller can trigger -- adding CRLF-collapsing
    // logic to a `pure`, already-well-tested function purely to correct an
    // input shape nothing in this codebase can ever produce would add real
    // surface area for zero real user-facing benefit, so this ticket leaves
    // the behavior exactly as pinned.
    assert(clean("first\r\nsecond", true) == "first\n\nsecond");
}

private string markdownTarget(string target, bool inCell = false) pure {
    Writer writer;
    size_t runStart;
    foreach (i, c; target) {
        if (c != '&' && !(inCell && c == '|')) continue;
        if (runStart < i) writer.put(target[runStart .. i]);
        writer.put(c == '&' ? "&amp;" : "\\|");
        runStart = i + 1;
    }
    if (runStart < target.length) writer.put(target[runStart .. $]);
    return writer.finish();
}

// GFM splits on pipes before parsing inline code spans or link targets.
// In code, add one table escape regardless of prior literal backslashes:
// the table parser removes exactly that escape and inline code preserves
// the original backslashes as code content, not Markdown escapes.
private string escapeCodeTablePipes(string value) pure {
    import std.algorithm.searching : canFind;
    if (!value.canFind('|')) return value;
    Writer writer;
    size_t start;
    foreach (i, c; value) {
        if (c != '|') continue;
        writer.put(value[start .. i]);
        writer.put("\\|");
        start = i + 1;
    }
    writer.put(value[start .. $]);
    return writer.finish();
}

unittest {
    assert(markdownTarget("") is null);
    assert(markdownTarget("plain/é") == "plain/é");
    assert(markdownTarget("&a&&b&") == "&amp;a&amp;&amp;b&amp;");
}

private string nodeText(const ref HtmlTree tree, size_t index) pure {
    Writer writer;
    foreach (i; index + 1 .. endOf(tree, index)) {
        bool breakNode = tree.nodes[i].kind == HtmlNodeKind.element &&
            tree.nodes[i].name == "br";
        if (tree.nodes[i].kind != HtmlNodeKind.text && !breakNode) continue;
        bool hidden;
        for (size_t parent = tree.nodes[i].parentIndex;
             parent != index && parent != size_t.max && parent < i;
             parent = tree.nodes[parent].parentIndex) {
            auto name = tree.nodes[parent].name;
            if (hiddenTag(name)) { hidden = true; break; }
        }
        if (!hidden) writer.put(breakNode ? "\n" : tree.nodes[i].text);
    }
    return writer.finish();
}

private size_t longestRun(string value, char marker) pure {
    size_t current, longest;
    foreach (char c; value) {
        current = c == marker ? current + 1 : 0;
        if (current > longest) longest = current;
    }
    return longest;
}

/// Independently-toggleable structural fidelity for a Markdown render:
/// whether inline emphasis (bold/italic), link targets, image sources,
/// tables, lists, blockquotes, and code blocks are preserved as real
/// Markdown syntax, or flattened to plain text/prose. Issue #477
/// (trafilatura-parity `--formatting`/`--links`/`--images`) added the first
/// three fields; issue #478 (trafilatura-parity `--no-tables`-shaped
/// block-level fidelity) added `tables`/`lists`/`quotes`/`code`.
///
/// All seven default `true`. Unlike trafilatura -- where `--formatting`/
/// `--links`/`--images` opt a stripped-by-default renderer INTO richness,
/// and `--no-tables` is the only block-level opt-OUT it exposes at all (it
/// has no equivalent `--no-lists`/`--no-quotes`/`--no-code`) -- every field
/// here opts an already-rich-by-default renderer OUT of one dimension of
/// fidelity, matching this struct's own pre-existing (#477) polarity for
/// consistency: a caller who explicitly wants plainer output flips a field
/// off, rather than a second, differently-polarized options mechanism
/// existing alongside this one. See this module's doc comment / the issue
/// #477 PR description for the fuller inline-fidelity tradeoff.
///
/// Disabling a dimension degrades to a plain-text/prose fallback that keeps
/// the real content and loses only the Markdown syntax marking its
/// structure -- never drops text outright. This mirrors trafilatura's own
/// opt-out *shape* (`--no-tables`), not its exact opt-out *semantics*:
/// trafilatura's `--no-tables` discards table content at extraction time
/// (confirmed against pinned trafilatura==2.2.0 -- see this module's table
/// fixture), whereas every field here is a rendering-only degrade, matching
/// this struct's own pre-existing `formatting`/`links`/`images` precedent
/// (an unsafe link/image target already degrades to plain visible text with
/// no `[...](...)`/`![...](...)` wrapping; `formatting=false` unwraps
/// `strong`/`b`/`em`/`i` the same way any other unrecognized inline element
/// already unwraps). Concretely: `tables=false` renders each row as a
/// plain `- cell | cell` line (this renderer's pre-#478 table behavior,
/// kept as the graceful degrade rather than trafilatura's outright drop);
/// `lists=false` renders each (possibly nested) list item as its own plain
/// paragraph with no bullet/number marker; `quotes=false` renders a
/// blockquote's content as a plain paragraph with no `> ` marker;
/// `code=false` renders `pre`/`code` content as ordinary prose text (normal
/// whitespace collapsing and literal-character escaping), with no fence or
/// backtick delimiters.
struct MarkdownRenderOptions {
    bool formatting = true;
    bool links = true;
    bool images = true;
    bool tables = true;
    bool lists = true;
    bool quotes = true;
    bool code = true;
    /// Opt in to syntax-only blank GFM headers for headerless HTML tables.
    /// Defaults false to preserve the legacy pipe-row output contract.
    bool gfmHeaderlessTables = false;
    /// Opt in to rectangular anchor-position projection of HTML cell spans.
    /// GFM cannot represent merged cells; their continuation slots are blank.
    bool gfmTableSpans = false;
    /// Preserve explicit zero-width joining controls in visible DOM text/code.
    /// Bidi overrides and all other format/control characters stay stripped.
    /// URI target validation remains unchanged.
    bool preserveJoinControls = false;
}

private enum CellMode { none, inert, pipe }

private void renderChildren(const ref HtmlTree tree, size_t parent,
    ref Writer writer, size_t depth, const ref MarkdownRenderOptions options,
    CellMode cellMode = CellMode.none) pure;

private void renderTable(const ref HtmlTree tree, size_t tableIndex,
    ref Writer writer, size_t depth, const ref MarkdownRenderOptions options) pure;

// A non-none `cellMode` marks that `writer` is accumulating content that a caller further
// up the stack (a `renderTable` data/header cell, or an already-flattened
// nested table/row reached via this same flag) will pass through
// `singleLine()` and fold into ONE GFM table cell. `singleLine()` only
// collapses whitespace/newlines -- it does not escape `|`/`-`, so any real
// pipe-table syntax (`renderTable`'s own `| ... |` / `|---|` literals, or
// the plain-bullet-row bare `- `/` | ` literals below) written into that
// Writer would land as an unescaped, structurally-significant fragment
// inside the OUTER cell, corrupting its GFM (issue #493: a nested `<table>`
// produced exactly this -- a stray `|---|` delimiter-row fragment bleeding
// into the outer table's data cell). Ordinary text content is unaffected:
// `clean()` already backslash-escapes a literal `|`/`-` in real text, so
// only the renderer's OWN literal structural characters are the hazard.
// While `cellMode` is non-none, `table` and `tr` nodes take a degraded, inert path
// (see their branches below) instead of emitting that literal syntax, and
// every recursive call propagates `cellMode` unchanged so a table nested
// arbitrarily deep inside a cell (e.g. `<td><div><table>...`) degrades the
// same way rather than reverting to real table syntax one level down.
// Markdown link labels and emphasis runs cannot contain blank paragraph
// boundaries. A figure nested in one of those HTML wrappers must keep its
// caption and image/text on the same line instead of breaking the wrapper.
private bool inlineFormattingAncestor(const ref HtmlTree tree, size_t index,
        const ref MarkdownRenderOptions options) pure {
    for (size_t i = tree.nodes[index].parentIndex; i != size_t.max;
            i = tree.nodes[i].parentIndex) {
        ref const node = tree.nodes[i];
        if (options.links && node.name == "a" && safeTarget(attribute(node, "href")))
            return true;
        if (options.formatting && (node.name == "strong" || node.name == "b" ||
                node.name == "em" || node.name == "i")) return true;
    }
    return false;
}

private void renderNode(const ref HtmlTree tree, size_t index,
    ref Writer writer, size_t depth, const ref MarkdownRenderOptions options,
    CellMode cellMode = CellMode.none) pure {
    if (depth > 128) throw new HtmlMarkdownOutputLimit;
    const inCell = cellMode != CellMode.none;
    const inPipeCell = cellMode == CellMode.pipe;
    ref const node = tree.nodes[index];
    if (node.kind == HtmlNodeKind.text) {
        writer.putText(clean(node.text, false, options.preserveJoinControls));
        return;
    }
    string name = node.name;
    if (hiddenTag(name)) return;
    if (name == "br") {
        // Issue #527 item 2: real-corpus repro (www-tofugu-com.html's
        // address block, `<p>\n5 Chome-3-23 Minatocho\n<br>\n...`) -- the
        // text node right before `<br>` ends with its own trailing
        // collapsed space (from the newline in the source right before the
        // tag), so writing the canonical "  \n" marker unconditionally
        // produced three trailing spaces ("Minatocho   \n") instead of the
        // canonical two. Trimming only trailing ' ' chars first (never
        // '\n', so a preceding `<br>`'s own already-written hard-break
        // marker survives a "double <br>" blank line) keeps the marker at
        // exactly two spaces regardless of what preceded it.
        writer.trimTrailingSpaces();
        writer.put("  \n");
        return;
    }
    if (name == "img") {
        auto alt = clean(attribute(node, "alt"), false, options.preserveJoinControls);
        if (options.images) {
            auto src = attribute(node, "src");
            if (safeTarget(src)) {
                writer.put("![");
                writer.put(alt);
                writer.put("](<");
                writer.put(markdownTarget(src, inPipeCell));
                writer.put(">)");
                return;
            }
        }
        writer.putText(alt);
        return;
    }
    if (name == "pre" && options.code) {
        auto content = clean(nodeText(tree, index), true, options.preserveJoinControls);
        auto fenceLength = longestRun(content, '`') + 1;
        if (fenceLength < 3) fenceLength = 3;
        auto fence = new char[fenceLength];
        fence[] = '`';
        writer.block();
        writer.put(fence);
        writer.put("\n");
        writer.put(inPipeCell ? escapeCodeTablePipes(content) : content);
        if (!content.length || content[$ - 1] != '\n') writer.put("\n");
        writer.put(fence);
        writer.block();
        return;
    }
    if (name == "code" && options.code) {
        auto content = singleLine(clean(nodeText(tree, index), true, options.preserveJoinControls));
        if (!content.length) return;
        auto ticks = new char[longestRun(content, '`') + 1];
        ticks[] = '`';
        const padded = content[0] == '`' || content[$ - 1] == '`';
        writer.put(ticks);
        if (padded) writer.put(" ");
        writer.put(inPipeCell ? escapeCodeTablePipes(content) : content);
        if (padded) writer.put(" ");
        writer.put(ticks);
        return;
    }
    if ((name == "ul" || name == "ol") && options.lists) {
        writer.block();
        long ordinal = 1;
        if (name == "ol") {
            try { ordinal = to!long(attribute(node, "start")); }
            catch (Exception) { ordinal = 1; }
            if (ordinal < 1) ordinal = 1;
        }
        bool first = true;
        for (size_t child = index + 1; child < endOf(tree, index);
             child = endOf(tree, child)) {
            if (tree.nodes[child].parentIndex != index) continue;
            if (tree.nodes[child].name != "li") {
                // A text node that is nothing but pretty-printed
                // indentation between `<ol>`/`<li>` boundaries (the
                // routine "<ol>\n<li>...</li>\n<li>...</li>\n</ol>" shape)
                // is structural noise, not real inter-word content: it
                // must contribute nothing here, not a collapsed single
                // space written directly into the list's own markdown
                // stream (issue #516 follow-up -- before #516's own fix,
                // `clean()` happened to drop this same whitespace outright
                // via its isControl-first bug, which is what hid this
                // latent bug for newline-formatted lists specifically; a
                // literal space-only text node already triggered it before
                // #516 too).
                if (tree.nodes[child].kind == HtmlNodeKind.text &&
                    isWhitespaceOnlyText(tree.nodes[child].text)) continue;
                renderNode(tree, child, writer, depth + 1, options, cellMode); continue;
            }
            if (!first) writer.put("\n");
            first = false;
            Writer item;
            renderChildren(tree, child, item, depth + 1, options, cellMode);
            item.trim();
            item.trimLeading();
            size_t prefixLength = 2;
            if (name == "ul") writer.put("- ");
            else {
                prefixLength += writer.putDecimal(cast(ulong)ordinal);
                writer.put(". ");
            }
            if (ordinal < long.max) ++ordinal;
            auto itemValue = item.finish();
            size_t lineStart;
            foreach (i, c; itemValue) {
                if (c != '\n') continue;
                writer.put(itemValue[lineStart .. i + 1]);
                assert(prefixLength <= maxListIndent.length);
                writer.put(maxListIndent[0 .. prefixLength]);
                lineStart = i + 1;
            }
            writer.put(itemValue[lineStart .. $]);
        }
        writer.block();
        return;
    }
    if (name == "blockquote" && options.quotes) {
        Writer quote;
        renderChildren(tree, index, quote, depth + 1, options, cellMode);
        quote.trim();
        writer.block();
        writer.put("> ");
        size_t lineStart;
        foreach (i, c; quote.bytes) {
            if (c != '\n') continue;
            writer.put(quote.bytes[lineStart .. i + 1]);
            writer.put("> ");
            lineStart = i + 1;
        }
        writer.put(quote.bytes[lineStart .. $]);
        writer.block();
        return;
    }
    if (name == "table" && options.tables) {
        if (inCell) {
            // Flatten a table nested inside a cell to inert prose instead
            // of recursing into `renderTable`'s real `| ... |` / `|---|`
            // syntax -- see this function's own doc comment (`inCell`)
            // above for why. Walking its children with non-none cell mode
            // reaches this same `table`/`tr` degrade for anything nested
            // deeper, and every real cell's text still survives (only the
            // pipe/dash structure marking it as a table is lost).
            renderChildren(tree, index, writer, depth + 1, options, cellMode);
            return;
        }
        renderTable(tree, index, writer, depth, options);
        return;
    }
    if (name == "tr") {
        if (inCell) {
            // Same rationale as the `table` branch above: the plain
            // bullet-row degrade below writes a literal leading "- " and
            // " | " cell separators, which is exactly the same unescaped-
            // structural-pipe hazard one level down. Render each real
            // td/th cell's own content directly, joined by a plain space
            // (never a structural pipe), keeping the same cell mode throughout.
            writer.block();
            bool firstCell = true;
            for (size_t child = index + 1; child < endOf(tree, index);
                 child = endOf(tree, child)) {
                if (tree.nodes[child].parentIndex != index) continue;
                if (tree.nodes[child].name != "td" && tree.nodes[child].name != "th")
                    continue;
                if (!firstCell) writer.put(" ");
                firstCell = false;
                renderChildren(tree, child, writer, depth + 1, options, cellMode);
            }
            writer.block();
            return;
        }
        writer.block();
        writer.put("- ");
        bool first = true;
        for (size_t child = index + 1; child < endOf(tree, index);
             child = endOf(tree, child)) {
            if (tree.nodes[child].parentIndex != index) continue;
            if (!first) writer.put(" | ");
            first = false;
            Writer cell;
            renderChildren(tree, child, cell, depth + 1, options, CellMode.inert);
            writer.put(singleLine(cell.finish()));
        }
        writer.block();
        return;
    }
    if ((name == "figure" || name == "figcaption") &&
            inlineFormattingAncestor(tree, index, options)) {
        Writer inlineFigure;
        renderChildren(tree, index, inlineFigure, depth + 1, options, cellMode);
        auto flattened = singleLine(inlineFigure.finish());
        if (flattened.length) {
            writer.putText(" ");
            writer.putText(flattened);
            writer.putText(" ");
        }
        return;
    }
    int headingDepth;
    if (headingLevel(name, headingDepth)) {
        // ATX heading syntax has exactly one source line. A <br> or other
        // parser-repaired block within an HTML heading must not turn the
        // rest of its title into a separate paragraph in Markdown.
        import std.algorithm.searching : canFind;
        Writer title;
        renderChildren(tree, index, title, depth + 1, options, cellMode);
        auto value = title.finish();
        if (value.canFind('\n')) value = singleLine(value);
        writer.block();
        foreach (_; 0 .. headingDepth) writer.put("#");
        writer.put(" ");
        writer.putText(value);
        writer.block();
        return;
    }
    // "pre" and "blockquote" only ever reach here when their own dedicated,
    // real-syntax branch above was skipped because `options.code`/
    // `options.quotes` is false (that branch always `return`s before this
    // point when the option is on) -- this is exactly the graceful
    // plain-paragraph degrade `MarkdownRenderOptions`'s doc comment
    // describes: same blank-line block separation, no fence/`> ` marker.
    // Markdown has no ordinary definition-list syntax. Separate source
    // terms and definitions into paragraphs rather than concatenating
    // adjacent dt/dd text and gluing otherwise distinct words.
    bool block = name == "p" || name == "div" || name == "li" ||
        name == "dl" || name == "dt" || name == "dd" ||
        name == "table" || name == "pre" || name == "blockquote" ||
        name == "figure" || name == "figcaption";
    if (block) writer.block();
    if (options.formatting &&
        (name == "strong" || name == "b" || name == "em" || name == "i")) {
        Writer emphasized;
        renderChildren(tree, index, emphasized, depth + 1, options, cellMode);
        auto content = emphasized.finish();
        size_t left, right = content.length;
        while (left < right && content[left] == ' ') ++left;
        while (right > left && content[right - 1] == ' ') --right;
        writer.putText(content[0 .. left]);
        if (left < right) {
            auto marker = name == "strong" || name == "b" ? "**" : "*";
            writer.put(marker);
            writer.put(content[left .. right]);
            writer.put(marker);
        }
        writer.putText(content[right .. $]);
        if (block) writer.block();
        return;
    }
    if (name == "a" && options.links) {
        auto href = attribute(node, "href");
        const safe = safeTarget(href);
        // A transparent HTML anchor may wrap a complete flow heading.
        // Keep that heading a real Markdown block, with the link inside it.
        // A mixed-content card or link with nonheading siblings does not
        // meet this conservative single-heading predicate.
        if (safe && !inCell && !inlineFormattingAncestor(tree, index, options)) {
            size_t headingChild = size_t.max;
            int linkHeadingLevel;
            bool onlyHeading = true;
            for (size_t child = index + 1; child < endOf(tree, index);
                 child = endOf(tree, child)) {
                const ref item = tree.nodes[child];
                if (item.parentIndex != index) continue;
                if (item.kind == HtmlNodeKind.text && isWhitespaceOnlyText(item.text))
                    continue;
                if (headingChild != size_t.max || !headingLevel(item.name, linkHeadingLevel)) {
                    onlyHeading = false;
                    break;
                }
                headingChild = child;
            }
            if (onlyHeading && headingChild != size_t.max) {
                Writer title;
                renderChildren(tree, headingChild, title, depth + 2, options, cellMode);
                const text = singleLine(title.finish());
                if (text.length) {
                    writer.block();
                    foreach (_; 0 .. linkHeadingLevel) writer.put("#");
                    writer.put(" [");
                    writer.put(text);
                    writer.put("](<");
                    writer.put(markdownTarget(href));
                    writer.put(">)");
                    writer.block();
                    return;
                }
            }
        }
        // Issue #527 item 1: space- or newline-separated HTML inside the
        // anchor (e.g. `<a> <span>Head</span> </a>`, or the same written
        // across lines) collapses, via `clean()`, to a real leading/
        // trailing space in the rendered link text -- writing "[" and "]"
        // directly around that content used to trap the padding INSIDE the
        // brackets ("[ Head ](...)"). Render into a scratch buffer first
        // and move any leading/trailing space outside the brackets, exactly
        // mirroring the `strong`/`em` trim above.
        Writer linked;
        renderChildren(tree, index, linked, depth + 1, options, cellMode);
        auto content = linked.finish();
        size_t left, right = content.length;
        while (left < right && content[left] == ' ') ++left;
        while (right > left && content[right - 1] == ' ') --right;
        writer.putText(content[0 .. left]);
        if (safe) writer.put("[");
        if (left < right) writer.putText(content[left .. right]);
        if (safe) {
            writer.put("](<");
            writer.put(markdownTarget(href, inPipeCell));
            writer.put(">)");
        }
        writer.putText(content[right .. $]);
    } else renderChildren(tree, index, writer, depth + 1, options, cellMode);
    if (block) writer.block();
}

private void renderChildren(const ref HtmlTree tree, size_t parent,
    ref Writer writer, size_t depth, const ref MarkdownRenderOptions options,
    CellMode cellMode = CellMode.none) pure {
    for (size_t child = parent + 1; child < endOf(tree, parent);
         child = endOf(tree, child))
        if (tree.nodes[child].parentIndex == parent)
            renderNode(tree, child, writer, depth, options, cellMode);
}

// Issue #478 real GFM-shaped pipe table, modeled on pinned trafilatura==
// 2.2.0's own `--output-format markdown` table syntax (confirmed by running
// it, not guessed): `| cell | cell | \n`, a `|---|---|\n` delimiter row
// (present only when a header row was found, dash count matching the
// widest row's column count, no per-column width/alignment), and every row
// -- header and data alike -- right-padded with empty cells to that same
// widest-row column count. By default `colspan`/`rowspan` are not
// interpreted (matching this renderer's own pre-existing, already-
// documented policy in docs/html-markdown.md's "Tables" section, and
// matching trafilatura's own observed behavior: a `colspan="2")` header
// cell still occupies exactly one column slot, confirmed against pinned
// trafilatura==2.2.0). Opt-in gfmTableSpans projects explicit cell anchors.
// Only rows and cells belonging to THIS table (not a
// nested `<table>` inside one of its cells) are gathered into the grid --
// a nested table's own rows/cells are rendered separately, recursively, by
// the ordinary per-cell `renderChildren` call below (which is a normal
// `renderNode` recursion and so re-enters this same function for a nested
// `<table>` reached that way).
//
// Header-row detection: the table's structurally-first `<tr>` (whether
// inside a `<thead>` or not) is treated as a header, and gets the
// delimiter row beneath it, iff it contains at least one `<th>` cell --
// confirmed against pinned trafilatura==2.2.0, which emits no delimiter
// row at all for an all-`<td>` first row (even when a later row happens to
// contain a `<th>`), and which does emit one for a first row that is a mix
// of `<th>`/`<td>` cells (a real, common shape: a leading `<th scope="row">`
// row-label cell alongside ordinary `<td>` data cells in the same row).
//
// Caption: a direct `<caption>` child's content is rendered as its own
// plain text line immediately before the grid, not folded into the grid as
// a pseudo-row. This is a deliberate divergence from pinned trafilatura==
// 2.2.0's own caption handling (confirmed by running it): it renders a
// caption as an entirely separate one-cell "table" (its own delimiter row
// padded out to the real table's column count, immediately followed by the
// real header's own second delimiter row) -- a second invented rectangular
// grid for non-tabular content that this renderer chooses not to
// replicate, in keeping with this module's existing "never synthesize
// structure that was not there" posture (see `docs/html-markdown.md`).
// Preserving the caption's real text (rather than trafilatura's own
// apparent drop-on-`--no-tables` semantics, and rather than silently
// discarding it the way a naive tr-only tree walk would) keeps this
// addition data-preserving, matching every other dimension in
// `MarkdownRenderOptions`.
// Project source cell anchors into a rectangular GFM grid, without duplicating
// visible text. The HTML model reserves columns across subsequent rows; GFM
// has no spans, so covered slots become empty. Clip row spans to actual
// source rows of the same group rather than inventing additional rows.
// Ambiguous overlapping spans and exceptionally wide/dense layouts retain the
// existing text-preserving linear projection instead of fabricating positions.
private struct CellSpan {
    size_t columns = 1;
    size_t rows = 1;
}

private size_t tableSpan(string raw, size_t maximum, bool allowZero) pure nothrow @nogc {
    size_t i;
    while (i < raw.length && (raw[i] == ' ' || raw[i] == '\t' || raw[i] == '\r' ||
            raw[i] == '\n' || raw[i] == '\f')) ++i;
    if (i < raw.length && raw[i] == '+') ++i;
    if (i == raw.length || raw[i] < '0' || raw[i] > '9') return 1;
    size_t value;
    while (i < raw.length && raw[i] >= '0' && raw[i] <= '9') {
        const digit = cast(size_t)(raw[i++] - '0');
        if (value > (maximum - digit) / 10) return maximum;
        value = value * 10 + digit;
    }
    return value || allowZero ? value : 1;
}

private bool projectTableSpans(ref string[][] rows, const ref CellSpan[][] spans,
        const ref size_t[] groups, ref size_t maxCols) pure {
    enum size_t maxGridColumns = 4096;
    enum size_t maxGridCells = 262_144;
    if (!rows.length) return true;
    size_t[] activeUntil;
    string[][] projected;
    size_t width, groupEnd;
    foreach (r, row; rows) {
        if (r == groupEnd) {
            groupEnd = r + 1;
            while (groupEnd < groups.length && groups[groupEnd] == groups[r]) ++groupEnd;
        }
        string[] aligned;
        aligned.length = activeUntil.length;
        size_t col;
        foreach (c, value; row) {
            const span = spans[r][c];
            while (col < activeUntil.length && activeUntil[col] > r) ++col;
            if (col > maxGridColumns || span.columns > maxGridColumns - col)
                return false;
            const finish = col + span.columns;
            if (finish > maxGridCells / rows.length) return false;
            if (finish > aligned.length) aligned.length = finish;
            if (finish > activeUntil.length) activeUntil.length = finish;
            const availableRows = groupEnd - r;
            const extent = span.rows == 0 || span.rows > availableRows ?
                availableRows : span.rows;
            foreach (slot; col .. finish) {
                // A malformed span crossing an already occupied slot has no
                // unambiguous anchor in the source table model.
                if (activeUntil[slot] > r) return false;
                activeUntil[slot] = r + extent;
            }
            aligned[col] = value;
            col = finish;
        }
        if (aligned.length > width) width = aligned.length;
        projected ~= aligned;
    }
    rows = projected;
    maxCols = width;
    return true;
}

private void renderTable(const ref HtmlTree tree, size_t tableIndex,
    ref Writer writer, size_t depth, const ref MarkdownRenderOptions options) pure {
    if (depth > 128) throw new HtmlMarkdownOutputLimit;
    string captionText;
    bool hasCaption;
    string[][] rows;
    bool[] rowHasHeaderCell;
    CellSpan[][] spans;
    size_t[] groups;
    bool hasSpan;
    size_t maxCols;
    size_t tableEnd = endOf(tree, tableIndex);
    for (size_t i = tableIndex + 1; i < tableEnd; ++i) {
        ref const candidate = tree.nodes[i];
        if (candidate.kind != HtmlNodeKind.element) continue;
        if (candidate.name == "caption" && candidate.parentIndex == tableIndex &&
            !hasCaption) {
            Writer caption;
            renderChildren(tree, i, caption, depth + 1, options);
            captionText = singleLine(caption.finish());
            hasCaption = true;
            continue;
        }
        if (candidate.name != "tr") continue;
        // Walk up to the nearest ancestor `<table>`; only a row whose
        // nearest table ancestor is this exact table belongs in this
        // table's own grid -- a row that belongs to a table nested inside
        // one of this table's cells does not (it is rendered separately,
        // recursively, when that cell's own content is rendered below).
        size_t parent = candidate.parentIndex;
        bool ownRow;
        while (parent != size_t.max) {
            if (tree.nodes[parent].name == "table") {
                ownRow = parent == tableIndex;
                break;
            }
            parent = tree.nodes[parent].parentIndex;
        }
        if (!ownRow) continue;
        string[] cells;
        CellSpan[] rowSpans;
        bool hasHeaderCell;
        // GFM layer escapes are only decoded by a recognized pipe table.
        // A headerless legacy row projection must keep its old bytes.
        bool pipeTable = options.gfmHeaderlessTables ||
            (rowHasHeaderCell.length && rowHasHeaderCell[0]);
        if (!pipeTable && !rows.length) {
            for (size_t child = i + 1; child < endOf(tree, i);
                 child = endOf(tree, child)) {
                if (tree.nodes[child].parentIndex == i && tree.nodes[child].name == "th") {
                    pipeTable = true;
                    break;
                }
            }
        }
        for (size_t child = i + 1; child < endOf(tree, i); child = endOf(tree, child)) {
            if (tree.nodes[child].parentIndex != i) continue;
            if (tree.nodes[child].name != "td" && tree.nodes[child].name != "th") continue;
            if (tree.nodes[child].name == "th") hasHeaderCell = true;
            Writer cell;
            // This cell's content is about to be flattened
            // by `singleLine()` and folded into ONE cell of THIS table's own
            // grid; a nested `<table>` (or its `tr`) reached from here must
            // degrade to inert prose rather than emit its own real pipe-
            // table syntax into this same Writer (issue #493; see
            // `renderNode`'s `cellMode` doc comment for the full mechanism).
            renderChildren(tree, child, cell, depth + 1, options,
                pipeTable ? CellMode.pipe : CellMode.inert);
            cells ~= singleLine(cell.finish());
            if (options.gfmTableSpans) {
                auto span = CellSpan(
                    tableSpan(attribute(tree.nodes[child], "colspan"), 1000, false),
                    tableSpan(attribute(tree.nodes[child], "rowspan"), 65_534, true));
                rowSpans ~= span;
                hasSpan |= span.columns != 1 || span.rows != 1;
            }
        }
        if (options.gfmTableSpans) {
            spans ~= rowSpans;
            groups ~= candidate.parentIndex;
        }
        if (cells.length > maxCols) maxCols = cells.length;
        rows ~= cells;
        rowHasHeaderCell ~= hasHeaderCell;
    }
    if (!hasCaption && !rows.length) return;
    if (hasSpan) projectTableSpans(rows, spans, groups, maxCols);
    writer.block();
    if (hasCaption) {
        writer.put(captionText);
        if (rows.length) writer.block();
    }
    bool hasHeader = rows.length && rowHasHeaderCell[0];
    if (options.gfmHeaderlessTables && !hasHeader && maxCols) {
        // GFM requires a syntactic header. Empty cells preserve the absence
        // of source header labels; every real source row remains a data row.
        writer.put("|");
        foreach (_; 0 .. maxCols) writer.put(" |");
        writer.put("\n|");
        foreach (_; 0 .. maxCols) writer.put("---|");
        writer.put("\n");
    }
    foreach (rowIndex, row; rows) {
        writer.put("| ");
        foreach (col; 0 .. maxCols) {
            if (col) writer.put(" | ");
            if (col < row.length) writer.put(row[col]);
        }
        writer.put(" | \n");
        if (rowIndex == 0 && hasHeader) {
            writer.put("|");
            foreach (_; 0 .. maxCols) writer.put("---|");
            writer.put("\n");
        }
    }
    writer.block();
}

/// Convert a bounded selected tree without reading HTML or publishing output.
/// An output-cap exception exposes no partial string to the caller. `options`
/// defaults to full inline structural fidelity (formatting/links/images all
/// preserved) -- the renderer's already-shipped #431/#438 behavior, so every
/// existing caller that does not pass `options` sees byte-identical output
/// to before issue #477.
string renderMarkdown(const ref HtmlTree tree,
    const MarkdownRenderOptions options = MarkdownRenderOptions.init) pure {
    Writer writer;
    for (size_t i; i < tree.nodes.length; i = endOf(tree, i)) {
        if (tree.nodes[i].parentIndex == size_t.max)
            renderNode(tree, i, writer, 0, options);
    }
    // Issue #527 item 2: a whitespace-only ROOT text node before the first
    // real top-level content (e.g. `<body> <a href="/menu">Menu</a>...`,
    // real-corpus repro deleuze-enacademic-com.html) collapses to a single
    // leading space that nothing else ever trims -- every OTHER whitespace
    // boundary in this renderer is covered by a block-level `trim()`/
    // `block()` call or (since the fix just above) `putText`'s own after-
    // newline dedup, but there is no "before" for the very first byte.
    writer.trimLeading();
    writer.trim();
    if (writer.bytes.length) writer.put("\n");
    // Do not retain the growable buffer's spare capacity in the public result.
    return writer.bytes.idup;
}

/// Same finalization as `renderMarkdown`, but rooted at a single caller-chosen
/// node instead of iterating every root -- lets a caller (e.g. main-content
/// selection) render Markdown for just one selected subtree. `renderNode`
/// itself is untouched; this only changes which node(s) it is invoked from.
/// `options` defaults exactly as `renderMarkdown`'s does (see its own doc
/// comment) -- byte-identical to before issue #477 for every caller that
/// does not pass one.
string renderMarkdownFrom(const ref HtmlTree tree, size_t startIndex,
    const MarkdownRenderOptions options = MarkdownRenderOptions.init) pure {
    Writer writer;
    renderNode(tree, startIndex, writer, 0, options);
    // See `renderMarkdown`'s own comment above this same call.
    writer.trimLeading();
    writer.trim();
    if (writer.bytes.length) writer.put("\n");
    // Do not retain the growable buffer's spare capacity in the public result.
    return writer.bytes.idup;
}

unittest {
    // Regression proof: for a tree with exactly one root, rendering from
    // that root via `renderMarkdownFrom` must be byte-identical to
    // `renderMarkdown`'s own whole-document iteration -- proving the
    // extraction changed neither `renderNode`'s behavior nor the shared
    // finalization (trim + trailing newline).
    import effects.html_tree : parseHtml;

    auto outcome = parseHtml(cast(const(ubyte)[]) (
        "<article><h1>Field notes from the delta survey</h1>" ~
        "<p>The survey team spent three weeks mapping the delta.</p></article>"));
    assert(outcome.isParsed);
    auto tree = outcome.tree;

    size_t rootIndex = size_t.max;
    size_t rootCount;
    foreach (i, node; tree.nodes)
        if (node.parentIndex == size_t.max) { rootIndex = i; ++rootCount; }
    assert(rootCount == 1, "fixture must have exactly one root for this proof");

    auto whole = renderMarkdown(tree);
    auto fromRoot = renderMarkdownFrom(tree, rootIndex);
    assert(fromRoot == whole);
    // Punctuation rendering is identical whether reached via
    // `renderMarkdown` or `renderMarkdownFrom`.
    assert(whole == "# Field notes from the delta survey\n\n" ~
        "The survey team spent three weeks mapping the delta.\n");
}

unittest {
    // `renderMarkdownFrom` scoped to a non-root subtree renders only that
    // subtree's real Markdown structure, not sibling/boilerplate content
    // that sits outside it.
    import effects.html_tree : parseHtml;

    auto outcome = parseHtml(cast(const(ubyte)[]) (
        "<nav>Home About</nav>" ~
        "<article><h1>Delta survey</h1><p>Three weeks of fieldwork.</p></article>" ~
        "<footer>Copyright</footer>"));
    assert(outcome.isParsed);
    auto tree = outcome.tree;

    size_t articleIndex = size_t.max;
    foreach (i, node; tree.nodes)
        if (node.name == "article") articleIndex = i;
    assert(articleIndex != size_t.max);

    auto scoped = renderMarkdownFrom(tree, articleIndex);
    assert(scoped == "# Delta survey\n\nThree weeks of fieldwork.\n");
    import std.algorithm.searching : canFind;
    assert(!scoped.canFind("Home"));
    assert(!scoped.canFind("Copyright"));
}

// Issue #516, through the real DOM-selection path (the actual lexbor
// parser, not a hand-built tree) -- the ticket's own reproduction,
// verbatim: bare newline/tab text nodes interleaved with inline
// `<b>`/`<i>` elements must render as space-separated words, not glued
// together, in the Markdown output too (mirrors html_main_content.d's own
// #516 real-DOM regression test).
unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;

    auto outcome = parseHtml(cast(const(ubyte)[])
        "<p>alpha\n<b>beta</b>\n<i>gamma</i> one\ntwo\tthree</p>");
    assert(outcome.isParsed);
    auto tree = outcome.tree;

    auto rendered = renderMarkdown(tree);
    assert(rendered.canFind("alpha **beta** *gamma* one two three"),
        "the ticket's own real-DOM repro must not glue words together (#516)");
    assert(!rendered.canFind("alpha**beta***gamma*"),
        "the ticket's own real-DOM repro must not glue words together (#516)");
}

unittest {
    import effects.html_tree : parseHtml;

    foreach (html; ["<p><span>1</span><span>. Not a list</span></p>",
                     "<p>1<a>. Not a list</a></p>",
                     "<p>1<a href='javascript:alert(1)'>. Not a list</a></p>"]) {
        auto outcome = parseHtml(cast(const(ubyte)[]) html);
        assert(outcome.isParsed);
        assert(renderMarkdown(outcome.tree) == "1\\. Not a list\n");
    }
}

// Issue #477 regression: before `MarkdownRenderOptions` existed, neither
// `renderMarkdown` nor `renderMarkdownFrom` took a second argument at all --
// a call passing one (as every test below does) is a compile error on base
// commit 608196a, not merely a wrong-output failure. That is this ticket's
// fail-on-base/pass-on-tip proof for genuinely new API surface: there is no
// prior behavior to regress-test against, only a capability to prove exists
// and behaves correctly.
//
// Default-param proof: omitting `options` entirely must resolve to exactly
// `MarkdownRenderOptions.init` (all three fields `true`) -- byte-identical
// to #431/#438's already-shipped unconditional formatting/links/images
// behavior, so every existing caller (`html_markdown_stage.d`,
// `html_main_content_markdown.d`, both `*_stage.d` modules) that has never
// heard of this option struct keeps seeing exactly the output it always
// has. This is what makes issue #477's "default (off) must not regress
// #411/#438" requirement true by construction here: the *default* stays
// full fidelity; a caller opts a field *out*, the reverse of trafilatura's
// own opt-*in* polarity (see `MarkdownRenderOptions`'s doc comment for why).
unittest {
    import effects.html_tree : parseHtml;

    auto outcome = parseHtml(cast(const(ubyte)[]) (
        "<p><strong>bold</strong> and <a href=\"http://example.com/x\">a link</a> " ~
        "and <img src=\"http://example.com/y.png\" alt=\"alt text\"></p>"));
    assert(outcome.isParsed);
    auto tree = outcome.tree;

    auto omitted = renderMarkdown(tree);
    auto explicitDefault = renderMarkdown(tree, MarkdownRenderOptions.init);
    MarkdownRenderOptions allTrue = MarkdownRenderOptions(true, true, true);
    auto explicitAllTrue = renderMarkdown(tree, allTrue);
    assert(omitted == explicitDefault);
    assert(omitted == explicitAllTrue);
    assert(omitted == "**bold** and [a link](<http://example.com/x>) and " ~
        "![alt text](<http://example.com/y.png>)\n");
}

// Issue #477 real fixture 1/3 -- formatting (`--formatting`). Verbatim
// excerpt (heading text plus the following paragraph, trimmed at a
// sentence boundary) from pronats.de's "Kindheit und Arbeit" page, resolved
// via `experiments/html_main_content/fetch_held_out.sh --emit-corpus-dir`
// from adbar/trafilatura's own pinned real-page eval corpus (fixture 18 of
// the 20-URL held-out selection) -- real third-party page content, test-
// only and never shipped in the release binary (see this repository's
// existing `docs/html-parser-evaluation.md`-adjacent test-fixture policy:
// real third-party content is acceptable for non-shipped test/comparator
// fixtures). The `<strong>` wraps a genuine page heading, not authored
// text, proving `formatting` against real inline markup rather than a
// synthetic bold tag.
unittest {
    import effects.html_tree : parseHtml;

    string html =
        "<h3><strong>Arbeit ist wichtig für das Selbstwertgefühl</strong></h3>" ~
        "<p>Wenn wir von „kritischer Wertschätzung“ der Arbeit der " ~
        "Kinder sprechen, achten wir auf beides: auf die problematische Form und die " ~
        "Bedingungen der Arbeit, die der körperlichen und geistigen Entwicklung " ~
        "entgegenstehen, aber eben auch auf die Möglichkeiten, die sich aus der " ~
        "Arbeitserfahrung für Kinder ergeben.</p>";
    auto outcome = parseHtml(cast(const(ubyte)[]) html);
    assert(outcome.isParsed);
    auto tree = outcome.tree;

    auto formattingOn = renderMarkdown(tree, MarkdownRenderOptions(true, true, true));
    assert(formattingOn ==
        "### **Arbeit ist wichtig für das Selbstwertgefühl**\n\n" ~
        "Wenn wir von „kritischer Wertschätzung“ der Arbeit der Kinder sprechen, " ~
        "achten wir auf beides: auf die problematische Form und die Bedingungen " ~
        "der Arbeit, die der körperlichen und geistigen Entwicklung entgegenstehen, " ~
        "aber eben auch auf die Möglichkeiten, die sich aus der Arbeitserfahrung " ~
        "für Kinder ergeben.\n",
        "formatting=true must preserve real ** emphasis around the page's own heading text");

    auto formattingOff = renderMarkdown(tree, MarkdownRenderOptions(false, true, true));
    assert(formattingOff ==
        "### Arbeit ist wichtig für das Selbstwertgefühl\n\n" ~
        "Wenn wir von „kritischer Wertschätzung“ der Arbeit der Kinder sprechen, " ~
        "achten wir auf beides: auf die problematische Form und die Bedingungen " ~
        "der Arbeit, die der körperlichen und geistigen Entwicklung entgegenstehen, " ~
        "aber eben auch auf die Möglichkeiten, die sich aus der Arbeitserfahrung " ~
        "für Kinder ergeben.\n",
        "formatting=false must drop ** but keep the same heading structure and text");
}

// Issue #477 real fixtures 2/3 and 3/3 -- links and images
// (`--links`/`--images`), combined in one fixture because the real page
// itself combines them: a genuine linked thumbnail (`<a>` wrapping `<img>`,
// pronats.de's real "gallery" widget markup) plus, deliberately alongside
// it, a real `javascript:` "Print" link from the very same page --
// proving the pre-existing unsafe-target fallback (already covered by
// `safeTarget`'s own tests) composes correctly with these new independent
// toggles rather than being bypassed by them. Same corpus/provenance and
// test-only-fixture policy as the formatting fixture above.
unittest {
    import effects.html_tree : parseHtml;

    string html =
        `<div class="image">` ~
        `<a href="/assets/Uploads/burkina-appleseller.jpg" title="Äpfelverkäuferin in Burkina Faso - (c) Philip Meade" class="gallery">` ~
        `<img src="/assets/Uploads/burkina-appleseller.jpg" alt="Äpfelverkäuferin in Burkina Faso - (c) Philip Meade" />` ~
        `</a></div>` ~
        `<p class="imageDescription">Kinder identifizieren sich auch über ihre Arbeit, so wie bei diese ` ~
        `Äpfelverkäuferin aus Burkina Faso. Die Arbeit kann ihnen Möglichkeiten zur ` ~
        `gesellschaftlichen Teilhabe eröffnen.</p>` ~
        `<div class="printButton" id="printButton"><a href="javascript:window.print()">Print</a></div>`;
    auto outcome = parseHtml(cast(const(ubyte)[]) html);
    assert(outcome.isParsed);
    auto tree = outcome.tree;

    auto allOn = renderMarkdown(tree, MarkdownRenderOptions(true, true, true));
    assert(allOn ==
        "[![Äpfelverkäuferin in Burkina Faso \\- \\(c\\) Philip Meade]" ~
        "(</assets/Uploads/burkina-appleseller.jpg>)]" ~
        "(</assets/Uploads/burkina-appleseller.jpg>)\n\n" ~
        "Kinder identifizieren sich auch über ihre Arbeit, so wie bei diese " ~
        "Äpfelverkäuferin aus Burkina Faso. Die Arbeit kann ihnen Möglichkeiten " ~
        "zur gesellschaftlichen Teilhabe eröffnen.\n\n" ~
        "Print\n",
        "links=true, images=true must render the real linked thumbnail as " ~
        "nested Markdown image-inside-link syntax");

    auto linksOff = renderMarkdown(tree, MarkdownRenderOptions(true, false, true));
    assert(linksOff ==
        "![Äpfelverkäuferin in Burkina Faso \\- \\(c\\) Philip Meade]" ~
        "(</assets/Uploads/burkina-appleseller.jpg>)\n\n" ~
        "Kinder identifizieren sich auch über ihre Arbeit, so wie bei diese " ~
        "Äpfelverkäuferin aus Burkina Faso. Die Arbeit kann ihnen Möglichkeiten " ~
        "zur gesellschaftlichen Teilhabe eröffnen.\n\n" ~
        "Print\n",
        "links=false must drop only the outer [...](...) wrapping -- the real " ~
        "image markup underneath is untouched, and the already-unsafe " ~
        "javascript: \"Print\" link (never wrapped even with links=true) is " ~
        "unaffected either way");

    auto imagesOff = renderMarkdown(tree, MarkdownRenderOptions(true, true, false));
    assert(imagesOff ==
        "[Äpfelverkäuferin in Burkina Faso \\- \\(c\\) Philip Meade]" ~
        "(</assets/Uploads/burkina-appleseller.jpg>)\n\n" ~
        "Kinder identifizieren sich auch über ihre Arbeit, so wie bei diese " ~
        "Äpfelverkäuferin aus Burkina Faso. Die Arbeit kann ihnen Möglichkeiten " ~
        "zur gesellschaftlichen Teilhabe eröffnen.\n\n" ~
        "Print\n",
        "images=false must fall back to the real alt text (the same fallback " ~
        "already used for an unsafe image target) while the outer real link " ~
        "still wraps it");

    auto allOff = renderMarkdown(tree, MarkdownRenderOptions(false, false, false));
    assert(allOff ==
        "Äpfelverkäuferin in Burkina Faso \\- \\(c\\) Philip Meade\n\n" ~
        "Kinder identifizieren sich auch über ihre Arbeit, so wie bei diese " ~
        "Äpfelverkäuferin aus Burkina Faso. Die Arbeit kann ihnen Möglichkeiten " ~
        "zur gesellschaftlichen Teilhabe eröffnen.\n\n" ~
        "Print\n",
        "all three off must reduce to plain real text with no Markdown link or " ~
        "image syntax anywhere");
}

// Issue #477: a second, independent real `links` fixture with a genuine
// absolute http(s) target (rather than the relative target above), from a
// different held-out page (archiv.krimiblog.de, fixture 01 of the same
// pinned corpus) -- proves the toggle against `safeTarget`'s other allowed
// scheme shape, not just a relative reference.
unittest {
    import effects.html_tree : parseHtml;

    auto outcome = parseHtml(cast(const(ubyte)[])
        `<p><a href="http://www.cjdmusic.com/">Christopher Dallman</a></p>`);
    assert(outcome.isParsed);
    auto tree = outcome.tree;

    auto linksOn = renderMarkdown(tree, MarkdownRenderOptions(true, true, true));
    assert(linksOn == "[Christopher Dallman](<http://www.cjdmusic.com/>)\n");

    auto linksOff = renderMarkdown(tree, MarkdownRenderOptions(true, false, true));
    assert(linksOff == "Christopher Dallman\n",
        "links=false must fall back to the real anchor's visible text only");
}

// Issue #478 regression: before `tables`/`lists`/`quotes`/`code` existed on
// `MarkdownRenderOptions`, a 4-, 5-, 6-, or 7-argument construction of it
// (as every test below uses, via named fields) was a compile error on base
// commit fa5e18e (the struct had only 3 fields) -- a compile-time failure,
// not merely a wrong-output one, exactly mirroring #477's own "new API
// surface" fail-on-base/pass-on-tip proof one struct generation up. Named-
// field construction (`MarkdownRenderOptions(tables: false, ...)`) is used
// throughout this ticket's new tests rather than positional, per this
// ticket's own explicit instruction: a 7-field all-`bool` struct makes
// positional transposition a real, silent risk that named fields rule out
// by construction.
//
// Default-param proof: omitting `options` (or passing `.init`) must still
// resolve to every field `true`, byte-identical to before these four fields
// existed -- the #411/#438 non-regression guarantee this struct's own
// doc comment describes, now covering all seven fields, not just the
// original three.
unittest {
    import effects.html_tree : parseHtml;

    auto outcome = parseHtml(cast(const(ubyte)[]) (
        `<p>Plain paragraph with <strong>bold</strong> text.</p>` ~
        `<ul><li>one</li><li>two</li></ul>` ~
        `<blockquote><p>a real quotation</p></blockquote>` ~
        `<pre><code>fn();</code></pre>` ~
        `<table><tr><th>H</th></tr><tr><td>D</td></tr></table>`));
    assert(outcome.isParsed);
    auto tree = outcome.tree;

    auto omitted = renderMarkdown(tree);
    auto explicitDefault = renderMarkdown(tree, MarkdownRenderOptions.init);
    auto explicitAllTrue = renderMarkdown(tree, MarkdownRenderOptions(
        formatting: true, links: true, images: true,
        tables: true, lists: true, quotes: true, code: true));
    assert(omitted == explicitDefault);
    assert(omitted == explicitAllTrue);
    import std.algorithm.searching : canFind;
    assert(omitted.canFind("- one"), "lists default true");
    assert(omitted.canFind("> a real quotation"), "quotes default true");
    assert(omitted.canFind("```"), "code default true");
    assert(omitted.canFind("|---|"), "tables default true");
}

// Issue #516 follow-up: a whitespace-only text node between `<ol>`/`<li>`
// boundaries (the routine "<ol>\n<li>...</li>\n<li>...</li>\n</ol>" shape a
// real HTML pretty-printer produces) must not inject a stray space into the
// list's own markdown stream -- neither before the first item's marker nor
// as leading whitespace inside an item's own content, both of which shift
// content off the marker's own column width and make a CommonMark parser
// misread the item as an indented code block instead of list content
// (confirmed on real corpus pages during this ticket's own review). This is
// the newline-formatted-list repro shape specifically, distinct from the
// synthetic hand-typed `<ul><li>one</li><li>two</li></ul>` fixture already
// covered two tests above (which has no whitespace-only sibling text nodes
// to trigger this at all).
unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind, startsWith;
    import std.string : splitLines;

    auto outcome = parseHtml(cast(const(ubyte)[])
        "<ol>\n<li>\nFirst item text here.\n</li>\n<li>\nSecond item text here.\n</li>\n</ol>");
    assert(outcome.isParsed);
    auto tree = outcome.tree;

    auto rendered = renderMarkdown(tree);
    // Every non-blank line here is a list item's own first line: it must
    // start with its numbered marker at column 0 -- never a leading space
    // before it (the "<ol>\n<li>" whitespace-only sibling text node's own
    // regression) and never a doubled space after it (the `<li>\n  text`
    // leading-whitespace-inside-the-item regression).
    size_t markerLines;
    foreach (line; rendered.splitLines()) {
        if (!line.length) continue;
        assert(!line.startsWith(" "),
            "list item line must not start with a stray leading space: \"" ~ line ~ "\"");
        if (line.startsWith("1. ") || line.startsWith("2. ")) {
            ++markerLines;
            assert(!line.startsWith("1.  ") && !line.startsWith("2.  "),
                "list marker must be followed by exactly one space, not two: \"" ~ line ~ "\"");
        }
    }
    assert(markerLines == 2, "both list items must render with their own intact numbered marker");
    // Ordinary prose periods remain literal Markdown characters.
    assert(rendered.canFind("1. First item text here"));
    assert(rendered.canFind("2. Second item text here"));
}

// Issue #478 real fixture 1/4 -- tables (trafilatura-parity `--no-tables`
// polarity). Verbatim excerpt (the real "ISOCALENDAR" template table, header
// row plus its first two real data rows, trimmed for fixture size) from
// Wikipedia's "ISO 8601" article (en.wikipedia.org/wiki/ISO_8601, CC BY-SA
// 4.0 -- real third-party content, test-only and never shipped, per this
// repository's existing test-fixture policy), resolved by fetching that
// real page directly (the 20-page adbar/trafilatura held-out corpus this
// ticket's other three fixtures draw from has exactly one real `<table>`
// across all 20 pages -- a single-cell search-form layout table, confirmed
// by inspection -- not a genuine multi-column data table, so this fixture
// draws on a different, separately fetched real page instead, per this
// issue's own explicit allowance for that when the held-out corpus lacks a
// good example of a structure type). A genuine multi-column (8-column)
// real table: `<th>` column headers (Week/Mon/.../Sun) plus real `<caption>`
// and real per-day `<td>` data, exercising the header/separator-row
// detection, the real `<caption>`, and real multi-column width together --
// not a synthetic 2x2 grid invented for this test.
unittest {
    import effects.html_tree : parseHtml;

    string html = `<article><h2>September 2026</h2>` ~
        `<p>The ISO week calendar arranges each week from Monday through ` ~
        `Sunday and numbers each week of the year, as shown in the ` ~
        `following excerpt of a September 2026 calendar table.</p>` ~
        `<table class="wikitable floatright" style="text-align:center;">` ~
        `<caption>September 2026</caption><tbody><tr>` ~
        `<th width="%" scope="column" style="font-family: monospace;">Week</th>` ~
        `<th width="%" scope="column" style="font-family: monospace;" title="Monday">Mon</th>` ~
        `<th width="%" scope="column" style="font-family: monospace;" title="Tuesday">Tue</th>` ~
        `<th width="%" scope="column" style="font-family: monospace;" title="Wednesday">Wed</th>` ~
        `<th width="%" scope="column" style="font-family: monospace;" title="Thursday">Thu</th>` ~
        `<th width="%" scope="column" style="font-family: monospace;" title="Friday">Fri</th>` ~
        `<th width="%" scope="column" style="font-family: monospace;" title="Saturday">Sat</th>` ~
        `<th width="%" scope="column" style="font-family: monospace;" title="Sunday">Sun</th></tr>` ~
        `<tr><th scope="row" title="days in calendar week number 36">` ~
        `<span style="opacity:0.7;">W36</span></th>` ~
        `<td style="opacity:0.3; " title="2026-08-31">31</td><td title="2026-09-01">01</td>` ~
        `<td title="2026-09-02">02</td><td title="2026-09-03">03</td><td title="2026-09-04">04</td>` ~
        `<td title="2026-09-05">05</td><td title="2026-09-06">06</td></tr>` ~
        `<tr><th scope="row" title="days in calendar week number 37">` ~
        `<span style="opacity:0.7;">W37</span></th>` ~
        `<td title="2026-09-07">07</td><td title="2026-09-08">08</td><td title="2026-09-09">09</td>` ~
        `<td title="2026-09-10">10</td><td title="2026-09-11">11</td><td title="2026-09-12">12</td>` ~
        `<td title="2026-09-13">13</td></tr></tbody></table>` ~
        `<p>Numbering each week from 01 through 52 or 53 lets applications ` ~
        `sort dates lexicographically without ambiguity across year ` ~
        `boundaries in most practical cases.</p></article>`;
    auto outcome = parseHtml(cast(const(ubyte)[]) html);
    assert(outcome.isParsed);
    auto tree = outcome.tree;

    auto tablesOn = renderMarkdown(tree, MarkdownRenderOptions(tables: true));
    assert(tablesOn ==
        "## September 2026\n\n" ~
        "The ISO week calendar arranges each week from Monday through Sunday " ~
        "and numbers each week of the year, as shown in the following " ~
        "excerpt of a September 2026 calendar table.\n\n" ~
        "September 2026\n\n" ~
        "| Week | Mon | Tue | Wed | Thu | Fri | Sat | Sun | \n" ~
        "|---|---|---|---|---|---|---|---|\n" ~
        "| W36 | 31 | 01 | 02 | 03 | 04 | 05 | 06 | \n" ~
        "| W37 | 07 | 08 | 09 | 10 | 11 | 12 | 13 |\n\n" ~
        "Numbering each week from 01 through 52 or 53 lets applications " ~
        "sort dates lexicographically without ambiguity across year " ~
        "boundaries in most practical cases.\n",
        "tables=true must render a real GFM-shaped pipe table, matching " ~
        "pinned trafilatura==2.2.0's own row/delimiter syntax (confirmed by " ~
        "running it), plus the real caption as its own preceding line");

    auto tablesOff = renderMarkdown(tree, MarkdownRenderOptions(tables: false));
    assert(tablesOff ==
        "## September 2026\n\n" ~
        "The ISO week calendar arranges each week from Monday through Sunday " ~
        "and numbers each week of the year, as shown in the following " ~
        "excerpt of a September 2026 calendar table.\n\n" ~
        "September 2026\n\n" ~
        "- Week | Mon | Tue | Wed | Thu | Fri | Sat | Sun\n\n" ~
        "- W36 | 31 | 01 | 02 | 03 | 04 | 05 | 06\n\n" ~
        "- W37 | 07 | 08 | 09 | 10 | 11 | 12 | 13\n\n" ~
        "Numbering each week from 01 through 52 or 53 lets applications " ~
        "sort dates lexicographically without ambiguity across year " ~
        "boundaries in most practical cases.\n",
        "tables=false must fall back to this renderer's own pre-#478 plain " ~
        "bullet-row form -- a graceful rendering degrade that still keeps " ~
        "every real cell's text, unlike pinned trafilatura==2.2.0's own " ~
        "--no-tables (confirmed by running it: it drops table content " ~
        "outright rather than degrading it -- a deliberate divergence, see " ~
        "MarkdownRenderOptions's own doc comment)");
}

// Issue #493 regression: the exact synthetic nested-table repro from the
// ticket. Before this fix, `renderTable`'s per-cell content collection
// recursed into a nested `<table>`'s own `renderTable` call using the SAME
// `Writer` that becomes the outer cell's content; that inner call wrote its
// own real `| ... |` / `|---|` pipe-table syntax as literal characters
// (bypassing `clean()`'s escaping, and `singleLine()` does not escape `|`/
// `-` either), so the outer table's second data row came out as
// `| before | Inner | |---| | innerdata | after |` -- a stray, literal
// `|---|` delimiter-row fragment bled into a data cell of a table that
// declares only 1 column via its header, genuinely malformed GFM. The fix
// (`renderNode`'s `inCell` flag) flattens a nested table reached from
// inside a cell to plain prose instead: this test asserts both the exact
// fixed output AND, defensively, that no data row contains a stray
// delimiter-row fragment or a pipe count exceeding the table's own declared
// column width -- so a future regression reintroducing the bug (even with
// different literal spacing) still fails this test, not just an exact-
// string diff.
unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind, count;
    import std.array : split;

    string html = "<table><tr><th>Outer</th></tr>" ~
        "<tr><td>before<table><tr><th>Inner</th></tr>" ~
        "<tr><td>innerdata</td></tr></table>after</td></tr></table>";
    auto outcome = parseHtml(cast(const(ubyte)[]) html);
    assert(outcome.isParsed);
    auto tree = outcome.tree;

    auto markdown = renderMarkdown(tree, MarkdownRenderOptions(tables: true));
    assert(markdown ==
        "| Outer | \n" ~
        "|---|\n" ~
        "| before Inner innerdata after |\n",
        "a nested table's real content must survive, flattened to plain " ~
        "prose inside the outer cell, with no pipe-table syntax of its own");

    // Defensive structural check, independent of the exact fixed string
    // above: no stray `|---|`-shaped delimiter-row fragment appears
    // anywhere except the outer table's own single real delimiter row, and
    // no data row has more pipe-delimited segments than the 1-column width
    // the header itself declares.
    assert(markdown.split("\n").count!(line => line.canFind("|---|")) == 1,
        "exactly one real delimiter row -- the outer table's own -- may " ~
        "contain a `|---|`-shaped run; a nested table's own delimiter row " ~
        "must never survive as a second, stray occurrence");
    foreach (line; markdown.split("\n")) {
        if (!line.length || line == "|---|") continue;
        // A well-formed 1-column data/header row looks like "| cell | ",
        // i.e. exactly 2 pipes; a corrupted row (the inner table's own
        // pipes bleeding through) would have more.
        assert(line.count('|') == 2,
            "a data row must have exactly as many pipes as the declared " ~
            "1-column width implies (2, for the leading/trailing pipes) " ~
            "-- more would mean a nested table's own pipe syntax leaked " ~
            "into this row: " ~ line);
    }
}

// Issue #493 regression, second shape: the same nested-table hazard when
// the OUTER table itself is rendered via the pre-#478 plain bullet-row
// degrade (`tables: false`) rather than real pipe-table syntax -- the
// ticket's own root-cause note that "base's pre-existing bullet-row `tr`
// handling has the same latent weakness". Before this fix, the nested
// table's real `renderTable` call (triggered because `options.tables` is a
// single flag applying to the whole render, and a NESTED table reached
// while collecting a bullet-row's cell is still real syntax on base) wrote
// its own `| ... |` / `|---|` literals into the same flattened bullet line.
unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;

    string html = "<table><tr><th>Outer</th></tr>" ~
        "<tr><td>before<table><tr><th>Inner</th></tr>" ~
        "<tr><td>innerdata</td></tr></table>after</td></tr></table>";
    auto outcome = parseHtml(cast(const(ubyte)[]) html);
    assert(outcome.isParsed);
    auto tree = outcome.tree;

    auto markdown = renderMarkdown(tree, MarkdownRenderOptions(tables: false));
    assert(markdown ==
        "- Outer\n\n" ~
        "- before Inner innerdata after\n",
        "tables=false's own plain bullet-row degrade must also flatten a " ~
        "nested table to inert prose, not bleed its real pipe syntax into " ~
        "the bullet line");
    assert(!markdown.canFind("|---|"),
        "no real pipe-table delimiter syntax may appear anywhere once " ~
        "tables=false has degraded every row to a plain bullet line");
}

// Issue #494 gap 1: `renderTable`'s header-row detection
// (`hasHeader = rows.length && rowHasHeaderCell[0]`) is scoped to whether
// the structurally-first `<tr>` specifically contains a real `<th>`, not
// "does any row anywhere contain a `<th>`". Every existing fixture's first
// row already has a real `<th>`, so a mutant that widens the guard to
// `hasHeader = rows.length > 0` (header row detected unconditionally,
// ignoring `<th>` presence entirely) passes the full suite unchanged. This
// fixture's first row is all `<td>` (no header) and its SECOND row has a
// real `<th>`, so it proves two things a `<th>`-in-row-0 fixture cannot:
// (1) no `|---|` delimiter row is emitted at all (false-positive direction),
// and (2) the later real `<th>` row still renders as an ordinary data row,
// not specially -- because header detection only ever looks at row 0.
//
// Mutation-tested per this ticket: temporarily changing the guard to
// `hasHeader = rows.length > 0` makes this test fail (a `|---|` line
// appears after row 0, which no assertion below allows); reverting to the
// shipped guard makes it pass again.
unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;

    string html = "<table><tr><td>a1</td><td>b1</td></tr>" ~
        "<tr><th>a2</th><td>b2</td></tr></table>";
    auto outcome = parseHtml(cast(const(ubyte)[]) html);
    assert(outcome.isParsed);
    auto tree = outcome.tree;

    auto markdown = renderMarkdown(tree, MarkdownRenderOptions(tables: true));
    assert(markdown ==
        "| a1 | b1 | \n" ~
        "| a2 | b2 |\n",
        "a table whose first row is all `<td>` must never emit a `|---|` " ~
        "delimiter row -- header detection looks only at row 0 -- and a " ~
        "real `<th>` appearing in a LATER row must still render as an " ~
        "ordinary data row, not trigger header treatment: " ~ markdown);
    assert(!markdown.canFind("|---|"),
        "no delimiter row may appear when the first row contains no real " ~
        "`<th>` cell, regardless of `<th>` cells appearing later");
}

// Issue #494 gap 2: `renderTable`'s doc comment states ragged rows
// (differing column counts) are padded out to the widest row's column
// count, but the #478 fixture is accidentally uniform-width throughout, so
// that claim has zero test coverage. This fixture is genuinely ragged (1,
// then 3, then 2 columns) AND deliberately makes the widest row a later
// DATA row rather than row 0, so the test also proves `maxCols` is tracked
// across every row, not assumed from the first row's width. No `<th>`
// appears anywhere, so no delimiter row complicates the padding proof.
//
// Mutation-tested per this ticket: temporarily changing the render loop's
// `foreach (col; 0 .. maxCols)` to `foreach (col; 0 .. row.length)` (each
// row renders only its own actual cells, no padding to the table's widest
// row) makes this test fail (the short rows come out narrower, with no
// trailing empty cells); reverting to the shipped `maxCols` loop makes it
// pass again.
unittest {
    import effects.html_tree : parseHtml;

    string html = "<table><tr><td>a</td></tr>" ~
        "<tr><td>b</td><td>c</td><td>d</td></tr>" ~
        "<tr><td>e</td><td>f</td></tr></table>";
    auto outcome = parseHtml(cast(const(ubyte)[]) html);
    assert(outcome.isParsed);
    auto tree = outcome.tree;

    auto markdown = renderMarkdown(tree, MarkdownRenderOptions(tables: true));
    assert(markdown ==
        "| a |  |  | \n" ~
        "| b | c | d | \n" ~
        "| e | f |  |\n",
        "every row must pad out to the WIDEST row's column count (3, from " ~
        "the second, non-first data row) -- the 1-column first row and the " ~
        "2-column third row must each gain trailing empty cells rather " ~
        "than rendering at their own narrower width: " ~ markdown);
}

// Issue #478 real fixture 2/4 -- lists (nested, ordered/unordered). Verbatim
// excerpt (the real "Durations" section's designator list, real <i> emphasis
// kept as-is) from the same Wikipedia "ISO 8601" article as the table
// fixture above (en.wikipedia.org/wiki/ISO_8601, CC BY-SA 4.0), for the same
// reason: none of the held-out corpus's 20 real pages have a genuine nested
// list inside actual article content (every `<ul>`/`<ol>` found by direct
// inspection across all 20 pages is navigation/menu/footer chrome -- e.g.
// `class="sub-menu"`, `class="menu_2depth_list"`, `id="menu-main-menu"` --
// not article prose), so this fixture draws on a different, separately
// fetched real page, per this issue's own explicit allowance for that case.
// A genuinely two-level-nested real `<ul>`: an outer list item's own prose
// text followed immediately by a nested `<ul>`, twice, each nested list
// itself holding several real `<li>` items -- not a synthetic one-level
// list invented for this test.
unittest {
    import effects.html_tree : parseHtml;

    string html = `<article><h2>Durations</h2>` ~
        `<p>Durations define the amount of intervening time in a time ` ~
        `interval and are represented by the format P[n]Y[n]M[n]DT[n]H[n]M[n]S ` ~
        `or P[n]W as shown on the aside. The capital letters are designators ` ~
        `for each of the date and time elements and are not replaced.</p>` ~
        `<ul><li><i>P</i> is the duration designator (for <i>period</i>) ` ~
        `placed at the start of the duration representation.` ~
        `<ul><li><i>Y</i> is the year designator that follows the value ` ~
        `for the number of calendar years.</li>` ~
        `<li><i>M</i> is the month designator that follows the value for ` ~
        `the number of calendar months.</li>` ~
        `<li><i>W</i> is the week designator that follows the value for ` ~
        `the number of weeks.</li>` ~
        `<li><i>D</i> is the day designator that follows the value for ` ~
        `the number of calendar days.</li></ul></li>` ~
        `<li><i>T</i> is the time designator that precedes the time ` ~
        `components of the duration representation.` ~
        `<ul><li><i>H</i> is the hour designator that follows the value ` ~
        `for the number of hours.</li>` ~
        `<li><i>M</i> is the minute designator that follows the value for ` ~
        `the number of minutes.</li>` ~
        `<li><i>S</i> is the second designator that follows the value for ` ~
        `the number of seconds.</li></ul></li></ul>` ~
        `<p>For example, "P3Y6M4DT12H30M5S" represents a duration of three ` ~
        `years, six months, four days, twelve hours, thirty minutes, and ` ~
        `five seconds.</p></article>`;
    auto outcome = parseHtml(cast(const(ubyte)[]) html);
    assert(outcome.isParsed);
    auto tree = outcome.tree;

    auto listsOn = renderMarkdown(tree, MarkdownRenderOptions(lists: true));
    assert(listsOn ==
        "## Durations\n\n" ~
        "Durations define the amount of intervening time in a time interval " ~
        "and are represented by the format P\\[n\\]Y\\[n\\]M\\[n\\]DT\\[n\\]H\\[n\\]M\\[n\\]S " ~
        "or P\\[n\\]W as shown on the aside. The capital letters are " ~
        "designators for each of the date and time elements and are not " ~
        "replaced.\n\n" ~
        "- *P* is the duration designator \\(for *period*\\) placed at the " ~
        "start of the duration representation.\n" ~
        "  \n" ~
        "  - *Y* is the year designator that follows the value for the " ~
        "number of calendar years.\n" ~
        "  - *M* is the month designator that follows the value for the " ~
        "number of calendar months.\n" ~
        "  - *W* is the week designator that follows the value for the " ~
        "number of weeks.\n" ~
        "  - *D* is the day designator that follows the value for the " ~
        "number of calendar days.\n" ~
        "- *T* is the time designator that precedes the time components " ~
        "of the duration representation.\n" ~
        "  \n" ~
        "  - *H* is the hour designator that follows the value for the " ~
        "number of hours.\n" ~
        "  - *M* is the minute designator that follows the value for the " ~
        "number of minutes.\n" ~
        "  - *S* is the second designator that follows the value for the " ~
        "number of seconds.\n\n" ~
        "For example, \"P3Y6M4DT12H30M5S\" represents a duration of three " ~
        "years, six months, four days, twelve hours, thirty minutes, and " ~
        "five seconds.\n",
        "lists=true must render the real two-level nesting as indented " ~
        "Markdown sub-bullets under their real parent item, preserving the " ~
        "real inline <i> emphasis in every item's text");

    auto listsOff = renderMarkdown(tree, MarkdownRenderOptions(lists: false));
    assert(listsOff ==
        "## Durations\n\n" ~
        "Durations define the amount of intervening time in a time interval " ~
        "and are represented by the format P\\[n\\]Y\\[n\\]M\\[n\\]DT\\[n\\]H\\[n\\]M\\[n\\]S " ~
        "or P\\[n\\]W as shown on the aside. The capital letters are " ~
        "designators for each of the date and time elements and are not " ~
        "replaced.\n\n" ~
        "*P* is the duration designator \\(for *period*\\) placed at the " ~
        "start of the duration representation.\n\n" ~
        "*Y* is the year designator that follows the value for the number " ~
        "of calendar years.\n\n" ~
        "*M* is the month designator that follows the value for the number " ~
        "of calendar months.\n\n" ~
        "*W* is the week designator that follows the value for the number " ~
        "of weeks.\n\n" ~
        "*D* is the day designator that follows the value for the number " ~
        "of calendar days.\n\n" ~
        "*T* is the time designator that precedes the time components of " ~
        "the duration representation.\n\n" ~
        "*H* is the hour designator that follows the value for the number " ~
        "of hours.\n\n" ~
        "*M* is the minute designator that follows the value for the " ~
        "number of minutes.\n\n" ~
        "*S* is the second designator that follows the value for the " ~
        "number of seconds.\n\n" ~
        "For example, \"P3Y6M4DT12H30M5S\" represents a duration of three " ~
        "years, six months, four days, twelve hours, thirty minutes, and " ~
        "five seconds.\n",
        "lists=false must flatten every (possibly nested) real item to its " ~
        "own plain paragraph with no bullet/number marker, keeping the " ~
        "real text and real inline emphasis");
}

// Issue #478 real fixture 3/4 -- quotations. Verbatim excerpt from
// archiv-related German blog fixture 08 of the pinned adbar/trafilatura
// held-out corpus (fetched via `experiments/html_main_content/
// fetch_held_out.sh --emit-corpus-dir`, same real-page provenance already
// used by #477's own fixtures) -- one of the corpus's 20 real pages
// (fixture 08) has exactly one real `<blockquote>`, a genuine quoted
// newspaper excerpt about coin-toss physics ("Im Fall des Münzwurfs...")
// embedded in the article's own real prose, not a synthetic quotation
// invented for this test.
unittest {
    import effects.html_tree : parseHtml;

    string html = `<article><h1>Warum die Münze nicht fair ist</h1>` ~
        `<p>Ein letzte Woche in der Süddeutschen erschienener Artikel ` ~
        `erklärt es so:</p>` ~
        `<blockquote><p>Im Fall des Münzwurfs kommt es zur Präzession, ` ~
        `wenn die Münze nicht genau mittig geschnippt wird. Dann eiert sie ` ~
        `in der Flugphase, und das führt dazu, dass sie etwas mehr Zeit in ` ~
        `der ursprünglichen Ausrichtung verbringt und demzufolge häufiger ` ~
        `so landet, wie sie geschnipst wurde. Das Eiern der Münze ist mit ` ~
        `bloßem Auge kaum zu sehen &#8211; was von Zauberern und ` ~
        `Trickbetrügern ausgenutzt wird, die eine Münze so schnipsen ` ~
        `können, dass sie sich überhaupt nicht um sich selbst dreht, ` ~
        `sondern nur wackelt.</p></blockquote>` ~
        `<p>Das bestätigt experimentell eine Vorhersage aus der 2007 in ` ~
        `SIAM Reviews erschienenen Arbeit &#8220;Dynamical bias in the ` ~
        `coin toss&#8221; von Persi Diaconis, Susan Holmes und Richard ` ~
        `Montgomery.</p></article>`;
    auto outcome = parseHtml(cast(const(ubyte)[]) html);
    assert(outcome.isParsed);
    auto tree = outcome.tree;

    auto quotesOn = renderMarkdown(tree, MarkdownRenderOptions(quotes: true));
    assert(quotesOn ==
        "# Warum die Münze nicht fair ist\n\n" ~
        "Ein letzte Woche in der Süddeutschen erschienener Artikel erklärt " ~
        "es so:\n\n" ~
        "> Im Fall des Münzwurfs kommt es zur Präzession, wenn die Münze " ~
        "nicht genau mittig geschnippt wird. Dann eiert sie in der " ~
        "Flugphase, und das führt dazu, dass sie etwas mehr Zeit in der " ~
        "ursprünglichen Ausrichtung verbringt und demzufolge häufiger so " ~
        "landet, wie sie geschnipst wurde. Das Eiern der Münze ist mit " ~
        "bloßem Auge kaum zu sehen – was von Zauberern und Trickbetrügern " ~
        "ausgenutzt wird, die eine Münze so schnipsen können, dass sie " ~
        "sich überhaupt nicht um sich selbst dreht, sondern nur wackelt." ~
        "\n\n" ~
        "Das bestätigt experimentell eine Vorhersage aus der 2007 in SIAM " ~
        "Reviews erschienenen Arbeit “Dynamical bias in the coin toss” von " ~
        "Persi Diaconis, Susan Holmes und Richard Montgomery.\n",
        "quotes=true must render the real blockquote with a real `> ` " ~
        "marker on every wrapped line");

    auto quotesOff = renderMarkdown(tree, MarkdownRenderOptions(quotes: false));
    assert(quotesOff ==
        "# Warum die Münze nicht fair ist\n\n" ~
        "Ein letzte Woche in der Süddeutschen erschienener Artikel erklärt " ~
        "es so:\n\n" ~
        "Im Fall des Münzwurfs kommt es zur Präzession, wenn die Münze " ~
        "nicht genau mittig geschnippt wird. Dann eiert sie in der " ~
        "Flugphase, und das führt dazu, dass sie etwas mehr Zeit in der " ~
        "ursprünglichen Ausrichtung verbringt und demzufolge häufiger so " ~
        "landet, wie sie geschnipst wurde. Das Eiern der Münze ist mit " ~
        "bloßem Auge kaum zu sehen – was von Zauberern und Trickbetrügern " ~
        "ausgenutzt wird, die eine Münze so schnipsen können, dass sie " ~
        "sich überhaupt nicht um sich selbst dreht, sondern nur wackelt." ~
        "\n\n" ~
        "Das bestätigt experimentell eine Vorhersage aus der 2007 in SIAM " ~
        "Reviews erschienenen Arbeit “Dynamical bias in the coin toss” von " ~
        "Persi Diaconis, Susan Holmes und Richard Montgomery.\n",
        "quotes=false must render the real quoted text as a plain " ~
        "paragraph with no `> ` marker, keeping the real text");
}

// Issue #478 real fixture 4/4 -- code (fenced `pre` and inline `code`).
// Verbatim excerpt from the official Python documentation's "Virtual
// Environments and Packages" tutorial (docs.python.org/3/tutorial/
// venv.html, Python Software Foundation license -- real third-party
// content, test-only and never shipped, per this repository's existing
// test-fixture policy), fetched directly (the held-out corpus has *no*
// `<pre>`/`<code>` at all across any of its 20 real pages, confirmed by
// grepping every fetched page, so this fixture necessarily draws on a
// different real page). Confirmed against pinned trafilatura==2.2.0
// (`--output-format markdown`, run directly): it renders this exact real
// `<pre>` as a bare ``` fence with **no** language hint, even though the
// genuine page markup around it (`<div class="highlight-python3">`) does
// carry language information one level up from the `<pre>` -- and,
// separately, a second synthetic probe with the more common
// `<code class="language-python">` convention also produced no hint from
// trafilatura. Two different real/realistic language-hint conventions, one
// answer both times: pinned trafilatura's Markdown code output never
// includes a language hint, so this renderer's own pre-#478 bare-fence
// (no hint) behavior is kept unchanged rather than adding hint support
// this issue's own reference tool does not itself have.
unittest {
    import effects.html_tree : parseHtml;

    string html = `<article><h2>Creating Virtual Environments</h2>` ~
        `<p>The module used to create and manage virtual environments is ` ~
        `called <code class="xref py py-mod docutils literal notranslate">venv</code>. ` ~
        `<code class="xref py py-mod docutils literal notranslate">venv</code> ` ~
        `will install the Python version from which the command was run.</p>` ~
        `<p>To create a virtual environment, decide upon a directory where ` ~
        `you want to place it, and run the venv module as a script with ` ~
        `the directory path:</p>` ~
        `<div class="highlight-python3 notranslate"><div class="highlight">` ~
        `<pre>python -m venv tutorial-env</pre></div></div>` ~
        `<p>This will create the ` ~
        `<code class="docutils literal notranslate">tutorial-env</code> ` ~
        `directory if it doesn&#8217;t exist, and also create directories ` ~
        `inside it containing a copy of the Python interpreter and various ` ~
        `supporting files.</p></article>`;
    auto outcome = parseHtml(cast(const(ubyte)[]) html);
    assert(outcome.isParsed);
    auto tree = outcome.tree;

    auto codeOn = renderMarkdown(tree, MarkdownRenderOptions(code: true));
    assert(codeOn ==
        "## Creating Virtual Environments\n\n" ~
        "The module used to create and manage virtual environments is " ~
        "called `venv`. `venv` will install the Python version from " ~
        "which the command was run.\n\n" ~
        "To create a virtual environment, decide upon a directory where " ~
        "you want to place it, and run the venv module as a script with " ~
        "the directory path:\n\n" ~
        "```\n" ~
        "python -m venv tutorial-env\n" ~
        "```\n\n" ~
        "This will create the `tutorial-env` directory if it doesn’t " ~
        "exist, and also create directories inside it containing a copy " ~
        "of the Python interpreter and various supporting files.\n",
        "code=true must render the real inline <code> mentions with real " ~
        "backticks and the real <pre> as a real bare fenced block, matching " ~
        "pinned trafilatura==2.2.0's own no-language-hint fence syntax");

    auto codeOff = renderMarkdown(tree, MarkdownRenderOptions(code: false));
    assert(codeOff ==
        "## Creating Virtual Environments\n\n" ~
        "The module used to create and manage virtual environments is " ~
        "called venv. venv will install the Python version from which " ~
        "the command was run.\n\n" ~
        "To create a virtual environment, decide upon a directory where " ~
        "you want to place it, and run the venv module as a script with " ~
        "the directory path:\n\n" ~
        "python \\-m venv tutorial\\-env\n\n" ~
        "This will create the tutorial\\-env directory if it doesn’t " ~
        "exist, and also create directories inside it containing a copy " ~
        "of the Python interpreter and various supporting files.\n",
        "code=false must render both the real inline mentions and the real " ~
        "pre block as ordinary prose text -- no backticks, no fence -- " ~
        "keeping the real text");
}

// Issue #527 item 1 regression: space- or newline-separated HTML inside an
// `<a>` used to render with the collapsed padding trapped INSIDE the
// brackets ("[ Head ](...)"), for both the space-separated shape (pre-
// existing before #516) and the newline-separated shape (a distinct real
// repro, `<a href="/x">\nHead\n</a>`, that #516's own isWhite-before-
// isControl fix newly exposed the same way, since a bare newline now
// collapses to a space like any other whitespace run instead of being
// dropped outright). Fail-before/pass-after verified by temporarily
// reverting the `a` branch to render straight into `writer` (dropping the
// scratch-buffer trim) and confirming both cases regress to bracket-
// internal padding.
unittest {
    import effects.html_tree : parseHtml;

    foreach (html; [`<p><a href="/x"> Head </a></p>`,
                     "<p><a href=\"/x\">\nHead\n</a></p>"]) {
        auto outcome = parseHtml(cast(const(ubyte)[]) html);
        assert(outcome.isParsed);
        auto md = renderMarkdown(outcome.tree);
        // The moved-out-of-brackets padding then lands exactly at the
        // enclosing <p>'s own leading/trailing edge, where the pre-existing
        // block()/trimLeading() trimming already removes it -- proving the
        // padding is gone, not merely relocated to another visible spot.
        // Before this fix the padding sat INSIDE the brackets instead
        // ("[ Head ](</x>)\n"), which neither of those trims can reach.
        assert(md == "[Head](</x>)\n",
            "padding must not remain trapped inside the brackets: " ~ md);
    }
}

// Issue #527 item 2 regression, three independent real-corpus repros, each
// pinned to its own real symptom:
//
// 1. A whitespace-only ROOT text node before the first top-level content
//    (real repro: deleuze-enacademic-com.html) leaves a stray single
//    leading space at the very start of the document that nothing else
//    ever trims.
// 2. A text node's own trailing collapsed space landing right before a
//    `<br>` (real repro: www-tofugu-com.html's address block,
//    `<p>\n5 Chome-3-23 Minatocho\n<br>\n...`) used to inflate the
//    canonical two-space hard-break marker to three spaces.
// 3. A text node's own leading collapsed space landing right after a
//    `<br>`'s hard-break marker (real repro: world-kbs-co-kr.html's
//    `<br>`-separated single paragraph, pretty-printed with a newline
//    after every `<br>`) used to leave a stray leading space on the
//    continuation line -- and, for two adjacent `<br>`s separated only by
//    formatting whitespace, a stray line of nothing but spaces between
//    them.
//
// Fail-before/pass-after verified per-case: (1) by temporarily removing the
// `writer.trimLeading()` call added to `renderMarkdown`/`renderMarkdownFrom`;
// (2) by temporarily removing the `writer.trimTrailingSpaces()` call added
// to the `br` branch; (3) by temporarily reverting `putText`'s dedup
// condition to only `bytes[$ - 1] == ' '` (dropping the `|| bytes[$ - 1] ==
// '\n'` disjunct). Each reversion reproduces exactly its own symptom below
// and no other test in this module regresses, confirming the three fixes
// are independent.
unittest {
    import effects.html_tree : parseHtml;

    // (1) leading space at document start.
    string leadingHtml =
        `<body> <a href="/menu">Menu</a>` ~ "\n" ~ `<p>Text</p></body>`;
    auto leading = parseHtml(cast(const(ubyte)[]) leadingHtml);
    assert(leading.isParsed);
    auto leadingMd = renderMarkdown(leading.tree);
    assert(leadingMd == "[Menu](</menu>)\n\nText\n",
        "a leading whitespace-only root text node must not leave a stray " ~
        "space at the very start of the document: " ~ leadingMd);

    // (2) trailing space inflates the <br> hard-break marker past two
    // spaces when the preceding text node's own trailing whitespace was
    // collapsed right up against it.
    string beforeBrHtml = `<p>Line one` ~ "\n" ~ `<br>Line two</p>`;
    auto beforeBr = parseHtml(cast(const(ubyte)[]) beforeBrHtml);
    assert(beforeBr.isParsed);
    auto beforeBrMd = renderMarkdown(beforeBr.tree);
    assert(beforeBrMd == "Line one  \nLine two\n",
        "a text node's own trailing collapsed space must not inflate the " ~
        "<br> hard-break marker past two spaces: " ~ beforeBrMd);

    // (3) leading space after a <br>'s hard-break marker, plus the
    // double-<br> "blank spaces-only line" shape.
    string afterBrHtml =
        `<p>one<br>` ~ "\n" ~ `two<br>` ~ "\n" ~ `<br>` ~ "\n" ~ `three</p>`;
    auto afterBr = parseHtml(cast(const(ubyte)[]) afterBrHtml);
    assert(afterBr.isParsed);
    auto afterBrMd = renderMarkdown(afterBr.tree);
    assert(afterBrMd == "one  \ntwo  \n  \nthree\n",
        "a text node's own leading collapsed space right after a <br> " ~
        "must not leave a stray space on the continuation line, and a " ~
        "formatting-only text node between two <br>s must not leave a " ~
        "spaces-only line: " ~ afterBrMd);
}


unittest {
    import effects.html_tree : parseHtml;
    // The HTML figure and its caption are block-level content, even when
    // their text/image children are inline and source markup has no spaces.
    auto outcome = parseHtml(cast(const(ubyte)[])
        "<div>Lead<figure><img src='/chart.png' alt='Chart'><figcaption>Figure caption</figcaption></figure>After</div>");
    assert(outcome.isParsed);
    assert(renderMarkdown(outcome.tree) ==
        "Lead\n\n![Chart](</chart.png>)\n\nFigure caption\n\nAfter\n");
    assert(renderMarkdown(outcome.tree, MarkdownRenderOptions(images: false)) ==
        "Lead\n\nChart\n\nFigure caption\n\nAfter\n");
}


unittest {
    import effects.html_tree : parseHtml;
    auto link = parseHtml(cast(const(ubyte)[])
        "<a href='/report'><figure><img src='/chart.png' alt='Chart'><figcaption><p>Figure caption</p></figcaption></figure></a>");
    assert(link.isParsed);
    assert(renderMarkdown(link.tree) == "[![Chart](</chart.png>) Figure caption](</report>)\n");
    assert(renderMarkdown(link.tree, MarkdownRenderOptions(images: false)) ==
        "[Chart Figure caption](</report>)\n");
    assert(renderMarkdown(link.tree, MarkdownRenderOptions(links: false)) ==
        "![Chart](</chart.png>)\n\nFigure caption\n");
    auto emphasis = parseHtml(cast(const(ubyte)[])
        "<strong><figure>Chart<figcaption><p>Figure caption</p></figcaption></figure></strong>");
    assert(emphasis.isParsed);
    assert(renderMarkdown(emphasis.tree) == "**Chart Figure caption**\n");
}


unittest {
    import effects.html_tree : parseHtml;
    auto parsed = parseHtml(cast(const(ubyte)[])
        "<table><tr><td>A</td><td>B</td></tr><tr><td>C</td><td>D</td></tr></table>");
    assert(parsed.isParsed);
    const legacy = "| A | B | \n| C | D |\n";
    assert(renderMarkdown(parsed.tree) == legacy);
    assert(renderMarkdown(parsed.tree, MarkdownRenderOptions(gfmHeaderlessTables: false)) == legacy);
    assert(renderMarkdown(parsed.tree, MarkdownRenderOptions(gfmHeaderlessTables: true)) ==
        "| | |\n|---|---|\n| A | B | \n| C | D |\n");
    auto withHeader = parseHtml(cast(const(ubyte)[])
        "<table><tr><th>A</th><th>B</th></tr><tr><td>C</td><td>D</td></tr></table>");
    assert(withHeader.isParsed);
    assert(renderMarkdown(withHeader.tree, MarkdownRenderOptions(gfmHeaderlessTables: true)) ==
        renderMarkdown(withHeader.tree));
    assert(renderMarkdown(parsed.tree, MarkdownRenderOptions(tables: false, gfmHeaderlessTables: true)) ==
        renderMarkdown(parsed.tree, MarkdownRenderOptions(tables: false)));
    auto ragged = parseHtml(cast(const(ubyte)[])
        "<table><caption>Data caption</caption><tr><td>A</td></tr><tr><td>B</td><td>C</td></tr></table>");
    assert(ragged.isParsed);
    assert(renderMarkdown(ragged.tree, MarkdownRenderOptions(gfmHeaderlessTables: true)) ==
        "Data caption\n\n| | |\n|---|---|\n| A |  | \n| B | C |\n");
}

unittest {
    import effects.html_tree : HtmlNode;
    import std.exception : assertThrown;
    auto body = new char[maxMarkdownBytes - 8];
    body[] = 'x';
    HtmlTree tree;
    tree.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "table", null),
        HtmlNode(HtmlNodeKind.element, 0, "tr", null),
        HtmlNode(HtmlNodeKind.element, 1, "td", null),
        HtmlNode(HtmlNodeKind.text, 2, null, body.idup),
    ];
    assert(renderMarkdown(tree).length <= maxMarkdownBytes);
    assertThrown!HtmlMarkdownOutputLimit(
        renderMarkdown(tree, MarkdownRenderOptions(gfmHeaderlessTables: true)));
}


// Span projection is opt-in. Each real source cell is rendered exactly once;
// blank continuation cells preserve its grid position, not invented data.
unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    auto spans = MarkdownRenderOptions(gfmTableSpans: true);
    auto parsed = parseHtml(cast(const(ubyte)[])(
        "<table><caption>Hours</caption><thead><tr><th rowspan='2'>Office</th>" ~
        "<th colspan='2'>Time</th></tr><tr><th>Open</th><th>Close</th></tr></thead>" ~
        "<tbody><tr><td rowspan='0'>Harbor</td><td>9</td><td>4</td></tr>" ~
        "<tr><td>8</td><td>3</td></tr></tbody><tbody><tr><td>Hill</td><td>7</td><td>2</td></tr></tbody></table>"));
    assert(parsed.isParsed);
    assert(renderMarkdown(parsed.tree, spans) ==
        "Hours\n\n| Office | Time |  | \n|---|---|---|\n" ~
        "|  | Open | Close | \n| Harbor | 9 | 4 | \n" ~
        "|  | 8 | 3 | \n| Hill | 7 | 2 |\n");
    assert(renderMarkdown(parsed.tree) ==
        "Hours\n\n| Office | Time |  | \n|---|---|---|\n" ~
        "| Open | Close |  | \n| Harbor | 9 | 4 | \n" ~
        "| 8 | 3 |  | \n| Hill | 7 | 2 |\n");
    assert(renderMarkdown(parsed.tree, MarkdownRenderOptions(tables: false, gfmTableSpans: true)) ==
           renderMarkdown(parsed.tree, MarkdownRenderOptions(tables: false)));

    auto ragged = parseHtml(cast(const(ubyte)[])
        "<table><tr><td colspan='2'>A</td><td>B</td></tr><tr><td>C</td><td>D</td><td>E</td></tr></table>");
    assert(ragged.isParsed);
    auto both = MarkdownRenderOptions(gfmHeaderlessTables: true, gfmTableSpans: true);
    assert(renderMarkdown(ragged.tree, both) ==
        "| | | |\n|---|---|---|\n| A |  | B | \n| C | D | E |\n");

    auto overlap = parseHtml(cast(const(ubyte)[])
        "<table><tr><th>A</th><th rowspan='2'>B</th></tr><tr><td colspan='2'>C</td><td>D</td></tr></table>");
    assert(overlap.isParsed);
    assert(renderMarkdown(overlap.tree, spans) == renderMarkdown(overlap.tree),
        "ambiguous overlapping span must not lose or move source cells");

    string tooWide = "<table><tr><th colspan='999999999999999999'>A</th>";
    foreach (_; 0 .. 5) tooWide ~= "<th colspan='1000'>B</th>";
    tooWide ~= "</tr></table>";
    auto wide = parseHtml(cast(const(ubyte)[])tooWide);
    assert(wide.isParsed);
    assert(renderMarkdown(wide.tree, spans) == renderMarkdown(wide.tree),
        "span expansion beyond the bounded projection falls back to legacy rows");

    auto clipped = parseHtml(cast(const(ubyte)[])(
        "<table><thead><tr><th rowspan='9999'>A</th><th>B</th></tr></thead>" ~
        "<tbody><tr><td>C</td><td>D</td></tr></tbody></table>"));
    assert(clipped.isParsed);
    assert(renderMarkdown(clipped.tree, spans) == renderMarkdown(clipped.tree));
}

// Table splitting precedes inline parsing. Every pipe in a code span or
// target needs an additional table-layer escape, without changing literal
// backslashes in code or escaping links outside of table cells.
unittest {
    import effects.html_tree : parseHtml;
    auto parsed = parseHtml(cast(const(ubyte)[])(
        "<table><tr><th>Sample</th><th>Meaning</th></tr>" ~
        "<tr><td><code>a|b</code></td><td>Union</td></tr>" ~
        "<tr><td><a href='/route?a=x|y'>Link</a></td><td>Destination</td></tr>" ~
        "<tr><td><code>path\\|value</code></td><td>Backslash</td></tr>" ~
        "<tr><td><img alt='Image' src='/graph?a=x|y'></td><td>Graph</td></tr>" ~
        "<tr><td><pre>one|two</pre></td><td>Literal</td></tr></table>"));
    assert(parsed.isParsed);
    assert(renderMarkdown(parsed.tree) ==
        "| Sample | Meaning | \n|---|---|\n" ~
        "| `a\\|b` | Union | \n" ~
        "| [Link](</route?a=x\\|y>) | Destination | \n" ~
        "| `path\\\\|value` | Backslash | \n" ~
        "| ![Image](</graph?a=x\\|y>) | Graph | \n" ~
        "| ``` one\\|two ``` | Literal |\n");
    auto outside = parseHtml(cast(const(ubyte)[])"<p><code>a|b</code> <a href='/route?a=x|y'>Link</a></p>");
    assert(outside.isParsed);
    assert(renderMarkdown(outside.tree) == "`a|b` [Link](</route?a=x|y>)\n");
    auto headerless = parseHtml(cast(const(ubyte)[])
        "<table><tr><td><code>a|b</code></td><td>Union</td></tr></table>");
    assert(headerless.isParsed);
    assert(renderMarkdown(headerless.tree) == "| `a|b` | Union |\n");
    assert(renderMarkdown(headerless.tree, MarkdownRenderOptions(tables: false)) ==
        "- `a|b` | Union\n");
    assert(renderMarkdown(headerless.tree, MarkdownRenderOptions(gfmHeaderlessTables: true)) ==
        "| | |\n|---|---|\n| `a\\|b` | Union |\n");
}

// Source line breaks inside a heading are presentational; ATX heading
// syntax must retain the complete text as one heading instead of
// demoting its continuation to a paragraph.
unittest {
    import effects.html_tree : parseHtml;
    auto parsed = parseHtml(cast(const(ubyte)[])(
        "<h1>Regional meeting<br>availability</h1><p>Overview</p>" ~
        "<h2>How to apply<br><em>before Friday</em></h2>" ~
        "<h3> Regular heading </h3><p>Final text</p>"));
    assert(parsed.isParsed);
    assert(renderMarkdown(parsed.tree) ==
        "# Regional meeting availability\n\nOverview\n\n" ~
        "## How to apply *before Friday*\n\n### Regular heading\n\nFinal text\n");
}

// HTML's transparent anchor can contain a single heading, not just inline
// phrasing. Preserve both link and heading, without moving mixed card text.
unittest {
    import effects.html_tree : parseHtml;
    auto parsed = parseHtml(cast(const(ubyte)[])(
        "<article><p>Overview</p><a href='/steps'> <h2>Step<br>one</h2> </a>" ~
        "<p>Details</p></article>"));
    assert(parsed.isParsed);
    assert(renderMarkdown(parsed.tree) ==
        "Overview\n\n## [Step one](</steps>)\n\nDetails\n");
    assert(renderMarkdown(parsed.tree, MarkdownRenderOptions(links: false)) ==
        "Overview\n\n## Step one\n\nDetails\n");

    auto mixed = parseHtml(cast(const(ubyte)[])
        "<a href='/card'><h2>Card title</h2><p>Card description</p></a>");
    assert(mixed.isParsed);
    import std.algorithm.searching : canFind;
    auto value = renderMarkdown(mixed.tree);
    assert(value.canFind("Card title") && value.canFind("Card description"));
    assert(!value.canFind("## [Card title](</card>)"));
}

// Persian words and emoji may carry explicit source joining controls. The
// opt-in keeps only those controls, never bidi formatting or unsafe targets.
unittest {
    import effects.html_tree : parseHtml;
    enum word = "می\u200cرود";
    enum emoji = "\U0001f469\u200d\U0001f4bb";
    auto options = MarkdownRenderOptions(preserveJoinControls: true);
    auto html = "<p>" ~ word ~ " " ~ emoji ~ "\u202e Text\u2067\u200b</p>" ~
        "<p><code>" ~ word ~ "\u202e</code> <img src='/ok.png' alt='" ~ word ~ "'></p>" ~
        "<p><a href='/bad\u200cpath'>Unsafe</a><img src='/bad\u200dpath' alt='Alt'></p>";
    auto parsed = parseHtml(cast(const(ubyte)[])html);
    assert(parsed.isParsed);
    assert(renderMarkdown(parsed.tree, options) ==
        word ~ " " ~ emoji ~ " Text\n\n`" ~ word ~ "` ![" ~ word ~ "](</ok.png>)\n\nUnsafeAlt\n");
    auto legacy = renderMarkdown(parsed.tree);
    assert(legacy == "میرود \U0001f469\U0001f4bb Text\n\n`میرود` ![میرود](</ok.png>)\n\nUnsafeAlt\n");
    assert(renderMarkdown(parsed.tree, MarkdownRenderOptions(preserveJoinControls: false)) == legacy);
}

// Definition-list syntax is unavailable in CommonMark/GFM; preserve each
// actual term and definition boundary as an ordered paragraph with no
// invented headings or labels.
unittest {
    import effects.html_tree : parseHtml;
    auto parsed = parseHtml(cast(const(ubyte)[])(
        "<p>Introduction</p><dl><dt>Applicant</dt><dd>The resident.</dd>" ~
        "<dt>Supporting document</dt><dd>Verification material.</dd></dl><p>End</p>"));
    assert(parsed.isParsed);
    assert(renderMarkdown(parsed.tree) ==
        "Introduction\n\nApplicant\n\nThe resident.\n\nSupporting document\n\nVerification material.\n\nEnd\n");
    assert(renderMarkdown(parsed.tree, MarkdownRenderOptions(lists: false)) == renderMarkdown(parsed.tree));
}
