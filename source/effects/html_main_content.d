/// Deterministic main-content-vs-boilerplate selection over the selected HTML tree.
module effects.html_main_content;

import effects.html_tree : HtmlAttribute, HtmlNode, HtmlNodeKind, HtmlTree;
import std.json : JSONOptions, JSONType, JSONValue, parseJSON;
import std.uni : isControl, isFormat, isWhite;
import std.utf : UseReplacementDchar, decode, encode;

enum size_t maxMainContentCandidates = 16;
enum size_t maxMainContentTextBytes = 4 * 1024 * 1024;

// Threshold below which a top-scoring subtree is an explicit abstention
// rather than a best-effort guess.
private enum size_t minSelectableTextBytes = 200;
private enum double minSelectableScore = 150.0;

// A direct <p> child needs at least this much of its own cumulative text to
// count toward its parent's paragraph-sibling clustering signal.
private enum size_t minParagraphTextBytes = 40;
private enum size_t maxParagraphClusterBonusCount = 12;
private enum double paragraphClusterUnit = 40.0;

private enum double positiveTagWeight = 300.0;
private enum double negativeTagWeight = 300.0;
private enum double keywordWeightUnit = 150.0;

// Issue #411 (www-homify-de.html): real content can live entirely inside a
// `<script type="application/ld+json">` schema.org block (JSON, not DOM
// text/element structure) rather than anywhere the candidate-scoring pass
// above can see it -- a React SSR page can render a component's real body
// only as JSON props/JSON-LD, with the *visible* DOM containing nothing but
// chrome (nav, an app-install banner, locale pickers). Real trafilatura
// 2.2.0 recovers exactly this page's content the same way (its own
// `baseline.py` walks the identical `<script type="application/ld+json">`
// schema.org `articleBody`/`step`/etc. properties as a fallback strategy
// when its own DOM-based extraction doesn't win) -- confirmed by running it
// directly against this repo's own copy of the page, not assumed. This is
// therefore a different content *source*, not a scoring-weight/threshold
// miscalibration in the candidate pass above, which is why it is a
// dedicated fallback path invoked only once that pass has already
// abstained, rather than a change to any candidate's score.
private enum string structuredDataScriptType = "application/ld+json";
// Aggregate ld+json bytes scanned per document, mirroring
// `topical_tags_extract_stage.d`'s own already-accepted bound for the
// identical "scan every ld+json script on the page" operation (this module
// may not import that one directly -- see `scripts/check_modules.d`'s
// effects-layer rule -- so the bound is restated here, not shared).
private enum size_t maxStructuredDataAggregateBytes = 128 * 1024;
private enum int maxStructuredDataParseDepth = 32;

// schema.org properties that carry real page body text, restricted to the
// same fixed set a real, independently-shipped tool (trafilatura 2.2.0's
// `baseline.py`) already validates against real pages: `articleBody`/
// `reviewBody` are direct content properties; `step`/`recipeInstructions`
// share the exact same shape (a string, or a list of strings/objects each
// carrying `text`, optionally one level down inside `itemListElement` --
// the schema.org HowTo shape www-homify-de.html itself uses); FAQPage's
// `acceptedAnswer.text` is handled separately below. Deliberately not
// gated on the JSON-LD block's own `@type`: a property literally named
// `articleBody`/`step`/`acceptedAnswer` inside a `application/ld+json`
// block is schema.org markup by construction, so checking the property
// name directly is simpler than -- and just as safe as -- an `@type`
// pre-filter.
private immutable string[] structuredDataTextKeys = ["articleBody", "reviewBody"];
private immutable string[] structuredDataStepKeys = ["step", "recipeInstructions"];

private struct NamedCharacterReference { string name; dchar value; }

// Deliberately narrow, evidence-grounded HTML character-reference decoder,
// local to this module: `effects.html_main_content` may not import
// `filters.entities` (`scripts/check_modules.d`'s effects-layer rule), and
// copying its full WHATWG-entities table here would be a large,
// unjustified duplication for one fallback path. Handles the numeric form
// (`&#NNN;`/`&#xHH;`) plus a small fixed set of named references: the one
// verified present in this repo's own corpus (grep-confirmed: only
// `&nbsp;` appears anywhere in www-homify-de.html's real ld+json text) and
// the handful (`amp`/`lt`/`gt`/`quot`/`apos`) any HTML-escaped snippet is
// overwhelmingly likely to carry. An unrecognized named reference is left
// as literal text rather than guessed at.
private immutable NamedCharacterReference[] structuredDataNamedReferences = [
    NamedCharacterReference("amp;", '&'),
    NamedCharacterReference("lt;", '<'),
    NamedCharacterReference("gt;", '>'),
    NamedCharacterReference("quot;", '"'),
    NamedCharacterReference("apos;", '\''),
    NamedCharacterReference("nbsp;", ' '),
];

/// Fixed content-vs-boilerplate tag-name table. `check.d` pins these exact
/// lists so an accidental edit is caught as a golden drift.
immutable string[] positiveContentTags = ["article", "main", "section", "p"];
immutable string[] negativeContentTags = ["nav", "aside", "footer", "header",
    "form", "button", "figure"];

/// Fixed class/id keyword table, matched as an ASCII case-insensitive
/// substring of the node's `class` or `id` attribute value.
immutable string[] positiveKeywords = ["content", "article", "main", "post",
    "body", "entry"];
immutable string[] negativeKeywords = ["nav", "sidebar", "footer", "header",
    "comment", "menu", "ad", "advert", "promo", "share", "social", "related",
    "widget", "breadcrumb", "registration-banner"];

// Issue #475: comment-section identification, distinct from the
// content-vs-boilerplate tables above. `"comment"` already discounts a
// matching node's own score/text via `negativeKeywords` above (so a comment
// section was already excluded from ever winning or leaking into main
// content before this ticket), but that only ever gave it a *penalty*, not
// an *identity* -- discarded exactly like an ad or a share widget, with no
// way to tell "this page has comments and here they are" from "this page
// has boilerplate we dropped". This table instead marks the *root* of a
// comment-section subtree for separate extraction (`collectComments`).
//
// Grounded in a real survey of this repo's own 20-page held-out corpus
// (`examples/pipeline-benchmark/corpus/`, the same corpus #411's own 20/20
// check uses), not guessed:
//   - `archiv-krimiblog-de.html`: `<div id="comments">` wrapping
//     `<div class="commentEntry"><div class="commentContent" id="comment-2310">`.
//   - `kleinegruenemonster-wordpress-com.html`: `<div id="comments">`
//     wrapping `<div id="comment-75">`, plus `<div id="respond"
//     class="comment-respond">` for the (empty, no real reply text) reply
//     form -- a real "no false positive on empty comment UI" case.
//   - `scienceblogs-de.html`: `<div id="comments">` wrapping 140 real
//     `<div id="comment-NNNNNN" class="comment ... thread-... depth-1
//     reply">` entries -- the single largest real comment thread in this
//     corpus.
//   - `france-attac-org.html`: `<div class="comments">` containing only two
//     bare `<a id="comments">`/`<a id="forum">` fragment-link anchors, no
//     comment text at all -- a real "structurally comment-shaped but empty"
//     page, distinct from a genuinely comment-free one.
// `"comment"` alone covers every real pattern observed above (it is a
// substring of "comments", "commentEntry", "commentContent", "comment-75",
// "comment-respond", "comment-NNNNNN", etc.). `"disqus"` is not present
// anywhere in this corpus -- it is added because the issue's own acceptance
// criteria explicitly name Disqus embeds (`<div id="disqus_thread">` is
// Disqus's own standard, widely documented embed-container id) as a pattern
// to detect, and because it is one of the most common third-party comment
// widgets on the web generally; this one entry is issue-instructed, not
// corpus-observed, and is disclosed as such rather than silently presented
// as corpus-grounded like the rest of this table.
immutable string[] commentSectionKeywords = ["comment", "disqus"];

// Trafilatura's own comment-detection XPath rules (`htmlprocessing.py`) are
// likewise restricted to `div`/`section`/`list`-shaped containers, not every
// tag -- matching that restriction here (rather than matching any element
// with a "comment"-ish class/id) is what keeps `<i class="fa fa-comments">`
// (a comment-*count* icon glyph, real corpus page `www-tofugu-com.html`) and
// `<a id="comments">` (a bare fragment-link anchor with no body,
// `france-attac-org.html` above) from being misidentified as comment
// *sections*: neither `i` nor `a` is a block container a real discussion
// thread would be built from.
private immutable string[] commentSectionRootTags = ["div", "section", "aside", "ol", "ul"];

// Issue #479: a configurable precision/recall extraction mode, analogous to
// trafilatura's own `--precision`/`--recall` CLI flags ("less noise, more
// precision" vs "more text, more recall"). Named `standard`/`precision`/
// `recall` -- matching trafilatura's own naming rather than inventing new
// terms, since the whole point is a like-for-like tuning knob a caller
// already familiar with trafilatura's own flags will recognize. `standard`
// is the pre-existing, still-default behavior: every constant/code path it
// exercises is byte-for-byte identical to this module's behavior before this
// ticket (issue #479's own explicit non-regression requirement -- #411's
// 20/20 corpus result must be unaffected at the default mode). `precision`
// and `recall` are each a REAL, coordinated, two-axis preset -- not a single
// raw exposed float with no guidance -- documented in `selectionThresholdsFor`
// and `excludedFromText`'s own doc comments below:
//   1. The final selection floor (`minSelectableTextBytes`/`minSelectableScore`)
//      is scaled: `precision` raises it (abstain rather than guess on a
//      borderline top candidate); `recall` lowers it (accept a weaker
//      top-candidate signal rather than abstain).
//   2. The boilerplate-exclusion "sandwich rule" issue #27 added during text
//      collection (`excludedFromText`) is tightened for `precision` (either
//      neighbor being negative-keyword-classed is enough to exclude a
//      keyword-neutral node, not both) and disabled for `recall` (a
//      keyword-neutral node is never excluded by adjacency alone, only an
//      outright negative keyword match on the node itself still excludes
//      it) -- more text kept inside the winning subtree, some of it noisier.
// See `docs/html-main-content.md`'s own "Configurable precision/recall
// extraction mode" section for the real corpus pages this was verified
// against and the real pinned trafilatura==2.2.0 comparison.
enum ExtractionMode {
    standard,
    precision,
    recall,
}

// Issue #479's own real evidence (`docs/html-main-content.md`): raising the
// floor by 1.5x is what flips `france-attac-org.html`'s real selected lede
// (score 510, text 210 bytes -- just 10 bytes over the *standard* 200-byte
// floor) into an explicit `precision`-mode abstention (300-byte floor), while
// lowering it by 0.5x never turns an already-passing real candidate on this
// corpus into a failure (loosening a floor can only ever let more
// candidates through, never fewer) -- `recall`'s own multiplier is chosen to
// be a real, symmetric "half as strict" counterpart to `precision`'s "1.5x
// stricter", not independently tuned.
private enum double precisionThresholdMultiplier = 1.5;
private enum double recallThresholdMultiplier = 0.5;

private struct SelectionThresholds { size_t minTextBytes; double minScore; }

// The first of `ExtractionMode`'s two coordinated preset axes: scales both
// halves of the existing "explicit abstention over best-effort guess" floor
// (see `extractMainContent`'s own doc comment) by a fixed, named multiplier.
// `standard` returns the exact pre-existing constants unchanged -- the
// non-regression requirement this ticket's default mode must meet.
private SelectionThresholds selectionThresholdsFor(ExtractionMode mode) pure nothrow @nogc {
    final switch (mode) {
    case ExtractionMode.standard:
        return SelectionThresholds(minSelectableTextBytes, minSelectableScore);
    case ExtractionMode.precision:
        return SelectionThresholds(
            cast(size_t) (minSelectableTextBytes * precisionThresholdMultiplier),
            minSelectableScore * precisionThresholdMultiplier);
    case ExtractionMode.recall:
        return SelectionThresholds(
            cast(size_t) (minSelectableTextBytes * recallThresholdMultiplier),
            minSelectableScore * recallThresholdMultiplier);
    }
}

enum MainContentStatus {
    selected,
    // Issue #411: the DOM candidate-scoring pass below abstained (any of the
    // three reasons below), but a `<script type="application/ld+json">`
    // schema.org block on the same page carried enough real content-bearing
    // text (`articleBody`/`reviewBody`/HowTo `step`/FAQ `acceptedAnswer`) to
    // clear the same `minSelectableTextBytes` floor an ordinary DOM
    // candidate must clear. `.node` stays `size_t.max` and `.score` stays
    // `0.0`: this text has no corresponding tree node/score, it was
    // synthesized from JSON, not selected from a subtree. See
    // `structuredDataFallbackText`'s doc comment for the real page
    // (www-homify-de.html) and real external-tool (trafilatura 2.2.0)
    // evidence this generalizes from, not just a single-page special case.
    selectedStructuredData,
    abstainedNoCandidate,
    abstainedBelowThreshold,
    abstainedTie,
}

/// One scored subtree root, bounded and text-free for safe audit/reporting
/// (nav/ad/footer-failure inspection never needs to echo raw page text).
struct MainContentCandidate {
    size_t node;
    double score;
    size_t textLength;
    string tag;
}

/// `MetadataField`-style typed decision: a status, the winning node/score
/// when selected, and a bounded top-N candidate list for audit.
struct MainContentResult {
    MainContentStatus status;
    size_t node = size_t.max;
    double score = 0.0;
    string text;
    bool candidatesOverflow;
    MainContentCandidate[] candidates;

    // Issue #475: comment-section identification, distinct from `.text`.
    // `commentsExtracted` is the identity signal the issue's own summary
    // asks for ("no separate identity" today) -- it is `true` whenever at
    // least one comment-section root was found, even when the recovered
    // text is empty (a real corpus page, `france-attac-org.html`, has a
    // `<div class="comments">` wrapping only bare fragment-link anchors with
    // no text at all: structurally comment-shaped, but nothing to read --
    // `commentsExtracted` is `true` and `.comments` is empty, which is a
    // different, more honest fact than a page that has no comment markup at
    // all, where `commentsExtracted` stays `false`). Always `false` and
    // `.comments` always empty when `extractMainContent` is called with
    // `includeComments = false`: comments are not merely filtered from the
    // output in that mode, they are never scanned for at all, mirroring
    // trafilatura's own `--no-comments` (comments suppressed, not computed
    // and discarded). Independent of `.status`/`.text`/`.node`: comment
    // sections are scanned across the whole document regardless of whether
    // the ordinary DOM candidate pass selects, abstains, or is rescued by
    // the structured-data fallback -- a real page can have a comment
    // section next to an article the candidate pass fails to find, or vice
    // versa.
    bool commentsExtracted;
    string comments;
}

class HtmlMainContentOutputLimit : Exception {
    this() pure { super("main content output exceeds 4 MiB"); }
}

private bool hiddenTag(string name) pure nothrow @nogc {
    return name == "script" || name == "style" || name == "template" || name == "head";
}

// Same block-tag idiom html_markdown.d's renderNode already established
// (`heading || name == "p" || name == "div" || name == "li" || name ==
// "table"`), extended with `blockquote` per issue #335's own examples --
// html_markdown.d treats blockquote as block-level too (it calls
// `writer.block()` around its own dedicated quoting branch), it's just
// handled in a separate code path there because of its "> " line-prefix
// formatting, which has no bearing on this boundary-detection use.
//
// Issue #517: widened with `ul`/`ol`/`pre` (html_markdown.d's renderNode
// already opens a block around each of those) and with the HTML5
// sectioning/landmark containers in `sectioningBlockTag` below. Without
// them, text on either side of a `<section>`/`<nav>`/`<ul>` boundary was
// glued into one run ("...foo.Home About").
private bool blockTag(string name) pure nothrow @nogc {
    bool heading = name.length == 2 && name[0] == 'h' &&
        name[1] >= '1' && name[1] <= '6';
    return heading || name == "p" || name == "div" || name == "li" ||
        name == "table" || name == "blockquote" || name == "ul" ||
        name == "ol" || name == "pre" || sectioningBlockTag(name);
}

/// Issue #517: the HTML5 sectioning/landmark containers. They are block
/// boundaries for `.text` (`blockTag`), but html_markdown.d's renderNode
/// gives them no block separation of its own and otherwise treats them
/// exactly like `div` (it never names any of them). So
/// `effects.html_main_content_markdown` renames them to `div` in its own
/// copy of the selected subtree before rendering, which gives the Markdown
/// path the same boundaries as the text path.
bool sectioningBlockTag(string name) pure nothrow @nogc {
    return name == "article" || name == "aside" || name == "footer" ||
        name == "header" || name == "main" || name == "nav" || name == "section";
}

private string attributeValue(const ref HtmlNode node, string name) pure {
    foreach (ref const attr; node.attributes) if (attr.name == name) return attr.value;
    return null;
}

private bool asciiFoldEq(char a, char b) pure nothrow @nogc {
    ubyte fa = cast(ubyte) a;
    if (fa >= 'A' && fa <= 'Z') fa += 'a' - 'A';
    ubyte fb = cast(ubyte) b;
    if (fb >= 'A' && fb <= 'Z') fb += 'a' - 'A';
    return fa == fb;
}

private bool containsCaseInsensitive(string haystack, string needle) pure nothrow @nogc {
    if (needle.length == 0) return true;
    if (needle.length > haystack.length) return false;
    outer: for (size_t i; i + needle.length <= haystack.length; ++i) {
        foreach (j, nc; needle) if (!asciiFoldEq(haystack[i + j], nc)) continue outer;
        return true;
    }
    return false;
}

private bool isAsciiAlnum(char c) pure nothrow @nogc {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9');
}

// Issue #538: `keywordScoreFor`'s own case-insensitive match, but
// word-boundary-aware rather than an unanchored substring match. A candidate
// occurrence at `haystack[i .. i + needle.length]` only counts when it is
// not immediately preceded or followed by another ASCII alphanumeric
// character (or is at the string's own edge there) -- the usual class/id
// tokenization idea (split on non-alphanumeric delimiters, compare whole
// tokens), restated as a boundary check on each candidate match instead of
// pre-splitting the haystack, so a multi-token keyword like
// "registration-banner" (itself containing a `-` delimiter) still matches as
// one unit without needing sequence-of-tokens matching. Fixes the real
// false positive this ticket reports: `class="wp-block-heading"` contains
// "ad" as a substring of "heading" ("he-AD-ing"), but "ad" there is
// preceded by an alphanumeric 'e', so it is correctly rejected, while
// `class="ad-banner"` (preceded by nothing, followed by the non-alphanumeric
// '-') still matches. Same real-corpus false positives independently
// checked against the pinned benchmark page `utopia-de.html`: "headline",
// "loaded", "shadow", "download", "gradient" each contain "ad" only with an
// alphanumeric neighbor and must not be excluded either.
private void markKeywordWords(size_t N)(string haystack, immutable string[] keywords,
        ref bool[N] matched) pure nothrow @nogc {
    assert(keywords.length == N);
    foreach (i, first; haystack) {
        if (i > 0 && isAsciiAlnum(haystack[i - 1])) continue;
        foreach (keywordIndex, needle; keywords) {
            if (matched[keywordIndex] || needle.length == 0 ||
                    i + needle.length > haystack.length ||
                    !asciiFoldEq(first, needle[0])) continue;
            bool equal = true;
            foreach (j; 1 .. needle.length) if (!asciiFoldEq(haystack[i + j], needle[j])) {
                equal = false;
                break;
            }
            if (!equal) continue;
            const followedByAlnum = i + needle.length < haystack.length &&
                isAsciiAlnum(haystack[i + needle.length]);
            if (!followedByAlnum) matched[keywordIndex] = true;
        }
    }
}

// Issue #549: #538's word-boundary requirement above (correctly) also
// rejects a legitimate compound class/id that concatenates a positive
// keyword with no delimiter at all, e.g. `class="maintext"` no longer
// credits `main` -- "main" is followed directly by the alphanumeric 't', so
// the word-boundary matcher rejects it as a mid-word occurrence exactly like it
// rejects "ad" inside "heading". Real corpus regression: the pinned
// benchmark page `examples/pipeline-benchmark/corpus/www-spdfraktion-de.html`
// has `<div class="maintext">` wrapping the real article body (including its
// lede sentence); after #538 that div's score drops by 150 and a nested
// `<p>` missing the lede wins the candidate selection instead.
//
// Fix, scoped to positive keywords only (never applied to `negativeKeywords`
// -- reopening the unanchored-substring false positive #538 fixed for
// something like "ad" inside "heading" is exactly what this must not do),
// and deliberately narrow, matching this ticket's own suggested shape: credit
// a keyword only when the class/id *value as a whole* is a single unbroken
// alphanumeric word (no space/hyphen/other delimiter anywhere in it) that
// starts with the keyword, and only when the remainder of that word does not
// itself look like a negative-keyword-classed container.
//
// Both restrictions are load-bearing, not simplifications:
//
// - "whole value, not just a token within it" rules out a case this
//   module's own existing #538 unit test already pins as negative:
//   `class="related-posts"` (real corpus keyword pairing) contains the
//   token "posts", a longer word starting with positive keyword "post" with
//   only a harmless-looking "s" suffix -- naively crediting any matching
//   token, not just a value that is a single word outright, flips this
//   real negative-keyword class's net score from -150 to 0 and breaks that
//   pinned assertion (found by re-running the full suite after an earlier,
//   broader version of this fix -- not a theoretical concern).
// - the negative-keyword suffix guard rules out compounds this repo's own
//   pinned corpus actually contains -- `mainMenu`, `mainNavBox`
//   (`examples/pipeline-benchmark/corpus/`) -- where the camelCase suffix
//   ("Menu", "NavBox") is itself chrome that the word-boundary matcher already
//   excludes as its own separate token, but can't reach here because #538's
//   boundary check also hides "menu"/"nav" as substrings mid-compound the
//   same way it hides "ad" in "heading". Checking the suffix against
//   `negativeKeywords` reuses that exact list rather than inventing a
//   second one, and correctly separates the real cases: `maintext`/
//   `mainheading` (suffix "text"/"heading", not negative-keyword prefixed
//   -- credited) from `mainMenu`/`mainNavBox`/`articleFooter`/
//   `articleHeader` (suffix starts with "menu"/"nav"/"footer"/"header" --
//   withheld).
private bool isSingleAlnumWord(string s) pure nothrow @nogc {
    if (s.length == 0) return false;
    foreach (c; s) if (!isAsciiAlnum(c)) return false;
    return true;
}

private bool suffixStartsWithNegativeKeyword(string suffix) pure nothrow @nogc {
    outer: foreach (kw; negativeKeywords) {
        if (kw.length == 0 || kw.length > suffix.length) continue;
        foreach (j, nc; kw) if (!asciiFoldEq(suffix[j], nc)) continue outer;
        return true;
    }
    return false;
}

private bool containsKeywordPrefixOfLongerWord(string haystack, string needle) pure nothrow @nogc {
    if (needle.length == 0 || needle.length >= haystack.length) return false;
    if (!isSingleAlnumWord(haystack)) return false;
    foreach (j, nc; needle) if (!asciiFoldEq(haystack[j], nc)) return false;
    return !suffixStartsWithNegativeKeyword(haystack[needle.length .. $]);
}

// A text node's raw bytes only count as real "own text" if at least one
// decoded character is non-whitespace; pretty-printed indentation/newlines
// between element siblings (e.g. a <select>'s many <option> children) are
// otherwise indistinguishable from prose by byte length alone. Uses the
// same replacement-on-invalid-UTF-8 decoding as `CollapsingWriter.feed` so
// malformed text can never throw here.
private bool isWhitespaceOnly(string text) pure {
    size_t at;
    while (at < text.length) {
        dchar ch = decode!(UseReplacementDchar.yes)(text, at);
        if (!isWhite(ch)) return false;
    }
    return true;
}

private double tagWeightFor(string name) pure nothrow @nogc {
    foreach (tag; positiveContentTags) if (tag == name) return positiveTagWeight;
    foreach (tag; negativeContentTags) if (tag == name) return -negativeTagWeight;
    return 0.0;
}

private double keywordScoreFor(const ref HtmlNode node, bool discussionScope = false) pure {
    auto classValue = attributeValue(node, "class");
    auto idValue = attributeValue(node, "id");
    // Most elements carry neither attribute. Avoid walking both fixed keyword
    // tables for those nodes; the observable score is unconditionally zero.
    if (classValue.length == 0 && idValue.length == 0) return 0.0;
    enum positiveKeywordCount = 6;
    enum negativeKeywordCount = 15;
    static assert(positiveKeywords.length == positiveKeywordCount);
    static assert(negativeKeywords.length == negativeKeywordCount);

    bool[positiveKeywordCount] positiveMatched;
    bool[negativeKeywordCount] negativeMatched;
    markKeywordWords(classValue, positiveKeywords, positiveMatched);
    markKeywordWords(idValue, positiveKeywords, positiveMatched);
    markKeywordWords(classValue, negativeKeywords, negativeMatched);
    markKeywordWords(idValue, negativeKeywords, negativeMatched);

    double total = 0.0;
    foreach (keywordIndex, kw; positiveKeywords) {
        if (!positiveMatched[keywordIndex] &&
                (containsKeywordPrefixOfLongerWord(classValue, kw) ||
                 containsKeywordPrefixOfLongerWord(idValue, kw)))
            positiveMatched[keywordIndex] = true;
        if (positiveMatched[keywordIndex]) total += keywordWeightUnit;
    }
    foreach (keywordIndex; 0 .. negativeKeywordCount)
        if (negativeMatched[keywordIndex] &&
                !(discussionScope && negativeKeywords[keywordIndex] == "comment"))
            total -= keywordWeightUnit;
    return total;
}

// Conservative recovery must not let positive class tokens cancel
// independent chrome evidence. Reuse the existing word-boundary matcher,
// not a looser substring heuristic.
private bool nodeHasNegativeKeyword(const ref HtmlNode node) pure {
    bool[15] matched;
    static assert(negativeKeywords.length == matched.length);
    markKeywordWords(attributeValue(node, "class"), negativeKeywords, matched);
    markKeywordWords(attributeValue(node, "id"), negativeKeywords, matched);
    foreach (hit; matched) if (hit) return true;
    return false;
}

private bool hasNegativeKeywordContext(const ref HtmlTree tree, size_t index) pure {
    for (size_t i = index; i != size_t.max; i = tree.nodes[i].parentIndex)
        if (nodeHasNegativeKeyword(tree.nodes[i])) return true;
    return false;
}

// Issue #27 Case 1 (france.attac.org): a boilerplate <p> (a mailing-list
// signup form's own legal/explanatory text, class="explication", no keyword
// match either way) nested inside a <form> was outscoring the real, much
// shorter article lede purely on its own direct-text length plus the flat
// positive tag bonus every <p> gets. A negative-tag container (`nav`/
// `aside`/`footer`/`header`/`form`/`button`/`figure`) already scores itself
// down, but that penalty never reached a descendant candidate scored on its
// own terms -- language-independent (no keyword table involved at all), so
// it also generalizes to the French-language page that motivated it, unlike
// a keyword-table entry would. Walks from `index`'s parent to the tree
// root; safe from infinite loops because `parentIndex` is always strictly
// less than a node's own index (the same invariant `endOf`'s ancestor walk
// above already relies on).
private bool hasNegativeTagAncestor(const ref HtmlTree tree, size_t index) pure nothrow @nogc {
    size_t parent = tree.nodes[index].parentIndex;
    while (parent != size_t.max) {
        if (tagWeightFor(tree.nodes[parent].name) < 0.0) return true;
        parent = tree.nodes[parent].parentIndex;
    }
    return false;
}

