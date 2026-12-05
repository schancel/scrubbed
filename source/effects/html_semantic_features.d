/// Experimental versioned structural facts for one bounded flat HTML tree.
/// These are observations, not ownership decisions or extraction policy.
module effects.html_semantic_features;

import effects.html_tree : HtmlTree, HtmlNode, HtmlAttribute, HtmlNodeKind, maxNodes,
    maxDepth, maxObservationBytes, maxAttributesPerNode;
import effects.html_tree_walk : hiddenTag, white;
import std.math : log1p, isFinite;

enum semanticFeatureSchema = "scrubbed.semantic-dom.v1";
enum semanticPageFeatureCount = 48;
alias SemanticPageVector = float[semanticPageFeatureCount];
enum string[semanticPageFeatureCount] semanticPageFeatureNames = [
    "logNodes", "logElements", "logVisibleBytes", "logParagraphs", "logParagraphBytes",
    "meanParagraphBytes", "largestParagraphFraction", "linkByteFraction", "visibleBytePerElement",
    "maxDepth", "meanDepth", "meanElementChildren", "maxElementChildren", "repeatedSiblingFraction",
    "articleCount", "mainCount", "articleBodyCount", "articleTextFraction", "largestArticleFraction",
    "headingCount", "h1Count", "listCount", "listItemCount", "quoteCount", "codeCount", "preCount",
    "tableCount", "tableRowCount", "definitionCount", "discussionCount", "replyCount",
    "discussionTextFraction", "bylineCount", "timestampCount", "navCount", "chromeCount",
    "formCount", "controlCount", "hiddenElementFraction", "anchorCount", "imageCount",
    "ogArticleEvidence", "schemaArticleEvidence", "schemaDiscussionEvidence", "explicitLanguage",
    "logLargestProseRegionBytes", "secondProseRegionFraction", "proseRegionCount"
];

enum uint semanticNoNode = uint.max;
enum SemanticNodeFlag : uint {
    element = 1U << 0, text = 1U << 1, hidden = 1U << 2, inLink = 1U << 3,
    article = 1U << 4, main = 1U << 5, articleBody = 1U << 6,
    discussion = 1U << 7, reply = 1U << 8, nav = 1U << 9, chrome = 1U << 10,
    paragraph = 1U << 11, heading = 1U << 12, list = 1U << 13, quote = 1U << 14,
    code = 1U << 15, table = 1U << 16, definition = 1U << 17, byline = 1U << 18,
    timestamp = 1U << 19, form = 1U << 20, metadata = 1U << 21
}

struct SemanticNodeFacts {
    uint subtreeEnd;
    uint visibleTextBytes;
    uint linkTextBytes;
    uint ownTextBytes;
    uint paragraphCount;
    uint elementChildCount;
    uint siblingCount;
    uint nearestArticle = semanticNoNode;
    uint nearestDiscussion = semanticNoNode;
    uint nearestReply = semanticNoNode;
    ushort depth;
    uint flags;

    bool has(SemanticNodeFlag flag) const pure nothrow @nogc {
        return (flags & cast(uint)flag) != 0;
    }
}

struct SemanticAnalysis {
    bool valid;
    SemanticNodeFacts[] nodes;
    SemanticPageVector page = 0;

    /// False for an invalid tree or a deliberately facts-only analysis.
    bool hasPageVector() const pure nothrow @nogc {
        return valid && isFinite(page[0]);
    }
}

private bool equalAscii(scope const(char)[] a, scope const(char)[] b) pure nothrow @nogc {
    if (a.length != b.length) return false;
    foreach (i, ch; a) {
        char c = ch, d = b[i];
        if (c >= 'A' && c <= 'Z') c += 'a' - 'A';
        if (d >= 'A' && d <= 'Z') d += 'a' - 'A';
        if (c != d) return false;
    }
    return true;
}

