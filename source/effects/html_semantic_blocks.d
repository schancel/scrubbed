/// Experimental, opt-in source-owned semantic regions. No default selector
/// changes, no learned or generated text. Shared facts are evidence; the
/// hard ownership boundaries below precede contextual block scoring.
module effects.html_semantic_blocks;

import effects.html_tree : HtmlTree, HtmlNode, HtmlNodeKind, HtmlAttribute, maxNodes;
import effects.html_tree_walk : attribute, hiddenTag;
import effects.html_semantic_features : SemanticAnalysis, SemanticNodeFlag,
    analyzeSemanticHtml, semanticNoNode;
import effects.html_main_content : selectedContentTreeWithSourceNodes, extractMainContent, MainContentStatus,
    MainContentResult, SelectedContentWithSourceNodes;
import std.uni : isWhite, isControl;
import std.utf : decode, encode, UseReplacementDchar;

enum string semanticBlocksVersion = "semantic-blocks-v1";
enum size_t maxSemanticRegions = 16;
enum size_t maxSemanticReplies = 512;
enum size_t maxSemanticBlocks = 8192;
enum size_t maxSemanticReplyFieldBytes = 512;
enum size_t maxSemanticReplyBodyBytes = 64 * 1024;
enum size_t maxSemanticReplyAggregateBytes = 4 * 1024 * 1024;
private enum uint noOwner = uint.max;

enum SemanticRegionKind : ubyte { article, discussion, forum, other, documentation, listing }
enum SemanticBlockKind : ubyte {
    interstitial, prose, heading, list, quote, code, table, figure, definition, metadata
}

/// Original source range is enclosing, not a claim of continuous retained
/// ownership. sourceNodes in the region is the exact per-node provenance.
struct SemanticBlock {
    size_t sourceRoot;
    size_t sourceEnd;
    SemanticBlockKind kind;
    uint visibleBytes;
    uint linkBytes;
    ubyte score; // 0 weak, 1 contextual, 2 independently substantive
}

struct SemanticReply {
    size_t sourceRoot;
    size_t parentReply = size_t.max; // ordinal in this region, not original node index
    string author;
    string timestamp;
    size_t authorSource = size_t.max;
    size_t timestampSource = size_t.max;
    string body; // visible source-owned text, excluding nested replies and supplied metadata
    size_t bodySource = size_t.max; // explicit retained body root, when independently identifiable
}

struct SemanticRegion {
    SemanticRegionKind kind;
    size_t sourceRoot;
    HtmlTree tree; // owned arrays; no native/scratch aliases
    size_t[] sourceNodes; // retained tree index -> original source node index
    SemanticBlock[] blocks;
    SemanticReply[] replies;
    bool compatibilityFallback; // exact safe legacy selection, not a classified article
}

struct SemanticExtraction {
    SemanticRegion[] regions;
    bool abstained;
    bool limitExceeded;
    bool discussionEvidence; // even an unqualified explicit thread blocks compatibility fallback
}

private bool tokenSpace(char c) pure nothrow @nogc {
    return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f';
}

// Discussion markup contains both snake and camel case class conventions.
// The tree helper folds only its *value* (the expected tag is lowercase).
// Here the expected class token is a convention, not an HTML tag name;
// fold both ASCII operands to honor the same case-insensitive matching.
private bool tokenEqual(string value, string expected) pure nothrow @nogc {
    if (value.length != expected.length) return false;
    char fold(char c) pure nothrow @nogc {
        return c >= 'A' && c <= 'Z' ? cast(char)(c + ('a' - 'A')) : c;
    }
    foreach (i, char c; value)
        if (fold(c) != fold(expected[i])) return false;
    return true;
}

private bool hasToken(string value, string token) pure nothrow @nogc {
    size_t start;
    while (start < value.length) {
        while (start < value.length && tokenSpace(value[start])) ++start;
        size_t end = start;
        while (end < value.length && !tokenSpace(value[end])) ++end;
        if (tokenEqual(value[start .. end], token)) return true;
        start = end;
    }
    return false;
}

private bool classOrId(const ref HtmlNode node, string token) pure {
    return hasToken(attribute(node, "class"), token) || hasToken(attribute(node, "id"), token);
}

/// Match a complete class token or a hyphen-delimited semantic suffix.
/// This recognizes framework-generated prefixes without matching arbitrary
/// substrings or using publisher/domain identity.
private bool classSuffix(const ref HtmlNode node, string suffix) pure {
    auto value = attribute(node, "class");
    size_t start;
    while (start < value.length) {
        while (start < value.length && tokenSpace(value[start])) ++start;
        size_t end = start;
        while (end < value.length && !tokenSpace(value[end])) ++end;
        auto token = value[start .. end];
        if (tokenEqual(token, suffix)) return true;
        if (token.length > suffix.length + 1 && token[$ - suffix.length - 1] == '-' &&
                tokenEqual(token[$ - suffix.length .. $], suffix)) return true;
        start = end;
    }
    return false;
}