private int hexDigitValue(char c) pure nothrow @nogc {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

private int decDigitValue(char c) pure nothrow @nogc {
    return (c >= '0' && c <= '9') ? c - '0' : -1;
}

// See `structuredDataNamedReferences`'s doc comment for the deliberately
// narrow scope. Byte-wise scan for `&`/digits/`;`: safe against multi-byte
// UTF-8 the same way `topical_tags_extract_stage.d`'s own byte-wise
// `splitKeywordList` already documents -- continuation bytes are always
// >= 0x80, so none of these ASCII delimiters can ever match one.
private string decodeStructuredDataEntities(string text) pure {
    char[] result;
    bool copied;
    size_t i;
    while (i < text.length) {
        if (text[i] != '&') {
            if (copied) result ~= text[i];
            ++i;
            continue;
        }
        size_t cursor = i + 1;
        dchar codepoint;
        bool matched;
        if (cursor < text.length && text[cursor] == '#') {
            size_t digitsStart = cursor + 1;
            bool hex;
            if (digitsStart < text.length && (text[digitsStart] == 'x' || text[digitsStart] == 'X')) {
                hex = true;
                ++digitsStart;
            }
            size_t d = digitsStart;
            ulong value;
            while (d < text.length) {
                int dv = hex ? hexDigitValue(text[d]) : decDigitValue(text[d]);
                if (dv < 0) break;
                if (value <= 0x10FFFF) value = value * (hex ? 16 : 10) + dv;
                ++d;
            }
            if (d > digitsStart) {
                cursor = d;
                if (cursor < text.length && text[cursor] == ';') ++cursor;
                if (value > 0 && value <= 0x10FFFF && !(value >= 0xD800 && value <= 0xDFFF)) {
                    codepoint = cast(dchar) value;
                    matched = true;
                }
            }
        } else {
            foreach (reference; structuredDataNamedReferences) {
                if (cursor + reference.name.length <= text.length &&
                        text[cursor .. cursor + reference.name.length] == reference.name) {
                    codepoint = reference.value;
                    cursor += reference.name.length;
                    matched = true;
                    break;
                }
            }
        }
        if (!matched) {
            if (!copied) { result = text[0 .. i].dup; copied = true; }
            result ~= text[i];
            ++i;
            continue;
        }
        if (!copied) { result = text[0 .. i].dup; copied = true; }
        char[4] encoded;
        result ~= encoded[0 .. encode(encoded, codepoint)];
        i = cursor;
    }
    return copied ? cast(string) result : text;
}

// Case-insensitive "does `raw[start ..]` begin with the tag name `name`,
// followed by a non-name character (or end of string)" check -- so `name ==
// "script"` matches "<script>"/"<SCRIPT "/"<Script/>" but not "<scripted>".
// `nothrow @nogc`: only byte comparisons, no allocation.
private bool tagNameAt(string raw, size_t start, string name) pure nothrow @nogc {
    if (start + name.length > raw.length) return false;
    foreach (k, expected; name) {
        char actual = raw[start + k];
        if (actual >= 'A' && actual <= 'Z') actual = cast(char) (actual + 32);
        if (actual != expected) return false;
    }
    size_t after = start + name.length;
    if (after >= raw.length) return true;
    char next = raw[after];
    return !((next >= 'a' && next <= 'z') || (next >= 'A' && next <= 'Z') ||
        (next >= '0' && next <= '9') || next == '-' || next == '_');
}

// Issue #484 (script/style), extended by Issue #513 (template): mirrors
// `hiddenTag`'s DOM-path exclusion of `<script>`/`<style>`/`<template>`
// *descendants*, not just their own tags, for this JSON-LD fallback's naive
// tag-stripper -- without this, one of those elements embedded inside a
// recovered JSON-LD string value has its tags removed by the ordinary
// per-tag stripping below but its non-visible text content left behind as
// if it were real prose (exactly the leak both tickets report). `head` is
// deliberately NOT covered here: `hiddenTag`'s inclusion of it exists to
// stop a whole `<head>` subtree (title/meta/link/style/script, encountered
// while walking the real parsed DOM) from being read as page body text, but
// this fallback only ever strips markup found *inside a single decoded
// JSON string value* (an `articleBody`/step/answer field) -- there is no
// parsed `<head>` element there for that exclusion to apply to, and a
// literal "<head>" substring occurring in such a string is just ordinary
// text content to strip tags from like any other element, not a reason to
// discard everything between it and a matching "</head>". So this function
// covers exactly `script`/`style`/`template`, not all of `hiddenTag`, and
// the two are intentionally different for that reason -- not because this
// one is incomplete. Given `raw[i] == '<'`, returns the number of bytes
// spanned by a `<script>`/`<style>`/`<template>` *opening* tag found there
// through its matching closing tag's final `>` (0 when `raw[i]` is not such
// an opening tag, in which case the caller's ordinary single-tag stripping
// still applies). An opening tag with no matching close consumes to
// end-of-string, matching a real HTML tokenizer's raw-text-element handling
// (an unterminated `<script>`/`<style>`/`<template>` swallows the rest of
// the document rather than leaking as visible text) -- same "abstain toward
// hiding, not leaking" bias as `hiddenTag`'s own use.
private size_t hiddenElementSpanLength(string raw, size_t i) pure nothrow @nogc {
    size_t j = i + 1;
    if (j >= raw.length || raw[j] == '/') return 0; // a closing tag, not opening
    string tag;
    if (tagNameAt(raw, j, "script")) tag = "script";
    else if (tagNameAt(raw, j, "style")) tag = "style";
    else if (tagNameAt(raw, j, "template")) tag = "template";
    else return 0;

    size_t k = j + tag.length;
    while (k < raw.length && raw[k] != '>') ++k;
    if (k >= raw.length) return raw.length - i; // unterminated opening tag
    ++k; // past the opening tag's '>'

    while (k < raw.length) {
        if (raw[k] == '<' && k + 1 < raw.length && raw[k + 1] == '/' &&
                tagNameAt(raw, k + 2, tag)) {
            size_t closeEnd = k + 2 + tag.length;
            while (closeEnd < raw.length && raw[closeEnd] != '>') ++closeEnd;
            if (closeEnd < raw.length) ++closeEnd; // include the closing tag's '>'
            return closeEnd - i;
        }
        ++k;
    }
    return raw.length - i; // no closing tag found: consume to end-of-string
}

// Strips literal HTML tags a schema.org JSON text/articleBody value may
// carry -- the exact www-homify-de.html HowTo `step[].itemListElement.text`
// shape ("<p>...</p>"). A removed tag becomes a single space (never a
// direct word concatenation), then decodes any character references left
// over (`_render_text`'s own two-step "unescape, then strip markup" shape,
// just in the opposite order -- decoding after stripping means a decoded
// `&lt;`/`&gt;` can never be mistaken for a real tag boundary). Issue #484,
// extended by Issue #513: a `<script>`/`<style>`/`<template>` element's own
// text content is dropped along with its tags (`hiddenElementSpanLength`),
// not merely un-tagged into visible text -- see that function's own doc
// comment for exactly which of the DOM-selection path's `hiddenTag`
// exclusions this does and doesn't mirror, and why.
private string plainTextFromStructuredData(string raw) pure {
    char[] stripped;
    stripped.reserve(raw.length);
    size_t i;
    while (i < raw.length) {
        char c = raw[i];
        if (c != '<') { stripped ~= c; ++i; continue; }
        if (stripped.length && stripped[$ - 1] != ' ') stripped ~= ' ';
        auto hiddenSpan = hiddenElementSpanLength(raw, i);
        if (hiddenSpan > 0) { i += hiddenSpan; continue; }
        ++i;
        while (i < raw.length && raw[i] != '>') ++i;
        if (i < raw.length) ++i; // past '>'
    }
    return decodeStructuredDataEntities(cast(string) stripped);
}

// Collects schema.org text content from one parsed JSON-LD value
// (list-wrapped and `@graph`/`mainEntity`-nested nodes included), per
// `structuredDataTextKeys`/`structuredDataStepKeys`'s doc comment. Bounded
// recursion: `parseJSON`'s own `maxStructuredDataParseDepth` already caps
// how deep a nested JSON-LD value can be before parsing ever reaches here,
// and total work is bounded by `maxStructuredDataAggregateBytes` (the raw
// JSON text this was parsed from).
// A coexisting standalone forum may carry its own structured bodies;
// only explicit independent NewsArticle ownership authorizes a second
// primary document. Do not treat a conflicting forum/comment type as
// an editorial article, even if the object also names NewsArticle.
private bool newsArticleBodyType(const ref JSONValue node) pure {
    if (node.type != JSONType.object) return false;
    auto field = "@type" in node.object;
    if (field is null) return false;
    bool news;
    string shortType(string name) pure {
        foreach (prefix; ["https://schema.org/", "http://schema.org/"])
            if (name.length > prefix.length && name[0 .. prefix.length] == prefix)
                return name[prefix.length .. $];
        return name;
    }
    bool compatibleType(string name) pure {
        switch (shortType(name)) {
            case "NewsArticle": case "ReportageNewsArticle": case "AnalysisNewsArticle":
            case "OpinionNewsArticle": case "ReviewNewsArticle":
            case "BackgroundNewsArticle": case "AskPublicNewsArticle":
                news = true;
                return true;
            case "Article": case "CreativeWork": case "Thing":
                return true;
            default: return false;
        }
    }
    if (field.type == JSONType.string) return compatibleType(field.str) && news;
    if (field.type != JSONType.array) return false;
    foreach (ref const value; field.array)
        if (value.type != JSONType.string || !compatibleType(value.str)) return false;
    return news;
}

private bool independentArticleContainer(const ref JSONValue node) pure {
    auto field = "@type" in node.object;
    if (field is null) return true;
    // Do not traverse an explicitly foreign or conflicting scope's
    // embedded graph/entity as an independent editorial document.
    // Untyped graph wrappers and WebPage containers are permitted.
    if (field.type != JSONType.string) return false;
    foreach (type; ["WebPage", "https://schema.org/WebPage", "http://schema.org/WebPage"])
        if (field.str == type) return true;
    return false;
}

private void collectStructuredDataBodies(ref JSONValue node, ref string[] bodies,
        bool newsOnly = false) pure {
    if (node.type == JSONType.array) {
        foreach (ref item; node.array) collectStructuredDataBodies(item, bodies, newsOnly);
        return;
    }
    if (node.type != JSONType.object) return;
    if (newsOnly) {
        if (newsArticleBodyType(node))
            if (auto body = "articleBody" in node.object)
                if (body.type == JSONType.string && body.str.length) bodies ~= body.str;
        if (independentArticleContainer(node)) {
            if (auto graph = "@graph" in node.object) collectStructuredDataBodies(*graph, bodies, true);
            if (auto entity = "mainEntity" in node.object) collectStructuredDataBodies(*entity, bodies, true);
        }
        return;
    }
    foreach (key; structuredDataTextKeys) {
        if (auto v = key in node.object)
            if (v.type == JSONType.string && v.str.length) bodies ~= v.str;
    }
    foreach (key; structuredDataStepKeys) {
        auto v = key in node.object;
        if (v is null) continue;
        if (v.type == JSONType.string) {
            if (v.str.length) bodies ~= v.str;
            continue;
        }
        if (v.type != JSONType.array) continue;
        foreach (ref step; v.array) {
            if (step.type == JSONType.string) {
                if (step.str.length) bodies ~= step.str;
                continue;
            }
            if (step.type != JSONType.object) continue;
            if (auto t = "text" in step.object)
                if (t.type == JSONType.string && t.str.length) bodies ~= t.str;
            auto ile = "itemListElement" in step.object;
            if (ile is null) continue;
            JSONValue[] subs = ile.type == JSONType.array ? ile.array : [*ile];
            foreach (ref sub; subs) {
                if (sub.type != JSONType.object) continue;
                if (auto t2 = "text" in sub.object)
                    if (t2.type == JSONType.string && t2.str.length) bodies ~= t2.str;
            }
        }
    }
    if (auto answer = "acceptedAnswer" in node.object) {
        if (answer.type == JSONType.object)
            if (auto t = "text" in answer.object)
                if (t.type == JSONType.string && t.str.length) bodies ~= t.str;
    }
    foreach (key; ["@graph", "mainEntity"]) {
        if (auto v = key in node.object) collectStructuredDataBodies(*v, bodies);
    }
}

// Direct (non-recursive) child text, for `<script>` bodies -- same idiom
// `topical_tags_extract_stage.d`'s own `directChildText` already
// establishes for the identical "read a script tag's own text" need
// (restated here, not shared: see `structuredDataScriptType`'s doc comment
// on this module's effects-layer import restriction).
private string scriptOwnText(const ref HtmlTree tree, size_t scriptIndex) pure {
    string result;
    foreach (i, ref node; tree.nodes)
        if (node.parentIndex == scriptIndex && node.kind == HtmlNodeKind.text)
            result ~= node.text;
    return result;
}

// Issue #411's real fallback: only reached once the ordinary candidate pass
// has already abstained (see `abstainOrRescue`). Scans every
// `<script type="application/ld+json">` on the page (bounded aggregate
// bytes, bounded JSON parse depth -- a single malformed/oversize block is
// skipped, never fatal to the whole document, same resilience idiom
// `topical_tags_extract_stage.d`'s own ld+json handling already uses) for
// schema.org content properties, and joins whatever real text they carry
// with the same `CollapsingWriter`/paragraph-break/output-cap machinery the
// ordinary selected-subtree path already uses below. Returns `null` when no
// script carried a recognized content property at all.
private string structuredDataFallbackText(const ref HtmlTree tree,
        const ubyte[] consent, bool newsOnly = false) pure {
    size_t aggregateBytesScanned;
    string[] bodies;
    foreach (i, ref node; tree.nodes) {
        if (node.kind != HtmlNodeKind.element || node.name != "script") continue;
        if (attributeValue(node, "type") != structuredDataScriptType) continue;
        // A structured copy inside an explicitly inline-hidden container
        // is not an alternate way to obtain unavailable DOM content.
        bool hiddenAncestor;
        for (size_t parent = node.parentIndex; parent != size_t.max;
                parent = tree.nodes[parent].parentIndex)
            if (explicitlyHidden(tree.nodes[parent]) || confirmedConsentOverlay(consent, parent)) {
                hiddenAncestor = true;
                break;
            }
        if (hiddenAncestor) continue;
        auto scriptText = scriptOwnText(tree, i);
        if (scriptText.length == 0) continue;
        if (aggregateBytesScanned + scriptText.length > maxStructuredDataAggregateBytes) continue;
        aggregateBytesScanned += scriptText.length;
        JSONValue root;
        try root = parseJSON(scriptText, maxStructuredDataParseDepth, JSONOptions.strictParsing);
        catch (Exception) continue; // invalid JSON syntax: skip this block only
        collectStructuredDataBodies(root, bodies, newsOnly);
    }
    if (bodies.length == 0) return null;
    CollapsingWriter collapsing;
    foreach (bodyText; bodies) {
        collapsing.paragraphBreak();
        collapsing.feed(plainTextFromStructuredData(bodyText));
    }
    return collapsing.writer.bytes.idup;
}

/// Explicit NewsArticle-only fallback for an independently owned
/// editorial companion on a forum page. Reuse the same source filtering,
/// byte/depth limits, normalization, and minimum text floor as legacy.
package string independentNewsArticleFallbackText(const ref HtmlTree tree) pure {
    auto rescued = structuredDataFallbackText(tree, consentOverlayIndex(tree), true);
    return rescued.length >= minSelectableTextBytes ? rescued : null;
}

// Tries the structured-data fallback before committing to an abstention;
// promotes to `selectedStructuredData` only if the recovered text clears
// the exact same floor an ordinary DOM candidate must clear
// (`minSelectableTextBytes`) -- a trivial/near-empty ld+json blob must not
// override a genuine abstention, matching this module's existing
// "explicit abstention over best-effort guess" rule. May propagate
// `HtmlMainContentOutputLimit` (via `CollapsingWriter`'s shared `Writer`),
// exactly as the ordinary selected path already can.
private MainContentResult abstainOrRescue(const ref HtmlTree tree,
        MainContentResult result, MainContentStatus reason,
        bool permitStructuredRescue, const ubyte[] consent) pure {
    auto rescued = permitStructuredRescue ? structuredDataFallbackText(tree, consent) : "";
    if (rescued.length >= minSelectableTextBytes) {
        result.status = MainContentStatus.selectedStructuredData;
        result.text = rescued;
        return result;
    }
    result.status = reason;
    return result;
}

private void insertCandidate(ref MainContentCandidate[maxMainContentCandidates] top,
        ref size_t topCount, ref bool overflow, MainContentCandidate candidate) pure {
    size_t position = topCount;
    foreach (i; 0 .. topCount) if (candidate.score > top[i].score) { position = i; break; }
    if (topCount < maxMainContentCandidates) {
        for (size_t i = topCount; i > position; --i) top[i] = top[i - 1];
        top[position] = candidate;
        ++topCount;
    } else if (position < maxMainContentCandidates) {
        overflow = true;
        for (size_t i = maxMainContentCandidates - 1; i > position; --i) top[i] = top[i - 1];
        top[position] = candidate;
    } else {
        overflow = true;
    }
}

// Subtree end index: pre-order means every descendant of `index` is a
// contiguous run of higher indices, so a forward scan with an ancestor
// check (never recursion) finds where that run stops.
private size_t endOf(const ref HtmlTree tree, size_t index) pure {
    size_t end = index + 1;
    while (end < tree.nodes.length) {
        size_t parent = tree.nodes[end].parentIndex;
        bool descendant;
        while (parent != size_t.max && parent < end) {
            if (parent == index) { descendant = true; break; }
            parent = tree.nodes[parent].parentIndex;
        }
        if (!descendant) break;
        ++end;
    }
    return end;
}

private struct Writer {
    char[] bytes;

    void put(scope const(char)[] value) pure {
        if (value.length > maxMainContentTextBytes - bytes.length)
            throw new HtmlMainContentOutputLimit;
        bytes ~= value;
    }
}

// Collapses whitespace runs (including across text-node boundaries) to a
// single space, dropping leading/trailing whitespace and control/format
// characters, while enforcing the bounded output cap before any partial
// text can be observed by the caller. `paragraphBreak` marks a block-level
// boundary the same way ordinary whitespace marks a word boundary: it's
// deferred (`pendingParagraphBreak`) rather than written immediately, and
// only flushed -- as "\n\n" in place of the ordinary single-space collapse
// -- once real (non-whitespace) content is next fed. That mirrors
// `pendingSpace`'s own deferred-flush idiom and, for the same reason,
// guarantees no break before the first real content and no doubled/trailing
// blank lines: a boundary into or out of an empty/whitespace-only block
// never itself emits anything, it only ever sets a flag that a later real
// character may or may not go on to flush.
private struct CollapsingWriter {
    Writer writer;
    private bool pendingSpace;
    private bool pendingParagraphBreak;
    private bool any;

    // Called once per detected change of nearest block-level ancestor
    // between consecutive text nodes. A no-op before any real content has
    // been written (`any` is still false), so the very first block never
    // produces a leading break.
    void paragraphBreak() pure nothrow @nogc {
        if (any) pendingParagraphBreak = true;
    }

    // Issue #527 item 3: `<td>`/`<th>` are not block tags (see `blockTag`'s
    // own doc comment -- table CELLS are deliberately not block-level for
    // this boundary detector; only the enclosing `<table>` is), so two
    // adjacent cells with no whitespace text between their tags in the
    // source (`<td>cell one</td><td>cell two</td>`, the ticket's own
    // example) never trip `paragraphBreak`'s block-ancestor-changed check
    // and `feed` never sees any whitespace character to set `pendingSpace`
    // from either -- "cell one" and "cell two" glue into "cell onecell
    // two" with no separator at all. This is a lighter break than
    // `paragraphBreak`: it guarantees at least one space (like real
    // whitespace `feed` would have collapsed to), not a blank line --
    // matching #516's own fix one structural level up: a missing
    // separator becomes a single collapsed space, not invented structure.
    // If a paragraph break is already pending (a real block boundary was
    // also crossed), that stronger break already wins in `feed` regardless
    // of `pendingSpace`, so setting both here is harmless.
    void wordBreak() pure nothrow @nogc {
        if (any) pendingSpace = true;
    }

    void feed(string chunk) pure {
        size_t at;
        while (at < chunk.length) {
            dchar ch = decode!(UseReplacementDchar.yes)(chunk, at);
            // isWhite is checked before isControl: `\n`, `\t`, `\r`, `\f`,
            // `\v` are Unicode Cc (control) characters that are ALSO
            // White_Space, so an isControl-first check would drop them
            // outright (issue #516) instead of collapsing them into the
            // same single space as an ordinary run of ' '/'\t'. A control
            // character that is not whitespace (NUL, ESC, other C0/C1
            // controls) falls through to the isControl check below and is
            // still dropped exactly as before.
            if (isWhite(ch)) { if (any) pendingSpace = true; continue; }
            if (isControl(ch) || isFormat(ch)) continue;
            if (pendingParagraphBreak) {
                writer.put("\n\n");
                pendingParagraphBreak = false;
                pendingSpace = false;
            } else if (pendingSpace) {
                writer.put(" ");
                pendingSpace = false;
            }
            char[4] encoded;
            writer.put(cast(string) encoded[0 .. encode(encoded, ch)]);
            any = true;
        }
    }
}

// Issue #516 regression, at the primitive itself: `isControl` was checked
// before `isWhite`/`isSpace` in `feed`, and `\n`/`\t`/`\r` are Unicode Cc
// (control) characters that are ALSO White_Space, so they hit the
// isControl branch first and were dropped outright instead of collapsing
// into a single space -- silently gluing adjacent words together. Fail
// before the fix (isControl checked first): this exact assert fails with
// `cw.writer.bytes == "firstsecondthirdfourth"`. Pass after (isWhite
// checked first): words stay space-separated, participating in the same
// `pendingSpace` run-collapsing logic as an ordinary space/tab run.
unittest {
    CollapsingWriter cw;
    cw.feed("first");
    cw.feed("\n");
    cw.feed("second");
    cw.feed("\t");
    cw.feed("third");
    cw.feed("\r\n");
    cw.feed("fourth");
    assert(cw.writer.bytes == "first second third fourth",
        "newline/tab/CRLF between feed() calls must collapse to a single " ~
        "space, not glue words (#516)");

    // Same, all within a single feed() call (a single text node containing
    // pretty-printed/hand-wrapped whitespace, the routine real-world shape
    // the ticket describes).
    CollapsingWriter cwOneChunk;
    cwOneChunk.feed("fifth\nsixth\tseventh\r\neighth");
    assert(cwOneChunk.writer.bytes == "fifth sixth seventh eighth",
        "whitespace-classified control characters within one chunk must " ~
        "still collapse to single spaces, not glue words (#516)");

    // A genuinely non-whitespace control character (NUL) must still be
    // dropped outright, not converted to a space -- this must not regress
    // per the ticket's third acceptance criterion.
    CollapsingWriter cwNul;
    cwNul.feed("ninth\0tenth");
    assert(cwNul.writer.bytes == "ninthtenth",
        "a non-whitespace control character (NUL) must still be dropped " ~
        "outright, not converted to a space (#516)");
}

// Issue #527 item 3, at the primitive itself: `wordBreak()` must insert
// exactly one space between two `feed()` calls with no whitespace of their
// own, matching what a real whitespace character between them would have
// produced -- and must never fire before any real content exists (`any`
// still false), same guard as `paragraphBreak()`.
unittest {
    CollapsingWriter cw;
    cw.feed("cell one");
    cw.wordBreak();
    cw.feed("cell two");
    assert(cw.writer.bytes == "cell one cell two",
        "wordBreak() must insert exactly one separating space between two " ~
        "feed() calls with no whitespace of their own (#527 item 3)");

    CollapsingWriter cwLeading;
    cwLeading.wordBreak();
    cwLeading.feed("first");
    assert(cwLeading.writer.bytes == "first",
        "wordBreak() before any real content must be a no-op, same as " ~
        "paragraphBreak()'s own `any`-guarded behavior");
}

// Issue #27 Case 2 (for-me-online.de-pubertaet.html): a
// `registration-banner`/`registration-banner__text`/`registration-banner__button`
// -classed promotional run is embedded as direct <p> siblings inside the
// very same <li> as real article text (a malformed-markup CMS insertion,
// not a separate sidebar/footer chrome block), so it wins as the top
// candidate's own subtree text regardless of any per-node score. A node
// with its own negative keyword match (now including `registration-banner`)
// is excluded outright; a keyword-neutral node (e.g. the promo's own bare,
// unclassed `<p>Werden Sie Mitglied...</p>`) is excluded only when BOTH its
// immediate previous and next siblings under the same parent independently
// carry a negative keyword match (`standard`/`precision`'s "both sides"
// case below) -- a real, observed structural pattern (a plain paragraph
// sandwiched directly between two `registration-banner*` siblings), not a
// guess, and narrow enough that an ordinary paragraph standing next to a
// single unrelated ad/share element is never caught.
//
// Issue #479's second `ExtractionMode` preset axis (see `ExtractionMode`'s
// own doc comment): `precision` widens this same real pattern to "either
// side is enough" -- willing to drop a keyword-neutral paragraph merely
// adjacent to one boilerplate-classed sibling, favoring less noise at the
// cost of occasionally dropping a real, adjacent-to-chrome paragraph.
// `recall` disables the sandwich heuristic entirely -- a keyword-neutral
// node is kept regardless of its neighbors, only an outright negative
// keyword match on the node itself still excludes it -- favoring more text
// kept, some of it real noise the sandwich rule would otherwise have
// caught. `standard` is the exact pre-existing "both sides" rule, unchanged
// -- this ticket's own non-regression requirement for the default mode.
// Real corpus evidence for the `recall` case:
// `docs/html-main-content.md`'s own "Configurable precision/recall
// extraction mode" section shows this exact page's real
// `registration-banner__text`/`registration-banner__button`-sandwiched
// paragraph ("erhalten Sie exklusive...") reappearing in `.text` under
// `recall` where `standard`/`precision` both still exclude it.
//
// Issue #517: a bare `<nav>` element is excluded by tag, in every mode,
// ahead of the keyword checks. This is the tag-level twin of the existing
// `"nav"` negative keyword, which already excludes `<div class="nav">` in
// every mode including `recall`. Only `nav` is excluded by tag here. The
// other `negativeContentTags` (`aside`/`header`/`footer`/`figure`/...)
// still count against scoring but are kept once inside the winning
// subtree: an in-article `<aside>` pull quote, `<header>` byline or
// `<figure>` caption is often real content. See `docs/html-main-content.md`
// ("Tag-level nav exclusion and text/Markdown agreement") for the
// trafilatura comparison and the held-out corpus measurement.
//
// This is the only exclusion rule for the selected subtree. Both `.text`
// (`extractMainContent`) and `.markdown` (`effects.html_main_content_markdown`)
// read it through `selectedContentTree`, so the two outputs cannot
// disagree on what they drop.
// Explicit container identities are stronger evidence than the net scoring
// keywords: "article comments" and "article advertisement" cancel to zero.
// Match whole whitespace-separated class tokens or the full id, never text,
// substrings ("heading", "commentary"), or individual editorial paragraphs.
private bool explicitChromeContainer(const ref HtmlNode node, bool discussionScope = false) pure {
    if (node.name != "div" && node.name != "section" && node.name != "aside" &&
            node.name != "ol" && node.name != "ul") return false;
    foreach (attribute; ["class", "id"]) {
        auto value = attributeValue(node, attribute);
        size_t start;
        while (start < value.length) {
            while (start < value.length && isHtmlTokenSpace(value[start])) ++start;
            size_t end = start;
            while (end < value.length && !isHtmlTokenSpace(value[end])) ++end;
            auto token = value[start .. end];
            foreach (label; ["advertisement", "comments", "comment-section", "disqus_thread"]) {
                if (discussionScope && (label == "comments" || label == "comment-section"))
                    continue;
                if (token.length != label.length) continue;
                bool equal = true;
                foreach (j, c; label) {
                    if (!asciiFoldEq(token[j], c)) { equal = false; break; }
                }
                if (equal) return true;
            }
            start = end;
        }
    }
    return false;
}

private bool isHtmlTokenSpace(char c) pure nothrow @nogc {
    return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f';
}

// An explicit UI/chrome role, form control or separate article role is
// a boundary for speculative wrapper expansion. This is not a general removal
// rule: ordinary selected articles keep their pre-existing behavior.
// Widget vocabulary follows WAI-ARIA 1.2 §5.3.2, excluding link, tabpanel,
// grid/gridcell, tree/treeitem/treegrid and other content-bearing roles that
// can represent legitimate editorial structures. See
// https://www.w3.org/TR/wai-aria-1.2/#widget_roles
private immutable string[] wrapperExcludedRoles = [
    "navigation", "search", "banner", "contentinfo", "complementary", "form",
    "dialog", "alertdialog", "toolbar", "tooltip", "article",
    "button", "checkbox", "menuitem", "menuitemcheckbox", "menuitemradio",
    "option", "progressbar", "radio", "scrollbar", "searchbox", "slider",
    "spinbutton", "switch", "tab", "textbox", "combobox", "listbox",
    "menu", "menubar", "radiogroup", "tablist"
];
private immutable string[] wrapperExcludedControls = [
    "select", "option", "optgroup", "textarea", "dialog", "menu", "button",
    "fieldset", "label", "datalist", "legend", "output", "progress", "meter"
];

private bool wrapperExpansionBoundary(const ref HtmlNode node, bool includeArticleRole = true) pure {
    foreach (tag; wrapperExcludedControls)
        if (node.name == tag) return true;
    if (node.name == "input" && !sameAsciiToken(attributeValue(node, "type"), "hidden"))
        return true;
    auto value = attributeValue(node, "role");
    size_t start;
    while (start < value.length) {
        while (start < value.length && isHtmlTokenSpace(value[start])) ++start;
        size_t end = start;
        while (end < value.length && !isHtmlTokenSpace(value[end])) ++end;
        auto token = value[start .. end];
        foreach (role; wrapperExcludedRoles)
            if ((includeArticleRole || role != "article") && sameAsciiToken(token, role)) return true;
        // ARIA categorizes a focusable separator as a widget; a plain
        // editorial separator remains legitimate content structure.
        if (sameAsciiToken(token, "separator") && attributeValue(node, "tabindex").length)
            return true;
        start = end;
    }
    return false;
}

// Speculative broader roots must not introduce structural chrome that
// the ordinary retained-tree filter may keep. A figure is an intentional
// exception: its image and caption are legitimate editorial structure.
private bool promotionStructuralBoundary(const ref HtmlNode node) pure {
    return (tagWeightFor(node.name) < 0.0 && node.name != "figure") ||
        wrapperExpansionBoundary(node) || nodeHasNegativeKeyword(node);
}

// Common CMS content-role compounds, matched as complete class/id
// tokens (ASCII case-folded, hyphen/underscore separators ignored). These
// designate article prose, unlike generic "main", "content" or "container".
private bool explicitProseWrapper(const ref HtmlNode node) pure nothrow @nogc {
    if (node.name != "div" && node.name != "section") return false;
    foreach (attribute; ["class", "id"]) {
        foreach (ref attr; node.attributes) {
            if (attr.name != attribute) continue;
            size_t start;
            while (start < attr.value.length) {
                while (start < attr.value.length && isHtmlTokenSpace(attr.value[start])) ++start;
                size_t end = start;
                while (end < attr.value.length && !isHtmlTokenSpace(attr.value[end])) ++end;
                char[32] compact;
                size_t n;
                foreach (ch; attr.value[start .. end]) {
                    if (ch == '-' || ch == '_') continue;
                    if (n == compact.length) break;
                    compact[n++] = ch;
                }
                auto token = compact[0 .. n];
                foreach (role; ["articlebody", "articlecontent", "articletext", "articlemaintext",
                        "entrybody", "entrycontent", "entrytext", "postbody", "postcontent",
                        "posttext", "storybody", "storycontent", "storytext", "bodytext"])
                    if (sameAsciiToken(token, role)) return true;
                start = end;
            }
        }
    }
    return false;
}

private bool hasRoleToken(const ref HtmlNode node, string expected) pure {
    auto value = attributeValue(node, "role");
    size_t start;
    while (start < value.length) {
        while (start < value.length && isHtmlTokenSpace(value[start])) ++start;
        size_t end = start;
        while (end < value.length && !isHtmlTokenSpace(value[end])) ++end;
        if (sameAsciiToken(value[start .. end], expected)) return true;
        start = end;
    }
    return false;
}

// WAI-ARIA maps a page-level footer to contentinfo, but a footer within
// a native or explicit sectioning region is local to its article/section.
// A site-wide footer is not a plausible independent article winner; this
// fence applies only to root selection, not to retained article descendants.
private bool siteFooterLandmark(const ref HtmlTree tree, size_t index) pure {
    ref const node = tree.nodes[index];
    if (sameAsciiToken(trimHtmlSpace(attributeValue(node, "role")), "contentinfo"))
        return true;
    if (node.name != "footer") return false;
    if (attributeValue(node, "role").length) return false;
    for (size_t i = node.parentIndex; i != size_t.max; i = tree.nodes[i].parentIndex) {
        ref const ancestor = tree.nodes[i];
        if (ancestor.name == "article" || ancestor.name == "aside" || ancestor.name == "main" ||
                ancestor.name == "nav" || ancestor.name == "section")
            return false;
        foreach (role; ["article", "complementary", "main", "navigation", "region"])
            if (hasRoleToken(ancestor, role)) return false;
    }
    return true;
}

private bool consentModal(const ref HtmlNode node) pure {
    if (node.name == "dialog") return true;
    return sameAsciiToken(attributeValue(node, "aria-modal"), "true") &&
        (hasRoleToken(node, "dialog") || hasRoleToken(node, "alertdialog"));
}

// Schema.org Article and editorial descendants, including the NewsArticle
// subtypes. This is a positive scope fence, not a source reliability label.
// https://schema.org/Article and https://schema.org/NewsArticle
private immutable string[] editorialSchemaTypes = [
    "Article", "AdvertiserContentArticle", "NewsArticle", "AnalysisNewsArticle",
    "AskPublicNewsArticle", "BackgroundNewsArticle", "OpinionNewsArticle",
    "ReportageNewsArticle", "ReviewNewsArticle", "Report", "SatiricalArticle",
    "ScholarlyArticle", "MedicalScholarlyArticle", "SocialMediaPosting",
    "BlogPosting", "LiveBlogPosting", "DiscussionForumPosting", "TechArticle",
    "APIReference"
];

private bool isEditorialSchemaName(string type) pure nothrow @nogc {
    foreach (name; editorialSchemaTypes) if (type == name) return true;
    return false;
}

private bool explicitEditorialScope(const ref HtmlNode node) pure {
    if (node.name == "article" || node.name == "main" || hasRoleToken(node, "article") ||
            hasRoleToken(node, "main") || hasRoleToken(node, "document") ||
            explicitProseWrapper(node)) return true;
    auto props = attributeValue(node, "itemprop");
    size_t start;
    while (start < props.length) {
        while (start < props.length && isHtmlTokenSpace(props[start])) ++start;
        size_t end = start;
        while (end < props.length && !isHtmlTokenSpace(props[end])) ++end;
        if (props[start .. end] == "articleBody") return true;
        start = end;
    }
    if (startsMicrodataScope(node)) {
        auto types = attributeValue(node, "itemtype");
        start = 0;
        while (start < types.length) {
            while (start < types.length && isHtmlTokenSpace(types[start])) ++start;
            size_t end = start;
            while (end < types.length && !isHtmlTokenSpace(types[end])) ++end;
            auto token = types[start .. end];
            foreach (prefix; ["https://schema.org/", "http://schema.org/"])
                if (token.length > prefix.length && token[0 .. prefix.length] == prefix &&
                        isEditorialSchemaName(token[prefix.length .. $]))
                    return true;
            start = end;
        }
    }
    return false;
}

// Explicit consent controls are page chrome even when fully visible and
// longer than the article. Match complete cookie+UI-role compounds, not
// bare topic words or arbitrary "modal"/"noindex" substrings.
private bool explicitConsentOverlay(const ref HtmlNode node) pure {
    const classValue = attributeValue(node, "class");
    const idValue = attributeValue(node, "id");
    if (!classValue.length && !idValue.length) return false;
    const modal = consentModal(node);
    if (node.name != "div" && node.name != "section" &&
            node.name != "aside" && node.name != "dialog" && !modal) return false;
    bool eligibleOverlay() pure {
        // A declared consent UI dialog is an overlay even when its
        // content is annotated as an article/document for accessibility.
        return modal || !explicitEditorialScope(node);
    }
    foreach (value; [classValue, idValue]) {
        size_t start;
        while (start < value.length) {
            while (start < value.length && isHtmlTokenSpace(value[start])) ++start;
            size_t end = start;
            while (end < value.length && !isHtmlTokenSpace(value[end])) ++end;
            const raw = value[start .. end];
            start = end;
            if (modal && (sameAsciiToken(raw, "cookie") || sameAsciiToken(raw, "cookies") ||
                    sameAsciiToken(raw, "consent") || sameAsciiToken(raw, "gdpr")))
                return eligibleOverlay();
            // Skip ordinary layout classes before normalizing any token.
            if (raw.length <= "cookie".length ||
                    !sameAsciiToken(raw[0 .. "cookie".length], "cookie")) continue;
            char[48] compact;
            size_t n;
            foreach (ch; raw) {
                if (ch == '-' || ch == '_') continue;
                if (n == compact.length) break;
                compact[n++] = ch;
            }
            const token = compact[0 .. n];
            foreach (prefix; ["cookie", "cookies"]) {
                if (token.length <= prefix.length || !sameAsciiToken(token[0 .. prefix.length], prefix))
                    continue;
                const remainder = token[prefix.length .. $];
                foreach (control; ["banner", "consent", "popup", "notice", "overlay", "warning", "control"]) {
                    if (remainder.length < control.length ||
                            !sameAsciiToken(remainder[0 .. control.length], control)) continue;
                    const suffix = remainder[control.length .. $];
                    if (!suffix.length) {
                        // Bare policy/notice/warning names can be topics
                        // of a legitimate document. Require actual modal
                        // semantics or a UI-role compound for those.
                        if (modal || control == "banner" || control == "popup" ||
                                control == "overlay" || control == "control")
                            return eligibleOverlay();
                        continue;
                    }
                    foreach (component; ["container", "content", "wrapper", "wrap", "inner", "box",
                            "dialog", "modal", "popup", "banner", "overlay", "notice"])
                        if (sameAsciiToken(suffix, component)) return eligibleOverlay();
                }
            }
        }
    }
    return false;
}

// A nonmodal marker on an enclosing page wrapper is ambiguous if it
// also owns visible editorial content. Do not drop that content on the
// basis of class/id alone. Explicit modal consent remains an overlay.
// Compute the same predicates once for the immutable pre-order tree.
// Context flows down to modal descendants, while unobstructed editorial
// evidence flows up to nonmodal wrappers. The wrapper itself is excluded
// from the visibility path (only its descendants can disambiguate it).
// One byte per node (64 KiB at the parser limit), one marker pass and at
// most two propagation passes; no subtree or ancestor rescans.
private enum ubyte consentExplicit = 1;
private enum ubyte consentModalContext = 2;
private enum ubyte consentEditorial = 4;
private enum ubyte consentVisibilityBoundary = 8;
private enum ubyte consentVisibleDescendant = 16;
private enum ubyte consentConfirmed = 32;
private enum ubyte consentModalNode = 64;

private ubyte[] consentOverlayIndex(const ref HtmlTree tree) pure {
    auto facts = new ubyte[tree.nodes.length];
    bool hasMarker;
    foreach (i, ref const node; tree.nodes) {
        if (explicitConsentOverlay(node)) {
            facts[i] = consentExplicit;
            hasMarker = true;
        }
    }
    // Without explicit consent context no modal or wrapper qualifies.
    if (!hasMarker) return facts;
    foreach (i, ref const node; tree.nodes) {
        const modal = consentModal(node);
        if (modal) facts[i] |= consentModalNode;
        if (explicitEditorialScope(node)) facts[i] |= consentEditorial;
        if (modal || explicitlyHidden(node) || hiddenTag(node.name))
            facts[i] |= consentVisibilityBoundary;
        if (node.parentIndex != size_t.max) {
            const parent = facts[node.parentIndex];
            if (!(parent & consentEditorial) &&
                    (parent & (consentExplicit | consentModalContext)))
                facts[i] |= consentModalContext;
        }
        if (modal && (facts[i] & (consentExplicit | consentModalContext)))
            facts[i] |= consentConfirmed;
        // Nonmodal markers start confirmed and lose that status below if
        // there is visible editorial evidence strictly inside the wrapper.
        if (!modal && (facts[i] & consentExplicit)) facts[i] |= consentConfirmed;
    }
    for (size_t i = facts.length; i-- > 0;) {
        const ref node = tree.nodes[i];
        // A modal remains confirmed even with editorial UI annotations.
        if ((facts[i] & consentVisibleDescendant) && !(facts[i] & consentModalNode))
            facts[i] &= ~consentConfirmed;
        if (node.parentIndex != size_t.max &&
                !(facts[i] & consentVisibilityBoundary) &&
                ((facts[i] & consentVisibleDescendant) ||
                    (node.kind == HtmlNodeKind.element && (facts[i] & consentEditorial))))
            facts[node.parentIndex] |= consentVisibleDescendant;
    }
    return facts;
}

private bool confirmedConsentOverlay(const ubyte[] facts, size_t index) pure nothrow @nogc {
    return (facts[index] & consentConfirmed) != 0;
}

// Inline styling is not a full CSS cascade. Recognize only unambiguous
// literal display:none declarations. Quoted/function/escaped values or
// conflicting display declarations leave visibility unknown rather than
// accidentally stripping visible editorial content.
private bool sameAsciiToken(scope const(char)[] value, string token) pure nothrow @nogc {
    if (value.length != token.length) return false;
    foreach (i, c; value) if (!asciiFoldEq(c, token[i])) return false;
    return true;
}

private string trimHtmlSpace(string value) pure nothrow @nogc {
    while (value.length && isHtmlTokenSpace(value[0])) value = value[1 .. $];
    while (value.length && isHtmlTokenSpace(value[$ - 1])) value = value[0 .. $ - 1];
    return value;
}

private bool inlineDisplayNone(string style) pure nothrow @nogc {
    // Avoid interpreting declaration delimiters embedded inside CSS values.
    foreach (i, c; style)
        if (c == '"' || c == '\'' || c == '\\' || c == '(' || c == ')' ||
                c == '{' || c == '}' || c == '[' || c == ']' ||
                (c == '/' && i + 1 < style.length && style[i + 1] == '*'))
            return false;
    bool found;
    for (size_t start; start < style.length;) {
        size_t end = start;
        while (end < style.length && style[end] != ';') ++end;
        auto declaration = style[start .. end];
        start = end < style.length ? end + 1 : end;
        size_t colon;
        while (colon < declaration.length && declaration[colon] != ':') ++colon;
        if (colon == declaration.length ||
                !sameAsciiToken(trimHtmlSpace(declaration[0 .. colon]), "display"))
            continue;
        auto value = trimHtmlSpace(declaration[colon + 1 .. $]);
        size_t important;
        while (important < value.length && value[important] != '!') ++important;
        if (important < value.length &&
                !sameAsciiToken(trimHtmlSpace(value[important + 1 .. $]), "important"))
            return false;
        if (!sameAsciiToken(trimHtmlSpace(value[0 .. important]), "none"))
            return false;
        found = true;
    }
    return found;
}

private bool explicitlyHidden(const ref HtmlNode node) pure nothrow @nogc {
    // A bare hidden attribute can mark a server-rendered streaming suspense
    // container that is meant to move into the visible DOM. Do not infer
    // its final visibility without resolving that framework's rendering.
    foreach (ref attr; node.attributes) {
        if (attr.name == "style" && inlineDisplayNone(attr.value)) return true;
    }
    return false;
}

// Only an existing, explicit unrelated chrome ancestor relaxes the
// hidden-article veto. Text length, decorative-looking prose and a hidden
// article's own class cannot prove that its unavailable body is unrelated.
private bool hasUnrelatedChromeAncestor(const ref HtmlTree tree, size_t index) pure {
    for (size_t parent = tree.nodes[index].parentIndex; parent != size_t.max;
            parent = tree.nodes[parent].parentIndex) {
        ref const node = tree.nodes[parent];
        if (node.name == "nav" || explicitChromeContainer(node)) return true;
        foreach (attribute; ["class", "id"]) {
            auto value = attributeValue(node, attribute);
            size_t start;
            while (start < value.length) {
                while (start < value.length && isHtmlTokenSpace(value[start])) ++start;
                size_t end = start;
                while (end < value.length && !isHtmlTokenSpace(value[end])) ++end;
                if (sameAsciiToken(value[start .. end], "related") &&
                        keywordScoreFor(node) < 0.0)
                    return true;
                start = end;
            }
        }
    }
    return false;
}

// DiscussionForumPosting is an explicit microdata semantic scope, not
// merely a "comment" class or inferred publisher type. Require typed
// replies inside the same bounded container before treating them as body.
private bool schemaItem(const ref HtmlNode node, string name) pure {
    bool scoped;
    string type;
    foreach (ref attr; node.attributes) {
        if (attr.name == "itemscope") scoped = true;
        if (attr.name == "itemtype") type = attr.value;
    }
    if (!scoped) return false;
    foreach (prefix; ["https://schema.org/", "http://schema.org/"])
        if (type.length == prefix.length + name.length &&
                type[0 .. prefix.length] == prefix && type[prefix.length .. $] == name)
            return true;
    return false;
}

private bool explicitDiscussionScope(const ref HtmlNode node) pure {
    return (node.name == "div" || node.name == "section" ||
            node.name == "main" || node.name == "article") &&
        schemaItem(node, "DiscussionForumPosting");
}

// Only the typed replies and their connecting containers earn a comment
// exception. An unrelated, untyped comments widget inside the forum root
// still follows the ordinary chrome rule. Hidden/ad/navigation ancestors
// cannot provide reply evidence. Two linear passes preserve boundedness.
private enum ubyte replyBlocked = 1, replyContent = 2, replyPath = 4,
    replyRestricted = 8, replyForeignScope = 16;

private bool startsMicrodataScope(const ref HtmlNode node) pure {
    foreach (ref attr; node.attributes)
        if (attr.name == "itemscope") return true;
    return false;
}

private ubyte[] discussionReplyMask(const ref HtmlTree tree, size_t root, size_t end,
        const ubyte[] consent) pure {
    auto mask = new ubyte[end - root];
    bool found;
    foreach (i; root + 1 .. end) {
        ref const node = tree.nodes[i];
        const inherited = mask[node.parentIndex - root];
        const element = node.kind == HtmlNodeKind.element;
        const comment = element && schemaItem(node, "Comment");
        // A different itemscope owns its own nested Comment properties.
        // Keep ordinary byline/Person text, but never borrow reply evidence
        // through that boundary or expose its typed comments.
        const foreign = (inherited & replyForeignScope) != 0 ||
            (element && !comment && startsMicrodataScope(node));
        if ((inherited & replyBlocked) ||
                (element && (node.name == "nav" || explicitlyHidden(node) || confirmedConsentOverlay(consent, i) ||
                    (node.name == "article" && !comment) || (foreign && comment) ||
                    explicitChromeContainer(node, true) || keywordScoreFor(node, true) < 0.0))) {
            mask[i - root] = replyBlocked;
        } else if (comment) {
            mask[i - root] = replyContent;
            found = true;
        } else if ((inherited & replyRestricted) ||
                (element && explicitChromeContainer(node))) {
            // A plural comments container earns access only on a path
            // to an actual typed reply; never inherit reply status here.
            mask[i - root] = replyRestricted;
        } else if (inherited & replyContent) {
            mask[i - root] = replyContent;
        }
        if (foreign) mask[i - root] |= replyForeignScope;
    }
    if (!found) return null;
    for (size_t i = end; i-- > root + 1;)
        if (mask[i - root] & (replyContent | replyPath))
            mask[tree.nodes[i].parentIndex - root] |= replyPath;
    return mask;
}

// Count actual retained prose bytes, not every byte of a wrapper. Text
// directly inside ordinary prose elements is counted once, including
// div/span paragraphs used by CMSs without semantic <p>; links and
// non-rendered content supply no evidence for broadening a selection.
private size_t retainedProseBytes(const ref HtmlTree tree, bool excludeRootText = false) pure {
    size_t total;
    foreach (i, ref const node; tree.nodes) {
        if (node.kind != HtmlNodeKind.text || node.parentIndex == size_t.max ||
                (excludeRootText && node.parentIndex == 0) ||
                node.text.length < minParagraphTextBytes) continue;
        const parent = tree.nodes[node.parentIndex].name;
        if (parent != "p" && parent != "div" && parent != "span" &&
                parent != "blockquote") continue;
        bool excluded;
        for (size_t j = node.parentIndex; j != size_t.max; j = tree.nodes[j].parentIndex) {
            const name = tree.nodes[j].name;
            // List-item spans can be large social-share menus. Lists are
            // retained when part of a selected body, but are not evidence
            // for promoting an otherwise short prose winner.
            if (name == "a" || name == "ul" || name == "ol" || name == "li" ||
                    hiddenTag(name) || tagWeightFor(name) < 0.0 ||
                    startsMicrodataScope(tree.nodes[j])) {
                excluded = true;
                break;
            }
        }
        if (excluded) continue;
        CollapsingWriter text;
        text.feed(node.text);
        if (text.writer.bytes.length >= minParagraphTextBytes) total += text.writer.bytes.length;
    }
    return total;
}

// A main landmark alone is not evidence that a page is documentation.
// Require several retained headed sections and actual code/definition
// markup; never combine independent article, discussion or widget scopes.
private struct DocumentationEvidence {
    size_t headings, paragraphs, pre, code, definitions;
    bool foreignScope;
}

private DocumentationEvidence documentationEvidence(const ref HtmlTree tree) pure {
    import std.uni : isAlpha, isNumber;
    DocumentationEvidence value;
    const n = tree.nodes.length;
    auto hidden = new bool[n];
    // Only the minimum visible-scalar evidence is needed. Count Unicode
    // scalars rather than UTF-8 bytes or ASCII letters so corroboration
    // does not favor a particular writing system.
    auto visible = new ubyte[n];
    auto semantic = new bool[n];
    auto definitions = new ubyte[n];
    foreach (i, ref const node; tree.nodes) {
        hidden[i] = node.parentIndex != size_t.max && hidden[node.parentIndex];
        if (node.kind == HtmlNodeKind.element) {
            if (node.name == "article" || attributeValue(node, "itemprop") == "articleBody" ||
                    explicitProseWrapper(node) || promotionStructuralBoundary(node) ||
                    (startsMicrodataScope(node) && !schemaItem(node, "Person") &&
                        !schemaItem(node, "ImageObject"))) {
                value.foreignScope = true;
                return value;
            }
            // The ordinary extractor intentionally retains bare hidden
            // streaming containers. They nevertheless cannot corroborate
            // speculative documentation recovery as visible evidence.
            hidden[i] |= hiddenTag(node.name) || explicitlyHidden(node);
            foreach (ref const attr; node.attributes)
                if (attr.name == "hidden" || (attr.name == "aria-hidden" &&
                        sameAsciiToken(attr.value, "true"))) hidden[i] = true;
        } else if (!hidden[i]) {
            size_t at;
            while (at < node.text.length) {
                auto c = decode!(UseReplacementDchar.yes)(node.text, at);
                if (isWhite(c) || isControl(c) || isFormat(c)) continue;
                if (visible[i] < 2) ++visible[i];
                semantic[i] |= isAlpha(c) || isNumber(c);
                if (visible[i] == 2 && semantic[i]) break;
            }
        }
    }
    // Pre-order parent indices make a reverse bounded aggregation linear.
    // A definition list needs both an actual nonempty term and description,
    // not merely a container shell. Empty headings/code add no evidence.
    for (size_t i = n; i-- > 0;) {
        if (hidden[i]) continue;
        ref const node = tree.nodes[i];
        if (node.kind == HtmlNodeKind.element) {
            if (semantic[i] && node.name.length == 2 && node.name[0] == 'h' &&
                    node.name[1] >= '1' && node.name[1] <= '6') ++value.headings;
            if (semantic[i] && visible[i] >= 2 && node.name == "p") ++value.paragraphs;
            if (visible[i] >= 2 && node.name == "pre") ++value.pre;
            if (visible[i] >= 2 && node.name == "code") ++value.code;
            if (semantic[i] && node.name == "dt") definitions[i] |= 1;
            if (semantic[i] && node.name == "dd") definitions[i] |= 2;
            if (node.name == "dl" && definitions[i] == 3) ++value.definitions;
        }
        const parent = node.parentIndex;
        if (parent != size_t.max) {
            const sum = visible[parent] + visible[i];
            visible[parent] = cast(ubyte)(sum < 2 ? sum : 2);
            semantic[parent] |= semantic[i];
            if (node.name != "dl") definitions[parent] |= definitions[i];
        }
    }
    return value;
}

private bool mainLandmark(const ref HtmlNode node) pure {
    return node.name == "main" || attributeValue(node, "role") == "main";
}

// Legacy pages often put adjacent paragraphs in a table cell or
// font/span wrapper. Qualify a generic runner-up only by actual retained
// prose from at least two independent text-bearing elements, not by raw
// cumulative bytes or a relaxed selection floor.
private bool legacyProseContainer(string name) pure nothrow @nogc {
    return name == "div" || name == "section" || name == "td" ||
        name == "span" || name == "font" || name == "blockquote";
}

private bool legacyProseCoherent(const ref HtmlTree tree, size_t retainedBytes) pure {
    size_t[32] owners;
    CollapsingWriter[32] prose;
    size_t ownerCount;
    foreach (ref const node; tree.nodes) {
        if (node.kind != HtmlNodeKind.text || node.parentIndex == size_t.max) continue;
        size_t owner = size_t.max;
        bool excluded;
        for (size_t j = node.parentIndex; j != size_t.max; j = tree.nodes[j].parentIndex) {
            auto name = tree.nodes[j].name;
            if (name == "a" || name == "ul" || name == "ol" || name == "li" ||
                    hiddenTag(name) || tagWeightFor(name) < 0.0 ||
                    startsMicrodataScope(tree.nodes[j])) {
                excluded = true;
                break;
            }
            // Inline font/span/emphasis within a paragraph belongs to
            // the paragraph's complete visible prose, not a second block.
            if (name == "p" || (owner == size_t.max && legacyProseContainer(name)))
                owner = j;
        }
        if (excluded || owner == size_t.max) continue;
        size_t position;
        while (position < ownerCount && owners[position] != owner) ++position;
        if (position == ownerCount) {
            if (ownerCount == owners.length) return false;
            owners[ownerCount++] = owner;
        }
        prose[position].feed(node.text);
    }
    size_t proseBytes, blocks;
    foreach (i; 0 .. ownerCount) {
        const bytes = prose[i].writer.bytes;
        if (bytes.length < minParagraphTextBytes) continue;
        foreach (j; 0 .. i)
            if (bytes == prose[j].writer.bytes) return false;
        proseBytes += bytes.length;
        ++blocks;
    }
    return blocks >= 2 && proseBytes >= 0.7 * retainedBytes;
}

private bool legacyForeignScope(const ref HtmlNode node) pure {
    if (!startsMicrodataScope(node)) return false;
    // An ordinary editorial microdata ancestor can describe the article
    // containing this cell; Product/Person/etc cannot lend prose evidence.
    foreach (type; editorialSchemaTypes)
        if (schemaItem(node, type)) return false;
    return true;
}

// Optional recovery is deliberately stricter than ordinary visibility
// selection. An explicit hidden marker cannot prove a generic body, even
// when the actual CSS/JS rendering state is unavailable offline.
private bool legacyHiddenMarker(const ref HtmlNode node) pure {
    foreach (ref attr; node.attributes) {
        if (attr.name == "hidden" ||
                (attr.name == "aria-hidden" && sameAsciiToken(attr.value, "true"))) return true;
        if (attr.name != "class" && attr.name != "id") continue;
        size_t start;
        while (start < attr.value.length) {
            while (start < attr.value.length && isHtmlTokenSpace(attr.value[start])) ++start;
            size_t end = start;
            while (end < attr.value.length && !isHtmlTokenSpace(attr.value[end])) ++end;
            if (sameAsciiToken(attr.value[start .. end], "hidden")) return true;
            start = end;
        }
    }
    return false;
}

private bool legacyScopeSafe(const ref HtmlTree tree) pure {
    foreach (i, ref const node; tree.nodes) {
        if (node.kind != HtmlNodeKind.element) continue;
        // A layout table root is not admissible; a bounded cell may be.
        // Never broaden into another table, article, iframe or control.
        if (node.name == "table" || node.name == "article" || node.name == "iframe" ||
                node.name == "object" || node.name == "embed" ||
                (tagWeightFor(node.name) < 0.0 && node.name != "figure") ||
                wrapperExpansionBoundary(node, i != 0) || nodeHasNegativeKeyword(node) ||
                legacyHiddenMarker(node) ||
                (startsMicrodataScope(node) && !schemaItem(node, "Person") &&
                    !schemaItem(node, "ImageObject")) ||
                (i != 0 && explicitProseWrapper(node)))
            return false;
    }
    return true;
}

private bool isDiscussionReplyPath(const ubyte[] mask, size_t offset) pure nothrow @nogc {
    return mask.length && (mask[offset] & (replyContent | replyPath)) != 0;
}

private bool discussionExcluded(const ubyte[] mask, size_t offset) pure nothrow @nogc {
    return mask.length && ((mask[offset] & replyBlocked) != 0 ||
        ((mask[offset] & replyRestricted) != 0 && !isDiscussionReplyPath(mask, offset)));
}

// Equivalence must preserve the retained DOM structure as well as its
// flattened text. Responsive copies may differ only in presentation
// classes, but hyperlinks, image references, ordered-list starts and
// semantic relationships must not be silently discarded by choosing one.
private bool equivalentRetainedText(string a, string b) pure {
    if (a == b) return true;
    size_t i, j;
    while (i < a.length && j < b.length) {
        const x = decode!(UseReplacementDchar.yes)(a, i);
        const y = decode!(UseReplacementDchar.yes)(b, j);
        if (isWhite(x) && isWhite(y)) {
            while (i < a.length) {
                auto next = i;
                if (!isWhite(decode!(UseReplacementDchar.yes)(a, next))) break;
                i = next;
            }
            while (j < b.length) {
                auto next = j;
                if (!isWhite(decode!(UseReplacementDchar.yes)(b, next))) break;
                j = next;
            }
        } else if (x != y) return false;
    }
    return i == a.length && j == b.length;
}

private bool equivalentRetainedStructure(const ref HtmlTree a, const ref HtmlTree b) pure {
    if (a.nodes.length != b.nodes.length) return false;
    foreach (i, ref const x; a.nodes) {
        ref const y = b.nodes[i];
        if (x.kind != y.kind || x.parentIndex != y.parentIndex || x.name != y.name) return false;
        if (x.kind == HtmlNodeKind.text && x.text != y.text) {
            for (size_t p = x.parentIndex; p != size_t.max; p = a.nodes[p].parentIndex)
                if (a.nodes[p].name == "pre" || a.nodes[p].name == "code") return false;
            if (!equivalentRetainedText(x.text, y.text)) return false;
        }
        foreach (attribute; ["href", "src", "srcset", "alt", "title", "start", "colspan",
                "rowspan", "cite", "datetime", "lang", "dir", "width", "height"])
            if (attributeValue(x, attribute) != attributeValue(y, attribute)) return false;
    }
    return true;
}

// A republishing control is not independently owned editorial prose.
// Form values alone are not chrome (an editable document or forum spoiler
// may be its only visible content). Require declared republishing purpose,
// serialized HTML and independently matching visible prose.
private bool republishRole(const ref HtmlNode node) pure {
    static immutable string[] words = ["republish"];
    bool[1] matched;
    markKeywordWords(attributeValue(node, "class"), words, matched);
    markKeywordWords(attributeValue(node, "id"), words, matched);
    return matched[0];
}

private bool duplicatedRepublishControl(const ref HtmlTree tree, size_t index) pure {
    ref const node = tree.nodes[index];
    if (node.name != "textarea") return false;
    foreach (ref attr; node.attributes)
        if (attr.name == "readonly" || attr.name == "disabled") return false;
    bool republishing = republishRole(node);
    size_t child = index;
    for (size_t i = node.parentIndex; i != size_t.max; child = i, i = tree.nodes[i].parentIndex) {
        ref const ancestor = tree.nodes[i];
        if (ancestor.name == "pre" || ancestor.name == "code") return false;
        republishing |= republishRole(ancestor);
        if (ancestor.name != "fieldset") continue;
        bool disabled;
        foreach (ref attr; ancestor.attributes)
            if (attr.name == "disabled") disabled = true;
        if (!disabled) continue;
        // Disabled fieldsets disable controls except descendants of the
        // first direct legend. Inspect the original tree parent chain.
        if (tree.nodes[child].name != "legend") return false;
        for (size_t j = i + 1; j < child; j = endOf(tree, j))
            if (tree.nodes[j].kind == HtmlNodeKind.element && tree.nodes[j].name == "legend")
                return false;
    }
    if (!republishing) return false;
    // The RCDATA value is already decoded by the HTML tree parser. Do
    // not parse another DOM: apply the existing bounded tag-stripper and
    // whitespace projection, requiring serialized paragraph tags.
    enum size_t maxRepublishedBytes = 128 * 1024;
    string raw;
    for (size_t i = index + 1; i < tree.nodes.length && tree.nodes[i].parentIndex == index; ++i) {
        ref const value = tree.nodes[i];
        if (value.kind != HtmlNodeKind.text || value.text.length > maxRepublishedBytes - raw.length)
            return false;
        raw ~= value.text;
    }
    import std.algorithm.searching : find;
    if (raw.length < minSelectableTextBytes || !raw.find("<p").length ||
            !raw.find("</p>").length) return false;
    CollapsingWriter serialized;
    serialized.feed(plainTextFromStructuredData(raw));
    auto remaining = serialized.writer.bytes;
    if (remaining.length < minSelectableTextBytes) return false;
    // Require multiple source-ordered substantial visible sibling
    // paragraphs outside form/chrome/hidden/republish scopes. Matching disjoint
    // consecutive ranges bounds duplicate credit; unsuccessful searches
    // never advance the cursor. Majority coverage avoids deleting a
    // mostly unique editorial HTML editor.
    size_t checked, matched, bytes;
    size_t owner = size_t.max;
    foreach (i, ref const paragraph; tree.nodes) {
        if (paragraph.kind != HtmlNodeKind.element || paragraph.name != "p") continue;
        if (++checked > 96) break;
        if (owner != size_t.max && paragraph.parentIndex != owner) continue;
        bool visible = true;
        for (size_t p = i; p != size_t.max; p = tree.nodes[p].parentIndex) {
            ref const ancestor = tree.nodes[p];
            const documentRoot = ancestor.name == "html" || ancestor.name == "body";
            if (ancestor.name == "textarea" || ancestor.name == "form" ||
                    ancestor.name == "nav" || hiddenTag(ancestor.name) ||
                    explicitlyHidden(ancestor) || legacyHiddenMarker(ancestor) ||
                    explicitChromeContainer(ancestor) || consentModal(ancestor) ||
                    explicitConsentOverlay(ancestor) ||
                    wrapperExpansionBoundary(ancestor, false) || republishRole(ancestor) ||
                    (!documentRoot && (legacyForeignScope(ancestor) || nodeHasNegativeKeyword(ancestor)))) {
                visible = false;
                break;
            }
        }
        if (!visible) continue;
        try {
            CollapsingWriter projection;
            collectPlainSubtreeText(tree, i, endOf(tree, i), projection);
            auto body = projection.writer.bytes;
            if (body.length < 80 || body.length > 8192) continue;
            auto found = remaining.find(body);
            if (!found.length) continue;
            remaining = found[body.length .. $];
            if (owner == size_t.max) owner = paragraph.parentIndex;
            bytes += body.length;
            ++matched;
            if (matched >= 2 && bytes >= serialized.writer.bytes.length * 3 / 4)
                return true;
        } catch (HtmlMainContentOutputLimit) {
            continue;
        }
    }
    return false;
}

// Extend the existing per-tree chrome facts with one distinct bit.
// Consent and republish ownership remain independent; only the latter is
// read by the textarea selector/filter. Cap speculative duplicate checks
// per page so arbitrary tool/editor markup cannot force unbounded scans.
private enum ubyte republishConfirmed = 128;

private ubyte[] selectionChromeIndex(const ref HtmlTree tree) pure {
    auto facts = consentOverlayIndex(tree);
    size_t controls;
    foreach (i, ref const node; tree.nodes) {
        if (node.kind != HtmlNodeKind.element || node.name != "textarea") continue;
        if (++controls > 16) break;
        if (duplicatedRepublishControl(tree, i)) facts[i] |= republishConfirmed;
    }
    return facts;
}

private bool confirmedRepublishControl(const ubyte[] facts, size_t index) pure nothrow @nogc {
    return (facts[index] & republishConfirmed) != 0;
}

private bool excludedFromText(const ref HtmlTree tree, const size_t[] prevSibling,
        const size_t[] nextSibling, const ubyte[] consent, size_t index, ExtractionMode mode,
        bool discussionScope = false) pure {
    if (tree.nodes[index].name == "nav" || explicitlyHidden(tree.nodes[index]) ||
            confirmedConsentOverlay(consent, index) || confirmedRepublishControl(consent, index) ||
            explicitChromeContainer(tree.nodes[index], discussionScope)) return true;
    double keyword = keywordScoreFor(tree.nodes[index], discussionScope);
    if (keyword < 0.0) return true;
    if (keyword > 0.0) return false;
    if (mode == ExtractionMode.recall) return false;
    auto prev = prevSibling[index];
    auto next = nextSibling[index];
    if (prev == size_t.max || next == size_t.max) return false;
    if (tree.nodes[prev].kind != HtmlNodeKind.element ||
        tree.nodes[next].kind != HtmlNodeKind.element) return false;
    bool prevNegative = keywordScoreFor(tree.nodes[prev], discussionScope) < 0.0;
    bool nextNegative = keywordScoreFor(tree.nodes[next], discussionScope) < 0.0;
    return mode == ExtractionMode.precision ? (prevNegative || nextNegative) :
        (prevNegative && nextNegative);
}

// Immediate previous/next *element* sibling of every node, for
// `excludedFromText`'s sandwich rule (issue #27 Case 2). A single forward
// pass: pre-order means one node's whole subtree is a contiguous run of
// higher indices before its next sibling begins, so the last child seen so
// far for a given parent is always that child's true immediate previous
// sibling by the time the next one is reached. Only element nodes take
// part: pretty-printed whitespace between two sibling elements is its own
// intervening text node in the flat tree (e.g. "...</p>\n    <p>...", the
// exact shape between the real for-me-online.de promo <p>s), and it must
// not break "immediate sibling" into "immediate non-whitespace-text
// sibling" -- excludedFromText only ever queries an element's siblings, so
// a text node is simply skipped rather than recorded here.
private void linkSiblings(const ref HtmlTree tree, size_t[] prevSibling,
        size_t[] nextSibling) pure {
    const n = tree.nodes.length;
    prevSibling[] = size_t.max;
    nextSibling[] = size_t.max;
    auto lastChildOfParent = new size_t[n];
    lastChildOfParent[] = size_t.max;
    size_t lastRootChild = size_t.max;
    foreach (i; 0 .. n) {
        if (tree.nodes[i].kind != HtmlNodeKind.element) continue;
        auto p = tree.nodes[i].parentIndex;
        size_t* last = p == size_t.max ? &lastRootChild : &lastChildOfParent[p];
        if (*last != size_t.max) {
            nextSibling[*last] = i;
            prevSibling[i] = *last;
        }
        *last = i;
    }
}

/// Issue #517: the selected subtree as its own standalone `HtmlTree`, with
/// every descendant `excludedFromText` rejects (and that descendant's whole
/// subtree) already removed. `root` becomes index 0 with no parent; the
/// remaining nodes keep their pre-order and are re-indexed. Node contents
/// are otherwise copied unchanged, and non-visible `script`/`style`/
/// `template`/`head` descendants are kept, since every renderer already
/// skips those itself.
///
/// This is the one place the selected subtree's boilerplate exclusion is
/// applied. `.text` (`extractMainContent`) collects from this tree and
/// `.markdown` (`effects.html_main_content_markdown`) renders from it, so
/// the two outputs drop exactly the same descendants. Before this, only
/// `.text` applied the exclusion; `.markdown` rendered the raw selected
/// node, so e.g. `<nav class="nav">` inside a selected `<div>` was missing
/// from `.text` but present in `.markdown`.
HtmlTree selectedContentTree(const ref HtmlTree tree, size_t root,
        ExtractionMode mode = ExtractionMode.standard) pure {
    const n = tree.nodes.length;
    auto prevSibling = new size_t[n];
    auto nextSibling = new size_t[n];
    linkSiblings(tree, prevSibling, nextSibling);
    return selectedContentTreeWithSiblings(tree, root, mode, prevSibling, nextSibling,
        selectionChromeIndex(tree));
}

/// Additive provenance view of the exact existing pruning pass. The
/// ordinary selector does not allocate this mapping.
struct SelectedContentWithSourceNodes {
    HtmlTree tree;
    size_t[] sourceNodes;
}

SelectedContentWithSourceNodes selectedContentTreeWithSourceNodes(
        const ref HtmlTree tree, size_t root,
        ExtractionMode mode = ExtractionMode.standard) pure {
    const n = tree.nodes.length;
    auto prevSibling = new size_t[n];
    auto nextSibling = new size_t[n];
    linkSiblings(tree, prevSibling, nextSibling);
    SelectedContentWithSourceNodes result;
    result.tree = selectedContentTreeWithSiblings(tree, root, mode, prevSibling, nextSibling,
        selectionChromeIndex(tree), null, &result.sourceNodes);
    return result;
}

private HtmlTree selectedContentTreeWithSiblings(const ref HtmlTree tree, size_t root,
        ExtractionMode mode, const size_t[] prevSibling, const size_t[] nextSibling,
        const ubyte[] consent, const ubyte[] suppliedDiscussionMask = null,
        size_t[]* sourceNodes = null) pure {
    HtmlTree result;
    result.observedBytes = tree.observedBytes;
    const end = endOf(tree, root);
    const discussionMask = suppliedDiscussionMask.length ? suppliedDiscussionMask :
        (mode != ExtractionMode.precision && explicitDiscussionScope(tree.nodes[root]) ?
            discussionReplyMask(tree, root, end, consent) : null);
    // Original index -> index in `result`, for the kept nodes only.
    auto remap = new size_t[end - root];
    for (size_t i = root; i < end;) {
        ref const node = tree.nodes[i];
        if (i != root && (discussionExcluded(discussionMask, i - root) ||
                (node.kind == HtmlNodeKind.element &&
                excludedFromText(tree, prevSibling, nextSibling, consent, i, mode,
                    isDiscussionReplyPath(discussionMask, i - root))))) {
            i = endOf(tree, i);
            continue;
        }
        remap[i - root] = result.nodes.length;
        // A kept node's parent is always itself kept: excluding an element
        // skips its whole subtree above.
        size_t parent = i == root ? size_t.max : remap[node.parentIndex - root];
        result.nodes ~= HtmlNode(node.kind, parent, node.name, node.text,
            node.attributes.dup);
        if (sourceNodes !is null) (*sourceNodes) ~= i;
        ++i;
    }
    return result;
}

private bool commentSectionRootTag(string name) pure nothrow @nogc {
    foreach (tag; commentSectionRootTags) if (tag == name) return true;
    return false;
}

private bool matchesCommentSectionKeyword(const ref HtmlNode node) pure {
    auto classValue = attributeValue(node, "class");
    auto idValue = attributeValue(node, "id");
    foreach (kw; commentSectionKeywords)
        if ((classValue.length && containsCaseInsensitive(classValue, kw)) ||
            (idValue.length && containsCaseInsensitive(idValue, kw)))
            return true;
    return false;
}

// Visible text of one subtree, skipping the non-visible
// script/style/template/head descendants exactly as html_markdown.d's
// nodeText does (a bounded ancestor walk, not recursion). Also tracks each
// text node's nearest block-level ancestor (same walk, same bound) so a
// change of block ancestor between one text node and the next -- e.g. an
// `</h1>` followed by a `<p>`, or one `<li>` followed by the next -- emits
// an explicit paragraph break instead of the ordinary whitespace collapse.
// `blockAncestor` defaults to `start` itself (the subtree root) when no
// block-tag ancestor is found closer than the root, so two text nodes that
// are both direct, unwrapped children of the root (or of the same non-block
// wrapper) still group as one paragraph.
//
// No boilerplate exclusion happens here. The selected main content is
// collected from `selectedContentTree`, which has already removed what
// `excludedFromText` rejects. Comment sections are collected from the
// original tree with no exclusion at all: the sandwich rule exists to strip
// a small embedded promotional run out of an otherwise-legitimate *article*
// container (issue #27 Case 2), which has no bearing on a comment section's
// own text once the whole subtree has been identified as a comment section.
private void collectPlainSubtreeText(const ref HtmlTree tree, size_t start, size_t end,
        ref CollapsingWriter cw) pure {
    size_t lastBlockAncestor = size_t.max;
    // Issue #527 item 3: nearest `<td>`/`<th>` ancestor (size_t.max when
    // none), tracked the same bounded way as `blockAncestor` just below but
    // independently -- `td`/`th` are deliberately NOT in `blockTag` (a cell
    // is not a block boundary; two cells in the same row are still "the
    // same paragraph" for `.text` purposes), so a change of cell between
    // two text nodes that share the same block ancestor would otherwise
    // never call anything on `cw` at all, and `feed` has no whitespace
    // character of its own to fall back on when the source has none between
    // the two `<td>` tags.
    size_t lastCellAncestor = size_t.max;
    foreach (i; start + 1 .. end) {
        if (tree.nodes[i].kind != HtmlNodeKind.text) continue;
        bool hidden;
        size_t blockAncestor = start;
        bool foundBlock;
        size_t cellAncestor = size_t.max;
        for (size_t parent = tree.nodes[i].parentIndex;
             parent != start && parent != size_t.max && parent < i;
             parent = tree.nodes[parent].parentIndex) {
            if (hiddenTag(tree.nodes[parent].name)) { hidden = true; break; }
            if (!foundBlock && blockTag(tree.nodes[parent].name)) {
                blockAncestor = parent;
                foundBlock = true;
            }
            if (cellAncestor == size_t.max &&
                    (tree.nodes[parent].name == "td" || tree.nodes[parent].name == "th"))
                cellAncestor = parent;
        }
        if (hidden) continue;
        if (blockAncestor != lastBlockAncestor) cw.paragraphBreak();
        else if (cellAncestor != size_t.max && cellAncestor != lastCellAncestor)
            cw.wordBreak();
        cw.feed(tree.nodes[i].text);
        lastBlockAncestor = blockAncestor;
        lastCellAncestor = cellAncestor;
    }
}

// Issue #475: identifies and extracts comment-section text, entirely
// independent of the ordinary DOM candidate-scoring pass above (no
// interaction with `.text`/`.node`/`.score`/`.status` either way -- see
// `MainContentResult.commentsExtracted`'s doc comment). A single forward
// pre-order pass (the flat tree is already pre-order, the same invariant
// `endOf`/the sibling-linking pass above rely on): each element whose tag is
// a real block container (`commentSectionRootTags`) and whose class/id
// matches `commentSectionKeywords` becomes a comment-section root, and its
// whole subtree (`endOf`) is claimed -- a nested match inside an
// already-claimed root (e.g. `scienceblogs-de.html`'s individual
// `<div id="comment-NNNNNN">` entries inside the page's own outer
// `<div id="comments">`) is not treated as a second, separate root, since
// the outer root's own text collection already walks it. Multiple
// *sibling* (non-nested) comment sections on the same page (rare, but not
// impossible -- e.g. a "Recent Comments" sidebar widget alongside the
// post's own discussion thread) are each collected and joined with a
// paragraph break, same as separate blocks within one root.
//
// Deliberately does not share `extractMainContent`'s own 4 MiB
// `HtmlMainContentOutputLimit` invariant: that invariant exists so the
// *selected* main content is never observed as a truncated partial value.
// Comments are a supplementary, independently-identified output, and a
// single real page's comment thread growing past that bound (plausible --
// `scienceblogs-de.html`, this corpus's own largest real thread at 140
// entries, is well under it, but a highly-discussed post elsewhere would
// not be) must not turn into a hard failure that quarantines the whole
// document over a part of the page nothing else depends on. So this
// catches its own overflow and returns whatever was collected before the
// cap was hit, truncated rather than fatal -- a real, disclosed divergence
// from the main-content path's own stricter invariant, not an oversight.
private struct CommentScanResult { bool found; string text; }

private CommentScanResult collectComments(const ref HtmlTree tree) pure {
    const n = tree.nodes.length;
    CollapsingWriter cw;
    size_t claimedUntil;
    bool found;
    try {
        foreach (i; 0 .. n) {
            ref const node = tree.nodes[i];
            if (node.kind != HtmlNodeKind.element) continue;
            if (i < claimedUntil) continue;
            if (hiddenTag(node.name)) continue;
            if (!commentSectionRootTag(node.name)) continue;
            if (!matchesCommentSectionKeyword(node)) continue;
            found = true;
            auto end = endOf(tree, i);
            cw.paragraphBreak();
            collectPlainSubtreeText(tree, i, end, cw);
            claimedUntil = end;
        }
    } catch (HtmlMainContentOutputLimit) {
        // See doc comment above: truncate, never fail the whole document
        // over an oversized comment thread alone.
    }
    return CommentScanResult(found, cw.writer.bytes.idup);
}

/// Select the highest-scoring content subtree, or abstain explicitly.
///
/// One bounded bottom-up pass walks `tree.nodes` in reverse pre-order index
/// order (no recursion): because a node's descendants are always the
/// contiguous run of higher indices immediately following it, every child
/// is fully scored and has pushed its totals into its parent's accumulators
/// before that parent's own turn in the loop. Per element node this pass
/// tracks: cumulative subtree text length, cumulative link (`<a>`) text
/// length for link-density, the element's own direct text (from immediate
/// text-node children only, excluding whitespace-only text nodes so
/// pretty-printed indentation between siblings can't inflate a score), and
/// paragraph-sibling clustering (the summed non-whitespace text of direct
/// `<p>` children that individually clear `minParagraphTextBytes`). A fixed
/// tag-name table and a fixed class/id
/// keyword table add bounded bonuses/penalties -- except that a node nested
/// at any depth inside a negative-tag container (`nav`/`aside`/`footer`/
/// `header`/`form`/`button`/`figure`) never collects its own positive tag or
/// keyword bonus (`hasNegativeTagAncestor`; issue #27). The final per-node
/// score is `(ownDirectText + paragraphClusterText + clusterBonus + tagWeight
/// + keywordWeight) * (1 - linkDensity)` — link density is the strongest
/// established deterministic boilerplate signal, so it discounts everything
/// else rather than being an independent term. Once a node is selected,
/// collecting its text (`selectedContentTree`) additionally skips any `<nav>`
/// descendant (issue #517) or descendant
/// whose class/id matches a negative keyword, plus a keyword-neutral
/// descendant sandwiched directly between two such matches (`excludedFromText`;
/// issue #27) -- a boilerplate exclusion distinct from scoring itself, since
/// a large winning container can still have a small embedded promotional
/// block that never had to win a scoring contest to leak into the output.
///
/// Initial selection ranks nodes by score. Below
/// `minSelectableTextBytes`/`minSelectableScore` (each scaled by the chosen
/// `ExtractionMode` -- see that enum's own doc comment for issue #479's
/// precision/recall presets; `mode == standard` uses the two constants
/// unscaled, exactly as before this ticket), having no element candidate at
/// all, or an exact tie for the top score are each an explicit abstention
/// (`abstainedBelowThreshold`/`abstainedNoCandidate`/
/// `abstainedTie`) unless a bounded, visible, semantically eligible candidate
/// clears both floors, or tied candidates in the same scope have identical
/// retained text. Precision mode does not use these alternate candidates.
/// Otherwise the result abstains unless
/// `structuredDataFallbackText` (issue #411) recovers real schema.org JSON-LD
/// content the DOM candidate pass could never see at all (content delivered
/// only as JSON props/JSON-LD, not DOM text/elements -- see that function's
/// doc comment), in which case `abstainOrRescue` promotes the result to
/// `selectedStructuredData` instead. Only `HtmlTree`'s own bounded,
/// already-capped node data is read; this performs no parsing and makes no
/// native/native-adjacent calls (the structured-data fallback's own JSON
/// parsing is over `HtmlTree` text already captured by the same restricted
/// boundary, not a second native-adjacent call).
///
/// Throws `HtmlMainContentOutputLimit` before returning any result if the
/// selected node's (or, for `selectedStructuredData`, the recovered
/// structured-data text's) whitespace-collapsed UTF-8 text would exceed
/// 4 MiB.
///
/// `includeComments` (issue #475, default `true`, matching trafilatura's own
/// "comments on by default, `--no-comments` opts out" shape): when `true`,
/// also scans the whole document for comment-section markup
/// (`commentSectionKeywords`/`commentSectionRootTags`) and populates
/// `.commentsExtracted`/`.comments` -- a separate, identified output, never
/// merged into `.text` and never influencing which node the ordinary
/// candidate pass selects (that pass already discounted a "comment"-keyword
/// match to zero or negative before this ticket; this only adds an
/// *identity* for what was already being excluded). When `false`, comment
/// scanning does not run at all: `.commentsExtracted` stays `false` and
/// `.comments` stays empty, on every page, regardless of what markup is
/// actually present.
///
/// `mode` (issue #479, default `ExtractionMode.standard`, matching
/// trafilatura's own "no flag" default): selects one of the two real,
/// coordinated `precision`/`recall` presets described on `ExtractionMode`'s
/// own doc comment -- the selection floor and the text-collection sandwich
/// rule both scale together with the chosen preset. `standard` reproduces
/// every constant/code path this function used before this ticket exactly,
/// which is what keeps issue #411's 20/20 corpus result unaffected at the
/// default mode.
MainContentResult extractMainContent(const ref HtmlTree tree, bool includeComments = true,
        ExtractionMode mode = ExtractionMode.standard) pure {
    MainContentResult result;
    const n = tree.nodes.length;
    if (n == 0) {
        result.status = MainContentStatus.abstainedNoCandidate;
        return result;
    }
    if (includeComments) {
        auto comments = collectComments(tree);
        result.commentsExtracted = comments.found;
        result.comments = comments.text;
    }

    auto cumulativeText = new size_t[n];
    // Same subtree byte totals as `cumulativeText`, but excluding
    // whitespace-only text nodes. `cumulativeText` itself stays
    // whitespace-inclusive because link density and reported `textLength`
    // describe the true extent of a subtree's text, not just its scoring
    // signal; only the two accumulators below (which *are* the scoring
    // signal) need the whitespace-only bytes excluded.
    auto cumulativeVisibleText = new size_t[n];
    auto cumulativeLinkText = new size_t[n];
    auto ownDirectText = new size_t[n];
    auto paragraphAccum = new size_t[n];
    auto paragraphCount = new size_t[n];
    // Evidence of separated prose blocks for conservative body recovery.
    auto descendantProse = mode == ExtractionMode.precision ? null : new size_t[n];
    // A larger root containing a second semantic article can expose a
    // separate story even if that story contributes no prose evidence.
    auto descendantArticle = mode == ExtractionMode.precision ? null : new bool[n];
    // A selected root must not originate within an explicit chrome subtree.
    // Pre-order parent propagation avoids a separate ancestor walk per node.
    const consent = selectionChromeIndex(tree);
    auto inExplicitChrome = new bool[n];
    auto inHidden = new bool[n];
    auto inTextControl = new bool[n];
    bool hiddenArticle;
    foreach (i, ref const node; tree.nodes) {
        inTextControl[i] = (node.parentIndex != size_t.max && inTextControl[node.parentIndex]) ||
            (node.kind == HtmlNodeKind.element && confirmedRepublishControl(consent, i));
        inHidden[i] = (node.parentIndex != size_t.max && inHidden[node.parentIndex]) ||
            (node.kind == HtmlNodeKind.element && explicitlyHidden(node));
        if (inHidden[i] && node.kind == HtmlNodeKind.element &&
                (attributeValue(node, "itemprop") == "articleBody" ||
                    (node.name == "article" && !hasUnrelatedChromeAncestor(tree, i))))
            hiddenArticle = true;
        inExplicitChrome[i] = (node.parentIndex != size_t.max &&
            inExplicitChrome[node.parentIndex]) ||
            (node.kind == HtmlNodeKind.element &&
                (hiddenTag(node.name) || explicitChromeContainer(node) || confirmedConsentOverlay(consent, i) ||
                    siteFooterLandmark(tree, i))) ||
            inHidden[i] || inTextControl[i];
    }

    MainContentCandidate[maxMainContentCandidates] top;
    size_t topCount;
    size_t elementCandidates;
    MainContentCandidate explicitBody;
    size_t explicitBodyCount;
    MainContentCandidate explicitDiscussion;
    size_t explicitDiscussionCount;

    MainContentCandidate candidateFor(size_t i) pure {
        ref const node = tree.nodes[i];
        double clusterBonus = (paragraphCount[i] > maxParagraphClusterBonusCount ?
            maxParagraphClusterBonusCount : paragraphCount[i]) * paragraphClusterUnit;
        double ownTagWeight = tagWeightFor(node.name);
        double ownKeywordScore = keywordScoreFor(node);
        // A node nested (at any depth) inside a negative-tag container
        // never gets credit for its own positive tag/keyword match --
        // see hasNegativeTagAncestor's own comment (issue #27 Case 1).
        // The negative-tag container's own penalty and any genuinely
        // negative keyword/tag match on this node itself are untouched.
        if ((ownTagWeight > 0.0 || ownKeywordScore > 0.0) &&
                hasNegativeTagAncestor(tree, i)) {
            if (ownTagWeight > 0.0) ownTagWeight = 0.0;
            if (ownKeywordScore > 0.0) ownKeywordScore = 0.0;
        }
        double base = cast(double) ownDirectText[i] + cast(double) paragraphAccum[i] +
            clusterBonus + ownTagWeight + ownKeywordScore;
        double score = base;
        if (cumulativeText[i] > 0) {
            double density = cast(double) cumulativeLinkText[i] / cast(double) cumulativeText[i];
            if (density > 1.0) density = 1.0;
            score = base * (1.0 - density);
        }
        return MainContentCandidate(i, score, cumulativeText[i], node.name);
    }

    for (size_t i = n; i-- > 0;) {
        ref const node = tree.nodes[i];
        if (node.kind == HtmlNodeKind.text) {
            bool hidden = inHidden[i] || inTextControl[i] || (node.parentIndex != size_t.max &&
                hiddenTag(tree.nodes[node.parentIndex].name));
            cumulativeText[i] = hidden ? 0 : node.text.length;
            // A leaf text node's own raw text is known directly here (unlike
            // at an element, where cumulativeText[i] is already an
            // aggregated multi-descendant sum with no single string left to
            // inspect), so whitespace-only-ness must be decided now and
            // carried forward as a byte count.
            cumulativeVisibleText[i] = (hidden || isWhitespaceOnly(node.text)) ?
                0 : node.text.length;
        } else {
            if (node.name == "a") cumulativeLinkText[i] = cumulativeText[i];

            if (!inExplicitChrome[i]) ++elementCandidates;
            auto candidate = candidateFor(i);
            if (attributeValue(node, "itemprop") == "articleBody" &&
                    !inExplicitChrome[i]) {
                ++explicitBodyCount;
                explicitBody = candidate;
            }
            if (!inExplicitChrome[i]) {
                if (mode != ExtractionMode.precision && explicitDiscussionScope(node)) {
                    ++explicitDiscussionCount;
                    explicitDiscussion = candidate;
                }
                insertCandidate(top, topCount, result.candidatesOverflow, candidate);
            }
        }

        if (descendantProse.length && node.kind == HtmlNodeKind.element && node.name == "p" &&
                !inExplicitChrome[i] && !hasNegativeTagAncestor(tree, i) &&
                cumulativeVisibleText[i] >= minParagraphTextBytes)
            descendantProse[i] = cumulativeVisibleText[i] > cumulativeLinkText[i] ?
                cumulativeVisibleText[i] - cumulativeLinkText[i] : 0;
        if (node.parentIndex != size_t.max) {
            auto p = node.parentIndex;
            if (descendantProse.length) {
                if (node.name != "article")
                    descendantProse[p] += descendantProse[i];
                descendantArticle[p] |= !inHidden[i] &&
                    (descendantArticle[i] || node.name == "article");
            }
            cumulativeText[p] += cumulativeText[i];
            cumulativeVisibleText[p] += cumulativeVisibleText[i];
            cumulativeLinkText[p] += cumulativeLinkText[i];
            if (node.kind == HtmlNodeKind.text)
                ownDirectText[p] += cumulativeVisibleText[i];
            else if (node.name == "p" && cumulativeVisibleText[i] >= minParagraphTextBytes) {
                paragraphAccum[p] += cumulativeVisibleText[i];
                ++paragraphCount[p];
            }
        }
    }

    if (elementCandidates > maxMainContentCandidates) result.candidatesOverflow = true;
    result.candidates = top[0 .. topCount].dup;

    if (topCount == 0)
        return abstainOrRescue(tree, result, MainContentStatus.abstainedNoCandidate, !hiddenArticle, consent);

    auto best = top[0];
    auto thresholds = selectionThresholdsFor(mode);
    bool thresholdFallback;
    bool equivalentTie;
    MainContentResult unresolvedTie;
    bool uniqueTiedBodyMember;
    enum size_t maxTieTextBytes = 256 * 1024;
    if (best.score < thresholds.minScore)
        return abstainOrRescue(tree, result, MainContentStatus.abstainedBelowThreshold, !hiddenArticle, consent);
    if (best.textLength < thresholds.minTextBytes) {
        // The best short paragraph can obscure a qualifying visible
        // content container. Consider only existing bounded candidates;
        // never lower the length floor, adopt hidden text or relax precision.
        bool found;
        bool tied;
        if (mode != ExtractionMode.precision && !hiddenArticle) {
            foreach (candidate; top[0 .. topCount]) {
                if (candidate.score < thresholds.minScore) break;
                if (candidate.textLength < thresholds.minTextBytes ||
                        cumulativeLinkText[candidate.node] >= 0.15 * cumulativeText[candidate.node] ||
                        hasNegativeTagAncestor(tree, candidate.node)) continue;
                ref const node = tree.nodes[candidate.node];
                if (node.name != "article" && attributeValue(node, "itemprop") != "articleBody" &&
                        keywordScoreFor(node) <= 0.0) continue;
                if (hasNegativeKeywordContext(tree, candidate.node)) continue;
                if (!found) {
                    best = candidate;
                    found = true;
                } else if (best.score == candidate.score) {
                    tied = true;
                } else break;
            }
        }
        if (!found || tied) {
            auto previous = abstainOrRescue(tree, result, MainContentStatus.abstainedBelowThreshold, !hiddenArticle, consent);
            if (tied || mode == ExtractionMode.precision || hiddenArticle ||
                    previous.status == MainContentStatus.selectedStructuredData)
                return previous;

            // Old markup may lack every semantic body marker. Consider
            // only the existing top-16 qualifying candidates, with
            // unchanged score/length floors and independent visible prose.
            size_t[] prev, next;
            MainContentCandidate alternative;
            string alternativeText;
            foreach (candidate; top[0 .. topCount]) {
                if (candidate.score < thresholds.minScore) break;
                if (candidate.textLength < thresholds.minTextBytes ||
                        !legacyProseContainer(tree.nodes[candidate.node].name) ||
                        cumulativeLinkText[candidate.node] >= 0.15 * cumulativeText[candidate.node] ||
                        hasNegativeTagAncestor(tree, candidate.node) ||
                        hasNegativeKeywordContext(tree, candidate.node) ||
                        descendantArticle[candidate.node]) continue;
                bool chromeAncestor;
                for (size_t i = candidate.node; i != size_t.max; i = tree.nodes[i].parentIndex)
                    if (tree.nodes[i].name == "a" || wrapperExpansionBoundary(tree.nodes[i], false) ||
                            legacyHiddenMarker(tree.nodes[i]) || legacyForeignScope(tree.nodes[i])) {
                        chromeAncestor = true;
                        break;
                    }
                if (chromeAncestor) continue;
                if (alternativeText.length && candidate.score < alternative.score) break;
                if (!prev.length) {
                    prev = new size_t[n];
                    next = new size_t[n];
                    linkSiblings(tree, prev, next);
                }
                try {
                    auto retained = selectedContentTreeWithSiblings(tree, candidate.node, mode, prev, next, consent);
                    if (!legacyScopeSafe(retained)) continue;
                    CollapsingWriter text;
                    collectPlainSubtreeText(retained, 0, retained.nodes.length, text);
                    if (text.writer.bytes.length < thresholds.minTextBytes ||
                            !legacyProseCoherent(retained, text.writer.bytes.length)) continue;
                    if (alternativeText.length) return previous;  // equally plausible runner-ups
                    alternative = candidate;
                    alternativeText = text.writer.bytes.idup;
                } catch (HtmlMainContentOutputLimit) {
                    // A speculative alternate cannot invalidate explicit abstention.
                }
            }
            if (!alternativeText.length) return previous;
            result.status = MainContentStatus.selected;
            result.node = alternative.node;
            result.score = alternative.score;
            result.text = alternativeText;
            return result;
        }
        thresholdFallback = true;
    } else if (topCount >= 2 && top[1].score == best.score) {
        if (mode == ExtractionMode.precision || hiddenArticle ||
                best.textLength > maxTieTextBytes ||
                (topCount == maxMainContentCandidates && top[topCount - 1].score == best.score))
            return abstainOrRescue(tree, result, MainContentStatus.abstainedTie, !hiddenArticle, consent);
        unresolvedTie = abstainOrRescue(tree, result, MainContentStatus.abstainedTie, !hiddenArticle, consent);
        // Keep already-successful structured rescue semantics. This
        // recovery is additive for otherwise unresolved DOM score ties.
        if (unresolvedTie.status == MainContentStatus.selectedStructuredData)
            return unresolvedTie;
        equivalentTie = true;
    }

    // A unique enclosing schema.org articleBody is a stronger structural
    // signal than the winning direct-paragraph score. Require actual
    // retained text, not just unfiltered bytes, before using that signal.
    // The normal selection and speculative body candidates share the same
    // original-tree siblings; avoid rebuilding the arrays for each candidate.
    auto prevSibling = new size_t[n];
    auto nextSibling = new size_t[n];
    linkSiblings(tree, prevSibling, nextSibling);
    CollapsingWriter collapsing;
    auto content = selectedContentTreeWithSiblings(tree, best.node, mode, prevSibling, nextSibling, consent);
    collectPlainSubtreeText(content, 0, content.nodes.length, collapsing);
    if (thresholdFallback && collapsing.writer.bytes.length < thresholds.minTextBytes)
        return abstainOrRescue(tree, result, MainContentStatus.abstainedBelowThreshold, !hiddenArticle, consent);
    if (equivalentTie) {
        // Responsive/print variants can be populated with the same prose.
        // Exact retained-text equality removes a content ambiguity without
        // merging duplicates or inferring visibility from arbitrary classes.
        // Bound comparisons by the existing 16 candidates and output cap.
        if (collapsing.writer.bytes.length < thresholds.minTextBytes ||
                collapsing.writer.bytes.length > maxTieTextBytes ||
                cumulativeLinkText[best.node] >= 0.15 * cumulativeText[best.node] ||
                hasNegativeTagAncestor(tree, best.node) ||
                hasNegativeKeywordContext(tree, best.node))
            return unresolvedTie;
        const explicitBodyEnd = explicitBodyCount == 1 ? endOf(tree, explicitBody.node) : 0;
        bool explicitBodyMember(size_t i) pure {
            return explicitBodyCount == 1 && i >= explicitBody.node && i < explicitBodyEnd;
        }
        size_t semanticArticle(size_t i) pure {
            for (; i != size_t.max; i = tree.nodes[i].parentIndex)
                if (tree.nodes[i].name == "article" || startsMicrodataScope(tree.nodes[i])) return i;
            return size_t.max;
        }
        const firstArticle = semanticArticle(best.node);
        size_t commonRoot = best.node;
        size_t bodyMembers = explicitBodyMember(best.node) ? 1 : 0;
        foreach (candidate; top[1 .. topCount]) {
            if (candidate.score != best.score) break;
            if (candidate.textLength < thresholds.minTextBytes ||
                    candidate.textLength > maxTieTextBytes ||
                    cumulativeLinkText[candidate.node] >= 0.15 * cumulativeText[candidate.node] ||
                    hasNegativeTagAncestor(tree, candidate.node) ||
                    hasNegativeKeywordContext(tree, candidate.node) ||
                    semanticArticle(candidate.node) != firstArticle)
                return unresolvedTie;
            // In pre-order each parent index is smaller than its child.
            // Find a common enclosing container, not unrelated page roots.
            size_t otherAncestor = candidate.node;
            while (commonRoot != otherAncestor && commonRoot != size_t.max && otherAncestor != size_t.max) {
                if (commonRoot > otherAncestor) commonRoot = tree.nodes[commonRoot].parentIndex;
                else otherAncestor = tree.nodes[otherAncestor].parentIndex;
            }
            if (commonRoot == size_t.max || otherAncestor == size_t.max ||
                    tree.nodes[commonRoot].name == "body" || tree.nodes[commonRoot].name == "html")
                return unresolvedTie;
            CollapsingWriter other;
            try {
                auto duplicate = selectedContentTreeWithSiblings(tree, candidate.node, mode,
                    prevSibling, nextSibling, consent);
                collectPlainSubtreeText(duplicate, 0, duplicate.nodes.length, other);
                if (!equivalentRetainedStructure(content, duplicate)) return unresolvedTie;
            } catch (HtmlMainContentOutputLimit) {
                return unresolvedTie;
            }
            if (other.writer.bytes != collapsing.writer.bytes)
                return unresolvedTie;
            const preferred = explicitBodyMember(candidate.node);
            if (preferred) ++bodyMembers;
            const currentPreferred = explicitBodyMember(best.node);
            if ((preferred && !currentPreferred) ||
                    (preferred == currentPreferred && candidate.node < best.node))
                best = candidate;
        }
        // A larger body must not reunite two copies whose equality was
        // the only basis for resolving the original score tie.
        uniqueTiedBodyMember = bodyMembers == 1;
    }
    const bodyRoot = explicitBody.node;
    if ((!equivalentTie || uniqueTiedBodyMember) &&
            mode != ExtractionMode.precision && explicitBodyCount == 1 &&
            bodyRoot < best.node && best.node < endOf(tree, bodyRoot) &&
            cumulativeVisibleText[bodyRoot] > 1.25 * cumulativeVisibleText[best.node] &&
            cumulativeLinkText[bodyRoot] < 0.2 * cumulativeText[bodyRoot]) {
        CollapsingWriter bodyText;
        auto body = selectedContentTreeWithSiblings(tree, bodyRoot, mode, prevSibling, nextSibling, consent);
        collectPlainSubtreeText(body, 0, body.nodes.length, bodyText);
        bool distinctExpansion = true;
        if (equivalentTie) {
            import std.algorithm.searching : find;
            auto first = bodyText.writer.bytes.find(collapsing.writer.bytes);
            // If the body reintroduces an identical copy omitted by the
            // tied-root decision, keep the single verified copy instead.
            distinctExpansion = first.length &&
                !first[collapsing.writer.bytes.length .. $].find(collapsing.writer.bytes).length;
        }
        if (distinctExpansion && bodyText.writer.bytes.length >= thresholds.minTextBytes &&
                bodyText.writer.bytes.length > 1.25 * collapsing.writer.bytes.length) {
            best = explicitBody;
            collapsing = bodyText;
        }
    }

    // An ordinary paragraph score can isolate the first post of a
    // semantically identified forum discussion. Promote only within the
    // unique explicit scope containing that winner and actual typed replies.
    const discussionRoot = explicitDiscussion.node;
    if (!equivalentTie && mode != ExtractionMode.precision && explicitDiscussionCount == 1 &&
            discussionRoot < best.node && best.node < endOf(tree, discussionRoot) &&
            cumulativeLinkText[discussionRoot] < 0.25 * cumulativeText[discussionRoot]) {
        auto replyMask = discussionReplyMask(tree, discussionRoot, endOf(tree, discussionRoot), consent);
        bool retainsWinner = replyMask.length != 0;
        for (size_t i = best.node; retainsWinner && i != discussionRoot;
                i = tree.nodes[i].parentIndex)
            if (discussionExcluded(replyMask, i - discussionRoot) ||
                    excludedFromText(tree, prevSibling, nextSibling, consent, i, mode,
                    isDiscussionReplyPath(replyMask, i - discussionRoot)))
                retainsWinner = false;
        if (retainsWinner) {
            try {
                CollapsingWriter threadText;
                auto thread = selectedContentTreeWithSiblings(tree, discussionRoot, mode,
                    prevSibling, nextSibling, consent, replyMask);
                collectPlainSubtreeText(thread, 0, thread.nodes.length, threadText);
                if (threadText.writer.bytes.length > 1.25 * collapsing.writer.bytes.length) {
                    best = explicitDiscussion;
                    collapsing = threadText;
                }
            } catch (HtmlMainContentOutputLimit) {
                // A speculative expansion must not erase the bounded winner.
            }
        }
    }

    // Some CMSs represent editorial paragraphs with ordinary div/span
    // siblings in an explicit article-prose wrapper. Recover only the
    // nearest such body, with actual retained independent prose evidence.
    bool semanticWrapperPromoted;
    if (!equivalentTie && mode != ExtractionMode.precision && explicitBodyCount == 0 &&
            explicitDiscussionCount == 0 && !explicitProseWrapper(tree.nodes[best.node])) {
        size_t wrapper = size_t.max;
        for (size_t i = tree.nodes[best.node].parentIndex; i != size_t.max;
                i = tree.nodes[i].parentIndex) {
            if (descendantArticle[i] || tagWeightFor(tree.nodes[i].name) < 0.0 ||
                    keywordScoreFor(tree.nodes[i]) < 0.0 ||
                    startsMicrodataScope(tree.nodes[i]) || tree.nodes[i].name == "article")
                break;
            if (explicitProseWrapper(tree.nodes[i])) { wrapper = i; break; }
        }
        bool wrapperRoleChrome;
        if (wrapper != size_t.max)
            for (size_t i = wrapper; i != size_t.max; i = tree.nodes[i].parentIndex)
                if (wrapperExpansionBoundary(tree.nodes[i], false)) {
                    wrapperRoleChrome = true;
                    break;
                }
        if (wrapper != size_t.max && !wrapperRoleChrome && !hasNegativeKeywordContext(tree, wrapper) &&
                cumulativeVisibleText[wrapper] >= cumulativeVisibleText[best.node] + minSelectableTextBytes &&
                cumulativeLinkText[wrapper] < 0.15 * cumulativeText[wrapper]) {
            bool retainsWinner = true;
            for (size_t i = best.node; i != wrapper; i = tree.nodes[i].parentIndex)
                if (excludedFromText(tree, prevSibling, nextSibling, consent, i, mode)) {
                    retainsWinner = false;
                    break;
                }
            // A separately marked prose wrapper outside the original
            // winner may represent an independent article or lesson.
            // Only an enclosing nearest wrapper owns the winning prose;
            // do not infer sibling wrapper ownership from a class match.
            if (retainsWinner) {
                const winnerEnd = endOf(tree, best.node);
                foreach (i; wrapper + 1 .. endOf(tree, wrapper)) {
                    if ((i >= best.node && i < winnerEnd) || inExplicitChrome[i] ||
                            !explicitProseWrapper(tree.nodes[i])) continue;
                    bool retained = true;
                    for (size_t j = i; j != wrapper; j = tree.nodes[j].parentIndex)
                        if (excludedFromText(tree, prevSibling, nextSibling, consent, j, mode)) {
                            retained = false;
                            break;
                        }
                    if (retained) {
                        retainsWinner = false;
                        break;
                    }
                }
            }
            if (retainsWinner) {
                try {
                    auto body = selectedContentTreeWithSiblings(tree, wrapper, mode, prevSibling, nextSibling, consent);
                    bool unsafeExpansion;
                    foreach (ref node; body.nodes[1 .. $]) {
                        if (node.kind != HtmlNodeKind.element) continue;
                        // If the ordinary filter retains a mixed positive
                        // and negative class, do not broaden into it.
                        // New descendants under structural chrome must
                        // not leak merely because they supplied no evidence.
                        // Figure/caption is editorial structure, not chrome.
                        if (promotionStructuralBoundary(node) ||
                                (startsMicrodataScope(node) && !schemaItem(node, "Person") &&
                                    !schemaItem(node, "ImageObject"))) {
                            unsafeExpansion = true;
                            break;
                        }
                    }
                    CollapsingWriter bodyText;
                    if (!unsafeExpansion) collectPlainSubtreeText(body, 0, body.nodes.length, bodyText);
                    if (bodyText.writer.bytes.length > 1.25 * collapsing.writer.bytes.length &&
                            bodyText.writer.bytes.length >= collapsing.writer.bytes.length + minSelectableTextBytes) {
                        const originalProse = retainedProseBytes(content);
                        // Unstructured direct text of the outer wrapper can be
                        // dates, stand-alone share controls, or attribution.
                        // Require independently nested editorial blocks.
                        const bodyProse = retainedProseBytes(body, true);
                        import std.algorithm.searching : find;
                        auto retained = bodyText.writer.bytes.find(collapsing.writer.bytes);
                        if (bodyProse >= originalProse &&
                                bodyProse - originalProse >= 0.7 *
                                    (bodyText.writer.bytes.length - collapsing.writer.bytes.length) &&
                                retained.length &&
                                !retained[collapsing.writer.bytes.length .. $].find(collapsing.writer.bytes).length) {
                            best = candidateFor(wrapper);
                            collapsing = bodyText;
                            semanticWrapperPromoted = true;
                        }
                    }
                } catch (HtmlMainContentOutputLimit) {
                    // Keep the original bounded winner.
                }
            }
        }
    }

    // A strong paragraph may win even when sibling wrappers contain the
    // rest of a semantic article. Promote only within the enclosing article,
    // when the extra visible bytes consist mostly of independent prose.
    if (!semanticWrapperPromoted && !equivalentTie && mode != ExtractionMode.precision &&
            explicitBodyCount == 0 && !explicitDiscussionScope(tree.nodes[best.node])) {
        size_t articleRoot = size_t.max;
        for (size_t i = best.node; i != size_t.max; i = tree.nodes[i].parentIndex)
            if (tree.nodes[i].name == "article") { articleRoot = i; break; }
        if (articleRoot != size_t.max) {
            size_t promoted = best.node;
            for (size_t i = tree.nodes[best.node].parentIndex;
                    i != size_t.max && i >= articleRoot; i = tree.nodes[i].parentIndex) {
                // Do not cross a negatively scored ancestor whose subtree
                // could be pruned by the shared retained-tree filter.
                if (descendantArticle[i] || tagWeightFor(tree.nodes[i].name) < 0.0 ||
                        keywordScoreFor(tree.nodes[i]) < 0.0)
                    break;
                const extra = cumulativeVisibleText[i] - cumulativeVisibleText[best.node];
                const moreProse = descendantProse[i] >= descendantProse[best.node] ?
                    descendantProse[i] - descendantProse[best.node] : 0;
                if (extra >= minSelectableTextBytes &&
                        moreProse >= 0.7 * extra &&
                        cumulativeLinkText[i] < 0.15 * cumulativeText[i])
                    promoted = i;
                if (i == articleRoot) break;
            }
            if (promoted != best.node) {
                // A root that wins independently is exempt from the normal
                // subtree filter. Verify it remains present when it becomes
                // a descendant, including the mode-specific sandwich rule.
                bool retainsWinner = true;
                for (size_t i = best.node; i != promoted; i = tree.nodes[i].parentIndex)
                    if (excludedFromText(tree, prevSibling, nextSibling, consent, i, mode)) {
                        retainsWinner = false;
                        break;
                    }
                if (retainsWinner) {
                    try {
                        auto body = selectedContentTreeWithSiblings(tree, promoted, mode, prevSibling, nextSibling, consent);
                        CollapsingWriter bodyText;
                        collectPlainSubtreeText(body, 0, body.nodes.length, bodyText);
                        if (bodyText.writer.bytes.length > 1.25 * collapsing.writer.bytes.length) {
                            best = candidateFor(promoted);
                            collapsing = bodyText;
                        }
                    } catch (HtmlMainContentOutputLimit) {
                        // A speculative expansion must not invalidate the
                        // already-selected bounded paragraph/subtree.
                    }
                }
            }
        }
    }

    // Documentation frequently has independently headed sibling sections
    // with examples. Recover within one explicit landmark only; a generic
    // main element, a long list, or links alone cannot trigger promotion.
    if (!equivalentTie && !semanticWrapperPromoted && mode != ExtractionMode.precision &&
            explicitBodyCount == 0 && explicitDiscussionCount == 0 && collapsing.writer.bytes.length) {
        size_t landmark = size_t.max;
        bool independentWinner;
        for (size_t i = best.node; i != size_t.max; i = tree.nodes[i].parentIndex) {
            ref const node = tree.nodes[i];
            if (node.name == "article" || attributeValue(node, "itemprop") == "articleBody" ||
                    explicitProseWrapper(node) || startsMicrodataScope(node) ||
                    wrapperExpansionBoundary(node) || nodeHasNegativeKeyword(node)) {
                independentWinner = true;
                break;
            }
            if (mainLandmark(node)) { landmark = i; break; }
        }
        if (!independentWinner && landmark != size_t.max && landmark != best.node) {
            size_t landmarks;
            foreach (i, ref const node; tree.nodes)
                if (node.kind == HtmlNodeKind.element && mainLandmark(node) && !inExplicitChrome[i])
                    ++landmarks;
            if (landmarks == 1) {
                // Only the highest four plausible ancestors are materialized.
                // The parent-chain walk itself is bounded by the HTML tree.
                size_t[4] candidates;
                size_t count;
                for (size_t i = tree.nodes[best.node].parentIndex; i != size_t.max;
                        i = tree.nodes[i].parentIndex) {
                    ref const node = tree.nodes[i];
                    if (descendantArticle[i] || tagWeightFor(node.name) < 0.0 ||
                            nodeHasNegativeKeyword(node) || wrapperExpansionBoundary(node) ||
                            startsMicrodataScope(node) || explicitProseWrapper(node)) break;
                    if ((node.name == "div" || node.name == "section" || mainLandmark(node)) &&
                            cumulativeVisibleText[i] >= cumulativeVisibleText[best.node] + minSelectableTextBytes &&
                            cumulativeLinkText[i] < 0.2 * cumulativeText[i]) {
                        if (count == candidates.length) {
                            foreach (j; 1 .. count) candidates[j - 1] = candidates[j];
                            --count;
                        }
                        candidates[count++] = i;
                    }
                    if (i == landmark) break;
                }
                if (count) {
                    auto currentTree = selectedContentTreeWithSiblings(tree, best.node, mode, prevSibling, nextSibling, consent);
                    const currentEvidence = documentationEvidence(currentTree);
                    for (; count && !currentEvidence.foreignScope; --count) {
                        const candidate = candidates[count - 1];
                        bool retainsWinner = true;
                        for (size_t i = best.node; i != candidate; i = tree.nodes[i].parentIndex)
                            if (excludedFromText(tree, prevSibling, nextSibling, consent, i, mode)) {
                                retainsWinner = false;
                                break;
                            }
                        if (!retainsWinner) continue;
                        try {
                            auto body = selectedContentTreeWithSiblings(tree, candidate, mode, prevSibling, nextSibling, consent);
                            const evidence = documentationEvidence(body);
                            if (evidence.foreignScope || evidence.headings < 3 ||
                                    evidence.headings < currentEvidence.headings + 2 || evidence.paragraphs < 2 ||
                                    (!evidence.pre && !(evidence.definitions && evidence.code >= 3)))
                                continue;
                            CollapsingWriter bodyText;
                            collectPlainSubtreeText(body, 0, body.nodes.length, bodyText);
                            if (bodyText.writer.bytes.length < 1.35 * collapsing.writer.bytes.length ||
                                    bodyText.writer.bytes.length < collapsing.writer.bytes.length + minSelectableTextBytes)
                                continue;
                            import std.algorithm.searching : find;
                            auto retained = bodyText.writer.bytes.find(collapsing.writer.bytes);
                            if (!retained.length ||
                                    retained[collapsing.writer.bytes.length .. $].find(collapsing.writer.bytes).length)
                                continue;
                            best = candidateFor(candidate);
                            collapsing = bodyText;
                            break;
                        } catch (HtmlMainContentOutputLimit) {
                            // Preserve the existing bounded winner.
                        }
                    }
                }
            }
        }
    }

    if (collapsing.writer.bytes.length == 0)
        return abstainOrRescue(tree, result, MainContentStatus.abstainedBelowThreshold, !hiddenArticle, consent);
    result.status = MainContentStatus.selected;
    result.node = best.node;
    result.score = best.score;
    result.text = collapsing.writer.bytes.idup;
    return result;
}

unittest {
    // Hand-built trees exercise the scoring/selection/abstention rules
    // directly, independent of the native HTML parser.
    HtmlTree empty;
    auto emptyResult = extractMainContent(empty);
    assert(emptyResult.status == MainContentStatus.abstainedNoCandidate);
    assert(emptyResult.node == size_t.max);

    // <article><p>...long enough paragraph text to clear both floors...</p></article>
    string longParagraph;
    foreach (_; 0 .. 25) longParagraph ~= "Article body sentence. ";
    HtmlTree article;
    article.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "article", null, null),
        HtmlNode(HtmlNodeKind.element, 0, "p", null, null),
        HtmlNode(HtmlNodeKind.text, 1, null, longParagraph),
    ];
    auto selected = extractMainContent(article);
    assert(selected.status == MainContentStatus.selected);
    assert(selected.node == 0, "the article wrapper, not the lone p, should win");
    assert(selected.text.length > 0 && selected.text[0] != ' ' &&
        selected.text[$ - 1] != ' ', "collapsed text has no leading/trailing space");

    // A nav-only tree with no real content abstains for lack of a candidate
    // that clears the floor (short nav text, negative tag/keyword weight).
    HtmlTree nav;
    nav.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "nav", null, null),
        HtmlNode(HtmlNodeKind.text, 0, null, "Home About Contact"),
    ];
    auto navResult = extractMainContent(nav);
    assert(navResult.status == MainContentStatus.abstainedBelowThreshold);

    // Two structurally identical article blocks tie for the top score.
    HtmlTree tie;
    tie.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "article", null, null),
        HtmlNode(HtmlNodeKind.element, 0, "p", null, null),
        HtmlNode(HtmlNodeKind.text, 1, null, longParagraph),
        HtmlNode(HtmlNodeKind.element, size_t.max, "article", null, null),
        HtmlNode(HtmlNodeKind.element, 3, "p", null, null),
        HtmlNode(HtmlNodeKind.text, 4, null, longParagraph),
    ];
    auto tieResult = extractMainContent(tie);
    assert(tieResult.status == MainContentStatus.abstainedTie);

    // The output cap throws before any partial text is observable.
    auto longText = new char[maxMainContentTextBytes + 1];
    longText[] = 'x';
    HtmlTree oversized;
    oversized.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "article", null, null),
        HtmlNode(HtmlNodeKind.text, 0, null, cast(string) longText.idup),
    ];
    bool rejected;
    try extractMainContent(oversized);
    catch (HtmlMainContentOutputLimit) rejected = true;
    assert(rejected, "output cap did not reject expansion");

    // script/style content never contributes to scoring or extracted text.
    HtmlTree scripted;
    scripted.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "article", null, null),
        HtmlNode(HtmlNodeKind.element, 0, "p", null, null),
        HtmlNode(HtmlNodeKind.text, 1, null, longParagraph),
        HtmlNode(HtmlNodeKind.element, 0, "script", null, null),
        HtmlNode(HtmlNodeKind.text, 3, null, "var secretPayload = 1;"),
    ];
    auto scriptedResult = extractMainContent(scripted);
    assert(scriptedResult.status == MainContentStatus.selected);
    import std.algorithm.searching : canFind;
    assert(!scriptedResult.text.canFind("secretPayload"), "hidden script text leaked");

    // Regression for issue #309: a <select> with many <option> children
    // separated only by pretty-printed indentation/newline whitespace (the
    // exact france.attac.org country-picker shape that outscored a real
    // article by ~30x) must not accumulate any of that whitespace into its
    // score. Each of the 6 whitespace runs below is 200 bytes -- 1200 bytes
    // total, comfortably more than the real article/p's few-hundred-byte
    // scores would be if whitespace were still (wrongly) counted.
    string wsChunk;
    foreach (_; 0 .. 40) wsChunk ~= "\n    "; // 40 * 5 bytes = 200 bytes, all whitespace
    HtmlNode[] whitespaceHeavy;
    whitespaceHeavy ~= HtmlNode(HtmlNodeKind.element, size_t.max, "select", null, null);
    enum optionCount = 5;
    foreach (_; 0 .. optionCount) {
        whitespaceHeavy ~= HtmlNode(HtmlNodeKind.text, 0, null, wsChunk);
        whitespaceHeavy ~= HtmlNode(HtmlNodeKind.element, 0, "option", null, null);
    }
    whitespaceHeavy ~= HtmlNode(HtmlNodeKind.text, 0, null, wsChunk);
    size_t articleIndex = whitespaceHeavy.length;
    whitespaceHeavy ~= HtmlNode(HtmlNodeKind.element, size_t.max, "article", null, null);
    whitespaceHeavy ~= HtmlNode(HtmlNodeKind.element, articleIndex, "p", null, null);
    whitespaceHeavy ~= HtmlNode(HtmlNodeKind.text, articleIndex + 1, null, longParagraph);

    HtmlTree whitespaceVsArticle;
    whitespaceVsArticle.nodes = whitespaceHeavy;
    auto whitespaceResult = extractMainContent(whitespaceVsArticle);
    assert(whitespaceResult.status == MainContentStatus.selected);
    assert(whitespaceResult.node == articleIndex,
        "whitespace-only <option> siblings must not outscore the real article");

    bool foundSelectCandidate;
    double selectScore;
    foreach (candidate; whitespaceResult.candidates)
        if (candidate.node == 0) { foundSelectCandidate = true; selectScore = candidate.score; }
    assert(foundSelectCandidate, "the <select> should still be a scored candidate");
    assert(selectScore < 50.0,
        "whitespace-only text must not inflate the <select>'s score (was pure formatting)");
}

