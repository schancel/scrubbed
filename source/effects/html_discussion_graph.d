/// Versioned, additive evidence graph over source-owned discussion regions.
/// No stage/wire registration here. The existing region extractor decides
/// ownership; this graph makes identity, provenance and explicit date roles
/// separately inspectable without changing the existing reply projection.
module effects.html_discussion_graph;

import effects.html_tree : HtmlTree, HtmlNode, HtmlNodeKind, maxNodes, maxDepth;
import effects.html_semantic_features : SemanticAnalysis, SemanticNodeFlag, analyzeSemanticHtml;
import std.uni : isWhite, isControl;
import std.utf : decode, encode, UseReplacementDchar;
import effects.html_semantic_blocks : SemanticExtraction, SemanticReply, SemanticRegion, SemanticRegionKind, extractDiscussionBlocks, extractDiscussionBlocksArchitectureFromFacts, maxSemanticReplies,
    maxSemanticReplyFieldBytes, maxSemanticReplyBodyBytes, maxSemanticReplyAggregateBytes;

enum string discussionGraphVersion = "scrubbed.discussion-graph.v1";
enum size_t discussionNoSource = size_t.max;
enum size_t maxUnassignedContextBlocks = 16;
enum size_t maxUnassignedContextTextBytes = 2048;
enum size_t maxUnassignedContextAggregateBytes = 4096;
enum size_t maxUnassignedContextNodes = 512;
enum DiscussionParentEvidence : ubyte { unknown, explicitId, retainedStructure }
enum DiscussionFieldState : ubyte { unknown, present, conflicting }

struct DiscussionUnassignedContextV1 {
    size_t sourceRoot;
    size_t sourceSubtreeEnd;
    string text;
    size_t[] sourceNodes;
}

struct DiscussionFieldV1 {
    string value;
    size_t sourceNode = discussionNoSource;
    DiscussionFieldState state;
}

struct DiscussionVertexV1 {
    size_t sourceRoot;
    string sourceId; // unique in this source, never reinterpreted as a durable global ID
    size_t parentOrdinal = discussionNoSource;
    DiscussionParentEvidence parentEvidence;
    DiscussionFieldV1 author;
    DiscussionFieldV1 posted;
    DiscussionFieldV1 modified;
    string body;
    size_t bodySource = discussionNoSource; // explicit retained body root, when known
    size_t[] ownedNodes; // retained source nodes only; not an assertion each is in body text
    // Explicit nonrendered source metadata nodes are separately
    // typed evidence. They may also be in ownedNodes when the region
    // retained the metadata element (not its rendered text).
    size_t[] explicitMetadataNodes;
    // An explicit body projection is independent of the conservative
    // legacy replay body. Non-body retained text is preserved, even when
    // it looks like author or control metadata; no destructive filtering.
    string explicitBody;
    size_t explicitBodySource = discussionNoSource;
    string outsideBodyText;
}

struct DiscussionGraphV1 {
    bool valid;
    size_t sourceRoot = discussionNoSource;
    DiscussionVertexV1[] vertices;
    size_t explicitEditorialOwner = discussionNoSource; // only independently proved detached association
    DiscussionUnassignedContextV1[] unassignedContext; // bounded, unknown-authority non-reply context outside root
}

private string uniqueAttribute(const ref HtmlNode node, string name, out bool repeated) pure {
    string value;
    bool seen;
    foreach (ref const attr; node.attributes) if (attr.name == name) {
        if (seen) { repeated = true; return null; }
        seen = true;
        value = attr.value;
    }
    return value;
}

private bool hasAttribute(const ref HtmlNode node, string name) pure {
    foreach (ref const attr; node.attributes) if (attr.name == name) return true;
    return false;
}


private bool sameToken(string value, string expected) pure nothrow @nogc {
    if (value.length != expected.length) return false;
    char fold(char c) pure nothrow @nogc { return c >= 'A' && c <= 'Z' ? cast(char)(c+('a'-'A')) : c; }
    foreach (i,c; value) if (fold(c) != fold(expected[i])) return false;
    return true;
}

private bool containsToken(string value, string expected) pure nothrow @nogc {
    size_t i;
    while (i < value.length) {
        while (i < value.length && value[i] <= ' ') ++i;
        size_t j = i;
        while (j < value.length && value[j] > ' ') ++j;
        if (sameToken(value[i..j],expected)) return true;
        i = j;
    }
    return false;
}
private bool namedRole(const ref HtmlNode node, string expected) pure {
    foreach (name; ["class","id"]) {
        bool dup;
        auto value = uniqueAttribute(node, name, dup);
        if (!dup && containsToken(value, expected)) return true;
    }
    return false;
}

private size_t countExactToken(string value, string expected) pure nothrow @nogc {
    size_t count;
    size_t i;
    while (i < value.length) {
        while (i < value.length && value[i] <= ' ') ++i;
        size_t j=i;
        while (j < value.length && value[j] > ' ') ++j;
        count += value[i..j]==expected;
        i=j;
    }
    return count;
}

private bool explicitEditorialType(const ref HtmlNode node) pure {
    if (!hasAttribute(node,"itemscope")) return false;
    bool duplicate;
    auto type=uniqueAttribute(node,"itemtype",duplicate);
    foreach (expected; ["Article","NewsArticle","BlogPosting"])
        foreach (prefix; ["https://schema.org/","http://schema.org/"]) {
            auto value=prefix~expected;
            if (!duplicate && countExactToken(type,value)==1) {
                // Only a single nonempty type, no competing explicit type.
                size_t at;
                while (at<type.length && type[at]<=' ') ++at;
                size_t end=type.length;
                while (end>at && type[end-1]<=' ') --end;
                return type[at..end]==value;
            }
        }
    return false;
}
private bool safeId(string value) pure {
    if (!value.length || value.length > maxSemanticReplyFieldBytes) return false;
    foreach (char c; value) if (c <= ' ' || c == 0x7f) return false;
    return true;
}

private bool digit(char c) pure nothrow @nogc { return c >= '0' && c <= '9'; }
private uint valueOf(string value) pure nothrow @nogc {
    uint number;
    foreach (c; value) number = number * 10 + cast(uint)(c - '0');
    return number;
}
private bool allDigits(string value) pure nothrow @nogc {
    foreach (c; value) if (!digit(c)) return false;
    return value.length != 0;
}

// Exact bounded ISO calendar date or date-time. Retain the literal, never
// infer timezone or parse human-relative dates. The explicit source field
// must have correct calendar/clock/offset bounds before we publish it.
private bool explicitMachineDate(string value) pure {
    if (value.length < 10 || value.length > 64 || value[4] != '-' || value[7] != '-' ||
            !allDigits(value[0..4]) || !allDigits(value[5..7]) || !allDigits(value[8..10])) return false;
    auto y = valueOf(value[0..4]), m = valueOf(value[5..7]), d = valueOf(value[8..10]);
    immutable uint[12] days = [31,28,31,30,31,30,31,31,30,31,30,31];
    if (!y || !m || m > 12 || !d) return false;
    auto cap = days[m-1] + (m == 2 && y % 4 == 0 && (y % 100 != 0 || y % 400 == 0) ? 1 : 0);
    if (d > cap) return false;
    if (value.length == 10) return true;
    if (value.length < 16 || (value[10] != 'T' && value[10] != ' ') || value[13] != ':' ||
            !allDigits(value[11..13]) || !allDigits(value[14..16]) ||
            valueOf(value[11..13]) > 23 || valueOf(value[14..16]) > 59) return false;
    size_t at = 16;
    if (at < value.length && value[at] == ':') {
        if (at + 3 > value.length || !allDigits(value[at+1..at+3]) || valueOf(value[at+1..at+3]) > 59) return false;
        at += 3;
        if (at < value.length && value[at] == '.') {
            auto start = ++at;
            while (at < value.length && digit(value[at])) ++at;
            if (at == start) return false;
        }
    }
    if (at == value.length) return true;
    if (value[at] == 'Z') return at+1 == value.length;
    if ((value[at] != '+' && value[at] != '-') || at+6 != value.length || value[at+3] != ':' ||
            !allDigits(value[at+1..at+3]) || !allDigits(value[at+4..at+6])) return false;
    return valueOf(value[at+1..at+3]) <= 23 && valueOf(value[at+4..at+6]) <= 59;
}

private bool blockForPlain(string name) pure nothrow @nogc {
    return name == "p" || name == "div" || name == "section" || name == "article" ||
        name == "li" || name == "blockquote" || name == "pre" || name == "td" || name == "th" ||
        name == "figcaption" || name == "dt" || name == "dd" ||
        (name.length == 2 && name[0] == 'h' && name[1] >= '1' && name[1] <= '6');
}

private struct ProjectedText {
    char[] bytes;
    bool pending;
    size_t priorBlock = discussionNoSource;

    bool append(string text, size_t block, ref size_t aggregate) pure {
        if (block != priorBlock && bytes.length) pending = true;
        priorBlock = block;
        size_t at;
        while (at < text.length) {
            auto c = decode!(UseReplacementDchar.yes)(text, at);
            if (isWhite(c)) { pending = bytes.length != 0; continue; }
            if (isControl(c)) continue;
            char[4] encoded;
            auto len = encode(encoded,c);
            auto extra = len + (pending ? 1 : 0);
            if (extra > maxSemanticReplyBodyBytes - bytes.length ||
                    extra > maxSemanticReplyAggregateBytes - aggregate) return false;
            if (pending) bytes ~= ' ';
            pending = false;
            bytes ~= encoded[0..len];
            aggregate += extra;
        }
        return true;
    }
}

// An exact explicit body role is evidence only under one already
// independently accepted reply. Generic "content" alone never qualifies.
private bool bodyRole(const ref HtmlNode node) pure {
    if (node.kind != HtmlNodeKind.element || hasAttribute(node,"itemscope")) return false;
    bool dup;
    auto prop = uniqueAttribute(node,"itemprop",dup);
    if (dup) return false;
    if (prop.length) return prop == "text";
    foreach (token; ["comment-content","comment-text","reply-content","reply-body",
            "forum-post-content","post-content","message-content","message-text"])
        if (namedRole(node,token)) return true;
    return false;
}
private void addField(ref DiscussionFieldV1 field, string value, size_t source) pure {
    if (field.state == DiscussionFieldState.conflicting) return;
    if (field.state == DiscussionFieldState.unknown) {
        field = DiscussionFieldV1(value.idup, source, DiscussionFieldState.present);
    } else if (field.value != value) {
        field = DiscussionFieldV1(null, discussionNoSource, DiscussionFieldState.conflicting);
    }
}

private bool modifiedField(const ref HtmlTree source, const ref SemanticAnalysis analysis,
        const ref SemanticRegion region, const size_t[] owner, size_t retainedAt, size_t reply) pure {
    auto n = region.sourceNodes[retainedAt];
    const ref node = source.nodes[n];
    bool duplicate;
    if (node.name != "time" || hasAttribute(node, "itemscope") ||
            uniqueAttribute(node, "itemprop", duplicate) != "dateModified" || duplicate ||
            hasAttribute(node, "property") || hasAttribute(node, "name")) return false;
    const ref entry = region.replies[reply];
    if (!analysis.nodes[n].visibleTextBytes || analysis.nodes[n].has(SemanticNodeFlag.hidden) ||
            (entry.bodySource != discussionNoSource && n >= entry.bodySource &&
             n < analysis.nodes[entry.bodySource].subtreeEnd)) return false;
    // Must be directly owned or within a named attribution wrapper;
    // nested profile/unknown layout and body ownership are not enough.
    bool authority = region.tree.nodes[retainedAt].parentIndex != discussionNoSource &&
        region.sourceNodes[region.tree.nodes[retainedAt].parentIndex] == entry.sourceRoot;
    for (size_t p = region.tree.nodes[retainedAt].parentIndex; p != discussionNoSource;
            p = region.tree.nodes[p].parentIndex) {
        if (owner[p] != reply) return false;
        auto original = region.sourceNodes[p];
        if (original == entry.sourceRoot) return authority;
        const ref ancestor = source.nodes[original];
        const ref fact = analysis.nodes[original];
        bool dupClass, dupId;
        uniqueAttribute(ancestor, "class", dupClass);
        uniqueAttribute(ancestor, "id", dupId);
        if (dupClass || dupId || hasAttribute(ancestor, "itemscope") || fact.has(SemanticNodeFlag.paragraph) ||
                fact.has(SemanticNodeFlag.quote) || fact.has(SemanticNodeFlag.code) ||
                fact.has(SemanticNodeFlag.list) || fact.has(SemanticNodeFlag.table) ||
                fact.has(SemanticNodeFlag.reply) || fact.has(SemanticNodeFlag.discussion)) return false;
        bool duplicateProp;
        if (containsToken(uniqueAttribute(ancestor, "itemprop", duplicateProp), "text") || duplicateProp) return false;
        foreach (token; ["comment", "reply", "post", "forum-post", "comment-body", "comment-content",
                "reply-body", "reply-content", "message-content", "post-content"])
            if (namedRole(ancestor, token)) return false;
        foreach (token; ["comment-meta","comment-metadata","commentmetadata","reply-meta",
                "message-attribution","post-attribution","reply-attribution"])
            authority |= namedRole(ancestor,token);
    }
    return false;
}

// A conventional posting is not recognized from a visual card alone.
// Require independent template-declared identity relations: post id,
// owned body/profile IDs in that same namespace, two self permalinks,
// and corroborating profile identity in the source attribution header.
// The source collection supplies a distinct topic heading and homogeneous
// sibling roles; it may not contain arbitrary independent editorial prose.
private struct ConventionalPost {
    size_t root = discussionNoSource;
    size_t body = discussionNoSource;
    size_t author = discussionNoSource;
    size_t posted = discussionNoSource;
    string authorText;
    string postedText;
    string bodyText;
}

private string attr(const ref HtmlNode node, string name) pure {
    bool repeated;
    auto value = uniqueAttribute(node, name, repeated);
    return repeated ? null : value;
}
private bool classRole(const ref HtmlNode node, string role) pure {
    return containsToken(attr(node,"class"), role);
}
private bool visibleElement(const ref HtmlTree tree, const ref SemanticAnalysis facts, size_t i) pure {
    return tree.nodes[i].kind == HtmlNodeKind.element &&
        !facts.nodes[i].has(SemanticNodeFlag.hidden) && facts.nodes[i].visibleTextBytes != 0;
}
private bool foreignUi(const ref HtmlNode node) pure {
    auto role=attr(node,"role");
    return node.name=="dialog" || node.name=="iframe" || node.name=="form" ||
        hasAttribute(node,"popover") || containsToken(role,"dialog") || containsToken(role,"alertdialog") ||
        containsToken(role,"toolbar") || containsToken(role,"menu") || containsToken(role,"feed") ||
        containsToken(role,"menubar") || containsToken(role,"navigation") || containsToken(role,"listbox") ||
        containsToken(role,"tablist");
}
private bool foreignScope(const ref HtmlNode node, const ref SemanticAnalysis facts, size_t i) pure {
    return foreignUi(node) || hasAttribute(node,"itemscope") || facts.nodes[i].has(SemanticNodeFlag.article) ||
        facts.nodes[i].has(SemanticNodeFlag.articleBody) || node.name == "blockquote" ||
        facts.nodes[i].has(SemanticNodeFlag.discussion) || facts.nodes[i].has(SemanticNodeFlag.reply);
}
// A standalone template must not silence another visible primary
// landmark or meaningful unassigned prose. Explicit banner/navigation/
// content-info landmarks may carry site context; a CSS class alone never
// authorizes removal of substantive text outside the chosen discussion.
private bool outsidePrimaryEvidence(const ref HtmlTree source, const ref SemanticAnalysis facts,
        size_t root) pure {
    auto unassignedByBlock=new uint[source.nodes.length];
    foreach(i,ref const node;source.nodes) {
        const ref f=facts.nodes[i];
        if((i>=root && i<facts.nodes[root].subtreeEnd) || f.has(SemanticNodeFlag.hidden) ||
                !f.visibleTextBytes) continue;
        bool containsRoot=i<root && root<f.subtreeEnd;
        if(!containsRoot && f.has(SemanticNodeFlag.main)) return true;
        if(node.kind!=HtmlNodeKind.text || f.has(SemanticNodeFlag.inLink)) continue;
        bool explicitChrome;
        size_t block=discussionNoSource;
        for(size_t p=node.parentIndex;p!=discussionNoSource;p=source.nodes[p].parentIndex) {
            const ref asc=source.nodes[p];
            auto role=attr(asc,"role");
            if(block==discussionNoSource && (blockForPlain(asc.name) || asc.name=="body")) block=p;
            if(asc.name=="nav" || asc.name=="header" || asc.name=="footer" ||
                    asc.name=="button" || asc.name=="option" || asc.name=="select" ||
                    asc.name=="label" || asc.name=="input" || containsToken(role,"banner") ||
                    containsToken(role,"navigation") || containsToken(role,"contentinfo")) {
                explicitChrome=true;break;
            }
        }
        if(explicitChrome) continue;
        if(block==discussionNoSource) block=i;
        // Accumulate at a real source block to catch meaningful prose split
        // across inline tags, not merely paragraphs or one long text node.
        if(f.visibleTextBytes>=24 || unassignedByBlock[block]>=24-f.visibleTextBytes) return true;
        unassignedByBlock[block]+=f.visibleTextBytes;
    }
    return false;
}