private bool token(scope const(char)[] value, scope const(char)[] wanted) pure {
    size_t i;
    while (i < value.length) {
        while (i < value.length && white(value[i])) ++i;
        size_t j = i;
        while (j < value.length && !white(value[j])) ++j;
        if (equalAscii(value[i .. j], wanted)) return true;
        i = j;
    }
    return false;
}

private string trimAscii(string value) pure {
    while (value.length && white(value[0])) value = value[1 .. $];
    while (value.length && white(value[$ - 1])) value = value[0 .. $ - 1];
    return value;
}

// Only a literal standalone display:none declaration is unambiguous here.
// More complex CSS is not interpreted as proof of invisibility.
private bool literalDisplayNone(string style) pure {
    style = trimAscii(style);
    if (style.length && style[$ - 1] == ';') style = trimAscii(style[0 .. $ - 1]);
    size_t colon;
    while (colon < style.length && style[colon] != ':') ++colon;
    return colon < style.length && equalAscii(trimAscii(style[0 .. colon]), "display") &&
        equalAscii(trimAscii(style[colon + 1 .. $]), "none");
}

private struct Attributes {
    string classes, id, role, itemtype, itemprop, property, content, lang;
    bool itemscope, hidden, href;
}

private Attributes attributes(bool pageFeatures)(const ref HtmlNode node) pure {
    Attributes a;
    foreach (ref const attr; node.attributes) {
        switch (attr.name) {
        case "class": a.classes = attr.value; break;
        case "id": a.id = attr.value; break;
        case "role": a.role = attr.value; break;
        case "itemtype": a.itemtype = attr.value; break;
        case "itemprop": a.itemprop = attr.value; break;
        case "itemscope": a.itemscope = true; break;
        case "hidden": a.hidden = true; break;
        case "aria-hidden": a.hidden |= equalAscii(trimAscii(attr.value), "true"); break;
        case "style": a.hidden |= literalDisplayNone(attr.value); break;
        case "href": a.href = true; break;
        case "property": static if (pageFeatures) a.property = attr.value; break;
        case "content": static if (pageFeatures) a.content = attr.value; break;
        case "lang": case "xml:lang": static if (pageFeatures) a.lang = attr.value; break;
        default: break;
        }
    }
    return a;
}

private bool marker(const ref Attributes a, scope const(string)[] names) pure {
    foreach (name; names)
        if (token(a.classes, name) || token(a.id, name)) return true;
    return false;
}

private bool schemaType(const ref Attributes a, scope const(string)[] names) pure {
    if (!a.itemscope) return false;
    size_t i;
    while (i < a.itemtype.length) {
        while (i < a.itemtype.length && white(a.itemtype[i])) ++i;
        size_t j = i;
        while (j < a.itemtype.length && !white(a.itemtype[j])) ++j;
        const type = a.itemtype[i .. j];
        foreach (prefix; schemaPrefixes)
            if (type.length > prefix.length && type[0 .. prefix.length] == prefix)
                foreach (name; names)
                    if (type[prefix.length .. $] == name) return true;
        i = j;
    }
    return false;
}

private bool languageTag(string s) pure {
    s = trimAscii(s);
    if (!s.length || s.length > 64) return false;
    bool first = true, component;
    foreach (c; s) {
        if (c == '-') {
            if (!component) return false;
            first = false;
            component = false;
        } else {
            const letter = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z');
            if (!letter && (first || c < '0' || c > '9')) return false;
            component = true;
        }
    }
    return component;
}

private immutable string[] articleTypes = ["Article", "NewsArticle", "AnalysisNewsArticle",
    "AskPublicNewsArticle", "BackgroundNewsArticle", "OpinionNewsArticle",
    "ReportageNewsArticle", "ReviewNewsArticle", "TechArticle", "BlogPosting",
    "LiveBlogPosting", "Report", "ScholarlyArticle", "MedicalScholarlyArticle"];
private immutable string[] discussionTypes = ["DiscussionForumPosting"];
private immutable string[] replyTypes = ["Comment"];