// Issue #335 Slice 1: block-level boundaries in the selected subtree must
// produce an explicit paragraph break ("\n\n") in `.text` instead of
// collapsing to an ordinary single space, while scoring/selection itself
// (which candidate wins, and why) stays exactly as tested above.
unittest {
    string longParagraph;
    foreach (_; 0 .. 25) longParagraph ~= "Article body sentence. ";
    // `CollapsingWriter` never flushes a trailing pending space with nothing
    // after it, so a lone paragraph's own trailing space never appears in
    // `.text` either -- this is the same content minus that final space.
    string paragraph = longParagraph[0 .. $ - 1];

    // The ticket's own cited repro, verbatim: a heading immediately followed
    // by a paragraph must land on separate lines in the final output.
    HtmlTree headingThenParagraph;
    headingThenParagraph.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "article", null,
            [HtmlAttribute("class", "content")]),
        HtmlNode(HtmlNodeKind.element, 0, "h1", null, null),
        HtmlNode(HtmlNodeKind.text, 1, null, "Field notes from the delta survey"),
        HtmlNode(HtmlNodeKind.element, 0, "p", null, null),
        HtmlNode(HtmlNodeKind.text, 3, null,
            "The survey team spent three weeks mapping the river delta's shifting " ~
            "sandbars, recording water depth every two hundred meters along six " ~
            "transects. The main channel has migrated nearly forty meters east " ~
            "since the last survey."),
    ];
    auto headingResult = extractMainContent(headingThenParagraph);
    assert(headingResult.status == MainContentStatus.selected);
    assert(headingResult.node == 0, "the article wrapper should win, same as other fixtures");
    assert(headingResult.text ==
        "Field notes from the delta survey\n\n" ~
        "The survey team spent three weeks mapping the river delta's shifting " ~
        "sandbars, recording water depth every two hundred meters along six " ~
        "transects. The main channel has migrated nearly forty meters east " ~
        "since the last survey.",
        "heading and following paragraph must land on separate lines");

    // paragraph-then-paragraph: a plain <p><p> boundary also gets a break.
    HtmlTree paragraphThenParagraph;
    paragraphThenParagraph.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "article", null,
            [HtmlAttribute("class", "content")]),
        HtmlNode(HtmlNodeKind.element, 0, "p", null, null),
        HtmlNode(HtmlNodeKind.text, 1, null, longParagraph),
        HtmlNode(HtmlNodeKind.element, 0, "p", null, null),
        HtmlNode(HtmlNodeKind.text, 3, null, longParagraph),
    ];
    auto ppResult = extractMainContent(paragraphThenParagraph);
    assert(ppResult.status == MainContentStatus.selected);
    assert(ppResult.node == 0);
    assert(ppResult.text == paragraph ~ "\n\n" ~ paragraph,
        "two sibling <p>s must be separated by exactly one blank line");

    // Nested block elements: each <li> is its own block, so consecutive
    // items break, and the following sibling <p> also breaks from the list.
    HtmlTree listItems;
    listItems.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "article", null,
            [HtmlAttribute("class", "content")]),
        HtmlNode(HtmlNodeKind.element, 0, "ul", null, null),
        HtmlNode(HtmlNodeKind.element, 1, "li", null, null),
        HtmlNode(HtmlNodeKind.text, 2, null, "First item"),
        HtmlNode(HtmlNodeKind.element, 1, "li", null, null),
        HtmlNode(HtmlNodeKind.text, 4, null, "Second item"),
        HtmlNode(HtmlNodeKind.element, 0, "p", null, null),
        HtmlNode(HtmlNodeKind.text, 6, null, longParagraph),
    ];
    auto listResult = extractMainContent(listItems);
    assert(listResult.status == MainContentStatus.selected);
    assert(listResult.node == 0);
    assert(listResult.text == "First item\n\nSecond item\n\n" ~ paragraph,
        "nested <li>s and the following <p> must each be their own paragraph");

    // A <div> boundary also breaks, same as the other block tags.
    HtmlTree divBoundary;
    divBoundary.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "article", null,
            [HtmlAttribute("class", "content")]),
        HtmlNode(HtmlNodeKind.element, 0, "div", null, null),
        HtmlNode(HtmlNodeKind.text, 1, null, "Notice inside a div."),
        HtmlNode(HtmlNodeKind.element, 0, "p", null, null),
        HtmlNode(HtmlNodeKind.text, 3, null, longParagraph),
    ];
    auto divResult = extractMainContent(divBoundary);
    assert(divResult.status == MainContentStatus.selected);
    assert(divResult.node == 0);
    assert(divResult.text == "Notice inside a div.\n\n" ~ paragraph,
        "a <div> boundary must break the same as other block tags");

    // Issue #527 item 3: adjacent `<td>` cells with no whitespace text
    // between their tags in the source (this ticket's own repro shape)
    // must not glue into one run -- `<td>`/`<th>` are deliberately not
    // block tags (a real "\n\n" break inside a table row would be wrong),
    // but a single collapsed space at the cell boundary is required, same
    // as #516's own "missing separator becomes one space" fix one
    // structural level up.
    HtmlTree tableCells;
    tableCells.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "article", null,
            [HtmlAttribute("class", "content")]),
        HtmlNode(HtmlNodeKind.element, 0, "p", null, null),
        HtmlNode(HtmlNodeKind.text, 1, null, longParagraph),
        HtmlNode(HtmlNodeKind.element, 0, "table", null, null),
        HtmlNode(HtmlNodeKind.element, 3, "tr", null, null),
        HtmlNode(HtmlNodeKind.element, 4, "td", null, null),
        HtmlNode(HtmlNodeKind.text, 5, null, "cell one"),
        HtmlNode(HtmlNodeKind.element, 4, "td", null, null),
        HtmlNode(HtmlNodeKind.text, 7, null, "cell two"),
    ];
    auto tableCellsResult = extractMainContent(tableCells);
    assert(tableCellsResult.status == MainContentStatus.selected);
    assert(tableCellsResult.node == 0);
    assert(tableCellsResult.text == paragraph ~ "\n\ncell one cell two",
        "adjacent <td> cells with no whitespace between their tags in the " ~
        "source must not glue into one word (\"cell onecell two\"): " ~
        tableCellsResult.text);

    // Edge case: a whitespace-only block sandwiched between two real ones
    // (e.g. pretty-printed indentation living directly in a <div>) must not
    // produce a double blank line, and the very first/last block must never
    // produce a leading/trailing blank line.
    HtmlTree blankBoundary;
    blankBoundary.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "article", null,
            [HtmlAttribute("class", "content")]),
        HtmlNode(HtmlNodeKind.element, 0, "p", null, null),
        HtmlNode(HtmlNodeKind.text, 1, null, longParagraph),
        HtmlNode(HtmlNodeKind.element, 0, "div", null, null),
        HtmlNode(HtmlNodeKind.text, 3, null, "   \n   "),
        HtmlNode(HtmlNodeKind.element, 0, "p", null, null),
        HtmlNode(HtmlNodeKind.text, 5, null, longParagraph),
    ];
    auto blankResult = extractMainContent(blankBoundary);
    assert(blankResult.status == MainContentStatus.selected);
    assert(blankResult.node == 0);
    assert(blankResult.text == paragraph ~ "\n\n" ~ paragraph,
        "a whitespace-only block between two real ones must not double the blank line, " ~
        "and there must be no leading/trailing blank line either");
}