/// Collect bounded, unknown-authority non-reply context blocks outside the
/// chosen discussion root. Never silently drops or truncates: returns false
/// (atomic abstain) if a competing primary/editorial/foreign scope exists or
/// if any block/node/byte cap is exceeded.
private bool collectUnassignedContextOutsideRoot(const ref HtmlTree source,
        const ref SemanticAnalysis facts, size_t root,
        out DiscussionUnassignedContextV1[] blocks) pure {
    blocks = null;
    if (!facts.valid || source.nodes.length != facts.nodes.length || root >= source.nodes.length)
        return false;
    const rootEnd = facts.nodes[root].subtreeEnd;
    auto unassignedByBlock = new uint[source.nodes.length];
    auto blockHasSubstantive = new bool[source.nodes.length];
    foreach (i, ref const node; source.nodes) {
        const ref f = facts.nodes[i];
        if ((i >= root && i < rootEnd) || f.has(SemanticNodeFlag.hidden) || !f.visibleTextBytes)
            continue;
        const bool containsRoot = i < root && root < f.subtreeEnd;
        if (!containsRoot && (f.has(SemanticNodeFlag.main) || f.has(SemanticNodeFlag.article) ||
                f.has(SemanticNodeFlag.articleBody) || f.has(SemanticNodeFlag.discussion) ||
                f.has(SemanticNodeFlag.reply)))
            return false;
        if (node.kind != HtmlNodeKind.text || f.has(SemanticNodeFlag.inLink)) continue;
        size_t block = discussionNoSource;
        bool explicitChrome;
        for (size_t p = node.parentIndex; p != discussionNoSource; p = source.nodes[p].parentIndex) {
            const ref asc = source.nodes[p];
            auto role = attr(asc, "role");
            if (asc.name == "nav" || asc.name == "header" || asc.name == "footer" ||
                    asc.name == "button" || asc.name == "option" || asc.name == "select" ||
                    asc.name == "label" || asc.name == "input" || containsToken(role, "banner") ||
                    containsToken(role, "navigation") || containsToken(role, "contentinfo")) {
                explicitChrome = true;
                break;
            }
            if (block == discussionNoSource && blockForPlain(asc.name) &&
                    !(p < root && root < facts.nodes[p].subtreeEnd))
                block = p;
        }
        if (explicitChrome) continue;
        if (block == discussionNoSource) block = i;
        if (f.visibleTextBytes >= 24 || unassignedByBlock[block] >= 24 - f.visibleTextBytes) {
            blockHasSubstantive[block] = true;
            unassignedByBlock[block] = 24;
        } else {
            unassignedByBlock[block] += f.visibleTextBytes;
        }
    }
    size_t aggregateBytes;
    size_t totalNodes;
    size_t prevEnd;
    for (size_t i = 0; i < source.nodes.length; ++i) {
        if (!blockHasSubstantive[i]) continue;
        if (i < prevEnd) continue; // already covered by an enclosing substantive block
        const end = facts.nodes[i].subtreeEnd;
        if (end <= i || end > source.nodes.length) return false;
        if ((i < root && end > root) || (i >= root && i < rootEnd)) return false;
        // Reject competing primary, editorial, discussion, embedded, or foreign scopes.
        foreach (j; i .. end) {
            const ref n = source.nodes[j];
            const ref jf = facts.nodes[j];
            if (jf.has(SemanticNodeFlag.hidden)) continue;
            if (jf.has(SemanticNodeFlag.main) || jf.has(SemanticNodeFlag.article) ||
                    jf.has(SemanticNodeFlag.articleBody) || jf.has(SemanticNodeFlag.discussion) ||
                    jf.has(SemanticNodeFlag.reply) || n.name == "iframe" || hasAttribute(n, "itemscope"))
                return false;
        }
        if (blocks.length >= maxUnassignedContextBlocks) return false;
        ProjectedText proj;
        size_t projBytes;
        size_t[] nodes;
        for (size_t j = i; j < end; ++j) {
            const ref n = source.nodes[j];
            const ref jf = facts.nodes[j];
            if (jf.has(SemanticNodeFlag.hidden)) {
                j = jf.subtreeEnd - 1;
                continue;
            }
            if (nodes.length >= maxUnassignedContextNodes - totalNodes) return false;
            nodes ~= j;
            if (n.kind == HtmlNodeKind.text && jf.visibleTextBytes) {
                if (!proj.append(n.text, i, projBytes)) return false;
                if (proj.bytes.length > maxUnassignedContextTextBytes) return false;
            }
        }
        if (!proj.bytes.length || proj.bytes.length > maxUnassignedContextTextBytes ||
                proj.bytes.length > maxUnassignedContextAggregateBytes - aggregateBytes ||
                !nodes.length)
            return false;
        aggregateBytes += proj.bytes.length;
        totalNodes += nodes.length;
        blocks ~= DiscussionUnassignedContextV1(i, end, proj.bytes.idup, nodes);
        prevEnd = end;
    }
    return true;
}

private bool controlBranch(const ref HtmlTree source, const ref SemanticAnalysis facts,
        size_t root, bool allowProsilverReturn=false) pure {
    // Require actual control ancestry for any sizable discarded text.
    // Per-node unknown text cannot be hidden by a CSS chrome class.
    size_t plainBytes;
    for(size_t i=root+1;i<facts.nodes[root].subtreeEnd;++i) {
        const ref node=source.nodes[i];
        const ref f=facts.nodes[i];
        if(f.has(SemanticNodeFlag.hidden)) {i=f.subtreeEnd-1;continue;}
        if(hasAttribute(node,"itemscope") || f.has(SemanticNodeFlag.article) ||
                f.has(SemanticNodeFlag.articleBody) || f.has(SemanticNodeFlag.reply) ||
                f.has(SemanticNodeFlag.discussion) || node.name=="dialog" || node.name=="iframe" ||
                containsToken(attr(node,"role"),"dialog") || containsToken(attr(node,"role"),"alertdialog") ||
                containsToken(attr(node,"role"),"toolbar") || containsToken(attr(node,"role"),"feed") ||
                hasAttribute(node,"popover") || f.has(SemanticNodeFlag.heading) ||
                (f.has(SemanticNodeFlag.paragraph) &&
                 !(allowProsilverReturn && classRole(node,"jumpbox-return") &&
                    f.visibleTextBytes<=128 && f.linkTextBytes))) return false;
        if(node.kind!=HtmlNodeKind.text || !f.visibleTextBytes) continue;
        bool actualControl;
        for(size_t p=node.parentIndex;p!=discussionNoSource && p>=root;p=source.nodes[p].parentIndex) {
            auto name=source.nodes[p].name;
            if(name=="a" || name=="label" || name=="button" || name=="select" ||
                    name=="option" || name=="input") {actualControl=true;break;}
        }
        if(!actualControl) {
            // Native pagination/toolbar labels are short. Substantive
            // unlinked spans, even under a named chrome branch, abstain.
            if(f.visibleTextBytes>48 || f.visibleTextBytes>128-plainBytes) return false;
            plainBytes+=f.visibleTextBytes;
        }
    }
    return true;
}

private bool prosilverActionSafe(const ref HtmlTree source, const ref SemanticAnalysis facts,
        size_t root) pure {
    for(size_t i=root+1;i<facts.nodes[root].subtreeEnd;i=facts.nodes[i].subtreeEnd) {
        if(!facts.nodes[i].visibleTextBytes || facts.nodes[i].has(SemanticNodeFlag.hidden)) continue;
        const ref node=source.nodes[i];
        bool expected=node.name=="a" || node.name=="form" || classRole(node,"topic-tools") ||
            classRole(node,"search-box") || classRole(node,"pagination") ||
            classRole(node,"jumpbox") || classRole(node,"jumpbox-return");
        if(!expected || !controlBranch(source,facts,i,true)) return false;
        // Independent root text in a plain direct child is never dropped.
        if(node.kind!=HtmlNodeKind.element) return false;
    }
    return true;
}

private bool bbpressControlSafe(const ref HtmlTree source, const ref SemanticAnalysis facts,
        size_t root, bool pagination) pure {
    for(size_t i=root+1;i<facts.nodes[root].subtreeEnd;i=facts.nodes[i].subtreeEnd) {
        if(!facts.nodes[i].visibleTextBytes || facts.nodes[i].has(SemanticNodeFlag.hidden)) continue;
        const ref node=source.nodes[i];
        bool expected=pagination ? classRole(node,"bbp-pagination-count") || classRole(node,"bbp-pagination-links") :
            classRole(node,"bbp-reply-author") || classRole(node,"bbp-reply-content");
        if(!expected || !controlBranch(source,facts,i)) return false;
        if(!pagination && facts.nodes[i].visibleTextBytes>64) return false;
    }
    return true;
}

private bool authoredBodyScope(const ref HtmlTree source, const ref SemanticAnalysis facts,
        size_t body, bool conventionalPostClass) pure {
    for(size_t i=body+1;i<facts.nodes[body].subtreeEnd;++i) {
        const ref node=source.nodes[i];
        const ref f=facts.nodes[i];
        if(f.has(SemanticNodeFlag.hidden)) {i=f.subtreeEnd-1;continue;}
        // The exact empty embedded document node is retained without
        // importing any external content. Visible foreign widgets are
        // not authored body, even when nested inside a quotation.
        if(foreignUi(node) && !(node.name=="iframe" && !f.visibleTextBytes)) return false;
        if(!f.has(SemanticNodeFlag.discussion) && !f.has(SemanticNodeFlag.reply) &&
                !hasAttribute(node,"itemscope") && !(conventionalPostClass && classRole(node,"post"))) continue;
        bool quote=node.name=="blockquote" || node.name=="q";
        for(size_t p=node.parentIndex;p!=body && p!=discussionNoSource;p=source.nodes[p].parentIndex)
            if(source.nodes[p].name=="blockquote" || source.nodes[p].name=="q") {quote=true;break;}
        if(!quote) return false;
    }
    return true;
}
private bool uniqueSourceId(const size_t[string] counts, string id) pure {
    auto count = id in counts;
    return safeId(id) && count !is null && *count == 1;
}
private bool localPostLink(string href, string id, string route) pure {
    // Same-source fragment or an exact topic route with the source's
    // post namespace. Never accept external URLs or a cross-thread URL
    // just because its trailing fragment happens to equal this DOM id.
    if (href == "#" ~ id) return true;
    if (route != "viewtopic.php" && route != "./viewtopic.php") return false;
    if (href.length <= route.length + id.length + 2 ||
            href[0..route.length] != route || href[route.length] != '?' ||
            href[$-id.length-1 .. $] != "#" ~ id) return false;
    auto query = href[route.length+1 .. $-id.length-1];
    size_t at, matches;
    while (at < query.length) {
        size_t end=at;
        while (end<query.length && query[end]!='&') ++end;
        if (query[at..end] == "p=" ~ id[1..$]) ++matches;
        else if (query[at..end].length >= 2 && query[at..at+2] == "p=") return false;
        at=end+1;
    }
    return matches==1;
}
private string conventionalPlain(const ref HtmlTree tree, const ref SemanticAnalysis facts,
        size_t root, ref size_t aggregate, size_t maxBytes = maxSemanticReplyBodyBytes) pure {
    ProjectedText text;
    for (size_t i=root+1; i<facts.nodes[root].subtreeEnd; ++i) {
        const ref f=facts.nodes[i];
        const ref node=tree.nodes[i];
        if(f.has(SemanticNodeFlag.hidden) || node.name=="button" || node.name=="input" ||
                node.name=="select" || node.name=="textarea" || node.name=="nav") {
            i=f.subtreeEnd-1; continue;
        }
        if(node.name=="br" || node.name=="hr") {
            if(text.bytes.length) text.pending=true;
            continue;
        }
        if(node.kind!=HtmlNodeKind.text) continue;
        size_t block=root;
        for(size_t p=node.parentIndex;p!=root && p!=discussionNoSource;p=tree.nodes[p].parentIndex)
            if(blockForPlain(tree.nodes[p].name)) {block=p;break;}
        if(!text.append(node.text,block,aggregate) || text.bytes.length>maxBytes) return null;
    }
    return text.bytes.idup;
}
private size_t uniqueUsername(const ref HtmlTree tree, const ref SemanticAnalysis facts, size_t root) pure {
    size_t found=discussionNoSource;
    for(size_t i=root+1;i<facts.nodes[root].subtreeEnd;++i) {
        if(!visibleElement(tree,facts,i) || foreignScope(tree.nodes[i],facts,i)) {
            i=facts.nodes[i].subtreeEnd-1;
            continue;
        }
        if(tree.nodes[i].name=="a" &&
                (classRole(tree.nodes[i],"username") || classRole(tree.nodes[i],"username-coloured")) &&
                attr(tree.nodes[i],"href").length) {
            if(found!=discussionNoSource) return discussionNoSource;
            found=i;
        }
    }
    return found;
}
private ConventionalPost prosilverPost(const ref HtmlTree tree, const ref SemanticAnalysis facts,
        const size_t[string] idCounts, size_t root, string route) pure {
    const ref node=tree.nodes[root];
    auto id=attr(node,"id");
    if(node.name!="div" || !classRole(node,"post") || !classRole(node,"has-profile") ||
            !uniqueSourceId(idCounts,id) || id.length<2 || id[0]!='p' || !allDigits(id[1..$]) ||
            foreignScope(node,facts,root)) return ConventionalPost.init;
    size_t profile=discussionNoSource, postbody=discussionNoSource, wrapper=discussionNoSource;
    // Exactly one visible direct inner element hosts the distinct profile
    // and content-owner branches. Empty whitespace and anchors do not own text.
    for(size_t i=root+1;i<facts.nodes[root].subtreeEnd;i=facts.nodes[i].subtreeEnd) {
        if(!facts.nodes[i].visibleTextBytes || facts.nodes[i].has(SemanticNodeFlag.hidden)) continue;
        if(!visibleElement(tree,facts,i) || !classRole(tree.nodes[i],"inner") ||
                wrapper!=discussionNoSource || foreignScope(tree.nodes[i],facts,i)) return ConventionalPost.init;
        wrapper=i;
    }
    if(wrapper==discussionNoSource) return ConventionalPost.init;
    for(size_t i=wrapper+1;i<facts.nodes[wrapper].subtreeEnd;i=facts.nodes[i].subtreeEnd) {
        if(!facts.nodes[i].visibleTextBytes || facts.nodes[i].has(SemanticNodeFlag.hidden)) continue;
        if(!visibleElement(tree,facts,i) || foreignScope(tree.nodes[i],facts,i)) return ConventionalPost.init;
        if(classRole(tree.nodes[i],"postprofile") && profile==discussionNoSource) profile=i;
        else if(classRole(tree.nodes[i],"postbody") && postbody==discussionNoSource) postbody=i;
        else if(classRole(tree.nodes[i],"back2top") &&
                facts.nodes[i].linkTextBytes==facts.nodes[i].visibleTextBytes) {
            // Explicit page-top link is non-body navigation in this
            // template. The old prototype rejected this sibling on all
            // historical source posts.
            size_t anchors;
            for(size_t j=i+1;j<facts.nodes[i].subtreeEnd;++j)
                if(tree.nodes[j].name=="a" && !facts.nodes[j].has(SemanticNodeFlag.hidden)) {
                    if(attr(tree.nodes[j],"href")!="#top") return ConventionalPost.init;
                    ++anchors;
                }
            if(anchors!=1) return ConventionalPost.init;
        } else return ConventionalPost.init;
    }
    if(profile==discussionNoSource || postbody==discussionNoSource ||
            attr(tree.nodes[profile],"id")!="profile"~id[1..$] ||
            !uniqueSourceId(idCounts,attr(tree.nodes[profile],"id"))) return ConventionalPost.init;
    size_t shell=discussionNoSource;
    for(size_t i=postbody+1;i<facts.nodes[postbody].subtreeEnd;i=facts.nodes[i].subtreeEnd)
        if(visibleElement(tree,facts,i) && attr(tree.nodes[i],"id")=="post_content"~id[1..$] &&
                !foreignScope(tree.nodes[i],facts,i)) shell=i;
    if(shell==discussionNoSource || !uniqueSourceId(idCounts,attr(tree.nodes[shell],"id"))) return ConventionalPost.init;
    size_t content=discussionNoSource, header=discussionNoSource, title=discussionNoSource;
    for(size_t i=shell+1;i<facts.nodes[shell].subtreeEnd;i=facts.nodes[i].subtreeEnd) {
        if(!visibleElement(tree,facts,i)) continue;
        if(foreignScope(tree.nodes[i],facts,i)) return ConventionalPost.init;
        if(tree.nodes[i].name=="div" && classRole(tree.nodes[i],"content")) {
            if(content!=discussionNoSource) return ConventionalPost.init;
            content=i;
        } else if(tree.nodes[i].name=="p" && classRole(tree.nodes[i],"author")) {
            if(header!=discussionNoSource) return ConventionalPost.init;
            header=i;
        } else if(tree.nodes[i].name=="h3") {
            if(title!=discussionNoSource) return ConventionalPost.init;
            title=i;
        }
    }
    if(content==discussionNoSource || title==discussionNoSource || header==discussionNoSource ||
            title>=header || header>=content) return ConventionalPost.init;
    if(!authoredBodyScope(tree,facts,content,true)) return ConventionalPost.init;
    size_t titleLinks, headerLinks, posted=discussionNoSource;
    for(size_t i=title+1;i<facts.nodes[title].subtreeEnd;++i)
        if(visibleElement(tree,facts,i) && tree.nodes[i].name=="a" &&
                localPostLink(attr(tree.nodes[i],"href"),id,route)) ++titleLinks;
    for(size_t i=header+1;i<facts.nodes[header].subtreeEnd;++i) {
        if(foreignScope(tree.nodes[i],facts,i)) return ConventionalPost.init;
        if(tree.nodes[i].name=="a" && !facts.nodes[i].has(SemanticNodeFlag.hidden) &&
                localPostLink(attr(tree.nodes[i],"href"),id,route)) ++headerLinks;
        if(tree.nodes[i].name=="time" && visibleElement(tree,facts,i)) {
            if(posted!=discussionNoSource || hasAttribute(tree.nodes[i],"name") ||
                    hasAttribute(tree.nodes[i],"property") ||
                    (hasAttribute(tree.nodes[i],"itemprop") &&
                     attr(tree.nodes[i],"itemprop")!="datePublished")) return ConventionalPost.init;
            posted=i;
        }
    }
    if(titleLinks!=1 || headerLinks!=1 || posted==discussionNoSource) return ConventionalPost.init;
    auto postedText=attr(tree.nodes[posted],"datetime");
    if(!explicitMachineDate(postedText)) return ConventionalPost.init;
    auto a=uniqueUsername(tree,facts,header), b=uniqueUsername(tree,facts,profile);
    if(a==discussionNoSource || b==discussionNoSource || attr(tree.nodes[a],"href")!=attr(tree.nodes[b],"href"))
        return ConventionalPost.init;
    size_t bytes;
    auto author=conventionalPlain(tree,facts,a,bytes,maxSemanticReplyFieldBytes);
    auto profileAuthor=conventionalPlain(tree,facts,b,bytes,maxSemanticReplyFieldBytes);
    if(!author.length || author!=profileAuthor) return ConventionalPost.init;
    return ConventionalPost(root,content,a,posted,author,postedText,null);
}
private void retainBranch(const ref HtmlTree source, const ref SemanticAnalysis facts, size_t collection,
        size_t root, ref bool[] keep) pure {
    // Retain exact ancestors for provenance and visible branch bytes;
    // never alter original DOM attributes or fabricate wrapper nodes.
    for(size_t p=root;p!=discussionNoSource && p>=collection;p=source.nodes[p].parentIndex)
        keep[p]=true;
    for(size_t i=root;i<facts.nodes[root].subtreeEnd;++i) {
        const ref node=source.nodes[i];
        if(facts.nodes[i].has(SemanticNodeFlag.hidden) || node.name=="button" || node.name=="input" ||
                node.name=="select" || node.name=="textarea" || node.name=="nav") {
            i=facts.nodes[i].subtreeEnd-1;
            continue;
        }
        keep[i]=true;
    }
}
private bool appendConventionalRegion(const ref HtmlTree source, const ref SemanticAnalysis facts,
        size_t collection, size_t heading, scope const ConventionalPost[] posts,
        scope const size_t[] ancillary, out SemanticRegion region) pure {
    auto keep=new bool[source.nodes.length];
    keep[collection]=true;
    if(heading!=discussionNoSource) retainBranch(source,facts,collection,heading,keep);
    foreach(p; ancillary) retainBranch(source,facts,collection,p,keep);
    size_t aggregate;
    foreach(ref const post; posts) {
        auto body=conventionalPlain(source,facts,post.body,aggregate);
        if(!body.length) return false;
        // Retain separately owned visible body and surrounding source
        // context, except explicitly identified profile/control branches.
        // Ancillary notices, attachment captions and signatures must not
        // disappear simply because they were outside the posting body.
        retainBranch(source,facts,collection,post.body,keep);
        retainBranch(source,facts,collection,post.author,keep);
        if(post.posted!=discussionNoSource) retainBranch(source,facts,collection,post.posted,keep);
        for(size_t i=post.root+1;i<facts.nodes[post.root].subtreeEnd;++i) {
            if(i==post.body) {i=facts.nodes[i].subtreeEnd-1;continue;}
            const ref node=source.nodes[i];
            if(facts.nodes[i].has(SemanticNodeFlag.hidden) || classRole(node,"postprofile") ||
                    classRole(node,"back2top") ||
                    node.name=="button" || node.name=="input" || node.name=="select" || node.name=="textarea" ||
                    node.name=="nav") {i=facts.nodes[i].subtreeEnd-1;continue;}
            keep[i]=true;
        }
        region.replies ~= SemanticReply(post.root,discussionNoSource,post.authorText,post.postedText,
            post.author,post.posted,body,post.body);
    }
    region.kind=SemanticRegionKind.forum;
    region.sourceRoot=collection;
    auto remap=new size_t[source.nodes.length];
    remap[]=discussionNoSource;
    for(size_t i=collection;i<facts.nodes[collection].subtreeEnd;++i) if(keep[i]) {
        const ref node=source.nodes[i];
        auto parent=i==collection ? discussionNoSource : remap[node.parentIndex];
        if(i!=collection && parent==discussionNoSource) return false;
        remap[i]=region.tree.nodes.length;
        region.tree.nodes~=HtmlNode(node.kind,parent,node.name,node.text,node.attributes.dup);
        region.sourceNodes~=i;
        region.tree.observedBytes+=HtmlNode.sizeof+node.name.length+node.text.length;
        foreach(ref const a; node.attributes)
            region.tree.observedBytes+=a.sizeof+a.name.length+a.value.length;
    }
    return region.tree.nodes.length && analyzeSemanticHtml(region.tree).valid;
}
private SemanticExtraction conventionalForum(const ref HtmlTree source, const ref SemanticAnalysis facts) pure {
    SemanticExtraction none;
    none.abstained=true;
    if(!facts.valid || facts.nodes.length!=source.nodes.length || source.nodes.length>maxNodes) return none;
    // Only a standalone topic template can lend a collection authority.
    // Embedded/ambiguous cards must remain with the existing selector.
    size_t body=discussionNoSource, collection=discussionNoSource, heading=discussionNoSource;
    foreach(i,ref const node; source.nodes) {
        if(node.name=="body" && !facts.nodes[i].has(SemanticNodeFlag.hidden) &&
                classRole(node,"section-viewtopic")) {
            if(body!=discussionNoSource) return none;
            body=i;
        }
        if(visibleElement(source,facts,i) && (facts.nodes[i].has(SemanticNodeFlag.article) ||
                facts.nodes[i].has(SemanticNodeFlag.articleBody))) return none;
    }
    if(body==discussionNoSource) return none;
    size_t[string] ids;
    foreach(i,ref const node;source.nodes) {
        foreach(ref const a;node.attributes) if(a.name=="id" && safeId(a.value)) ++ids[a.value];
        if(i>body && i<facts.nodes[body].subtreeEnd && visibleElement(source,facts,i) &&
                classRole(node,"page-body") && attr(node,"role")=="main") {
            if(collection!=discussionNoSource) return none;
            collection=i;
        }
    }
    if(collection==discussionNoSource || foreignScope(source.nodes[collection],facts,collection)) return none;
    // A coherent heading establishes the topic route before any post
    // fragment witnesses are read.
    string route;
    for(size_t i=collection+1;i<facts.nodes[collection].subtreeEnd;i=facts.nodes[i].subtreeEnd) {
        if(!visibleElement(source,facts,i)) continue;
        if(source.nodes[i].name=="h2" && classRole(source.nodes[i],"topic-title")) {
            if(heading!=discussionNoSource) return none;
            heading=i;
            size_t links;
            for(size_t j=i+1;j<facts.nodes[i].subtreeEnd;++j) {
                if(source.nodes[j].name!="a" || !visibleElement(source,facts,j)) continue;
                auto href=attr(source.nodes[j],"href");
                size_t n;
                while(n<href.length && href[n]!='?' && href[n]!='#') ++n;
                if(href[0..n]=="viewtopic.php" || href[0..n]=="./viewtopic.php") {
                    route=href[0..n]; ++links;
                }
            }
            if(links!=1) return none;
        }
    }
    if(heading==discussionNoSource) return none;
    ConventionalPost[] posts;
    size_t[] ancillary;
    for(size_t i=collection+1;i<facts.nodes[collection].subtreeEnd;i=facts.nodes[i].subtreeEnd) {
        const ref f=facts.nodes[i]; const ref node=source.nodes[i];
        if(!f.visibleTextBytes || f.has(SemanticNodeFlag.hidden) || i==heading) continue;
        if(!visibleElement(source,facts,i) || foreignScope(node,facts,i)) return none;
        if(classRole(node,"post")) {
            auto p=prosilverPost(source,facts,ids,i,route);
            if(p.root==discussionNoSource || posts.length==maxSemanticReplies) return none;
            posts~=p;
            continue;
        }
        // Known topic actions may contain controls and repeated
        // breadcrumbs, not independent prose. Retain short neutral
        // unassigned context (not lent to any post) verbatim.
        bool action=classRole(node,"action-bar") &&
            (classRole(node,"bar-top") || classRole(node,"bar-bottom") || classRole(node,"actions-jump"));
        bool neutral=node.name=="div" && !hasAttribute(node,"id") && !hasAttribute(node,"class") &&
            f.visibleTextBytes<=128 && f.paragraphCount==0;
        // Forum rules are independently typed context, not reply body.
        // Admit only in the introductory position and retain the whole
        // visible branch rather than treating its prose as chrome.
        bool rules=classRole(node,"rules") && i>heading && !posts.length;
        if(!action && !neutral && !rules) return none;
        if(action) {
            if(!prosilverActionSafe(source,facts,i)) return none;
            // The action shell identifies source context, not the
            // semantic content of each label. Preserve even linked or
            // short corrective text as unassigned context.
            ancillary~=i;
            continue;
        }
        for(size_t j=i+1;j<f.subtreeEnd;++j) {
            if(facts.nodes[j].has(SemanticNodeFlag.hidden)) continue;
            if(foreignScope(source.nodes[j],facts,j) || classRole(source.nodes[j],"post")) return none;
            if(neutral && (facts.nodes[j].has(SemanticNodeFlag.paragraph) || facts.nodes[j].has(SemanticNodeFlag.heading)))
                return none;
        }
        ancillary~=i;
    }
    if(posts.length<2 || posts[0].root<=heading || outsidePrimaryEvidence(source,facts,collection)) return none;
    SemanticRegion region;
    if(!appendConventionalRegion(source,facts,collection,heading,posts,ancillary,region)) return none;
    SemanticExtraction found;
    found.regions=[region];
    found.discussionEvidence=true;
    return found;
}