private immutable string[] schemaPrefixes = ["https://schema.org/", "http://schema.org/"];
private immutable string[] discussionMarkers = ["comments", "discussion", "comment-thread",
    "discussion-thread", "forum-thread", "replies"];
private immutable string[] replyMarkers = ["comment", "comment-item", "comment-entry", "reply", "reply-item"];
private immutable string[] chromeMarkers = ["ad", "ads", "advertisement", "advertising",
    "related", "recommendations", "sidebar", "cookie-banner", "cookie-consent-dialog"];
private immutable string[] bylineMarkers = ["byline", "author"];

private enum uint descendantRegion = 1U << 31; // scratch, never returned
private double fraction(ulong value, ulong total) pure nothrow @nogc {
    return total ? cast(double)value / total : 0.0;
}

private uint textBytes(string text) pure nothrow @nogc {
    uint count;
    foreach (c; text)
        if (c != ' ' && c != '\t' && c != '\r' && c != '\n' && c != '\f') ++count;
    return count;
}

/// Reject malformed hand-built tree boundaries as invalid; parser-owned
/// trees satisfy these invariants already. Exact-sized contiguous allocation,
/// fixed depth stack, no parent rescans or recursive traversal.
SemanticAnalysis analyzeSemanticHtml(const ref HtmlTree tree) pure {
    return analyzeSemanticHtmlImpl!true(tree);
}

/// Identical node facts and admission bounds, without page-vector work.
/// Page slots are all non-finite sentinels, not valid zero observations;
/// classifySemanticPage consequently abstains if accidentally invoked.
SemanticAnalysis analyzeSemanticHtmlFacts(const ref HtmlTree tree) pure {
    return analyzeSemanticHtmlImpl!false(tree);
}