/// A compound class-role suffix recognizes boundaries used by common
/// component systems (hyphen, underscore, and camel-case transitions),
/// never an arbitrary substring. Only callers with independent ownership
/// evidence use this for reply fields and repeated post roots.
private bool classRoleSuffix(const ref HtmlNode node, string suffix) pure {
    auto classes = attribute(node, "class");
    bool upper(char c) pure nothrow @nogc { return c >= 'A' && c <= 'Z'; }
    bool lowerOrDigit(char c) pure nothrow @nogc { return (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9'); }
    bool separator(char c) pure nothrow @nogc { return c == '-' || c == '_'; }
    size_t at;
    while (at < classes.length) {
        while (at < classes.length && tokenSpace(classes[at])) ++at;
        size_t end = at;
        while (end < classes.length && !tokenSpace(classes[end])) ++end;
        auto token = classes[at .. end];
        size_t tokenEnd = token.length, expectedEnd = suffix.length;
        bool matches = tokenEnd != 0;
        while (matches && expectedEnd) {
            size_t expectedStart = expectedEnd;
            while (expectedStart && suffix[expectedStart-1] != '-') --expectedStart;
            size_t tokenStart = tokenEnd;
            if (!tokenEnd || separator(token[tokenEnd-1])) break;
            --tokenStart;
            while (tokenStart && !separator(token[tokenStart-1]) &&
                    !(upper(token[tokenStart]) && lowerOrDigit(token[tokenStart-1]))) --tokenStart;
            matches = tokenEqual(token[tokenStart .. tokenEnd], suffix[expectedStart .. expectedEnd]);
            expectedEnd = expectedStart ? expectedStart-1 : 0;
            tokenEnd = tokenStart;
            while (tokenEnd && separator(token[tokenEnd-1])) --tokenEnd;
        }
        if (matches && !expectedEnd) return true;
        at = end;
    }
    return false;
}

private bool itemScope(const ref HtmlNode node) pure nothrow @nogc {
    foreach (ref const a; node.attributes) if (a.name == "itemscope") return true;
    return false;
}

private bool schemaType(const ref HtmlNode node, string type) pure {
    if (!itemScope(node)) return false;
    auto value = attribute(node, "itemtype");
    size_t start;
    while (start < value.length) {
        while (start < value.length && tokenSpace(value[start])) ++start;
        size_t end = start;
        while (end < value.length && !tokenSpace(value[end])) ++end;
        auto token = value[start .. end];
        foreach (prefix; ["https://schema.org/", "http://schema.org/"])
            if (token.length == prefix.length + type.length &&
                    token[0 .. prefix.length] == prefix && token[prefix.length .. $] == type)
                return true;
        start = end;
    }
    return false;
}

private bool typedDiscussion(const ref HtmlNode node) pure {
    return schemaType(node, "DiscussionForumPosting");
}

private bool typedReply(const ref HtmlNode node) pure {
    return schemaType(node, "Comment");
}

private bool explicitChromeMarker(const ref HtmlNode node) pure {
    foreach (token; ["ad", "ads", "advertisement", "advertising", "related",
            "recommendations", "sidebar", "cookie-banner", "cookie-consent-dialog"])
        if (classOrId(node, token)) return true;
    return hasToken(attribute(node, "role"), "navigation") ||
        hasToken(attribute(node, "role"), "contentinfo") ||
        hasToken(attribute(node, "role"), "complementary");
}

private bool replyBodyWrapper(const ref HtmlNode node) pure {
    return !itemScope(node) && (classOrId(node, "comment-body") || classOrId(node, "comment-content") ||
        classOrId(node, "reply-body") || classOrId(node, "reply-content") ||
        classOrId(node, "comment_body") || classOrId(node, "comment_content") ||
        classOrId(node, "reply_body") || classOrId(node, "reply_content"));
}

private bool permittedAuthorScope(const ref HtmlNode node) pure {
    if (!itemScope(node)) return true;
    auto types = attribute(node, "itemtype");
    size_t start;
    bool any;
    while (start < types.length) {
        while (start < types.length && tokenSpace(types[start])) ++start;
        size_t end = start;
        while (end < types.length && !tokenSpace(types[end])) ++end;
        if (end == start) break;
        auto token = types[start .. end];
        bool permitted = token == "http://data-vocabulary.org/Person" ||
            token == "http://data-vocabulary.org/Organization";
        foreach (prefix; ["http://schema.org/", "https://schema.org/"])
            if (token.length >= prefix.length && token[0 .. prefix.length] == prefix &&
                    (token[prefix.length .. $] == "Person" || token[prefix.length .. $] == "Organization"))
                permitted = true;
        if (!permitted) return false;
        any = true;
        start = end;
    }
    return any;
}

/// A source-owned byline can contain the profile name and a machine
/// posting time in sibling anchors. The entire byline is not the name.
/// Only a unique non-time profile link adjacent to explicit avatar
/// markup supports a narrower name; otherwise combined metadata abstains.
private size_t bylineNameRoot(const ref HtmlTree tree, const ref SemanticAnalysis analysis,
        size_t root) pure {
    bool machineTime;
    size_t profile = size_t.max;
    bool multipleProfiles;
    for (size_t i = root + 1; i < analysis.nodes[root].subtreeEnd; ++i) {
        const ref node = tree.nodes[i];
        const ref fact = analysis.nodes[i];
        if (fact.has(SemanticNodeFlag.hidden)) { i = fact.subtreeEnd-1; continue; }
        if (node.name == "time" && attribute(node, "datetime").length) machineTime = true;
        if (node.name != "a" || !attribute(node, "href").length || !fact.visibleTextBytes) continue;
        bool timeLink;
        foreach (child; i+1 .. cast(size_t)fact.subtreeEnd)
            if (tree.nodes[child].name == "time" && attribute(tree.nodes[child], "datetime").length)
                timeLink = machineTime = true;
        if (timeLink) { i = fact.subtreeEnd-1; continue; }
        if (profile != size_t.max) multipleProfiles = true;
        profile = i;
        i = fact.subtreeEnd-1; // nested anchors are invalid and not independent profile evidence
    }
    if (!machineTime) return root; // a simple text-only byline remains a literal author field
    if (multipleProfiles || profile == size_t.max || attribute(tree.nodes[profile], "href")[0] == '#')
        return size_t.max;
    auto parent = tree.nodes[profile].parentIndex;
    if (parent == size_t.max) return size_t.max;
    bool avatar;
    for (size_t i = parent+1; i < analysis.nodes[parent].subtreeEnd;
            i = analysis.nodes[i].subtreeEnd) {
        if (i == profile) continue;
        const ref node = tree.nodes[i];
        const ref fact = analysis.nodes[i];
        if (fact.visibleTextBytes) continue;
        if (!fact.has(SemanticNodeFlag.hidden) && node.name == "img" && classOrId(node, "avatar")) avatar = true;
        // A decorative avatar link may be aria-hidden, but can still
        // corroborate the independently visible profile link when the
        // supplied href is identical. No hidden text becomes identity.
        if (node.name == "a" && attribute(node, "href") == attribute(tree.nodes[profile], "href"))
            foreach (child; i+1 .. cast(size_t)fact.subtreeEnd)
                if (tree.nodes[child].name == "img" && classOrId(tree.nodes[child], "avatar")) avatar = true;
    }
    return avatar ? profile : size_t.max;
}

private bool explicitDisplayNameRole(const ref HtmlNode node) pure {
    return classSuffix(node, "comment-author-name") || classSuffix(node, "reply-author-name") ||
        classSuffix(node, "forum-post-author") || classRoleSuffix(node, "author-pane-author") ||
        classRoleSuffix(node, "post-author-name") || classRoleSuffix(node, "message-author-name");
}

/// An explicitly named author field can contain an independently authored
/// anchor/strong child plus punctuation-only presentation badges. Select
/// the unique visible name child only if no other substantive text is
/// discarded. This is not a rule for arbitrary bold headings.
private size_t displayNameChild(const ref HtmlTree tree, const ref SemanticAnalysis analysis,
        size_t root) pure {
    if (!explicitDisplayNameRole(tree.nodes[root])) return root;
    size_t name = size_t.max;
    for (size_t i = root+1; i < analysis.nodes[root].subtreeEnd;
            i = analysis.nodes[i].subtreeEnd) {
        const ref node = tree.nodes[i];
        const ref fact = analysis.nodes[i];
        if (fact.has(SemanticNodeFlag.hidden) || !fact.visibleTextBytes ||
                (node.name != "a" && node.name != "strong")) continue;
        if (name != size_t.max) return size_t.max;
        name = i;
    }
    if (name == size_t.max) return root;
    import std.uni : isPunctuation, isSymbol;
    foreach (i; root+1 .. cast(size_t)analysis.nodes[root].subtreeEnd) {
        if (i >= name && i < analysis.nodes[name].subtreeEnd) continue;
        const ref node = tree.nodes[i];
        if (node.kind != HtmlNodeKind.text || analysis.nodes[i].has(SemanticNodeFlag.hidden)) continue;
        size_t at;
        while (at < node.text.length) {
            auto c = decode!(UseReplacementDchar.yes)(node.text, at);
            if (!isWhite(c) && !isControl(c) && !isPunctuation(c) && !isSymbol(c))
                return size_t.max;
        }
    }
    return name;
}

/// An explicit author field, typed or not, is its own identity scope,
/// not concatenated text borrowed from independently typed descendants.
private size_t scopedAuthorNameRoot(const ref HtmlTree tree, const ref SemanticAnalysis analysis,
        size_t root) pure {
    if (!permittedAuthorScope(tree.nodes[root])) return size_t.max;
    bool foreignScope;
    size_t nameRoot = size_t.max;
    for (size_t i = root + 1; i < analysis.nodes[root].subtreeEnd; ++i) {
        const ref node = tree.nodes[i];
        const ref fact = analysis.nodes[i];
        if (fact.has(SemanticNodeFlag.hidden)) { i = fact.subtreeEnd - 1; continue; }
        if (itemScope(node)) { foreignScope = true; i = fact.subtreeEnd - 1; continue; }
        if (!hasToken(attribute(node, "itemprop"), "name") || !fact.visibleTextBytes) continue;
        // A name wrapper containing another identity is ambiguous.
        foreach (child; i + 1 .. cast(size_t)fact.subtreeEnd)
            if (itemScope(tree.nodes[child])) return size_t.max;
        if (nameRoot != size_t.max) return size_t.max;
        nameRoot = i;
        i = fact.subtreeEnd - 1;
    }
    if (nameRoot != size_t.max) return nameRoot;
    if (foreignScope) return size_t.max;
    if (classOrId(tree.nodes[root], "byline")) return bylineNameRoot(tree, analysis, root);
    return displayNameChild(tree, analysis, root);
}

/// New ownership paths must not treat a mixed/foreign schema scope
/// as an independent user posting simply because one type matches.
private bool schemaOnlyType(const ref HtmlNode node, string type) pure {
    if (!schemaType(node, type)) return false;
    auto value = attribute(node, "itemtype");
    size_t begin, end = value.length;
    while (begin < end && tokenSpace(value[begin])) ++begin;
    while (end > begin && tokenSpace(value[end-1])) --end;
    foreach (c; value[begin .. end]) if (tokenSpace(c)) return false;
    return true;
}

private struct SourcePostingOwner {
    uint body = semanticNoNode;
    uint author = semanticNoNode;
}

/// A typed discussion collection may expose its initiating post in a
/// separate untyped child; its own siblings are independently typed
/// Comment replies. Require the child's exact source ID, one directly
/// owned text field, and separately corroborated author + posting time.
/// The outer collection is not a reply itself, and siblings cannot lend
/// authorship to the initiating post.
private SourcePostingOwner sourcePostingOwner(const ref HtmlTree tree,
        const ref SemanticAnalysis analysis, size_t index) pure {
    const ref root = tree.nodes[index];
    auto id = attribute(root, "id");
    if (!id.length || id.length > maxSemanticReplyFieldBytes ||
            (root.name != "div" && root.name != "article" && root.name != "section")) return SourcePostingOwner.init;
    SourcePostingOwner result;
    size_t authorContainer = size_t.max;
    bool timeInAuthorContainer;
    for (size_t child = index + 1; child < analysis.nodes[index].subtreeEnd;
            child = analysis.nodes[child].subtreeEnd) {
        const ref node = tree.nodes[child];
        const ref fact = analysis.nodes[child];
        if (node.kind != HtmlNodeKind.element || fact.has(SemanticNodeFlag.hidden)) continue;
        bool body = hasToken(attribute(node, "itemprop"), "text") ||
            hasToken(attribute(node, "itemprop"), "articleBody");
        if (body && !itemScope(node) && fact.visibleTextBytes) {
            if (result.body != semanticNoNode) return SourcePostingOwner.init;
            result.body = cast(uint)child;
            continue;
        }
        uint author = semanticNoNode;
        bool time;
        for (size_t i = child; i < fact.subtreeEnd; ++i) {
            const ref descendant = tree.nodes[i];
            const ref df = analysis.nodes[i];
            if (df.has(SemanticNodeFlag.hidden) ||
                    (explicitReplyRoot(descendant, analysis, i) &&
                     attribute(descendant, "id").length)) { i = df.subtreeEnd - 1; continue; }
            if (itemScope(descendant)) {
                bool personAuthor = schemaOnlyType(descendant, "Person") &&
                    hasToken(attribute(descendant, "itemprop"), "author");
                if (!personAuthor) { i = df.subtreeEnd - 1; continue; }
            }
            if (descendant.name == "time" && attribute(descendant, "datetime").length &&
                    !modificationTimeContext(tree, i, index)) time = true;
            if (hasToken(attribute(descendant, "itemprop"), "author") &&
                    permittedAuthorScope(descendant) && df.visibleTextBytes) {
                if (author != semanticNoNode) return SourcePostingOwner.init;
                author = cast(uint)i;
            }
        }
        if (author != semanticNoNode) {
            if (result.author != semanticNoNode) return SourcePostingOwner.init;
            result.author = author;
            authorContainer = child;
            timeInAuthorContainer = time;
        }
    }
    if (result.body == semanticNoNode || result.author == semanticNoNode ||
            authorContainer == size_t.max || !timeInAuthorContainer) return SourcePostingOwner.init;
    return result;
}

/// Explicit QAPage ownership is distinct from FAQPage and editorial
/// answers. Confirm a direct mainEntity Question with one independently
/// owned starter and at least one direct Answer whose source fields
/// supply a body, author and machine posting time. The Question/Answer
/// markup alone cannot distinguish a publisher FAQ from real posts.
private bool sourceQuestionForum(const ref HtmlTree tree,
        const ref SemanticAnalysis analysis, size_t index) pure {
    const ref question = tree.nodes[index];
    if (!schemaOnlyType(question, "Question") ||
            !hasToken(attribute(question, "itemprop"), "mainEntity") ||
            question.parentIndex == size_t.max ||
            !schemaOnlyType(tree.nodes[question.parentIndex], "QAPage")) return false;
    for (size_t p = tree.nodes[question.parentIndex].parentIndex; p != size_t.max;
            p = tree.nodes[p].parentIndex) {
        if (analysis.nodes[p].has(SemanticNodeFlag.article) ||
                analysis.nodes[p].has(SemanticNodeFlag.articleBody) ||
                (itemScope(tree.nodes[p]) && !schemaOnlyType(tree.nodes[p], "WebPage"))) return false;
    }
    size_t starters, answers;
    string[] ids;
    for (size_t i = index+1; i < analysis.nodes[index].subtreeEnd;
            i = analysis.nodes[i].subtreeEnd) {
        const ref node = tree.nodes[i];
        if (node.kind != HtmlNodeKind.element || analysis.nodes[i].has(SemanticNodeFlag.hidden))
            continue;
        bool starter = !itemScope(node);
        bool answer = schemaOnlyType(node, "Answer") &&
            (hasToken(attribute(node, "itemprop"), "suggestedAnswer") ||
                hasToken(attribute(node, "itemprop"), "acceptedAnswer"));
        if (!starter && !answer) continue;
        auto posting = sourcePostingOwner(tree, analysis, i);
        if (posting.body == semanticNoNode) continue;
        auto id = attribute(node, "id");
        foreach (prior; ids) if (id == prior) return false;
        if (ids.length >= maxSemanticReplies) return false;
        ids ~= id;
        if (starter && ++starters > 1) return false;
        if (answer) ++answers;
    }
    return starters == 1 && answers != 0;
}

private struct ConventionalPostingOwner {
    uint body = semanticNoNode;
    uint author = semanticNoNode;
    uint time = semanticNoNode;
}

private bool postingRole(const ref HtmlNode node, string compact, string delimited) pure {
    return classOrId(node, compact) || classRoleSuffix(node, delimited);
}

private bool postingUsername(const ref HtmlNode node) pure {
    return node.name == "a" && attribute(node, "href").length &&
        (classOrId(node, "username") || classOrId(node, "username-coloured"));
}

/// Conventional forum cards differ from editorial `post` wrappers by
/// independent source roles: paired profile/post-body components, a
/// local body field and author/time header, and the same profile link
/// in both the separate profile and the author header. No username
/// carried by a quoted or nested foreign post is evidence for this owner.
private ConventionalPostingOwner conventionalPostingOwner(const ref HtmlTree tree,
        const ref SemanticAnalysis analysis, size_t index) pure {
    const ref root = tree.nodes[index];
    auto id = attribute(root, "id");
    if (root.name != "div" || !classOrId(root, "post") || itemScope(root) ||
            !id.length || id.length > maxSemanticReplyFieldBytes) return ConventionalPostingOwner.init;
    size_t postBody = size_t.max, profile = size_t.max;
    for (size_t i = index+1; i < analysis.nodes[index].subtreeEnd; ++i) {
        const ref node = tree.nodes[i];
        const ref fact = analysis.nodes[i];
        if (fact.has(SemanticNodeFlag.hidden) || itemScope(node) ||
                (explicitReplyRoot(node, analysis, i) && attribute(node, "id").length)) {
            i = fact.subtreeEnd - 1;
            continue;
        }
        if (postingRole(node, "postbody", "post-body")) {
            if (postBody != size_t.max) return ConventionalPostingOwner.init;
            postBody = i;
            i = fact.subtreeEnd - 1;
        } else if (postingRole(node, "postprofile", "post-profile")) {
            if (profile != size_t.max) return ConventionalPostingOwner.init;
            profile = i;
            i = fact.subtreeEnd - 1;
        }
    }
    if (postBody == size_t.max || profile == size_t.max ||
            tree.nodes[postBody].parentIndex != tree.nodes[profile].parentIndex)
        return ConventionalPostingOwner.init;
    auto wrapper = tree.nodes[postBody].parentIndex;
    if (wrapper != index && tree.nodes[wrapper].parentIndex != index)
        return ConventionalPostingOwner.init;

    size_t profileName = size_t.max;
    for (size_t i = profile+1; i < analysis.nodes[profile].subtreeEnd; ++i) {
        const ref node = tree.nodes[i];
        const ref fact = analysis.nodes[i];
        if (fact.has(SemanticNodeFlag.hidden) || itemScope(node)) { i = fact.subtreeEnd - 1; continue; }
        if (!postingUsername(node) || !fact.visibleTextBytes) continue;
        if (profileName != size_t.max) return ConventionalPostingOwner.init;
        profileName = i;
    }
    if (profileName == size_t.max) return ConventionalPostingOwner.init;
    auto identity = attribute(tree.nodes[profileName], "href");

    ConventionalPostingOwner result;
    for (size_t i = postBody+1; i < analysis.nodes[postBody].subtreeEnd; ++i) {
        const ref node = tree.nodes[i];
        const ref fact = analysis.nodes[i];
        if (i == result.body || fact.has(SemanticNodeFlag.hidden) || itemScope(node) ||
                (explicitReplyRoot(node, analysis, i) && attribute(node, "id").length)) {
            i = fact.subtreeEnd - 1; continue;
        }
        if (node.name != "p" || !classOrId(node, "author")) continue;
        auto parent = node.parentIndex;
        size_t body = size_t.max;
        for (size_t j = parent+1; j < analysis.nodes[parent].subtreeEnd;
                j = analysis.nodes[j].subtreeEnd) {
            if (tree.nodes[j].name != "div" || itemScope(tree.nodes[j]) ||
                    !classOrId(tree.nodes[j], "content") || !analysis.nodes[j].visibleTextBytes) continue;
            if (body != size_t.max) return ConventionalPostingOwner.init;
            body = j;
        }
        if (body == size_t.max) continue;
        size_t author = size_t.max, time = size_t.max;
        for (size_t j = i+1; j < fact.subtreeEnd; ++j) {
            const ref field = tree.nodes[j];
            const ref ff = analysis.nodes[j];
            if (ff.has(SemanticNodeFlag.hidden) || itemScope(field)) { j = ff.subtreeEnd - 1; continue; }
            if (postingUsername(field) && attribute(field, "href") == identity && ff.visibleTextBytes) {
                if (author != size_t.max) return ConventionalPostingOwner.init;
                author = j;
            }
            if (field.name == "time" && attribute(field, "datetime").length && ff.visibleTextBytes &&
                    !modificationTimeContext(tree, j, index)) {
                if (time != size_t.max) return ConventionalPostingOwner.init;
                time = j;
            }
        }
        if (author == size_t.max || time == size_t.max || result.body != semanticNoNode)
            return ConventionalPostingOwner.init;
        result.body = cast(uint)body;
        result.author = cast(uint)author;
        result.time = cast(uint)time;
        i = fact.subtreeEnd - 1;
    }
    return result;
}

/// Require a standalone main/topic collection, not merely a repeated
/// list of generic posts. An independently editorial or foreign scope
/// anywhere among the non-post siblings vetoes this new ownership path.
/// Short unstructured topic context stays in the region, never a reply.
private bool conventionalForumCollection(const ref HtmlTree tree,
        const ref SemanticAnalysis analysis, size_t index) pure {
    const ref root = tree.nodes[index];
    if ((root.name != "main" && !hasToken(attribute(root, "role"), "main")) || itemScope(root)) return false;
    for (size_t p = root.parentIndex; p != size_t.max; p = tree.nodes[p].parentIndex)
        if (analysis.nodes[p].has(SemanticNodeFlag.article) ||
                analysis.nodes[p].has(SemanticNodeFlag.articleBody) ||
                (itemScope(tree.nodes[p]) && !schemaOnlyType(tree.nodes[p], "WebPage"))) return false;
    size_t heading, context;
    string[] ids;
    for (size_t i = index+1; i < analysis.nodes[index].subtreeEnd;
            i = analysis.nodes[i].subtreeEnd) {
        const ref node = tree.nodes[i];
        const ref fact = analysis.nodes[i];
        if (fact.has(SemanticNodeFlag.hidden) || !fact.visibleTextBytes) continue;
        if (node.kind != HtmlNodeKind.element) return false;
        if (classOrId(node, "post")) {
            if (heading != 1 || ids.length >= maxSemanticReplies ||
                    conventionalPostingOwner(tree, analysis, i).body == semanticNoNode) return false;
            auto id = attribute(node, "id");
            foreach (prior; ids) if (id == prior) return false;
            ids ~= id;
            continue;
        }
        for (size_t j = i; j < fact.subtreeEnd; ++j) {
            const ref f = analysis.nodes[j];
            if (f.has(SemanticNodeFlag.article) || f.has(SemanticNodeFlag.articleBody) ||
                    itemScope(tree.nodes[j])) return false;
        }
        if ((node.name == "h1" || node.name == "h2") && classOrId(node, "topic-title")) {
            if (ids.length || ++heading != 1) return false;
            continue;
        }
        if (node.name == "nav" || node.name == "form" || node.name == "hr" ||
                classOrId(node, "action-bar") || classOrId(node, "pagination") ||
                classOrId(node, "topic-actions") || classOrId(node, "forum-rules") ||
                classOrId(node, "jumpbox-return")) continue;
        if (node.name == "div" && !attribute(node, "class").length && !ids.length &&
                heading == 1 && !context && fact.visibleTextBytes <= 256 && !fact.paragraphCount) {
            bool block;
            for (size_t j = i+1; j < fact.subtreeEnd; ++j) {
                const ref f = analysis.nodes[j];
                block |= f.has(SemanticNodeFlag.heading) || f.has(SemanticNodeFlag.quote) ||
                    f.has(SemanticNodeFlag.list) || f.has(SemanticNodeFlag.table) ||
                    tree.nodes[j].name == "section";
            }
            if (!block) { ++context; continue; }
        }
        return false;
    }
    return heading == 1 && ids.length >= 2;
}

/// A moderation-thread renderer may place independent poster and post
/// area under an untyped post wrapper, with the stable source ID on the
/// explicit inner body. Never infer author from the body or an unrelated
/// control. A literal untyped date is not a machine posting timestamp.
private ConventionalPostingOwner moderationPostingOwner(const ref HtmlTree tree,
        const ref SemanticAnalysis analysis, size_t index) pure {
    const ref root = tree.nodes[index];
    if (root.name != "div" || itemScope(root) || !classOrId(root, "post_wrapper"))
        return ConventionalPostingOwner.init;
    size_t poster = size_t.max, area = size_t.max;
    for (size_t i = index+1; i < analysis.nodes[index].subtreeEnd;
            i = analysis.nodes[i].subtreeEnd) {
        const ref n = tree.nodes[i];
        const ref f = analysis.nodes[i];
        if (f.has(SemanticNodeFlag.hidden) || !f.visibleTextBytes || itemScope(n)) continue;
        if (postingRole(n, "poster", "poster")) {
            if (poster != size_t.max) return ConventionalPostingOwner.init;
            poster = i;
        } else if (postingRole(n, "postarea", "post-area")) {
            if (area != size_t.max) return ConventionalPostingOwner.init;
            area = i;
        }
    }
    if (poster == size_t.max || area == size_t.max) return ConventionalPostingOwner.init;
    ConventionalPostingOwner result;
    for (size_t i = poster+1; i < analysis.nodes[poster].subtreeEnd;
            i = analysis.nodes[i].subtreeEnd) {
        const ref n = tree.nodes[i];
        if (n.name != "h4" || itemScope(n) || analysis.nodes[i].has(SemanticNodeFlag.hidden)) continue;
        uint author = semanticNoNode;
        for (size_t j = i+1; j < analysis.nodes[i].subtreeEnd;
                j = analysis.nodes[j].subtreeEnd) {
            const ref a = tree.nodes[j];
            if (a.name != "a" || itemScope(a) || !attribute(a, "href").length ||
                    !analysis.nodes[j].visibleTextBytes || analysis.nodes[j].has(SemanticNodeFlag.hidden))
                continue;
            if (author != semanticNoNode) return ConventionalPostingOwner.init;
            author = cast(uint)j;
        }
        if (author == semanticNoNode || result.author != semanticNoNode) return ConventionalPostingOwner.init;
        result.author = author;
    }
    if (result.author == semanticNoNode) return ConventionalPostingOwner.init;
    for (size_t i = area+1; i < analysis.nodes[area].subtreeEnd;
            i = analysis.nodes[i].subtreeEnd) {
        const ref n = tree.nodes[i];
        if (n.name != "div" || itemScope(n) || analysis.nodes[i].has(SemanticNodeFlag.hidden)) continue;
        if (classOrId(n, "post")) {
            for (size_t j = i+1; j < analysis.nodes[i].subtreeEnd;
                    j = analysis.nodes[j].subtreeEnd) {
                const ref b = tree.nodes[j];
                auto id = attribute(b, "id");
                if (b.name != "div" || itemScope(b) || !classOrId(b, "inner") ||
                        !id.length || id.length > maxSemanticReplyFieldBytes ||
                        !analysis.nodes[j].visibleTextBytes || analysis.nodes[j].has(SemanticNodeFlag.hidden))
                    continue;
                if (result.body != semanticNoNode) return ConventionalPostingOwner.init;
                result.body = cast(uint)j;
            }
        } else if (!classOrId(n, "post_wrapper")) {
            // Machine time is optional but only a separate keyinfo
            // header can supply it. Body/modified/profile times cannot.
            for (size_t j = i+1; j < analysis.nodes[i].subtreeEnd; ++j) {
                const ref h = tree.nodes[j];
                if (!classOrId(h, "keyinfo") || itemScope(h)) continue;
                for (size_t k = j+1; k < analysis.nodes[j].subtreeEnd; ++k) {
                    const ref t = tree.nodes[k];
                    if (t.name != "time" || !attribute(t, "datetime").length ||
                            !analysis.nodes[k].visibleTextBytes || analysis.nodes[k].has(SemanticNodeFlag.hidden) ||
                            modificationTimeContext(tree, k, index)) continue;
                    if (result.time != semanticNoNode) return ConventionalPostingOwner.init;
                    result.time = cast(uint)k;
                }
                j = analysis.nodes[j].subtreeEnd - 1;
            }
        }
    }
    if (result.body == semanticNoNode) return ConventionalPostingOwner.init;
    return result;
}

/// An existing moderation form is not a comment entry form. Only an
/// explicit moderation role containing repeated, distinct, independently
/// attributed visible posts (and no unrelated substantive siblings) is
/// eligible for standalone discussion ownership.
private bool moderationForumCollection(const ref HtmlTree tree,
        const ref SemanticAnalysis analysis, size_t index) pure {
    const ref root = tree.nodes[index];
    if (root.name != "form" || itemScope(root) ||
            !(classOrId(root, "quickModForm") || classOrId(root, "quick-mod-form")) ||
            !tokenEqual(attribute(root, "method"), "post")) return false;
    for (size_t p = root.parentIndex; p != size_t.max; p = tree.nodes[p].parentIndex)
        if (analysis.nodes[p].has(SemanticNodeFlag.article) ||
                analysis.nodes[p].has(SemanticNodeFlag.articleBody) ||
                (itemScope(tree.nodes[p]) && !schemaOnlyType(tree.nodes[p], "WebPage"))) return false;
    string[] ids;
    for (size_t i = index+1; i < analysis.nodes[index].subtreeEnd;
            i = analysis.nodes[i].subtreeEnd) {
        const ref n = tree.nodes[i];
        const ref f = analysis.nodes[i];
        if (f.has(SemanticNodeFlag.hidden) || !f.visibleTextBytes) continue;
        if (n.kind != HtmlNodeKind.element || n.name != "div" || itemScope(n)) return false;
        size_t posting = size_t.max;
        for (size_t j = i+1; j < f.subtreeEnd; j = analysis.nodes[j].subtreeEnd) {
            const ref c = tree.nodes[j];
            if (analysis.nodes[j].has(SemanticNodeFlag.hidden) || !analysis.nodes[j].visibleTextBytes) continue;
            if (!classOrId(c, "post_wrapper") || posting != size_t.max) return false;
            posting = j;
        }
        if (posting == size_t.max) return false;
        auto owner = moderationPostingOwner(tree, analysis, posting);
        if (owner.body == semanticNoNode || ids.length >= maxSemanticReplies) return false;
        auto id = attribute(tree.nodes[owner.body], "id");
        foreach (prior; ids) if (prior == id) return false;
        ids ~= id;
    }
    return ids.length >= 2;
}

private bool explicitForumPost(const ref HtmlNode node) pure {
    return classOrId(node, "forum-post") ||
        (classOrId(node, "message") && !classOrId(node, "userContent")) ||
        classOrId(node, "itemcomment") || classOrId(node, "itemdiscussion") ||
        (node.name == "article" && attribute(node, "id").length && classRoleSuffix(node, "comment"));
}

private bool explicitReplyRoot(const ref HtmlNode node, const ref SemanticAnalysis analysis, size_t i) pure {
    return analysis.nodes[i].has(SemanticNodeFlag.reply) || explicitForumPost(node);
}

/// Conventional reply templates sometimes expose explicit username and
/// content fields as siblings rather than using schema.org or a named
/// author class. Treat these as field evidence only inside a verified
/// reply wrapper and a local paired-field layout, never anywhere else.
private bool pairedReplyField(const ref HtmlTree tree, const ref SemanticAnalysis analysis,
        size_t index, size_t root, string field, string siblingField) pure {
    const ref node = tree.nodes[index];
    if (!explicitReplyRoot(tree.nodes[root], analysis, root) ||
            !classOrId(node, field) || itemScope(node)) return false;
    if (node.name != "div" && node.name != "span" && node.name != "a" &&
            node.name != "p" && node.name != "blockquote") return false;
    auto parent = node.parentIndex;
    if (parent == size_t.max || (parent != root && (!replyBodyWrapper(tree.nodes[parent]) ||
            tree.nodes[parent].parentIndex != root))) return false;
    size_t matches;
    for (size_t i = parent + 1; i < analysis.nodes[parent].subtreeEnd;
            i = analysis.nodes[i].subtreeEnd) {
        const ref candidate = tree.nodes[i];
        const ref fact = analysis.nodes[i];
        if (i == index || candidate.kind != HtmlNodeKind.element ||
                fact.has(SemanticNodeFlag.hidden) || !fact.visibleTextBytes || itemScope(candidate)) continue;
        if (classOrId(candidate, siblingField) && ++matches > 1) return false;
    }
    return matches == 1;
}
private ubyte replyAuthorPriority(const ref HtmlTree tree, const ref SemanticAnalysis analysis,
        size_t index, size_t replyRoot) pure {
    const ref node = tree.nodes[index];
    if (!permittedAuthorScope(node)) return 0;
    if (hasToken(attribute(node, "rel"), "author") || classSuffix(node, "comment-author-name") ||
            classSuffix(node, "reply-author-name") || classSuffix(node, "forum-post-author")) return 4;
    if (explicitForumPost(tree.nodes[replyRoot]) && node.name == "a" && classOrId(node, "username")) return 4;
    if (pairedReplyField(tree, analysis, index, replyRoot, "username", "content")) return 3;
    if (explicitForumPost(tree.nodes[replyRoot])) {
        if ((node.name == "a" || node.name == "span" || node.name == "h3" || node.name == "h4") &&
                (classRoleSuffix(node, "author-pane-author") || classRoleSuffix(node, "post-author-name") ||
                    classRoleSuffix(node, "message-author-name"))) return 4;
        if (classRoleSuffix(node, "comment-author") || classRoleSuffix(node, "message-author") ||
                classRoleSuffix(node, "post-author")) return 1;
    }
    // A formatted-name field inside explicit comment attribution is more
    // specific than its enclosing label/avatar/author wrapper.
    if (classOrId(node, "fn") && (node.name == "cite" || node.name == "b" ||
            node.name == "span" || node.name == "a")) {
        bool footer;
        for (size_t p = node.parentIndex; p != size_t.max && p != replyRoot;
                p = tree.nodes[p].parentIndex) {
            if (itemScope(tree.nodes[p])) break;
            if (classSuffix(tree.nodes[p], "comment-author")) return 4;
            if (tree.nodes[p].name == "footer") footer = true;
            if (footer && classOrId(tree.nodes[p], "comment-body")) return 4;
        }
    }
    if (hasToken(attribute(node, "itemprop"), "author")) return 3;
    if (analysis.nodes[index].has(SemanticNodeFlag.byline)) return 2;
    if (classSuffix(node, "comment-author") || classSuffix(node, "reply-author")) return 1;
    return 0;
}

private bool explicitReplyAuthor(const ref HtmlTree tree, const ref SemanticAnalysis analysis,
        size_t index, size_t replyRoot) pure {
    return replyAuthorPriority(tree, analysis, index, replyRoot) != 0;
}

private bool explicitReplyBodyMarker(const ref HtmlNode node, bool typedRoot) pure {
    if (typedRoot && hasToken(attribute(node, "itemprop"), "text")) return true;
    foreach (suffix; ["comment-content", "comment-text", "comment-message", "reply-content", "reply-body", "forum-post-content"])
        if (classSuffix(node, suffix)) return true;
    if (!replyBodyWrapper(node) && (classRoleSuffix(node, "comment-content") || classRoleSuffix(node, "comment-text") ||
            classRoleSuffix(node, "reply-content") || classRoleSuffix(node, "message-content") ||
            classRoleSuffix(node, "message-text") || classRoleSuffix(node, "post-content")))
        return true;
    return classOrId(node, "messageText") ||
        (classOrId(node, "message") && classOrId(node, "userContent"));
}

/// A named posting-attribution header and a separate sibling body
/// provide independent source evidence even when a component names
/// their common presentation wrapper "content". An arbitrary list
/// inside a reply is not enough to assign a timestamp.
private size_t postingTimeContainer(const ref HtmlTree tree, const ref SemanticAnalysis analysis,
        size_t index, size_t replyRoot) pure {
    if (!explicitForumPost(tree.nodes[replyRoot]) || tree.nodes[index].name != "time" ||
            !attribute(tree.nodes[index], "datetime").length) return size_t.max;
    for (size_t p = tree.nodes[index].parentIndex; p != size_t.max && p != replyRoot;
            p = tree.nodes[p].parentIndex) {
        const ref node = tree.nodes[p];
        if (node.name != "header" && node.name != "div") continue;
        if (!(classRoleSuffix(node, "message-attribution") || classRoleSuffix(node, "post-attribution") ||
                classRoleSuffix(node, "reply-attribution"))) continue;
        auto parent = node.parentIndex;
        if (parent == size_t.max) return size_t.max;
        size_t namedBodies;
        for (size_t i = parent+1; i < analysis.nodes[parent].subtreeEnd;
                i = analysis.nodes[i].subtreeEnd)
            if (i != p && !analysis.nodes[i].has(SemanticNodeFlag.hidden) &&
                    analysis.nodes[i].visibleTextBytes &&
                    explicitReplyBodyMarker(tree.nodes[i], typedReply(tree.nodes[replyRoot]))) ++namedBodies;
        if (namedBodies == 1) return p;
        return size_t.max;
    }
    return size_t.max;
}

private bool explicitAttributionPath(const ref HtmlTree tree, const ref SemanticAnalysis analysis,
        size_t index, size_t stop, size_t replyRoot) pure {
    for (size_t p = index; p != size_t.max && p != stop; p = tree.nodes[p].parentIndex) {
        const ref n = tree.nodes[p];
        const ref f = analysis.nodes[p];
        if (f.has(SemanticNodeFlag.hidden) || explicitChromeMarker(n) || n.name == "button" || n.name == "form" ||
                f.has(SemanticNodeFlag.timestamp) || replyAuthorPriority(tree, analysis, p, replyRoot)) return true;
        foreach (marker; ["comment-header", "comment-meta", "comment-metadata", "reply-header", "reply-meta",
                "forum-post-header", "forum-post-meta", "comment-actions", "reply-actions", "comment-reply-link"])
            if (classSuffix(n, marker)) return true;
        if (explicitForumPost(tree.nodes[replyRoot]))
            foreach (marker; ["messageUserInfo", "messageMeta", "privateControls", "underPost"])
                if (classOrId(n, marker)) return true;
    }
    return false;
}

/// A nested explicit body is narrower only when the surrounding source
/// contains no other substantive text. General block or long direct prose
/// outside an explicit body likewise prevents incomplete replay bodies.
private bool substantiveOutsideBody(const ref HtmlTree tree, const ref SemanticAnalysis analysis,
        size_t outer, size_t inner, size_t replyRoot, bool anyText) pure {
    for (size_t i = outer + 1; i < analysis.nodes[outer].subtreeEnd; ++i) {
        const ref n = tree.nodes[i];
        const ref f = analysis.nodes[i];
        if (i == inner || f.has(SemanticNodeFlag.hidden) ||
                (explicitReplyRoot(n, analysis, i) && (attribute(n, "id").length || typedReply(n)))) {
            i = f.subtreeEnd - 1;
            continue;
        }
        if (n.kind != HtmlNodeKind.text || !f.visibleTextBytes ||
                explicitAttributionPath(tree, analysis, i, outer, replyRoot)) continue;
        if (anyText || f.visibleTextBytes >= 40) return true;
        for (size_t p = n.parentIndex; p != size_t.max && p != outer; p = tree.nodes[p].parentIndex) {
            const ref a = analysis.nodes[p];
            if (a.has(SemanticNodeFlag.paragraph) || a.has(SemanticNodeFlag.quote) ||
                    a.has(SemanticNodeFlag.code) || a.has(SemanticNodeFlag.table)) return true;
        }
    }
    return false;
}

/// Narrow replay only after final ownership and accepted metadata are known.
/// No tentative reply marker or text-length threshold may discard a short
/// substantive statement still owned by this reply.
private bool modificationTimeContext(const ref HtmlTree tree, size_t node, size_t replyRoot) pure {
    for (size_t p = node; p != size_t.max && p != replyRoot; p = tree.nodes[p].parentIndex)
        if (hasToken(attribute(tree.nodes[p], "itemprop"), "dateModified")) return true;
    return false;
}

private string trimField(string value) pure nothrow @nogc {
    size_t begin, end = value.length;
    while (begin < end && tokenSpace(value[begin])) ++begin;
    while (end > begin && tokenSpace(value[end-1])) --end;
    return value[begin .. end];
}

private string directFieldText(const ref HtmlTree tree, const ref SemanticAnalysis analysis,
        size_t index) pure {
    string result;
    foreach (i; index + 1 .. cast(size_t)analysis.nodes[index].subtreeEnd) {
        const ref node = tree.nodes[i];
        if (node.kind != HtmlNodeKind.text || node.parentIndex != index) return null;
        auto value = trimField(node.text);
        if (!value.length) continue;
        if (result.length) return null;
        result = value;
    }
    return result;
}

private bool fieldDigits(string value, size_t minimum, size_t maximum) pure nothrow @nogc {
    if (value.length < minimum || value.length > maximum) return false;
    foreach (c; value) if (c < '0' || c > '9') return false;
    return true;
}

private string[] fieldWords(string value) pure {
    string[] words;
    size_t at;
    while (at < value.length) {
        while (at < value.length && tokenSpace(value[at])) ++at;
        size_t end = at;
        while (end < value.length && !tokenSpace(value[end])) ++end;
        if (end == at) break;
        if (words.length == 8) return null;
        words ~= value[at .. end];
        at = end;
    }
    return words;
}

private uint fieldNumber(string value) pure nothrow @nogc {
    uint result;
    foreach (c; value) result = result * 10 + cast(uint)(c - '0');
    return result;
}

private bool validCalendarDay(uint year, uint month, uint day) pure nothrow @nogc {
    if (!year || month < 1 || month > 12 || !day) return false;
    immutable uint[12] days = [31,28,31,30,31,30,31,31,30,31,30,31];
    uint limit = days[month - 1];
    if (month == 2 && year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)) ++limit;
    return day <= limit;
}

private bool dateToken(string value) pure {
    foreach (separator; ['-', '/', '.']) {
        size_t first = size_t.max, second = size_t.max;
        foreach (i, c; value) if (c == separator) {
            if (first == size_t.max) first = i;
            else if (second == size_t.max) second = i;
            else { second = size_t.max; break; }
        }
        if (first == size_t.max || second == size_t.max) continue;
        auto a = value[0 .. first], b = value[first+1 .. second], c = value[second+1 .. $];
        if (!fieldDigits(b, 1, 2)) continue;
        if (fieldDigits(a, 4, 4) && fieldDigits(c, 1, 2) &&
                validCalendarDay(fieldNumber(a), fieldNumber(b), fieldNumber(c))) return true;
        if (fieldDigits(a, 1, 2) && fieldDigits(c, 4, 4) &&
                (validCalendarDay(fieldNumber(c), fieldNumber(a), fieldNumber(b)) ||
                 validCalendarDay(fieldNumber(c), fieldNumber(b), fieldNumber(a)))) return true;
    }
    return false;
}

private bool clockToken(string value, bool meridian) pure {
    size_t colon = size_t.max;
    foreach (i, c; value) if (c == ':') {
        if (colon != size_t.max) return false;
        colon = i;
    }
    if (colon == size_t.max || !fieldDigits(value[0 .. colon], 1, 2) ||
            !fieldDigits(value[colon+1 .. $], 2, 2)) return false;
    auto hour = fieldNumber(value[0 .. colon]);
    auto minute = fieldNumber(value[colon+1 .. $]);
    return minute < 60 && (meridian ? hour >= 1 && hour <= 12 : hour < 24);
}

/// Only known compact display grammars can exclude literal date labels
/// from a structured body. This is not a date parser or timestamp guess.
/// Unknown languages, formats, arbitrary digits, and prose stay replayable.
private bool explicitDateLabel(string value) pure {
    if (value.length > 128) return false;
    auto words = fieldWords(value);
    if (!words.length) return false;
    size_t at;
    if (dateToken(words[0])) at = 1;
    else {
        uint month;
        foreach (i, name; ["January", "February", "March", "April", "May", "June", "July", "August",
                "September", "October", "November", "December"])
            if (tokenEqual(words[0], name) || tokenEqual(words[0], name[0 .. 3]))
                month = cast(uint)(i + 1);
        if (month && words.length >= 3) {
            auto day = words[1];
            if (day.length && day[$-1] == ',') day = day[0 .. $-1];
            if (!fieldDigits(day, 1, 2) || !fieldDigits(words[2], 4, 4) ||
                    !validCalendarDay(fieldNumber(words[2]), month, fieldNumber(day))) return false;
            at = 3;
        } else if (words.length >= 3 && fieldDigits(words[0], 1, 4) &&
                tokenEqual(words[2], "ago")) {
            bool unit;
            foreach (name; ["day", "days", "hour", "hours", "minute", "minutes",
                    "week", "weeks", "month", "months", "year", "years"])
                unit |= tokenEqual(words[1], name);
            if (!unit) return false;
            at = 3;
        } else return false;
    }
    if (at == words.length) return true;
    if (tokenEqual(words[at], "at") || words[at] == "в") ++at;
    if (at == words.length) return false;
    bool meridian = at+1 < words.length &&
        (tokenEqual(words[at+1], "am") || tokenEqual(words[at+1], "pm"));
    if (!clockToken(words[at++], meridian)) return false;
    if (meridian) ++at;
    return at == words.length;
}

private string explicitCountLabel(string value) pure {
    auto words = fieldWords(value);
    if (!words.length || words.length > 2 || !fieldDigits(words[0], 1, 12)) return null;
    if (words.length == 2 && !tokenEqual(words[1], "vote") && !tokenEqual(words[1], "votes") &&
            !tokenEqual(words[1], "like") && !tokenEqual(words[1], "likes")) return null;
    return words[0];
}

/// Absolute attribution permalinks are only local when the source's
/// unambiguous canonical link says so. Do not compare fragments alone.
private bool sameDocumentHref(const ref HtmlTree tree,
        const ref SemanticAnalysis analysis, string base) pure {
    string canonical;
    foreach (i, ref const node; tree.nodes) {
        if (node.name != "head" || node.kind != HtmlNodeKind.element) continue;
        if (analysis.nodes[i].subtreeEnd - i > 512) return false;
        foreach (j; i+1 .. cast(size_t)analysis.nodes[i].subtreeEnd) {
            const ref n = tree.nodes[j];
            if (n.name == "base" && attribute(n, "href").length) return false;
            if (n.name != "link" || !hasToken(attribute(n, "rel"), "canonical")) continue;
            auto value = attribute(n, "href");
            if (!value.length || (canonical.length && canonical != value)) return false;
            canonical = value;
        }
        break;
    }
    if (!base.length) return true;
    bool webUrl = (base.length > 7 && base[0 .. 7] == "http://") ||
        (base.length > 8 && base[0 .. 8] == "https://");
    return webUrl && canonical.length && base == canonical;
}

/// A conventional comment-attribution link can carry a literal posting
/// date without a machine timestamp. Require a source-local permalink
/// targeting an ancestor of the same independently owned reply. A link
/// to a related article or another reply, even in a metadata wrapper,
/// cannot explain away substantive text.
private bool sameReplyAttributionPermalink(const ref HtmlTree tree,
        const ref SemanticAnalysis analysis, size_t anchor, size_t replyRoot) pure {
    const ref node = tree.nodes[anchor];
    if (node.name != "a" || itemScope(node)) return false;
    auto container = node.parentIndex;
    if (container == size_t.max || container == replyRoot) return false;
    const ref field = tree.nodes[container];
    if (itemScope(field) || (!classOrId(field, "comment-meta") && !classOrId(field, "comment-metadata") &&
            !classOrId(field, "commentmetadata") && !classOrId(field, "reply-meta"))) return false;
    auto href = attribute(node, "href");
    size_t hash = size_t.max;
    foreach (i, c; href) if (c == '#') hash = i;
    if (hash == size_t.max || hash + 1 == href.length ||
            !sameDocumentHref(tree, analysis, href[0 .. hash]) ||
            !explicitDateLabel(directFieldText(tree, analysis, anchor))) return false;
    auto fragment = href[hash + 1 .. $];
    size_t occurrences;
    foreach (ref const n; tree.nodes) {
        if (n.name == "base" && attribute(n, "href").length) return false;
        if (attribute(n, "id") == fragment && ++occurrences > 1) return false;
    }
    if (occurrences != 1) return false;
    for (size_t p = container; p != size_t.max; p = tree.nodes[p].parentIndex) {
        if (attribute(tree.nodes[p], "id") == fragment) return true;
        if (p == replyRoot) break;
    }
    return false;
}

/// WordPress-style says text is a separately marked presentation label
/// only when the containing local author field actually owns our selected
/// author. Never remove a generic short span or in-body phrasing.
private bool provenAuthorLabel(const ref HtmlTree tree, const ref SemanticAnalysis analysis,
        size_t index, const ref SemanticReply reply) pure {
    const ref node = tree.nodes[index];
    if (node.name != "span" || itemScope(node) || !classOrId(node, "says") || reply.authorSource == size_t.max ||
            !tokenEqual(directFieldText(tree, analysis, index), "says:")) return false;
    auto parent = node.parentIndex;
    return parent != size_t.max && parent != reply.sourceRoot &&
        classSuffix(tree.nodes[parent], "comment-author") &&
        reply.authorSource > parent && reply.authorSource < analysis.nodes[parent].subtreeEnd &&
        (reply.authorSource < index || reply.authorSource >= analysis.nodes[index].subtreeEnd);
}

/// A local paired username/content component may expose explicit date
/// and rating fields as siblings. Only a unique body and author field
/// matching the final accepted author authorize removing these auxiliary
/// values. Unmarked prose, labels in body containers, and unrelated
/// date/rating references stay in the replay body.
private bool pairedAuxiliaryField(const ref HtmlTree tree, const ref SemanticAnalysis analysis,
        size_t index, const ref SemanticReply reply) pure {
    const ref node = tree.nodes[index];
    if (node.name != "div" && node.name != "span") return false;
    bool dateField = hasToken(attribute(node, "class"), "date");
    bool ratingField = hasToken(attribute(node, "class"), "rating");
    if (dateField == ratingField) return false;
    const ref f = analysis.nodes[index];
    if (!f.visibleTextBytes || f.visibleTextBytes > 128 || f.paragraphCount ||
            itemScope(node) || reply.authorSource == size_t.max) return false;
    if (dateField) {
        if (!explicitDateLabel(directFieldText(tree, analysis, index))) return false;
    } else {
        bool label, count;
        for (size_t i = index+1; i < f.subtreeEnd; i = analysis.nodes[i].subtreeEnd) {
            const ref child = tree.nodes[i];
            if (child.kind == HtmlNodeKind.element) {
                if (label || child.name != "strong" ||
                        !tokenEqual(directFieldText(tree, analysis, i), "Rating:")) return false;
                label = true;
            } else if (child.kind == HtmlNodeKind.text) {
                auto value = trimField(child.text);
                if (!value.length) continue;
                if (count || !explicitCountLabel(value).length) return false;
                count = true;
            } else return false;
        }
        if (!label || !count) return false;
    }
    auto parent = node.parentIndex;
    if (parent == size_t.max || (parent != reply.sourceRoot &&
            (!replyBodyWrapper(tree.nodes[parent]) || tree.nodes[parent].parentIndex != reply.sourceRoot))) return false;
    size_t username = size_t.max, body = size_t.max;
    for (size_t i = parent + 1; i < analysis.nodes[parent].subtreeEnd;
            i = analysis.nodes[i].subtreeEnd) {
        const ref child = tree.nodes[i];
        if (child.kind != HtmlNodeKind.element || analysis.nodes[i].has(SemanticNodeFlag.hidden) ||
                !analysis.nodes[i].visibleTextBytes) continue;
        if (pairedReplyField(tree, analysis, i, reply.sourceRoot, "username", "content")) {
            if (username != size_t.max) return false;
            username = i;
        }
        if (pairedReplyField(tree, analysis, i, reply.sourceRoot, "content", "username")) {
            if (body != size_t.max) return false;
            body = i;
        }
    }
    return username != size_t.max && body != size_t.max &&
        reply.authorSource >= username && reply.authorSource < analysis.nodes[username].subtreeEnd &&
        (reply.bodySource == size_t.max || (reply.bodySource >= body &&
            reply.bodySource < analysis.nodes[body].subtreeEnd));
}

private bool asciiCount(string value) pure nothrow @nogc {
    bool digit;
    foreach (c; value) {
        if (c >= '0' && c <= '9') digit = true;
        else if (!tokenSpace(c)) return false;
    }
    return digit;
}

/// Typed position/interaction metadata is auxiliary only when it is
/// separately source-owned by the post and outside its explicit text.
/// A statistic or number embedded in authored prose is still part of
/// the reply, even when marked with the same schema.org property.
private bool typedPostingAuxiliary(const ref HtmlTree tree,
        const ref SemanticAnalysis analysis, size_t index,
        const ref SemanticReply reply) pure {
    const ref node = tree.nodes[index];
    bool position = hasToken(attribute(node, "itemprop"), "position") && !itemScope(node);
    bool statistic = schemaOnlyType(node, "InteractionCounter") &&
        hasToken(attribute(node, "itemprop"), "interactionStatistic");
    if (!position && !statistic) return false;
    const ref fact = analysis.nodes[index];
    if (!fact.visibleTextBytes || fact.visibleTextBytes > 128 || fact.paragraphCount ||
            reply.authorSource == size_t.max || reply.timestampSource == size_t.max) return false;
    auto posting = sourcePostingOwner(tree, analysis, reply.sourceRoot);
    if (posting.body == semanticNoNode || posting.author == semanticNoNode ||
            reply.authorSource < posting.author ||
            reply.authorSource >= analysis.nodes[posting.author].subtreeEnd) return false;
    size_t branch = index;
    while (tree.nodes[branch].parentIndex != size_t.max &&
            tree.nodes[branch].parentIndex != reply.sourceRoot)
        branch = tree.nodes[branch].parentIndex;
    if (tree.nodes[branch].parentIndex != reply.sourceRoot || branch == posting.body) return false;
    if (position) {
        if (reply.authorSource < branch || reply.authorSource >= analysis.nodes[branch].subtreeEnd ||
                reply.timestampSource < branch || reply.timestampSource >= analysis.nodes[branch].subtreeEnd)
            return false;
        bool numeric;
        foreach (i; index + 1 .. cast(size_t)fact.subtreeEnd) {
            const ref child = tree.nodes[i];
            if (child.kind != HtmlNodeKind.text || child.parentIndex != index ||
                    !asciiCount(child.text)) return false;
            numeric = true;
        }
        return numeric;
    }
    if (branch != index) return false;
    string count, displayCount, action;
    string displayRole;
    for (size_t i = index + 1; i < fact.subtreeEnd;
            i = analysis.nodes[i].subtreeEnd) {
        const ref child = tree.nodes[i];
        if (child.name == "meta") {
            if (hasToken(attribute(child, "itemprop"), "userInteractionCount")) {
                auto value = trimField(attribute(child, "content"));
                if (!fieldDigits(value, 1, 12) || count.length) return false;
                count = value;
            }
            if (hasToken(attribute(child, "itemprop"), "interactionType")) {
                if (action.length) return false;
                auto value = attribute(child, "content");
                if (value == "http://schema.org/LikeAction" || value == "https://schema.org/LikeAction")
                    action = "like";
                else if (value == "http://schema.org/VoteAction" || value == "https://schema.org/VoteAction")
                    action = "vote";
                else return false;
            }
            continue;
        }
        string label;
        if (child.kind == HtmlNodeKind.text) {
            label = trimField(child.text);
            if (!label.length) continue;
        } else if (child.name == "span" && !itemScope(child)) {
            label = directFieldText(tree, analysis, i);
            if (!label.length && analysis.nodes[i].visibleTextBytes) return false;
        } else return false;
        if (!label.length) continue;
        if (displayCount.length) return false;
        displayCount = explicitCountLabel(label);
        if (!displayCount.length) return false;
        auto words = fieldWords(label);
        if (words.length == 2) displayRole = words[1];
    }
    bool roleMatches = !displayRole.length ||
        (action == "like" && (tokenEqual(displayRole, "like") || tokenEqual(displayRole, "likes"))) ||
        (action == "vote" && (tokenEqual(displayRole, "vote") || tokenEqual(displayRole, "votes")));
    return count.length && displayCount == count && action.length && roleMatches;
}

private bool acceptedReplayMetadata(const ref HtmlTree tree, const ref SemanticAnalysis analysis,
        size_t textIndex, const ref SemanticReply reply, bool discussionOnly) pure {
    // Modification dates are not the posting timestamp. Preserve their
    // visible source text rather than treating them as selected metadata.
    if (modificationTimeContext(tree, textIndex, reply.sourceRoot)) return false;
    bool interactive;
    for (size_t p = tree.nodes[textIndex].parentIndex; p != size_t.max && p != reply.sourceRoot;
            p = tree.nodes[p].parentIndex) {
        const ref n = tree.nodes[p];
        if (p == reply.authorSource || p == reply.timestampSource) return true;
        if (discussionOnly && (sameReplyAttributionPermalink(tree, analysis, p, reply.sourceRoot) ||
                provenAuthorLabel(tree, analysis, p, reply) ||
                pairedAuxiliaryField(tree, analysis, p, reply) ||
                typedPostingAuxiliary(tree, analysis, p, reply))) return true;
        if (itemScope(n)) return false; // independently typed non-author evidence
        // A native button is explicit UI. Other elements need actual
        // interactive semantics and an explicit action role/marker; a
        // surrounding metadata/header class alone never explains text.
        if (n.name == "button") return true;
        interactive |= (n.name == "a" && attribute(n, "href").length != 0) ||
            hasToken(attribute(n, "role"), "button");
        if (!interactive) continue;
        foreach (marker; ["comment-actions", "reply-actions", "comment-reply-link", "reply-link",
                "comment-like-link", "comment-permalink", "reply-permalink"])
            if (classSuffix(n, marker)) return true;
        if (explicitForumPost(tree.nodes[reply.sourceRoot]) && classOrId(n, "privateControls")) return true;
    }
    return false;
}

private struct ExplicitReplyEvidence {
    uint body = semanticNoNode;
    bool hasExplicitBody;
    uint author = semanticNoNode;
}

/// Within a separately identified reply root, exact body/author markup
/// can survive arbitrary presentation wrappers. Foreign scopes and nested
/// replies are never evidence for their parent. Ambiguous disjoint body
/// wrappers do not authorize selectively dropping any of them.
private ExplicitReplyEvidence explicitReplyEvidence(const ref HtmlTree tree,
        const ref SemanticAnalysis analysis, size_t root, bool allowShort = false) pure {
    ExplicitReplyEvidence result;
    bool ambiguousBody, lowLinkBody, highLinkBody;
    bool highLinkEligible = allowShort && attribute(tree.nodes[root], "id").length &&
        (schemaOnlyType(tree.nodes[root], "Comment") ||
         (!itemScope(tree.nodes[root]) && (classOrId(tree.nodes[root], "comment") ||
            classOrId(tree.nodes[root], "reply"))));
    if (highLinkEligible) {
        bool discussionScope;
        for (size_t p = tree.nodes[root].parentIndex; p != size_t.max; p = tree.nodes[p].parentIndex) {
            if (discussionMarker(tree.nodes[p], analysis, p)) { discussionScope = true; break; }
            if (itemScope(tree.nodes[p]) || analysis.nodes[p].has(SemanticNodeFlag.article)) break;
        }
        highLinkEligible = discussionScope;
    }
    size_t bodyCandidates;
    size_t end = analysis.nodes[root].subtreeEnd;
    bool typed = typedReply(tree.nodes[root]);
    for (size_t i = root + 1; i < end; ++i) {
        const ref node = tree.nodes[i];
        const ref fact = analysis.nodes[i];
        if (fact.has(SemanticNodeFlag.hidden) || (explicitReplyRoot(node, analysis, i) &&
                (attribute(node, "id").length || typedReply(node))) || itemScope(node)) {
            i = fact.subtreeEnd - 1; continue;
        }
        bool body = explicitReplyBodyMarker(node, typed) ||
            pairedReplyField(tree, analysis, i, root, "content", "username");
        // A standalone paragraph in a conventional body wrapper is
        // also explicit body evidence if there is no separate body role.
        if (!body && node.name == "p" && node.parentIndex != size_t.max &&
                classOrId(tree.nodes[node.parentIndex], "comment-body") &&
                !replyAuthorPriority(tree, analysis, i, root)) body = true;
        bool lowLink = fact.linkTextBytes <= 0.5 * fact.visibleTextBytes;
        bool corroboratableHighLink = highLinkEligible && fact.visibleTextBytes >= 16 && fact.paragraphCount;
        if (body && fact.visibleTextBytes && (allowShort || fact.visibleTextBytes >= 24) &&
                (lowLink || corroboratableHighLink)) {
            lowLinkBody |= lowLink;
            highLinkBody |= !lowLink;
            result.hasExplicitBody = true;
            if (++bodyCandidates > 64) { ambiguousBody = true; break; }
            if (result.body == semanticNoNode) result.body = cast(uint)i;
            else if (i < analysis.nodes[result.body].subtreeEnd) {
                if (!substantiveOutsideBody(tree, analysis, result.body, i, root, true)) result.body = cast(uint)i;
            } else ambiguousBody = true;
        }
    }
    if (ambiguousBody || (result.body != semanticNoNode &&
            substantiveOutsideBody(tree, analysis, root, result.body, root, false))) result.body = semanticNoNode;
    ubyte priority;
    size_t timestampContainer = size_t.max;
    bool ambiguousTime;
    for (size_t i = root + 1; i < end; ++i) {
        const ref node = tree.nodes[i];
        const ref fact = analysis.nodes[i];
        if (i == result.body || (result.body == semanticNoNode && explicitReplyBodyMarker(node, typed)) ||
                fact.has(SemanticNodeFlag.hidden) ||
                (explicitReplyRoot(node, analysis, i) && (attribute(node, "id").length || typedReply(node))) ||
                (itemScope(node) && !permittedAuthorScope(node))) { i = fact.subtreeEnd - 1; continue; }
        if (highLinkBody && node.name == "time" && attribute(node, "datetime").length &&
                !modificationTimeContext(tree, i, root)) {
            size_t container = size_t.max;
            for (size_t p = node.parentIndex; p != size_t.max && p != root;
                    p = tree.nodes[p].parentIndex) {
                const ref parent = tree.nodes[p];
                const ref pf = analysis.nodes[p];
                if (itemScope(parent) || pf.has(SemanticNodeFlag.paragraph) ||
                        pf.has(SemanticNodeFlag.quote) || pf.has(SemanticNodeFlag.code) ||
                        pf.has(SemanticNodeFlag.table) || explicitReplyBodyMarker(parent, typed)) break;
                if (classOrId(parent, "byline") || classSuffix(parent, "comment-meta") ||
                        classSuffix(parent, "comment-metadata") || classSuffix(parent, "reply-meta")) {
                    container = p;
                    break;
                }
            }
            if (container != size_t.max) {
                if (timestampContainer != size_t.max) ambiguousTime = true;
                else timestampContainer = container;
            }
        }
        auto candidate = replyAuthorPriority(tree, analysis, i, root);
        if (candidate > priority && fact.visibleTextBytes && fact.visibleTextBytes <= maxSemanticReplyFieldBytes) {
            priority = candidate;
            result.author = cast(uint)i;
        }
        if (itemScope(node)) i = fact.subtreeEnd - 1;
    }
    if (highLinkBody) {
        bool corroborated = !ambiguousTime && timestampContainer != size_t.max &&
            result.author != semanticNoNode && result.author >= timestampContainer &&
            result.author < analysis.nodes[timestampContainer].subtreeEnd;
        if (!corroborated) {
            result.hasExplicitBody = lowLinkBody;
            if (result.body != semanticNoNode &&
                    analysis.nodes[result.body].linkTextBytes > 0.5 * analysis.nodes[result.body].visibleTextBytes)
                result.body = semanticNoNode;
        }
    }
    return result;
}

private bool attributionFooter(const ref HtmlTree tree, const ref SemanticAnalysis analysis,
        size_t index, size_t replyRoot = size_t.max) pure {
    if (tree.nodes[index].name != "footer" || explicitChromeMarker(tree.nodes[index])) return false;
    const ref fact = analysis.nodes[index];
    bool explicitReplyFooter = replyRoot != size_t.max && fact.visibleTextBytes <= 1024 &&
        (classSuffix(tree.nodes[index], "comment-meta") || classSuffix(tree.nodes[index], "comment-metadata") ||
            classSuffix(tree.nodes[index], "reply-meta"));
    if (fact.linkTextBytes > 0.35 * fact.visibleTextBytes && !explicitReplyFooter) return false;
    foreach (i; index + 1 .. cast(size_t) fact.subtreeEnd)
        if (!analysis.nodes[i].has(SemanticNodeFlag.hidden) &&
                (analysis.nodes[i].has(SemanticNodeFlag.byline) ||
                    analysis.nodes[i].has(SemanticNodeFlag.timestamp) ||
                    (replyRoot != size_t.max && explicitReplyAuthor(tree, analysis, i, replyRoot)))) return true;
    return false;
}

private bool discussionKind(SemanticRegionKind kind) pure nothrow @nogc {
    return kind == SemanticRegionKind.discussion || kind == SemanticRegionKind.forum;
}

/// Conventional discussion markers require exact tokens, rather than
/// substring matches which can mistake an editorial comments topic for UI.
private bool discussionMarker(const ref HtmlNode node, const ref SemanticAnalysis analysis, size_t i) pure {
    if (analysis.nodes[i].has(SemanticNodeFlag.discussion)) return true;
    const cls = attribute(node, "class"), id = attribute(node, "id");
    if (!cls.length && !id.length) return false;
    foreach (marker; ["comment-list", "comments-list", "commentlist", "message-list", "messageList"])
        if (hasToken(cls, marker) || hasToken(id, marker)) return true;
    // Public block-editor container roles, not a generic `*-comments`
    // suffix that could match an entire page marked no-comments.
    if (classOrId(node, "wp-block-comments") || classOrId(node, "wp-block-comment-template")) return true;
    return (hasToken(cls, "responses") || hasToken(id, "responses")) &&
        hasToken(attribute(node, "role"), "region");
}

/// Schema.org Article.comment directly identifies an attached discussion
/// even without a conventional comments container. Nested Comment.comment
/// scopes remain replies to the first explicit comment, not new documents.
private bool inlineTypedCommentRoot(const ref HtmlTree tree, const ref SemanticAnalysis analysis,
        const bool[] markers, size_t index) pure {
    const ref node = tree.nodes[index];
    if (!typedReply(node) || !hasToken(attribute(node, "itemprop"), "comment")) return false;
    for (size_t p = node.parentIndex; p != size_t.max; p = tree.nodes[p].parentIndex) {
        if (markers[p] || typedReply(tree.nodes[p])) return false;
        const ref fact = analysis.nodes[p];
        if (fact.has(SemanticNodeFlag.article)) return true;
        if (itemScope(tree.nodes[p])) return false;
    }
    return false;
}

/// A short direct lead field before an actual prose paragraph is structural
/// corroboration only within a proven discussion context. Position and
/// formatting alone never establish author identity.
private uint directReplyLead(const ref HtmlTree tree, const ref SemanticAnalysis analysis,
        size_t root) pure {
    uint candidate = semanticNoNode;
    // Only explicitly named reply body/content wrappers and their
    // attribution header/footer are transparent here. No arbitrary
    // descendant borrowing, nested reply, or foreign microdata traversal.
    for (size_t i = root + 1; i < analysis.nodes[root].subtreeEnd;) {
        const ref node = tree.nodes[i];
        const ref fact = analysis.nodes[i];
        auto next = cast(size_t)fact.subtreeEnd;
        if (fact.has(SemanticNodeFlag.hidden) || !fact.visibleTextBytes) { i = next; continue; }
        if (fact.has(SemanticNodeFlag.reply) || fact.has(SemanticNodeFlag.discussion) || typedReply(node))
            return semanticNoNode;
        if (node.name == "p" && fact.visibleTextBytes >= 24 &&
                fact.linkTextBytes <= 0.5 * fact.visibleTextBytes) return candidate;
        if (replyBodyWrapper(node)) { ++i; continue; }
        if ((node.name == "footer" || node.name == "header") && node.parentIndex != size_t.max &&
                replyBodyWrapper(tree.nodes[node.parentIndex])) { ++i; continue; }
        if (node.name == "blockquote" || node.name == "time" || fact.has(SemanticNodeFlag.timestamp)) {
            i = next; continue;
        }
        if (candidate == semanticNoNode && fact.visibleTextBytes <= 128 &&
                (explicitReplyAuthor(tree, analysis, i, root) || node.name == "b" || node.name == "strong" ||
                    node.name == "span" || node.name == "a")) candidate = cast(uint)i;
        else if (node.kind == HtmlNodeKind.element) return semanticNoNode;
        i = next;
    }
    return semanticNoNode;
}

/// Explicit reply-linked feeds are standalone forum evidence only when
/// direct article siblings have actual reply-shaped prose and a unique
/// backward parent-id relation. An ordinary article feed is not a forum.
private bool linkedForumFeed(const ref HtmlTree tree, const ref SemanticAnalysis analysis,
        size_t feed) pure {
    const ref root = tree.nodes[feed];
    bool list = (root.name == "ol" || root.name == "ul") &&
        (classOrId(root, "messages") || classOrId(root, "posts") || classOrId(root, "forum-thread"));
    if (!list && !hasToken(attribute(root, "role"), "feed")) return false;
    string[] ids;
    bool linked;
    for (size_t i = feed + 1; i < analysis.nodes[feed].subtreeEnd;
            i = analysis.nodes[i].subtreeEnd) {
        const ref node = tree.nodes[i];
        if (node.kind != HtmlNodeKind.element || analysis.nodes[i].has(SemanticNodeFlag.hidden)) continue;
        auto lead = directReplyLead(tree, analysis, i);
        if ((list ? node.name != "li" : node.name != "article") || itemScope(node) ||
                lead == semanticNoNode || (list && !explicitReplyAuthor(tree, analysis, lead, i)) ||
                ids.length == maxSemanticReplies)
            return false;
        auto id = attribute(node, "id"), parent = attribute(node, "data-parent-id");
        if (!id.length || id.length > 512 || parent.length > 512) return false;
        bool known;
        foreach (prior; ids) {
            if (prior == id) return false;
            if (prior == parent) known = true;
        }
        if (parent.length && !known) return false;
        linked |= known;
        ids ~= id;
    }
    return linked && ids.length >= 2;
}

/// An explicitly labelled region containing a repeated reply list with
/// local unique parent-id relationships and actual author/prose evidence
/// is a language-independent discussion boundary. Labels alone are not.
private bool labelledReplyCollection(const ref HtmlTree tree, const ref SemanticAnalysis analysis,
        size_t root) pure {
    const ref node = tree.nodes[root];
    if (!attribute(node, "aria-label").length ||
            (node.name != "section" && !hasToken(attribute(node, "role"), "region")) || itemScope(node)) return false;
    for (size_t child = root + 1; child < analysis.nodes[root].subtreeEnd;
            child = analysis.nodes[child].subtreeEnd) {
        if (tree.nodes[child].name != "ul" && tree.nodes[child].name != "ol") continue;
        string[] ids;
        bool linked;
        bool qualified = true;
        for (size_t i = child + 1; i < analysis.nodes[child].subtreeEnd;
                i = analysis.nodes[i].subtreeEnd) {
            const ref reply = tree.nodes[i];
            if (reply.kind != HtmlNodeKind.element || analysis.nodes[i].has(SemanticNodeFlag.hidden)) continue;
            auto lead = directReplyLead(tree, analysis, i);
            auto id = attribute(reply, "id"), parent = attribute(reply, "data-parent-id");
            if (reply.name != "li" || itemScope(reply) || lead == semanticNoNode ||
                    !explicitReplyAuthor(tree, analysis, lead, i) || !id.length || id.length > 512 ||
                    parent.length > 512 || ids.length == maxSemanticReplies) { qualified = false; break; }
            bool known;
            foreach (prior; ids) {
                if (prior == id) qualified = false;
                if (prior == parent) known = true;
            }
            if (!qualified || (parent.length && !known)) { qualified = false; break; }
            linked |= known;
            ids ~= id;
        }
        if (qualified && linked && ids.length >= 2) return true;
    }
    return false;
}

/// Assign each corroborated reply to the outer conventional collection or
/// nearest explicitly typed thread. Foreign microdata cannot lend replies.
private uint threadForReply(const ref HtmlTree tree, const ref SemanticAnalysis analysis,
        const bool[] markers, const bool[] replyCandidates, const bool[] questionForums,
        const bool[] conventionalForums, const bool[] moderationForums, size_t index) pure {
    if (markers[index] && typedReply(tree.nodes[index])) return cast(uint)index;
    uint thread = noOwner;
    for (size_t p = tree.nodes[index].parentIndex; p != size_t.max; p = tree.nodes[p].parentIndex) {
        const ref fact = analysis.nodes[p];
        if (typedDiscussion(tree.nodes[p]) || questionForums[p] || conventionalForums[p] || moderationForums[p]) return cast(uint)p;
        if (markers[p]) {
            if (itemScope(tree.nodes[p]) && !typedReply(tree.nodes[p])) return noOwner;
            thread = cast(uint)p;
            continue;
        }
        if ((fact.has(SemanticNodeFlag.article) || fact.has(SemanticNodeFlag.articleBody)) && !replyCandidates[p])
            break;
        if (itemScope(tree.nodes[p]) && !typedReply(tree.nodes[p])) {
            // A foreign scope *between* the reply and a thread cannot
            // lend its content to the thread. Once a thread boundary is
            // reached, however, a typed page shell (e.g. Blog or WebPage)
            // outside that boundary cannot revoke independently owned
            // replies. Stop searching outward; retain the proven owner.
            if (thread == noOwner) return noOwner;
            break;
        }
    }
    return thread;
}

private SemanticBlockKind blockKind(const ref HtmlTree tree, const ref SemanticAnalysis analysis,
        size_t i) pure {
    const ref node = tree.nodes[i];
    const ref f = analysis.nodes[i];
    if (node.name == "figure" || node.name == "img") return SemanticBlockKind.figure;
    if (f.has(SemanticNodeFlag.table)) return SemanticBlockKind.table;
    if (f.has(SemanticNodeFlag.list)) return SemanticBlockKind.list;
    if (f.has(SemanticNodeFlag.quote)) return SemanticBlockKind.quote;
    if (f.has(SemanticNodeFlag.code)) return SemanticBlockKind.code;
    if (f.has(SemanticNodeFlag.definition)) return SemanticBlockKind.definition;
    if (f.has(SemanticNodeFlag.heading)) return SemanticBlockKind.heading;
    if (f.has(SemanticNodeFlag.byline) || f.has(SemanticNodeFlag.timestamp))
        return SemanticBlockKind.metadata;
    if (f.has(SemanticNodeFlag.paragraph)) return SemanticBlockKind.prose;
    return SemanticBlockKind.interstitial;
}

private bool genericProseTag(string tag) pure nothrow @nogc {
    return tag == "div" || tag == "section" || tag == "span" || tag == "font" || tag == "td";
}

/// Derive source-ordered evidence after all ownership and pruning have
/// completed. Counts describe retained nodes, not raw foreign descendants.
private bool deriveBlocks(const ref HtmlTree source, const ref SemanticAnalysis analysis,
        ref SemanticRegion region, ref size_t totalBlocks) pure {
    const n = region.tree.nodes.length;
    auto structuralBelow = new bool[n];
    for (size_t i = n; i-- > 0;) {
        auto p = region.tree.nodes[i].parentIndex;
        if (p != size_t.max)
            structuralBelow[p] |= structuralBelow[i] ||
                blockKind(source, analysis, region.sourceNodes[i]) != SemanticBlockKind.interstitial;
    }
    size_t activeEnd;
    foreach (i, ref const node; region.tree.nodes) {
        const origin = region.sourceNodes[i];
        if (origin >= activeEnd) {
            auto kind = blockKind(source, analysis, origin);
            bool create = node.kind == HtmlNodeKind.text || kind != SemanticBlockKind.interstitial;
            if (!create && genericProseTag(node.name) && !structuralBelow[i] &&
                    analysis.nodes[origin].ownTextBytes >= 40) {
                kind = SemanticBlockKind.prose;
                create = true;
            }
            if (create) {
                if (totalBlocks == maxSemanticBlocks) return false;
                ++totalBlocks;
                activeEnd = analysis.nodes[origin].subtreeEnd;
                region.blocks ~= SemanticBlock(origin, activeEnd, kind);
            }
        }
        if (node.kind == HtmlNodeKind.text && region.blocks.length && origin < activeEnd) {
            auto block = &region.blocks[$-1];
            block.visibleBytes += analysis.nodes[origin].visibleTextBytes;
            if (analysis.nodes[origin].has(SemanticNodeFlag.inLink))
                block.linkBytes += analysis.nodes[origin].visibleTextBytes;
        }
    }
    return true;
}

/// Use the proven v1.1 chrome policy inside the already source-owned
/// article, never against surrounding discussion or independent regions.
private void pruneArticleWithLegacyPolicy(ref SemanticRegion region, bool preserveContext,
        size_t preferredOrigin = size_t.max) pure {
    if (!region.tree.nodes.length) return;
    size_t root = 0;
    // When separate contextual documents exist, retain the whole owned
    // editorial article and leave narrower ordinary-page selection alone.
    if (!preserveContext && preferredOrigin == size_t.max) {
        auto winner = extractMainContent(region.tree, false);
        if (winner.status == MainContentStatus.selected && winner.node < region.tree.nodes.length)
            root = winner.node;
    }
    if (preferredOrigin != size_t.max) {
        foreach (i, origin; region.sourceNodes)
            if (origin == preferredOrigin) { root = i; break; }
    }
    auto selected = selectedContentTreeWithSourceNodes(region.tree, root);
    auto mapping = new size_t[selected.sourceNodes.length];
    size_t observed;
    foreach (i, index; selected.sourceNodes) {
        mapping[i] = region.sourceNodes[index];
        observed += nodeObservation(selected.tree.nodes[i]);
    }
    selected.tree.observedBytes = observed;
    region.tree = selected.tree;
    region.sourceNodes = mapping;
}

/// A conventional editorial wrapper can resolve an otherwise unknown
/// legacy winner only when it has its own visible headline and multiple
/// coherent substantive paragraphs, with no nested independent articles.
private bool conventionalArticleWrapper(const ref HtmlTree source, const ref SemanticAnalysis analysis,
        size_t root) pure {
    const ref node = source.nodes[root];
    if (node.name != "div" && node.name != "section" && node.name != "main") return false;
    bool marker;
    foreach (name; ["main-story", "article-body", "article-content", "story-body", "story-content"])
        marker |= classOrId(node, name);
    if (!marker || explicitChromeMarker(node)) return false;
    bool headline;
    size_t paragraphs;
    for (size_t i = root + 1; i < analysis.nodes[root].subtreeEnd;
            i = analysis.nodes[i].subtreeEnd) {
        const ref n = source.nodes[i];
        const ref f = analysis.nodes[i];
        if (f.has(SemanticNodeFlag.hidden) || f.has(SemanticNodeFlag.chrome)) continue;
        if (f.has(SemanticNodeFlag.article) || f.has(SemanticNodeFlag.articleBody) ||
                f.has(SemanticNodeFlag.discussion) || f.has(SemanticNodeFlag.reply)) return false;
        if (n.name == "h1" && f.visibleTextBytes >= 8 && f.linkTextBytes == 0) headline = true;
        if (n.name == "p" && f.visibleTextBytes >= 40 && f.linkTextBytes <= 0.25 * f.visibleTextBytes)
            ++paragraphs;
    }
    return headline && paragraphs >= 2;
}

/// Retain the exact proven legacy DOM selection only if no retained visible
/// text belongs to any recognized discussion/reply scope. This is explicitly
/// an unclassified compatibility document unless independently corroborated
/// editorial wrapper evidence establishes article identity.
private bool safeCompatibilityRegion(const ref HtmlTree source, const ref SemanticAnalysis analysis,
        const SemanticRegion[] regions, const bool[] markers, const uint[] replyThread,
        const ref MainContentResult winner, ref SelectedContentWithSourceNodes selected,
        ref SemanticRegion region, size_t ignoredRegion = size_t.max,
        bool ignoreArticles = false) pure {
    if (winner.status != MainContentStatus.selected || winner.node >= source.nodes.length) return false;
    if (!selected.tree.nodes.length) return false;
    foreach (i, origin; selected.sourceNodes) {
        const ref facts = analysis.nodes[origin];
        if (facts.nearestDiscussion != semanticNoNode || facts.nearestReply != semanticNoNode)
            return false;
        for (size_t p = origin; p != size_t.max; p = source.nodes[p].parentIndex)
            if (markers[p] || replyThread[p] != noOwner) return false;
        // Require complete ownership disjointness, even for empty elements.
        foreach (index, ref const previous; regions)
            if (index != ignoredRegion && !(ignoreArticles && previous.kind == SemanticRegionKind.article) &&
                    origin >= previous.sourceRoot &&
                    origin < analysis.nodes[previous.sourceRoot].subtreeEnd)
                return false;
    }
    region.kind = SemanticRegionKind.other;
    region.compatibilityFallback = true;
    region.sourceRoot = winner.node;
    auto remap = new size_t[selected.tree.nodes.length];
    remap[] = size_t.max;
    region.tree.nodes = new HtmlNode[selected.tree.nodes.length];
    region.sourceNodes = new size_t[selected.tree.nodes.length];
    size_t retainedCount;
    foreach (i, origin; selected.sourceNodes) {
        if (analysis.nodes[origin].has(SemanticNodeFlag.hidden)) continue;
        auto node = selected.tree.nodes[i];
        if (node.parentIndex != size_t.max) {
            if (remap[node.parentIndex] == size_t.max) continue;
            node.parentIndex = remap[node.parentIndex];
        }
        remap[i] = retainedCount;
        region.tree.nodes[retainedCount] = node;
        region.sourceNodes[retainedCount++] = origin;
        region.tree.observedBytes += nodeObservation(node);
    }
    region.tree.nodes = region.tree.nodes[0 .. retainedCount];
    region.sourceNodes = region.sourceNodes[0 .. retainedCount];
    if (!region.tree.nodes.length) return false;
    if (conventionalArticleWrapper(source, analysis, winner.node)) {
        auto retainedFacts = analyzeSemanticHtml(region.tree);
        if (retainedFacts.valid && conventionalArticleWrapper(region.tree, retainedFacts, 0)) {
            region.kind = SemanticRegionKind.article;
            region.compatibilityFallback = false;
        }
    }
    return true;
}

/// Independent article identity needs more than a short card carrying an
/// <article> wrapper. Require its own unlinked headline and multiple actual
/// retained editorial paragraphs under a main landmark's sibling sequence.
private string independentArticleHeadline(const ref HtmlTree source, const ref SemanticAnalysis analysis,
        const ref SemanticRegion region) pure {
    auto root = region.sourceRoot;
    if (!analysis.nodes[root].has(SemanticNodeFlag.article) ||
            classOrId(source.nodes[root], "recommendation")) return null;
    auto parent = source.nodes[root].parentIndex;
    if (parent == size_t.max || (source.nodes[parent].name != "main" &&
            !hasToken(attribute(source.nodes[parent], "role"), "main"))) return null;
    size_t paragraphs;
    string headline;
    foreach (ref const block; region.blocks) {
        auto tag = source.nodes[block.sourceRoot].name;
        if (tag == "p" && block.score == 2 && block.visibleBytes >= 40 &&
                block.linkBytes <= 0.25 * block.visibleBytes) ++paragraphs;
        if (!headline.length && (tag == "h1" || tag == "h2") && block.visibleBytes >= 8 &&
                block.visibleBytes <= 512 && block.linkBytes == 0) {
            char[] bytes;
            foreach (origin; region.sourceNodes) {
                if (origin < block.sourceRoot) continue;
                if (origin >= block.sourceEnd) break;
                if (source.nodes[origin].kind == HtmlNodeKind.text) bytes ~= source.nodes[origin].text;
                if (bytes.length > 512) return null;
            }
            headline = bytes.idup;
        }
    }
    return paragraphs >= 2 ? headline : null;
}

/// A repeated linked headline with at most one paragraph is card/teaser
/// evidence, not proof of a separately authored document. A full article
/// (articleBody, multiple paragraphs, independent scopes) never qualifies.
private string linkedArticleCardDestination(const ref HtmlTree tree,
        const ref SemanticAnalysis analysis, size_t root) pure {
    const ref node = tree.nodes[root];
    const ref facts = analysis.nodes[root];
    if (node.name != "article" || facts.paragraphCount > 1 || !facts.linkTextBytes ||
            facts.has(SemanticNodeFlag.articleBody) || itemScope(node) ||
            facts.has(SemanticNodeFlag.hidden) || facts.has(SemanticNodeFlag.chrome)) return null;
    string destination;
    for (size_t i = root + 1; i < facts.subtreeEnd; ++i) {
        const ref f = analysis.nodes[i];
        if (f.has(SemanticNodeFlag.hidden) || f.has(SemanticNodeFlag.chrome)) { i = f.subtreeEnd - 1; continue; }
        if (f.has(SemanticNodeFlag.article) || f.has(SemanticNodeFlag.articleBody) ||
                f.has(SemanticNodeFlag.discussion) || f.has(SemanticNodeFlag.reply)) return null;
        auto tag = tree.nodes[i].name;
        if ((tag != "h1" && tag != "h2" && tag != "h3") || f.visibleTextBytes < 4 ||
                f.linkTextBytes < 0.8 * f.visibleTextBytes) continue;
        size_t anchor = size_t.max;
        for (size_t p = tree.nodes[i].parentIndex; p != size_t.max && p != root; p = tree.nodes[p].parentIndex)
            if (tree.nodes[p].name == "a") { anchor = p; break; }
        if (anchor == size_t.max)
            foreach (child; i + 1 .. cast(size_t)f.subtreeEnd)
                if (tree.nodes[child].name == "a" && attribute(tree.nodes[child], "href").length) {
                    if (anchor != size_t.max) return null;
                    anchor = child;
                }
        if (anchor == size_t.max) continue;
        auto href = attribute(tree.nodes[anchor], "href");
        if (!href.length || href.length > 512 || href[0] == '#' || tokenSpace(href[0])) continue;
        bool invalidScheme;
        foreach (ch; href) {
            if (ch == '/' || ch == '?' || ch == '#') break;
            if (ch == ':') {
                invalidScheme = !(href.length >= 7 &&
                    (tokenEqual(href[0 .. 7], "http://") ||
                        (href.length >= 8 && tokenEqual(href[0 .. 8], "https://"))));
                break;
            }
        }
        if (invalidScheme) continue;
        if (destination.length && destination != href) return null;
        destination = href;
    }
    return destination;
}

/// Only three or more distinct linked sibling cards corroborate a card
/// collection. Do not allocate semantic article plans for those items;
/// the ordinary compatibility path can still retain the whole listing.
private bool[] repeatedArticleCardMask(const ref HtmlTree tree, const ref SemanticAnalysis analysis) pure {
    struct Candidate { size_t root; size_t parent; string href; }
    struct Group { string[3] links; ubyte distinct; }
    Candidate[] candidates;
    Group[size_t] groups;
    foreach (i, ref const node; tree.nodes) {
        if (node.parentIndex == size_t.max || node.name != "article") continue;
        auto href = linkedArticleCardDestination(tree, analysis, i);
        if (!href.length) continue;
        candidates ~= Candidate(i, node.parentIndex, href);
        auto group = node.parentIndex in groups;
        if (group is null) {
            Group first;
            first.links[0] = href; first.distinct = 1;
            groups[node.parentIndex] = first;
        } else if (group.distinct < 3) {
            bool already;
            foreach (prior; group.links[0 .. group.distinct]) already |= prior == href;
            if (!already) group.links[group.distinct++] = href;
        }
    }
    bool[] mask;
    foreach (candidate; candidates) {
        auto group = candidate.parent in groups;
        if (group is null || group.distinct != 3) continue;
        if (!mask.length) mask = new bool[tree.nodes.length];
        mask[candidate.root] = true;
    }
    return mask;
}

/// Explicit non-article landmarks can be classified conservatively when
/// there is no editorial/discussion owner and the complete retained region
/// corroborates a documentation or a repeated navigable listing structure.
private SemanticRegionKind explicitLandmarkKind(const ref HtmlTree tree,
        const ref SemanticAnalysis analysis, size_t root) pure {
    if (!analysis.valid || root >= tree.nodes.length) return SemanticRegionKind.other;
    size_t headlines, subheads, paragraphs, codeBlocks;
    uint listingGroup = semanticNoNode;
    size_t listingGroups;
    for (size_t i = root + 1; i < analysis.nodes[root].subtreeEnd; ++i) {
        const ref node = tree.nodes[i];
        const ref f = analysis.nodes[i];
        if (f.has(SemanticNodeFlag.hidden) || f.has(SemanticNodeFlag.chrome)) {
            i = f.subtreeEnd - 1;
            continue;
        }
        if (f.has(SemanticNodeFlag.article) || f.has(SemanticNodeFlag.articleBody) ||
                f.has(SemanticNodeFlag.discussion) || f.has(SemanticNodeFlag.reply))
            return SemanticRegionKind.other;
        if (node.name == "h1" && f.visibleTextBytes >= 8 && f.linkTextBytes == 0) ++headlines;
        if ((node.name == "h2" || node.name == "h3") && f.visibleTextBytes >= 8 && f.linkTextBytes == 0) ++subheads;
        if (node.name == "p" && f.visibleTextBytes >= 40 && f.linkTextBytes <= 0.25 * f.visibleTextBytes) ++paragraphs;
        if (node.name == "pre" && f.visibleTextBytes >= 8 && f.linkTextBytes == 0) {
            for (size_t child = i + 1; child < f.subtreeEnd; child = analysis.nodes[child].subtreeEnd)
                if (tree.nodes[child].name == "code" && analysis.nodes[child].visibleTextBytes >= 8) {
                    ++codeBlocks; break;
                }
        }
        if (node.name != "div" && node.name != "ul" && node.name != "ol" && node.name != "section") continue;
        // Each direct element child must be one navigable card, not a
        // paragraph embedded in an ordinary editorial article.
        string[] destinations;
        bool cards = true;
        for (size_t child = i + 1; child < analysis.nodes[i].subtreeEnd;
                child = analysis.nodes[child].subtreeEnd) {
            const ref c = tree.nodes[child];
            const ref cf = analysis.nodes[child];
            if (c.kind != HtmlNodeKind.element || cf.has(SemanticNodeFlag.hidden)) continue;
            if (c.name != "a" || cf.visibleTextBytes < 16 || cf.visibleTextBytes > 512 ||
                    destinations.length == maxSemanticRegions) { cards = false; break; }
            auto href = attribute(c, "href");
            bool forbiddenScheme;
            foreach (ch; href) {
                if (ch == '/' || ch == '?' || ch == '#') break;
                if (ch == ':') {
                    forbiddenScheme = !(href.length >= 7 &&
                        (tokenEqual(href[0 .. 7], "http://") ||
                            (href.length >= 8 && tokenEqual(href[0 .. 8], "https://"))));
                    break;
                }
            }
            if (!href.length || href.length > 512 || href[0] == '#' || forbiddenScheme) { cards = false; break; }
            bool title, description;
            for (size_t part = child + 1; part < cf.subtreeEnd; part = analysis.nodes[part].subtreeEnd) {
                const ref partNode = tree.nodes[part];
                auto visible = analysis.nodes[part].visibleTextBytes;
                if ((partNode.name == "h2" || partNode.name == "h3") && visible >= 4) title = true;
                if (partNode.name == "p" && visible >= 8) description = true;
            }
            if (!title || !description) { cards = false; break; }
            foreach (prior; destinations) if (prior == href) cards = false;
            if (!cards) break;
            destinations ~= href;
        }
        if (cards && destinations.length >= 3) { listingGroup = cast(uint)i; ++listingGroups; }
    }
    if (headlines != 1) return SemanticRegionKind.other;
    if (subheads >= 2 && paragraphs >= 2 && codeBlocks != 0 && !listingGroups)
        return SemanticRegionKind.documentation;
    if (listingGroups == 1 && listingGroup != semanticNoNode && paragraphs == 0 && codeBlocks == 0)
        return SemanticRegionKind.listing;
    return SemanticRegionKind.other;
}

private bool explicitLandmarkRegion(const ref HtmlTree tree, const ref SemanticAnalysis analysis,
        ref SemanticRegion region) pure {
    size_t root = size_t.max;
    foreach (i, ref const node; tree.nodes) {
        const ref f = analysis.nodes[i];
        if (f.has(SemanticNodeFlag.hidden) || f.has(SemanticNodeFlag.chrome)) continue;
        if (!f.has(SemanticNodeFlag.main)) continue;
        if (root != size_t.max) return false;
        root = i;
    }
    if (root == size_t.max) return false;
    auto kind = explicitLandmarkKind(tree, analysis, root);
    if (kind == SemanticRegionKind.other) return false;
    auto retained = selectedContentTreeWithSourceNodes(tree, root);
    if (!retained.tree.nodes.length) return false;
    auto remap = new size_t[retained.tree.nodes.length];
    remap[] = size_t.max;
    region.kind = kind;
    region.sourceRoot = root;
    foreach (i, origin; retained.sourceNodes) {
        const ref facts = analysis.nodes[origin];
        if (facts.has(SemanticNodeFlag.hidden)) continue;
        if (facts.nearestArticle != semanticNoNode || facts.nearestDiscussion != semanticNoNode ||
                facts.nearestReply != semanticNoNode) return false;
        auto node = retained.tree.nodes[i];
        if (node.parentIndex != size_t.max) {
            if (remap[node.parentIndex] == size_t.max) continue;
            node.parentIndex = remap[node.parentIndex];
        }
        remap[i] = region.tree.nodes.length;
        region.tree.nodes ~= node;
        region.sourceNodes ~= origin;
        region.tree.observedBytes += nodeObservation(node);
    }
    auto retainedFacts = analyzeSemanticHtml(region.tree);
    return retainedFacts.valid && explicitLandmarkKind(region.tree, retainedFacts, 0) == kind;
}

private size_t nodeObservation(const ref HtmlNode node) pure {
    size_t bytes = HtmlNode.sizeof + node.name.length + node.text.length;
    foreach (ref const a; node.attributes) bytes += HtmlAttribute.sizeof + a.name.length + a.value.length;
    return bytes;
}

private SemanticExtraction failed(bool limit, bool discussionEvidence) pure {
    SemanticExtraction result;
    result.abstained = true;
    result.limitExceeded = limit;
    result.discussionEvidence = discussionEvidence;
    return result;
}

/// Read visible source text within one reply only. No metadata attribute
/// extraction from foreign or hidden nodes, and no guessing from names.
private string replyField(const ref HtmlTree tree, const ref SemanticAnalysis analysis,
        const uint[] owner, const uint[] replyAt, uint region, uint reply, size_t root,
        bool timestamp) pure {
    if (analysis.nodes[root].visibleTextBytes > maxSemanticReplyFieldBytes) return null;
    char[] bytes;
    bool pending;
    foreach (i; root + 1 .. cast(size_t) analysis.nodes[root].subtreeEnd) {
        if (owner[i] != region || replyAt[i] != reply || tree.nodes[i].kind != HtmlNodeKind.text)
            continue;
        size_t at;
        auto value = tree.nodes[i].text;
        while (at < value.length) {
            auto c = decode!(UseReplacementDchar.yes)(value, at);
            if (isWhite(c)) { pending = bytes.length != 0; continue; }
            if (isControl(c)) continue;
            char[4] encoded;
            auto len = encode(encoded, c);
            if (bytes.length + len + (pending ? 1 : 0) > maxSemanticReplyFieldBytes) return null;
            if (pending) bytes ~= ' ';
            pending = false;
            bytes ~= encoded[0 .. len];
        }
    }
    if (!bytes.length) return null;
    // A visible <time> can supply its original explicit datetime value.
    // Do not parse relative times, infer timezone or invent a timestamp.
    if (timestamp && tree.nodes[root].name == "time") {
        auto explicitValue = attribute(tree.nodes[root], "datetime");
        if (explicitValue.length && explicitValue.length <= maxSemanticReplyFieldBytes)
            return explicitValue;
    }
    return bytes.idup;
}

private bool plainBlockTag(string name) pure nothrow @nogc {
    return name == "p" || name == "div" || name == "section" || name == "article" ||
        name == "li" || name == "blockquote" || name == "pre" || name == "td" ||
        name == "th" || name == "figcaption" || name == "dt" || name == "dd" ||
        (name.length == 2 && name[0] == 'h' && name[1] >= '1' && name[1] <= '6');
}

private struct ReplyBodyWriter {
    char[] bytes;
    bool pending;
    size_t priorBlock = size_t.max;

    bool append(string value, size_t block, ref size_t aggregate) pure {
        if (block != priorBlock && bytes.length) pending = true;
        priorBlock = block;
        size_t at;
        while (at < value.length) {
            auto c = decode!(UseReplacementDchar.yes)(value, at);
            if (isWhite(c)) { pending = bytes.length != 0; continue; }
            if (isControl(c)) continue;
            char[4] encoded;
            auto len = encode(encoded, c);
            auto extra = len + (pending ? 1 : 0);
            if (extra > maxSemanticReplyBodyBytes - bytes.length ||
                    extra > maxSemanticReplyAggregateBytes - aggregate) return false;
            if (pending) bytes ~= ' ';
            pending = false;
            bytes ~= encoded[0 .. len];
            aggregate += extra;
        }
        return true;
    }
}

private struct RegionPlan {
    SemanticRegionKind kind;
    size_t root;
    size_t count;
    size_t observed;
}

SemanticExtraction extractSemanticBlocks(const ref HtmlTree tree) pure {
    auto analysis = analyzeSemanticHtml(tree);
    return extractSemanticBlocks(tree, analysis);
}

SemanticExtraction extractSemanticBlocks(const ref HtmlTree tree,
        const ref SemanticAnalysis analysis) pure {
    return extractOwnedBlocks(tree, analysis, false);
}

/// Recover discussion without ranking or allocating experimental editorial
/// regions. The caller owns selecting the primary document.
SemanticExtraction extractDiscussionBlocks(const ref HtmlTree tree,
        const ref SemanticAnalysis analysis) pure {
    return extractOwnedBlocks(tree, analysis, true);
}

/// Some nested comment lists place the parent reply body and its reply
/// list in *siblings* under one list item. This source-supplied nesting
/// represents the same parent relation as a reply inside its parent's
/// body, but inheritance alone cannot observe it. Require a marked list,
/// a list-item wrapper and exactly one preceding directly owned reply.
private size_t nestedSiblingReplyParent(const ref HtmlTree tree,
        const ref SemanticAnalysis analysis, const bool[] markers,
        const uint[] owner, const uint[] replyAt, const uint[] replyThread,
        uint region, size_t root, size_t reply) pure {
    for (size_t p = tree.nodes[reply].parentIndex;
            p != size_t.max && p != root && owner[p] == region;
            p = tree.nodes[p].parentIndex) {
        if (!markers[p] || (tree.nodes[p].name != "ul" && tree.nodes[p].name != "ol")) continue;
        auto wrapper = tree.nodes[p].parentIndex;
        if (wrapper == size_t.max || owner[wrapper] != region || tree.nodes[wrapper].name != "li") continue;
        size_t parent = size_t.max;
        size_t children;
        for (size_t i = wrapper+1; i < analysis.nodes[wrapper].subtreeEnd;
                i = analysis.nodes[i].subtreeEnd) {
            if (++children > 64) return size_t.max;
            if (i == p || owner[i] != region || replyThread[i] != root) continue;
            // Source order matters: a later sibling cannot parent an
            // earlier reply, and multiple possible siblings are ambiguous.
            if (i >= p || parent != size_t.max || replyAt[i] == noOwner) return size_t.max;
            parent = replyAt[i];
        }
        if (parent != size_t.max) return parent;
    }
    return size_t.max;
}

private SemanticExtraction extractOwnedBlocks(const ref HtmlTree tree,
        const ref SemanticAnalysis analysis, bool discussionOnly) pure {
    const n = tree.nodes.length;
    if (!analysis.valid || !n || n > maxNodes || analysis.nodes.length != n) return failed(n > maxNodes, false);
    // Validate supplied shared-analysis indexes before using them. The
    // native parser supplies strict pre-order; an external caller must not
    // turn mismatched facts into out-of-bounds reads.
    foreach (i, ref const node; tree.nodes) {
        if ((node.parentIndex != size_t.max && node.parentIndex >= i) ||
                analysis.nodes[i].subtreeEnd <= i || analysis.nodes[i].subtreeEnd > n ||
                (node.parentIndex != size_t.max &&
                    analysis.nodes[i].subtreeEnd > analysis.nodes[node.parentIndex].subtreeEnd))
            return failed(false, true);
    }
    bool discussionEvidence;
    size_t visibleArticleWrappers;
    bool[] blocked;
    uint[] replyThread, replyCounts, strongReplyCounts, replyBodyRoots;
    auto markers = new bool[n];
    auto forumRoots = new bool[n];
    auto questionForums = new bool[n];
    auto conventionalForums = new bool[n];
    auto moderationForums = new bool[n];
    // Context boundaries precede reply metadata inference. Source order
    // makes enclosing marker lookups deterministic and bounded by DOM depth.
    foreach (i, ref const node; tree.nodes) {
        if (node.kind != HtmlNodeKind.element || analysis.nodes[i].has(SemanticNodeFlag.hidden)) continue;
        const ref fact = analysis.nodes[i];
        visibleArticleWrappers += node.name == "article" && fact.visibleTextBytes != 0;
        questionForums[i] = discussionOnly && sourceQuestionForum(tree, analysis, i);
        conventionalForums[i] = discussionOnly && conventionalForumCollection(tree, analysis, i);
        moderationForums[i] = discussionOnly && moderationForumCollection(tree, analysis, i);
        forumRoots[i] = questionForums[i] || conventionalForums[i] || moderationForums[i];
        markers[i] = discussionMarker(node, analysis, i) ||
            (fact.has(SemanticNodeFlag.reply) && inlineTypedCommentRoot(tree, analysis, markers, i)) ||
            labelledReplyCollection(tree, analysis, i) || questionForums[i] || conventionalForums[i] || moderationForums[i];
        if (fact.visibleTextBytes) {
            discussionEvidence |= markers[i] || fact.has(SemanticNodeFlag.reply) ||
                (discussionOnly && explicitForumPost(node) && attribute(node, "id").length != 0);
        }
        if (!linkedForumFeed(tree, analysis, i)) continue;
        size_t root = i;
        auto p = node.parentIndex;
        if (p != size_t.max && tree.nodes[p].name == "main") {
            bool isolated = true;
            for (size_t child = p + 1; child < analysis.nodes[p].subtreeEnd;
                    child = analysis.nodes[child].subtreeEnd) {
                const ref sibling = tree.nodes[child];
                if (child == i || sibling.kind != HtmlNodeKind.element ||
                        analysis.nodes[child].has(SemanticNodeFlag.hidden)) continue;
                if (sibling.name != "h1" && sibling.name != "form" && sibling.name != "nav" && sibling.name != "aside") isolated = false;
            }
            if (isolated) root = p;
        }
        markers[root] = true;
        forumRoots[root] = true;
        if (analysis.nodes[root].visibleTextBytes) discussionEvidence = true;
    }
    SemanticExtraction landmarkOrUnknown() pure {
        SemanticRegion landmark;
        if (!explicitLandmarkRegion(tree, analysis, landmark)) return failed(false, false);
        size_t blocks;
        if (!deriveBlocks(tree, analysis, landmark, blocks)) return failed(true, false);
        SemanticExtraction result;
        result.regions ~= landmark;
        return result;
    }
    if (discussionOnly && !discussionEvidence) return failed(false, false);
    bool[] shortCards;
    if (!discussionOnly && !discussionEvidence && visibleArticleWrappers >= 3)
        shortCards = repeatedArticleCardMask(tree, analysis);
    blocked = new bool[n];
    replyThread = new uint[n];
    replyThread[] = noOwner;
    replyBodyRoots = new uint[n];
    replyBodyRoots[] = semanticNoNode;
    replyCounts = new uint[n];
    strongReplyCounts = new uint[n];
    auto replyCandidates = new bool[n];
    auto replyLeads = new uint[n];
    replyLeads[] = semanticNoNode;
    auto conventionalTimes = new uint[n];
    conventionalTimes[] = semanticNoNode;
    auto explicitConventionalOwners = new bool[n];
    foreach (i, ref const node; tree.nodes) {
        ref const fact = analysis.nodes[i];
        blocked[i] = (node.parentIndex != size_t.max && blocked[node.parentIndex]) ||
            fact.has(SemanticNodeFlag.hidden) || fact.has(SemanticNodeFlag.chrome);
        if (blocked[i] || node.kind != HtmlNodeKind.element || !fact.visibleTextBytes) continue;
        bool explicitRoot = explicitReplyRoot(node, analysis, i);
        if (discussionOnly && node.parentIndex != size_t.max && conventionalForums[node.parentIndex]) {
            auto posting = conventionalPostingOwner(tree, analysis, i);
            if (posting.body != semanticNoNode) {
                replyCandidates[i] = true;
                replyBodyRoots[i] = posting.body;
                replyLeads[i] = posting.author;
                conventionalTimes[i] = posting.time;
                explicitConventionalOwners[i] = true;
                continue;
            }
        }
        if (discussionOnly && node.parentIndex != size_t.max &&
                tree.nodes[node.parentIndex].parentIndex != size_t.max &&
                moderationForums[tree.nodes[node.parentIndex].parentIndex]) {
            auto posting = moderationPostingOwner(tree, analysis, i);
            if (posting.body != semanticNoNode) {
                replyCandidates[i] = true;
                replyBodyRoots[i] = posting.body;
                replyLeads[i] = posting.author;
                conventionalTimes[i] = posting.time;
                explicitConventionalOwners[i] = true;
                continue;
            }
        }
        // A visible directly owned starter inside a standalone typed
        // forum has an independent text and author/time boundary even
        // when it lacks Comment markup; never infer from the thread alone.
        if (discussionOnly && node.parentIndex != size_t.max &&
                ((!itemScope(node) && schemaOnlyType(tree.nodes[node.parentIndex], "DiscussionForumPosting")) ||
                 (questionForums[node.parentIndex] && (!itemScope(node) ||
                    (schemaOnlyType(node, "Answer") &&
                     (hasToken(attribute(node, "itemprop"), "suggestedAnswer") ||
                      hasToken(attribute(node, "itemprop"), "acceptedAnswer"))))))) {
            auto posting = sourcePostingOwner(tree, analysis, i);
            if (posting.body != semanticNoNode) {
                replyCandidates[i] = true;
                replyBodyRoots[i] = posting.body;
                replyLeads[i] = posting.author;
                continue;
            }
        }
        bool shortReply = fact.visibleTextBytes < 24;
        bool linkHeavy = fact.linkTextBytes > 0.5 * fact.visibleTextBytes;
        if ((shortReply || linkHeavy) && (!discussionOnly || !explicitRoot)) continue;
        if (typedReply(node)) {
            auto evidence = explicitReplyEvidence(tree, analysis, i, discussionOnly);
            if ((shortReply || linkHeavy) && !evidence.hasExplicitBody &&
                    (linkHeavy || !fact.paragraphCount)) continue;
            replyBodyRoots[i] = evidence.body;
            replyCandidates[i] = true;
            continue;
        }
        if (itemScope(node) || (node.name != "article" && node.name != "div" && node.name != "li")) continue;
        if (!fact.has(SemanticNodeFlag.reply) && !attribute(node, "id").length) continue;
        if (explicitRoot) {
            auto evidence = explicitReplyEvidence(tree, analysis, i, discussionOnly);
            if (evidence.hasExplicitBody && evidence.author != semanticNoNode) {
                replyBodyRoots[i] = evidence.body;
                replyLeads[i] = evidence.author;
            }
        }
        // A short or link-heavy conventional root is trusted only with
        // independently supplied low-link body and author fields. The
        // author's profile/time/permalink UI can dominate a short reply;
        // the owned body itself must still be substantive, not a link card.
        if ((shortReply || linkHeavy) && replyLeads[i] == semanticNoNode) continue;
        if (replyLeads[i] == semanticNoNode) replyLeads[i] = directReplyLead(tree, analysis, i);
        if (replyLeads[i] == semanticNoNode && !fact.has(SemanticNodeFlag.reply)) continue;
        // A conventional wrapper nested inside an already marked reply
        // is presentation unless it has distinct visible author/prose or
        // an explicit intervening collection.
        bool nested, collection;
        for (size_t p = node.parentIndex; p != size_t.max; p = tree.nodes[p].parentIndex) {
            if (markers[p] || ((tree.nodes[p].name == "ul" || tree.nodes[p].name == "ol") &&
                    node.name == "li" && replyLeads[i] != semanticNoNode &&
                    explicitReplyAuthor(tree, analysis, replyLeads[i], i))) collection = true;
            if (replyCandidates[p]) { nested = !collection; break; }
            if ((analysis.nodes[p].has(SemanticNodeFlag.article) ||
                    analysis.nodes[p].has(SemanticNodeFlag.articleBody)) && !collection) break;
        }
        if (nested && (replyLeads[i] == semanticNoNode || !explicitRoot)) continue;
        replyCandidates[i] = true;
    }
    if (discussionOnly) {
        // Some forums supply author/body and stable post IDs but no
        // collection marker. Corroborate a repeated direct sibling
        // collection only when every visible substantive child is a
        // structurally identified post (not arbitrary article cards).
        auto repeated = new uint[n];
        foreach (i, ref const node; tree.nodes) {
            auto parent = node.parentIndex;
            if (parent == size_t.max || !replyCandidates[i] ||
                    (node.name != "article" && node.name != "li") ||
                    !attribute(node, "id").length ||
                    !(typedReply(node) || explicitForumPost(node))) continue;
            ++repeated[parent];
        }
        foreach (root, countAtRoot; repeated) {
            if (countAtRoot < 2 || markers[root]) continue;
            bool insideMarker, editorialAncestor;
            for (size_t p = tree.nodes[root].parentIndex; p != size_t.max; p = tree.nodes[p].parentIndex) {
                if (markers[p]) { insideMarker = true; break; }
                if (analysis.nodes[p].has(SemanticNodeFlag.article) ||
                        analysis.nodes[p].has(SemanticNodeFlag.articleBody)) editorialAncestor = true;
            }
            if (insideMarker || editorialAncestor) continue;
            string[] ids;
            bool qualified = true;
            for (size_t i = root+1; i < analysis.nodes[root].subtreeEnd;
                    i = analysis.nodes[i].subtreeEnd) {
                const ref node = tree.nodes[i];
                const ref fact = analysis.nodes[i];
                if (fact.has(SemanticNodeFlag.hidden) || !fact.visibleTextBytes) continue;
                if (node.kind == HtmlNodeKind.text || !replyCandidates[i] ||
                        (node.name != "article" && node.name != "li") ||
                        !(typedReply(node) || explicitForumPost(node))) { qualified = false; break; }
                auto id = attribute(node, "id");
                if (!id.length || id.length > maxSemanticReplyFieldBytes || ids.length >= maxSemanticReplies) {
                    qualified = false; break;
                }
                foreach (prior; ids) if (prior == id) { qualified = false; break; }
                if (!qualified) break;
                ids ~= id;
            }
            if (qualified && ids.length >= 2) {
                markers[root] = true;
                forumRoots[root] = true;
                discussionEvidence = true;
            }
        }
    }
    foreach (i, ref const node; tree.nodes) {
        if (!replyCandidates[i]) continue;
        auto thread = threadForReply(tree, analysis, markers, replyCandidates, questionForums, conventionalForums, moderationForums, i);
        if (thread == noOwner) continue;
        replyThread[i] = thread;
        ++replyCounts[thread];
        if (typedReply(node) || replyLeads[i] != semanticNoNode) ++strongReplyCounts[thread];
    }

    auto owner = new uint[n];
    owner[] = noOwner;
    blocked[] = false;
    RegionPlan[maxSemanticRegions] plans;
    size_t count;
    size_t totalReplies;
    // Source order assigns every retained node exactly once. Distinct
    // ownership boundaries never inherit the enclosing region's content.
    foreach (i, ref const node; tree.nodes) {
        ref const f = analysis.nodes[i];
        auto inherited = node.parentIndex == size_t.max ? noOwner : owner[node.parentIndex];
        bool enclosingBlocked = node.parentIndex != size_t.max && blocked[node.parentIndex];
        bool articleOwner = inherited != noOwner && plans[inherited].kind == SemanticRegionKind.article;
        bool discOwner = inherited != noOwner && discussionKind(plans[inherited].kind);
        size_t attributionReply = size_t.max;
        if (discOwner && node.name == "footer")
            for (size_t p = node.parentIndex; p != size_t.max && owner[p] == inherited;
                    p = tree.nodes[p].parentIndex)
                if (replyThread[p] == plans[inherited].root) { attributionReply = p; break; }
        if (enclosingBlocked || (shortCards.length && shortCards[i]) || f.has(SemanticNodeFlag.hidden) ||
                (f.has(SemanticNodeFlag.chrome) &&
                    !(articleOwner && attributionFooter(tree, analysis, i)) &&
                    !(attributionReply != size_t.max && attributionFooter(tree, analysis, i, attributionReply)))) {
            blocked[i] = true;
            continue;
        }
        auto selected = inherited;
        if (node.kind == HtmlNodeKind.element) {
            bool isDiscussion = markers[i];
            bool isReply = f.has(SemanticNodeFlag.reply) || replyThread[i] != noOwner;
            if (isDiscussion && !discOwner) {
                bool standalone = typedDiscussion(node) || classOrId(node, "forum-thread") || forumRoots[i];
                bool qualified = (strongReplyCounts[i] != 0 || replyCounts[i] >= 2) ||
                    (typedDiscussion(node) && f.visibleTextBytes >= 80);
                if (!qualified) { blocked[i] = true; continue; }
                if (count == maxSemanticRegions) return failed(true, discussionEvidence);
                selected = cast(uint)count++;
                plans[selected].root = i;
                bool enclosingEditorial = articleOwner;
                if (discussionOnly && standalone)
                    for (size_t p = node.parentIndex; p != size_t.max; p = tree.nodes[p].parentIndex)
                        if (analysis.nodes[p].has(SemanticNodeFlag.article) ||
                                analysis.nodes[p].has(SemanticNodeFlag.articleBody)) {
                            enclosingEditorial = true;
                            break;
                        }
                plans[selected].kind = standalone && !enclosingEditorial ?
                    SemanticRegionKind.forum : SemanticRegionKind.discussion;
            } else if (discOwner && node.parentIndex == plans[inherited].root &&
                    (node.name == "form" || (forumRoots[plans[inherited].root] && node.name == "aside"))) {
                blocked[i] = true;
                continue;
            } else if (discOwner && typedReply(node) && replyThread[i] != plans[inherited].root) {
                // An explicitly typed reply in a foreign scope cannot
                // lend its text to the enclosing reply or discussion.
                blocked[i] = true;
                continue;
            } else if (discOwner && (f.has(SemanticNodeFlag.article) || f.has(SemanticNodeFlag.articleBody)) &&
                    replyThread[i] != plans[inherited].root && itemScope(node)) {
                // Independent editorial scopes cannot borrow discussion ownership.
                blocked[i] = true;
                continue;
            } else if (isReply && !discOwner) {
                // Explicit reply evidence never belongs in editorial
                // fingerprints, even when its thread cannot be proven.
                blocked[i] = true;
                continue;
            } else if (!discussionOnly && !discOwner && (f.has(SemanticNodeFlag.article) ||
                    f.has(SemanticNodeFlag.articleBody))) {
                // articleBody owns prose within its existing editorial
                // document; a distinct Article scope is a separate source.
                if (!(articleOwner && f.has(SemanticNodeFlag.articleBody))) {
                    if (f.visibleTextBytes < 80 || f.linkTextBytes > 0.5 * f.visibleTextBytes) {
                        blocked[i] = true;
                        continue;
                    }
                    if (count == maxSemanticRegions) return failed(true, discussionEvidence);
                    selected = cast(uint)count++;
                    plans[selected].kind = SemanticRegionKind.article;
                    plans[selected].root = i;
                }
            }
        }
        if (selected == noOwner) continue;
        owner[i] = selected;
        ++plans[selected].count;
        plans[selected].observed += nodeObservation(node);
    }
    if (!count && !discussionEvidence) return landmarkOrUnknown();
    if (discussionOnly && !count) return failed(false, discussionEvidence);

    SemanticRegion[] regions = new SemanticRegion[count];
    size_t[maxSemanticRegions] offsets;
    auto remap = new uint[n];
    auto replyAt = new uint[n];
    replyAt[] = noOwner;
    foreach (r; 0 .. count) {
        regions[r].kind = plans[r].kind;
        regions[r].sourceRoot = plans[r].root;
        regions[r].tree.nodes = new HtmlNode[plans[r].count];
        regions[r].tree.observedBytes = plans[r].observed;
        regions[r].sourceNodes = new size_t[plans[r].count];
    }

    foreach (i, ref const node; tree.nodes) {
        auto r = owner[i];
        if (r == noOwner) continue;
        auto at = offsets[r]++;
        auto parent = node.parentIndex;
        size_t retainedParent = parent != size_t.max && owner[parent] == r ?
            cast(size_t)remap[parent] : size_t.max;
        remap[i] = cast(uint)at;
        regions[r].tree.nodes[at] = HtmlNode(node.kind, retainedParent, node.name,
            node.text, node.attributes.dup);
        regions[r].sourceNodes[at] = i;

        if (discussionKind(regions[r].kind)) {
            auto inheritedReply = parent != size_t.max && owner[parent] == r ? replyAt[parent] : noOwner;
            replyAt[i] = inheritedReply;
            if (replyThread[i] == plans[r].root) {
                if (totalReplies == maxSemanticReplies) return failed(true, discussionEvidence);
                ++totalReplies;
                replyAt[i] = cast(uint)regions[r].replies.length;
                size_t parentReply = inheritedReply == noOwner ? size_t.max : cast(size_t)inheritedReply;
                if (discussionOnly && parentReply == size_t.max)
                    parentReply = nestedSiblingReplyParent(tree, analysis, markers,
                        owner, replyAt, replyThread, r, plans[r].root, i);
                auto explicitParent = attribute(node, "data-parent-id");
                bool parentSupplied;
                foreach (ref const a; node.attributes)
                    if (a.name == "data-parent-id") parentSupplied = true;
                bool selfParent = explicitParent.length && explicitParent == attribute(node, "id");
                if (explicitParent.length && explicitParent.length <= 512 && !selfParent) {
                    size_t matched = size_t.max;
                    bool ambiguous;
                    foreach (ordinal, ref const prior; regions[r].replies) {
                        if (attribute(tree.nodes[prior.sourceRoot], "id") != explicitParent) continue;
                        if (matched != size_t.max) ambiguous = true;
                        matched = ordinal;
                    }
                    if (!ambiguous && matched != size_t.max &&
                            (parentReply == size_t.max || parentReply == matched)) parentReply = matched;
                    else if (discussionOnly && parentSupplied)
                        parentReply = size_t.max; // unresolved or conflicting explicit topology
                } else if (discussionOnly && parentSupplied)
                    parentReply = size_t.max; // malformed or self-referential explicit topology
                auto newReply = SemanticReply(i, parentReply);
                if (replyBodyRoots[i] != semanticNoNode) newReply.bodySource = replyBodyRoots[i];
                regions[r].replies ~= newReply;
            }
        }
    }

    // Visible supplied byline/time evidence belongs to one reply. Conflicts
    // abstain independently, never borrow a nested reply's metadata.
    auto authorConflict = new bool[][](count);
    auto authorPrioritySeen = new ubyte[][](count);
    auto timeConflict = new bool[][](count);
    foreach (r; 0 .. count) {
        authorConflict[r] = new bool[regions[r].replies.length];
        authorPrioritySeen[r] = new ubyte[regions[r].replies.length];
        foreach (i, ref reply; regions[r].replies)
            if (reply.bodySource != size_t.max &&
                    (owner[reply.bodySource] != r || replyAt[reply.bodySource] != i)) reply.bodySource = size_t.max;
        timeConflict[r] = new bool[regions[r].replies.length];
    }
    foreach (i, ref const node; tree.nodes) {
        auto r = owner[i];
        auto reply = replyAt[i];
        if (r == noOwner || reply == noOwner || node.kind != HtmlNodeKind.element) continue;
        const ref activeReply = regions[r].replies[reply];
        auto conventionalTime = conventionalTimes[activeReply.sourceRoot];
        bool explicitConventionalOwner = explicitConventionalOwners[activeReply.sourceRoot];
        bool timestamp = analysis.nodes[i].has(SemanticNodeFlag.timestamp) &&
            !modificationTimeContext(tree, i, activeReply.sourceRoot) &&
            (!explicitConventionalOwner || i == conventionalTime);
        auto postingHeader = discussionOnly && timestamp
            ? postingTimeContainer(tree, analysis, i, activeReply.sourceRoot) : size_t.max;
        if (activeReply.bodySource != size_t.max && i >= activeReply.bodySource &&
                i < analysis.nodes[activeReply.bodySource].subtreeEnd) {
            // A compound-named presentation wrapper may be provisional
            // body evidence, yet the independently named posting header
            // and separate direct body child prove this time's ownership.
            // Never override a typed or exact conventional body field.
            const ref tentative = tree.nodes[activeReply.bodySource];
            if (postingHeader == size_t.max || tree.nodes[postingHeader].parentIndex != activeReply.bodySource ||
                    hasToken(attribute(tentative, "itemprop"), "text") ||
                    !classRoleSuffix(tentative, "message-content") || classSuffix(tentative, "message-content"))
                continue;
        }
        auto authorPriority = !explicitConventionalOwner
            ? replyAuthorPriority(tree, analysis, i, activeReply.sourceRoot)
            : cast(ubyte)(i == replyLeads[activeReply.sourceRoot] ? 4 : 0);
        bool author = authorPriority != 0;
        if (!author && !timestamp) continue;
        // Inline dates and attributions inside substantive prose are
        // evidence about the reply's subject, not the reply's identity.
        bool insideProse, foreignScope, insideUnresolvedBody;
        size_t metadataReplyRoot = regions[r].replies[reply].sourceRoot;
        for (size_t p = node.parentIndex; p != size_t.max && replyAt[p] == reply;
                p = tree.nodes[p].parentIndex) {
            if (p != metadataReplyRoot && itemScope(tree.nodes[p])) foreignScope = true;
            if (p != metadataReplyRoot && activeReply.bodySource == size_t.max &&
                    (postingHeader == size_t.max || p > postingHeader) &&
                    (explicitReplyBodyMarker(tree.nodes[p], typedReply(tree.nodes[metadataReplyRoot])) ||
                        pairedReplyField(tree, analysis, p, metadataReplyRoot, "content", "username")))
                insideUnresolvedBody = true;
            const ref a = analysis.nodes[p];
            if (a.has(SemanticNodeFlag.paragraph) || a.has(SemanticNodeFlag.quote) ||
                    a.has(SemanticNodeFlag.code) || a.has(SemanticNodeFlag.list) ||
                    a.has(SemanticNodeFlag.table)) {
                bool explicitAttribution = replyAuthorPriority(tree, analysis, p, metadataReplyRoot) ||
                    classSuffix(tree.nodes[p], "comment-meta") || classSuffix(tree.nodes[p], "comment-metadata") ||
                    classSuffix(tree.nodes[p], "reply-meta");
                // Forum templates often place the literal posting time
                // in a named attribution list. Require source-provided
                // time semantics and a verified post owner, not a generic
                // list of events or dates inside authored content.
                explicitAttribution |= postingHeader != size_t.max &&
                    p >= postingHeader && p < analysis.nodes[postingHeader].subtreeEnd;
                if (!explicitAttribution) { insideProse = true; break; }
            }
        }
        if (insideProse || foreignScope || insideUnresolvedBody) continue;
        foreach (isTime; [false, true]) {
            if (isTime ? !timestamp : !author) continue;
            auto fieldRoot = isTime ? i : scopedAuthorNameRoot(tree, analysis, i);
            if (fieldRoot == size_t.max) continue;
            auto value = replyField(tree, analysis, owner, replyAt, r, reply, fieldRoot, isTime);
            if (!value.length) continue;
            auto entry = &regions[r].replies[reply];
            if (isTime) {
                if (timeConflict[r][reply]) continue;
                if (!entry.timestamp.length) { entry.timestamp = value; entry.timestampSource = i; }
                else if (entry.timestamp != value) {
                    entry.timestamp = null; entry.timestampSource = size_t.max;
                    timeConflict[r][reply] = true;
                }
            } else {
                if (authorPriority < authorPrioritySeen[r][reply]) continue;
                if (authorPriority > authorPrioritySeen[r][reply]) {
                    authorPrioritySeen[r][reply] = authorPriority;
                    authorConflict[r][reply] = false;
                    entry.author = null;
                    entry.authorSource = size_t.max;
                }
                if (authorConflict[r][reply]) continue;
                if (!entry.author.length) { entry.author = value; entry.authorSource = fieldRoot; }
                else if (entry.author != value) {
                    entry.author = null; entry.authorSource = size_t.max;
                    authorConflict[r][reply] = true;
                }
            }
        }
    }

    // Revalidate candidate body roots against final—not tentative—reply
    // ownership. Any meaningful retained text outside the candidate
    // must remain replayable unless accepted attribution/UI explains it.
    foreach (i, ref const node; tree.nodes) {
        auto r = owner[i];
        auto ordinal = replyAt[i];
        if (r == noOwner || ordinal == noOwner || node.kind != HtmlNodeKind.text ||
                !analysis.nodes[i].visibleTextBytes) continue;
        auto entry = &regions[r].replies[ordinal];
        if (entry.bodySource == size_t.max || (i >= entry.bodySource &&
                i < analysis.nodes[entry.bodySource].subtreeEnd)) continue;
        if (!acceptedReplayMetadata(tree, analysis, i, *entry, discussionOnly)) entry.bodySource = size_t.max;
    }

    // Reply bodies are separately replayable from the output itself.
    // A text node contributes to exactly one reply writer, not ancestors.
    auto bodies = new ReplyBodyWriter[][](count);
    foreach (r; 0 .. count) bodies[r] = new ReplyBodyWriter[regions[r].replies.length];
    size_t aggregateReplyBytes;
    foreach (i, ref const node; tree.nodes) {
        auto r = owner[i];
        auto reply = replyAt[i];
        if (r == noOwner || reply == noOwner || node.kind != HtmlNodeKind.text) continue;
        const ref entry = regions[r].replies[reply];
        if (entry.bodySource != size_t.max && (i < entry.bodySource ||
                i >= analysis.nodes[entry.bodySource].subtreeEnd)) continue;
        bool metadata;
        size_t block = entry.sourceRoot;
        bool foundBlock;
        for (size_t p = node.parentIndex; p != size_t.max && p != entry.sourceRoot;
                p = tree.nodes[p].parentIndex) {
            if (p == entry.authorSource || p == entry.timestampSource) {
                metadata = true;
                break;
            }
            if (!foundBlock && plainBlockTag(tree.nodes[p].name)) { block = p; foundBlock = true; }
        }
        if (!metadata && entry.bodySource == size_t.max) {
            // An unresolved body source does not make proven controls into
            // authored text. Keep all substantive/ambiguous surrounding
            // material, but omit independently evidenced interactive
            // controls outside explicit body and prose containers.
            bool authoredContext;
            for (size_t p = node.parentIndex; p != size_t.max && p != entry.sourceRoot;
                    p = tree.nodes[p].parentIndex) {
                const ref fact = analysis.nodes[p];
                authoredContext |= fact.has(SemanticNodeFlag.paragraph) || fact.has(SemanticNodeFlag.quote) ||
                    fact.has(SemanticNodeFlag.code) || fact.has(SemanticNodeFlag.table) ||
                    explicitReplyBodyMarker(tree.nodes[p], typedReply(tree.nodes[entry.sourceRoot])) ||
                    pairedReplyField(tree, analysis, p, entry.sourceRoot, "content", "username");
            }
            if (!authoredContext) metadata = acceptedReplayMetadata(tree, analysis, i, entry, discussionOnly);
        }
        if (!metadata && !bodies[r][reply].append(node.text, block, aggregateReplyBytes))
            return failed(true, discussionEvidence);
    }
    foreach (r; 0 .. count)
        foreach (i, ref reply; regions[r].replies)
            reply.body = bodies[r][i].bytes.idup;

    // All canonical and compatibility paths share one legacy ranking and
    // one mapped retained tree, computed lazily only when needed.
    MainContentResult legacyCache;
    SelectedContentWithSourceNodes mappedCache;
    bool ranked, mapped;
    ref MainContentResult legacyDecision() pure {
        if (!ranked) { legacyCache = extractMainContent(tree, false); ranked = true; }
        return legacyCache;
    }
    ref SelectedContentWithSourceNodes legacyMapping() pure {
        if (!mapped) {
            const ref winner = legacyDecision();
            if (winner.status == MainContentStatus.selected && winner.node < n)
                mappedCache = selectedContentTreeWithSourceNodes(tree, winner.node);
            mapped = true;
        }
        return mappedCache;
    }
    size_t preferredOrigin = size_t.max;
    if (!discussionEvidence && count == 1 && regions[0].kind == SemanticRegionKind.article) {
        const ref legacy = legacyDecision();
        if (legacy.status == MainContentStatus.selected && legacy.node < n) {
            if (owner[legacy.node] != 0) return failed(false, false);
            const ref retained = legacyMapping();
            bool entirelyOwned = true;
            foreach (i, origin; retained.sourceNodes) {
                if (retained.tree.nodes[i].kind == HtmlNodeKind.text &&
                        analysis.nodes[origin].visibleTextBytes && owner[origin] != 0) {
                    entirelyOwned = false; break;
                }
            }
            if (entirelyOwned) preferredOrigin = legacy.node;
        }
    }
    size_t totalBlocks;
    foreach (ref region; regions) {
        if (region.kind == SemanticRegionKind.article) pruneArticleWithLegacyPolicy(region, discussionEvidence || count > 1, preferredOrigin);
        if (!deriveBlocks(tree, analysis, region, totalBlocks)) return failed(true, discussionEvidence);
    }

    SemanticExtraction result;
    result.discussionEvidence = discussionEvidence;
    foreach (ref region; regions) {
        size_t ownedBytes, strongProse;
        // Scores are local evidence and neighboring corroboration within
        // one owner; low scores never remove legitimate owned text.
        foreach (ref block; region.blocks) {
            ownedBytes += block.visibleBytes;
            if (block.visibleBytes >= 40 && block.linkBytes <= 0.5 * block.visibleBytes &&
                    block.kind != SemanticBlockKind.heading && block.kind != SemanticBlockKind.metadata) {
                block.score = 2;
                strongProse += block.visibleBytes;
            } else if (block.kind == SemanticBlockKind.heading ||
                    block.kind == SemanticBlockKind.metadata) block.score = 1;
        }
        foreach (i, ref block; region.blocks) {
            if (block.score || !block.visibleBytes) continue;
            bool adjacent = (i > 0 && region.blocks[i-1].score == 2) ||
                (i+1 < region.blocks.length && region.blocks[i+1].score == 2);
            if (adjacent && block.linkBytes <= 0.5 * block.visibleBytes) block.score = 1;
        }
        bool visibleReplyBody;
        if (discussionOnly)
            foreach (ref const reply; region.replies) visibleReplyBody |= reply.body.length != 0;
        bool qualified = region.kind == SemanticRegionKind.article ?
            ownedBytes >= 80 && strongProse >= 40 :
            (region.kind == SemanticRegionKind.forum && ownedBytes >= 80) ||
                (region.replies.length != 0 && (ownedBytes >= 24 || visibleReplyBody));
        if (qualified) result.regions ~= region;
    }
    if (discussionOnly) {
        result.abstained = !result.regions.length;
        return result;
    }
    bool hasArticle, hasForum;
    size_t articleCount, articleIndex;
    foreach (i, ref const region; result.regions) {
        if (region.kind == SemanticRegionKind.article) {
            ++articleCount;
            articleIndex = i;
        }
        hasArticle |= region.kind == SemanticRegionKind.article;
        hasForum |= region.kind == SemanticRegionKind.forum;
    }
    if (articleCount > 1 && !hasForum) {
        // Corroborate an actual multi-article page: independently authored
        // sibling regions, each with a distinct headline and real prose.
        string[maxSemanticRegions] headlines;
        bool[maxSemanticRegions] keep;
        foreach (i, ref const region; result.regions)
            if (region.kind == SemanticRegionKind.article)
                headlines[i] = independentArticleHeadline(tree, analysis, region);
        foreach (i, ref const left; result.regions) {
            if (!headlines[i].length) continue;
            foreach (j, ref const right; result.regions) {
                if (i == j || !headlines[j].length || headlines[i] == headlines[j]) continue;
                if (tree.nodes[left.sourceRoot].parentIndex == tree.nodes[right.sourceRoot].parentIndex) {
                    keep[i] = true;
                    keep[j] = true;
                }
            }
        }
        bool independentlyMultiple;
        foreach (marked; keep) independentlyMultiple |= marked;
        // A unique independently substantive article beside explicitly
        // labelled recommendations is not ambiguous in the same way as
        // an unlabeled group of cards. Keep that article, not a longer
        // recommendation that happens to win a generic text score.
        size_t independentCount, independentIndex;
        bool explicitRecommendation;
        foreach (i, ref const region; result.regions) {
            if (region.kind != SemanticRegionKind.article) continue;
            if (headlines[i].length) { ++independentCount; independentIndex = i; }
            explicitRecommendation |= classOrId(tree.nodes[region.sourceRoot], "recommendation");
        }
        bool uniqueEditorial = independentCount == 1 && explicitRecommendation;
        if (uniqueEditorial) keep[independentIndex] = true;
        if (independentlyMultiple || uniqueEditorial) {
            SemanticRegion[] corroborated;
            foreach (i, ref region; result.regions) {
                if (region.kind != SemanticRegionKind.article || keep[i]) corroborated ~= region;
                else totalBlocks -= region.blocks.length;
            }
            result.regions = corroborated;
        } else {
            // A collection of wrappers/snippets is not proof of multiple
            // articles. Preserve only an exact safe legacy winner, or one
            // uniquely source-owned editorial root containing its winner.
            SemanticRegion canonical;
            bool safe = safeCompatibilityRegion(tree, analysis, result.regions, markers,
                replyThread, legacyDecision(), legacyMapping(), canonical, size_t.max, true);
            size_t matching = size_t.max;
            size_t winner = safe ? canonical.sourceRoot : legacyDecision().node;
            foreach (i, ref const region; result.regions) {
                if (region.kind != SemanticRegionKind.article || winner < region.sourceRoot ||
                        winner >= analysis.nodes[region.sourceRoot].subtreeEnd) continue;
                if (matching == size_t.max || region.sourceRoot > result.regions[matching].sourceRoot)
                    matching = i; // deepest original source scope
            }
            SemanticRegion[] pruned;
            foreach (i, ref region; result.regions) {
                if (region.kind != SemanticRegionKind.article || (!safe && i == matching)) pruned ~= region;
                else totalBlocks -= region.blocks.length;
            }
            if (safe) {
                if (matching != size_t.max) {
                    canonical.kind = SemanticRegionKind.article;
                    canonical.compatibilityFallback = false;
                }
                if (!deriveBlocks(tree, analysis, canonical, totalBlocks)) return failed(true, discussionEvidence);
                pruned ~= canonical;
                import std.algorithm.sorting : sort;
                sort!((a,b) => a.sourceRoot < b.sourceRoot)(pruned);
            }
            result.regions = pruned;
            articleCount = safe ? 0 : (matching == size_t.max ? 0 : 1);
            // Avoid running the same canonical validation a second time.
            hasArticle = safe || matching != size_t.max;
        }
    }
    // If exactly one editorial document is identified, use the mature
    // legacy winner wherever its *actual retained* provenance is disjoint
    // from every other semantic document and every discussion marker.
    // True multi-article pages keep their separate source-ordered owners.
    if (articleCount == 1 && !hasForum) {
        SemanticRegion canonical;
        if (safeCompatibilityRegion(tree, analysis, result.regions, markers, replyThread,
                legacyDecision(), legacyMapping(), canonical, articleIndex)) {
            ref const original = result.regions[articleIndex];
            bool withinArticle = canonical.sourceRoot >= original.sourceRoot &&
                canonical.sourceRoot < analysis.nodes[original.sourceRoot].subtreeEnd;
            import std.algorithm.searching : canFind;
            bool containsArticle = original.sourceRoot >= canonical.sourceRoot &&
                original.sourceRoot < analysis.nodes[canonical.sourceRoot].subtreeEnd &&
                canonical.sourceNodes.canFind(original.sourceRoot);
            bool preserveContext = result.regions.length > 1;
            bool losesExplicitContext;
            if (preserveContext) {
                size_t at;
                foreach (origin; original.sourceNodes) {
                    const ref node = tree.nodes[origin];
                    const ref f = analysis.nodes[origin];
                    if (node.kind != HtmlNodeKind.element || !f.visibleTextBytes ||
                        !(f.has(SemanticNodeFlag.heading) || f.has(SemanticNodeFlag.byline) ||
                            f.has(SemanticNodeFlag.timestamp))) continue;
                    while (at < canonical.sourceNodes.length && canonical.sourceNodes[at] < origin) ++at;
                    if (at == canonical.sourceNodes.length || canonical.sourceNodes[at] != origin) {
                        losesExplicitContext = true; break;
                    }
                }
            }
            if (!losesExplicitContext && (!preserveContext || withinArticle || containsArticle)) {
                if (withinArticle || containsArticle) {
                    canonical.kind = SemanticRegionKind.article;
                    canonical.compatibilityFallback = false;
                }
                totalBlocks -= original.blocks.length;
                if (!deriveBlocks(tree, analysis, canonical, totalBlocks)) return failed(true, discussionEvidence);
                result.regions[articleIndex] = canonical;
                // The canonical source root may be narrower or wider, but
                // never overlaps another owner, and order is restored.
                import std.algorithm.sorting : sort;
                sort!((a,b) => a.sourceRoot < b.sourceRoot)(result.regions);
            }
        }
    }
    if (discussionEvidence && !hasArticle && !hasForum) {
        SemanticRegion fallback;
        if (safeCompatibilityRegion(tree, analysis, result.regions, markers, replyThread,
                legacyDecision(), legacyMapping(), fallback)) {
            if (result.regions.length == maxSemanticRegions ||
                    !deriveBlocks(tree, analysis, fallback, totalBlocks))
                return failed(true, discussionEvidence);
            size_t position;
            while (position < result.regions.length &&
                    result.regions[position].sourceRoot < fallback.sourceRoot) ++position;
            result.regions = result.regions[0 .. position] ~ fallback ~ result.regions[position .. $];
        }
    }
    result.abstained = !result.regions.length;
    return result;
}

/// Plain-text probe view of the exact retained DOM. This does not alter the
/// region tree, its source mapping or the existing Markdown renderer.
class SemanticOutputLimit : Exception {
    this() pure { super("semantic plain output limit"); }
}

string renderSemanticPlainText(const ref HtmlTree tree) pure {
    enum size_t limit = 4 * 1024 * 1024;
    char[] bytes;
    bool pending;
    size_t priorBlock = size_t.max;
    foreach (i, ref const node; tree.nodes) {
        if (node.kind != HtmlNodeKind.text) continue;
        size_t block = size_t.max;
        for (size_t p = node.parentIndex; p != size_t.max; p = tree.nodes[p].parentIndex) {
            auto name = tree.nodes[p].name;
            if (plainBlockTag(name)) {
                block = p;
                break;
            }
        }
        if (block != priorBlock && bytes.length) pending = true;
        priorBlock = block;
        size_t at;
        while (at < node.text.length) {
            auto c = decode!(UseReplacementDchar.yes)(node.text, at);
            if (isWhite(c)) { pending = bytes.length != 0; continue; }
            if (isControl(c)) continue;
            char[4] encoded;
            auto len = encode(encoded, c);
            if (bytes.length + len + (pending ? 1 : 0) > limit) throw new SemanticOutputLimit;
            if (pending) bytes ~= ' ';
            pending = false;
            bytes ~= encoded[0 .. len];
        }
    }
    return bytes.idup;
}

unittest {
    import effects.html_tree : parseHtml;
    import effects.html_markdown : renderMarkdown;
    import std.algorithm.searching : canFind;
    string paragraph = "Editorial witnesses described the public meeting and the proposed change. " ~
        "The local council published the details independently.";
    auto html = "<article><h1>EDITORIAL HEADLINE</h1><div itemprop='articleBody'><p>" ~
        paragraph ~ "</p><p>EDITORIAL <strong>QUOTATION</strong> remains with the article.</p>" ~
        "<figure><img src='/photo.png' alt='Photo'><figcaption>EDITORIAL CAPTION</figcaption></figure>" ~
        "<div class='related'><article><p>UNRELATED CARD " ~ paragraph ~ "</p></article></div>" ~
        "</div><footer><span class='byline'>Editorial Author</span></footer>" ~
        "<section class='comments'><div itemscope itemtype='https://schema.org/Comment'>" ~
        "<span itemprop='author'>Reply Author</span><time datetime='2026-01-01T12:00:00Z'>12:00</time>" ~
        "<p>DISCUSSION ROOT reply about the public meeting.</p>" ~
        "<div class='replies'><div itemscope itemtype='https://schema.org/Comment'>" ~
        "<span itemprop='author'>Nested Author</span><time datetime='2026-01-01T13:00:00Z'>13:00</time>" ~
        "<p>DISCUSSION NESTED answer to the preceding reply.</p></div></div></div></section></article>" ~
        "<nav>UNRELATED NAV</nav>";
    auto parsed = parseHtml(cast(const(ubyte)[])html);
    assert(parsed.isParsed);
    auto result = extractSemanticBlocks(parsed.tree);
    assert(!result.abstained && !result.limitExceeded && result.discussionEvidence);
    assert(result.regions.length == 2);
    auto article = result.regions[0], discussion = result.regions[1];
    assert(article.kind == SemanticRegionKind.article && discussion.kind == SemanticRegionKind.discussion);
    auto articleText = renderSemanticPlainText(article.tree);
    auto discussionText = renderSemanticPlainText(discussion.tree);
    assert(articleText.canFind("EDITORIAL HEADLINE") && articleText.canFind("EDITORIAL CAPTION"));
    assert(articleText.canFind("Editorial Author") && !articleText.canFind("DISCUSSION ROOT"));
    assert(!articleText.canFind("UNRELATED CARD") && !discussionText.canFind("EDITORIAL HEADLINE"));
    assert(discussionText.canFind("DISCUSSION ROOT") && discussionText.canFind("DISCUSSION NESTED"));
    assert(renderMarkdown(article.tree).canFind("**QUOTATION**"));
    assert(discussion.replies.length == 2);
    assert(discussion.replies[0].parentReply == size_t.max && discussion.replies[1].parentReply == 0);
    assert(discussion.replies[0].author == "Reply Author" && discussion.replies[1].author == "Nested Author");
    assert(discussion.replies[1].timestamp == "2026-01-01T13:00:00Z");
    assert(discussion.replies[0].body == "DISCUSSION ROOT reply about the public meeting.");
    assert(discussion.replies[1].body == "DISCUSSION NESTED answer to the preceding reply.");
    auto seen = new bool[parsed.tree.nodes.length];
    foreach (region; result.regions) {
        assert(region.tree.nodes.length == region.sourceNodes.length);
        foreach (i; region.sourceNodes) { assert(!seen[i]); seen[i] = true; }
        foreach (block; region.blocks) assert(block.sourceRoot < block.sourceEnd);
    }
    auto repeated = extractSemanticBlocks(parsed.tree);
    assert(repeated.regions[0].sourceNodes == article.sourceNodes &&
        repeated.regions[1].sourceNodes == discussion.sourceNodes);
}

unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    auto forum = parseHtml(cast(const(ubyte)[])(
        "<main><div itemscope itemtype='https://schema.org/DiscussionForumPosting'>" ~
        "<h1>STANDALONE QUESTION</h1><p>This is a substantive standalone forum question about the library opening times.</p>" ~
        "<div itemscope itemtype='https://schema.org/Comment'><p>STANDALONE REPLY gives useful details about the library.</p></div>" ~
        "</div></main><nav>UNRELATED</nav>"));
    assert(forum.isParsed);
    auto result = extractSemanticBlocks(forum.tree);
    assert(result.regions.length == 1 && result.regions[0].kind == SemanticRegionKind.forum);
    assert(renderSemanticPlainText(result.regions[0].tree).canFind("STANDALONE REPLY"));
    auto widget = parseHtml(cast(const(ubyte)[])(
        "<article><p>Editorial prose is independently published with enough substantive words to qualify as a region.</p>" ~
        "<div class='comments'><p>LOGIN WIDGET NOT A DISCUSSION</p></div></article>"));
    assert(widget.isParsed);
    result = extractSemanticBlocks(widget.tree);
    assert(result.regions.length == 1 && result.discussionEvidence);
    assert(!renderSemanticPlainText(result.regions[0].tree).canFind("LOGIN WIDGET"));
    auto hidden = parseHtml(cast(const(ubyte)[])(
        "<article hidden><p>HIDDEN BODY should never be restored; this is deliberately enough text to qualify otherwise.</p></article>"));
    assert(hidden.isParsed);
    assert(extractSemanticBlocks(hidden.tree).abstained);
}


unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    auto parsed = parseHtml(cast(const(ubyte)[])(
        "<article><p>The council will convene to schedule the public building repair and reopen the local library next month.</p>" ~
        "<section id='comments'><div itemscope itemtype='https://schema.org/Comment'>" ~
        "<span itemprop='author'>Reader</span><p>Readers will arrive on <time datetime='2026-12-05'>Saturday</time>" ~
        " after the meeting. <span itemprop='author'>A quoted observer</span> gave directions. " ~
        "من به کتابخانه می‌روم و با دوستانم درباره بازگشایی گفتگو می‌کنم. 👩‍🔬</p>" ~
        "</div></section></article>"));
    assert(parsed.isParsed);
    auto result = extractSemanticBlocks(parsed.tree);
    assert(result.regions.length == 2);
    auto reply = result.regions[1].replies[0];
    assert(reply.author == "Reader" && reply.timestamp.length == 0);
    assert(reply.body.canFind("Saturday") && reply.body.canFind("A quoted observer"));
    assert(reply.body.canFind("می‌روم") && reply.body.canFind("می‌کنم") && reply.body.canFind("👩‍🔬"));
    assert(renderSemanticPlainText(result.regions[1].tree).canFind("می‌روم"));
}


unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    auto parsed = parseHtml(cast(const(ubyte)[])(
        "<article><h1>Water council meeting</h1><div itemprop='articleBody'><p>" ~
        "The council assembled to discuss repair of water mains and rebuilding the thoroughfare after flooding.</p>" ~
        "<p>Residents discussed their proposals and timetable for construction after public consultations.</p></div>" ~
        "<aside class='widget'><p>UNRELATED SIDEBAR Browse the unrelated informational pages that have no factual connection with this council meeting.</p></aside>" ~
        "<section class='comments'><div itemscope itemtype='https://schema.org/Comment'>" ~
        "<p>A reader attended the meeting and supports the proposed repair timetable.</p></div></section></article>"));
    assert(parsed.isParsed);
    auto result = extractSemanticBlocks(parsed.tree);
    assert(result.regions.length == 2);
    auto region = result.regions[0];
    auto text = renderSemanticPlainText(region.tree);
    assert(text.canFind("Water council meeting") && text.canFind("Residents discussed"));
    assert(!text.canFind("UNRELATED SIDEBAR") && !text.canFind("A reader attended"));
    foreach (i, source; region.sourceNodes) {
        assert(region.tree.nodes[i].name == parsed.tree.nodes[source].name);
        assert(region.tree.nodes[i].text == parsed.tree.nodes[source].text);
    }
    foreach (block; region.blocks)
        foreach (i; block.sourceRoot .. block.sourceEnd)
            if (parsed.tree.nodes[i].text.canFind("UNRELATED SIDEBAR"))
                assert(!region.sourceNodes.canFind(i));
}


unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    string prose = "Council workers held a public meeting in the library to announce the reopening timetable. " ~
        "The district office also published a maintenance schedule after collecting testimony from residents.";
    auto parsed = parseHtml(cast(const(ubyte)[])("<main><div class='entry-content'><p>" ~ prose ~
        "</p><p>Residents will monitor progress on the timetable throughout the spring months.</p></div>" ~
        "<section class='comments'><p>Discussion is closed here.</p></section></main>"));
    assert(parsed.isParsed);
    auto result = extractSemanticBlocks(parsed.tree);
    assert(result.discussionEvidence && !result.abstained);
    assert(result.regions.length == 1 && result.regions[0].kind == SemanticRegionKind.other &&
        result.regions[0].compatibilityFallback);
    assert(renderSemanticPlainText(result.regions[0].tree).canFind("Council workers"));
    assert(!renderSemanticPlainText(result.regions[0].tree).canFind("Discussion is closed"));
    auto unsafe = parseHtml(cast(const(ubyte)[])("<main><section class='comments'><p>" ~ prose ~
        "</p><p>Each reader responds to this maintenance announcement in several sentences.</p></section></main>"));
    assert(unsafe.isParsed);
    auto decision = extractSemanticBlocks(unsafe.tree);
    assert(decision.discussionEvidence && decision.abstained);
}


unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    string prose = "Residents shared a detailed schedule of library repairs and explained their proposal during the meeting.";
    auto parsed = parseHtml(cast(const(ubyte)[])("<article itemscope itemtype='https://schema.org/NewsArticle'><p>EDITORIAL " ~ prose ~ "</p>" ~
        "<section id='responses' role='region'><h2>Reader discussion</h2><div id='reader1'><strong class='byline'>Reader One</strong>" ~
        "<time datetime='2026-12-05'>Today</time><p>ROOT REPLY " ~ prose ~ "</p>" ~
        "<div id='reader2' class='reply'><b itemprop='author'>Reader Two</b><p>NESTED REPLY " ~ prose ~ "</p></div></div>" ~
        "<article itemscope itemtype='https://schema.org/NewsArticle'><p>UNRELATED NEWS " ~ prose ~ "</p></article>" ~
        "</section></article>"));
    assert(parsed.isParsed);
    auto result = extractSemanticBlocks(parsed.tree);
    assert(result.regions.length == 2);
    auto discussion = result.regions[1];
    assert(discussion.kind == SemanticRegionKind.discussion && discussion.replies.length == 2);
    assert(discussion.replies[0].author == "Reader One" && discussion.replies[1].author == "Reader Two");
    assert(discussion.replies[0].timestamp == "2026-12-05" && discussion.replies[1].parentReply == 0);
    assert(!discussion.replies[0].body.canFind("NESTED REPLY"));
    assert(!renderSemanticPlainText(discussion.tree).canFind("UNRELATED NEWS"));
    assert(!renderSemanticPlainText(result.regions[0].tree).canFind("ROOT REPLY"));
    auto foreign = parseHtml(cast(const(ubyte)[])("<article><p>EDITORIAL " ~ prose ~ "</p>" ~
        "<div itemscope itemtype='https://schema.org/Product' class='comments'><div id='r' class='reply'>" ~
        "<b>Foreign reviewer</b><p>UNRELATED " ~ prose ~ "</p></div></div></article>"));
    assert(foreign.isParsed);
    auto foreignResult = extractSemanticBlocks(foreign.tree);
    assert(foreignResult.regions.length == 1 && foreignResult.regions[0].kind == SemanticRegionKind.article);
    assert(!renderSemanticPlainText(foreignResult.regions[0].tree).canFind("Foreign reviewer"));
}

unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    string prose = "The library will reopen after the meeting and volunteers will help move the books back onto the repaired shelves.";
    string before = "<main><h1>Library opening</h1><div role='feed'><article id='p1'><span>Reader One</span><p>" ~
        prose ~ "</p></article><article id='p2'";
    string after = "><span class='byline'>Reader Two</span><blockquote>Thank you for the update.</blockquote><p>" ~ prose ~
        "</p></article></div><form><button>LOG IN TO REPLY</button></form></main>";
    auto parsed = parseHtml(cast(const(ubyte)[])(before ~ " data-parent-id='p1'" ~ after));
    assert(parsed.isParsed);
    auto result = extractSemanticBlocks(parsed.tree);
    assert(result.regions.length == 1 && result.regions[0].kind == SemanticRegionKind.forum);
    assert(result.regions[0].replies.length == 2 && result.regions[0].replies[1].parentReply == 0);
    assert(result.regions[0].replies[1].author == "Reader Two");
    assert(renderSemanticPlainText(result.regions[0].tree).canFind("Library opening"));
    assert(!renderSemanticPlainText(result.regions[0].tree).canFind("LOG IN TO REPLY"));
    // An ordinary news item feed without explicit parent topology must not
    // be relabelled as public discussion merely because posts have authors.
    auto ordinary = parseHtml(cast(const(ubyte)[])(before ~ after));
    assert(ordinary.isParsed);
    auto ordinaryResult = extractSemanticBlocks(ordinary.tree);
    foreach (ref const region; ordinaryResult.regions) assert(region.kind != SemanticRegionKind.forum);
}


unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    string prose = "The local council reopened the water pumping station after extensive repairs and a public inspection.";
    auto parsed = parseHtml(cast(const(ubyte)[])("<main><div class='article-content'><h1>Water station opening</h1><p>" ~
        prose ~ "</p><p>Workers published the monitoring schedule and explained how residents can report new leaks.</p>" ~
        "</div><section class='comments'><div class='comment' id='reader'><b>Reader</b><p>Will the new timetable be published online for residents?</p>" ~
        "</div></section></main>"));
    assert(parsed.isParsed);
    auto result = extractSemanticBlocks(parsed.tree);
    assert(result.regions.length == 2 && result.regions[0].kind == SemanticRegionKind.article &&
        result.regions[1].kind == SemanticRegionKind.discussion);
    assert(!result.regions[0].compatibilityFallback);
    assert(renderSemanticPlainText(result.regions[0].tree).canFind("Water station opening"));
    assert(!renderSemanticPlainText(result.regions[0].tree).canFind("Will the new timetable"));
    auto generic = parseHtml(cast(const(ubyte)[])("<main><div class='content'><h1>Water station opening</h1><p>" ~
        prose ~ "</p><p>Workers published the monitoring schedule and explained how residents can report new leaks.</p>" ~
        "</div><section class='comments'><p>Discussion has closed.</p></section></main>"));
    assert(generic.isParsed);
    auto genericResult = extractSemanticBlocks(generic.tree);
    assert(genericResult.regions.length == 1 && genericResult.regions[0].kind == SemanticRegionKind.other &&
        genericResult.regions[0].compatibilityFallback);
}


unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    auto parsed = parseHtml(cast(const(ubyte)[])(
        "<article><p>The council convened to announce the library reopening schedule and details of public maintenance works.</p>" ~
        "<section id='comments'><div id='r1' class='comment'><strong>Correction:</strong>" ~
        "<p>The public meeting happened on Friday rather than Thursday, according to the council's announcement.</p>" ~
        "</div></section></article>"));
    assert(parsed.isParsed);
    auto result = extractSemanticBlocks(parsed.tree);
    assert(result.regions.length == 2 && result.regions[1].replies.length == 1);
    auto reply = result.regions[1].replies[0];
    assert(reply.author.length == 0 && reply.authorSource == size_t.max);
    assert(reply.body.canFind("Correction:") && reply.body.canFind("public meeting"));
}


unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    auto parsed = parseHtml(cast(const(ubyte)[])(
        "<main><article><h1>Council meeting</h1><section><p>The council met to discuss the public infrastructure budget and answer questions from the residents about planned repairs.</p>" ~
        "<p>Officials announced a detailed timetable for public consultations and shared documents concerning the project with those present.</p></section></article>" ~
        "<section class='comments'><div itemscope itemtype='https://schema.org/Comment'><p>A reader requested further details regarding the repairs and budget proposal at the meeting.</p></div></section></main>"));
    assert(parsed.isParsed);
    auto result = extractSemanticBlocks(parsed.tree);
    assert(result.regions.length == 2);
    auto seen = new bool[parsed.tree.nodes.length];
    foreach (ref const region; result.regions) {
        foreach (origin; region.sourceNodes) { assert(!seen[origin]); seen[origin] = true; }
    }
    assert(renderSemanticPlainText(result.regions[0].tree).canFind("Council meeting"));
    assert(!renderSemanticPlainText(result.regions[0].tree).canFind("A reader requested"));
}


unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    string p1 = "Residents attended the public meeting and heard detailed testimony from engineers about repairs to the main water network.";
    string p2 = "The local council released the project timeline and explained how residents may contact the district office to report future problems.";
    auto parsed = parseHtml(cast(const(ubyte)[])("<main><article><h1>Recommendation</h1><p>UNRELATED CARD " ~ p1 ~ "</p></article>" ~
        "<article><h1>Water network repairs</h1><p>" ~ p1 ~ "</p><p>" ~ p2 ~ "</p></article></main>"));
    assert(parsed.isParsed);
    auto result = extractSemanticBlocks(parsed.tree);
    assert(result.regions.length == 1);
    assert(renderSemanticPlainText(result.regions[0].tree).canFind("district office"));
    assert(!renderSemanticPlainText(result.regions[0].tree).canFind("UNRELATED CARD"));
    auto two = parseHtml(cast(const(ubyte)[])("<main><article><h1>Water network repairs</h1><p>" ~ p1 ~ "</p><p>" ~ p2 ~ "</p></article>" ~
        "<article><h1>Library renovation</h1><p>Library volunteers met this afternoon to discuss the planned improvements to the reading room.</p>" ~
        "<p>Workers prepared a separate schedule for reopening the building after inspection by the town council.</p></article></main>"));
    assert(two.isParsed);
    auto multiple = extractSemanticBlocks(two.tree);
    assert(multiple.regions.length == 2 && multiple.regions[0].kind == SemanticRegionKind.article &&
        multiple.regions[1].kind == SemanticRegionKind.article);
    assert(!renderSemanticPlainText(multiple.regions[0].tree).canFind("Library renovation"));
}


unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    string a1 = "The council held a public meeting to explain the schedule for restoration of the district library and public reading room.";
    string a2 = "The staff published an independent notice about repairs and opening hours requested by the residents in attendance.";
    string c1 = "Residents attended a public discussion to examine proposals for road improvements and a school crossing near the library.";
    string c2 = "A local newspaper announced a future meeting where the engineering team will discuss the construction layout with interested families.";
    auto parsed = parseHtml(cast(const(ubyte)[])("<main><article><h2>Editorial Library Article</h2><p>" ~ a1 ~
        "</p><p>" ~ a2 ~ "</p></article><article class='recommendation'><h2>Other site recommendation</h2><p>" ~
        c1 ~ "</p><p>" ~ c2 ~ "</p><a href='/next'>Read more</a></article></main>"));
    assert(parsed.isParsed);
    auto result = extractSemanticBlocks(parsed.tree);
    assert(result.regions.length == 1);
    assert(renderSemanticPlainText(result.regions[0].tree).canFind("Editorial Library Article"));
    assert(!renderSemanticPlainText(result.regions[0].tree).canFind("Other site recommendation"));
    auto standalone = parseHtml(cast(const(ubyte)[])("<article class='recommendation'><h1>Editorial recommendations</h1><p>" ~
        a1 ~ "</p><p>" ~ a2 ~ "</p></article>"));
    assert(standalone.isParsed);
    assert(extractSemanticBlocks(standalone.tree).regions.length == 1); // no global removal
}

unittest {
    import effects.html_tree : parseHtml;
    import effects.html_markdown : renderMarkdown;
    import std.algorithm.searching : canFind;
    auto docs = parseHtml(cast(const(ubyte)[])("<nav>ACCOUNT LINKS</nav><main><h1>Installation instructions</h1>" ~
        "<section><h2>Connect the sensor</h2><p>Attach the sensor to the available input socket and check that the indicator flashes before proceeding.</p>" ~
        "<pre><code>meter status --local</code></pre></section><section><h2>Record the result</h2>" ~
        "<p>Use the displayed measurement to enter the date and calibration values into the report after recording the sample.</p><ul><li>Check battery</li></ul></section></main>"));
    assert(docs.isParsed);
    auto document = extractSemanticBlocks(docs.tree);
    assert(document.regions.length == 1 && document.regions[0].kind == SemanticRegionKind.documentation);
    assert(renderMarkdown(document.regions[0].tree).canFind("meter status --local"));
    assert(!renderSemanticPlainText(document.regions[0].tree).canFind("ACCOUNT LINKS"));
    auto listing = parseHtml(cast(const(ubyte)[])("<main><h1>Workshop schedule</h1><div>" ~
        "<a href='/one'><h2>Repair bicycles</h2><p>Saturday morning at the market</p></a>" ~
        "<a href='/two'><h2>Plant exchange</h2><p>Sunday afternoon at the gardens</p></a>" ~
        "<a href='/three'><h2>Book group</h2><p>Monday evening at the library</p></a></div></main>"));
    assert(listing.isParsed);
    auto cards = extractSemanticBlocks(listing.tree);
    assert(cards.regions.length == 1 && cards.regions[0].kind == SemanticRegionKind.listing);
    auto text = renderSemanticPlainText(cards.regions[0].tree);
    assert(text.canFind("Repair bicycles") && text.canFind("Plant exchange") && text.canFind("Book group"));
    auto navigation = parseHtml(cast(const(ubyte)[])("<main><h1>Account menu</h1><div><a href='/one'>Home</a>" ~
        "<a href='/two'>Settings</a><a href='/three'>Contact</a></div></main>"));
    assert(navigation.isParsed && extractSemanticBlocks(navigation.tree).abstained);
    auto emptyCode = parseHtml(cast(const(ubyte)[])("<main><h1>Community report</h1><section><h2>Meeting begins</h2>" ~
        "<p>The council announced details about proposed repairs following the public meeting with residents.</p><pre></pre></section>" ~
        "<section><h2>Discussion afterwards</h2><p>Officials promised to release the full timetable after preparing documents and collecting testimony.</p></section></main>"));
    assert(emptyCode.isParsed && extractSemanticBlocks(emptyCode.tree).abstained);
}


unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    string prose = "The council completed repairs to the station after the inspection and announced the revised timetable for public access.";
    auto parsed = parseHtml(cast(const(ubyte)[])("<article itemscope itemtype='https://schema.org/NewsArticle'><h1>Station opens</h1><p>" ~ prose ~
        "</p><div itemprop='comment' itemscope itemtype='https://schema.org/Comment' id='first'>" ~
        "<span itemprop='author' itemscope itemtype='https://schema.org/Person'><b itemprop='name'>A Reader</b></span>" ~
        "<time itemprop='datePublished' datetime='2026-01-01'>January 1</time><p>ROOT REPLY I attended the station opening with neighbors.</p>" ~
        "<div itemprop='comment' itemscope itemtype='https://schema.org/Comment' id='second'>" ~
        "<span itemprop='author'>B Reader</span><p>NESTED REPLY Thank you for sharing details of the station repairs.</p></div></div></article>"));
    assert(parsed.isParsed);
    auto result = extractSemanticBlocks(parsed.tree);
    assert(result.regions.length == 2 && result.regions[1].kind == SemanticRegionKind.discussion);
    auto replies = result.regions[1].replies;
    assert(replies.length == 2 && replies[0].author == "A Reader" && replies[1].author == "B Reader");
    assert(replies[0].timestamp == "2026-01-01" && replies[1].parentReply == 0);
    assert(!replies[0].body.canFind("NESTED REPLY"));
    assert(!renderSemanticPlainText(result.regions[0].tree).canFind("ROOT REPLY"));
    auto unrelated = parseHtml(cast(const(ubyte)[])("<article><p>" ~ prose ~ "</p>" ~
        "<div itemscope itemtype='https://schema.org/Product'><div itemprop='comment' itemscope itemtype='https://schema.org/Comment'>" ~
        "<p>FOREIGN COMMENT belongs to a separate product scope and is not attached to this editorial article.</p></div></div></article>"));
    assert(unrelated.isParsed);
    auto negative = extractSemanticBlocks(unrelated.tree);
    assert(negative.regions.length == 1 && negative.regions[0].kind == SemanticRegionKind.article);
    assert(!renderSemanticPlainText(negative.regions[0].tree).canFind("FOREIGN COMMENT"));
}


unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    auto parsed = parseHtml(cast(const(ubyte)[])(
        "<article><p>The municipal library reopened after repairs and a public inspection. Residents will review new opening hours and services.</p></article>" ~
        "<div id='comments'><ol class='comment-list'><li class='comment' id='c1'><article class='comment-body'>" ~
        "<footer><cite class='fn'>Reader One</cite><time datetime='2026-01-01'>January 1</time></footer>" ~
        "<div class='comment-content'><p>ROOT REPLY The new opening hours are helpful for readers in this district.</p></div></article>" ~
        "<ol class='children'><li class='comment' id='c2'><article class='comment-body'><footer><cite class='fn'>Reader Two</cite></footer>" ~
        "<div class='comment-content'><p>NESTED REPLY I have asked the office to publish a printed timetable.</p></div></article></li></ol>" ~
        "</li></ol><form><button>LEAVE COMMENT</button></form></div>"));
    assert(parsed.isParsed);
    auto result = extractSemanticBlocks(parsed.tree);
    assert(result.regions.length == 2 && result.regions[1].replies.length == 2);
    auto replies = result.regions[1].replies;
    assert(replies[0].author == "Reader One" && replies[1].author == "Reader Two");
    assert(replies[0].timestamp == "2026-01-01" && replies[1].parentReply == 0);
    assert(!replies[0].body.canFind("Reader Two") && !replies[0].body.canFind("NESTED REPLY"));
    assert(!renderSemanticPlainText(result.regions[1].tree).canFind("LEAVE COMMENT"));
}

unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    string first = "<li id='one'><div class='comment-author'>Reader One</div><p>The repair timetable looks useful for the residents in this district.</p></li>";
    string second = "<li id='two' data-parent-id='one'><div class='comment-author'>Reader Two</div><p>I hope the town office will publish the timetable online.</p></li>";
    auto forum = parseHtml(cast(const(ubyte)[])("<main><h1>Road repairs</h1><ol class='messages'>" ~ first ~ second ~
        "</ol><aside>MEMBER DIRECTORY</aside></main>"));
    assert(forum.isParsed);
    auto result = extractSemanticBlocks(forum.tree);
    assert(result.regions.length == 1 && result.regions[0].kind == SemanticRegionKind.forum);
    assert(result.regions[0].replies.length == 2 && result.regions[0].replies[1].parentReply == 0);
    assert(result.regions[0].replies[1].author == "Reader Two");
    assert(!renderSemanticPlainText(result.regions[0].tree).canFind("MEMBER DIRECTORY"));
    auto labeled = parseHtml(cast(const(ubyte)[])("<article><p>The road repairs have finished after extensive drainage work. Engineers explained the remaining inspection steps during a meeting.</p></article>" ~
        "<section aria-label='Other language'><ul>" ~ first ~ second ~ "</ul></section>"));
    assert(labeled.isParsed);
    auto attached = extractSemanticBlocks(labeled.tree);
    assert(attached.regions.length == 2 && attached.regions[1].kind == SemanticRegionKind.discussion);
    assert(attached.regions[1].replies[1].parentReply == 0);
    auto ambiguous = parseHtml(cast(const(ubyte)[])("<section aria-label='Other language'><ul>" ~ first ~
        "<li id='two'><div class='comment-author'>Reader Two</div><p>Independent attributed item without any reply topology.</p></li></ul></section>"));
    assert(ambiguous.isParsed && extractSemanticBlocks(ambiguous.tree).abstained);
}

unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    auto parsed = parseHtml(cast(const(ubyte)[])(
        "<article><p>The municipal library reopened after repairs and a public inspection. Residents will review new opening hours and services.</p></article>" ~
        "<div id='comments'><div itemscope itemtype='https://schema.org/Comment'><p>ROOT REPLY I attended the public inspection and saw the library repairs.</p>" ~
        "<div itemscope itemtype='https://schema.org/Product'><b class='comment-author'>Foreign Name</b><div itemscope itemtype='https://schema.org/Comment'>" ~
        "<p>FOREIGN COMMENT This unrelated product review must not join the editorial discussion.</p></div></div></div></div>"));
    assert(parsed.isParsed);
    auto result = extractSemanticBlocks(parsed.tree);
    assert(result.regions.length == 2 && result.regions[1].replies.length == 1);
    assert(!result.regions[1].replies[0].author.length);
    assert(!result.regions[1].replies[0].body.canFind("FOREIGN COMMENT"));
}


unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    string head = "<article><p>The council met to schedule the public repairs and discussed the available budget for the library reopening.</p></article>" ~
        "<section id='comments'><div itemscope itemtype='https://schema.org/Comment'>";
    string body = "<p>The library workers confirmed the opening hours and invited residents to the public event.</p></div></section>";
    auto bad = parseHtml(cast(const(ubyte)[])(head ~
        "<div itemprop='author' itemscope itemtype='https://schema.org/Product'><span>FOREIGN PRODUCT</span></div>" ~ body));
    assert(bad.isParsed);
    auto wrong = extractSemanticBlocks(bad.tree).regions[1].replies[0];
    assert(!wrong.author.length && wrong.body.canFind("FOREIGN PRODUCT"));
    auto mixedType = parseHtml(cast(const(ubyte)[])(head ~
        "<div itemprop='author' itemscope itemtype='https://schema.org/Person https://schema.org/Product'>MIXED IDENTITY</div>" ~ body));
    assert(mixedType.isParsed);
    assert(!extractSemanticBlocks(mixedType.tree).regions[1].replies[0].author.length);
    auto person = parseHtml(cast(const(ubyte)[])(head ~
        "<span itemprop='author' itemscope itemtype='https://schema.org/Person'><span itemprop='name'>Reader One</span>" ~
        "<span itemprop='worksFor' itemscope itemtype='https://schema.org/Organization'><span itemprop='name'>FOREIGN EMPLOYER</span></span></span>" ~ body));
    assert(person.isParsed);
    auto scoped = extractSemanticBlocks(person.tree).regions[1].replies[0];
    assert(scoped.author == "Reader One" && scoped.body.canFind("FOREIGN EMPLOYER"));
    auto ambiguous = parseHtml(cast(const(ubyte)[])(head ~
        "<span itemprop='author' itemscope itemtype='https://schema.org/Person'>Reader One" ~
        "<span itemprop='worksFor' itemscope itemtype='https://schema.org/Organization'>FOREIGN EMPLOYER</span></span>" ~ body));
    assert(ambiguous.isParsed);
    assert(!extractSemanticBlocks(ambiguous.tree).regions[1].replies[0].author.length);
    auto untyped = parseHtml(cast(const(ubyte)[])(head ~
        "<div class='comment-author'><span itemprop='name'>Reader One</span>" ~
        "<span itemprop='worksFor' itemscope itemtype='https://schema.org/Organization'><span itemprop='name'>FOREIGN EMPLOYER</span></span></div>" ~ body));
    assert(untyped.isParsed);
    auto ownName = extractSemanticBlocks(untyped.tree).regions[1].replies[0];
    assert(ownName.author == "Reader One" && ownName.body.canFind("FOREIGN EMPLOYER"));
    auto untypedAmbiguous = parseHtml(cast(const(ubyte)[])(head ~
        "<div class='comment-author'>Reader One<span itemprop='worksFor' itemscope itemtype='https://schema.org/Organization'>FOREIGN EMPLOYER</span></div>" ~ body));
    assert(untypedAmbiguous.isParsed);
    assert(!extractSemanticBlocks(untypedAmbiguous.tree).regions[1].replies[0].author.length);
}


unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    string article = "<article><p>The city council met to review the timetable for repairs and discussed access to public buildings with residents.</p></article>";
    string head = article ~ "<div class='wp-block-comments'><ol class='wp-block-comment-template'><li class='comment' id='c1'>" ~
        "<div class='presentation'><div class='wp-block-comment-author-name'>Reader One</div>" ~
        "<div class='wp-block-comment-content'>";
    string tail = "</div></div></li></ol></div>";
    auto parsed = parseHtml(cast(const(ubyte)[])(head ~
        "<p>Beginning substantive material explains why a public meeting is useful.</p><div class='comment-text'>" ~
        "<p>Ending substantive material asks for additional details on the schedule.</p></div>" ~ tail));
    assert(parsed.isParsed);
    auto result = extractSemanticBlocks(parsed.tree);
    assert(result.regions.length == 2 && result.regions[1].replies.length == 1);
    auto reply = result.regions[1].replies[0];
    assert(reply.author == "Reader One" && reply.bodySource != size_t.max);
    assert(parsed.tree.nodes[reply.bodySource].name == "div");
    assert(reply.body.canFind("Beginning substantive material") && reply.body.canFind("Ending substantive material"));
    auto noComments = parseHtml(cast(const(ubyte)[])("<body class='no-comments'>" ~ article ~ "</body>"));
    assert(noComments.isParsed && extractSemanticBlocks(noComments.tree).regions.length == 1);
    auto precise = parseHtml(cast(const(ubyte)[])(article ~ "<section id='comments'><div class='comment' id='r'>" ~
        "<div class='comment-author'>Reader One says: <b class='fn'>Reader One</b></div>" ~
        "<div class='comment-content'><p>BODY REPLAY asks about the opening hours and the proposed timetable.</p></div></div></section>"));
    assert(precise.isParsed);
    auto exact = extractSemanticBlocks(precise.tree).regions[1].replies[0];
    assert(exact.author == "Reader One" && exact.bodySource == size_t.max);
    // The surrounding author label is not itself an accepted field; keep
    // it replayable rather than assume all sibling text is metadata.
    assert(exact.body.canFind("says:") && exact.body.canFind("BODY REPLAY asks"));
    auto separate = parseHtml(cast(const(ubyte)[])(article ~ "<section id='comments'><div class='comment' id='r'>" ~
        "<div class='comment-author'>Reader One</div><p>OTHER SUBSTANTIVE TEXT gives an independent explanation of the situation.</p>" ~
        "<div class='comment-content'><p>BODY REPLAY asks about the opening hours and the proposed timetable.</p></div></div></section>"));
    assert(separate.isParsed);
    auto complete = extractSemanticBlocks(separate.tree).regions[1].replies[0];
    assert(complete.bodySource == size_t.max && complete.body.canFind("OTHER SUBSTANTIVE TEXT") && complete.body.canFind("BODY REPLAY"));
    string nested = article ~ "<section id='comments'><div class='comment' id='r'><div class='comment-author'>Reader One</div>";
    foreach (i; 0 .. 65) nested ~= "<div class='comment-content'>";
    nested ~= "<p>Deeply nested substantive material must still remain in the source-owned reply.</p>";
    foreach (i; 0 .. 65) nested ~= "</div>";
    nested ~= "</div></section>";
    auto bounded = parseHtml(cast(const(ubyte)[])nested);
    assert(bounded.isParsed);
    auto capped = extractSemanticBlocks(bounded.tree).regions[1].replies[0];
    assert(capped.bodySource == size_t.max && capped.body.canFind("Deeply nested substantive material"));
}


unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    auto parsed = parseHtml(cast(const(ubyte)[])("<article><p>The council met to review proposed library repairs and published the public opening schedule.</p></article>" ~
        "<div id='comments'><ol class='comment-list'><li class='comment' id='c1'><article><header class='comment-header'>" ~
        "<p class='comment-author'><span class='comment-author-name'>Reader One</span> says:</p>" ~
        "<p class='comment-meta'><time datetime='2026-01-01'>January 1</time></p></header>" ~
        "<div class='comment-content'><p>BODY REPLAY will attend the opening at the library after the council meeting.</p>" ~
        "<p>On <time datetime='2026-01-03'>Saturday</time> we can discuss the books with neighbors.</p></div>" ~
        "</article></li></ol></div>"));
    assert(parsed.isParsed);
    auto result = extractSemanticBlocks(parsed.tree);
    assert(result.regions.length == 2 && result.regions[1].replies.length == 1);
    auto reply = result.regions[1].replies[0];
    assert(reply.author == "Reader One" && reply.timestamp == "2026-01-01");
    assert(reply.body.canFind("Saturday") && !reply.body.canFind("Reader One"));
    auto footer = parseHtml(cast(const(ubyte)[])("<article><p>The council met to review proposed library repairs and published the public opening schedule.</p></article>" ~
        "<div id='comments'><div class='comment' id='c2'><article class='comment-body'><footer class='comment-meta'>" ~
        "<div class='comment-author'><a href='/profile'><b class='fn'>Reader Two</b></a></div>" ~
        "<div class='comment-metadata'><a href='#c2'><time datetime='2026-01-02'>January 2</time></a></div></footer>" ~
        "<div class='comment-content'><p>BODY REPLAY asks whether the local library will provide new opening hours.</p></div></article></div></div>"));
    assert(footer.isParsed);
    auto second = extractSemanticBlocks(footer.tree).regions[1].replies[0];
    assert(second.author == "Reader Two" && second.timestamp == "2026-01-02");
    assert(second.body.canFind("BODY REPLAY") && !second.body.canFind("Reader Two"));
}


unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    string head = "<article><p>The council met to review the timetable for public repairs and discussed access to the library with residents.</p></article>" ~
        "<section id='comments'><div class='comment' id='r'><div class='comment-author'>Reader One</div>" ~
        "<div class='comment-content'><p>BODY REPLAY discusses the library repair proposal and asks about the meeting schedule.</p></div>";
    string tail = "</div></section>";
    auto shortText = parseHtml(cast(const(ubyte)[])(head ~ "<strong>Not true.</strong>" ~ tail));
    assert(shortText.isParsed);
    auto shortReply = extractSemanticBlocks(shortText.tree).regions[1].replies[0];
    assert(shortReply.bodySource == size_t.max && shortReply.body.canFind("Not true."));
    auto annotation = parseHtml(cast(const(ubyte)[])(head ~
        "<div class='message' id='annotation'><p>Independent unqualified nested annotation remains substantive content owned by this reply.</p></div>" ~ tail));
    assert(annotation.isParsed);
    auto thread = extractSemanticBlocks(annotation.tree).regions[1];
    assert(thread.replies.length == 1 && thread.replies[0].bodySource == size_t.max);
    assert(thread.replies[0].body.canFind("Independent unqualified nested annotation"));
    auto independentlyOwned = parseHtml(cast(const(ubyte)[])(head ~
        "<div class='replies'><div class='reply' id='r2'><div class='comment-author'>Reader Two</div>" ~
        "<div class='comment-content'><p>CHILD REPLY shares an independent observation about the repair proposal.</p></div></div></div>" ~ tail));
    assert(independentlyOwned.isParsed);
    auto separate = extractSemanticBlocks(independentlyOwned.tree).regions[1];
    assert(separate.replies.length == 2 && separate.replies[0].bodySource != size_t.max);
    assert(!separate.replies[0].body.canFind("CHILD REPLY"));
}


unittest {
    import effects.html_tree : parseHtml;
    import std.conv : to;
    string many = "<div>";
    foreach (i; 0 .. maxSemanticRegions + 1) many ~= "<article><h2><a href='/item-" ~ to!string(i) ~ "'>Item " ~
        to!string(i) ~ "</a></h2><p>A description of the available item and the times when it can be collected from the local distribution point.</p></article>";
    many ~= "</div>";
    auto cardPage = parseHtml(cast(const(ubyte)[])many);
    assert(cardPage.isParsed);
    auto result = extractSemanticBlocks(cardPage.tree);
    assert(!result.limitExceeded && result.abstained && !result.discussionEvidence);
    // A linked short story with supplied ArticleBody or typed editorial
    // scope is not a proven teaser merely because sibling links repeat.
    foreach (attributes; [" itemprop='articleBody'", " itemscope itemtype='https://schema.org/NewsArticle'"]) {
        string explicitArticles = "<main>";
        foreach (i; 0 .. maxSemanticRegions + 1) explicitArticles ~= "<article" ~ attributes ~
            "><h2><a href='/article-" ~ to!string(i) ~ "'>Article " ~ to!string(i) ~
            "</a></h2><p>The council published a substantive short civic announcement and explained the schedule for public consultation.</p></article>";
        explicitArticles ~= "</main>";
        auto explicitPage = parseHtml(cast(const(ubyte)[])explicitArticles);
        assert(explicitPage.isParsed && extractSemanticBlocks(explicitPage.tree).limitExceeded);
    }
    string independent = "<main>";
    foreach (i; 0 .. maxSemanticRegions + 1) independent ~= "<article><h1><a href='/article-" ~ to!string(i) ~ "'>Article " ~ to!string(i) ~ "</a></h1>" ~
        "<p>The council reviewed public testimony about the proposed repairs and announced a date for consultation.</p>" ~
        "<p>The office will provide a complete timetable for residents after collecting the relevant civil engineering reports.</p></article>";
    independent ~= "</main>";
    auto genuinelyMany = parseHtml(cast(const(ubyte)[])independent);
    assert(genuinelyMany.isParsed && extractSemanticBlocks(genuinelyMany.tree).limitExceeded);
    string sameDestination = "<main>";
    foreach (i; 0 .. maxSemanticRegions + 1) sameDestination ~= "<article><h2><a href='/same'>Item " ~
        to!string(i) ~ "</a></h2><p>Each item has enough prose to qualify, but the repeated link cannot corroborate distinct cards.</p></article>";
    sameDestination ~= "</main>";
    auto ambiguous = parseHtml(cast(const(ubyte)[])sameDestination);
    assert(ambiguous.isParsed && extractSemanticBlocks(ambiguous.tree).limitExceeded);
}


unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    string article = "<article><p>The council met to review the timetable for public repairs and discussed access to the library with residents.</p></article>";
    string body = "<div class='comment-content'><p>BODY REPLAY discusses repair proposals and asks about the opening schedule.</p></div></div></section>";
    auto inHeader = parseHtml(cast(const(ubyte)[])(article ~ "<section id='comments'><div class='comment' id='r'>" ~
        "<div class='comment-header'><div class='comment-author'>Reader One</div><strong>Correction: Not true.</strong></div>" ~ body));
    assert(inHeader.isParsed);
    auto corrected = extractSemanticBlocks(inHeader.tree).regions[1].replies[0];
    assert(corrected.author == "Reader One" && corrected.bodySource == size_t.max);
    assert(corrected.body.canFind("Correction: Not true."));
    auto inMeta = parseHtml(cast(const(ubyte)[])(article ~ "<section id='comments'><div class='comment' id='r'>" ~
        "<div class='comment-author'>Reader One</div><div class='comment-meta'><time datetime='2026-01-01'>January 1</time>" ~
        "<strong>Correction: Not true.</strong></div>" ~ body));
    assert(inMeta.isParsed);
    auto correctedTime = extractSemanticBlocks(inMeta.tree).regions[1].replies[0];
    assert(correctedTime.timestamp == "2026-01-01" && correctedTime.bodySource == size_t.max);
    assert(correctedTime.body.canFind("Correction: Not true."));
    auto action = parseHtml(cast(const(ubyte)[])(article ~ "<section id='comments'><div class='comment' id='r'>" ~
        "<div class='comment-author'>Reader One</div><div class='comment-actions'><a class='comment-reply-link' href='#r'>Reply</a></div>" ~ body));
    assert(action.isParsed);
    auto actualAction = extractSemanticBlocks(action.tree).regions[1].replies[0];
    assert(actualAction.bodySource != size_t.max && !actualAction.body.canFind("Reply"));
    auto actionText = parseHtml(cast(const(ubyte)[])(article ~ "<section id='comments'><div class='comment' id='r'>" ~
        "<div class='comment-author'>Reader One</div><div class='comment-actions'><strong>Correction: Not true.</strong></div>" ~ body));
    assert(actionText.isParsed);
    auto ambiguousAction = extractSemanticBlocks(actionText.tree).regions[1].replies[0];
    assert(ambiguousAction.bodySource == size_t.max && ambiguousAction.body.canFind("Correction: Not true."));
}

unittest {
    import effects.html_tree : parseHtml;

    // Convention tokens include camel-case spellings, but matching is
    // ASCII-insensitive on both operands. A prefix/suffix substring is
    // not a whole token and must not become an ownership marker.
    assert(hasToken("layout messageList selected", "messagelist"));
    assert(hasToken("layout messagelist selected", "messageList"));
    assert(!hasToken("not-messageList messageListLabel", "messageList"));

    enum page = `<ol class="messageList">
        <li class="message" id="post-a"><a class="username">Fixture A</a>
        <blockquote class="messageText">The first contributor explains the route and its timetable.</blockquote></li>
        <li class="message" id="post-b"><a class="username">Fixture B</a>
        <blockquote class="messageText">The second contributor asks about operating hours at weekends.</blockquote></li>
        </ol>`;
    auto parsed = parseHtml(cast(const(ubyte)[])page);
    assert(parsed.isParsed);
    auto facts = analyzeSemanticHtml(parsed.tree);
    auto result = extractDiscussionBlocks(parsed.tree, facts);
    assert(!result.abstained && result.regions.length == 1 && result.regions[0].replies.length == 2);
    assert(result.regions[0].replies[0].author == "Fixture A");
    assert(result.regions[0].replies[1].author == "Fixture B");
    assert(result.regions[0].replies[0].body == "The first contributor explains the route and its timetable.");
}

unittest {
    import effects.html_tree : parseHtml;

    // An independently marked comment collection remains owned on a
    // typed Blog/WebPage shell. A foreign Organization nested *inside*
    // the collection still cannot lend a purported reply to that owner.
    enum page = `<main itemscope itemtype="https://schema.org/Blog">
        <article><p>The editorial report describes the programme through several independently reported details.</p></article>
        <section class="comments"><ol class="comment-list">
        <li class="comment" itemscope itemtype="https://schema.org/Comment">
        <span itemprop="author">Fixture A</span><div itemprop="text">The reader describes the programme from the local perspective.</div></li>
        <li itemscope itemtype="https://schema.org/Organization">
        <div itemscope itemtype="https://schema.org/Comment"><p>This unrelated foreign scope must not become an owned reply.</p></div></li>
        </ol></section>
        </main>`;
    auto parsed = parseHtml(cast(const(ubyte)[])page);
    assert(parsed.isParsed);
    auto facts = analyzeSemanticHtml(parsed.tree);
    auto result = extractDiscussionBlocks(parsed.tree, facts);
    assert(result.regions.length == 1 && result.regions[0].replies.length == 1);
    assert(result.regions[0].replies[0].author == "Fixture A");
    assert(result.regions[0].replies[0].body == "The reader describes the programme from the local perspective.");
    import std.algorithm.searching : canFind;
    assert(!renderSemanticPlainText(result.regions[0].tree).canFind("foreign scope"));
}

unittest {
    import effects.html_tree : parseHtml;
    enum page = `<section class="comments">
        <div class="comment" id="reply-a"><div class="comment_content">
        <div class="username"><a href="/profile">Fixture A</a></div>
        <div class="content"><p>The resident requests more information about opening times.</p>
        <span class="username">A quoted username inside prose</span></div></div></div>
        <div class="comment" id="reply-b"><div class="comment_content">
        <div class="username">Fixture B</div>
        <div class="content">The second resident describes the bus service improvements.</div></div></div>
        </section>`;
    auto parsed = parseHtml(cast(const(ubyte)[]) page);
    auto facts = analyzeSemanticHtml(parsed.tree);
    auto result = extractDiscussionBlocks(parsed.tree, facts);
    assert(result.regions.length == 1 && result.regions[0].replies.length == 2);
    auto a = result.regions[0].replies[0];
    auto b = result.regions[0].replies[1];
    assert(a.author == "Fixture A" && b.author == "Fixture B");
    assert(b.body == "The second resident describes the bus service improvements.");
    import std.algorithm.searching : canFind;
    assert(a.body.canFind("A quoted username inside prose"));
}

unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;

    // The explicit body is incomplete because a short substantive
    // correction remains outside it. This conservative fallback must not
    // include independently identifiable interactive reply/permalink UI.
    // Preserve a similarly marked link inside substantive authored prose.
    enum page = `<section class="comments"><div class="comment" id="reply-a">
      <div class="comment-author">Fixture A</div>
      <div class="comment-content"><p>The resident discusses the meeting and asks
      about public access; <a class="comment-reply-link" href="/reference">an in-body reference</a>.</p></div>
      <div class="comment-actions"><strong>Correction: not true.</strong>
      <a class="comment-reply-link" href="#reply-a">INTERACTIVE REPLY CONTROL</a>
      <a class="comment-permalink" href="#reply-a">INTERACTIVE PERMALINK</a></div>
      </div></section>`;
    auto parsed = parseHtml(cast(const(ubyte)[])page);
    auto facts = analyzeSemanticHtml(parsed.tree);
    auto result = extractDiscussionBlocks(parsed.tree, facts);
    assert(result.regions.length == 1);
    auto reply = result.regions[0].replies[0];
    assert(reply.bodySource == size_t.max);
    assert(reply.body.canFind("Correction: not true.") && reply.body.canFind("in-body reference"));
    assert(!reply.body.canFind("INTERACTIVE"));
}

unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;

    // Distinct source-supplied IDs plus repeated explicit post roots and
    // body/author roles prove an otherwise unlabelled forum collection,
    // independent of component prefix/separator conventions.
    enum page = `<main><h1>Forum discussion</h1><div><form>
        <a id="bookmark-a"></a>
        <article class="uiComment" id="post-a">
          <aside class="uiComment_author"><h3 class="uiAuthorPane_author">Fixture A</h3><small>Member role</small></aside>
          <div class="uiComment_content"><p>The first contributor reports the results of a field measurement.</p></div>
        </article>
        <a id="bookmark-b"></a>
        <article class="uiComment" id="post-b">
          <aside class="uiComment_author"><h3 class="uiAuthorPane_author">Fixture B</h3></aside>
          <div class="uiComment_content"><p>The second contributor asks for the measurement timing details.</p></div>
        </article></form></div></main>`;
    auto parsed = parseHtml(cast(const(ubyte)[])page);
    auto facts = analyzeSemanticHtml(parsed.tree);
    auto result = extractDiscussionBlocks(parsed.tree, facts);
    assert(result.regions.length == 1 && result.regions[0].kind == SemanticRegionKind.forum);
    assert(result.regions[0].replies.length == 2);
    assert(result.regions[0].replies[0].author == "Fixture A");
    assert(result.regions[0].replies[1].author == "Fixture B");
    assert(result.regions[0].replies[0].body.canFind("field measurement"));
    // Ordinary article cards carrying title/body/date and distinct IDs
    // are not a forum solely because they repeat a similar layout.
    enum cards = `<main><div>
        <article class="card" id="story-a"><h2>Editorial story A</h2><p>Editorial body text describes an upcoming event.</p></article>
        <article class="card" id="story-b"><h2>Editorial story B</h2><p>Another independently authored editorial story.</p></article>
        </div></main>`;
    auto negative = parseHtml(cast(const(ubyte)[])cards);
    auto nf = analyzeSemanticHtml(negative.tree);
    assert(extractDiscussionBlocks(negative.tree, nf).regions.length == 0);
}