// bbPress supplies a different repeated ownership relation: the lead topic
// and response loop share an explicit topic id, each posting's id is
// reasserted by its typed class and permalink, and its body and author role
// are disjoint direct children. A topic-parent class is collection evidence,
// NOT a claim that a reply answers the initiating post.
private ConventionalPost bbpressPost(const ref HtmlTree source, const ref SemanticAnalysis facts,
        const size_t[string] ids, size_t root, string topic, bool lead, ref string location,
        bool headingEcho) pure {
    const ref node=source.nodes[root];
    auto id=attr(node,"id");
    enum prefix="post-";
    // A duplicate topic identifier echoed by the independently verified
    // heading does not make the *body* foreign. The graph's global ID
    // validation will still suppress that nonunique sourceId.
    bool ownId=uniqueSourceId(ids,id);
    if(lead && headingEcho) {
        auto count=id in ids;
        ownId=count !is null && *count==2;
    }
    if(node.name!="div" || !ownId || id.length<=prefix.length ||
            id[0..prefix.length]!=prefix || !allDigits(id[prefix.length..$]) ||
            !classRole(node,id) || !classRole(node,"status-publish") ||
            !classRole(node,lead ? "type-topic" : "type-reply") ||
            hasAttribute(node,"itemscope") || facts.nodes[root].has(SemanticNodeFlag.article) ||
            facts.nodes[root].has(SemanticNodeFlag.articleBody) ||
            facts.nodes[root].has(SemanticNodeFlag.discussion)) return ConventionalPost.init;
    if(lead ? id!=prefix~topic : !classRole(node,"bbp-parent-topic-"~topic))
        return ConventionalPost.init;
    auto bodyRole=lead?"bbp-topic-content":"bbp-reply-content";
    auto authorRole=lead?"bbp-topic-author":"bbp-reply-author";
    size_t body=discussionNoSource, authorBlock=discussionNoSource;
    for(size_t i=root+1;i<facts.nodes[root].subtreeEnd;i=facts.nodes[i].subtreeEnd) {
        if(!visibleElement(source,facts,i)) continue;
        const ref child=source.nodes[i];
        if(foreignScope(child,facts,i)) return ConventionalPost.init;
        if(classRole(child,bodyRole) && body==discussionNoSource) body=i;
        else if(classRole(child,authorRole) && authorBlock==discussionNoSource) authorBlock=i;
        else if(!classRole(child,"bbp-admin-links")) return ConventionalPost.init;
    }
    if(body==discussionNoSource || authorBlock==discussionNoSource) return ConventionalPost.init;
    if(!authoredBodyScope(source,facts,body,false)) return ConventionalPost.init;
    auto dateRole=lead?"bbp-topic-post-date":"bbp-reply-post-date";
    auto permalinkRole=lead?"bbp-topic-permalink":"bbp-reply-permalink";
    size_t author=discussionNoSource, date=discussionNoSource;
    for(size_t i=authorBlock+1;i<facts.nodes[authorBlock].subtreeEnd;++i) {
        const ref child=source.nodes[i];
        const ref f=facts.nodes[i];
        if(f.has(SemanticNodeFlag.hidden)) {i=f.subtreeEnd-1;continue;}
        if(foreignScope(child,facts,i)) return ConventionalPost.init;
        if(!visibleElement(source,facts,i)) continue;
        if(classRole(child,"bbp-user-nicename") || classRole(child,"bbp-author-name")) {
            if(author!=discussionNoSource) return ConventionalPost.init;
            author=i;
        }
        if(classRole(child,dateRole)) {
            if(date!=discussionNoSource) return ConventionalPost.init;
            date=i;
        }
    }
    if(author==discussionNoSource || date==discussionNoSource) return ConventionalPost.init;
    size_t permalink=discussionNoSource, posted=discussionNoSource;
    bool ambiguousPosted;
    for(size_t i=date+1;i<facts.nodes[date].subtreeEnd;++i) {
        if(facts.nodes[i].has(SemanticNodeFlag.hidden)) {i=facts.nodes[i].subtreeEnd-1;continue;}
        const ref child=source.nodes[i];
        if(foreignScope(child,facts,i)) return ConventionalPost.init;
        if(child.name=="a" && classRole(child,permalinkRole) && visibleElement(source,facts,i)) {
            if(permalink!=discussionNoSource) return ConventionalPost.init;
            permalink=i;
        }
        if(child.name=="time" && visibleElement(source,facts,i)) {
            if(posted!=discussionNoSource || hasAttribute(child,"name") || hasAttribute(child,"property") ||
                    (hasAttribute(child,"itemprop") && attr(child,"itemprop")!="datePublished") ||
                    !explicitMachineDate(attr(child,"datetime"))) ambiguousPosted=true;
            else posted=i;
        }
    }
    if(permalink==discussionNoSource) return ConventionalPost.init;
    auto href=attr(source.nodes[permalink],"href");
    if(attr(source.nodes[permalink],"title")!="#"~id[prefix.length..$] || !href.length)
        return ConventionalPost.init;
    if(lead) {
        // A lead permalink is the source topic location. Response
        // permalinks must refer to exactly this same URL and their own
        // unique id, or a same-document fragment.
        if(location.length || href.length>maxSemanticReplyFieldBytes || href[0]=='#') return ConventionalPost.init;
        foreach(c;href) if(c<=' ' || c=='#') return ConventionalPost.init;
        location=href;
    } else if(href!="#"~id && href!=location~"#"~id) return ConventionalPost.init;
    size_t bytes;
    auto authorText=conventionalPlain(source,facts,author,bytes,maxSemanticReplyFieldBytes);
    if(!authorText.length) return ConventionalPost.init;
    if(ambiguousPosted) posted=discussionNoSource;
    return ConventionalPost(root,body,author,posted,authorText,
        posted==discussionNoSource ? null : attr(source.nodes[posted],"datetime"),null);
}
private SemanticExtraction bbpressForum(const ref HtmlTree source, const ref SemanticAnalysis facts) pure {
    SemanticExtraction none;
    none.abstained=true;
    size_t body=discussionNoSource, collection=discussionNoSource;
    foreach(i,ref const node;source.nodes) {
        if(node.name=="body" && classRole(node,"bbpress") && classRole(node,"single-topic") &&
                !facts.nodes[i].has(SemanticNodeFlag.hidden)) {
            if(body!=discussionNoSource) return none;
            body=i;
        }
        if(visibleElement(source,facts,i) && (facts.nodes[i].has(SemanticNodeFlag.article) ||
                facts.nodes[i].has(SemanticNodeFlag.articleBody))) return none;
    }
    if(body==discussionNoSource) return none;
    size_t[string] ids;
    foreach(i,ref const node;source.nodes) {
        foreach(ref const a;node.attributes) if(a.name=="id" && safeId(a.value)) ++ids[a.value];
        if(i>body && i<facts.nodes[body].subtreeEnd && visibleElement(source,facts,i) &&
                node.name=="div" && attr(node,"id")=="bbpress-forums") {
            if(collection!=discussionNoSource) return none;
            collection=i;
        }
    }
    if(collection==discussionNoSource || !uniqueSourceId(ids,"bbpress-forums") ||
            foreignScope(source.nodes[collection],facts,collection)) return none;
    size_t lead=discussionNoSource, replies=discussionNoSource;
    size_t[] ancillary;
    for(size_t i=collection+1;i<facts.nodes[collection].subtreeEnd;i=facts.nodes[i].subtreeEnd) {
        if(!facts.nodes[i].visibleTextBytes || facts.nodes[i].has(SemanticNodeFlag.hidden)) continue;
        const ref node=source.nodes[i];
        if(!visibleElement(source,facts,i) || foreignScope(node,facts,i)) return none;
        if(node.name=="ul" && classRole(node,"bbp-lead-topic") && lead==discussionNoSource) lead=i;
        else if(node.name=="ul" && classRole(node,"bbp-replies") && replies==discussionNoSource) replies=i;
        else if(classRole(node,"bbp-pagination") || classRole(node,"bbp-no-reply")) {
            // Exact template controls/notice may coexist. Do not suppress
            // arbitrary prose styled like pagination.
            if(classRole(node,"bbp-pagination")) {
                if(!bbpressControlSafe(source,facts,i,true)) return none;
                ancillary~=i; // never silently discard a short or linked correction
                continue;
            }
            for(size_t j=i+1;j<facts.nodes[i].subtreeEnd;++j) {
                if(facts.nodes[j].has(SemanticNodeFlag.hidden)) continue;
                if(foreignScope(source.nodes[j],facts,j) ||
                        classRole(source.nodes[j],"bbp-topic-content") ||
                        classRole(source.nodes[j],"bbp-reply-content")) return none;
            }
            if(classRole(node,"bbp-no-reply")) ancillary~=i;
        } else return none;
    }
    if(lead==discussionNoSource || replies==discussionNoSource || lead>=replies) return none;
    auto leadId=attr(source.nodes[lead],"id");
    enum leadPrefix="bbp-topic-", leadSuffix="-lead";
    if(leadId.length<=leadPrefix.length+leadSuffix.length || leadId[0..leadPrefix.length]!=leadPrefix ||
            leadId[$-leadSuffix.length..$]!=leadSuffix || !uniqueSourceId(ids,leadId)) return none;
    auto topic=leadId[leadPrefix.length..$-leadSuffix.length];
    if(!allDigits(topic) || !classRole(source.nodes[body],"postid-"~topic) ||
            attr(source.nodes[replies],"id")!="topic-"~topic~"-replies" ||
            !uniqueSourceId(ids,attr(source.nodes[replies],"id"))) return none;
    // WordPress topic headings may echo the lead post id. Only a
    // single direct heading sibling before this collection is a
    // corroborated presentation duplicate; unrelated duplicate ids
    // remain a hard rejection and graph IDs are always globally unique.
    auto forumRoot=source.nodes[collection].parentIndex;
    size_t heading=discussionNoSource;
    if(forumRoot==discussionNoSource || foreignScope(source.nodes[forumRoot],facts,forumRoot))
        return none;
    auto leadPostId="post-"~topic;
    for(size_t i=forumRoot+1;i<facts.nodes[forumRoot].subtreeEnd;i=facts.nodes[i].subtreeEnd) {
        if(i==collection || !facts.nodes[i].visibleTextBytes || facts.nodes[i].has(SemanticNodeFlag.hidden)) continue;
        const ref node=source.nodes[i];
        if(i<collection && (node.name=="h1" || node.name=="h2") && attr(node,"id")==leadPostId &&
                heading==discussionNoSource && !foreignScope(node,facts,i)) heading=i;
        else return none;
    }
    const echoCount=leadPostId in ids;
    bool headingEcho=heading!=discussionNoSource && echoCount !is null && *echoCount==2;
    if(!headingEcho) return none;
    ConventionalPost[] posts;
    string location;
    foreach(loop; [lead,replies]) {
        size_t owner=discussionNoSource;
        for(size_t i=loop+1;i<facts.nodes[loop].subtreeEnd;i=facts.nodes[i].subtreeEnd) {
            if(!facts.nodes[i].visibleTextBytes || facts.nodes[i].has(SemanticNodeFlag.hidden)) continue;
            const ref node=source.nodes[i];
            if(node.name!="li" || foreignScope(node,facts,i)) return none;
            if(classRole(node,"bbp-body") && owner==discussionNoSource) owner=i;
            else if(classRole(node,"bbp-header") || classRole(node,"bbp-footer")) {
                if(!bbpressControlSafe(source,facts,i,false)) return none;
                ancillary~=i; // source labels retained as unassigned
            } else return none;
        }
        if(owner==discussionNoSource) return none;
        size_t count;
        for(size_t i=owner+1;i<facts.nodes[owner].subtreeEnd;i=facts.nodes[i].subtreeEnd) {
            if(!facts.nodes[i].visibleTextBytes || facts.nodes[i].has(SemanticNodeFlag.hidden)) continue;
            auto post=bbpressPost(source,facts,ids,i,topic,loop==lead,location,headingEcho);
            if(post.root==discussionNoSource || posts.length==maxSemanticReplies) return none;
            posts~=post;++count;
        }
        if((loop==lead && count!=1) || !count) return none;
    }
    if(posts.length<2 || outsidePrimaryEvidence(source,facts,forumRoot)) return none;
    SemanticRegion region;
    if(!appendConventionalRegion(source,facts,forumRoot,heading,posts,ancillary,region)) return none;
    SemanticExtraction found;
    found.regions=[region];found.discussionEvidence=true;
    return found;
}