private SemanticAnalysis analyzeSemanticHtmlImpl(bool pageFeatures)(const ref HtmlTree tree) pure {
    SemanticAnalysis analysis;
    static if (!pageFeatures) analysis.page[] = float.nan;
    const n = tree.nodes.length;
    if (n > maxNodes || tree.observedBytes > maxObservationBytes) return analysis;
    auto nodes = new SemanticNodeFacts[n];
    uint[maxDepth + 1] stack;
    uint stackLength;
    uint topElements;
    static if (pageFeatures) {
        uint lastTop, repeated, elements, hiddenElements, elementEdges;
        ulong depthSum;
        uint largestDepth, largestChildren;
        uint visibleBytes, linkBytes, articleBytes, discussionBytes;
        uint paragraphBytes, paragraphs, largestParagraph, largestArticle;
        uint largestRegion, secondRegion, regions;
        SemanticPageVector page = 0;
    }
    size_t boundedBytes;
    bool charge(size_t bytes) pure {
        if (bytes > maxObservationBytes - boundedBytes) return false;
        boundedBytes += bytes;
        return true;
    }

    foreach (i, ref const node; tree.nodes) {
        ref f = nodes[i];
        f.subtreeEnd = cast(uint)(i + 1);
        // Tree data can also be supplied manually; reject oversized or
        // malformed observations rather than wrapping 32-bit counters.
        if (node.attributes.length > maxAttributesPerNode || !charge(HtmlNode.sizeof) ||
                !charge(node.name.length) || !charge(node.text.length)) return analysis;
        foreach (ref const attr; node.attributes)
            if (!charge(HtmlAttribute.sizeof) || !charge(attr.name.length) || !charge(attr.value.length))
                return analysis;
        if (node.parentIndex == size_t.max) {
            stackLength = 0;
        } else {
            if (node.parentIndex >= i) return analysis;
            while (stackLength && stack[stackLength - 1] != node.parentIndex) --stackLength;
            if (!stackLength || !nodes[node.parentIndex].has(SemanticNodeFlag.element))
                return analysis;
            const ref parent = nodes[node.parentIndex];
            f.flags = parent.flags & (cast(uint)SemanticNodeFlag.hidden | cast(uint)SemanticNodeFlag.inLink);
            f.nearestArticle = parent.nearestArticle;
            f.nearestDiscussion = parent.nearestDiscussion;
            f.nearestReply = parent.nearestReply;
        }
        if (stackLength > maxDepth) return analysis;
        f.depth = cast(ushort)stackLength;
        if (stackLength == stack.length) return analysis;
        stack[stackLength++] = cast(uint)i;

        if (node.kind == HtmlNodeKind.text) {
            f.flags |= SemanticNodeFlag.text;
            if (!f.has(SemanticNodeFlag.hidden)) {
                f.ownTextBytes = f.visibleTextBytes = textBytes(node.text);
                if (f.has(SemanticNodeFlag.inLink)) f.linkTextBytes = f.visibleTextBytes;
                static if (pageFeatures) {
                    visibleBytes += f.visibleTextBytes;
                    linkBytes += f.linkTextBytes;
                    if (f.nearestArticle != semanticNoNode) articleBytes += f.visibleTextBytes;
                    if (f.nearestDiscussion != semanticNoNode) discussionBytes += f.visibleTextBytes;
                }
                if (node.parentIndex != size_t.max) nodes[node.parentIndex].ownTextBytes += f.ownTextBytes;
            }
            continue;
        }
        if (node.kind != HtmlNodeKind.element) return analysis;
        f.flags |= SemanticNodeFlag.element;
        static if (pageFeatures) {
            ++elements;
            depthSum += f.depth;
            if (f.depth > largestDepth) largestDepth = f.depth;
        }
        const a = attributes!pageFeatures(node);
        const tag = node.name;
        const schemaArticle = schemaType(a, articleTypes);
        const schemaDiscussion = schemaType(a, discussionTypes);
        const schemaReply = schemaType(a, replyTypes);
        static if (pageFeatures) {
            if (schemaArticle) page[42] = 1;
            if (schemaDiscussion) page[43] = 1;
            if (tag == "meta" && equalAscii(a.property, "og:type") && equalAscii(trimAscii(a.content), "article"))
                page[41] = 1;
            if (tag == "html" && languageTag(a.lang)) page[44] = 1;
        }
        if (tag == "meta" || tag == "script" || tag == "link") f.flags |= SemanticNodeFlag.metadata;
        if (a.hidden || hiddenTag(tag)) f.flags |= SemanticNodeFlag.hidden;
        if (tag == "a" && a.href) f.flags |= SemanticNodeFlag.inLink;
        if (tag == "article" || token(a.role, "article") || schemaArticle) f.flags |= SemanticNodeFlag.article;
        if (tag == "main" || token(a.role, "main")) f.flags |= SemanticNodeFlag.main;
        if (token(a.itemprop, "articleBody")) f.flags |= SemanticNodeFlag.articleBody;
        if (schemaDiscussion || marker(a, discussionMarkers))
            f.flags |= SemanticNodeFlag.discussion;
        if (schemaReply || marker(a, replyMarkers))
            f.flags |= SemanticNodeFlag.reply;
        if (tag == "nav" || token(a.role, "navigation")) f.flags |= SemanticNodeFlag.nav;
        if (f.has(SemanticNodeFlag.nav) || tag == "footer" || token(a.role, "contentinfo") ||
                token(a.role, "complementary") || marker(a, chromeMarkers))
            f.flags |= SemanticNodeFlag.chrome;
        if (tag == "p") f.flags |= SemanticNodeFlag.paragraph;
        if (tag.length == 2 && tag[0] == 'h' && tag[1] >= '1' && tag[1] <= '6') f.flags |= SemanticNodeFlag.heading;
        if (tag == "ul" || tag == "ol") f.flags |= SemanticNodeFlag.list;
        if (tag == "blockquote" || tag == "q") f.flags |= SemanticNodeFlag.quote;
        if (tag == "code" || tag == "pre") f.flags |= SemanticNodeFlag.code;
        if (tag == "table") f.flags |= SemanticNodeFlag.table;
        if (tag == "dl") f.flags |= SemanticNodeFlag.definition;
        if (token(a.itemprop, "author") || marker(a, bylineMarkers)) f.flags |= SemanticNodeFlag.byline;
        if (tag == "time" || token(a.itemprop, "datePublished") || token(a.itemprop, "dateModified"))
            f.flags |= SemanticNodeFlag.timestamp;
        if (tag == "form") f.flags |= SemanticNodeFlag.form;
        if (f.has(SemanticNodeFlag.article) || f.has(SemanticNodeFlag.articleBody)) f.nearestArticle = cast(uint)i;
        if (f.has(SemanticNodeFlag.discussion)) f.nearestDiscussion = cast(uint)i;
        if (f.has(SemanticNodeFlag.reply)) f.nearestReply = cast(uint)i;

        // Temporarily use siblingCount as last element-child index + 1.
        // One counter per parent, no auxiliary allocation or tag map.
        if (node.parentIndex == size_t.max) {
            static if (pageFeatures) {
                if (lastTop && tree.nodes[lastTop - 1].name == tag) ++repeated;
                lastTop = cast(uint)(i + 1);
            }
            ++topElements;
        } else {
            ref parent = nodes[node.parentIndex];
            static if (pageFeatures) {
                if (parent.siblingCount && tree.nodes[parent.siblingCount - 1].name == tag) ++repeated;
                parent.siblingCount = cast(uint)(i + 1);
                ++elementEdges;
            }
            ++parent.elementChildCount;
        }
        if (f.has(SemanticNodeFlag.hidden)) {
            static if (pageFeatures) ++hiddenElements;
            continue;
        }
        if (f.has(SemanticNodeFlag.paragraph)) {
            f.paragraphCount = 1;
            static if (pageFeatures) ++paragraphs;
        }
        static if (pageFeatures) {
            if (f.has(SemanticNodeFlag.article)) ++page[14];
            if (f.has(SemanticNodeFlag.main)) ++page[15];
            if (f.has(SemanticNodeFlag.articleBody)) ++page[16];
            if (f.has(SemanticNodeFlag.heading)) ++page[19];
            if (tag == "h1") ++page[20];
            if (f.has(SemanticNodeFlag.list)) ++page[21];
            if (tag == "li") ++page[22];
            if (f.has(SemanticNodeFlag.quote)) ++page[23];
            if (f.has(SemanticNodeFlag.code)) ++page[24];
            if (tag == "pre") ++page[25];
            if (f.has(SemanticNodeFlag.table)) ++page[26];
            if (tag == "tr") ++page[27];
            if (f.has(SemanticNodeFlag.definition)) ++page[28];
            if (f.has(SemanticNodeFlag.discussion)) ++page[29];
            if (f.has(SemanticNodeFlag.reply)) ++page[30];
            if (f.has(SemanticNodeFlag.byline)) ++page[32];
            if (f.has(SemanticNodeFlag.timestamp)) ++page[33];
            if (f.has(SemanticNodeFlag.nav)) ++page[34];
            if (f.has(SemanticNodeFlag.chrome)) ++page[35];
            if (f.has(SemanticNodeFlag.form)) ++page[36];
            if (tag == "button" || tag == "input" || tag == "select" || tag == "textarea") ++page[37];
            if (tag == "a") ++page[39];
            if (tag == "img") ++page[40];
        }
    }
    // Subtree reductions, deepest disjoint substantive region proxies.
    for (size_t i = n; i-- > 0;) {
        ref f = nodes[i];
        const ref node = tree.nodes[i];
        static if (pageFeatures) {
            if (f.elementChildCount > largestChildren) largestChildren = f.elementChildCount;
            if (f.has(SemanticNodeFlag.paragraph) && !f.has(SemanticNodeFlag.hidden)) {
                paragraphBytes += f.visibleTextBytes;
                if (f.visibleTextBytes > largestParagraph) largestParagraph = f.visibleTextBytes;
            }
            if ((f.has(SemanticNodeFlag.article) || f.has(SemanticNodeFlag.articleBody)) && f.visibleTextBytes > largestArticle)
                largestArticle = f.visibleTextBytes;
            const bool region = !(f.flags & descendantRegion) && !f.has(SemanticNodeFlag.hidden) &&
                !f.has(SemanticNodeFlag.chrome) && f.paragraphCount >= 2 && f.visibleTextBytes >= 200 &&
                4UL * f.linkTextBytes <= f.visibleTextBytes &&
                (f.has(SemanticNodeFlag.article) || f.has(SemanticNodeFlag.articleBody) ||
                 f.has(SemanticNodeFlag.main) || node.name == "div" || node.name == "section" || node.name == "td");
            if (region) {
                ++regions;
                if (f.visibleTextBytes >= largestRegion) {
                    secondRegion = largestRegion;
                    largestRegion = f.visibleTextBytes;
                } else if (f.visibleTextBytes > secondRegion) secondRegion = f.visibleTextBytes;
            }
        }
        if (node.parentIndex != size_t.max) {
            ref parent = nodes[node.parentIndex];
            if (parent.subtreeEnd < f.subtreeEnd) parent.subtreeEnd = f.subtreeEnd;
            parent.visibleTextBytes += f.visibleTextBytes;
            parent.linkTextBytes += f.linkTextBytes;
            parent.paragraphCount += f.paragraphCount;
            static if (pageFeatures)
                if (region || (f.flags & descendantRegion)) parent.flags |= descendantRegion;
        }
        static if (pageFeatures) f.flags &= ~descendantRegion;
    }
    foreach (i, ref f; nodes) {
        if (!f.has(SemanticNodeFlag.element)) f.siblingCount = 0;
        else {
            const parent = tree.nodes[i].parentIndex;
            f.siblingCount = (parent == size_t.max ? topElements : nodes[parent].elementChildCount) - 1;
        }
    }
    static if (pageFeatures) {
        page[0] = cast(float)log1p(cast(double)n);
        page[1] = cast(float)log1p(cast(double)elements);
        page[2] = cast(float)log1p(cast(double)visibleBytes);
        page[3] = cast(float)log1p(cast(double)paragraphs);
        page[4] = cast(float)log1p(cast(double)paragraphBytes);
        page[5] = cast(float)fraction(paragraphBytes, paragraphs);
        page[6] = cast(float)fraction(largestParagraph, paragraphBytes);
        page[7] = cast(float)fraction(linkBytes, visibleBytes);
        page[8] = cast(float)fraction(visibleBytes, elements);
        page[9] = largestDepth;
        page[10] = cast(float)fraction(depthSum, elements);
        page[11] = cast(float)fraction(elementEdges, elements);
        page[12] = largestChildren;
        page[13] = cast(float)fraction(repeated, elements);
        page[17] = cast(float)fraction(articleBytes, visibleBytes);
        page[18] = cast(float)fraction(largestArticle, visibleBytes);
        page[31] = cast(float)fraction(discussionBytes, visibleBytes);
        page[38] = cast(float)fraction(hiddenElements, elements);
        page[45] = cast(float)log1p(cast(double)largestRegion);
        page[46] = cast(float)fraction(secondRegion, largestRegion);
        page[47] = regions;
        analysis.page = page;
    }
    analysis.nodes = nodes;
    analysis.valid = true;
    return analysis;
}