unittest {
    import effects.html_tree : parseHtml;
    // Nested replies may be siblings of the parent body inside one
    // source list-item wrapper. A comment's sibling nested list is not
    // a separate thread, and two candidate sibling parents are ambiguous.
    enum head = `<ul class="comments"><li><div class="comment" id="a">
        <span class="comment-author">Fixture A</span><div class="comment-content">The first contributor reports the results of the field measurement.</div></div>`;
    enum tail = `<ul class="comments"><li><div class="comment" id="b">
        <span class="comment-author">Fixture B</span><div class="comment-content">The second contributor asks for the measurement timing details.</div></div>
        </li></ul></li></ul>`;
    auto parsed = parseHtml(cast(const(ubyte)[])(head ~ tail));
    auto facts = analyzeSemanticHtml(parsed.tree);
    auto result = extractDiscussionBlocks(parsed.tree, facts);
    assert(result.regions.length == 1 && result.regions[0].replies.length == 2);
    assert(result.regions[0].replies[0].parentReply == size_t.max &&
        result.regions[0].replies[1].parentReply == 0);
    enum sibling = `<div class="comment" id="c"><span class="comment-author">Fixture C</span>
        <div class="comment-content">A third potential parent provides a different independent observation.</div></div>`;
    auto ambiguous = parseHtml(cast(const(ubyte)[])(head ~ sibling ~ tail));
    auto af = analyzeSemanticHtml(ambiguous.tree);
    auto ar = extractDiscussionBlocks(ambiguous.tree, af);
    assert(ar.regions.length == 1 && ar.regions[0].replies.length == 3);
    assert(ar.regions[0].replies[2].parentReply == size_t.max);
}

unittest {
    import effects.html_tree : parseHtml;
    // Short corrections can be the complete authored reply. A source
    // Comment type or independently supplied body and author provides
    // stronger evidence than an arbitrary minimum text length.
    foreach (page; [
        `<ol class="comments"><li itemscope itemtype="https://schema.org/Comment"><p itemprop="text">Not true.</p></li></ol>`,
        `<ol class="comments"><li class="comment" id="fixture"><span class="comment-author">A</span><div class="comment-content">Not true.</div></li></ol>`,
        `<ol class="comments"><li class="comment" id="fixture"><a class="comment-author" href="/author">A Long Display Name</a>
            <time datetime="2026-01-01">January 1</time><a class="comment-permalink" href="#fixture">Comment Permalink</a>
            <div class="comment-content">Not true.</div></li></ol>`
    ]) {
        auto parsed = parseHtml(cast(const(ubyte)[])page);
        auto facts = analyzeSemanticHtml(parsed.tree);
        auto result = extractDiscussionBlocks(parsed.tree, facts);
        assert(result.regions.length == 1 && result.regions[0].replies.length == 1);
        assert(result.regions[0].replies[0].body == "Not true.");
    }
    auto form = parseHtml(cast(const(ubyte)[])`<section class="comments"><form>
        <div class="comment">Name:</div><button>Submit</button></form></section>`);
    auto ff = analyzeSemanticHtml(form.tree);
    assert(extractDiscussionBlocks(form.tree, ff).regions.length == 0);
}

unittest {
    import effects.html_tree : parseHtml;
    // The authored display name is a unique source-owned profile anchor,
    // not all visible byline contents including a machine time. An
    // unrelated second profile/control link makes the field ambiguous.
    enum head = `<section class="comments"><div class="comment" id="a"><div class="byline"><span>
        <a href="/author" aria-hidden="true"><img class="avatar" src="/avatar"></a><a href="/author">Fixture A</a>
        <a href="#a"><time datetime="2026-01-01">January 1</time></a>`;
    enum tail = `</span></div><div class="comment-content">The contributor describes the relevant measurement.</div></div></section>`;
    foreach (extra; ["", `<a href="/other">Unrelated account</a>`]) {
        auto parsed = parseHtml(cast(const(ubyte)[])(head ~ extra ~ tail));
        auto facts = analyzeSemanticHtml(parsed.tree);
        auto result = extractDiscussionBlocks(parsed.tree, facts);
        assert(result.regions.length == 1);
        assert(result.regions[0].replies[0].author == (extra.length ? null : "Fixture A"));
        assert(result.regions[0].replies[0].timestamp == "2026-01-01");
    }
    // Duplicate responsive display-name fields agree after separating
    // source display-name children from punctuation-only badges.
    enum responsive = `<div class="forum-thread"><article class="forum-post" id="post-a">
        <h3 class="uiAuthorPane_author"><a href="/a">Fixture A</a><span>★</span></h3>
        <h3 class="uiAuthorPane_author"><strong>Fixture A</strong></h3>
        <div class="forum-post-content">The first contributor describes the relevant measurement.</div>
        </article></div>`;
    auto parsed = parseHtml(cast(const(ubyte)[])responsive);
    auto facts = analyzeSemanticHtml(parsed.tree);
    auto result = extractDiscussionBlocks(parsed.tree, facts);
    assert(result.regions.length == 1 && result.regions[0].replies[0].author == "Fixture A");
}

unittest {
    import effects.html_tree : parseHtml;
    // The explicit machine posting timestamp can be in a source-owned
    // attribution list; an in-body event date remains substantive prose.
    enum page = `<section class="forum-thread"><article class="forum-post" id="a">
        <div class="message-user"><a class="username" href="/u">Fixture A</a></div>
        <div class="ui_messageContent"><header class="message-attribution">
        <ul class="message-attribution-main"><li><a href="#a"><time datetime="2026-01-01">January 1</time></a></li></ul>
        <span>Unclassified header detail</span></header><div class="message-content"><p>The contributor describes the
        event held <time datetime="2024-04-03">on April 3</time> and its consequences.</p></div></div>
        </article></section>`;
    auto parsed = parseHtml(cast(const(ubyte)[])page);
    auto facts = analyzeSemanticHtml(parsed.tree);
    auto result = extractDiscussionBlocks(parsed.tree, facts);
    assert(result.regions.length == 1 && result.regions[0].replies.length == 1);
    assert(result.regions[0].replies[0].timestamp == "2026-01-01");
    import std.algorithm.searching : canFind;
    assert(result.regions[0].replies[0].body.canFind("April 3"));
}

unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    // A modified timestamp is not initial publication. It must not
    // become the reply's timestamp or conflict with explicit publication.
    // Literal modification details remain in the owned contribution.
    enum published = `<time itemprop="datePublished" datetime="2026-01-01">Published Jan 1</time>`;
    enum modified = `<time itemprop="dateModified" datetime="2026-01-03">Edited Jan 3</time>`;
    foreach (attribution; [modified, published ~ modified, modified ~ published,
            `<span itemprop="dateModified"><time datetime="2026-01-03">Edited Jan 3</time></span>` ~ published]) {
        enum start = `<section class="comments"><article class="comment" id="a">
            <div class="comment-author">Fixture Reader</div><div class="comment-meta">`;
        enum finish = `</div><div class="comment-content">A resident describes the programme and local bus timetable.</div>
            </article></section>`;
        auto parsed = parseHtml(cast(const(ubyte)[])(start ~ attribution ~ finish));
        auto facts = analyzeSemanticHtml(parsed.tree);
        auto result = extractDiscussionBlocks(parsed.tree, facts);
        assert(result.regions.length == 1 && result.regions[0].replies.length == 1);
        auto reply = result.regions[0].replies[0];
        assert(reply.timestamp == (attribution.canFind("datePublished") ? "2026-01-01" : null));
        assert(reply.body.canFind("Edited Jan 3"));
    }
    // The named-attribution-header exception must apply to initial
    // publication only, not its adjacent dateModified field.
    enum header = `<section class="forum-thread"><article class="forum-post" id="a">
        <div class="message-user"><a class="username" href="/u">Fixture Reader</a></div>
        <div class="ui_messageContent"><header class="message-attribution">
        <ul class="message-attribution-main"><li>` ~ published ~ modified ~ `</li></ul>
        </header><div class="message-content">The reader describes an independent local observation.</div></div>
        </article></section>`;
    auto parsed = parseHtml(cast(const(ubyte)[])header);
    auto facts = analyzeSemanticHtml(parsed.tree);
    auto result = extractDiscussionBlocks(parsed.tree, facts);
    auto reply = result.regions[0].replies[0];
    assert(reply.timestamp == "2026-01-01");
    assert(reply.body.canFind("Edited Jan 3"));
}

unittest {
    import effects.html_tree : parseHtml;
    // For an inferred sibling-parent relationship, any supplied but
    // unresolved/malformed/self/forward explicit ID makes the parent
    // ambiguous. Absence of explicit evidence or agreement is allowed.
    enum head = `<ul class="comments"><li><div class="comment" id="a">
        <span class="comment-author">Fixture A</span><div class="comment-content">The first contributor reports the results of a field measurement.</div></div>
        <ul class="comments"><li><div class="comment" id="b"`;
    enum tail = `><span class="comment-author">Fixture B</span><div class="comment-content">The second contributor asks for the measurement timing details.</div></div></li></ul></li>
        <li><div class="comment" id="c"><span class="comment-author">Fixture C</span><div class="comment-content">A later contributor reports independent results.</div></div></li></ul>`;
    foreach (i, attr; ["", ` data-parent-id="a"`, ` data-parent-id="missing"`,
            ` data-parent-id="b"`, ` data-parent-id="c"`, ` data-parent-id=""`]) {
        auto parsed = parseHtml(cast(const(ubyte)[])(head ~ attr ~ tail));
        auto facts = analyzeSemanticHtml(parsed.tree);
        auto result = extractDiscussionBlocks(parsed.tree, facts);
        assert(result.regions.length == 1 && result.regions[0].replies.length == 3);
        auto replies = result.regions[0].replies;
        assert(replies[1].sourceRoot > replies[0].sourceRoot &&
            replies[2].sourceRoot > replies[1].sourceRoot);
        assert(replies[1].parentReply == (i < 2 ? 0 : size_t.max));
    }
}

unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    // Legacy source date links are adjacent to, not part of, the prose.
    // The label must be in the same accepted author field; a similarly
    // named in-body element or foreign permalink must remain visible.
    enum head = `<section id="comments"><li class="comment" id="r"><article class="comment-body">
        <footer class="comment-meta"><div class="comment-author"><cite class="fn">Fixture A</cite><span class="says">says:</span></div>
        <div class="commentmetadata"><a href="#r">January 3, 2026</a></div></footer>
        <div class="comment-content">The reader verifies the field observation and reports the measured result.</div>`;
    foreach (i, suffix; ["", `<div class="comment-meta"><a href="#different">A different source's correction.</a></div>`,
            `<div class="comment-meta"><a href="#r">A different source's correction.</a></div>`,
            `<div class="comment-meta"><a href="https://foreign.invalid/#r">A different source's correction.</a></div>`]) {
        auto parsed = parseHtml(cast(const(ubyte)[])(head ~ suffix ~ "</article></li></section>"));
        auto facts = analyzeSemanticHtml(parsed.tree);
        auto result = extractDiscussionBlocks(parsed.tree, facts);
        assert(result.regions.length == 1 && result.regions[0].replies.length == 1);
        const ref reply = result.regions[0].replies[0];
        assert(reply.author == "Fixture A");
        assert(reply.timestamp.length == 0); // never invent time semantics
        assert(!reply.body.canFind("January 3") && !reply.body.canFind("says:"));
        assert(reply.body.canFind("field observation"));
        if (i) assert(reply.body.canFind("A different source's correction."));
    }
}

unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    enum body = "The reader verifies the local observation and reports a measured result.";
    enum head = `<section id="comments"><div class="comment" id="r"><div class="comment_content">
        <div class="username"><a href="/profile">Fixture A</a></div>
        <div class="date">January 3, 2026</div>
        <div class="content">` ~ body ~ `<span class="rating">An in-body rating discussion.</span></div>
        <div class="rating"><strong>Rating:</strong> 4 Votes</div>`;
    foreach (i, suffix; ["", `<div class="rating"><p>The accompanying rating has a substantive written explanation.</p></div>`,
            `<div class="date">Correction: 2 people died.</div><div class="rating"><strong>Correction:</strong> 4 people objected.</div>`]) {
        auto parsed = parseHtml(cast(const(ubyte)[])(head ~ suffix ~ "</div></div></section>"));
        auto facts = analyzeSemanticHtml(parsed.tree);
        auto result = extractDiscussionBlocks(parsed.tree, facts);
        assert(result.regions.length == 1 && result.regions[0].replies.length == 1);
        const ref reply = result.regions[0].replies[0];
        assert(reply.author == "Fixture A");
        assert(reply.timestamp.length == 0);
        assert(reply.body.canFind(body) && reply.body.canFind("An in-body rating discussion."));
        assert(!reply.body.canFind("January 3") && !reply.body.canFind("4 Votes"));
        if (i == 1) assert(reply.body.canFind("substantive written explanation"));
        if (i == 2) assert(reply.body.canFind("Correction: 2 people died.") &&
            reply.body.canFind("4 people objected."));
    }
}

unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    enum root = `<div itemscope itemtype="https://schema.org/DiscussionForumPosting">
        <h1>Field observation discussion</h1>
        <div id="starter"><header><span itemprop="author" itemscope itemtype="https://schema.org/Person">
        <span itemprop="name">Fixture A</span></span><time datetime="2026-01-02">January 2</time></header>
        <div itemprop="text"><p>The initiating resident describes a local field measurement in detail.</p></div></div>
        <div id="reply" itemscope itemtype="https://schema.org/Comment" itemprop="comment">
        <span itemprop="author">Fixture B</span><time itemprop="datePublished" datetime="2026-01-03">January 3</time>
        <div itemprop="text"><p>The second resident requests further details about the reported measurement.</p></div></div></div>`;
    auto parsed = parseHtml(cast(const(ubyte)[])root);
    auto facts = analyzeSemanticHtml(parsed.tree);
    auto result = extractDiscussionBlocks(parsed.tree, facts);
    assert(result.regions.length == 1 && result.regions[0].kind == SemanticRegionKind.forum);
    auto replies = result.regions[0].replies;
    assert(replies.length == 2);
    assert(replies[0].author == "Fixture A" && replies[0].timestamp == "2026-01-02" &&
        replies[0].body.canFind("initiating resident") && replies[0].parentReply == size_t.max);
    assert(replies[1].author == "Fixture B" && replies[1].body.canFind("second resident"));
    // A mixed foreign typed container or an unrelated article may not
    // lend independent starter ownership.
    import std.string : replace;
    auto foreign = parseHtml(cast(const(ubyte)[])root.replace("DiscussionForumPosting", "DiscussionForumPosting https://schema.org/NewsArticle"));
    auto ff = analyzeSemanticHtml(foreign.tree);
    auto excluded = extractDiscussionBlocks(foreign.tree, ff);
    if (excluded.regions.length)
        foreach (ref reply; excluded.regions[0].replies) assert(reply.author != "Fixture A");
}

unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    enum start = `<div id="starter"><header><span itemprop="author" itemscope itemtype="https://schema.org/Person">
        <span itemprop="name">Fixture A</span></span><time datetime="2026-01-02">January 2</time></header>
        <div itemprop="text"><p>The initiating resident asks how to verify a local field measurement.</p></div></div>`;
    enum answer = `<div id="answer" itemscope itemtype="https://schema.org/Answer" itemprop="suggestedAnswer">
        <header><span itemprop="author" itemscope itemtype="https://schema.org/Person"><span itemprop="name">Fixture B</span></span>
        <time itemprop="datePublished" datetime="2026-01-03">January 3</time></header>
        <div itemprop="text"><p>The second resident describes an independent way to verify the measurement.</p></div></div>`;
    enum root = `<div itemscope itemtype="https://schema.org/QAPage"><div itemprop="mainEntity" itemscope itemtype="https://schema.org/Question">
        <h1>Field observation question</h1>` ~ start ~ answer ~ "</div></div>";
    auto parsed = parseHtml(cast(const(ubyte)[])root);
    auto facts = analyzeSemanticHtml(parsed.tree);
    auto result = extractDiscussionBlocks(parsed.tree, facts);
    assert(result.regions.length == 1 && result.regions[0].kind == SemanticRegionKind.forum);
    auto replies = result.regions[0].replies;
    assert(replies.length == 2 && replies[0].author == "Fixture A" && replies[1].author == "Fixture B");
    assert(replies[0].timestamp == "2026-01-02" && replies[1].timestamp == "2026-01-03");
    assert(replies[0].body.canFind("initiating resident") && replies[1].body.canFind("second resident"));
    // Schema Question/Answer without real post ownership is not a forum:
    // FAQPage, mixed Question scope, editorial nesting, and missing attribution.
    import std.string : replace;
    foreach (negative; [root.replace("QAPage", "FAQPage"),
            root.replace("Question", "Question https://schema.org/NewsArticle"),
            `<article itemscope itemtype="https://schema.org/NewsArticle">` ~ root ~ "</article>",
            `<div itemscope itemtype="https://schema.org/Product">` ~ root ~ "</div>",
            root.replace("datetime=", "data-date=")]) {
        auto source = parseHtml(cast(const(ubyte)[])negative);
        auto nf = analyzeSemanticHtml(source.tree);
        assert(extractDiscussionBlocks(source.tree, nf).regions.length == 0);
    }
}

unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    enum root = `<div itemscope itemtype="https://schema.org/DiscussionForumPosting">
        <div id="starter"><header><span itemprop="author" itemscope itemtype="https://schema.org/Person">
        <span itemprop="name">Fixture A</span></span><time datetime="2026-01-02">January 2</time>
        <span itemprop="position">17</span></header>
        <div itemprop="text"><p>The resident describes a field measurement at position <span itemprop="position">42</span>.</p></div>
        <div itemprop="interactionStatistic" itemscope itemtype="https://schema.org/InteractionCounter">
        <meta itemprop="interactionType" content="https://schema.org/LikeAction">
        <meta itemprop="userInteractionCount" content="3"><span>3 Likes</span></div></div></div>`;
    auto parsed = parseHtml(cast(const(ubyte)[])root);
    auto facts = analyzeSemanticHtml(parsed.tree);
    auto result = extractDiscussionBlocks(parsed.tree, facts);
    assert(result.regions.length == 1 && result.regions[0].replies.length == 1);
    const ref reply = result.regions[0].replies[0];
    assert(reply.author == "Fixture A" && reply.timestamp == "2026-01-02");
    assert(reply.body == "The resident describes a field measurement at position 42.");
    // Reader-facing region retains separately typed metadata.
    assert(renderSemanticPlainText(result.regions[0].tree).canFind("3 Likes"));
    import std.string : replace;
    auto ambiguous = parseHtml(cast(const(ubyte)[])root.replace("userInteractionCount", "untypedCount"));
    auto af = analyzeSemanticHtml(ambiguous.tree);
    auto ar = extractDiscussionBlocks(ambiguous.tree, af);
    assert(ar.regions[0].replies[0].body.canFind("3 Likes"));
    auto correction = parseHtml(cast(const(ubyte)[])root.replace("3 Likes", "Correction: 3 events were omitted."));
    auto cf = analyzeSemanticHtml(correction.tree);
    auto cr = extractDiscussionBlocks(correction.tree, cf);
    assert(cr.regions[0].replies[0].body.canFind("Correction: 3 events were omitted."));
    foreach (bad; [root.replace("LikeAction", "NewsArticle"),
            root.replace("LikeAction", "VoteAction"),
            root.replace("LikeAction", "LikeAction https://schema.org/VoteAction"),
            root.replace(`<meta itemprop="userInteractionCount"`,
                `<meta itemprop="interactionType" content="https://schema.org/LikeAction"><meta itemprop="userInteractionCount"`)]) {
        auto wrong = parseHtml(cast(const(ubyte)[])bad);
        auto wf = analyzeSemanticHtml(wrong.tree);
        auto wr = extractDiscussionBlocks(wrong.tree, wf);
        assert(wr.regions[0].replies[0].body.canFind("3 Likes"));
    }
}

unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    auto parsed = parseHtml(cast(const(ubyte)[])`<section id="comments"><li class="comment" id="r"><article class="comment-body">
        <footer class="comment-meta"><div class="comment-author"><cite class="fn">Fixture A</cite><span class="says">Correction: not true.</span></div></footer>
        <div class="comment-content">The reader verifies the field observation and reports the measured result.</div></article></li></section>`);
    auto facts = analyzeSemanticHtml(parsed.tree);
    auto result = extractDiscussionBlocks(parsed.tree, facts);
    assert(result.regions[0].replies[0].body.canFind("Correction: not true."));
}

unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    string post(string id, string author, string link, string text) {
        return `<div class="post" id="` ~ id ~ `"><div class="inner">
            <dl class="postprofile"><dt><a class="username" href="` ~ link ~ `">` ~ author ~ `</a></dt>
            <dd>Profile posts 12</dd></dl><div class="postbody"><div>
            <p class="author"><strong><a class="username" href="` ~ link ~ `">` ~ author ~ `</a></strong>
            <time datetime="2026-01-02">January 2</time></p>
            <div class="content"><p>` ~ text ~ `</p></div></div></div></div></div>`;
    }
    auto a = post("p1", "Fixture A", "/a", "The initiating resident reports a measured field observation.");
    auto b = post("p2", "Fixture B", "/b", "The second resident discusses the independent measurement.");
    enum start = `<main><h2 class="topic-title">Independent observation thread</h2>`;
    auto parsed = parseHtml(cast(const(ubyte)[])(start ~ a ~ b ~ "</main>"));
    auto facts = analyzeSemanticHtml(parsed.tree);
    auto result = extractDiscussionBlocks(parsed.tree, facts);
    assert(result.regions.length == 1 && result.regions[0].kind == SemanticRegionKind.forum);
    auto replies = result.regions[0].replies;
    assert(replies.length == 2);
    assert(replies[0].author == "Fixture A" && replies[1].author == "Fixture B");
    assert(replies[0].timestamp == "2026-01-02" && replies[1].timestamp == "2026-01-02");
    assert(replies[0].body.canFind("initiating resident") && replies[1].body.canFind("second resident"));
    // Source profile/author identity mismatch, no topic boundary, or an
    // independently editorial sibling must not turn a generic post list
    // into a forum or remove the article's region.
    import std.string : replace;
    foreach (negative; [start ~ a ~ b.replace(`href="/b">Fixture B</a></strong>`, `href="/foreign">Fixture B</a></strong>`) ~ "</main>",
            "<main>" ~ a ~ b ~ "</main>",
            start ~ `<article><p>Independent editorial material should stay in the article selector.</p></article>` ~ a ~ b ~ "</main>"]) {
        auto source = parseHtml(cast(const(ubyte)[])negative);
        auto nf = analyzeSemanticHtml(source.tree);
        assert(extractDiscussionBlocks(source.tree, nf).regions.length == 0);
    }
}


unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    enum content = `<section id="comments"><div class="comment" id="r">
        <div class="comment-author">Fixture A</div>
        <div class="comment-meta"><a href="#r">January 3, 2026</a></div>
        <div class="comment-content">The resident describes a measured field observation.</div></div></section>`;
    import std.string : replace;
    foreach (negative; [
            `<head><base href="https://foreign.invalid/"></head>` ~ content,
            `<div id="r">Another node owning the same ID.</div>` ~ content,
            content.replace("January 3, 2026", "2026-99-99"),
            content.replace("January 3, 2026", "January 3, 2026 at 99:99")]) {
        auto parsed = parseHtml(cast(const(ubyte)[])negative);
        auto facts = analyzeSemanticHtml(parsed.tree);
        auto result = extractDiscussionBlocks(parsed.tree, facts);
        assert(result.regions.length == 1 && result.regions[0].replies.length == 1);
        const ref reply = result.regions[0].replies[0];
        assert(reply.body.canFind("January 3, 2026") || reply.body.canFind("2026-99-99"));
    }
    assert(explicitDateLabel("February 29, 2024 at 11:59 pm"));
    assert(!explicitDateLabel("February 29, 2025") && !explicitDateLabel("2026-01-01 at 13:00 pm"));
}

unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    enum body = `<div class="comment_text"><p>See <a href="/independent-source">the independent long reference describing the full measurement procedures and observed results</a>.</p></div>`;
    enum attribution = `<div class="byline"><a rel="author" href="/a">Fixture A</a><time datetime="2026-01-02">Jan 2</time></div>`;
    enum head = `<section id="comments"><div class="comment" id="r">`;
    auto parsed = parseHtml(cast(const(ubyte)[])(head ~ attribution ~ body ~ "</div></section>"));
    auto facts = analyzeSemanticHtml(parsed.tree);
    auto result = extractDiscussionBlocks(parsed.tree, facts);
    assert(result.regions.length == 1 && result.regions[0].replies.length == 1);
    const ref reply = result.regions[0].replies[0];
    assert(reply.author == "Fixture A" && reply.timestamp == "2026-01-02");
    assert(reply.body.canFind("independent long reference"));
    // The same link-heavy unowned card with no independent attribution
    // time, or a time inside authored prose, remains unqualified.
    foreach (negative; [head ~ `<div class="byline"><a rel="author" href="/a">Fixture A</a></div>` ~ body ~ "</div></section>",
            head ~ `<div class="byline"><a rel="author" href="/a">Fixture A</a></div>` ~
            `<div class="comment_text"><p><time datetime="2026-01-02">Jan 2</time> <a href="/long">the independent long reference describing the full measurement procedures and observed results</a></p></div></div></section>`]) {
        auto source = parseHtml(cast(const(ubyte)[])negative);
        auto nf = analyzeSemanticHtml(source.tree);
        assert(extractDiscussionBlocks(source.tree, nf).regions.length == 0);
    }
}

unittest {
    import effects.html_tree : parseHtml;
    enum open = `<section id="comments"><div class="comment" id="a">
        <div class="comment-author">Fixture A</div><div class="comment-content">The first resident reports a measured field observation.</div>
        <div class="replies"><div class="comment" id="b"`;
    enum close = `><div class="comment-author">Fixture B</div><div class="comment-content">The second resident describes independent verification.</div></div></div></div>
        <div class="comment" id="c"><div class="comment-author">Fixture C</div><div class="comment-content">Another resident reports a later result.</div></div></section>`;
    // Even DOM-contained replies must abstain on explicitly contradictory
    // parent evidence; known valid backward references and absence retain
    // the structurally established parent.
    foreach (i, attr; ["", ` data-parent-id="a"`, ` data-parent-id="missing"`,
            ` data-parent-id="b"`, ` data-parent-id="c"`, ` data-parent-id=""`]) {
        auto parsed = parseHtml(cast(const(ubyte)[])(open ~ attr ~ close));
        auto facts = analyzeSemanticHtml(parsed.tree);
        auto result = extractDiscussionBlocks(parsed.tree, facts);
        assert(result.regions.length == 1 && result.regions[0].replies.length == 3);
        assert(result.regions[0].replies[1].parentReply == (i < 2 ? 0 : size_t.max));
    }
}

unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    string post(string id, string author, string text) {
        return `<div class="windowbg"><div class="post_wrapper"><div class="poster"><h4><a href="/profile">` ~ author ~ `</a></h4></div>
            <div class="postarea"><div class="flow_hidden"><div class="keyinfo"><h5>Topic reply</h5>
            <div class="smalltext">Visible literal posting date</div></div></div>
            <div class="post"><div class="inner" id="` ~ id ~ `"><p>` ~ text ~
            `</p><time datetime="2026-02-03">An inline event date</time></div></div></div></div></div>`;
    }
    auto a = post("m1", "Fixture A", "The first resident reports a measured field observation.");
    auto b = post("m2", "Fixture B", "The second resident discusses independent verification.");
    enum start = `<form id="quickModForm" method="post">`;
    auto parsed = parseHtml(cast(const(ubyte)[])(start ~ a ~ b ~ "</form>"));
    auto facts = analyzeSemanticHtml(parsed.tree);
    auto result = extractDiscussionBlocks(parsed.tree, facts);
    assert(result.regions.length == 1 && result.regions[0].kind == SemanticRegionKind.forum);
    auto replies = result.regions[0].replies;
    assert(replies.length == 2 && replies[0].author == "Fixture A" && replies[1].author == "Fixture B");
    assert(replies[0].timestamp.length == 0 && replies[1].timestamp.length == 0);
    assert(replies[0].body.canFind("first resident") && replies[1].body.canFind("second resident"));
    // No forum from a comment entry form, one post, duplicate IDs, or
    // unrelated editorial sibling inside the moderation form.
    foreach (negative; [`<form id="comments"><textarea></textarea></form>`, start ~ a ~ "</form>",
            start ~ a ~ a ~ "</form>",
            start ~ a ~ b ~ "<article>Unrelated editorial text.</article></form>"]) {
        auto source = parseHtml(cast(const(ubyte)[])negative);
        auto nf = analyzeSemanticHtml(source.tree);
        assert(extractDiscussionBlocks(source.tree, nf).regions.length == 0);
    }
}