// Native row-oriented discussion protocol. Source IDs belong only to
// this document. Two independently named posting links must agree with
// the row's local identity and with the collection's route namespace;
// links are never followed and their origins are not publisher claims.
private bool tableRouteSegment(string value) pure {
    if(!value.length || value=="." || value=="..") return false;
    foreach(c;value)
        if(!((c>='a' && c<='z') || (c>='A' && c<='Z') ||
            (c>='0' && c<='9') || c=='-' || c=='_' || c=='.' || c=='~')) return false;
    return true;
}
private bool tableRoutePrefix(string route) pure {
    if(!route.length) return true;
    size_t scheme=route.length>=8 && route[0..8]=="https://"?8:
        route.length>=7 && route[0..7]=="http://"?7:0;
    size_t path;
    if(scheme) {
        path=scheme;
        while(path<route.length && route[path]!='/') ++path;
        if(path==scheme) return false;
        auto host=route[scheme..path];
        size_t label;
        for(size_t i=0;i<=host.length;++i) {
            if(i==host.length || host[i]=='.') {
                if(i==label || i-label>63 || host[label]=='-' || host[i-1]=='-') return false;
                label=i+1;
            } else {
                auto c=host[i];
                if(!((c>='0' && c<='9') || (c>='a' && c<='z') ||
                        (c>='A' && c<='Z') || c=='-')) return false;
            }
        }
    } else if(route[0]!='/') return false;
    while(path<route.length) {
        if(route[path++]!='/') return false;
        size_t begin=path;
        while(path<route.length && route[path]!='/') ++path;
        if(!tableRouteSegment(route[begin..path])) return false;
    }
    return true;
}
// This additional protocol uses the existing projection machinery, whose
// control/profile exclusions belong to older protocols. Never admit a
// visibly meaningful branch that the common projection would omit.
private bool tableProjectionSafe(const ref HtmlTree source,const ref SemanticAnalysis facts,size_t root) pure {
    size_t excludedEnd;
    for(size_t i=root;i<facts.nodes[root].subtreeEnd;++i) {
        const ref f=facts.nodes[i];
        const ref node=source.nodes[i];
        if(f.has(SemanticNodeFlag.hidden)) {i=f.subtreeEnd-1;continue;}
        if(classRole(node,"postprofile") || classRole(node,"back2top") ||
            node.name=="button" || node.name=="input" || node.name=="select" ||
            node.name=="textarea" || node.name=="nav" || foreignUi(node)) {
            if(f.visibleTextBytes) return false;
            if(f.subtreeEnd>excludedEnd) excludedEnd=f.subtreeEnd;
        }
        if(i<excludedEnd &&
            (node.name=="img" || node.name=="picture" || node.name=="svg" ||
             node.name=="video" || node.name=="audio" || node.name=="object" ||
             node.name=="embed" || node.name=="hr" || node.name=="canvas" ||
             node.name=="iframe" || node.name=="source" || node.name=="track")) return false;
    }
    return true;
}
private bool tablePostAddress(string href,string id,bool quote,out string route) pure {
    if(!href.length || href.length>maxSemanticReplyFieldBytes*4) return false;
    foreach(c;href) if(c<=' ' || c==0x7f || c=='?' || c=='#' || c==0x5c || c=='%') return false;
    if(href[$-1]=='/') href=href[0..$-1];
    auto suffix="/post/"~id~(quote?"/quote":"");
    if(href.length<suffix.length || href[$-suffix.length..$]!=suffix) return false;
    route=href[0..$-suffix.length];
    return tableRoutePrefix(route);
}
private ConventionalPost tablePost(const ref HtmlTree source,const ref SemanticAnalysis facts,
        const size_t[string] ids,size_t row,ref string collectionRoute,ref bool hasCollectionRoute) pure {
    const ref node=source.nodes[row];
    auto id=attr(node,"id");
    if(node.name!="tr" || id.length<=5 || id[0..5]!="post-" || !allDigits(id[5..$]) ||
            !uniqueSourceId(ids,id) || foreignScope(node,facts,row)) return ConventionalPost.init;
    auto postId=id[5..$];
    size_t authorCell=discussionNoSource,postCell=discussionNoSource;
    // Each actual DOM row owns exactly one independent attribution cell
    // and one posting cell. A data table or arbitrary CSS cards do not
    // acquire reply role from their names alone.
    for(size_t i=row+1;i<facts.nodes[row].subtreeEnd;i=facts.nodes[i].subtreeEnd) {
        if(!facts.nodes[i].visibleTextBytes || facts.nodes[i].has(SemanticNodeFlag.hidden)) continue;
        const ref child=source.nodes[i];
        if(child.name!="td" || foreignScope(child,facts,i) ||
                (hasAttribute(child,"rowspan") && attr(child,"rowspan")!="1") ||
                (hasAttribute(child,"colspan") && attr(child,"colspan")!="1")) return ConventionalPost.init;
        if(classRole(child,"author") && authorCell==discussionNoSource) authorCell=i;
        else if(classRole(child,"post") && postCell==discussionNoSource) postCell=i;
        else return ConventionalPost.init;
    }
    if(authorCell==discussionNoSource || postCell==discussionNoSource || authorCell>=postCell)
        return ConventionalPost.init;
    size_t authorRoot=discussionNoSource,author=discussionNoSource;
    for(size_t i=authorCell+1;i<facts.nodes[authorCell].subtreeEnd;i=facts.nodes[i].subtreeEnd) {
        if(!facts.nodes[i].visibleTextBytes || facts.nodes[i].has(SemanticNodeFlag.hidden)) continue;
        if(foreignScope(source.nodes[i],facts,i)) return ConventionalPost.init;
        if(source.nodes[i].name=="p" && classRole(source.nodes[i],"username")) {
            if(authorRoot!=discussionNoSource) return ConventionalPost.init;
            authorRoot=i;
        }
    }
    if(authorRoot==discussionNoSource) return ConventionalPost.init;
    for(size_t i=authorCell+1;i<facts.nodes[authorCell].subtreeEnd;++i) {
        if(facts.nodes[i].has(SemanticNodeFlag.hidden)) {i=facts.nodes[i].subtreeEnd-1;continue;}
        if(foreignScope(source.nodes[i],facts,i)) return ConventionalPost.init;
    }
    for(size_t i=authorRoot+1;i<facts.nodes[authorRoot].subtreeEnd;++i) {
        if(facts.nodes[i].has(SemanticNodeFlag.hidden)) {i=facts.nodes[i].subtreeEnd-1;continue;}
        if(foreignScope(source.nodes[i],facts,i)) return ConventionalPost.init;
        if(source.nodes[i].name=="a" && visibleElement(source,facts,i) &&
                source.nodes[i].parentIndex==authorRoot && attr(source.nodes[i],"href").length) {
            if(author!=discussionNoSource) return ConventionalPost.init;
            author=i;
        }
    }
    if(author==discussionNoSource) return ConventionalPost.init;
    size_t body=discussionNoSource,info=discussionNoSource,attachmentHeading=discussionNoSource,
        attachmentList=discussionNoSource;
    for(size_t i=postCell+1;i<facts.nodes[postCell].subtreeEnd;i=facts.nodes[i].subtreeEnd) {
        if(!facts.nodes[i].visibleTextBytes || facts.nodes[i].has(SemanticNodeFlag.hidden)) continue;
        const ref child=source.nodes[i];
        if(foreignScope(child,facts,i)) return ConventionalPost.init;
        if(child.name=="div" && classRole(child,"text") && body==discussionNoSource) body=i;
        else if(child.name=="div" && classRole(child,"postinfo") && info==discussionNoSource) info=i;
        else if(body!=discussionNoSource && classRole(child,"forum-post-attachment") &&
                child.name=="h3" && attachmentHeading==discussionNoSource &&
                attachmentList==discussionNoSource) attachmentHeading=i;
        else if(attachmentHeading!=discussionNoSource && classRole(child,"forum-post-attachment") &&
                child.name=="ul" && attachmentList==discussionNoSource) {
            attachmentList=i;
            // Preserve visible source-declared attachment context outside
            // authored body. No remote fetch/identity or date inference.
            for(size_t j=i+1;j<facts.nodes[i].subtreeEnd;++j)
                if(!facts.nodes[j].has(SemanticNodeFlag.hidden) &&
                        (foreignScope(source.nodes[j],facts,j) ||
                         facts.nodes[j].has(SemanticNodeFlag.heading) ||
                         (source.nodes[j].name=="tr" && hasAttribute(source.nodes[j],"id"))))
                    return ConventionalPost.init;
        } else return ConventionalPost.init;
    }
    if((attachmentHeading==discussionNoSource)!=(attachmentList==discussionNoSource)) return ConventionalPost.init;
    if(info==discussionNoSource || body==discussionNoSource || info>=body ||
            !authoredBodyScope(source,facts,body,false)) return ConventionalPost.init;
    size_t quoteLink=discussionNoSource,permalink=discussionNoSource,posted=discussionNoSource;
    string quoteRoute,postRoute;
    bool ambiguousDate;
    for(size_t i=info+1;i<facts.nodes[info].subtreeEnd;++i) {
        const ref child=source.nodes[i];
        const ref f=facts.nodes[i];
        if(f.has(SemanticNodeFlag.hidden)) {i=f.subtreeEnd-1;continue;}
        if(foreignScope(child,facts,i)) return ConventionalPost.init;
        if(child.name=="a" && visibleElement(source,facts,i)) {
            auto href=attr(child,"href");
            if(classRole(child,"action") && classRole(child,"action_quote")) {
                if(quoteLink!=discussionNoSource || !tablePostAddress(href,postId,true,quoteRoute))
                    return ConventionalPost.init;
                quoteLink=i;
            } else if(hasAttribute(child,"title") && !classRole(child,"action")) {
                if(permalink!=discussionNoSource || !tablePostAddress(href,postId,false,postRoute))
                    return ConventionalPost.init;
                permalink=i;
            } else return ConventionalPost.init;
        }
        if(child.name=="time" && visibleElement(source,facts,i)) {
            // Only literal, independently declared publication time is
            // eligible. Source-relative date text and other roles are
            // retained in context, not converted into timestamps.
            if(posted!=discussionNoSource || attr(child,"itemprop")!="datePublished" ||
                    hasAttribute(child,"name") || hasAttribute(child,"property") ||
                    !explicitMachineDate(attr(child,"datetime"))) ambiguousDate=true;
            else posted=i;
        }
    }
    if(quoteLink==discussionNoSource || permalink==discussionNoSource || quoteRoute!=postRoute)
        return ConventionalPost.init;
    if(hasCollectionRoute && postRoute!=collectionRoute) return ConventionalPost.init;
    collectionRoute=postRoute;hasCollectionRoute=true;
    size_t bytes;
    auto authorText=conventionalPlain(source,facts,author,bytes,maxSemanticReplyFieldBytes);
    auto authorContext=conventionalPlain(source,facts,authorRoot,bytes,maxSemanticReplyFieldBytes);
    if(!authorText.length || authorText!=authorContext) return ConventionalPost.init;
    if(ambiguousDate) posted=discussionNoSource;
    return ConventionalPost(row,body,author,posted,authorText,
        posted==discussionNoSource?null:attr(source.nodes[posted],"datetime"),null);
}
// Independently repeated topic reply controls provide the collection
// witness: their exact topic target agrees and uses the same route
// prefix as both per-row post controls. This prevents a generic table
// listing unrelated posts acquiring a common thread from its CSS alone.
private bool tableTopicReplyAddress(string href,out string prefix) pure {
    if(!href.length || href.length>maxSemanticReplyFieldBytes*4) return false;
    foreach(c;href) if(c<=' ' || c==0x7f || c=='?' || c=='#' || c==0x5c || c=='%') return false;
    if(href[$-1]=='/') href=href[0..$-1];
    enum replySuffix="/reply";
    if(href.length<=replySuffix.length || href[$-replySuffix.length..$]!=replySuffix) return false;
    auto topic=href[0..$-replySuffix.length];
    size_t slash=topic.length;
    while(slash && topic[slash-1]!='/') --slash;
    if(!slash || !tableRouteSegment(topic[slash..$])) return false;
    auto parent=topic[0..slash-1];
    enum topicSuffix="/topic";
    if(parent.length<topicSuffix.length || parent[$-topicSuffix.length..$]!=topicSuffix) return false;
    prefix=parent[0..$-topicSuffix.length];
    // Prefix validity is checked by every independently owned post
    // address. No target is fetched or used as source identity.
    return true;
}
private bool tableTopicWitness(const ref HtmlTree source,const ref SemanticAnalysis facts,size_t root,
        out string target,out string route) pure {
    size_t witness;
    for(size_t i=root+1;i<facts.nodes[root].subtreeEnd;++i) {
        const ref node=source.nodes[i];
        if(facts.nodes[i].has(SemanticNodeFlag.hidden)) {i=facts.nodes[i].subtreeEnd-1;continue;}
        if(node.name!="a" || !visibleElement(source,facts,i) ||
                !classRole(node,"action") || !classRole(node,"action_reply")) continue;
        target=attr(node,"href");
        if(++witness!=1 || !tableTopicReplyAddress(target,route)) return false;
    }
    return witness==1;
}
private bool tableTopicContext(const ref HtmlTree source,const ref SemanticAnalysis facts,
        size_t root,bool top) pure {
    const ref node=source.nodes[root];
    if(node.name!="div" || foreignScope(node,facts,root)) return false;
    bool topicBox=classRole(node,"topic_box"),pathBar=classRole(node,"pathbar");
    if((!topicBox && !pathBar) || (top && !topicBox)) return false;
    size_t heading,context;
    for(size_t i=root+1;i<facts.nodes[root].subtreeEnd;i=facts.nodes[i].subtreeEnd) {
        if(!facts.nodes[i].visibleTextBytes || facts.nodes[i].has(SemanticNodeFlag.hidden)) continue;
        const ref child=source.nodes[i];
        if(foreignScope(child,facts,i)) return false;
        if(top && child.name=="h2") ++heading;
        else if(child.name=="div" && ((topicBox && classRole(child,"topic_box_content")) ||
                (pathBar && classRole(child,"pagination")))) ++context;
        else return false;
        for(size_t j=i+1;j<facts.nodes[i].subtreeEnd;++j) {
            const ref nested=source.nodes[j];
            const ref f=facts.nodes[j];
            if(f.has(SemanticNodeFlag.hidden)) continue;
            if(foreignScope(nested,facts,j)) return false;
            if(f.has(SemanticNodeFlag.heading) || (classRole(nested,"topic") && nested.name=="table") ||
                    (nested.name=="tr" && attr(nested,"id").length)) return false;
        }
    }
    return (top?heading==1:heading==0) && context==1;
}
private SemanticExtraction tableDiscussionForum(const ref HtmlTree source,const ref SemanticAnalysis facts) pure {
    SemanticExtraction none;none.abstained=true;
    if(!facts.valid || facts.nodes.length!=source.nodes.length || source.nodes.length>maxNodes) return none;
    size_t main=discussionNoSource;
    size_t[string] ids;
    foreach(i,ref const node;source.nodes) {
        foreach(ref const a;node.attributes) if(a.name=="id" && safeId(a.value)) ++ids[a.value];
        if(visibleElement(source,facts,i) &&
                (facts.nodes[i].has(SemanticNodeFlag.article) ||
                 facts.nodes[i].has(SemanticNodeFlag.articleBody))) return none;
        if(node.name=="main" && attr(node,"id")=="main" && visibleElement(source,facts,i)) {
            if(main!=discussionNoSource) return none;
            main=i;
        }
    }
    if(main==discussionNoSource || !uniqueSourceId(ids,"main") ||
            foreignScope(source.nodes[main],facts,main) || !tableProjectionSafe(source,facts,main)) return none;
    size_t table=discussionNoSource;
    size_t[] ancillary;
    // The topic heading/context, one native posting table and trailing
    // navigation are disjoint source roles under the same explicit main.
    // Every accepted visible context branch is retained as unassigned.
    size_t topContexts,bottomContexts,navigationContexts;
    string topReply,bottomReply,topicRoute,bottomRoute;
    for(size_t i=main+1;i<facts.nodes[main].subtreeEnd;i=facts.nodes[i].subtreeEnd) {
        const ref node=source.nodes[i];
        if(facts.nodes[i].has(SemanticNodeFlag.hidden)) continue;
        if(!facts.nodes[i].visibleTextBytes) {
            if(node.kind==HtmlNodeKind.element && node.name!="hr") return none;
            continue;
        }
        if(node.name=="table" && classRole(node,"topic")) {
            if(table!=discussionNoSource || foreignScope(node,facts,i)) return none;
            table=i;
        } else {
            bool top=table==discussionNoSource;
            if(!tableTopicContext(source,facts,i,top)) return none;
            if(top) {
                if(++topContexts!=1 || !tableTopicWitness(source,facts,i,topReply,topicRoute)) return none;
            } else if(classRole(node,"topic_box")) {
                if(++bottomContexts!=1 || navigationContexts ||
                        !tableTopicWitness(source,facts,i,bottomReply,bottomRoute)) return none;
            } else if(!bottomContexts || ++navigationContexts!=1) return none;
            ancillary~=i;
        }
    }
    if(table==discussionNoSource || topContexts!=1 || bottomContexts!=1 ||
            topReply!=bottomReply || topicRoute!=bottomRoute ||
            outsidePrimaryEvidence(source,facts,main)) return none;
    size_t rows=discussionNoSource;
    for(size_t i=table+1;i<facts.nodes[table].subtreeEnd;i=facts.nodes[i].subtreeEnd) {
        if(facts.nodes[i].has(SemanticNodeFlag.hidden)) continue;
        if(!facts.nodes[i].visibleTextBytes) {
            if(source.nodes[i].kind==HtmlNodeKind.element) return none;
            continue;
        }
        if(source.nodes[i].name!="tbody" || rows!=discussionNoSource ||
                foreignScope(source.nodes[i],facts,i)) return none;
        rows=i;
    }
    if(rows==discussionNoSource) return none;
    ConventionalPost[] posts;
    string route;bool hasRoute;
    for(size_t i=rows+1;i<facts.nodes[rows].subtreeEnd;i=facts.nodes[i].subtreeEnd) {
        if(facts.nodes[i].has(SemanticNodeFlag.hidden)) continue;
        if(!facts.nodes[i].visibleTextBytes) {
            if(source.nodes[i].kind==HtmlNodeKind.element) return none;
            continue;
        }
        auto post=tablePost(source,facts,ids,i,route,hasRoute);
        if(post.root==discussionNoSource || posts.length==maxSemanticReplies) return none;
        posts~=post;
    }
    if(posts.length<2 || !hasRoute || route!=topicRoute) return none;
    SemanticRegion region;
    if(!appendConventionalRegion(source,facts,main,discussionNoSource,posts,ancillary,region)) return none;
    SemanticExtraction found;found.regions=[region];found.discussionEvidence=true;
    return found;
}