unittest {
    import effects.html_tree : parseHtml;
    import std.math : isFinite;
    enum html = "<html lang='ja'><head><meta property='og:type' content='article'></head>" ~
        "<body><nav><a href='/'>abcd</a></nav><article itemscope itemtype='https://schema.org/NewsArticle'>" ~
        "<h1>見出し</h1><p>本文 文章 <a href='/'>link</a></p><p hidden>secret</p>" ~
        "<time datetime='2026-01-01'>date</time><div class='byline'>author</div></article>" ~
        "<div class='comments'><div itemscope itemtype='https://schema.org/Comment'><p>reply</p>" ~
        "<div class='reply'>nested</div></div></div></body></html>";
    auto parsed = parseHtml(cast(const(ubyte)[])html);
    assert(parsed.isParsed);
    auto a = analyzeSemanticHtml(parsed.tree);
    assert(a.valid && a.nodes.length == parsed.tree.nodes.length);
    foreach (value; a.page) assert(isFinite(value));
    assert(a.page[14] == 1 && a.page[19] == 1 && a.page[29] == 1 && a.page[30] == 2);
    assert(a.page[32] == 1 && a.page[33] == 1 && a.page[34] == 1);
    assert(a.page[41] == 1 && a.page[42] == 1 && a.page[43] == 0 && a.page[44] == 1);
    uint article = semanticNoNode, thread = semanticNoNode, parentReply = semanticNoNode;
    foreach (i, ref const n; parsed.tree.nodes) {
        const ref f = a.nodes[i];
        assert(f.subtreeEnd > i && f.subtreeEnd <= a.nodes.length);
        if (n.parentIndex != size_t.max) {
            assert(f.depth == a.nodes[n.parentIndex].depth + 1);
            assert(f.subtreeEnd <= a.nodes[n.parentIndex].subtreeEnd);
        }
        if (n.name == "article") article = cast(uint)i;
        if (f.has(SemanticNodeFlag.discussion)) thread = cast(uint)i;
        if (f.has(SemanticNodeFlag.reply)) {
            if (parentReply == semanticNoNode) parentReply = cast(uint)i;
            else {
                assert(f.nearestReply == i);
                assert(i < a.nodes[parentReply].subtreeEnd);
            }
        }
        if (n.text == "secret") assert(f.has(SemanticNodeFlag.hidden) && f.visibleTextBytes == 0);
        if (n.text == "link") assert(f.nearestArticle == article && f.linkTextBytes == 4);
        if (n.text == "nested") assert(f.nearestDiscussion == thread && f.nearestReply != parentReply);
    }
    assert(article != semanticNoNode && thread != semanticNoNode);
    assert(a.nodes[article].visibleTextBytes == 9 + 12 + 4 + 4 + 6); // Japanese UTF-8 headline + prose, link, date, author
    assert(a.nodes[article].paragraphCount == 1);
    assert(a.nodes[article].linkTextBytes == 4);
    assert(a.nodes[article].nearestArticle == article);
    assert(a.nodes[thread].visibleTextBytes == 11);
    assert(analyzeSemanticHtml(parsed.tree).page == a.page);
}