// Issue #411: the structured-data (JSON-LD) fallback. www-homify-de.html's
// own real shape -- a chrome-only DOM (here reduced to a bare abstaining
// `<nav>`) plus a `<script type="application/ld+json">` schema.org `HowTo`
// carrying the page's real content as `step[].itemListElement.text` -- must
// be rescued into `selectedStructuredData` rather than left quarantined.
unittest {
    import std.algorithm.searching : canFind;

    string longParagraph;
    foreach (_; 0 .. 25) longParagraph ~= "Article body sentence. ";

    HtmlTree structuredOnly;
    structuredOnly.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "nav", null, null),
        HtmlNode(HtmlNodeKind.text, 0, null, "Home About Contact"),
        HtmlNode(HtmlNodeKind.element, size_t.max, "script", null,
            [HtmlAttribute("type", "application/ld+json")]),
        HtmlNode(HtmlNodeKind.text, 2, null,
            `{"@type":"HowTo","step":[{"@type":"HowToStep","itemListElement":` ~
            `{"@type":"HowToDirection","text":"<p>` ~ longParagraph ~ `</p>"}}]}`),
    ];
    auto structuredResult = extractMainContent(structuredOnly);
    assert(structuredResult.status == MainContentStatus.selectedStructuredData,
        "real JSON-LD content behind an abstaining DOM must be rescued");
    assert(structuredResult.node == size_t.max,
        "structured-data text has no corresponding tree node");
    assert(structuredResult.score == 0.0,
        "structured-data text has no corresponding candidate score");
    assert(structuredResult.text.canFind("Article body sentence."),
        "the HowTo step's own text must reach the final output");
    assert(!structuredResult.text.canFind("<p>") && !structuredResult.text.canFind("</p>"),
        "embedded HTML markup inside the JSON string must be stripped");

    // Multiple steps become multiple paragraphs, same "\n\n" separator the
    // ordinary DOM path already uses (Issue #335 Slice 1).
    HtmlTree twoSteps;
    twoSteps.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "script", null,
            [HtmlAttribute("type", "application/ld+json")]),
        HtmlNode(HtmlNodeKind.text, 0, null,
            `{"@type":"HowTo","step":[` ~
            `{"itemListElement":{"text":"<p>` ~ longParagraph ~ `</p>"}},` ~
            `{"itemListElement":{"text":"<p>` ~ longParagraph ~ `</p>"}}]}`),
    ];
    auto twoStepResult = extractMainContent(twoSteps);
    assert(twoStepResult.status == MainContentStatus.selectedStructuredData);
    // trim() mirrors CollapsingWriter never emitting a trailing pending space.
    string trimmedParagraph = longParagraph[0 .. $ - 1];
    assert(twoStepResult.text == trimmedParagraph ~ "\n\n" ~ trimmedParagraph);

    // A real `&nbsp;` character reference (the one actually observed in
    // www-homify-de.html's own ld+json text) decodes to U+00A0 -- a
    // whitespace character `CollapsingWriter` then collapses like any other
    // (same as the ordinary DOM path already does for real whitespace), so
    // the observable effect is an ordinary single space between the
    // surrounding real words, never literal "&nbsp;" text.
    HtmlTree entityCase;
    entityCase.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "script", null,
            [HtmlAttribute("type", "application/ld+json")]),
        HtmlNode(HtmlNodeKind.text, 0, null,
            `{"@type":"HowTo","step":[{"itemListElement":{"text":"<p>` ~
            longParagraph ~ `passt?&nbsp;danach geht es weiter.</p>"}}]}`),
    ];
    auto entityResult = extractMainContent(entityCase);
    assert(entityResult.status == MainContentStatus.selectedStructuredData);
    assert(entityResult.text.canFind("passt? danach"),
        "a real named character reference must decode, not survive as literal text");
    assert(!entityResult.text.canFind("&nbsp;"));

    // Too little recovered text must not override a genuine abstention --
    // same floor (`minSelectableTextBytes`) an ordinary DOM candidate must
    // clear, per this function's own doc comment.
    HtmlTree tooShort;
    tooShort.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "nav", null, null),
        HtmlNode(HtmlNodeKind.text, 0, null, "Home About Contact"),
        HtmlNode(HtmlNodeKind.element, size_t.max, "script", null,
            [HtmlAttribute("type", "application/ld+json")]),
        HtmlNode(HtmlNodeKind.text, 2, null,
            `{"@type":"Article","articleBody":"Too short."}`),
    ];
    auto tooShortResult = extractMainContent(tooShort);
    assert(tooShortResult.status == MainContentStatus.abstainedBelowThreshold,
        "a trivial ld+json blob must not override a genuine abstention");
    assert(tooShortResult.text.length == 0);

    // Malformed JSON syntax is skipped (this one block only), never fatal:
    // the document still abstains normally rather than throwing.
    HtmlTree malformed;
    malformed.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "nav", null, null),
        HtmlNode(HtmlNodeKind.text, 0, null, "Home About Contact"),
        HtmlNode(HtmlNodeKind.element, size_t.max, "script", null,
            [HtmlAttribute("type", "application/ld+json")]),
        HtmlNode(HtmlNodeKind.text, 2, null, `{not valid json at all`),
    ];
    auto malformedResult = extractMainContent(malformed);
    assert(malformedResult.status == MainContentStatus.abstainedBelowThreshold,
        "invalid ld+json syntax must be skipped, not fatal");

    // A non-ld+json script (e.g. ordinary page JS) is never treated as a
    // structured-data source, and its text never reaches scoring or output
    // either (hiddenTag; pre-existing behavior, reconfirmed here).
    HtmlTree ordinaryScript;
    ordinaryScript.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "nav", null, null),
        HtmlNode(HtmlNodeKind.text, 0, null, "Home About Contact"),
        HtmlNode(HtmlNodeKind.element, size_t.max, "script", null, null),
        HtmlNode(HtmlNodeKind.text, 2, null,
            `{"@type":"HowTo","step":[{"itemListElement":{"text":"<p>` ~
            longParagraph ~ `</p>"}}]}`),
    ];
    auto ordinaryScriptResult = extractMainContent(ordinaryScript);
    assert(ordinaryScriptResult.status == MainContentStatus.abstainedBelowThreshold,
        "a script with no ld+json type attribute must not be scanned");

    // Issue #484: a `<script>` element embedded *inside* a recovered JSON-LD
    // string value (e.g. `articleBody`) must have its non-visible text
    // content dropped along with its tags, exactly like `hiddenTag` already
    // does for the ordinary DOM-selection path (the "hidden script text
    // leaked" unittest above) -- not merely have the `<script>`/`</script>`
    // tags stripped while "evil()" itself leaks through as visible prose.
    // Ticket's own reproduction fixture, reduced to a unittest fixture.
    HtmlTree scriptInStructuredData;
    scriptInStructuredData.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "nav", null, null),
        HtmlNode(HtmlNodeKind.text, 0, null, "Home About Contact"),
        HtmlNode(HtmlNodeKind.element, size_t.max, "script", null,
            [HtmlAttribute("type", "application/ld+json")]),
        HtmlNode(HtmlNodeKind.text, 2, null,
            `{"@type":"Article","articleBody":"<div><p class=\"x\">Unclosed tags and ` ~
            `<b>bold <i>italic text here with <script>evil()<\/script> embedded and a ` ~
            `stray angle bracket and an unterminated tag with a very long real sentence ` ~
            `of readable prose padded out so that after every piece of embedded markup ` ~
            `is stripped away there is still comfortably more than two hundred bytes of ` ~
            `genuine paragraph text left over for the extraction floor to accept without ` ~
            `any trouble at all here now for sure."}`),
    ];
    auto scriptInStructuredDataResult = extractMainContent(scriptInStructuredData);
    assert(scriptInStructuredDataResult.status == MainContentStatus.selectedStructuredData,
        "the genuine prose padding must still clear the selection floor");
    assert(!scriptInStructuredDataResult.text.canFind("evil()"),
        "hidden <script> text embedded inside a JSON-LD string value leaked");
    assert(scriptInStructuredDataResult.text.canFind("readable prose padded out"),
        "the real surrounding prose must still survive the fix");

    // `<style>` gets the identical exclusion, not just `<script>`.
    HtmlTree styleInStructuredData;
    styleInStructuredData.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "script", null,
            [HtmlAttribute("type", "application/ld+json")]),
        HtmlNode(HtmlNodeKind.text, 0, null,
            `{"@type":"Article","articleBody":"<style>.x{color:red}<\/style>` ~
            longParagraph ~ `"}`),
    ];
    auto styleInStructuredDataResult = extractMainContent(styleInStructuredData);
    assert(styleInStructuredDataResult.status == MainContentStatus.selectedStructuredData);
    assert(!styleInStructuredDataResult.text.canFind("color:red"),
        "hidden <style> text embedded inside a JSON-LD string value leaked");
    assert(styleInStructuredDataResult.text.canFind("Article body sentence."));

    // Issue #513: `<template>` gets the same exclusion as `<script>`/
    // `<style>` above -- the ticket's own reproduction
    // (`plainTextFromStructuredData("a <template>evilI</template> b")`
    // previously returned "a evilI  b", leaking the template text as
    // visible main content). Fail-before/pass-after: before extending
    // `hiddenElementSpanLength` to recognize "template", this assert failed
    // because "evilTemplateText" reached the final output untagged.
    HtmlTree templateInStructuredData;
    templateInStructuredData.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "script", null,
            [HtmlAttribute("type", "application/ld+json")]),
        HtmlNode(HtmlNodeKind.text, 0, null,
            `{"@type":"Article","articleBody":"<template>evilTemplateText<\/template>` ~
            longParagraph ~ `"}`),
    ];
    auto templateInStructuredDataResult = extractMainContent(templateInStructuredData);
    assert(templateInStructuredDataResult.status == MainContentStatus.selectedStructuredData);
    assert(!templateInStructuredDataResult.text.canFind("evilTemplateText"),
        "hidden <template> text embedded inside a JSON-LD string value leaked (issue #513)");
    assert(templateInStructuredDataResult.text.canFind("Article body sentence."));

    // Issue #513: pins `tagNameAt`'s trailing tag-name boundary check --
    // without it, `hiddenElementSpanLength` would treat `<scripted>`/
    // `<style-x>` as if they were `<script>`/`<style>` (a bare prefix
    // match), hiding their real text content. Verified as a real guard, not
    // a tautological one: temporarily deleting the boundary check in
    // `tagNameAt` (the `after >= raw.length ... return !(...)` tail) makes
    // both `canFind` asserts below fail, because "keep1"/"keep2" then get
    // swallowed as if they were hidden <script>/<style> bodies; restoring
    // the check makes them pass again.
    HtmlTree tagNameBoundary;
    tagNameBoundary.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "script", null,
            [HtmlAttribute("type", "application/ld+json")]),
        HtmlNode(HtmlNodeKind.text, 0, null,
            `{"@type":"Article","articleBody":"<scripted>keep1<\/scripted> ` ~
            `<style-x>keep2<\/style-x>` ~ longParagraph ~ `"}`),
    ];
    auto tagNameBoundaryResult = extractMainContent(tagNameBoundary);
    assert(tagNameBoundaryResult.status == MainContentStatus.selectedStructuredData);
    assert(tagNameBoundaryResult.text.canFind("keep1"),
        "tagNameAt's trailing boundary check must not mistake <scripted> for <script> (issue #513)");
    assert(tagNameBoundaryResult.text.canFind("keep2"),
        "tagNameAt's trailing boundary check must not mistake <style-x> for <style> (issue #513)");
}

