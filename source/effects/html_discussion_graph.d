/// Versioned, additive evidence graph over source-owned discussion regions.
/// No stage/wire registration here. The existing region extractor decides
/// ownership; this graph makes identity, provenance and explicit date roles
/// separately inspectable without changing the existing reply projection.
module effects.html_discussion_graph;

import effects.html_tree : HtmlTree, HtmlNode, HtmlNodeKind, maxNodes, maxDepth;
import effects.html_semantic_features : SemanticAnalysis, SemanticNodeFlag;
import effects.html_semantic_blocks : SemanticRegion, SemanticRegionKind, maxSemanticReplies,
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
}

struct DiscussionGraphV1 {
    bool valid;
    size_t sourceRoot = discussionNoSource;
    DiscussionVertexV1[] vertices;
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
    // Must be outside prose/foreign typed scope, and inside this reply's
    // retained ancestor chain. The time may have presentation wrappers.
    for (size_t p = region.tree.nodes[retainedAt].parentIndex; p != discussionNoSource;
            p = region.tree.nodes[p].parentIndex) {
        if (owner[p] != reply) return false;
        auto original = region.sourceNodes[p];
        if (original == entry.sourceRoot) return true;
        const ref ancestor = source.nodes[original];
        const ref fact = analysis.nodes[original];
        if (hasAttribute(ancestor, "itemscope") || fact.has(SemanticNodeFlag.paragraph) ||
                fact.has(SemanticNodeFlag.quote) || fact.has(SemanticNodeFlag.code) ||
                fact.has(SemanticNodeFlag.list) || fact.has(SemanticNodeFlag.table)) return false;
        bool duplicateProp;
        if (uniqueAttribute(ancestor, "itemprop", duplicateProp) == "text" || duplicateProp) return false;
        foreach (token; ["comment-body", "comment-content", "reply-body", "reply-content", "message-content"]) {
            bool duplicateClass;
            auto classes = uniqueAttribute(ancestor, "class", duplicateClass);
            import std.algorithm.searching : canFind;
            // Conservative: any containing class substring vetoes date
            // metadata. This never makes a positive ownership claim.
            if (duplicateClass || classes.canFind(token)) return false;
        }
    }
    return false;
}

/// Validate exact region provenance before deriving owned graph fields.
/// All returned strings and arrays are independently D-owned. No raw or
/// parser-owned storage escapes. Complexity O(source + retained + replies)
/// plus bounded DOM ancestry for explicit modified-role candidates.
DiscussionGraphV1 buildDiscussionGraph(const ref HtmlTree source,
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
    foreach (i, owner; owners) {
        if (owner == discussionNoSource || !modifiedField(source, analysis, region, owners, i, owner)) continue;
        auto original = region.sourceNodes[i];
        bool duplicate;
        auto value = uniqueAttribute(source.nodes[original], "datetime", duplicate);
        if (!duplicate && explicitMachineDate(value)) addField(result.vertices[owner].modified, value, original);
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
    auto graph = buildDiscussionGraph(parsed.tree, facts, result.regions[0]);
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
    // The graph never lends metadata from a different retained reply.
    auto corrupted = result.regions[0];
    corrupted.replies = corrupted.replies.dup;
    corrupted.replies[0].authorSource = second.author.sourceNode;
    assert(!buildDiscussionGraph(parsed.tree, facts, corrupted).valid);

    // An ID duplicate outside the thread invalidates explicit parent
    // resolution, even if the old forward-only relation was accepted.
    auto duplicate = parseHtml(cast(const(ubyte)[])(root ~ `<div id="first">Duplicate ID elsewhere</div>`));
    auto duplicateFacts = analyzeSemanticHtml(duplicate.tree);
    auto duplicateRegion = extractDiscussionBlocks(duplicate.tree, duplicateFacts).regions[0];
    auto duplicateGraph = buildDiscussionGraph(duplicate.tree, duplicateFacts, duplicateRegion);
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
        return buildDiscussionGraph(parsed.tree, facts, result.regions[0]);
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
        `<time itemprop="dateModified datePublished" datetime="2026-01-02">Ambiguous</time>` ]) {
        auto candidate = graph(malformed);
        assert(candidate.valid && candidate.vertices[0].modified.state == DiscussionFieldState.unknown);
        assert(candidate.vertices[0].posted.value == "2026-01-01");
    }
}