// SMF's legacy topic projection uses a moderation form, independently
// witnessed topic/message permalink and explicit per-message body IDs.
// A source-local opaque ID is never promoted to a different owner.
private bool legacySmfAction(string action, out string base, out string topic) pure {
    size_t q;
    while (q < action.length && action[q] != '?') ++q;
    if (q == action.length) return false;
    base = action[0 .. q];
    enum endpoint = "/index.php";
    if (base.length < endpoint.length || base[$ - endpoint.length .. $] != endpoint ||
            !tableRoutePrefix(base[0 .. $ - endpoint.length])) return false;
    enum prefix = "action=quickmod2;topic=";
    auto query = action[q + 1 .. $];
    if (query.length <= prefix.length || query[0 .. prefix.length] != prefix) return false;
    auto topicPage = query[prefix.length .. $];
    size_t dot;
    while (dot < topicPage.length && topicPage[dot] != '.') ++dot;
    if (dot == topicPage.length || !allDigits(topicPage[0 .. dot]) ||
            !allDigits(topicPage[dot + 1 .. $])) return false;
    topic = topicPage[0 .. dot];
    return true;
}

private bool legacySmfDirect(const ref HtmlTree source, const ref SemanticAnalysis facts,
        size_t root, string role, out size_t found) pure {
    found = discussionNoSource;
    for (size_t i = root + 1; i < facts.nodes[root].subtreeEnd; i = facts.nodes[i].subtreeEnd) {
        if (!visibleElement(source, facts, i)) continue;
        if (classRole(source.nodes[i], role)) {
            if (found != discussionNoSource || foreignScope(source.nodes[i], facts, i)) return false;
            found = i;
        }
    }
    return found != discussionNoSource;
}

private ConventionalPost legacySmfPost(const ref HtmlTree source, const ref SemanticAnalysis facts,
        const size_t[string] ids, size_t card, string base, string topic) pure {
    const ref node = source.nodes[card];
    if (node.name != "div" || (!classRole(node, "windowbg") && !classRole(node, "windowbg2")) ||
            foreignScope(node, facts, card) || !tableProjectionSafe(source, facts, card))
        return ConventionalPost.init;
    size_t wrapper, poster, area, header, info, post, body;
    if (!legacySmfDirect(source, facts, card, "post_wrapper", wrapper) ||
        !legacySmfDirect(source, facts, wrapper, "poster", poster) ||
        !legacySmfDirect(source, facts, wrapper, "postarea", area) ||
        !legacySmfDirect(source, facts, area, "flow_hidden", header) ||
        !legacySmfDirect(source, facts, header, "keyinfo", info) ||
        !legacySmfDirect(source, facts, area, "post", post) ||
        !legacySmfDirect(source, facts, post, "inner", body) || poster >= area || info >= body ||
        !authoredBodyScope(source, facts, body, false))
        return ConventionalPost.init;
    for (size_t i = card + 1; i < facts.nodes[card].subtreeEnd; ++i) {
        if (i == body) { i = facts.nodes[i].subtreeEnd - 1; continue; }
        if (facts.nodes[i].has(SemanticNodeFlag.hidden)) { i = facts.nodes[i].subtreeEnd - 1; continue; }
        if (foreignScope(source.nodes[i], facts, i)) return ConventionalPost.init;
    }
    auto bodyId = attr(source.nodes[body], "id");
    if (bodyId.length <= 4 || bodyId[0 .. 4] != "msg_" || !allDigits(bodyId[4 .. $]) ||
            !uniqueSourceId(ids, bodyId)) return ConventionalPost.init;
    auto message = bodyId[4 .. $], anchorId = "msg" ~ message;
    if (!uniqueSourceId(ids, anchorId) || (hasAttribute(node, "id") && attr(node, "id") != anchorId))
        return ConventionalPost.init;
    size_t subject = discussionNoSource, posted = discussionNoSource;
    bool dateConflict;
    for (size_t i = info + 1; i < facts.nodes[info].subtreeEnd; ++i) {
        const ref child = source.nodes[i];
        if (facts.nodes[i].has(SemanticNodeFlag.hidden)) { i = facts.nodes[i].subtreeEnd - 1; continue; }
        if (child.name == "h5" && attr(child, "id") == "subject_" ~ message &&
                uniqueSourceId(ids, attr(child, "id")) && child.parentIndex == info) {
            if (subject != discussionNoSource) return ConventionalPost.init;
            subject = i;
        }
        if (child.name == "time" && visibleElement(source, facts, i)) {
            if (posted != discussionNoSource || attr(child, "itemprop") != "datePublished" ||
                    hasAttribute(child, "name") || hasAttribute(child, "property") ||
                    !explicitMachineDate(attr(child, "datetime"))) dateConflict = true;
            else posted = i;
        }
    }
    if (subject == discussionNoSource) return ConventionalPost.init;
    size_t subjectLinks;
    foreach (i; subject + 1 .. facts.nodes[subject].subtreeEnd) {
        const ref child = source.nodes[i];
        if (child.name != "a" || !visibleElement(source, facts, i)) continue;
        if (++subjectLinks != 1 || attr(child, "href") != base ~ "?topic=" ~ topic ~ ".msg" ~ message ~ "#" ~ anchorId)
            return ConventionalPost.init;
    }
    if (subjectLinks != 1) return ConventionalPost.init;
    size_t authorHeading = discussionNoSource, author = discussionNoSource, extras;
    for (size_t i = poster + 1; i < facts.nodes[poster].subtreeEnd; i = facts.nodes[i].subtreeEnd) {
        const ref child = source.nodes[i];
        if (facts.nodes[i].has(SemanticNodeFlag.hidden)) continue;
        if (child.name == "h4" && visibleElement(source, facts, i)) {
            if (authorHeading != discussionNoSource) return ConventionalPost.init;
            authorHeading = i;
        }
        if (child.name == "ul" && attr(child, "id") == bodyId ~ "_extra_info" &&
                uniqueSourceId(ids, attr(child, "id"))) ++extras;
    }
    if (authorHeading == discussionNoSource || extras != 1) return ConventionalPost.init;
    auto authorPrefix = base ~ "?action=profile;u=";
    for (size_t i = authorHeading + 1; i < facts.nodes[authorHeading].subtreeEnd; ++i) {
        const ref child = source.nodes[i];
        if (child.name != "a" || !visibleElement(source, facts, i)) continue;
        auto href = attr(child, "href");
        if (author != discussionNoSource || child.parentIndex != authorHeading ||
            href.length <= authorPrefix.length || href[0 .. authorPrefix.length] != authorPrefix ||
            !allDigits(href[authorPrefix.length .. $])) return ConventionalPost.init;
        author = i;
    }
    if (author == discussionNoSource) return ConventionalPost.init;
    size_t bytes;
    auto authorText = conventionalPlain(source, facts, author, bytes, maxSemanticReplyFieldBytes);
    if (!authorText.length || conventionalPlain(source, facts, authorHeading, bytes, maxSemanticReplyFieldBytes) != authorText)
        return ConventionalPost.init;
    if (dateConflict) posted = discussionNoSource;
    return ConventionalPost(card, body, author, posted, authorText,
        posted == discussionNoSource ? null : attr(source.nodes[posted], "datetime"), null);
}

private SemanticExtraction legacySmfForum(const ref HtmlTree source, const ref SemanticAnalysis facts,
        bool carryUnassignedContext = false) pure {
    SemanticExtraction none; none.abstained = true;
    if (!facts.valid || facts.nodes.length != source.nodes.length || source.nodes.length > maxNodes) return none;
    size_t[string] ids;
    size_t collection = discussionNoSource;
    foreach (i, ref const node; source.nodes) {
        foreach (ref const a; node.attributes) if (a.name == "id" && safeId(a.value)) ++ids[a.value];
        if (visibleElement(source, facts, i) && (facts.nodes[i].has(SemanticNodeFlag.article) ||
                facts.nodes[i].has(SemanticNodeFlag.articleBody))) return none;
        if (node.name == "div" && attr(node, "id") == "forumposts" && visibleElement(source, facts, i)) {
            if (collection != discussionNoSource) return none;
            collection = i;
        }
    }
    if (collection == discussionNoSource || !uniqueSourceId(ids, "forumposts") ||
            foreignScope(source.nodes[collection], facts, collection)) return none;
    size_t heading = discussionNoSource, form = discussionNoSource;
    for (size_t i = collection + 1; i < facts.nodes[collection].subtreeEnd; i = facts.nodes[i].subtreeEnd) {
        if (facts.nodes[i].has(SemanticNodeFlag.hidden)) continue;
        const ref node = source.nodes[i];
        if (node.kind == HtmlNodeKind.text && !facts.nodes[i].visibleTextBytes) continue;
        if (node.name == "div" && classRole(node, "cat_bar") && heading == discussionNoSource &&
                tableProjectionSafe(source, facts, i) && !foreignScope(node, facts, i)) heading = i;
        else if (node.name == "form" && attr(node, "id") == "quickModForm" && attr(node, "method") == "post" &&
                uniqueSourceId(ids, "quickModForm") && form == discussionNoSource) form = i;
        else return none;
    }
    if (heading == discussionNoSource || form == discussionNoSource || heading >= form) return none;
    string base, topic;
    if (!legacySmfAction(attr(source.nodes[form], "action"), base, topic)) return none;
    ConventionalPost[] posts;
    size_t[] ancillary;
    string nextAnchor;
    foreach (i; form + 1 .. facts.nodes[form].subtreeEnd) {
        if (source.nodes[i].parentIndex != form || facts.nodes[i].has(SemanticNodeFlag.hidden)) continue;
        const ref node = source.nodes[i];
        if (node.kind == HtmlNodeKind.text && !facts.nodes[i].visibleTextBytes) continue;
        if (node.name == "hr" && classRole(node, "post_separator") && !facts.nodes[i].visibleTextBytes) {
            if (!posts.length || nextAnchor.length) return none;
            ancillary ~= i; continue;
        }
        if (node.name == "a" && !facts.nodes[i].visibleTextBytes && !attr(node, "href").length) {
            auto id = attr(node, "id");
            if (nextAnchor.length || !posts.length || id.length <= 3 || id[0 .. 3] != "msg" ||
                    !allDigits(id[3 .. $]) || !uniqueSourceId(ids, id)) return none;
            nextAnchor = id; ancillary ~= i; continue;
        }
        auto post = legacySmfPost(source, facts, ids, i, base, topic);
        if (post.root == discussionNoSource || posts.length == maxSemanticReplies) return none;
        auto id = attr(source.nodes[post.body], "id");
        if (posts.length && nextAnchor != "msg" ~ id[4 .. $]) return none;
        nextAnchor = null; posts ~= post;
    }
    if (posts.length < 2 || nextAnchor.length) return none;
    if (carryUnassignedContext) {
        DiscussionUnassignedContextV1[] ctx;
        if (!collectUnassignedContextOutsideRoot(source, facts, collection, ctx)) return none;
    } else if (outsidePrimaryEvidence(source, facts, collection)) {
        return none;
    }
    SemanticRegion region;
    if (!appendConventionalRegion(source, facts, collection, heading, posts, ancillary, region)) return none;
    SemanticExtraction found; found.regions = [region]; found.discussionEvidence = true;
    return found;
}

/// Existing explicit discussion decisions remain authoritative. Only the
/// experimental graph path may recover a fully witnessed conventional
/// topic when the existing architecture retained no discussion region.
package SemanticExtraction extractGeneralizedDiscussionBlocksFromFacts(const ref HtmlTree source,
        const ref SemanticAnalysis facts, bool* newlyAdmitted = null, bool additionalProtocols = false,
        bool carryUnassignedContext = false) pure {
    // Only an independently witnessed new conventional region may set
    // this marker. The stage uses it to preserve prior editorial fallback
    // when the projected residual still contains a primary selection.
    if(newlyAdmitted !is null) *newlyAdmitted=false;
    auto prior=extractDiscussionBlocksArchitectureFromFacts(source,facts);
    if(prior.limitExceeded || prior.regions.length) return prior;
    auto candidate=conventionalForum(source,facts);
    if(!candidate.regions.length && facts.valid && facts.nodes.length==source.nodes.length)
        candidate=bbpressForum(source,facts);
    if(additionalProtocols && !candidate.regions.length)
        candidate=tableDiscussionForum(source,facts);
    if(additionalProtocols && carryUnassignedContext && !candidate.regions.length)
        candidate=legacySmfForum(source,facts,true);
    if(candidate.regions.length) {
        if(newlyAdmitted !is null) *newlyAdmitted=true;
        return candidate;
    }
    return prior;
}

/// Source-only public facade for native proof; no external trusted facts.
SemanticExtraction extractGeneralizedDiscussionBlocks(const ref HtmlTree source,
        bool additionalProtocols = false, bool carryUnassignedContext = false) pure {
    auto facts=analyzeSemanticHtml(source);
    return extractGeneralizedDiscussionBlocksFromFacts(source,facts,null,additionalProtocols,carryUnassignedContext);
}

/// Validate exact region provenance before deriving owned graph fields.
/// All returned strings and arrays are independently D-owned. No raw or
/// parser-owned storage escapes. Complexity O(source + retained + replies)
/// plus bounded DOM ancestry for explicit modified-role candidates.
/// Public safe source-only facade. The caller selects a source root, not
/// mutable facts or a purported region capable of forging source authority.
DiscussionGraphV1 buildDiscussionGraph(const ref HtmlTree source, size_t sourceRoot,
        bool architecture = false, bool generalized = false, bool additionalProtocols = false,
        bool carryUnassignedContext = false) pure {
    auto facts = analyzeSemanticHtml(source);
    if (!facts.valid) return DiscussionGraphV1.init;
    auto extracted = generalized ? extractGeneralizedDiscussionBlocksFromFacts(source,facts,null,additionalProtocols,carryUnassignedContext) :
        architecture ? extractDiscussionBlocksArchitectureFromFacts(source, facts) : extractDiscussionBlocks(source,facts);
    foreach (ref const region; extracted.regions)
        if (region.sourceRoot == sourceRoot)
            return buildDiscussionGraphFromFacts(source,facts,region,generalized,additionalProtocols,carryUnassignedContext);
    return DiscussionGraphV1.init;
}