unittest {
    HtmlTree empty;
    auto result = analyzeSemanticHtml(empty);
    assert(result.valid && !result.nodes.length);
    // Empty vector is finite zero, not D's default floating NaN.
    foreach (value; result.page) assert(value == 0);

    HtmlTree bad;
    bad.nodes = [HtmlNode(HtmlNodeKind.element, size_t.max, "div"),
        HtmlNode(HtmlNodeKind.element, size_t.max, "div"),
        HtmlNode(HtmlNodeKind.element, 0, "p")];
    assert(!analyzeSemanticHtml(bad).valid); // closed subtree re-open
    bad.nodes = [HtmlNode(HtmlNodeKind.text, size_t.max, "", "text"),
        HtmlNode(HtmlNodeKind.element, 0, "p")];
    assert(!analyzeSemanticHtml(bad).valid);
    bad.nodes = [HtmlNode(HtmlNodeKind.element, 0, "div")];
    assert(!analyzeSemanticHtml(bad).valid);
    bad.observedBytes = maxObservationBytes + 1;
    assert(!analyzeSemanticHtml(bad).valid);
    bad.observedBytes = 0;
    bad.nodes = new HtmlNode[maxDepth + 2];
    foreach (i, ref node; bad.nodes)
        node = HtmlNode(HtmlNodeKind.element, i ? i - 1 : size_t.max, "div");
    assert(!analyzeSemanticHtml(bad).valid);
}