// Issue #516, through the real DOM-selection path (the actual lexbor
// parser, not a hand-built tree) -- the ticket's own second reproduction,
// verbatim: inline elements (`<b>`/`<i>`) interleaved with bare-whitespace
// text nodes must not glue the surrounding words together either. Inline
// elements don't change the nearest block-level ancestor, so this exercises
// `CollapsingWriter.feed`'s own whitespace collapsing directly, independent
// of the paragraph-break ("\n\n") machinery Issue #335 Slice 1 covers.
unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;

    string longParagraph;
    foreach (_; 0 .. 25) longParagraph ~= "Article body sentence. ";

    string realHtml = "<article><p>" ~ longParagraph ~
        "alpha\n<b>beta</b>\n<i>gamma</i> one\ntwo\tthree</p></article>";
    auto outcome = parseHtml(cast(const(ubyte)[]) realHtml);
    assert(outcome.isParsed);
    auto realResult = extractMainContent(outcome.tree);
    assert(realResult.status == MainContentStatus.selected);
    assert(realResult.text.canFind("alpha beta gamma one two three"),
        "the ticket's own real-DOM repro must not glue words together (#516)");
    assert(!realResult.text.canFind("alphabetagamma"),
        "the ticket's own real-DOM repro must not glue words together (#516)");
}

