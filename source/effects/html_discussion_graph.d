/// Versioned, additive evidence graph over source-owned discussion regions.
/// No stage/wire registration here. The existing region extractor decides
/// ownership; this graph makes identity, provenance and explicit date roles
/// separately inspectable without changing the existing reply projection.
module effects.html_discussion_graph;

import effects.html_tree : HtmlTree, HtmlNode, HtmlNodeKind, maxNodes, maxDepth;
import effects.html_semantic_features : SemanticAnalysis, SemanticNodeFlag, analyzeSemanticHtml;
import std.uni : isWhite, isControl;
import std.utf : decode, encode, UseReplacementDchar;
import effects.html_semantic_blocks : SemanticRegion, SemanticRegionKind, extractDiscussionBlocks, extractDiscussionBlocksArchitectureFromFacts, maxSemanticReplies,
    maxSemanticReplyFieldBytes, maxSemanticReplyBodyBytes, maxSemanticReplyAggregateBytes;

enum string discussionGraphVersion = "scrubbed.discussion-graph.v1";
enum size_t discussionNoSource = size_t.max;
enum DiscussionParentEvidence : ubyte { unknown, explicitId, retainedStructure }
enum DiscussionFieldState : ubyte { unknown, present, conflicting }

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

/// Validate exact region provenance before deriving owned graph fields.
/// All returned strings and arrays are independently D-owned. No raw or
/// parser-owned storage escapes. Complexity O(source + retained + replies)
/// plus bounded DOM ancestry for explicit modified-role candidates.
/// Public safe source-only facade. The caller selects a source root, not
/// mutable facts or a purported region capable of forging source authority.
DiscussionGraphV1 buildDiscussionGraph(const ref HtmlTree source, size_t sourceRoot,
        bool architecture = false) pure {
    auto facts = analyzeSemanticHtml(source);
    if (!facts.valid) return DiscussionGraphV1.init;
    auto extracted = architecture ? extractDiscussionBlocksArchitectureFromFacts(source, facts) :
        extractDiscussionBlocks(source,facts);
    foreach (ref const region; extracted.regions)
        if (region.sourceRoot == sourceRoot) return buildDiscussionGraphFromFacts(source,facts,region);
    return DiscussionGraphV1.init;
}

/// Package-only trusted seam for the already source-owned parser/pipeline.
/// Shared facts and region have been produced from the same parse and must
/// never be supplied by an external caller.
package DiscussionGraphV1 buildDiscussionGraphFromFacts(const ref HtmlTree source,
        const ref SemanticAnalysis analysis, const ref SemanticRegion region) pure {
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
    foreach (i, owner; owners) {
        if (owner == discussionNoSource || ambiguousBody[owner]) continue;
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
                selectedBody[owner] == discussionNoSource ||
                region.tree.nodes[i].kind != HtmlNodeKind.text) continue;
        auto src = region.sourceNodes[i];
        auto body = selectedBody[owner];
        bool inside = src > body && src < analysis.nodes[body].subtreeEnd;
        size_t block = region.replies[owner].sourceRoot;
        // Block boundary changes preserve a separating space. Every
        // retained text node contributes once to one projection.
        for (size_t p = region.tree.nodes[i].parentIndex; p != discussionNoSource && owners[p] == owner;
                p = region.tree.nodes[p].parentIndex)
            if (blockForPlain(region.tree.nodes[p].name)) { block = region.sourceNodes[p]; break; }
        auto projection = inside ? &explicitBodies[owner] : &outsideBodies[owner];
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
    w.put("]}");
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