/// Package-only trusted seam for the already source-owned parser/pipeline.
/// Shared facts and region have been produced from the same parse and must
/// never be supplied by an external caller.
package DiscussionGraphV1 buildDiscussionGraphFromFacts(const ref HtmlTree source,
        const ref SemanticAnalysis analysis, const ref SemanticRegion region, bool generalized = false,
        bool additionalProtocols = false, bool carryUnassignedContext = false) pure {
    if (!analysis.valid || source.nodes.length != analysis.nodes.length || source.nodes.length > maxNodes ||
            (region.kind != SemanticRegionKind.discussion && region.kind != SemanticRegionKind.forum) ||
            !region.sourceNodes.length || region.sourceNodes.length != region.tree.nodes.length ||
            region.sourceNodes[0] != region.sourceRoot || region.replies.length > maxSemanticReplies ||
            region.sourceRoot >= source.nodes.length) return DiscussionGraphV1.init;
    const n = source.nodes.length;
    foreach (i, ref const node; source.nodes) {
        auto end = analysis.nodes[i].subtreeEnd;
        auto p = node.parentIndex;
        if (end <= i || end > n || (p != discussionNoSource &&
                (p >= i || analysis.nodes[p].subtreeEnd < end))) return DiscussionGraphV1.init;
    }
    auto retained = new size_t[n];
    retained[] = discussionNoSource;
    foreach (i, src; region.sourceNodes) {
        if (src >= n || src >= analysis.nodes[region.sourceRoot].subtreeEnd ||
                (i && src <= region.sourceNodes[i-1]) || analysis.nodes[src].has(SemanticNodeFlag.hidden))
            return DiscussionGraphV1.init;
        const ref original = source.nodes[src];
        const ref copy = region.tree.nodes[i];
        if (original.kind != copy.kind || original.name != copy.name || original.text != copy.text ||
                original.attributes != copy.attributes) return DiscussionGraphV1.init;
        auto p = original.parentIndex;
        auto remapped = p == discussionNoSource ? p : retained[p];
        if (copy.parentIndex != remapped || (i && remapped == discussionNoSource)) return DiscussionGraphV1.init;
        retained[src] = i;
    }
    auto atRoot = new size_t[region.tree.nodes.length];
    atRoot[] = discussionNoSource;
    string[] ids = new string[region.replies.length];
    size_t[string] idOrdinal;
    size_t aggregate;
    foreach (ordinal, ref const reply; region.replies) {
        auto root = reply.sourceRoot;
        if (root >= n || retained[root] == discussionNoSource ||
                (ordinal && root <= region.replies[ordinal-1].sourceRoot) ||
                (reply.parentReply != discussionNoSource && reply.parentReply >= ordinal) ||
                reply.body.length > maxSemanticReplyBodyBytes || reply.body.length > maxSemanticReplyAggregateBytes - aggregate)
            return DiscussionGraphV1.init;
        aggregate += reply.body.length;
        atRoot[retained[root]] = ordinal;
        bool duplicated;
        auto id = uniqueAttribute(source.nodes[root], "id", duplicated);
        if (!duplicated && safeId(id)) {
            ids[ordinal] = id;
            if (id in idOrdinal) idOrdinal[id] = discussionNoSource;
            else idOrdinal[id] = ordinal;
        }
    }
    // Reject ambiguity globally, not just among preceding replies. A
    // duplicated future or non-reply source ID is not a valid target.
    size_t[string] idCount;
    foreach (ref const node; source.nodes) foreach (ref const attr; node.attributes)
        if (attr.name == "id" && attr.value in idOrdinal) ++idCount[attr.value];
    auto owners = new size_t[region.tree.nodes.length];
    owners[] = discussionNoSource;
    auto result = DiscussionGraphV1(false, region.sourceRoot, new DiscussionVertexV1[region.replies.length]);
    foreach (ordinal, ref const reply; region.replies) {
        ref v = result.vertices[ordinal];
        v.sourceRoot = reply.sourceRoot;
        v.body = reply.body.idup;
        if (ids[ordinal].length && idCount[ids[ordinal]] == 1) v.sourceId = ids[ordinal].idup;
        bool malformedParent;
        auto explicitParent = uniqueAttribute(source.nodes[reply.sourceRoot], "data-parent-id", malformedParent);
        if (hasAttribute(source.nodes[reply.sourceRoot], "data-parent-id")) {
            auto target = explicitParent in idOrdinal;
            if (!malformedParent && target !is null && *target < ordinal && idCount[explicitParent] == 1 &&
                    reply.parentReply == *target) {
                v.parentOrdinal = *target;
                v.parentEvidence = DiscussionParentEvidence.explicitId;
            }
        } else if (reply.parentReply != discussionNoSource) {
            v.parentOrdinal = reply.parentReply;
            v.parentEvidence = DiscussionParentEvidence.retainedStructure;
        }
    }
    foreach (i, ref const node; region.tree.nodes) {
        auto owner = atRoot[i];
        if (owner == discussionNoSource && node.parentIndex != discussionNoSource) owner = owners[node.parentIndex];
        owners[i] = owner;
        if (owner == discussionNoSource) continue;
        result.vertices[owner].ownedNodes ~= region.sourceNodes[i];
    }
    bool ownedField(size_t sourceNode, size_t ordinal) pure {
        return sourceNode < n && retained[sourceNode] != discussionNoSource && owners[retained[sourceNode]] == ordinal;
    }
    foreach (ordinal, ref const reply; region.replies) {
        ref v = result.vertices[ordinal];
        if (reply.bodySource != discussionNoSource) {
            if (!ownedField(reply.bodySource, ordinal)) return DiscussionGraphV1.init;
            v.bodySource = reply.bodySource;
        }
        if (reply.author.length) {
            if (reply.author.length > maxSemanticReplyFieldBytes || !ownedField(reply.authorSource, ordinal)) return DiscussionGraphV1.init;
            addField(v.author, reply.author, reply.authorSource);
        }
        if (reply.timestamp.length) {
            if (reply.timestamp.length > maxSemanticReplyFieldBytes || !ownedField(reply.timestampSource, ordinal)) return DiscussionGraphV1.init;
            addField(v.posted, reply.timestamp, reply.timestampSource);
        }
    }
    // Identify at most one independent explicit body per reply.
    // Preserve legacy replay body plus outside-body evidence, rather
    // than interpreting every unmatched surrounding string as chrome.
    auto selectedBody = new size_t[region.replies.length];
    selectedBody[] = discussionNoSource;
    auto ambiguousBody = new bool[region.replies.length];
    auto conventionalBody = new bool[region.replies.length];
    if(generalized && region.kind==SemanticRegionKind.forum && classRole(source.nodes[region.sourceRoot],"page-body") &&
            attr(source.nodes[region.sourceRoot],"role")=="main") {
        foreach(ordinal,ref const reply;region.replies) {
            auto root=reply.sourceRoot, body=reply.bodySource;
            auto id=attr(source.nodes[root],"id");
            if(id.length<2 || id[0]!='p' || !allDigits(id[1..$]) ||
                    !classRole(source.nodes[root],"post") || body==discussionNoSource ||
                    !ownedField(body,ordinal) || !classRole(source.nodes[body],"content")) continue;
            auto parent=source.nodes[body].parentIndex;
            if(parent==discussionNoSource || attr(source.nodes[parent],"id")!="post_content"~id[1..$]) continue;
            selectedBody[ordinal]=body;
            conventionalBody[ordinal]=true;
        }
    }
    bool bbpressRegion;
    if(generalized && region.kind==SemanticRegionKind.forum) {
        for(size_t i=region.sourceRoot+1;i<analysis.nodes[region.sourceRoot].subtreeEnd;i=analysis.nodes[i].subtreeEnd)
            bbpressRegion |= attr(source.nodes[i],"id")=="bbpress-forums";
    }
    if(bbpressRegion) {
        foreach(ordinal,ref const reply;region.replies) {
            auto root=reply.sourceRoot, body=reply.bodySource;
            auto id=attr(source.nodes[root],"id");
            if(id.length<=5 || id[0..5]!="post-" || !allDigits(id[5..$]) ||
                    !classRole(source.nodes[root],id) || body==discussionNoSource ||
                    !ownedField(body,ordinal) || source.nodes[body].parentIndex!=root) continue;
            if(!((classRole(source.nodes[root],"type-topic") && classRole(source.nodes[body],"bbp-topic-content")) ||
                 (classRole(source.nodes[root],"type-reply") && classRole(source.nodes[body],"bbp-reply-content")))) continue;
            selectedBody[ordinal]=body;
            conventionalBody[ordinal]=true;
        }
    }
    if(generalized && additionalProtocols && region.kind==SemanticRegionKind.forum &&
            source.nodes[region.sourceRoot].name=="main" && attr(source.nodes[region.sourceRoot],"id")=="main") {
        foreach(ordinal,ref const reply;region.replies) {
            auto root=reply.sourceRoot, body=reply.bodySource;
            if(body==discussionNoSource || !ownedField(body,ordinal) ||
                    source.nodes[root].name!="tr" || source.nodes[body].name!="div" ||
                    !classRole(source.nodes[body],"text")) continue;
            auto id=attr(source.nodes[root],"id");auto cell=source.nodes[body].parentIndex;
            if(id.length<=5 || id[0..5]!="post-" || !allDigits(id[5..$]) || cell==discussionNoSource ||
                    source.nodes[cell].name!="td" || !classRole(source.nodes[cell],"post") ||
                    source.nodes[cell].parentIndex!=root) continue;
            selectedBody[ordinal]=body;conventionalBody[ordinal]=true;
        }
    }
    if(generalized && additionalProtocols && carryUnassignedContext && region.kind==SemanticRegionKind.forum &&
            attr(source.nodes[region.sourceRoot],"id")=="forumposts") {
        foreach(ordinal,ref const reply;region.replies) {
            auto root=reply.sourceRoot, body=reply.bodySource;
            if(body==discussionNoSource || !ownedField(body,ordinal) ||
                source.nodes[root].name!="div" ||
                (!classRole(source.nodes[root],"windowbg") && !classRole(source.nodes[root],"windowbg2")) ||
                !classRole(source.nodes[body],"inner")) continue;
            selectedBody[ordinal]=body;conventionalBody[ordinal]=true;
        }
    }
    foreach (i, owner; owners) {
        if (owner == discussionNoSource || ambiguousBody[owner] || conventionalBody[owner]) continue;
        auto src = region.sourceNodes[i];
        if (src == region.replies[owner].sourceRoot || !bodyRole(source.nodes[src]) ||
                !analysis.nodes[src].visibleTextBytes) continue;
        bool local;
        for (size_t p = region.tree.nodes[i].parentIndex; p != discussionNoSource && owners[p] == owner;
                p = region.tree.nodes[p].parentIndex) {
            auto original = region.sourceNodes[p];
            if (original == region.replies[owner].sourceRoot) { local = true; break; }
            if (hasAttribute(source.nodes[original],"itemscope") ||
                    analysis.nodes[original].has(SemanticNodeFlag.reply) ||
                    analysis.nodes[original].has(SemanticNodeFlag.discussion)) break;
        }
        if (!local) continue;
        auto prev = selectedBody[owner];
        if (prev == discussionNoSource) selectedBody[owner] = src;
        else if (src >= analysis.nodes[prev].subtreeEnd) {
            selectedBody[owner] = discussionNoSource;
            ambiguousBody[owner] = true;
        }
    }
    auto explicitBodies = new ProjectedText[region.replies.length];
    auto outsideBodies = new ProjectedText[region.replies.length];
    size_t projectionBytes;
    foreach (i, owner; owners) {
        if (owner == discussionNoSource || ambiguousBody[owner] ||
                selectedBody[owner] == discussionNoSource) continue;
        auto src = region.sourceNodes[i];
        auto body = selectedBody[owner];
        bool inside = src > body && src < analysis.nodes[body].subtreeEnd;
        auto projection = inside ? &explicitBodies[owner] : &outsideBodies[owner];
        if(conventionalBody[owner] && (region.tree.nodes[i].name=="br" || region.tree.nodes[i].name=="hr")) {
            if(projection.bytes.length) projection.pending=true;
            continue;
        }
        if(region.tree.nodes[i].kind != HtmlNodeKind.text) continue;
        size_t block = region.replies[owner].sourceRoot;
        // Block boundary changes preserve a separating space. Every
        // retained text node contributes once to one projection.
        for (size_t p = region.tree.nodes[i].parentIndex; p != discussionNoSource && owners[p] == owner;
                p = region.tree.nodes[p].parentIndex)
            if (blockForPlain(region.tree.nodes[p].name)) { block = region.sourceNodes[p]; break; }
        if (!projection.append(region.tree.nodes[i].text,block,projectionBytes))
            return DiscussionGraphV1.init;
    }
    foreach (ordinal,ref v; result.vertices) {
        if (explicitBodies[ordinal].bytes.length) {
            v.explicitBodySource = selectedBody[ordinal];
            v.explicitBody = explicitBodies[ordinal].bytes.idup;
            if (outsideBodies[ordinal].bytes.length)
                v.outsideBodyText = outsideBodies[ordinal].bytes.idup;
        }
    }
    foreach (i, owner; owners) {
        if (owner == discussionNoSource || !modifiedField(source, analysis, region, owners, i, owner)) continue;
        auto original = region.sourceNodes[i];
        bool duplicate;
        auto value = uniqueAttribute(source.nodes[original], "datetime", duplicate);
        if (!duplicate && explicitMachineDate(value)) addField(result.vertices[owner].modified, value, original);
    }
    // Explicit dateModified meta fields may be nonrendered by design.
    // A verified posted <time> supplies the authority anchor: only its
    // exact source siblings under the same retained reply-owned parent
    // are considered. An arbitrary hidden meta element or a foreign/body
    // scope cannot lend a modification date to a reply.
    foreach (ordinal,ref v; result.vertices) {
        if (v.posted.state != DiscussionFieldState.present) continue;
        auto postedSource=v.posted.sourceNode;
        const ref postedNode=source.nodes[postedSource];
        bool duplicatePosted;
        auto postedDate=uniqueAttribute(postedNode,"datetime",duplicatePosted);
        if (postedNode.name!="time" || duplicatePosted || postedDate!=v.posted.value ||
                !explicitMachineDate(postedDate) || hasAttribute(postedNode,"itemscope") ||
                hasAttribute(postedNode,"name") || hasAttribute(postedNode,"property") ||
                uniqueAttribute(postedNode,"itemprop",duplicatePosted)!="datePublished" || duplicatePosted) continue;
        auto parent=postedNode.parentIndex;
        if (!ownedField(parent,ordinal)) continue;
        if (v.explicitBodySource!=discussionNoSource &&
                parent>=v.explicitBodySource && parent<analysis.nodes[v.explicitBodySource].subtreeEnd) continue;
        for (size_t i=parent+1;i<analysis.nodes[parent].subtreeEnd;i=analysis.nodes[i].subtreeEnd) {
            const ref node=source.nodes[i];
            if (node.name!="meta" || (retained[i]!=discussionNoSource && owners[retained[i]]!=ordinal) ||
                    hasAttribute(node,"itemscope") || hasAttribute(node,"name") ||
                    hasAttribute(node,"property") || hasAttribute(node,"http-equiv") ||
                    hasAttribute(node,"hidden") || hasAttribute(node,"style") || hasAttribute(node,"aria-hidden")) continue;
            bool duplicate;
            if (uniqueAttribute(node,"itemprop",duplicate)!="dateModified" || duplicate) continue;
            auto value=uniqueAttribute(node,"content",duplicate);
            if (duplicate || !explicitMachineDate(value)) continue;
            v.explicitMetadataNodes ~= i;
            addField(v.modified,value,i);
        }
    }
    if (region.explicitEditorialOwner != discussionNoSource) {
        auto editorial = region.explicitEditorialOwner;
        if (editorial >= n || retained[editorial] != discussionNoSource ||
                !explicitEditorialType(source.nodes[editorial]) ||
                analysis.nodes[editorial].has(SemanticNodeFlag.hidden) ||
                (editorial >= region.sourceRoot && editorial < analysis.nodes[region.sourceRoot].subtreeEnd) ||
                (region.sourceRoot >= editorial && region.sourceRoot < analysis.nodes[editorial].subtreeEnd))
            return DiscussionGraphV1.init;
        bool duplicate;
        auto id=uniqueAttribute(source.nodes[region.sourceRoot],"id",duplicate);
        if (duplicate || !safeId(id)) return DiscussionGraphV1.init;
        size_t ownerRefs, targets;
        foreach (ref const node; source.nodes) foreach (ref const a; node.attributes) {
            if (a.name=="id" && a.value==id) ++targets;
            if (a.name=="itemref" && hasAttribute(node,"itemscope")) ownerRefs+=countExactToken(a.value,id);
        }
        auto sourceRefs=uniqueAttribute(source.nodes[editorial],"itemref",duplicate);
        if (duplicate || targets!=1 || ownerRefs!=1 || countExactToken(sourceRefs,id)!=1)
            return DiscussionGraphV1.init;
        result.explicitEditorialOwner = editorial;
    }
    if (generalized && additionalProtocols && carryUnassignedContext &&
            region.kind == SemanticRegionKind.forum) {
        if (!collectUnassignedContextOutsideRoot(source, analysis, region.sourceRoot, result.unassignedContext))
            return DiscussionGraphV1.init;
    }
    result.valid = true;
    return result;
}

unittest {
    import effects.html_tree : parseHtml;
    import effects.html_semantic_features : analyzeSemanticHtml;
    import effects.html_semantic_blocks : extractDiscussionBlocks;
    import std.algorithm.searching : canFind;
    enum root = `<section class="comments"><div id="first" itemscope itemtype="https://schema.org/Comment">
      <span itemprop="author">Fixture Reader</span><time itemprop="datePublished" datetime="2026-02-01T09:00:00Z">February 1</time>
      <time itemprop="dateModified" datetime="2026-02-02T09:00:00Z">Edited February 2</time>
      <p itemprop="text">The original reader explains the timetable and asks about the next meeting.</p>
      <div id="second" data-parent-id="first" itemscope itemtype="https://schema.org/Comment"><span itemprop="author">Fixture Child</span>
      <time itemprop="datePublished" datetime="2026-02-03T10:00:00Z">February 3</time>
      <p itemprop="text">The child answers the question and describes another date <time itemprop="dateModified" datetime="2026-02-04">February 4</time> in the body.</p></div>
      </div></section>`;
    auto parsed = parseHtml(cast(const(ubyte)[]) root);
    assert(parsed.isParsed);
    auto facts = analyzeSemanticHtml(parsed.tree);
    auto result = extractDiscussionBlocks(parsed.tree, facts);
    assert(result.regions.length == 1 && result.regions[0].replies.length == 2);
    auto graph = buildDiscussionGraphFromFacts(parsed.tree, facts, result.regions[0]);
    assert(graph.valid && graph.vertices.length == 2);
    const ref first = graph.vertices[0]; const ref second = graph.vertices[1];
    assert(first.sourceId == "first" && second.sourceId == "second");
    assert(first.author.value == "Fixture Reader" && first.posted.value == "2026-02-01T09:00:00Z");
    assert(first.modified.value == "2026-02-02T09:00:00Z" && first.modified.state == DiscussionFieldState.present);
    assert(second.modified.state == DiscussionFieldState.unknown);
    assert(second.parentEvidence == DiscussionParentEvidence.explicitId && second.parentOrdinal == 0);
    assert(second.body.canFind("February 4"));
    assert(!first.ownedNodes.canFind(second.sourceRoot));
    assert(first.ownedNodes.canFind(first.modified.sourceNode));
    assert(first.explicitBody == "The original reader explains the timetable and asks about the next meeting.");
    assert(first.outsideBodyText.canFind("Edited February 2"));
    assert(second.explicitBody.canFind("February 4"));
    assert(!first.explicitBody.canFind("The child answers"));
    assert(first.explicitBodySource != first.modified.sourceNode);
    // The graph never lends metadata from a different retained reply.
    auto corrupted = result.regions[0];
    corrupted.replies = corrupted.replies.dup;
    corrupted.replies[0].authorSource = second.author.sourceNode;
    assert(!buildDiscussionGraphFromFacts(parsed.tree, facts, corrupted).valid);

    // An ID duplicate outside the thread invalidates explicit parent
    // resolution, even if the old forward-only relation was accepted.
    auto duplicate = parseHtml(cast(const(ubyte)[])(root ~ `<div id="first">Duplicate ID elsewhere</div>`));
    auto duplicateFacts = analyzeSemanticHtml(duplicate.tree);
    auto duplicateRegion = extractDiscussionBlocks(duplicate.tree, duplicateFacts).regions[0];
    auto duplicateGraph = buildDiscussionGraphFromFacts(duplicate.tree, duplicateFacts, duplicateRegion);
    assert(duplicateGraph.valid && duplicateGraph.vertices.length == 2);
    assert(!duplicateGraph.vertices[0].sourceId.length);
    assert(duplicateGraph.vertices[1].parentOrdinal == discussionNoSource);
    assert(duplicateGraph.vertices[1].parentEvidence == DiscussionParentEvidence.unknown);
}