// Issue #485: a literal, unescaped `</script>` inside a JSON-LD string value.
// Parsed through the real lexbor boundary (not a hand-built tree), because
// the whole point is how the HTML5 tokenizer splits this: the raw-text
// `<script>` ends at the first `</script>`, so the script's own text is the
// truncated, unparseable `{"@type":"Article","articleBody":"... PrefixMarker `
// and everything after it (including the `"}` JSON tail) becomes ordinary
// `<body>` text -- exactly what a browser renders visibly. The invariant
// pinned here: the truncated block contributes *nothing* through the
// structured-data fallback (never parsed leniently, never stitched to
// sibling text outside the script element), so any text in the result
// comes from the ordinary DOM path, and the invisible prefix never appears.
// The properly escaped `<\/script>` twin must still be recovered whole.
unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;

    string tailProse = " and some prose after the close tag with a very long real " ~
        "sentence of readable prose padded out so that there is still comfortably " ~
        "more than two hundred bytes of genuine paragraph text left over for the " ~
        "extraction floor to accept without any trouble at all here now for sure " ~
        "end of body.";
    string pageWith(string closeTag) {
        return "<html><head>\n<script type=\"application/ld+json\">\n" ~
            `{"@type":"Article","articleBody":"Some prose before the marker PrefixMarker ` ~
            closeTag ~ tailProse ~ "\"}\n</script>\n</head><body><nav>NavBoilerplateMarker " ~
            "Home About Contact</nav></body></html>";
    }

    auto unescaped = parseHtml(cast(const(ubyte)[]) pageWith("</script>"));
    assert(unescaped.isParsed);
    assert(structuredDataFallbackText(unescaped.tree, consentOverlayIndex(unescaped.tree)) is null,
        "a JSON-LD block truncated by an unescaped </script> must contribute nothing");
    auto unescapedResult = extractMainContent(unescaped.tree);
    assert(unescapedResult.status != MainContentStatus.selectedStructuredData,
        "truncated JSON-LD must never be promoted to selectedStructuredData");
    assert(!unescapedResult.text.canFind("PrefixMarker"),
        "text inside the (truncated) script element must never leak into output");

    auto escaped = parseHtml(cast(const(ubyte)[]) pageWith(`<\/script>`));
    assert(escaped.isParsed);
    auto escapedResult = extractMainContent(escaped.tree);
    assert(escapedResult.status == MainContentStatus.selectedStructuredData);
    assert(escapedResult.text.canFind("PrefixMarker") &&
        escapedResult.text.canFind("end of body."),
        "a properly escaped JSON-LD value must be recovered whole");
    assert(!escapedResult.text.canFind("NavBoilerplateMarker"),
        "recovered JSON-LD text must never carry DOM boilerplate");
}

// Issue #475: comment-section identification/extraction, distinct from
// `.text`. Fixture shapes below are modeled directly on this repo's own real
// held-out corpus (`examples/pipeline-benchmark/corpus/`), not invented --
// see `commentSectionKeywords`'s own doc comment for the exact real pages
// each shape is drawn from.
unittest {
    import std.algorithm.searching : canFind;

    string longParagraph;
    foreach (_; 0 .. 25) longParagraph ~= "Article body sentence. ";

    // archiv-krimiblog-de.html / kleinegruenemonster-wordpress-com.html /
    // scienceblogs-de.html's real shape: an <article> with real body text,
    // followed by a sibling <div id="comments"> wrapping one or more real
    // comment entries. The comment section must not appear in `.text` (it
    // already didn't, before this ticket -- `selectedContentTree` only ever walks
    // the *selected* node's own subtree, and this comments div is a sibling,
    // not a descendant, of the winning <article>) but must now be separately
    // identified and extracted into `.comments`.
    HtmlTree wordpressShaped;
    wordpressShaped.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "body", null, null),
        HtmlNode(HtmlNodeKind.element, 0, "article", null,
            [HtmlAttribute("class", "post-content")]),
        HtmlNode(HtmlNodeKind.element, 1, "p", null, null),
        HtmlNode(HtmlNodeKind.text, 2, null, longParagraph),
        HtmlNode(HtmlNodeKind.element, 0, "div", null, [HtmlAttribute("id", "comments")]),
        HtmlNode(HtmlNodeKind.element, 4, "div", null, [HtmlAttribute("class", "commentEntry")]),
        HtmlNode(HtmlNodeKind.element, 5, "div", null,
            [HtmlAttribute("class", "commentContent"), HtmlAttribute("id", "comment-2310")]),
        HtmlNode(HtmlNodeKind.element, 6, "p", null, null),
        HtmlNode(HtmlNodeKind.text, 7, null, "First real reader comment."),
        HtmlNode(HtmlNodeKind.element, 4, "div", null,
            [HtmlAttribute("id", "comment-2311"), HtmlAttribute("class", "comment")]),
        HtmlNode(HtmlNodeKind.element, 9, "p", null, null),
        HtmlNode(HtmlNodeKind.text, 10, null, "Second real reader comment."),
    ];
    auto wpResult = extractMainContent(wordpressShaped);
    assert(wpResult.status == MainContentStatus.selected);
    assert(wpResult.node == 1, "the <article>, not the comments div, should still win");
    assert(!wpResult.text.canFind("reader comment"),
        "comment text must not leak into the selected main content");
    assert(wpResult.commentsExtracted, "a real comment section must be identified");
    assert(wpResult.comments.canFind("First real reader comment."));
    assert(wpResult.comments.canFind("Second real reader comment."));
    assert(!wpResult.comments.canFind("Article body sentence."),
        "main article text must not leak into the extracted comments");

    // A comment-free page (this fixture's own earlier `article` unittest
    // shape, re-checked here for the new fields specifically) must not
    // false-positive: no "comment"/"disqus"-keyword container anywhere.
    HtmlTree commentFree;
    commentFree.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "article", null, null),
        HtmlNode(HtmlNodeKind.element, 0, "p", null, null),
        HtmlNode(HtmlNodeKind.text, 1, null, longParagraph),
    ];
    auto freeResult = extractMainContent(commentFree);
    assert(freeResult.status == MainContentStatus.selected);
    assert(!freeResult.commentsExtracted, "a comment-free page must not false-positive");
    assert(freeResult.comments.length == 0);

    // www-tofugu-com.html's real shape: a "comments" *glyph* icon
    // (`<i class="fa fa-comments">`) inside nav chrome is not a comment
    // *section* -- `i` is not a block-container tag, so it must not be
    // misidentified as one, and no comments div exists on this page at all.
    HtmlTree commentGlyphOnly;
    commentGlyphOnly.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "article", null, null),
        HtmlNode(HtmlNodeKind.element, 0, "p", null, null),
        HtmlNode(HtmlNodeKind.text, 1, null, longParagraph),
        HtmlNode(HtmlNodeKind.element, 0, "nav", null, null),
        HtmlNode(HtmlNodeKind.element, 3, "a", null, null),
        HtmlNode(HtmlNodeKind.element, 4, "i", null, [HtmlAttribute("class", "fa fa-comments")]),
    ];
    auto glyphResult = extractMainContent(commentGlyphOnly);
    assert(!glyphResult.commentsExtracted,
        "a comment-count glyph icon must not be misidentified as a comment section");

    // france-attac-org.html's real shape: a comment section that is
    // structurally present (`<div class="comments">`) but carries no
    // comment text at all (its only children are two bare fragment-link
    // anchors) -- distinct from a genuinely comment-free page:
    // `commentsExtracted` is `true` (the section was found) even though
    // `.comments` is empty (there was nothing to read inside it).
    HtmlTree emptyCommentSection;
    emptyCommentSection.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "article", null, null),
        HtmlNode(HtmlNodeKind.element, 0, "p", null, null),
        HtmlNode(HtmlNodeKind.text, 1, null, longParagraph),
        HtmlNode(HtmlNodeKind.element, 0, "div", null, [HtmlAttribute("class", "comments")]),
        HtmlNode(HtmlNodeKind.element, 3, "a", null, [HtmlAttribute("id", "comments")]),
        HtmlNode(HtmlNodeKind.element, 3, "a", null, [HtmlAttribute("id", "forum")]),
    ];
    auto emptyResult = extractMainContent(emptyCommentSection);
    assert(emptyResult.commentsExtracted,
        "a structurally-present but textless comment section is still identified");
    assert(emptyResult.comments.length == 0,
        "there is nothing to read inside two bare fragment-link anchors");

    // A Disqus-style third-party embed container (issue-instructed, not
    // corpus-observed -- see `commentSectionKeywords`'s own doc comment):
    // `<div id="disqus_thread">` is Disqus's own standard embed id.
    HtmlTree disqusEmbed;
    disqusEmbed.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "article", null, null),
        HtmlNode(HtmlNodeKind.element, 0, "p", null, null),
        HtmlNode(HtmlNodeKind.text, 1, null, longParagraph),
        HtmlNode(HtmlNodeKind.element, 0, "div", null, [HtmlAttribute("id", "disqus_thread")]),
        HtmlNode(HtmlNodeKind.element, 3, "p", null, null),
        HtmlNode(HtmlNodeKind.text, 4, null, "A reader's Disqus-hosted reply."),
    ];
    auto disqusResult = extractMainContent(disqusEmbed);
    assert(disqusResult.commentsExtracted);
    assert(disqusResult.comments.canFind("A reader's Disqus-hosted reply."));

    // A <section>/<aside> comment container (the issue's own explicitly
    // named tag shapes, alongside <div>) is recognized the same way.
    HtmlTree asideComments;
    asideComments.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "article", null, null),
        HtmlNode(HtmlNodeKind.element, 0, "p", null, null),
        HtmlNode(HtmlNodeKind.text, 1, null, longParagraph),
        HtmlNode(HtmlNodeKind.element, 0, "aside", null, [HtmlAttribute("class", "comment-list")]),
        HtmlNode(HtmlNodeKind.element, 3, "p", null, null),
        HtmlNode(HtmlNodeKind.text, 4, null, "A comment inside an aside container."),
    ];
    auto asideResult = extractMainContent(asideComments);
    assert(asideResult.commentsExtracted);
    assert(asideResult.comments.canFind("A comment inside an aside container."));

    // `includeComments = false` (the opt-out flag, matching trafilatura's
    // own `--no-comments`) must suppress detection entirely, not merely
    // filter it out of the result: on the very same tree that positively
    // identifies comments above, passing `false` must report neither found.
    auto optedOut = extractMainContent(wordpressShaped, false);
    assert(optedOut.status == MainContentStatus.selected);
    assert(optedOut.node == 1, "opting out of comments must not change main-content selection");
    assert(!optedOut.commentsExtracted,
        "includeComments=false must suppress detection, not just filter the output");
    assert(optedOut.comments.length == 0);
}

// Issue #479: `ExtractionMode`'s two real, coordinated preset axes, proven
// here against hand-built `HtmlTree`s (independent of the native HTML
// parser, matching this file's own established unittest style). The real,
// corpus-grounded, real-pinned-trafilatura==2.2.0-corroborated evidence for
// both axes (`france-attac-org.html`'s real borderline lede for axis 1;
// `utopia-de.html`/`www-chemietechnik-de.html`'s real embedded share/ad
// elements for axis 2) lives in
// `experiments/html_main_content/precision_recall_check.d` and
// `docs/html-main-content.md`'s "Configurable precision/recall extraction
// mode" section, not duplicated here -- these fixtures exist to pin the
// mechanism itself precisely, the same division of labor this file's other
// unittest blocks already use against `experiments/html_main_content/check.d`'s
// own synthetic-fixture-only real proof.
unittest {
    import std.algorithm.searching : canFind;

    // Axis 1 (selection-floor multiplier): a winning candidate whose text is
    // just above the *standard* 200-byte floor but below `precision`'s
    // scaled 300-byte floor -- the same real shape
    // `france-attac-org.html`'s own lede has (score 510, text 210 bytes).
    string borderlineText;
    foreach (_; 0 .. 230) borderlineText ~= 'x'; // 230 bytes: > 200, < 300.
    HtmlTree borderline;
    borderline.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "article", null, null),
        HtmlNode(HtmlNodeKind.element, 0, "p", null, null),
        HtmlNode(HtmlNodeKind.text, 1, null, borderlineText),
    ];
    auto standardBorderline = extractMainContent(borderline, true, ExtractionMode.standard);
    assert(standardBorderline.status == MainContentStatus.selected,
        "standard must select this real-shaped borderline candidate");
    auto omittedBorderline = extractMainContent(borderline);
    assert(omittedBorderline.status == standardBorderline.status &&
        omittedBorderline.node == standardBorderline.node &&
        omittedBorderline.score == standardBorderline.score &&
        omittedBorderline.text == standardBorderline.text,
        "omitting `mode` must be byte-for-byte identical to explicit ExtractionMode.standard");

    auto precisionBorderline = extractMainContent(borderline, true, ExtractionMode.precision);
    assert(precisionBorderline.status == MainContentStatus.abstainedBelowThreshold,
        "precision's raised floor must abstain on the same candidate standard selects");
    assert(precisionBorderline.text.length == 0);

    auto recallBorderline = extractMainContent(borderline, true, ExtractionMode.recall);
    assert(recallBorderline.status == MainContentStatus.selected &&
        recallBorderline.node == standardBorderline.node &&
        recallBorderline.text == standardBorderline.text,
        "recall's lowered floor must never disqualify a candidate standard already selects");

    // Axis 1b (review round 2, finding 1): the fixture above only proves
    // "recall is a superset of standard" (never disqualifies what standard
    // already selects) -- it does NOT prove recall's lowered floor actually
    // ever *admits* a candidate standard/precision would reject, since 230
    // bytes clears every mode's floor except precision's. No real page in
    // this repo's current 20-page corpus has a top candidate sized strictly
    // between the `recall` and `standard` floors (confirmed: `recall`'s
    // output is byte-identical to `standard` on every page
    // `precision_recall_check.d`/`compare_precision_recall_trafilatura.sh`
    // exercise). This fixture is authored specifically to close that gap --
    // a candidate at 150 bytes: below `standard`'s 200-byte floor and
    // `precision`'s scaled 300-byte floor, but above `recall`'s scaled
    // 100-byte floor. Its score (490, from the wrapping `<article>`'s own
    // tag weight plus paragraph-clustering bonus) comfortably clears every
    // mode's score floor, isolating text length as the sole axis this
    // fixture tests. Mutation-testable: reverting `recallThresholdMultiplier`
    // to `1.0` (a no-op) raises `recall`'s floor back to 200 bytes, which
    // would make `admittedOnlyByRecall.status` below `abstainedBelowThreshold`
    // instead of `selected`, failing this assertion.
    string admittedOnlyByRecallText;
    foreach (_; 0 .. 150) admittedOnlyByRecallText ~= 'x'; // 150 bytes: > 100, < 200.
    HtmlTree admittedOnlyByRecallTree;
    admittedOnlyByRecallTree.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "article", null, null),
        HtmlNode(HtmlNodeKind.element, 0, "p", null, null),
        HtmlNode(HtmlNodeKind.text, 1, null, admittedOnlyByRecallText),
    ];
    auto standardRejectsWeak =
        extractMainContent(admittedOnlyByRecallTree, true, ExtractionMode.standard);
    assert(standardRejectsWeak.status == MainContentStatus.abstainedBelowThreshold,
        "standard must abstain on a 150-byte candidate (below its 200-byte floor)");
    auto precisionRejectsWeak =
        extractMainContent(admittedOnlyByRecallTree, true, ExtractionMode.precision);
    assert(precisionRejectsWeak.status == MainContentStatus.abstainedBelowThreshold,
        "precision must also abstain on the identical 150-byte candidate");
    auto admittedOnlyByRecall =
        extractMainContent(admittedOnlyByRecallTree, true, ExtractionMode.recall);
    assert(admittedOnlyByRecall.status == MainContentStatus.selected,
        "recall's lowered floor must actually admit a real candidate standard/precision reject, " ~
        "not merely never disqualify what standard already selects");
    assert(admittedOnlyByRecall.text.length == 150);

    // Axis 2 (text-collection sandwich-rule strictness): one fixture that
    // distinguishes all three modes at once. A keyword-neutral middle
    // paragraph sits between a negative-keyword-classed previous sibling
    // (`registration-banner__text`, issue #27's own real pattern) and a
    // keyword-neutral next sibling -- only ONE side is negative, so
    // `standard`'s "both sides" rule keeps it, `precision`'s "either side"
    // rule drops it, and `recall`'s disabled rule keeps it regardless.
    string longParagraph;
    foreach (_; 0 .. 25) longParagraph ~= "Article body sentence. ";
    HtmlTree sandwich;
    sandwich.nodes = [
        HtmlNode(HtmlNodeKind.element, size_t.max, "article", null,
            [HtmlAttribute("class", "content")]),
        HtmlNode(HtmlNodeKind.element, 0, "p", null, null),
        HtmlNode(HtmlNodeKind.text, 1, null, longParagraph),
        HtmlNode(HtmlNodeKind.element, 0, "li", null, null),
        HtmlNode(HtmlNodeKind.element, 3, "p", null,
            [HtmlAttribute("class", "registration-banner__text")]),
        HtmlNode(HtmlNodeKind.text, 4, null, "Jetzt registrieren"),
        HtmlNode(HtmlNodeKind.element, 3, "p", null, null),
        HtmlNode(HtmlNodeKind.text, 6, null, "Neutral middle paragraph text."),
        HtmlNode(HtmlNodeKind.element, 3, "p", null, null),
        HtmlNode(HtmlNodeKind.text, 8, null, "Non-negative sibling text."),
    ];
    auto standardSandwich = extractMainContent(sandwich, true, ExtractionMode.standard);
    assert(standardSandwich.status == MainContentStatus.selected && standardSandwich.node == 0);
    assert(standardSandwich.text.canFind("Neutral middle paragraph text."),
        "standard's both-sides rule must keep a paragraph with only one negative neighbor");

    auto precisionSandwich = extractMainContent(sandwich, true, ExtractionMode.precision);
    assert(precisionSandwich.status == MainContentStatus.selected &&
        precisionSandwich.node == 0 && precisionSandwich.score == standardSandwich.score,
        "the sandwich rule must never change which node is selected or its score");
    assert(!precisionSandwich.text.canFind("Neutral middle paragraph text."),
        "precision's either-side rule must drop a paragraph with even one negative neighbor");
    assert(precisionSandwich.text.canFind("Article body sentence."),
        "precision must not touch real article text unrelated to the sandwich pattern");

    auto recallSandwich = extractMainContent(sandwich, true, ExtractionMode.recall);
    assert(recallSandwich.status == MainContentStatus.selected &&
        recallSandwich.node == 0 && recallSandwich.score == standardSandwich.score);
    assert(recallSandwich.text.canFind("Neutral middle paragraph text."),
        "recall's disabled sandwich rule must keep the same paragraph too");
    // recall never touches a node with its OWN outright negative keyword
    // match either way -- only the sandwich heuristic is disabled.
    assert(!recallSandwich.text.canFind("Jetzt registrieren"),
        "recall must still exclude a node with its own negative keyword match");
}

// Issue #517: block separation at sectioning/list/pre boundaries, and
// tag-level `<nav>` exclusion inside the selected subtree. Marker words are
// plain alphanumerics so no escaping can make a negative assertion vacuous.
unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;

    // ~460 bytes of direct text, so the <div> itself outscores a child
    // <section>/<article>/<main>/<p> and its +300 positive-tag weight.
    string lede = "LedeStart the survey team spent three weeks mapping the river " ~
        "delta and recording water depth every two hundred meters along six " ~
        "transects while the main channel migrated nearly forty meters east " ~
        "since the previous survey was completed and the second leg of the " ~
        "survey repeated every one of those transects a month later to check " ~
        "how quickly the sandbars were moving after the spring floods had " ~
        "passed through the lower reaches of the delta LedeEnd";
    MainContentResult extract(string inner, ExtractionMode mode = ExtractionMode.standard) {
        auto outcome = parseHtml(cast(const(ubyte)[]) ("<html><body><div>" ~ lede ~
            inner ~ "</div></body></html>"));
        assert(outcome.isParsed);
        auto result = extractMainContent(outcome.tree, true, mode);
        assert(result.status == MainContentStatus.selected);
        assert(outcome.tree.nodes[result.node].name == "div",
            "the fixture's own <div> must be the selected node");
        return result;
    }

    // Separators: each of these tags used to glue onto "LedeEnd".
    foreach (tag; ["section", "article", "header", "footer", "aside", "main",
            "ul", "ol", "pre"]) {
        string inner = tag == "ul" || tag == "ol" ?
            "<" ~ tag ~ "><li>TailMarker words</li></" ~ tag ~ ">" :
            "<" ~ tag ~ ">TailMarker words</" ~ tag ~ ">";
        auto text = extract(inner).text;
        assert(text.canFind("LedeEnd\n\nTailMarker words"),
            "<" ~ tag ~ "> must start a new paragraph in .text, got: " ~ text);
        assert(!text.canFind("LedeEndTailMarker"), "<" ~ tag ~ "> text glued on");
    }
    // ...and the text after the boundary is a new block as well.
    auto after = extract("<section>InsideMarker</section>AfterMarker").text;
    assert(after.canFind("InsideMarker\n\nAfterMarker"), after);

    // Nav policy: a bare <nav> inside the selected subtree is dropped by tag,
    // in every extraction mode, like the existing class="nav" keyword rule.
    foreach (mode; [ExtractionMode.standard, ExtractionMode.precision,
            ExtractionMode.recall]) {
        auto navResult = extract("<nav>NavTagMarker Home About Contact</nav>" ~
            "<p>TrailingMarker</p>", mode);
        assert(!navResult.text.canFind("NavTagMarker"),
            "a <nav> descendant of the selected node leaked into .text");
        assert(navResult.text.canFind("LedeEnd") && navResult.text.canFind("TrailingMarker"),
            "real content around the <nav> must survive");
    }
    // A positive class does not rescue a <nav>: the tag decides, as it
    // already does for the scoring pass (`hasNegativeTagAncestor`).
    assert(!extract(`<nav class="post-content">NavTagMarker</nav>`).text.canFind("NavTagMarker"));
    // Other negative-scoring tags are kept once inside the winning subtree.
    assert(extract("<aside>AsideMarker</aside>").text.canFind("AsideMarker"));
    assert(extract("<header>HeaderMarker</header>").text.canFind("HeaderMarker"));
    assert(extract("<footer>FooterMarker</footer>").text.canFind("FooterMarker"));
    // The selected node itself is never excluded, even if it is a <nav>.
    auto navRoot = parseHtml(cast(const(ubyte)[]) ("<html><body><nav>" ~ lede ~
        "</nav></body></html>"));
    assert(navRoot.isParsed);
    auto navRootTree = navRoot.tree;
    size_t navIndex;
    foreach (i, ref node; navRootTree.nodes) if (node.name == "nav") navIndex = i;
    auto navCopy = selectedContentTree(navRootTree, navIndex);
    assert(navCopy.nodes.length == 2 && navCopy.nodes[0].name == "nav" &&
        navCopy.nodes[0].parentIndex == size_t.max && navCopy.nodes[1].parentIndex == 0);
}

// Issue #538: `keywordScoreFor`'s substring match was not word-boundary-aware,
// so `class="wp-block-heading"` scored as a negative-keyword match purely
// because "ad" is a substring of "heading" ("he-AD-ing") -- real content
// loss, confirmed on the pinned benchmark corpus page `utopia-de.html`,
// which drops two real `<h2 class="wp-block-heading">` section headings
// from both `.text` and the Markdown path before this fix. Fails before the
// fix (each class/id below scores negative purely from an unanchored
// substring hit) and passes after (word-boundary-aware: a keyword only
// counts when it is not touching another alphanumeric character on either
// side).
unittest {
    HtmlNode elementWithClass(string classValue) pure {
        return HtmlNode(HtmlNodeKind.element, size_t.max, "h2", null,
            [HtmlAttribute("class", classValue)]);
    }

    // The ticket's own real false positive, plus the other real,
    // non-boilerplate classes/ids it names that also contain "ad" as a
    // substring but never as a whole word.
    foreach (classValue; ["wp-block-heading", "headline", "shadow", "download", "gradient"]) {
        auto node = elementWithClass(classValue);
        assert(keywordScoreFor(node) == 0.0,
            `class="` ~ classValue ~ `" must not score as a negative-keyword match (#538)`);
    }

    auto idElement = HtmlNode(HtmlNodeKind.element, size_t.max, "div", null,
        [HtmlAttribute("id", "loaded")]);
    assert(keywordScoreFor(idElement) == 0.0,
        `id="loaded" must not score as a negative-keyword match (#538)`);

    // Genuine negative-keyword classes -- including ones where the keyword
    // is only a hyphen-delimited *part* of the class value, and one
    // (registration-banner) that is itself a hyphenated multi-word keyword
    // -- must still be excluded exactly as before. (A camelCase compound
    // like "commentEntry", with no non-alphanumeric delimiter at all between
    // "comment" and "Entry", is *not* included here: it is a real,
    // acknowledged tradeoff of word-boundary-aware matching -- shared by
    // both fix strategies this ticket names, token-splitting or a
    // boundary scan -- not a case this ticket's acceptance criteria
    // requires preserving.)
    foreach (classValue; ["nav", "site-nav", "sidebar", "sidebar-widget", "footer",
            "page-footer", "header", "site-header", "comment", "comment-list",
            "menu", "dropdown-menu", "ad", "ad-banner", "advert", "promo",
            "promo-block", "share", "share-buttons", "social", "social-links",
            "related", "related-posts", "widget", "breadcrumb",
            "breadcrumb-trail", "registration-banner"]) {
        auto node = elementWithClass(classValue);
        assert(keywordScoreFor(node) < 0.0,
            `class="` ~ classValue ~ `" must still score as a negative-keyword match`);
    }

    // Positive keywords share the same match, and are word-boundary-aware
    // for the same reason.
    auto contentNode = elementWithClass("content");
    auto articleBodyNode = elementWithClass("article-body");
    assert(keywordScoreFor(contentNode) > 0.0);
    assert(keywordScoreFor(articleBodyNode) > 0.0);

    // The optimized boundary scan preserves the original per-distinct-keyword
    // score: repeated occurrences and a duplicate class/id signal count once,
    // while two different matching keywords still contribute twice.
    auto repeated = elementWithClass("main-content main-content");
    assert(keywordScoreFor(repeated) == 2 * keywordWeightUnit);
    auto duplicatedAcrossAttributes = HtmlNode(HtmlNodeKind.element, size_t.max,
        "div", null, [HtmlAttribute("class", "content"), HtmlAttribute("id", "content")]);
    assert(keywordScoreFor(duplicatedAcrossAttributes) == keywordWeightUnit);
    auto twoNegative = elementWithClass("ad-banner registration-banner");
    assert(keywordScoreFor(twoNegative) == -2 * keywordWeightUnit);
}