unittest {
    import effects.html_tree : parseHtml;
    import std.math : abs;
    // Two independent observed prose scopes, repeated sibling evidence,
    // second-region ratio, and a chrome-marked legitimate candidate that
    // remains visible evidence (not deleted by feature extraction).
    string text;
    foreach (_; 0 .. 40) text ~= "本文";
    const p = "<p>" ~ text ~ "</p>";
    const markup = "<main><article>" ~ p ~ p ~ "</article><article>" ~ p ~ p ~
        "</article></main><aside class='related'>retained evidence</aside>" ~
        "<div style='display: none;'>hidden evidence</div>";
    auto parsed = parseHtml(cast(const(ubyte)[])markup);
    assert(parsed.isParsed);
    auto a = analyzeSemanticHtml(parsed.tree);
    assert(a.valid);
    assert(a.page[14] == 2 && a.page[47] == 2 && a.page[46] == 1);
    assert(a.page[13] > 0 && a.page[35] == 1);
    foreach (i, ref const node; parsed.tree.nodes) {
        const ref f = a.nodes[i];
        if (node.name == "article") assert(f.siblingCount == 1 && f.elementChildCount == 2);
        if (node.name == "aside") assert(f.has(SemanticNodeFlag.chrome) && f.visibleTextBytes != 0);
        if (node.text == "hidden evidence") assert(f.has(SemanticNodeFlag.hidden) && f.visibleTextBytes == 0);
    }
    assert(abs(a.page[45] - log1p(480.0)) < 1e-5);
}