unittest {
    import effects.html_tree : parseHtml;
    import effects.html_semantic_features : analyzeSemanticHtml;
    import effects.html_semantic_blocks : extractDiscussionBlocks;
    enum prefix = `<section class="comments"><div itemscope itemtype="https://schema.org/Comment" id="r"><span itemprop="author">Fixture Reader</span><time itemprop="datePublished" datetime="2026-01-01">January 1</time>`;
    enum body = `<p itemprop="text">The reader offers feedback on the public timetable and asks for a correction.</p></div></section>`;
    auto graph(string fields) {
        auto parsed = parseHtml(cast(const(ubyte)[])(prefix ~ fields ~ body));
        auto facts = analyzeSemanticHtml(parsed.tree);
        auto result = extractDiscussionBlocks(parsed.tree, facts);
        assert(result.regions.length == 1 && result.regions[0].replies.length == 1);
        return buildDiscussionGraphFromFacts(parsed.tree, facts, result.regions[0]);
    }
    enum edited = `<time itemprop="dateModified" datetime="2026-02-28T11:00:00+05:30">February 28</time>`;
    auto valid = graph(edited);
    assert(valid.valid && valid.vertices[0].modified.state == DiscussionFieldState.present);
    auto inconsistent = graph(edited ~ `<time itemprop="dateModified" datetime="2026-03-01">March 1</time>`);
    assert(inconsistent.valid && inconsistent.vertices[0].modified.state == DiscussionFieldState.conflicting &&
        !inconsistent.vertices[0].modified.value.length && inconsistent.vertices[0].modified.sourceNode == discussionNoSource);
    foreach (malformed; [ `<time itemprop="dateModified" datetime="2026-02-29">Bad day</time>`,
        `<time itemprop="dateModified" datetime="2026-01-01T12:00+02:99">Bad offset</time>`,
        `<div itemscope itemtype="https://schema.org/Person"><time itemprop="dateModified" datetime="2026-01-02">Foreign</time></div>`,
        `<p>Inline edited <time itemprop="dateModified" datetime="2026-01-02">January 2</time></p>`,
        `<div class="comment"><time itemprop="dateModified" datetime="2026-01-02">Nested comment</time></div>`,
        `<div class="profile"><time itemprop="dateModified" datetime="2026-01-02">Unowned profile</time></div>`,
        `<time itemprop="dateModified datePublished" datetime="2026-01-02">Ambiguous</time>` ]) {
        auto candidate = graph(malformed);
        assert(candidate.valid && candidate.vertices[0].modified.state == DiscussionFieldState.unknown);
        assert(candidate.vertices[0].posted.value == "2026-01-01");
    }
}


unittest {
    import effects.html_tree : parseHtml;
    import effects.html_semantic_features : analyzeSemanticHtml;
    import effects.html_semantic_blocks : extractDiscussionBlocksArchitectureFromFacts;
    auto parsed=parseHtml(cast(const(ubyte)[])`<article itemscope itemtype="https://schema.org/NewsArticle" itemref="later"><p>The independently owned editorial report announces a public consultation and provides its local timetable.</p></article><section id="later"><div itemscope itemtype="https://schema.org/Comment" itemprop="comment"><span itemprop="author">Fixture Reader</span><p itemprop="text">The independently owned reader note asks a question about the timetable and consultation dates.</p></div></section>`);
    auto facts=analyzeSemanticHtml(parsed.tree);
    auto outcome=extractDiscussionBlocksArchitectureFromFacts(parsed.tree,facts);
    assert(outcome.regions.length==1);
    auto graph=buildDiscussionGraphFromFacts(parsed.tree,facts,outcome.regions[0]);
    assert(graph.valid && graph.explicitEditorialOwner==outcome.regions[0].explicitEditorialOwner &&
        graph.explicitEditorialOwner!=discussionNoSource);
    auto forged=outcome.regions[0];
    forged.explicitEditorialOwner=0;
    assert(!buildDiscussionGraphFromFacts(parsed.tree,facts,forged).valid);
}

enum string discussionGraphSectionV1 = "discussion-graph:v1";

private struct GraphJsonWriter {
    char[] bytes;
    size_t cap;
    bool ok = true;

    void put(string value) pure {
        if (!ok) return;
        if (value.length > cap - bytes.length) { ok = false; return; }
        bytes ~= value;
    }

    void quote(string value) pure {
        if (!value.length) { put("null"); return; }
        import std.utf : validate, UTFException;
        try validate(value);
        catch (UTFException) { ok=false; return; }
        immutable hex = "0123456789abcdef";
        put("\"");
        foreach (ubyte c; cast(const(ubyte)[]) value) {
            if (!ok) break;
            if (c == '"' || c == '\\') {
                char[2] pair = ['\\',cast(char)c];
                put(cast(string)pair[]);
            } else if (c < 0x20) {
                char[6] control = ['\\','u','0','0',hex[c>>4],hex[c&15]];
                put(cast(string)control[]);
            } else {
                char[1] literal = [cast(char)c];
                put(cast(string)literal[]);
            }
        }
        put("\"");
    }

    void ordinal(size_t value) pure {
        import std.conv : to;
        put(value == discussionNoSource ? "null" : value.to!string);
    }

    void field(const ref DiscussionFieldV1 f) pure {
        string state;
        switch (f.state) {
            case DiscussionFieldState.unknown: state="unknown"; break;
            case DiscussionFieldState.present: state="present"; break;
            case DiscussionFieldState.conflicting: state="conflicting"; break;
            default: ok=false; return;
        }
        if ((f.state==DiscussionFieldState.present) != (f.value.length!=0) ||
                (f.state==DiscussionFieldState.present) != (f.sourceNode!=discussionNoSource)) {
            ok=false; return;
        }
        put(`{"state":"`~state~`","value":`);
        quote(f.value);
        put(`,"sourceNode":`);
        ordinal(f.sourceNode);
        put("}");
    }
}

/// Canonical additive JSON. Return null on invalid graph, source index,
/// field state, malformed UTF-8, or explicit payload budget exhaustion.
/// Never silently truncate evidence. Caller must pass actual remaining
/// metadata aggregate capacity and quarantine the stage on null.
string encodeDiscussionGraphV1(const ref DiscussionGraphV1 graph,
        size_t maxBytes = 2 * 1024 * 1024) pure {
    if (!graph.valid || graph.sourceRoot >= maxNodes || graph.vertices.length > maxSemanticReplies ||
            (graph.explicitEditorialOwner!=discussionNoSource && graph.explicitEditorialOwner>=maxNodes))
        return null;
    if (maxBytes>2*1024*1024) maxBytes=2*1024*1024;
    auto w=GraphJsonWriter(null,maxBytes);
    w.put(`{"version":"`~discussionGraphSectionV1~`","sourceRoot":`);
    w.ordinal(graph.sourceRoot);
    w.put(`,"explicitEditorialOwner":`);
    w.ordinal(graph.explicitEditorialOwner);
    w.put(`,"vertices":[`);
    size_t totalNodes;
    auto sourceOwner=new uint[maxNodes];
    sourceOwner[]=uint.max;
    foreach (i,ref const v; graph.vertices) {
        if (!w.ok || v.sourceRoot>=maxNodes || v.sourceRoot<graph.sourceRoot ||
                (i && v.sourceRoot<=graph.vertices[i-1].sourceRoot) ||
                (v.parentOrdinal!=discussionNoSource && v.parentOrdinal>=i) ||
                (v.parentOrdinal==discussionNoSource)!=(v.parentEvidence==DiscussionParentEvidence.unknown) ||
                (v.bodySource!=discussionNoSource && v.bodySource>=maxNodes) ||
                (v.explicitBodySource!=discussionNoSource && v.explicitBodySource>=maxNodes) ||
                (v.explicitBodySource==discussionNoSource)!=(v.explicitBody.length==0) ||
                (!v.explicitBody.length && v.outsideBodyText.length) ||
                v.sourceId.length>maxSemanticReplyFieldBytes ||
                v.body.length>maxSemanticReplyBodyBytes || v.explicitBody.length>maxSemanticReplyBodyBytes ||
                v.outsideBodyText.length>maxSemanticReplyBodyBytes ||
                v.ownedNodes.length>maxNodes-totalNodes || v.explicitMetadataNodes.length>maxNodes-totalNodes-v.ownedNodes.length || !v.ownedNodes.length ||
                v.ownedNodes[0]!=v.sourceRoot) return null;
        totalNodes += v.ownedNodes.length + v.explicitMetadataNodes.length;
        foreach (field; [v.author,v.posted,v.modified])
            if (field.value.length>maxSemanticReplyFieldBytes ||
                (field.sourceNode!=discussionNoSource && field.sourceNode>=maxNodes)) return null;
        if (i) w.put(",");
        w.put(`{"sourceRoot":`);
        w.ordinal(v.sourceRoot);
        w.put(`,"sourceId":`);
        w.quote(v.sourceId);
        w.put(`,"parentOrdinal":`);
        w.ordinal(v.parentOrdinal);
        string relation;
        switch (v.parentEvidence) {
            case DiscussionParentEvidence.unknown: relation="unknown"; break;
            case DiscussionParentEvidence.explicitId: relation="explicitId"; break;
            case DiscussionParentEvidence.retainedStructure: relation="retainedStructure"; break;
            default: return null;
        }
        w.put(`,"parentEvidence":"`~relation~`","author":`);
        w.field(v.author);
        w.put(`,"posted":`);
        w.field(v.posted);
        w.put(`,"modified":`);
        w.field(v.modified);
        w.put(`,"body":`);
        w.quote(v.body);
        w.put(`,"bodySource":`);
        w.ordinal(v.bodySource);
        w.put(`,"ownedNodes":[`);
        foreach (j,src; v.ownedNodes) {
            if (src>=maxNodes || (j && src<=v.ownedNodes[j-1]) || sourceOwner[src]!=uint.max) return null;
            sourceOwner[src]=cast(uint)i;
            if (j) w.put(",");
            w.ordinal(src);
            if (!w.ok) return null;
        }
        w.put(`],"explicitMetadataNodes":[`);
        foreach (j,src; v.explicitMetadataNodes) {
            if (src>=maxNodes || src<v.sourceRoot || (j && src<=v.explicitMetadataNodes[j-1]) ||
                (sourceOwner[src]!=uint.max && sourceOwner[src]!=i)) return null;
            sourceOwner[src]=cast(uint)i;
            if (j) w.put(",");
            w.ordinal(src);
            if (!w.ok) return null;
        }
        // All positive evidence source ordinals must be owned by this
        // reply or explicitly classified nonrendered source metadata.
        foreach (source; [v.author.sourceNode,v.posted.sourceNode,v.modified.sourceNode,v.bodySource,v.explicitBodySource])
            if (source!=discussionNoSource && sourceOwner[source]!=i) return null;
        w.put(`],"explicitBody":`);
        w.quote(v.explicitBody);
        w.put(`,"explicitBodySource":`);
        w.ordinal(v.explicitBodySource);
        w.put(`,"outsideBodyText":`);
        w.quote(v.outsideBodyText);
        w.put("}");
    }
    w.put("]");
    if (graph.unassignedContext.length) {
        if (graph.unassignedContext.length > maxUnassignedContextBlocks) return null;
        size_t ctxBytes, ctxNodes, prevEnd;
        w.put(`,"unassignedContext":[`);
        foreach (k, ref const ctx; graph.unassignedContext) {
            if (!w.ok || ctx.sourceRoot >= maxNodes || ctx.sourceSubtreeEnd <= ctx.sourceRoot ||
                    ctx.sourceSubtreeEnd > maxNodes || ctx.sourceRoot == graph.sourceRoot ||
                    (k && ctx.sourceRoot < prevEnd) ||
                    !ctx.text.length || ctx.text.length > maxUnassignedContextTextBytes ||
                    ctx.text.length > maxUnassignedContextAggregateBytes - ctxBytes ||
                    !ctx.sourceNodes.length ||
                    ctx.sourceNodes.length > maxUnassignedContextNodes - ctxNodes)
                return null;
            ctxBytes += ctx.text.length;
            ctxNodes += ctx.sourceNodes.length;
            prevEnd = ctx.sourceSubtreeEnd;
            if (k) w.put(",");
            w.put(`{"sourceRoot":`);
            w.ordinal(ctx.sourceRoot);
            w.put(`,"sourceSubtreeEnd":`);
            w.ordinal(ctx.sourceSubtreeEnd);
            w.put(`,"metadataAuthority":"unknown","text":`);
            w.quote(ctx.text);
            w.put(`,"sourceNodes":[`);
            foreach (m, src; ctx.sourceNodes) {
                if (src < ctx.sourceRoot || src >= ctx.sourceSubtreeEnd ||
                        (m && src <= ctx.sourceNodes[m - 1]) ||
                        sourceOwner[src] != uint.max)
                    return null;
                if (m) w.put(",");
                w.ordinal(src);
                if (!w.ok) return null;
            }
            w.put("]}");
        }
        w.put("]");
    }
    w.put("}");
    return w.ok ? w.bytes.idup : null;
}

unittest {
    import std.json : parseJSON, JSONType;
    auto graph=DiscussionGraphV1(true,10,[DiscussionVertexV1(sourceRoot:11,body:"A quoted \"line\" with a \\ and control\n",
        ownedNodes:[size_t(11),12],explicitBody:"ب\u200c",explicitBodySource:12,outsideBodyText:"Other evidence")]);
    auto encoded=encodeDiscussionGraphV1(graph);
    assert(encoded.length);
    auto json=parseJSON(encoded);
    assert(json["version"].str==discussionGraphSectionV1);
    assert(json["explicitEditorialOwner"].type==JSONType.null_);
    auto vertex=json["vertices"][0];
    assert(vertex["parentOrdinal"].type==JSONType.null_ && vertex["parentEvidence"].str=="unknown");
    assert(vertex["body"].str==graph.vertices[0].body && vertex["explicitBody"].str==graph.vertices[0].explicitBody);
    assert(vertex["author"]["state"].str=="unknown" && vertex["author"]["sourceNode"].type==JSONType.null_);
    assert(encodeDiscussionGraphV1(graph,encoded.length)==encoded);
    assert(!encodeDiscussionGraphV1(graph,encoded.length-1).length);
    graph.vertices[0].parentOrdinal=0;
    assert(!encodeDiscussionGraphV1(graph).length);
}


unittest {
    import effects.html_tree : parseHtml;
    import effects.html_semantic_features : analyzeSemanticHtml;
    import effects.html_semantic_blocks : extractDiscussionBlocks;
    enum prefix = `<section class="comments"><div itemscope itemtype="https://schema.org/Comment" id="r"><span itemprop="author">Fixture Reader</span><div class="comment-meta"><time itemprop="datePublished" datetime="2026-01-01">January 1</time>`;
    enum validMeta = `<meta itemprop="dateModified" content="2026-01-03T10:30:00Z">`;
    enum body = `</div><p itemprop="text">The reader offers a question about the timetable and proposes a correction.</p></div></section>`;
    auto graph(string extra) {
        auto parsed=parseHtml(cast(const(ubyte)[])(prefix~extra~body));
        auto facts=analyzeSemanticHtml(parsed.tree);
        auto region=extractDiscussionBlocks(parsed.tree,facts).regions[0];
        return buildDiscussionGraphFromFacts(parsed.tree,facts,region);
    }
    import std.array : replace;
    foreach (badPosted; [
        `<time itemprop="datePublished" datetime="not-a-date">Yesterday</time>`,
        `<time itemprop="datePublished">January 1</time>`,
        `<time datetime="2026-01-01">Calendar date</time>`,
        `<time itemprop="datePublished dateModified" datetime="2026-01-01">Ambiguous date</time>`]) {
        auto parsed=parseHtml(cast(const(ubyte)[])(prefix.replace(`<time itemprop="datePublished" datetime="2026-01-01">January 1</time>`,badPosted)~validMeta~body));
        auto facts=analyzeSemanticHtml(parsed.tree);
        auto region=extractDiscussionBlocks(parsed.tree,facts).regions[0];
        auto candidate=buildDiscussionGraphFromFacts(parsed.tree,facts,region);
        assert(candidate.valid && candidate.vertices[0].modified.state==DiscussionFieldState.unknown);
    }
    auto good=graph(validMeta);
    assert(good.valid && good.vertices.length==1);
    const ref entry=good.vertices[0];
    assert(entry.posted.value=="2026-01-01" && entry.modified.value=="2026-01-03T10:30:00Z",entry.posted.value~"|"~entry.modified.value);
    assert(entry.explicitMetadataNodes.length==1 && entry.explicitMetadataNodes[0]==entry.modified.sourceNode);
    import std.algorithm.searching : canFind;
    assert(entry.explicitMetadataNodes.canFind(entry.modified.sourceNode));
    assert(encodeDiscussionGraphV1(good).length);
    auto conflict=graph(validMeta~`<meta itemprop="dateModified" content="2026-01-04">`);
    assert(conflict.valid && conflict.vertices[0].modified.state==DiscussionFieldState.conflicting &&
        conflict.vertices[0].explicitMetadataNodes.length==2);
    foreach (bad; [`<meta itemprop="dateModified" content="2026-02-99">`,
        `<span itemscope itemtype="https://schema.org/Person">`~validMeta~`</span>`,
        `<span class="comment-body">`~validMeta~`</span>`,
        `<meta itemprop="dateModified" property="article:published_time" content="2026-01-02">`]) {
        auto rejected=graph(bad);
        assert(rejected.valid && rejected.vertices[0].modified.state==DiscussionFieldState.unknown);
    }
}

unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    import std.conv : to;
    import std.array : replace;

    string fixturePost(size_t i) {
        auto id="p"~i.to!string, suffix=i.to!string;
        auto link="./viewtopic.php?p="~suffix~"#"~id;
        return "<div id='"~id~"' class='post has-profile'><div class='inner'><dl class='postprofile' id='profile"~
            suffix~"'><dt><a class='username' href='./member.php?u="~suffix~"'>Reader "~suffix~"</a></dt></dl>"~
            "<div class='postbody'><div id='post_content"~suffix~"'><h3><a href='"~link~"'>Topic "~suffix~"</a></h3>"~
            "<p class='author'><a href='"~link~"'>Post</a><strong><a class='username' href='./member.php?u="~
            suffix~"'>Reader "~suffix~"</a></strong><time datetime='2026-03-01T10:00:00Z'>March 1</time></p>"~
            "<div class='content'>The reader reports the schedule change.<br>Separate useful continuation. "~suffix~
            "<blockquote>A quoted witness statement.</blockquote></div>"~
            "<div class='notice'>A retained post-specific ancillary notice.</div></div></div>"~
            "<div class='back2top'><a href='#top'>Top</a></div></div></div>";
    }
    enum opening="<body class='section-viewtopic'><div class='page-body' role='main'>"~
        "<h2 class='topic-title'><a href='./viewtopic.php?t=1'>Topic heading</a></h2>";
    enum closing="</div></body>";
    auto two=fixturePost(1)~fixturePost(2);
    auto markup=opening~two~closing;
    auto parsed=parseHtml(cast(const(ubyte)[])markup);
    auto facts=analyzeSemanticHtml(parsed.tree);
    auto old=extractDiscussionBlocksArchitectureFromFacts(parsed.tree,facts);
    assert(!old.regions.length); // former implementation cannot establish this conventional owner
    bool admitted;
    auto candidate=extractGeneralizedDiscussionBlocksFromFacts(parsed.tree,facts,&admitted);
    assert(admitted);
    assert(candidate.regions.length==1 && candidate.regions[0].kind==SemanticRegionKind.forum &&
        candidate.regions[0].replies.length==2);
    auto graph=buildDiscussionGraph(parsed.tree,candidate.regions[0].sourceRoot,true,true);
    assert(graph.valid && graph.vertices.length==2);
    foreach(i,ref v;graph.vertices) {
        auto suffix=(i+1).to!string;
        assert(v.sourceId=="p"~suffix && v.author.value=="Reader "~suffix &&
            v.posted.value=="2026-03-01T10:00:00Z" && v.modified.state==DiscussionFieldState.unknown);
        assert(v.bodySource!=discussionNoSource && v.explicitBodySource==v.bodySource &&
            v.explicitBody==v.body && v.body.canFind("change. Separate") &&
            v.body.canFind("A quoted witness statement.") && !v.body.canFind("ancillary notice"));
        assert(v.outsideBodyText.canFind("A retained post-specific ancillary notice.") &&
            !v.outsideBodyText.canFind("A quoted witness statement.") &&
            v.parentOrdinal==discussionNoSource);
    }
    assert(!buildDiscussionGraph(parsed.tree,candidate.regions[0].sourceRoot,true).valid); // explicit opt-in only
    foreach(bad; [
        opening~fixturePost(1)~closing, // one card cannot prove a collection
        markup.replace("section-viewtopic","unrelated"),
        markup.replace("id='profile1'","id='profile2'"),
        markup.replace("id='post_content1'","id='other_content1'"),
        markup.replace("href='./viewtopic.php?p=1#p1'","href='https://foreign.example/?p=1#p1'"),
        markup.replace("href='./viewtopic.php?p=1#p1'","href='./viewtopic.php?p=2#p1'"),
        markup.replace("class='username'","class='profile-name'"),
        markup.replace("datetime='2026-03-01T10:00:00Z'","datetime='2026-02-30T10:00:00Z'"),
        markup.replace("<time datetime=", "<time itemscope itemtype='https://schema.org/Event' datetime="),
        markup.replace("class='content'","class='content' hidden"),
        markup.replace("The reader reports", "<dialog open>Unrelated visible modal report.</dialog>The reader reports"),
        markup.replace("The reader reports", "<div role='toolbar'>Unrelated toolbar investigation.</div>The reader reports"),
        markup.replace("The reader reports", "<div role='feed'>Independent feed investigation.</div>The reader reports"),
        markup.replace("<blockquote>A quoted", "<blockquote><dialog open>Foreign widget</dialog>A quoted"),
        markup.replace("</body>","<div>Independent editorial investigation and substantial evidence unrelated to this thread.</div></body>"),
        markup.replace("</body>","<div><span>Independent editorial</span><span> investigation and evidence</span></div></body>"),
        opening~"<div class='action-bar bar-top'><span>Independent reporting not a toolbar label.</span></div>"~two~closing,
        "<main><p>Independent primary investigation should not vanish.</p></main>"~markup,
        opening~"<p>Unassigned editorial material must not become a forum.</p>"~two~closing,
        opening~"<aside class='action-bar'><article>Unassigned editorial source.</article></aside>"~two~closing,
        "<article>Independent editorial article.</article>"~markup,
        markup.replace("<div class='back2top'><a href='#top'>Top</a></div>",
            "<div class='back2top'><a href='#top'>Top</a><p>A meaningful editorial correction</p></div>"),
        markup.replace("</body>","<div id='p1'>Duplicate source identity</div></body>")
    ]) {
        auto parsedBad=parseHtml(cast(const(ubyte)[])bad);
        auto badFacts=analyzeSemanticHtml(parsedBad.tree);
        auto badPrior=extractDiscussionBlocksArchitectureFromFacts(parsedBad.tree,badFacts);
        admitted=true;
        auto result=extractGeneralizedDiscussionBlocksFromFacts(parsedBad.tree,badFacts,&admitted);
        assert(!admitted && badPrior.regions.length==result.regions.length);
        foreach(i,ref r;badPrior.regions)
            assert(r.sourceRoot==result.regions[i].sourceRoot && r.tree.nodes==result.regions[i].tree.nodes);
    }
}

unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    import std.array : replace;

    string post(bool lead, string id, string dateField="Two days ago") {
        auto role=lead?"topic":"reply";
        auto href=lead?"https://example.test/forums/topic/sample/":"https://example.test/forums/topic/sample/#post-"~id;
        return "<div id='post-"~id~"' class='post-"~id~" status-publish type-"~role~
            (lead?"": " reply bbp-parent-topic-100")~"'><div class='bbp-"~role~"-author'>"~
            "<div class='bbp-"~role~"-author-info'><p class='bbp-user-nicename'>Reader "~id~"</p></div>"~
            "<p class='bbp-"~role~"-post-date'><a class='bbp-"~role~"-permalink' title='#"~
            id~"' href='"~href~"'>"~dateField~"</a></p></div>"~
            "<div class='bbp-"~role~"-content'><p>Reader body "~id~" and its details.</p>"~
            "<blockquote>Quoted material from the source.</blockquote></div></div>";
    }
    enum pre="<body class='bbpress single-topic postid-100'><div class='content'>"~
        "<h2 id='post-100'>Topic heading</h2><div id='bbpress-forums'>"~
        "<ul class='bbp-lead-topic' id='bbp-topic-100-lead'><li class='bbp-body'>";
    enum separator="</li></ul><div class='bbp-pagination'><div class='bbp-pagination-count'>Pagination</div></div>"~
        "<ul class='bbp-replies' id='topic-100-replies'><li class='bbp-body'>";
    enum end="</li></ul><div class='bbp-no-reply'>Forum reply policy.</div></div></div></body>";
    auto markup=pre~post(true,"100")~separator~post(false,"102",
        "<time itemprop='datePublished' datetime='2026-03-03T09:00:00Z'>March 3</time>")~end;
    auto parsed=parseHtml(cast(const(ubyte)[])markup);
    auto facts=analyzeSemanticHtml(parsed.tree);
    auto old=extractDiscussionBlocksArchitectureFromFacts(parsed.tree,facts);
    assert(!old.regions.length);
    auto extraction=extractGeneralizedDiscussionBlocks(parsed.tree);
    assert(extraction.regions.length==1 && extraction.regions[0].kind==SemanticRegionKind.forum);
    auto graph=buildDiscussionGraph(parsed.tree,extraction.regions[0].sourceRoot,true,true);
    assert(graph.valid && graph.vertices.length==2);
    assert(!graph.vertices[0].sourceId.length); // duplicate heading echo never becomes graph identity
    assert(graph.vertices[1].sourceId=="post-102" && graph.vertices[1].parentOrdinal==discussionNoSource);
    assert(graph.vertices[0].posted.state==DiscussionFieldState.unknown);
    assert(graph.vertices[1].posted.value=="2026-03-03T09:00:00Z");
    assert(graph.vertices[0].author.value=="Reader 100" && graph.vertices[1].author.value=="Reader 102");
    foreach(ref v;graph.vertices)
        assert(v.explicitBody==v.body && v.body.canFind("Quoted material") &&
            v.explicitBodySource==v.bodySource && v.bodySource!=discussionNoSource);
    auto embed=markup.replace("<p>Reader body 102",
        "<iframe src='https://example.test/embedded'></iframe><p>Reader body 102");
    auto embedParsed=parseHtml(cast(const(ubyte)[])embed);
    auto embedExtraction=extractGeneralizedDiscussionBlocks(embedParsed.tree);
    assert(embedExtraction.regions.length==1);
    auto embedGraph=buildDiscussionGraph(embedParsed.tree,embedExtraction.regions[0].sourceRoot,true,true);
    assert(embedGraph.valid && embedGraph.vertices[1].body==graph.vertices[1].body);
    import effects.html_markdown : renderMarkdown;
    auto rendered=renderMarkdown(extraction.regions[0].tree);
    assert(rendered.canFind("Topic heading") && rendered.canFind("Forum reply policy.") &&
        rendered.canFind("Pagination")); // unassigned template context is not attributed to posts
    foreach(correction; ["Correction: witness withdrew claim.",
            "<a href='/investigation'>Substantive linked correction to original witness report.</a>"]) {
        auto correctionMarkup=markup.replace(">Pagination</div>",">"~correction~"</div>");
        auto corrected=parseHtml(cast(const(ubyte)[])correctionMarkup);
        auto extracted=extractGeneralizedDiscussionBlocks(corrected.tree);
        assert(extracted.regions.length==1);
        auto graphCorrection=buildDiscussionGraph(corrected.tree,extracted.regions[0].sourceRoot,true,true);
        assert(graphCorrection.valid && graphCorrection.vertices.length==2 &&
            graphCorrection.vertices[0].body==graph.vertices[0].body &&
            graphCorrection.vertices[1].body==graph.vertices[1].body);
        auto renderedCorrection=renderMarkdown(extracted.regions[0].tree);
        assert(renderedCorrection.canFind(correction[0]=='<' ? "Substantive linked correction" : correction));
    }
    foreach(bad;[
        markup.replace("postid-100","postid-200"),
        markup.replace("topic-100-replies","topic-200-replies"),
        markup.replace("bbp-parent-topic-100","bbp-parent-topic-200"),
        markup.replace("/forums/topic/sample/#post-102","/forums/topic/foreign/#post-102"),
        markup.replace("title='#102'","title='#100'"),
        markup.replace("id='post-100'>Topic heading","id='unrelated'>Topic heading"),
        markup.replace("<h2 id='post-100'>Topic heading","<h2 id='post-100'>Topic heading</h2><h2 id='post-100'>Other heading"),
        markup.replace("</body>","<div id='post-102'>Unrelated duplicate</div></body>"),
        markup.replace("</body>","<article>Independent editorial text.</article></body>"),
        markup.replace("</body>","<main><p>Independent primary investigation should not vanish.</p></main></body>"),
        markup.replace("<p>Reader body 102", "<dialog open>Nested foreign modal.</dialog><p>Reader body 102"),
        markup.replace("<p>Reader body 102", "<div role='toolbar'>Nested toolbar.</div><p>Reader body 102"),
        markup.replace("<p>Reader body 102", "<div role='feed'>Nested independent feed.</div><p>Reader body 102"),
        markup.replace("<p>Reader body 102", "<div popover>Foreign popup.</div><p>Reader body 102"),
        markup.replace("</body>","<div>Independent editorial investigation and substantial evidence unrelated to this thread.</div></body>"),
        markup.replace("<div class='bbp-pagination-count'>Pagination</div>",
            "<div class='bbp-pagination-count'><p>Independent investigation under pagination.</p></div>"),
        markup.replace("<ul class='bbp-replies' id='topic-100-replies'><li class='bbp-body'>",
            "<ul class='bbp-replies' id='topic-100-replies'><li class='bbp-header'><p>Independent investigation under header.</p></li><li class='bbp-body'>"),
        markup.replace("<p>Reader body 102", "<div class='reply'>Unowned nested reply</div><p>Reader body 102")
    ]) {
        auto badParsed=parseHtml(cast(const(ubyte)[])bad);
        auto badFacts=analyzeSemanticHtml(badParsed.tree);
        auto oldBad=extractDiscussionBlocksArchitectureFromFacts(badParsed.tree,badFacts);
        auto newBad=extractGeneralizedDiscussionBlocks(badParsed.tree);
        assert(oldBad.regions.length==newBad.regions.length);
        foreach(i,ref r;oldBad.regions)
            assert(r.sourceRoot==newBad.regions[i].sourceRoot && r.tree.nodes==newBad.regions[i].tree.nodes);
    }
}

unittest {
    import effects.html_tree : parseHtml;
    import effects.html_markdown : renderMarkdown;
    import std.algorithm.searching : canFind;
    import std.array : replace;
    string row(string id,string extra="",string machineDate="") {
        auto root="https://example.test/post/"~id~"/";
        return "<tr id='post-"~id~"'><td class='author'><p class='username'><a href='/user/individual'>Reader "~id~
            "</a></p><p>Unassigned author profile context.</p></td><td class='post'>"~
            "<div class='postinfo'><a class='action action_quote' href='"~root~"quote/'>Quote</a>"~
            "<a href='"~root~"' title='Post'>Display time yesterday</a>"~machineDate~"</div>"~
            "<div class='text'><p>Independently authored reader body "~id~".</p><blockquote>Quoted source prose.</blockquote></div>"~
            extra~"</td></tr>";
    }
    enum pfx="<body><main id='main'><div class='topic_box'><h2>Discussion topic title</h2>"~
        "<div class='topic_box_content'>Unassigned topic context.<a class='action action_reply' href='https://example.test/topic/local-discussion/reply/'>Reply</a></div></div><table class='topic'><tbody>";
    enum tail="</tbody></table><div class='topic_box'><div class='topic_box_content'>Source forum context.<a class='action action_reply' href='https://example.test/topic/local-discussion/reply/'>Reply again</a></div></div>"~
        "<div class='pathbar'><div class='pagination'>Source navigation.</div></div></main></body>";
    enum attach="<h3 class='forum-post-attachment'>Recorded attachments</h3><ul class='forum-post-attachment'>"~
        "<li><a href='/file/attachment'>Meaningful source attachment caption.</a></li></ul>";
    auto markup=pfx~row("31",attach)~row("32","",
        "<time itemprop='datePublished' datetime='2026-03-01T10:00:00Z'>March 1</time>")~tail;
    auto parsed=parseHtml(cast(const(ubyte)[])markup);
    auto facts=analyzeSemanticHtml(parsed.tree);
    auto old=extractGeneralizedDiscussionBlocksFromFacts(parsed.tree,facts);
    bool admitted;
    auto result=extractGeneralizedDiscussionBlocksFromFacts(parsed.tree,facts,&admitted,true);
    assert(!old.regions.length && admitted && result.regions.length==1 &&
        result.regions[0].kind==SemanticRegionKind.forum && result.regions[0].replies.length==2);
    auto g=buildDiscussionGraph(parsed.tree,result.regions[0].sourceRoot,true,true,true);
    assert(g.valid && g.vertices.length==2);
    assert(g.vertices[0].sourceId=="post-31" && g.vertices[0].author.value=="Reader 31" &&
        g.vertices[0].posted.state==DiscussionFieldState.unknown &&
        g.vertices[1].posted.value=="2026-03-01T10:00:00Z");
    foreach(ref v;g.vertices) {
        assert(v.body==v.explicitBody && v.body.canFind("Quoted source prose.") && v.parentOrdinal==discussionNoSource);
        assert(v.outsideBodyText.canFind("Unassigned author profile context.") &&
            !v.body.canFind("Unassigned author profile context."));
    }
    assert(g.vertices[0].outsideBodyText.canFind("Meaningful source attachment caption.") &&
        !g.vertices[0].body.canFind("Meaningful source attachment caption."));
    auto markdown=renderMarkdown(result.regions[0].tree);
    assert(markdown.canFind("Meaningful source attachment caption") && markdown.canFind("Unassigned topic context"));
    auto imageMarkup=markup.replace("</div><div class='text'>",
        "<div><img src='/source-image.png' alt=''></div></div><div class='text'>");
    auto imageParsed=parseHtml(cast(const(ubyte)[])imageMarkup);
    auto imageFacts=analyzeSemanticHtml(imageParsed.tree);
    auto imageResult=extractGeneralizedDiscussionBlocksFromFacts(imageParsed.tree,imageFacts,&admitted,true);
    assert(admitted && imageResult.regions.length==1 &&
        renderMarkdown(imageResult.regions[0].tree).canFind("/source-image.png"));

    foreach(bad; [
        markup.replace("/post/31/quote/","/post/32/quote/"),
        markup.replace("local-discussion/reply/'>Reply again","another-topic/reply/'>Reply again"),
        markup.replace("https://example.test/topic/local-discussion/reply/","https://foreign.test/topic/local-discussion/reply/"),
        markup.replace("class='action action_reply'","class='unrelated'"),
        markup.replace("Unassigned topic context.","Unassigned topic context.<form role='feed'>Independent form-feed</form>"),
        markup.replace("https://example.test/post/31/quote/","https://foreign.test/post/31/quote/"),
        markup.replace("https://example.test/post/32/","https://foreign.test/post/32/"),
        markup.replace("id='post-31'","id='post-32'"),
        markup.replace("<td class='author'>","<td class='author' rowspan='2'>"),
        markup.replace("class='username'","class='profile'"),
        markup.replace("Unassigned author profile context.","<span role='feed'>Independent feed.</span>"),
        markup.replace("<p>Unassigned author profile context.</p>","<p class='postprofile'>Substantive independent correction.</p>"),
        markup.replace("</div><div class='text'>","<p class='back2top'>Substantive independent correction.</p></div><div class='text'>"),
        markup.replace("</div><div class='text'>","<button>Substantive independent correction.</button></div><div class='text'>"),
        markup.replace("https://example.test/","https://&lt;opaque&gt;/"),
        markup.replace("local-discussion/reply/","&lt;opaque&gt;/reply/"),
        markup.replace("<p>Unassigned author profile context.</p>","<p class='postprofile'><img src='/source-image.png' alt=''></p>"),
        markup.replace("</div><div class='text'>","<div class='back2top'><img src='/source-image.png' alt=''></div></div><div class='text'>"),
        markup.replace("</div><div class='text'>","<button><img src='/source-image.png' alt=''></button></div><div class='text'>"),
        markup.replace("</div><div class='text'>","<div class='back2top'><hr></div></div><div class='text'>"),
        markup.replace("<p>Independently authored","<iframe src='/independent.html'></iframe><p>Independently authored"),
        markup.replace("<p>Independently authored","<div role='feed'>Independent feed text.</div><p>Independently authored"),
        markup.replace("<p>Independently authored","<div popover>Independent popup text.</div><p>Independently authored"),
        markup.replace("<ul class='forum-post-attachment'>","<ul role='feed' class='forum-post-attachment'>"),
        markup.replace("<h3 class='forum-post-attachment'>Recorded attachments</h3>",""),
        markup.replace("</main>","<p>Independent editorial source unrelated to discussion.</p></main>"),
        markup.replace("</body>","<div>Independent investigation outside topic source.</div></body>"),
        markup.replace("</tbody>","<tr id='post-33'><td><img src='/meaningful.png' alt='Image-only post'></td></tr></tbody>"),
        pfx~row("31")~tail
    ]) {
        auto p=parseHtml(cast(const(ubyte)[])bad);auto f=analyzeSemanticHtml(p.tree);
        auto prior=extractGeneralizedDiscussionBlocksFromFacts(p.tree,f);
        admitted=true;
        auto next=extractGeneralizedDiscussionBlocksFromFacts(p.tree,f,&admitted,true);
        assert(!admitted && next.regions.length==prior.regions.length);
    }
}