// Issue #549: #538's word-boundary fix above also (necessarily) drops
// positive-keyword credit for a legitimate compound class/id that
// concatenates a keyword with no delimiter at all -- the real regression
// this ticket reports, `class="maintext"` on the pinned corpus page
// `www-spdfraktion-de.html`, losing `main`'s credit because "main" is
// immediately followed by the alphanumeric "text". Fails before this
// ticket's fix (score is exactly 0.0, matching the ticket's own reported
// before/after node-selection change) and passes after
// (`containsKeywordPrefixOfLongerWord`, positive-keyword-only).
unittest {
    HtmlNode elementWithClass(string classValue) pure {
        return HtmlNode(HtmlNodeKind.element, size_t.max, "div", null,
            [HtmlAttribute("class", classValue)]);
    }

    // The ticket's own real case, plus its own second named example.
    foreach (classValue; ["maintext", "mainheading"]) {
        auto node = elementWithClass(classValue);
        assert(keywordScoreFor(node) > 0.0,
            `class="` ~ classValue ~ `" must credit positive keyword "main" (#549)`);
    }

    // Real corpus prefix compounds for every other positive keyword whose
    // suffix does not itself look like a negative-keyword-classed
    // container (examples/pipeline-benchmark/corpus/): must now also be
    // credited.
    foreach (classValue; ["bodytext", "contents", "postmeta"]) {
        auto node = elementWithClass(classValue);
        assert(keywordScoreFor(node) > 0.0,
            `class="` ~ classValue ~ `" must credit its positive-keyword prefix (#549)`);
    }

    // The guard this ticket's own acceptance criteria calls out: this fix
    // must not reopen #538's unanchored-substring false positive for
    // negative keywords. None of these (this repo's own pinned corpus
    // "utopia-de.html" false positives) may score as a negative-keyword
    // match, exactly as #538 already requires above.
    foreach (classValue; ["wp-block-heading", "headline", "shadow", "download", "gradient"]) {
        auto node = elementWithClass(classValue);
        assert(keywordScoreFor(node) == 0.0,
            `class="` ~ classValue ~ `" must still not score as a negative-keyword match (#549 must not reopen #538)`);
    }

    // The new prefix-of-a-longer-word credit must itself stay guarded:
    // real corpus compounds (examples/pipeline-benchmark/corpus/) where a
    // positive keyword prefixes a camelCase suffix that is itself
    // negative-keyword-classed chrome ("Menu", "NavBox", "Footer",
    // "Header") must NOT get the new prefix credit -- exactly the false
    // positive `suffixStartsWithNegativeKeyword` exists to prevent. Net
    // score stays <= 0 (no negative-keyword match either, since "menu"/
    // "nav"/"footer"/"header" are themselves mid-word here and still
    // boundary-rejected by #538's own unchanged negative-keyword check;
    // this fix only ever withholds credit, it never adds a penalty).
    foreach (classValue; ["mainMenu", "mainNavBox", "articleFooter", "articleHeader"]) {
        auto node = elementWithClass(classValue);
        assert(keywordScoreFor(node) <= 0.0,
            `class="` ~ classValue ~ `" must not get positive-keyword prefix credit (#549 guard)`);
    }

    // `id` shares the same match as `class`.
    auto idElement = HtmlNode(HtmlNodeKind.element, size_t.max, "div", null,
        [HtmlAttribute("id", "maintext")]);
    assert(keywordScoreFor(idElement) > 0.0,
        `id="maintext" must credit positive keyword "main" (#549)`);
}

// Same issue, through the real DOM-selection path end to end: the false
// positive above must not silently drop real content out of either `.text`
// (`extractMainContent`) or the Markdown path (`selectedContentTree`, which
// both `.text` and `.markdown` read the same exclusion from).
unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;

    string longParagraph;
    foreach (_; 0 .. 25) longParagraph ~= "Article body sentence. ";

    string html = `<html><body><article><h2 class="wp-block-heading">` ~
        `HeadingMarker Real Section Title</h2><p>` ~ longParagraph ~
        `</p></article></body></html>`;
    auto outcome = parseHtml(cast(const(ubyte)[]) html);
    assert(outcome.isParsed);
    auto result = extractMainContent(outcome.tree);
    assert(result.status == MainContentStatus.selected);
    assert(result.text.canFind("HeadingMarker Real Section Title"),
        `a <h2 class="wp-block-heading"> heading must not be dropped as a false ` ~
        `negative-keyword match on "ad" inside "heading" (#538)`);

    auto content = selectedContentTree(outcome.tree, result.node);
    bool headingKept;
    foreach (node; content.nodes)
        if (node.kind == HtmlNodeKind.element && node.name == "h2") headingKept = true;
    assert(headingKept, `wp-block-heading <h2> must survive selectedContentTree (#538)`);
}

unittest {
    import std.algorithm.searching : canFind;
    import effects.html_tree : parseHtml;
    // The winning direct paragraph is only one CMS wrapper. An explicit
    // enclosing articleBody preserves the other sections without selecting
    // the surrounding article header, navigation, or unrelated cards.
    auto html = "<article><section itemprop='articleBody'><div><p>";
    foreach (_; 0 .. 12) html ~= "A detailed council planning report. ";
    html ~= "</p></div><div><p>SECOND SECTION contains additional evidence about the project and publication of the new schedules.</p></div><div><p>THIRD SECTION provides the details of the planned repairs and the proposed public meeting schedule.</p></div></section>" ~
        "<aside>OUTSIDE RECOMMENDATIONS</aside></article>";
    auto parsed = parseHtml(cast(const(ubyte)[])html);
    assert(parsed.isParsed);
    auto result = extractMainContent(parsed.tree, false);
    assert(result.status == MainContentStatus.selected);
    assert(result.text.canFind("SECOND SECTION"));
    assert(!result.text.canFind("OUTSIDE RECOMMENDATIONS"));
}

unittest {
    import effects.html_tree : parseHtml;
    auto html = "<article><div itemprop='articleBody'><div class='advertisement'><p>";
    foreach (_; 0 .. 25) html ~= "Ad promotional copy. ";
    html ~= "</p></div><div class='comments'><p>";
    foreach (_; 0 .. 10) html ~= "User comments here. ";
    html ~= "</p></div></div></article>";
    auto parsed = parseHtml(cast(const(ubyte)[])html);
    assert(parsed.isParsed);
    foreach (mode; [ExtractionMode.standard, ExtractionMode.precision, ExtractionMode.recall]) {
        auto result = extractMainContent(parsed.tree, true, mode);
        assert(result.status != MainContentStatus.selected);
        assert(result.text.length == 0);
        assert(result.commentsExtracted);
    }
}

unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;

    // A paragraph-level winner in a semantic article can be only one
    // of several sibling CMS blocks. Recover their coherent prose,
    // but do not expand to the surrounding main/other article.
    string first;
    foreach (_; 0 .. 12) first ~= "The council discussed its transport plan. ";
    auto html = "<main><article><div><div><p>FIRST SECTION " ~ first ~
        "</p></div><div><p>SECOND SECTION The regional council will publish " ~
        "the proposed timetables and consultation details before its next meeting.</p></div>" ~
        "<div><p>THIRD SECTION Residents will be able to review those details and " ~
        "offer written feedback to the planning committee before construction.</p></div>" ~
        "<aside class='related'><a href='/other'>RELATED CHROME</a></aside>" ~
        "</div></article><article><p>UNRELATED ARTICLE</p></article>" ~
        "<nav>OUTSIDE NAVIGATION</nav></main>";
    auto parsed = parseHtml(cast(const(ubyte)[])html);
    assert(parsed.isParsed);
    foreach (mode; [ExtractionMode.standard, ExtractionMode.recall]) {
        auto result = extractMainContent(parsed.tree, false, mode);
        assert(result.status == MainContentStatus.selected);
        foreach (marker; ["FIRST SECTION", "SECOND SECTION", "THIRD SECTION"])
            assert(result.text.canFind(marker), "omitted sibling prose: " ~ marker);
        foreach (marker; ["RELATED CHROME", "UNRELATED ARTICLE", "OUTSIDE NAVIGATION"])
            assert(!result.text.canFind(marker), "expanded past article: " ~ marker);
    }
    auto precise = extractMainContent(parsed.tree, false, ExtractionMode.precision);
    assert(precise.status == MainContentStatus.selected);
    assert(precise.text.canFind("FIRST SECTION"));
    assert(!precise.text.canFind("SECOND SECTION"));
}

unittest {
    import effects.html_tree : parseHtml;
    import effects.html_main_content_markdown : extractMainContentMarkdown;
    import effects.html_markdown : MarkdownRenderOptions;
    import std.algorithm.searching : canFind;

    // A nested, unrelated article must not enter the selected tree merely
    // because adjoining legitimate paragraphs satisfy the expansion rule.
    string first, second, third;
    foreach (_; 0 .. 12) first ~= "The council discussed its transport plan. ";
    foreach (_; 0 .. 7) second ~= "The regional council will publish its plans. ";
    foreach (_; 0 .. 7) third ~= "Residents will review the project. ";
    auto blocks = "<div><p>FIRST " ~ first ~ "</p></div><div><p>SECOND " ~
        second ~ "</p></div><div><p>THIRD " ~ third ~ "</p></div>";
    auto unrelated = "<article><p>UNRELATED NESTED ARTICLE: a separate item " ~
        "about the weather.</p></article>";
    foreach (nestedInsideWrapper; [true, false]) {
        auto html = "<main><article><div>" ~ blocks ~
            (nestedInsideWrapper ? unrelated ~ "</div>" : "</div>" ~ unrelated) ~
            "</article></main>";
        auto parsed = parseHtml(cast(const(ubyte)[])html);
        assert(parsed.isParsed);
        foreach (mode; [ExtractionMode.standard, ExtractionMode.recall]) {
            auto plain = extractMainContent(parsed.tree, false, mode);
            auto markdown = extractMainContentMarkdown(parsed.tree, MarkdownRenderOptions.init, mode);
            assert(plain.status == MainContentStatus.selected);
            assert(plain.text.canFind("FIRST"));
            assert(markdown.markdown.canFind("FIRST"));
            assert(!plain.text.canFind("UNRELATED NESTED ARTICLE"));
            assert(!markdown.markdown.canFind("UNRELATED NESTED ARTICLE"));
            if (!nestedInsideWrapper) {
                assert(plain.text.canFind("SECOND") && plain.text.canFind("THIRD"));
                assert(markdown.markdown.canFind("SECOND") && markdown.markdown.canFind("THIRD"));
            }
        }
    }
}

unittest {
    import effects.html_tree : parseHtml;
    import effects.html_main_content_markdown : extractMainContentMarkdown;
    import effects.html_markdown : MarkdownRenderOptions;
    import std.algorithm.searching : canFind;

    assert(inlineDisplayNone(" DISPLAY : None ; "));
    assert(inlineDisplayNone("color:gray; display: none ! IMPORTANT; margin:0"));
    assert(!inlineDisplayNone("display:none; display:block"));
    assert(!inlineDisplayNone("display:block; display:none"));
    assert(!inlineDisplayNone("content:'display:none'"));
    assert(!inlineDisplayNone("color:var(--something);display:none"));
    assert(!inlineDisplayNone("display:none /* comment */;display:block"));
    assert(!inlineDisplayNone("--foo:{color:red;display:none;};color:black"));
    assert(!inlineDisplayNone("--foo:[color:red;display:none;];color:black"));

    string hiddenText, visibleText;
    foreach (_; 0 .. 25) hiddenText ~= "HIDDEN DUPLICATE ARTICLE BODY. ";
    foreach (_; 0 .. 14) visibleText ~= "VISIBLE EDITORIAL PARAGRAPH. ";
    auto copy = "<div style='display:none'><div itemprop='articleBody'>" ~
        hiddenText ~ "</div></div>";
    auto html = "<main>" ~ copy ~ copy ~ "<article><p>" ~ visibleText ~
        "</p><p>VISIBLE FOLLOWUP " ~ visibleText ~ "</p>" ~
        "<div style='DISPLAY : none !important'><p>HIDDEN NESTED " ~
        hiddenText ~ "</p></div><p style='display:none;display:block'>VISIBLE OVERRIDE</p>" ~
        "</article></main>";
    auto parsed = parseHtml(cast(const(ubyte)[])html);
    assert(parsed.isParsed);
    foreach (mode; [ExtractionMode.standard, ExtractionMode.precision, ExtractionMode.recall]) {
        auto plain = extractMainContent(parsed.tree, false, mode);
        auto md = extractMainContentMarkdown(parsed.tree, MarkdownRenderOptions.init, mode);
        assert(plain.status == MainContentStatus.selected);
        assert(plain.text.canFind("VISIBLE EDITORIAL PARAGRAPH"));
        assert(plain.text.canFind("VISIBLE OVERRIDE"));
        assert(md.markdown.canFind("VISIBLE OVERRIDE"));
        assert(!plain.text.canFind("HIDDEN DUPLICATE ARTICLE BODY"));
        assert(!plain.text.canFind("HIDDEN NESTED"));
        assert(!md.markdown.canFind("HIDDEN DUPLICATE ARTICLE BODY"));
        assert(!md.markdown.canFind("HIDDEN NESTED"));
    }

    auto streamed = parseHtml(cast(const(ubyte)[])(
        "<div hidden id='S:0'><article><p>" ~ visibleText ~
        "</p></article></div>"));
    assert(streamed.isParsed);
    assert(extractMainContent(streamed.tree, false).text.canFind("VISIBLE EDITORIAL"));

    // Do not turn a hidden semantic article with no visible candidate into a
    // successful structured-data extraction via an alternate representation.
    auto hiddenOnly = parseHtml(cast(const(ubyte)[])(
        "<script type='application/ld+json'>{\"@type\":\"NewsArticle\",\"articleBody\":\"" ~
        hiddenText ~ "\"}</script>" ~ copy));
    assert(hiddenOnly.isParsed);
    auto abstained = extractMainContent(hiddenOnly.tree, false);
    assert(abstained.status != MainContentStatus.selected);
    assert(abstained.status != MainContentStatus.selectedStructuredData);
    assert(abstained.text.length == 0);

    auto ld = "<script type='application/ld+json'>{\"@type\":\"NewsArticle\",\"articleBody\":\"" ~
        visibleText ~ "\"}</script>";
    // A short hidden article may be an unavailable teaser, so classless
    // cases remain fail-closed. Relax only proven unrelated chrome.
    auto ambiguous = parseHtml(cast(const(ubyte)[])(
        ld ~ "<article style='display:none'>Short hidden article</article>"));
    assert(ambiguous.isParsed);
    assert(extractMainContent(ambiguous.tree, false).text.length == 0);
    auto related = parseHtml(cast(const(ubyte)[])(
        ld ~ "<div class='related'><article style='display:none'>" ~
        hiddenText ~ "</article></div>"));
    assert(related.isParsed);
    auto recovered = extractMainContent(related.tree, false);
    assert(recovered.status == MainContentStatus.selectedStructuredData);
    assert(recovered.text.canFind("VISIBLE EDITORIAL"));
    auto hiddenExplicit = parseHtml(cast(const(ubyte)[])(
        ld ~ "<div class='related'>" ~ copy ~ "</div>"));
    assert(hiddenExplicit.isParsed);
    assert(extractMainContent(hiddenExplicit.tree, false).text.length == 0);

    auto hiddenScript = parseHtml(cast(const(ubyte)[])(
        "<div style='display:none'>" ~ ld ~ "</div>"));
    assert(hiddenScript.isParsed);
    assert(extractMainContent(hiddenScript.tree, false).text.length == 0);
    auto cssCustom = parseHtml(cast(const(ubyte)[])(
        "<main><article style='--foo:{color:red;display:none;};color:black'><p>" ~
        visibleText ~ "</p></article></main>"));
    assert(cssCustom.isParsed);
    assert(extractMainContent(cssCustom.tree, false).text.canFind("VISIBLE EDITORIAL"));
}

unittest {
    import effects.html_tree : parseHtml;
    import effects.html_main_content_markdown : extractMainContentMarkdown;
    import effects.html_markdown : MarkdownRenderOptions;
    import std.algorithm.searching : canFind;

    string first, reply;
    foreach (_; 0 .. 16) first ~= "FIRST POST The main discussion question. ";
    foreach (_; 0 .. 10) reply ~= "TYPED REPLY An answer to the question. ";
    auto replies = "<section class='comments'><article itemscope itemtype='https://schema.org/Comment'>" ~
        "<div class='comment'><p>" ~ reply ~ "</p></div>" ~
        "<section class='comments'><p>UNTYPED NESTED WIDGET</p></section></article>" ~
        "<div>UNTYPED SIBLING</div></section>";
    auto unrelated = "<aside class='comments'><p>UNTYPED WIDGET</p></aside>" ~
        "<div class='advertisement'><p>ADVERTISEMENT WIDGET</p></div><nav>OUTSIDE NAV</nav>" ~
        "<article itemscope itemtype='https://schema.org/NewsArticle'><section class='comments'>" ~
        "<div itemscope itemtype='https://schema.org/Comment'><p>INDEPENDENT COMMENT</p></div>" ~
        "</section></article>" ~
        "<div itemscope itemtype='https://schema.org/Product'><section class='comments'>" ~
        "<div itemscope itemtype='https://schema.org/Comment'><p>FOREIGN PRODUCT COMMENT</p></div>" ~
        "</section></div>";
    auto forum = "<main><div itemscope itemtype='https://schema.org/DiscussionForumPosting'>" ~
        "<div><p>" ~ first ~ "</p></div>" ~ replies ~ unrelated ~ "</div></main>";
    auto parsed = parseHtml(cast(const(ubyte)[])forum);
    assert(parsed.isParsed);
    foreach (mode; [ExtractionMode.standard, ExtractionMode.recall]) {
        auto result = extractMainContent(parsed.tree, false, mode);
        auto md = extractMainContentMarkdown(parsed.tree, MarkdownRenderOptions.init, mode);
        assert(result.status == MainContentStatus.selected);
        foreach (marker; ["FIRST POST", "TYPED REPLY"]) {
            assert(result.text.canFind(marker));
            assert(md.markdown.canFind(marker));
        }
        foreach (marker; ["UNTYPED WIDGET", "ADVERTISEMENT WIDGET", "OUTSIDE NAV",
                "UNTYPED NESTED WIDGET", "UNTYPED SIBLING", "INDEPENDENT COMMENT",
                "FOREIGN PRODUCT COMMENT"]) {
            assert(!result.text.canFind(marker));
            assert(!md.markdown.canFind(marker));
        }
    }
    auto precise = extractMainContent(parsed.tree, false, ExtractionMode.precision);
    assert(precise.text.canFind("FIRST POST"));
    assert(!precise.text.canFind("TYPED REPLY"));

    auto article = parseHtml(cast(const(ubyte)[])(
        "<article><div><p>" ~ first ~ "</p></div>" ~ replies ~ "</article>"));
    assert(article.isParsed);
    assert(!extractMainContent(article.tree, false).text.canFind("TYPED REPLY"));

    // Inline-hidden replies cannot supply evidence to relax unrelated
    // comments, even within an explicitly typed discussion.
    auto hiddenForum = parseHtml(cast(const(ubyte)[])(
        "<div itemscope itemtype='https://schema.org/DiscussionForumPosting'>" ~
        "<div><p>" ~ first ~ "</p></div><div style='display:none'>" ~
        replies ~ "</div>" ~ unrelated ~ "</div>"));
    assert(hiddenForum.isParsed);
    auto hiddenResult = extractMainContent(hiddenForum.tree, false);
    assert(hiddenResult.text.canFind("FIRST POST"));
    assert(!hiddenResult.text.canFind("TYPED REPLY"));
    assert(!hiddenResult.text.canFind("UNTYPED WIDGET"));
}

unittest {
    import effects.html_tree : parseHtml;
    import effects.html_main_content_markdown : extractMainContentMarkdown;
    import std.algorithm.searching : canFind;
    string shortWinner, editorialBody;
    foreach (_; 0 .. 8) shortWinner ~= "SHORT ISOLATED TEXT. ";
    foreach (_; 0 .. 10) editorialBody ~= "QUALIFYING BODY CONTENT. ";
    auto start = "<body><p>" ~ shortWinner ~ "</p>";
    auto body = "<div class='content'>" ~ editorialBody ~ "</div>";
    auto parsed = parseHtml(cast(const(ubyte)[])(start ~ body ~ "</body>"));
    assert(parsed.isParsed);
    auto result = extractMainContent(parsed.tree, false);
    auto md = extractMainContentMarkdown(parsed.tree);
    assert(result.status == MainContentStatus.selected);
    assert(result.text.canFind("QUALIFYING BODY CONTENT"));
    assert(md.markdown.canFind("QUALIFYING BODY CONTENT"));
    assert(!result.text.canFind("SHORT ISOLATED TEXT"));
    assert(!md.markdown.canFind("SHORT ISOLATED TEXT"));
    assert(extractMainContent(parsed.tree, false, ExtractionMode.precision).text.length == 0);

    auto hidden = parseHtml(cast(const(ubyte)[])(start ~
        "<article style='display:none'>" ~ editorialBody ~ "</article>" ~ "</body>"));
    assert(hidden.isParsed);
    assert(extractMainContent(hidden.tree, false).text.length == 0);

    auto ambiguous = parseHtml(cast(const(ubyte)[])(start ~ body ~ body ~ "</body>"));
    assert(ambiguous.isParsed);
    assert(extractMainContent(ambiguous.tree, false).text.length == 0);

    foreach (related; [
            "<article class='related'>" ~ editorialBody ~ "</article>",
            "<div class='related'><article>" ~ editorialBody ~ "</article></div>",
            "<article class='article related'>" ~ editorialBody ~ "</article>",
            "<div class='article related'><article>" ~ editorialBody ~ "</article></div>"]) {
        auto negative = parseHtml(cast(const(ubyte)[])("<body><p class='content'>" ~ shortWinner ~ "</p>" ~ related ~ "</body>"));
        assert(negative.isParsed);
        assert(extractMainContent(negative.tree, false).text.length == 0);
        assert(extractMainContentMarkdown(negative.tree).markdown.length == 0);
    }
}

unittest {
    import effects.html_tree : parseHtml;
    import effects.html_main_content_markdown : extractMainContentMarkdown;
    import std.algorithm.searching : canFind;
    string prose, other;
    foreach (_; 0 .. 20) {
        prose ~= "DUPLICATE ARTICLE PROSE. ";
        other ~= "DIFFERENT ARTICLE PROSE. ";
    }
    auto body = "<div itemprop='articleBody'><div>" ~ prose ~ "</div></div>";
    auto copy = "<div class='print'><div>" ~ prose ~ "</div></div>";
    auto start = "<main><div>";
    auto end = "</div></main>";
    auto parsed = parseHtml(cast(const(ubyte)[])(start ~ body ~ copy ~ end));
    assert(parsed.isParsed);
    auto result = extractMainContent(parsed.tree, false);
    auto markdown = extractMainContentMarkdown(parsed.tree);
    assert(result.status == MainContentStatus.selected);
    assert(result.text == prose[0 .. $ - 1]);
    assert(markdown.markdown.canFind("DUPLICATE ARTICLE PROSE"));
    assert(extractMainContent(parsed.tree, false, ExtractionMode.precision).status ==
        MainContentStatus.abstainedTie);
    auto structured = parseHtml(cast(const(ubyte)[])(
        "<script type='application/ld+json'>{\"articleBody\":\"" ~ other ~ "\"}</script>" ~
        start ~ body ~ copy ~ end));
    assert(structured.isParsed);
    assert(extractMainContent(structured.tree, false).status == MainContentStatus.selectedStructuredData);
    foreach (markup; ["<img src='/first.png' alt='Photo'>", "<a href='/first'>link</a>"]) {
        auto otherMarkup = markup == "<img src='/first.png' alt='Photo'>" ?
            "<img src='/second.png' alt='Photo'>" : "<a href='/second'>link</a>";
        auto media = parseHtml(cast(const(ubyte)[])(
            start ~ "<div>" ~ prose ~ markup ~ "</div><div>" ~ prose ~ otherMarkup ~ "</div>" ~ end));
        assert(media.isParsed);
        assert(extractMainContent(media.tree, false).status == MainContentStatus.abstainedTie);
        assert(extractMainContentMarkdown(media.tree).markdown.length == 0);
        auto sameMedia = parseHtml(cast(const(ubyte)[])(
            start ~ "<div>" ~ prose ~ markup ~ "</div><div>" ~ prose ~ markup ~ "</div>" ~ end));
        assert(sameMedia.isParsed);
        assert(extractMainContent(sameMedia.tree, false).status == MainContentStatus.selected);
        assert(extractMainContentMarkdown(sameMedia.tree).markdown.canFind("/first"));
    }
    auto repeatedBody = parseHtml(cast(const(ubyte)[])(
        "<div itemprop='articleBody'>" ~ copy ~ copy ~ "</div>"));
    assert(repeatedBody.isParsed);
    assert(extractMainContent(repeatedBody.tree, false).text == prose[0 .. $ - 1]);
    auto fragmentedCopy = "<div><span>" ~ prose[0 .. 240] ~ "</span><span>" ~ prose[240 .. $] ~ "</span></div>";
    auto repeatedLowerScore = parseHtml(cast(const(ubyte)[])(
        start ~ "<div itemprop='articleBody'><div>" ~ prose ~ "</div>" ~ fragmentedCopy ~ "</div>" ~ copy ~ end));
    assert(repeatedLowerScore.isParsed);
    assert(extractMainContent(repeatedLowerScore.tree, false).text == prose[0 .. $ - 1]);
    foreach (variant; [
            "<div><div>" ~ other ~ "</div></div>",
            "<div class='related'><div>" ~ prose ~ "</div></div>",
            "<article><div>" ~ prose ~ "</div></article>",
            "<div itemscope itemtype='https://schema.org/Article'><div>" ~ prose ~ "</div></div>"]) {
        auto ambiguous = parseHtml(cast(const(ubyte)[])(start ~ body ~ variant ~ end));
        assert(ambiguous.isParsed);
        assert(extractMainContent(ambiguous.tree, false).status == MainContentStatus.abstainedTie);
        assert(extractMainContentMarkdown(ambiguous.tree).markdown.length == 0);
    }
}

unittest {
    import effects.html_tree : parseHtml;
    import effects.html_main_content_markdown : extractMainContentMarkdown;
    import std.algorithm.searching : canFind;
    string first, second, third;
    foreach (_; 0 .. 30) first ~= "FIRST EDITORIAL BLOCK. ";
    foreach (_; 0 .. 20) {
        second ~= "SECOND EDITORIAL BLOCK. ";
        third ~= "THIRD EDITORIAL BLOCK. ";
    }
    auto body = "<div><span>" ~ first ~ "</span></div><div><span>" ~ second ~
        "</span></div><div><span>" ~ third ~ "</span></div>";
    auto explicitWrapper = parseHtml(cast(const(ubyte)[])(
        "<main><div class='articleMainText'>" ~ body ~
        "<div class='related'>UNRELATED CARD</div></div></main>"));
    assert(explicitWrapper.isParsed);
    auto result = extractMainContent(explicitWrapper.tree, false);
    auto md = extractMainContentMarkdown(explicitWrapper.tree);
    assert(result.status == MainContentStatus.selected);
    foreach (marker; ["FIRST EDITORIAL BLOCK", "SECOND EDITORIAL BLOCK", "THIRD EDITORIAL BLOCK"]) {
        assert(result.text.canFind(marker));
        assert(md.markdown.canFind(marker));
    }
    assert(!result.text.canFind("UNRELATED CARD"));
    assert(!md.markdown.canFind("UNRELATED CARD"));
    assert(!extractMainContent(explicitWrapper.tree, false, ExtractionMode.precision).text.canFind(
        "SECOND EDITORIAL BLOCK"));

    auto nestedOwnership = parseHtml(cast(const(ubyte)[])(
        "<main><div class='article-text'><div><span>" ~ first ~ "</span></div>"
        ~ "<div class='storybody'><div><span>" ~ second ~ "</span></div><div><span>" ~ third ~
        "</span></div></div></div></main>"));
    assert(nestedOwnership.isParsed);
    assert(extractMainContent(nestedOwnership.tree, false).text.canFind("FIRST EDITORIAL BLOCK"));
    assert(!extractMainContent(nestedOwnership.tree, false).text.canFind("SECOND EDITORIAL BLOCK"));
    assert(!extractMainContentMarkdown(nestedOwnership.tree).markdown.canFind("SECOND EDITORIAL BLOCK"));

    auto nearestOwnership = parseHtml(cast(const(ubyte)[])(
        "<main><div class='article-text'><div class='storybody'>" ~ body ~
        "</div><div>OUTSIDE NEAREST BODY</div></div></main>"));
    assert(nearestOwnership.isParsed);
    assert(extractMainContent(nearestOwnership.tree, false).text.canFind("SECOND EDITORIAL BLOCK"));
    assert(!extractMainContent(nearestOwnership.tree, false).text.canFind("OUTSIDE NEAREST BODY"));

    auto withFigure = parseHtml(cast(const(ubyte)[])(
        "<main><div class='articleMainText'>" ~ body ~
        "<figure><img src='/exhibit.png'><figcaption>EDITORIAL CAPTION</figcaption></figure></div></main>"));
    assert(withFigure.isParsed);
    assert(extractMainContent(withFigure.tree, false).text.canFind("EDITORIAL CAPTION"));
    assert(extractMainContentMarkdown(withFigure.tree).markdown.canFind("EDITORIAL CAPTION"));

    foreach (tag; ["form", "aside", "footer", "header", "button"]) {
        auto structuralChrome = parseHtml(cast(const(ubyte)[])(
            "<main><div class='articleMainText'>" ~ body ~ "<" ~ tag ~
            ">UNRELATED CHROME CONTENT</" ~ tag ~ "></div></main>"));
        assert(structuralChrome.isParsed);
        auto selected = extractMainContent(structuralChrome.tree, false);
        assert(selected.text.canFind("FIRST EDITORIAL BLOCK"));
        assert(!selected.text.canFind("UNRELATED CHROME CONTENT"));
        assert(!extractMainContentMarkdown(structuralChrome.tree).markdown.canFind("UNRELATED CHROME CONTENT"));
    }

    foreach (role; wrapperExcludedRoles ~ ["  unknown navigation  ", "\tmenu\nsearch"]) {
        auto ariaChrome = parseHtml(cast(const(ubyte)[])(
            "<main><div class='articleMainText'>" ~ body ~
            "<div role='" ~ role ~ "'><p>UNRELATED ROLE CONTENT</p></div></div></main>"));
        assert(ariaChrome.isParsed);
        assert(extractMainContent(ariaChrome.tree, false).text.canFind("FIRST EDITORIAL BLOCK"));
        assert(!extractMainContent(ariaChrome.tree, false).text.canFind("UNRELATED ROLE CONTENT"));
        assert(!extractMainContentMarkdown(ariaChrome.tree).markdown.canFind("UNRELATED ROLE CONTENT"));
    }
    auto chromeRoot = parseHtml(cast(const(ubyte)[])(
        "<main><div class='articleMainText' role='navigation'>" ~ body ~ "</div></main>"));
    assert(chromeRoot.isParsed);
    assert(!extractMainContent(chromeRoot.tree, false).text.canFind("SECOND EDITORIAL BLOCK"));
    auto articleRoleRoot = parseHtml(cast(const(ubyte)[])(
        "<main><div class='articleMainText' role='article'>" ~ body ~ "</div></main>"));
    assert(articleRoleRoot.isParsed);
    assert(extractMainContent(articleRoleRoot.tree, false).text.canFind("SECOND EDITORIAL BLOCK"));

    // Pin the explicit role/control vocabulary without conflating
    // content-bearing widgets with ordinary editorial structure.
    bool boundaryFor(HtmlNode node) { return wrapperExpansionBoundary(node); }
    foreach (tag; wrapperExcludedControls)
        assert(boundaryFor(HtmlNode(HtmlNodeKind.element, size_t.max, tag, null, null)));
    assert(boundaryFor(HtmlNode(HtmlNodeKind.element, size_t.max, "input", null, null)));
    assert(!boundaryFor(HtmlNode(HtmlNodeKind.element, size_t.max, "input", null,
        [HtmlAttribute("type", "hidden")])));
    foreach (role; ["grid", "gridcell", "tree", "treeitem", "treegrid", "link", "tabpanel",
            "paragraph", "notnavigation", "separator"])
        assert(!boundaryFor(HtmlNode(HtmlNodeKind.element, size_t.max, "div", null,
            [HtmlAttribute("role", role)])));
    assert(boundaryFor(HtmlNode(HtmlNodeKind.element, size_t.max, "div", null,
        [HtmlAttribute("role", "separator"), HtmlAttribute("tabindex", "0")])));

    auto controls = parseHtml(cast(const(ubyte)[])(
        "<main><div class='articleMainText'>" ~ body ~
        "<fieldset><label>UNRELATED OPTION CONTENT</label>"
        ~ "<select><option>UNRELATED OPTION CONTENT</option></select>"
        ~ "<datalist><option>UNRELATED OPTION CONTENT</option></datalist></fieldset></div></main>"));
    assert(controls.isParsed);
    assert(extractMainContent(controls.tree, false).text.canFind("FIRST EDITORIAL BLOCK"));
    assert(!extractMainContent(controls.tree, false).text.canFind("UNRELATED OPTION CONTENT"));
    assert(!extractMainContentMarkdown(controls.tree).markdown.canFind("UNRELATED OPTION CONTENT"));
    auto editorialRole = parseHtml(cast(const(ubyte)[])(
        "<main><div class='articleMainText'>" ~ body ~
        "<div role='paragraph'><p>Editorial topic includes navigation menus.</p></div></div></main>"));
    assert(editorialRole.isParsed);
    assert(extractMainContent(editorialRole.tree, false).text.canFind("Editorial topic includes navigation menus."));

    foreach (markup; [
            "<div class='content'>" ~ body ~ "</div>",
            "<div class='article-text'><div><span>" ~ first ~ "</span></div>"
                ~ "<div><a href='/elsewhere'>" ~ second ~ third ~ "</a></div></div>",
            "<div class='entry-content'><div><p>" ~ first ~ "</p></div>"
                ~ "<ul><li><span>" ~ second ~ "</span></li><li><span>" ~ third ~
                "</span></li></ul></div>",
            "<div class='article-text'><div><span>" ~ first ~ "</span></div>"
                ~ "<div class='article related'><span>" ~ second ~ "</span></div>"
                ~ "<div><span>" ~ third ~ "</span></div></div>",
            "<div class='article-text'><div><span>" ~ first ~ "</span></div>"
                ~ "<div itemscope itemtype='https://schema.org/Person'><span>" ~ second ~
                "</span><span>" ~ third ~ "</span></div></div>",
            "<div class='entry-content'>" ~ second[0 .. 200] ~ "<div><p>" ~ first ~ "</p></div>" ~
                third[0 .. 200] ~ "</div>",
            "<div class='article-text'><div><span>" ~ first ~ "</span></div>"
                ~ "<div itemscope itemtype='https://schema.org/NewsArticle'><span>" ~ second ~ third ~
                "</span></div></div>"]) {
        auto parsed = parseHtml(cast(const(ubyte)[])("<main>" ~ markup ~ "</main>"));
        assert(parsed.isParsed);
        auto selected = extractMainContent(parsed.tree, false);
        // Negative evidence cannot trigger wrapper expansion. Independent
        // roots may still be selected by the ordinary scoring contract.
        assert(!(selected.text.canFind("FIRST EDITORIAL BLOCK") &&
            selected.text.canFind("SECOND EDITORIAL BLOCK")));
    }
}