unittest {
    // Public/manual construction cannot evade the parser's logical-byte
    // accounting by leaving observedBytes at zero.
    HtmlTree oversized;
    oversized.nodes = [HtmlNode(HtmlNodeKind.element, size_t.max, "div")];
    oversized.nodes[0].attributes = new HtmlAttribute[maxAttributesPerNode + 1];
    assert(!analyzeSemanticHtml(oversized).valid);
    oversized.nodes[0].attributes = null;
    oversized.nodes[0].text = new immutable char[maxObservationBytes];
    assert(!analyzeSemanticHtml(oversized).valid);
    oversized.nodes = new HtmlNode[maxNodes + 1];
    assert(!analyzeSemanticHtml(oversized).valid);
    static assert(SemanticNodeFacts.sizeof == 48);
}

unittest {
    import effects.html_tree : parseHtml;
    HtmlTree empty;
    auto emptyFull = analyzeSemanticHtml(empty), emptyFacts = analyzeSemanticHtmlFacts(empty);
    assert(emptyFull.valid && emptyFacts.valid && emptyFull.nodes == emptyFacts.nodes);
    assert(emptyFull.hasPageVector && !emptyFacts.hasPageVector);
    foreach (markup; [
        "<html lang='ar'><head><meta property='og:type' content='article'></head>" ~
            "<main><article><p>محتوى اختبار <a href='/'>رابط</a></p><p>more</p></article>" ~
            "<section class='comments'><div class='reply'>reply</div></section></main>",
        "<div><p>malformed<p>more<div hidden>secret</div>",
        "<nav><p>link <a href='/'>here</a></p></nav><aside class='related'>text</aside>"
    ]) {
        auto parsed = parseHtml(cast(const(ubyte)[])markup);
        assert(parsed.isParsed);
        auto full = analyzeSemanticHtml(parsed.tree);
        auto facts = analyzeSemanticHtmlFacts(parsed.tree);
        assert(full.valid && facts.valid && full.nodes == facts.nodes);
        assert(full.hasPageVector && !facts.hasPageVector);
        foreach (v; facts.page) assert(!isFinite(v));
    }
    HtmlTree malformed;
    malformed.nodes = [HtmlNode(HtmlNodeKind.element, 0, "div")];
    assert(!analyzeSemanticHtml(malformed).valid);
    auto rejected = analyzeSemanticHtmlFacts(malformed);
    assert(!rejected.valid && !rejected.hasPageVector && !rejected.nodes.length);
    foreach (v; rejected.page) assert(!isFinite(v));
}