unittest {
    import effects.html_tree : parseHtml;
    import effects.html_main_content_markdown : extractMainContentMarkdown;
    import effects.html_markdown : MarkdownRenderOptions;
    import std.algorithm.searching : canFind;
    string editorial, consent;
    foreach (_; 0 .. 12) editorial ~= "EDITORIAL BODY sentence about a public civic event. ";
    foreach (_; 0 .. 25) consent ~= "CONSENT OVERLAY lengthy wording describing optional settings. ";
    auto article = "<article><p>" ~ editorial ~ "</p></article>";
    foreach (attrs; [
            "class='cookie-consent-dialog' role='dialog' aria-modal='true'",
            "class='cookiesbanner_container'", "id='cookiecontrolwrapper'",
            "class='cookie-notice-inner'", "class='cookie-popup'",
            "id='cookie-consent-popup'", "class='cookieWarning' role='dialog' aria-modal='true'",
            "class='cookie-overlay'", "class='cookie-banner-content'",
            "class='cookie' role='dialog' aria-modal='true'",
            "class='cookie' role='  unknown dialog  ' aria-modal='true'"]) {
        auto overlay = "<div " ~ attrs ~ "><p>" ~ consent ~ "</p></div>";
        auto parsed = parseHtml(cast(const(ubyte)[])("<main>" ~ article ~ "</main>" ~ overlay));
        assert(parsed.isParsed);
        foreach (mode; [ExtractionMode.standard, ExtractionMode.recall, ExtractionMode.precision]) {
            auto selected = extractMainContent(parsed.tree, false, mode);
            auto md = extractMainContentMarkdown(parsed.tree, MarkdownRenderOptions.init, mode);
            assert(selected.text.canFind("EDITORIAL BODY"));
            assert(!selected.text.canFind("CONSENT OVERLAY"));
            assert(!md.markdown.canFind("CONSENT OVERLAY"));
            assert(md.markdown.canFind("EDITORIAL BODY"));
        }
        auto only = parseHtml(cast(const(ubyte)[])overlay);
        assert(only.isParsed);
        assert(extractMainContent(only.tree, false).text.length == 0);
        assert(extractMainContentMarkdown(only.tree).markdown.length == 0);
        auto embedded = parseHtml(cast(const(ubyte)[])(
            "<article><p>" ~ editorial ~ "</p>" ~ overlay ~ "</article>"));
        assert(embedded.isParsed);
        assert(extractMainContent(embedded.tree, false).text.canFind("EDITORIAL BODY"));
        assert(!extractMainContent(embedded.tree, false).text.canFind("CONSENT OVERLAY"));
        assert(!extractMainContentMarkdown(embedded.tree).markdown.canFind("CONSENT OVERLAY"));
    }
    foreach (markup; [
            "<article class='cookie-notice'><p>" ~ editorial ~ "</p></article>",
            "<div class='cookie-notice article-content'><p>" ~ editorial ~ "</p></div>",
            "<div class='cookie'><p>" ~ editorial ~ "</p></div>",
            "<div class='cookie-consent'><p>" ~ editorial ~ "</p></div>",
            "<div class='cookie-notice' role='main'><p>" ~ editorial ~ "</p></div>",
            "<div class='cookie-banner'>" ~ article ~ "</div>",
            "<div role='dialog' aria-modal='true'><p>" ~ editorial ~ "</p></div>",
            "<div class='modal'><p>" ~ editorial ~ "</p></div>"]) {
        auto legitimate = parseHtml(cast(const(ubyte)[])markup);
        assert(legitimate.isParsed);
        assert(extractMainContent(legitimate.tree, false).text.canFind("EDITORIAL BODY"));
    }
    foreach (scopeMarkup; [
            "<main><p>" ~ editorial ~ "</p></main>",
            "<div role='article'><p>" ~ editorial ~ "</p></div>",
            "<div role='main'><p>" ~ editorial ~ "</p></div>",
            "<div role='  unknown document  '><p>" ~ editorial ~ "</p></div>",
            "<div itemprop='articleBody text'><p>" ~ editorial ~ "</p></div>"]) {
        auto legitimate = parseHtml(cast(const(ubyte)[])(
            "<div class='cookie-banner'>" ~ scopeMarkup ~ "</div>"));
        assert(legitimate.isParsed);
        assert(extractMainContent(legitimate.tree, false).text.canFind("EDITORIAL BODY"));
        assert(extractMainContentMarkdown(legitimate.tree).markdown.canFind("EDITORIAL BODY"));
    }
    foreach (type; editorialSchemaTypes) {
        auto attrs = " itemscope itemtype='https://schema.org/" ~ type ~ "'";
        foreach (markup; [
                "<div class='cookie-banner'" ~ attrs ~ "><p>" ~ editorial ~ "</p></div>",
                "<div class='cookie-banner'><div" ~ attrs ~ "><p>" ~ editorial ~ "</p></div></div>"]) {
            auto legitimate = parseHtml(cast(const(ubyte)[])markup);
            assert(legitimate.isParsed);
            assert(extractMainContent(legitimate.tree, false).text.canFind("EDITORIAL BODY"));
            assert(extractMainContentMarkdown(legitimate.tree).markdown.canFind("EDITORIAL BODY"));
        }
    }
    auto multipleTypes = parseHtml(cast(const(ubyte)[])(
        "<div class='cookie-banner'><div itemscope itemtype='https://schema.org/Thing https://schema.org/AnalysisNewsArticle'>"
        ~ "<p>" ~ editorial ~ "</p></div></div>"));
    assert(multipleTypes.isParsed);
    assert(extractMainContent(multipleTypes.tree, false).text.canFind("EDITORIAL BODY"));

    foreach (attrs; ["itemscope itemtype='https://schema.org/AnalysisNewsArticle'",
            "itemprop='articleBody'"]) {
        auto typedModal = parseHtml(cast(const(ubyte)[])(
            "<div class='cookie-consent-dialog' role='dialog' aria-modal='true' " ~ attrs ~
            "><p>" ~ consent ~ "</p></div>"));
        assert(typedModal.isParsed);
        assert(extractMainContent(typedModal.tree, false).text.length == 0);
        assert(extractMainContentMarkdown(typedModal.tree).markdown.length == 0);
    }
    auto modalDocument = "<div role='dialog' aria-modal='true'><div role='document'>" ~
        "<p>" ~ consent ~ "</p></div></div>";
    auto nestedModal = parseHtml(cast(const(ubyte)[])(
        "<div class='cookie-banner'>" ~ modalDocument ~ "</div>"));
    assert(nestedModal.isParsed);
    assert(extractMainContent(nestedModal.tree, false).text.length == 0);
    assert(extractMainContentMarkdown(nestedModal.tree).markdown.length == 0);

    auto editorialSibling = parseHtml(cast(const(ubyte)[])(
        "<div class='cookie-banner'>" ~ modalDocument ~ article ~ "</div>"));
    assert(editorialSibling.isParsed);
    auto siblingText = extractMainContent(editorialSibling.tree, false);
    auto siblingMarkdown = extractMainContentMarkdown(editorialSibling.tree);
    assert(siblingText.text.canFind("EDITORIAL BODY"));
    assert(!siblingText.text.canFind("CONSENT OVERLAY"));
    assert(siblingMarkdown.markdown.canFind("EDITORIAL BODY"));
    assert(!siblingMarkdown.markdown.canFind("CONSENT OVERLAY"));

    auto genericModal = parseHtml(cast(const(ubyte)[])(
        "<div role='dialog' aria-modal='true'><div role='document'><p>" ~ editorial ~
        "</p></div></div>"));
    assert(genericModal.isParsed);
    assert(extractMainContent(genericModal.tree, false).text.canFind("EDITORIAL BODY"));

    foreach (tag; ["article", "main"]) {
        auto editorialModal = parseHtml(cast(const(ubyte)[])(
            "<div class='cookie-banner'><" ~ tag ~
            "><div role='dialog' aria-modal='true'><div role='document'><p>" ~ editorial ~
            "</p></div></div></" ~ tag ~ "></div>"));
        assert(editorialModal.isParsed);
        assert(extractMainContent(editorialModal.tree, false).text.canFind("EDITORIAL BODY"));
        assert(extractMainContentMarkdown(editorialModal.tree).markdown.canFind("EDITORIAL BODY"));
    }

    auto hidden = parseHtml(cast(const(ubyte)[])(
        "<article style='display:none'><p>" ~ editorial ~ "</p></article>" ~
        "<div class='cookie-banner'><p>" ~ consent ~ "</p></div>"));
    assert(hidden.isParsed);
    assert(extractMainContent(hidden.tree, false).text.length == 0);
    auto structuredChrome = parseHtml(cast(const(ubyte)[])(
        "<div class='cookie-banner'><script type='application/ld+json'>{\"articleBody\":\"" ~
        consent ~ "\"}</script></div>"));
    assert(structuredChrome.isParsed);
    assert(extractMainContent(structuredChrome.tree, false).text.length == 0);
}

unittest {
    import effects.html_tree : parseHtml;
    import effects.html_main_content_markdown : extractMainContentMarkdown;
    import std.algorithm.searching : canFind;

    string first, second, third;
    foreach (_; 0 .. 30) first ~= "FIRST DOC DETAILS. ";
    foreach (_; 0 .. 10) {
        second ~= "SECOND DOC DETAILS. ";
        third ~= "THIRD DOC DETAILS. ";
    }
    auto sections = "<section><section><h2>First heading</h2><p>" ~ first ~
        "</p><pre>code first()</pre></section><section><h2>Second heading</h2><p>" ~ second ~
        "</p><pre>code second()</pre></section><section><h2>Third heading</h2><p>" ~ third ~
        "</p><pre>code third()</pre></section></section>";
    auto parsed = parseHtml(cast(const(ubyte)[])("<main>" ~ sections ~ "<nav>UNRELATED NAV</nav></main>"));
    assert(parsed.isParsed);
    foreach (mode; [ExtractionMode.standard, ExtractionMode.recall]) {
        auto plain = extractMainContent(parsed.tree, false, mode);
        auto md = extractMainContentMarkdown(parsed.tree, mode: mode);
        assert(plain.status == MainContentStatus.selected);
        foreach (marker; ["FIRST DOC", "SECOND DOC", "THIRD DOC", "code second()"]) {
            assert(plain.text.canFind(marker), "omitted documentation: " ~ marker);
            assert(md.markdown.canFind(marker), "omitted Markdown documentation: " ~ marker);
        }
        assert(!plain.text.canFind("UNRELATED NAV") && !md.markdown.canFind("UNRELATED NAV"));
    }
    assert(!extractMainContent(parsed.tree, false, ExtractionMode.precision).text.canFind("SECOND DOC"));
    auto multiple = parseHtml(cast(const(ubyte)[])("<main>" ~ sections ~ "</main><main>OTHER LANDMARK</main>"));
    assert(multiple.isParsed);
    assert(!extractMainContent(multiple.tree, false).text.canFind("SECOND DOC"));
    auto separate = parseHtml(cast(const(ubyte)[])("<main>" ~ sections ~
        "<article><p>UNRELATED ARTICLE CARD</p></article>" ~
        "<div itemscope itemtype='https://schema.org/Product'><p>UNRELATED PRODUCT</p></div></main>"));
    assert(separate.isParsed);
    auto isolated = extractMainContent(separate.tree, false);
    assert(!isolated.text.canFind("UNRELATED ARTICLE") && !isolated.text.canFind("UNRELATED PRODUCT"));

    auto firstSection = "<section><h2>First heading</h2><p>" ~ first ~
        "</p><pre>code first()</pre></section>";
    auto additional = "<section><h2>Second heading</h2><p>" ~ second ~
        "</p><pre>code second()</pre></section><section><h2>Third heading</h2><p>" ~ third ~
        "</p><pre>code third()</pre></section>";
    foreach (foreign; ["<div itemscope itemtype='https://schema.org/Product'>",
            "<div class='article-text'>", "<div role='navigation'>",
            "<div class='article related'>"]) {
        auto blocked = parseHtml(cast(const(ubyte)[])("<main><section>" ~ firstSection ~
            foreign ~ additional ~ "</div></section></main>"));
        assert(blocked.isParsed);
        auto result = extractMainContent(blocked.tree, false);
        assert(result.text.canFind("FIRST DOC"));
        assert(!result.text.canFind("SECOND DOC"));
    }
    // Neutral-class structural chrome can survive the ordinary subtree
    // filter. It must not become newly visible via documentation promotion.
    foreach (tag; ["form", "aside", "header", "footer"]) {
        auto blocked = parseHtml(cast(const(ubyte)[])("<main><section>" ~ firstSection ~
            additional ~ "<" ~ tag ~ ">UNRELATED STRUCTURAL CHROME</" ~ tag ~
            "></section></main>"));
        assert(blocked.isParsed);
        auto result = extractMainContent(blocked.tree, false);
        assert(result.text.canFind("FIRST DOC"));
        assert(!result.text.canFind("UNRELATED STRUCTURAL CHROME"));
        assert(!extractMainContentMarkdown(blocked.tree).markdown.canFind("UNRELATED STRUCTURAL CHROME"));
    }
    auto figure = parseHtml(cast(const(ubyte)[])("<main><section>" ~ firstSection ~
        additional ~ "<figure><img src='/chart.png' alt='Chart'><figcaption>DOCUMENTATION CAPTION</figcaption></figure></section></main>"));
    assert(figure.isParsed);
    auto figResult = extractMainContent(figure.tree, false);
    assert(figResult.text.canFind("SECOND DOC") && figResult.text.canFind("DOCUMENTATION CAPTION"));
    assert(extractMainContentMarkdown(figure.tree).markdown.canFind("/chart.png"));

    // Empty or visually unavailable shells must not corroborate an
    // otherwise generic multi-section page as documentation.
    auto proseOnly = "<section><h2>First heading</h2><p>" ~ first ~
        "</p></section><section><h2>Second heading</h2><p>" ~ second ~
        "</p></section><section><h2>Third heading</h2><p>" ~ third ~ "</p></section>";
    foreach (shell; ["<pre></pre>", "<pre> \n\t </pre>",
            "<pre style='display:none'>hidden code()</pre>",
            "<pre hidden>streaming code()</pre>",
            "<pre aria-hidden='true'>hidden code()</pre>",
            "<dl></dl><code></code><code> </code><code> </code>"]) {
        auto unsupported = parseHtml(cast(const(ubyte)[])("<main><section>" ~
            proseOnly ~ shell ~ "</section></main>"));
        assert(unsupported.isParsed);
        assert(!extractMainContent(unsupported.tree, false).text.canFind("SECOND DOC"));
    }
    foreach (shell; ["<h2></h2>", "<h2> \n </h2>",
            "<h2 style='display:none'>Hidden heading</h2>",
            "<h2 hidden>Hidden heading</h2>", "<h2>...</h2>"]) {
        auto unsupported = parseHtml(cast(const(ubyte)[])("<main><section><section>" ~ shell ~
            "<p>" ~ first ~ "</p><pre>code example()</pre></section><section>" ~ shell ~
            "<p>" ~ second ~ "</p></section><section>" ~ shell ~ "<p>" ~ third ~
            "</p></section></section></main>"));
        assert(unsupported.isParsed);
        assert(!extractMainContent(unsupported.tree, false).text.canFind("SECOND DOC"));
    }
    auto definitions = parseHtml(cast(const(ubyte)[])("<main><section>" ~ proseOnly ~
        "<dl><dt>Term</dt><dd>Definition</dd></dl><code>alpha()</code>" ~
        "<code>beta()</code><code>gamma()</code></section></main>"));
    assert(definitions.isParsed);
    assert(extractMainContent(definitions.tree, false).text.canFind("SECOND DOC"));
    auto multilingual = parseHtml(cast(const(ubyte)[])("<main><section>" ~
        "<section><h2>一</h2><p>" ~ first ~ "</p><pre>[]</pre></section>" ~
        "<section><h2>ثان</h2><p>" ~ second ~ "</p></section>" ~
        "<section><h2>三</h2><p>" ~ third ~ "</p></section></section></main>"));
    assert(multilingual.isParsed);
    assert(extractMainContent(multilingual.tree, false).text.canFind("SECOND DOC"));

    // Ordinary article recovery remains isolated from a surrounding
    // documentation-looking landmark; no cross-article expansion.
    auto article = parseHtml(cast(const(ubyte)[])("<main><article>" ~ sections ~
        "</article><section><h2>Outside heading</h2><p>UNRELATED OUTSIDE</p><pre>code outside()</pre></section></main>"));
    assert(article.isParsed);
    assert(!extractMainContent(article.tree, false).text.canFind("UNRELATED OUTSIDE"));
}

unittest {
    import effects.html_tree : parseHtml;
    import effects.html_main_content_markdown : extractMainContentMarkdown;
    import std.algorithm.searching : canFind;
    string first, second;
    foreach (_; 0 .. 8) {
        first ~= "FIRST LEGACY PARAGRAPH. ";
        second ~= "NEXT LEGACY PARAGRAPH. ";
    }
    auto prose = "<p>" ~ first ~ "</p><p>" ~ second ~ "</p>";
    auto parsed = parseHtml(cast(const(ubyte)[])(
        "<table><tr><td>" ~ prose ~ "</td></tr></table>"));
    assert(parsed.isParsed);
    auto result = extractMainContent(parsed.tree, false);
    auto md = extractMainContentMarkdown(parsed.tree);
    assert(result.status == MainContentStatus.selected);
    assert(result.text.canFind("FIRST LEGACY PARAGRAPH"));
    assert(result.text.canFind("NEXT LEGACY PARAGRAPH"));
    assert(md.markdown.canFind("FIRST LEGACY PARAGRAPH"));
    assert(md.markdown.canFind("NEXT LEGACY PARAGRAPH"));
    assert(extractMainContent(parsed.tree, false, ExtractionMode.precision).text.length == 0);
    auto distinctFormatting = parseHtml(cast(const(ubyte)[])(
        "<table><tr><td><p>" ~ first ~ "</p><p>" ~ second[0 .. $ - 11] ~
        "<em>" ~ second[$ - 11 .. $] ~ "</em></p></td></tr></table>"));
    assert(distinctFormatting.isParsed);
    assert(extractMainContent(distinctFormatting.tree, false).text.canFind("NEXT LEGACY PARAGRAPH"));

    foreach (markup; [
            "<div itemscope itemtype='https://schema.org/Product'><table><tr><td>" ~ prose ~ "</td></tr></table></div>",
            "<table><tr><td><p>" ~ first ~ "</p><p>" ~ first[0 .. $ - 11] ~
                "<em>" ~ first[$ - 11 .. $] ~ "</em></p></td></tr></table>",
            "<table><tr><td class='related'>" ~ prose ~ "</td></tr></table>",
            "<table><tr><td><p>" ~ first ~ "</p><p>" ~ first ~ "</p></td></tr></table>",
            "<div role='navigation'>" ~ prose ~ "</div>",
            "<div style='display:none'>" ~ prose ~ "</div>",
            "<div class='hidden'>" ~ prose ~ "</div>",
            "<div aria-hidden='true'>" ~ prose ~ "</div>",
            "<div hidden>" ~ prose ~ "</div>",
            "<table><tr><td>" ~ prose ~ "<form>UNRELATED CONTROL</form></td></tr></table>"]) {
        auto bad = parseHtml(cast(const(ubyte)[])markup);
        assert(bad.isParsed);
        assert(extractMainContent(bad.tree, false).text.length == 0);
    }
}

version(unittest) {
private bool referenceConsentOverlay(const ref HtmlTree tree, size_t index) pure {
    const ref node = tree.nodes[index];
    if (consentModal(node)) {
        if (explicitConsentOverlay(node)) return true;
        // A modal descendant of an explicitly marked consent container
        // inherits its consent context, not a generic modal elsewhere.
        for (size_t parent = node.parentIndex; parent != size_t.max;
                parent = tree.nodes[parent].parentIndex) {
            // A genuine article/main scope owns its own dialogs. The
            // ambiguous outer consent-like marker cannot cross that scope.
            if (explicitEditorialScope(tree.nodes[parent])) return false;
            if (explicitConsentOverlay(tree.nodes[parent])) return true;
        }
        return false;
    }
    if (!explicitConsentOverlay(node)) return false;
    foreach (i; index + 1 .. endOf(tree, index)) {
        ref const descendant = tree.nodes[i];
        if (descendant.kind != HtmlNodeKind.element || !explicitEditorialScope(descendant))
            continue;
        bool visible = true;
        for (size_t j = i; j != index; j = tree.nodes[j].parentIndex)
            // Editorial semantics within a modal UI do not establish
            // that its outer consent wrapper is page content.
            if (explicitlyHidden(tree.nodes[j]) || hiddenTag(tree.nodes[j].name) ||
                    consentModal(tree.nodes[j])) {
                visible = false;
                break;
            }
        if (visible) return false;
    }
    return true;
}

}

unittest {
    import effects.html_tree : parseHtml;
    // Cross-product of wrapper, scope and visibility combinations; check
    // against the prior definition, including modal/editorial precedence.
    immutable string[] wrappers = [
        "<div>", "<div class='cookie-banner'>", "<div class='cookie-banner' hidden>",
        "<article>", "<div role='document'>", "<div role='dialog' aria-modal='true'>",
        "<div class='cookie-banner' role='dialog' aria-modal='true'>",
        "<div style='display:none'>"
    ];
    foreach (outer; wrappers)
        foreach (middle; wrappers)
            foreach (inner; wrappers) {
                const html = outer ~ middle ~ inner ~ "<main>Text</main>";
                auto parsed = parseHtml(cast(const(ubyte)[])html, "UTF-8", "fixture");
                assert(parsed.isParsed);
                const facts = consentOverlayIndex(parsed.tree);
                foreach (i; 0 .. parsed.tree.nodes.length)
                    assert(confirmedConsentOverlay(facts, i) == referenceConsentOverlay(parsed.tree, i));
            }
    // Deeper equivalent trees exercise the formerly repeated subtree walk.
    string deep;
    foreach (_; 0 .. 64) deep ~= "<div class='cookie-banner'>";
    deep ~= "<article><p>Editorial scope</p></article>";
    foreach (_; 0 .. 64) deep ~= "</div>";
    auto parsed = parseHtml(cast(const(ubyte)[])deep, "UTF-8", "fixture");
    assert(parsed.isParsed);
    const facts = consentOverlayIndex(parsed.tree);
    assert(facts.length == parsed.tree.nodes.length);
    foreach (i; 0 .. facts.length)
        assert(confirmedConsentOverlay(facts, i) == referenceConsentOverlay(parsed.tree, i));
}

unittest {
    import effects.html_tree : parseHtml;
    auto parsed = parseHtml(cast(const(ubyte)[])(
        "<article><p>Same text.</p><div class='related'><p>Same text.</p></div>" ~
        "<p>Same text.</p><nav>Navigation</nav><p><b>Other text.</b></p></article>"));
    assert(parsed.isParsed);
    size_t root = size_t.max;
    foreach (i, ref const node; parsed.tree.nodes) if (node.name == "article") root = i;
    assert(root != size_t.max);
    foreach (mode; [ExtractionMode.standard, ExtractionMode.precision, ExtractionMode.recall]) {
        auto original = selectedContentTree(parsed.tree, root, mode);
        auto mapped = selectedContentTreeWithSourceNodes(parsed.tree, root, mode);
        assert(original.nodes == mapped.tree.nodes && original.observedBytes == mapped.tree.observedBytes);
        assert(mapped.sourceNodes.length == mapped.tree.nodes.length && mapped.sourceNodes[0] == root);
        foreach (i, source; mapped.sourceNodes) {
            const ref node = parsed.tree.nodes[source];
            assert(mapped.tree.nodes[i].name == node.name && mapped.tree.nodes[i].text == node.text);
            if (i) {
                assert(source > mapped.sourceNodes[i-1]);
                assert(mapped.sourceNodes[mapped.tree.nodes[i].parentIndex] == node.parentIndex);
            }
        }
    }
}

// A long page-level legal footer previously won root selection even when
// substantive article content was present. Local editorial footers remain
// eligible; explicit contentinfo landmarks are site-level boilerplate.
unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    string prose = "BridgeMarker the local council resumed the bridge replacement project " ~
        "after a safety inspection confirmed the supporting foundations were intact. " ~
        "Engineers will restore footpaths and bicycle lanes during the work and notify " ~
        "residents before every closure.";
    string disclaimer;
    foreach (_; 0 .. 5)
        disclaimer ~= "FooterMarker visitors must read the terms and conditions, limitations, " ~
            "supplementary notices, conditions and schedules incorporated into them. ";
    foreach (footer; ["<footer><p>" ~ disclaimer ~ "</p></footer>",
            "<div role='contentinfo'><p>" ~ disclaimer ~ "</p></div>"]) {
        auto parsed = parseHtml(cast(const(ubyte)[]) ("<article><p>" ~ prose ~
            "</p></article>" ~ footer));
        assert(parsed.isParsed);
        auto result = extractMainContent(parsed.tree, false);
        assert(result.status == MainContentStatus.selected);
        assert(result.text.canFind("BridgeMarker"));
        assert(!result.text.canFind("FooterMarker"));
    }
    auto local = parseHtml(cast(const(ubyte)[]) ("<article><footer><p>" ~ prose ~
        "</p></footer></article>"));
    assert(local.isParsed);
    assert(extractMainContent(local.tree, false).text.canFind("BridgeMarker"));
}

// Head metadata and non-visible template descendants cannot independently
// win the primary DOM extraction. Metadata parsing and explicit structured
// fallback remain separate paths; this is only a root-ownership fence.
unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    string article = "EditorialMarker the local council resumed the bridge replacement project " ~
        "after safety inspectors confirmed that its supporting foundations were intact. " ~
        "Engineers will restore the footpaths and bicycle lanes during construction and " ~
        "notify residents before every temporary closure.";
    string metadata;
    foreach (_; 0 .. 8)
        metadata ~= "MetadataMarker publication title and description are not the independent editorial body. ";
    auto parsed = parseHtml(cast(const(ubyte)[]) ("<html><head><title>" ~ metadata ~
        "</title></head><body><article><p>" ~ article ~ "</p></article></body></html>"));
    assert(parsed.isParsed);
    auto result = extractMainContent(parsed.tree, false);
    assert(result.status == MainContentStatus.selected);
    assert(result.text.canFind("EditorialMarker") && !result.text.canFind("MetadataMarker"));
}

unittest {
    import effects.html_tree : parseHtml;
    import effects.html_main_content_markdown : extractMainContentMarkdown;
    import std.algorithm.searching : canFind;
    string first, second, widget;
    foreach (_; 0 .. 6)
        first ~= "The council restored the public garden and planted fruit trees. ";
    foreach (_; 0 .. 6)
        second ~= "Residents repaired footpaths and agreed to monitor the local water levels. ";
    foreach (_; 0 .. 2)
        widget ~= "Unrelated markup value and source attribution. ";
    auto textArea = "<div class='republish-popup'><textarea>&lt;p&gt;" ~ first ~
        "&lt;/p&gt;&lt;p&gt;" ~ second ~ "&lt;/p&gt;&lt;div&gt;" ~ widget ~
        "&lt;/div&gt;</textarea></div>";
    auto body = "<p>" ~ first ~ "</p><p>" ~ second ~ "</p>";
    foreach (source; [
            "<article>" ~ body ~ "</article>" ~ textArea,
            "<article>" ~ body ~ textArea ~ "</article>",
            "<body class='theme-header theme-footer' itemscope itemtype='https://schema.org/WebPage'><article>" ~ body ~ "</article>" ~ textArea ~ "</body>"]) {
        auto parsed = parseHtml(cast(const(ubyte)[])source);
        assert(parsed.isParsed);
        auto plain = extractMainContent(parsed.tree);
        auto md = extractMainContentMarkdown(parsed.tree);
        assert(plain.text.canFind("public garden") && plain.text.canFind("local water levels"));
        assert(!plain.text.canFind("Unrelated markup value") && !md.markdown.canFind("Unrelated markup value"));
    }
    auto duplicateValue = "&lt;p&gt;" ~ first ~ "&lt;/p&gt;&lt;p&gt;" ~ second ~
        "&lt;/p&gt;&lt;div&gt;" ~ widget ~ "&lt;/div&gt;";
    foreach (sample; [
            "<div class='republish'><textarea disabled>" ~ duplicateValue ~ "</textarea></div>",
            "<fieldset class='republish' disabled><textarea>" ~ duplicateValue ~ "</textarea></fieldset>",
            "<fieldset class='republish' disabled><legend>FIRST</legend><legend><textarea>" ~ duplicateValue ~ "</textarea></legend></fieldset>",
            "<div class='republish'><textarea readonly>" ~ duplicateValue ~ "</textarea></div>",
            "<div class='republish'><pre><textarea>" ~ duplicateValue ~ "</textarea></pre></div>"]) {
        auto parsed = parseHtml(cast(const(ubyte)[])("<article>" ~ body ~ sample ~ "</article>"));
        assert(parsed.isParsed);
        foreach (i, ref const node; parsed.tree.nodes)
            if (node.name == "textarea") assert(!duplicatedRepublishControl(parsed.tree, i));
        assert(extractMainContent(parsed.tree).text.canFind("Unrelated markup value"));
    }
    auto firstLegend = parseHtml(cast(const(ubyte)[])("<article>" ~ body ~
        "<fieldset class='republish' disabled><legend><textarea>" ~ duplicateValue ~
        "</textarea></legend></fieldset></article>"));
    assert(firstLegend.isParsed);
    assert(!extractMainContent(firstLegend.tree).text.canFind("Unrelated markup value"));
    // Ordinary editable documents and uncorroborated markup are not chrome.
    foreach (sample; ["<textarea>" ~ first ~ second ~ "EDITOR SAMPLE</textarea>",
            "<textarea readonly>" ~ first ~ second ~ "READONLY SAMPLE</textarea>",
            "<div class='republish'><textarea disabled>" ~ first ~ second ~ "DISABLED SAMPLE</textarea></div>",
            "<fieldset disabled><legend>FILE SETTINGS</legend><textarea>" ~ first ~ second ~ "INHERITED SAMPLE</textarea></fieldset>",
            "<div class='republish'><textarea>&lt;p&gt;" ~ first ~ second ~ "UNCORROBORATED SAMPLE&lt;/p&gt;</textarea></div>",
            "<pre><textarea>" ~ first ~ second ~ "EXPLICIT CODE SAMPLE</textarea></pre>"]) {
        auto parsed = parseHtml(cast(const(ubyte)[])sample);
        assert(parsed.isParsed);
        assert(extractMainContent(parsed.tree).text.canFind("SAMPLE"));
    }
}
