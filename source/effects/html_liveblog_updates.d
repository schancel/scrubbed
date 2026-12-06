/// Opt-in Schema.org LiveBlogPosting / liveBlogUpdate extraction and versioned
/// update-stream evidence carrier. Strictly opt-in; never alters default or
/// prior ownership-split profiles unless explicitly enabled.
module effects.html_liveblog_updates;

import effects.html_tree : HtmlTree, HtmlNode, HtmlNodeKind, HtmlAttribute, maxNodes, maxDepth;
import effects.html_tree_walk : attribute, white, hiddenTag;
import effects.html_semantic_features : SemanticAnalysis, SemanticNodeFlag;
import effects.html_semantic_blocks : SemanticRegion, SemanticRegionKind;
import effects.html_editorial_clusters : publicationDateLiteral;

enum string liveBlogUpdatesSectionV1 = "liveblog-updates:v1";
enum size_t maxLiveBlogUpdates = 256;
enum size_t maxLiveBlogFieldBytes = 512;
enum size_t maxLiveBlogNodes = 32768;
private enum none = size_t.max;

package struct LiveBlogUpdateEntryV1 {
    size_t sourceRoot = none;
    string publishedDate;
    size_t publishedDateSource = none;
    string modifiedDate;
    size_t modifiedDateSource = none;
    string headline;
    size_t headlineSource = none;
    string author;
    size_t authorSource = none;
    size_t bodySource = none;
    size_t[] ownedNodes;
}

package struct LiveBlogProjectionV1 {
    bool selected;
    size_t ownerRoot = none;
    SemanticRegion region;
    LiveBlogUpdateEntryV1[] updates;
}

private bool hasAttr(const ref HtmlNode n, string name) pure {
    foreach (ref const a; n.attributes) if (a.name == name) return true;
    return false;
}

private string uniqueAttr(const ref HtmlNode n, string name, out bool duplicated) pure {
    string value;
    bool seen;
    foreach (ref const a; n.attributes) if (a.name == name) {
        if (seen) { duplicated = true; return null; }
        seen = true;
        value = a.value;
    }
    return value;
}

private bool hasExactToken(string value, string wanted) pure nothrow @nogc {
    size_t i;
    while (i < value.length) {
        while (i < value.length && value[i] <= ' ') ++i;
        size_t begin = i;
        while (i < value.length && value[i] > ' ') ++i;
        if (value[begin .. i] == wanted) return true;
    }
    return false;
}

private bool singleSchemaType(const ref HtmlNode n, string expectedType) pure {
    if (!hasAttr(n, "itemscope")) return false;
    bool dup;
    auto raw = uniqueAttr(n, "itemtype", dup);
    if (dup || !raw.length) return false;
    size_t start;
    while (start < raw.length && white(raw[start])) ++start;
    size_t stop = raw.length;
    while (stop > start && white(raw[stop - 1])) --stop;
    auto trimmed = raw[start .. stop];
    return trimmed == "https://schema.org/" ~ expectedType ||
           trimmed == "http://schema.org/" ~ expectedType;
}

private bool validIsoDateTime(string value) pure nothrow @nogc {
    if (value.length < 10 || value.length > 64 || !publicationDateLiteral(value[0 .. 10]))
        return false;
    if (value.length == 10) return true;
    if (value.length < 16 || (value[10] != 'T' && value[10] != ' ') || value[13] != ':')
        return false;
    bool digit(char c) { return c >= '0' && c <= '9'; }
    int pairAt(size_t i) { return (value[i] - '0') * 10 + (value[i + 1] - '0'); }
    foreach (i; [11, 12, 14, 15]) if (!digit(value[i])) return false;
    if (pairAt(11) > 23 || pairAt(14) > 59) return false;
    size_t at = 16;
    if (at < value.length && value[at] == ':') {
        if (value.length < at + 3 || !digit(value[at + 1]) || !digit(value[at + 2]) ||
                pairAt(at + 1) > 59) return false;
        at += 3;
        if (at < value.length && value[at] == '.') {
            const fracStart = ++at;
            while (at < value.length && digit(value[at])) ++at;
            if (at == fracStart) return false;
        }
    }
    if (at == value.length) return true;
    if (value[at] == 'Z') return at + 1 == value.length;
    if (value[at] != '+' && value[at] != '-') return false;
    const rem = value.length - at;
    if (rem != 5 && rem != 6) return false;
    size_t minute = at + 3;
    if (rem == 6 && value[minute++] != ':') return false;
    foreach (i; [at + 1, at + 2, minute, minute + 1]) if (!digit(value[i])) return false;
    return pairAt(at + 1) <= 23 && pairAt(minute) <= 59;
}

private bool blockedAncestor(const ref HtmlTree source, const ref SemanticAnalysis facts,
        size_t node, size_t stopAt) pure {
    for (size_t p = node; p != stopAt && p != none;) {
        const ref n = source.nodes[p];
        const ref f = facts.nodes[p];
        if (f.has(SemanticNodeFlag.hidden) || f.has(SemanticNodeFlag.nav) ||
                f.has(SemanticNodeFlag.chrome) || f.has(SemanticNodeFlag.discussion) ||
                f.has(SemanticNodeFlag.reply))
            return true;
        foreach (tag; ["aside", "footer", "nav", "form", "iframe", "dialog", "template"])
            if (n.name == tag) return true;
        if (p != node && hasAttr(n, "itemscope")) return true;
        const parent = n.parentIndex;
        if (parent != none && parent >= p) return true;
        p = parent;
    }
    return false;
}

private string normalizedPlainText(const ref HtmlTree source, const ref SemanticAnalysis facts,
        size_t root, size_t maxBytes) pure {
    import std.array : appender;
    auto outText = appender!string;
    bool pendingSpace;
    const end = facts.nodes[root].subtreeEnd;
    for (size_t i = root; i < end; ++i) {
        if (facts.nodes[i].has(SemanticNodeFlag.hidden)) {
            i = facts.nodes[i].subtreeEnd - 1;
            continue;
        }
        const ref n = source.nodes[i];
        if (n.kind != HtmlNodeKind.text) continue;
        foreach (char c; n.text) {
            if (white(c)) {
                if (outText.data.length) pendingSpace = true;
                continue;
            }
            if (pendingSpace) {
                if (outText.data.length >= maxBytes) return null;
                outText.put(' ');
                pendingSpace = false;
            }
            if (outText.data.length >= maxBytes) return null;
            outText.put(c);
        }
    }
    return outText.data;
}

private bool inProseOrForeignScope(const ref HtmlTree source, size_t node, size_t updateRoot,
        bool allowAuthorScope = false) pure {
    for (size_t p = source.nodes[node].parentIndex; p != updateRoot && p != none;) {
        const ref n = source.nodes[p];
        if (n.name == "p" || n.name == "blockquote" || n.name == "q" ||
                n.name == "td" || n.name == "th" || n.name == "aside" || n.name == "nav")
            return true;
        if (hasAttr(n, "itemscope")) {
            if (!(allowAuthorScope && hasExactToken(attribute(n, "itemprop"), "author")))
                return true;
        }
        const q = n.parentIndex;
        if (q != none && q >= p) return true;
        p = q;
    }
    return false;
}

private bool excludedBy(const ref SemanticAnalysis facts, size_t node, scope const(size_t)[] exclusions) pure {
    foreach (ex; exclusions)
        if (node >= ex && node < facts.nodes[ex].subtreeEnd) return true;
    return false;
}

/// Select a source-owned Schema.org LiveBlogPosting and its explicit
/// timestamped liveBlogUpdate stream. Returns unselected on any ambiguity,
/// missing/invalid machine datePublished, foreign update type, or cap overflow.
package LiveBlogProjectionV1 selectLiveBlogUpdatesFromFacts(const ref HtmlTree source,
        const ref SemanticAnalysis facts, scope const(size_t)[] exclusions = null) pure {
    LiveBlogProjectionV1 result;
    const n = source.nodes.length;
    if (!facts.valid || !n || n > maxNodes || facts.nodes.length != n) return result;

    // Locate a unique visible top-level LiveBlogPosting owner.
    size_t ownerRoot = none;
    foreach (i, ref const node; source.nodes) {
        if (node.kind != HtmlNodeKind.element || facts.nodes[i].has(SemanticNodeFlag.hidden)) continue;
        if (singleSchemaType(node, "LiveBlogPosting")) {
            if (ownerRoot != none) return result; // competing LiveBlogPosting -> abstain
            if (blockedAncestor(source, facts, i, none) || excludedBy(facts, i, exclusions))
                return result;
            ownerRoot = i;
        }
    }
    if (ownerRoot == none) return result;
    const ownerEnd = facts.nodes[ownerRoot].subtreeEnd;
    if (ownerEnd <= ownerRoot || ownerEnd > n) return result;

    // Reject competing visible top-level article/articleBody outside ownerRoot.
    foreach (i, ref const node; source.nodes) {
        if (i >= ownerRoot && i < ownerEnd) continue;
        if (node.kind != HtmlNodeKind.element || facts.nodes[i].has(SemanticNodeFlag.hidden)) continue;
        if (facts.nodes[i].has(SemanticNodeFlag.article) || facts.nodes[i].has(SemanticNodeFlag.articleBody))
            return result;
    }

    // Collect explicit liveBlogUpdate entries inside ownerRoot.
    size_t[] updateRoots;
    for (size_t i = ownerRoot + 1; i < ownerEnd; ++i) {
        const ref node = source.nodes[i];
        const ref f = facts.nodes[i];
        if (f.has(SemanticNodeFlag.hidden) || excludedBy(facts, i, exclusions)) {
            i = f.subtreeEnd - 1;
            continue;
        }
        if (node.kind != HtmlNodeKind.element) continue;
        if (!hasExactToken(attribute(node, "itemprop"), "liveBlogUpdate")) continue;
        // Every liveBlogUpdate must be an unambiguous BlogPosting on a clean path.
        if (!singleSchemaType(node, "BlogPosting")) return result;
        if (blockedAncestor(source, facts, i, ownerRoot)) return result;
        if (updateRoots.length >= maxLiveBlogUpdates) return result;
        const uEnd = f.subtreeEnd;
        if (uEnd <= i || uEnd > ownerEnd) return result;
        // Reject nested liveBlogUpdate or discussion/reply inside an update.
        foreach (j; i + 1 .. uEnd) {
            if (facts.nodes[j].has(SemanticNodeFlag.hidden)) continue;
            if (hasExactToken(attribute(source.nodes[j], "itemprop"), "liveBlogUpdate") ||
                    facts.nodes[j].has(SemanticNodeFlag.discussion) ||
                    facts.nodes[j].has(SemanticNodeFlag.reply))
                return result;
        }
        updateRoots ~= i;
        i = uEnd - 1;
    }
    if (updateRoots.length < 2) return result;

    // Extract and validate per-update metadata and body witnesses.
    LiveBlogUpdateEntryV1[] entries;
    foreach (uRoot; updateRoots) {
        const uEnd = facts.nodes[uRoot].subtreeEnd;
        LiveBlogUpdateEntryV1 entry;
        entry.sourceRoot = uRoot;
        bool pubConflict, modConflict, bodyConflict, headConflict, authorConflict;
        size_t nonLinkVisibleBytes;
        for (size_t j = uRoot + 1; j < uEnd; ++j) {
            const ref node = source.nodes[j];
            const ref f = facts.nodes[j];
            if (f.has(SemanticNodeFlag.hidden)) {
                // Allow explicit nonrendered <meta itemprop="datePublished|dateModified">
                if (node.name == "meta" && !inProseOrForeignScope(source, j, uRoot)) {
                    auto prop = attribute(node, "itemprop");
                    if (hasExactToken(prop, "datePublished")) {
                        bool dup;
                        auto val = uniqueAttr(node, "content", dup);
                        if (dup || !validIsoDateTime(val)) { pubConflict = true; }
                        else if (entry.publishedDate.length && entry.publishedDate != val) { pubConflict = true; }
                        else if (!entry.publishedDate.length) { entry.publishedDate = val; entry.publishedDateSource = j; }
                    } else if (hasExactToken(prop, "dateModified")) {
                        bool dup;
                        auto val = uniqueAttr(node, "content", dup);
                        if (dup || !validIsoDateTime(val)) { modConflict = true; }
                        else if (entry.modifiedDate.length && entry.modifiedDate != val) { modConflict = true; }
                        else if (!entry.modifiedDate.length) { entry.modifiedDate = val; entry.modifiedDateSource = j; }
                    }
                }
                j = f.subtreeEnd - 1;
                continue;
            }
            if (node.kind == HtmlNodeKind.text && f.visibleTextBytes && !f.has(SemanticNodeFlag.inLink))
                nonLinkVisibleBytes += f.visibleTextBytes;
            if (node.kind != HtmlNodeKind.element) continue;
            auto prop = attribute(node, "itemprop");
            if (node.name == "time" && hasExactToken(prop, "datePublished") &&
                    !inProseOrForeignScope(source, j, uRoot)) {
                bool dup;
                auto val = uniqueAttr(node, "datetime", dup);
                if (dup || !validIsoDateTime(val)) pubConflict = true;
                else if (entry.publishedDate.length && entry.publishedDate != val) pubConflict = true;
                else if (!entry.publishedDate.length) { entry.publishedDate = val; entry.publishedDateSource = j; }
            } else if (node.name == "time" && hasExactToken(prop, "dateModified") &&
                    !inProseOrForeignScope(source, j, uRoot)) {
                bool dup;
                auto val = uniqueAttr(node, "datetime", dup);
                if (dup || !validIsoDateTime(val)) modConflict = true;
                else if (entry.modifiedDate.length && entry.modifiedDate != val) modConflict = true;
                else if (!entry.modifiedDate.length) { entry.modifiedDate = val; entry.modifiedDateSource = j; }
            } else if (hasExactToken(prop, "headline") && !inProseOrForeignScope(source, j, uRoot)) {
                auto text = normalizedPlainText(source, facts, j, maxLiveBlogFieldBytes);
                if (!text.length) headConflict = true;
                else if (entry.headline.length && entry.headline != text) headConflict = true;
                else if (!entry.headline.length) { entry.headline = text; entry.headlineSource = j; }
            } else if (hasExactToken(prop, "author") && !inProseOrForeignScope(source, j, uRoot, true)) {
                auto text = normalizedPlainText(source, facts, j, maxLiveBlogFieldBytes);
                if (!text.length) authorConflict = true;
                else if (entry.author.length && entry.author != text) authorConflict = true;
                else if (!entry.author.length) { entry.author = text; entry.authorSource = j; }
            } else if (hasExactToken(prop, "articleBody") && !inProseOrForeignScope(source, j, uRoot)) {
                if (entry.bodySource != none) bodyConflict = true;
                else entry.bodySource = j;
            }
        }
        // Every liveBlogUpdate MUST have an unambiguous valid machine publishedDate
        // and substantive visible non-link prose.
        if (pubConflict || !entry.publishedDate.length || nonLinkVisibleBytes < 24)
            return result;
        if (modConflict) { entry.modifiedDate = null; entry.modifiedDateSource = none; }
        if (headConflict) { entry.headline = null; entry.headlineSource = none; }
        if (authorConflict) { entry.author = null; entry.authorSource = none; }
        if (bodyConflict) { entry.bodySource = none; }
        entries ~= entry;
    }

    // Build exact retained SemanticRegion rooted at ownerRoot.
    auto remap = new size_t[n];
    remap[] = none;
    SemanticRegion region;
    region.kind = SemanticRegionKind.article;
    region.sourceRoot = ownerRoot;
    region.compatibilityFallback = false;
    size_t curUpdate;
    for (size_t i = ownerRoot; i < ownerEnd; ++i) {
        const ref node = source.nodes[i];
        const ref f = facts.nodes[i];
        if (i != ownerRoot && (f.has(SemanticNodeFlag.hidden) || f.has(SemanticNodeFlag.nav) ||
                f.has(SemanticNodeFlag.chrome) || f.has(SemanticNodeFlag.discussion) ||
                f.has(SemanticNodeFlag.reply) || excludedBy(facts, i, exclusions) ||
                node.name == "aside" || node.name == "footer" || node.name == "form" ||
                node.name == "iframe" || hiddenTag(node.name))) {
            i = f.subtreeEnd - 1;
            continue;
        }
        if (region.tree.nodes.length >= maxLiveBlogNodes) return result;
        size_t parent = i == ownerRoot ? none : remap[node.parentIndex];
        if (i != ownerRoot && parent == none) return result;
        remap[i] = region.tree.nodes.length;
        region.tree.nodes ~= HtmlNode(node.kind, parent, node.name, node.text, node.attributes.dup);
        region.sourceNodes ~= i;
        while (curUpdate < entries.length && i >= facts.nodes[entries[curUpdate].sourceRoot].subtreeEnd)
            ++curUpdate;
        if (curUpdate < entries.length && i >= entries[curUpdate].sourceRoot)
            entries[curUpdate].ownedNodes ~= i;
    }
    foreach (ref e; entries)
        if (!e.ownedNodes.length || e.ownedNodes[0] != e.sourceRoot) return result;
    region.tree.observedBytes = source.observedBytes;
    result.selected = true;
    result.ownerRoot = ownerRoot;
    result.region = region;
    result.updates = entries;
    return result;
}

private struct LiveBlogJsonWriter {
    char[] bytes;
    size_t cap;
    bool ok = true;

    void put(string value) pure {
        if (!ok) return;
        if (value.length > cap - bytes.length) { ok = false; return; }
        bytes ~= value;
    }

    void ordinal(size_t value) pure {
        import std.conv : to;
        put(value == none ? "null" : value.to!string);
    }

    void quote(string value) pure {
        if (!value.length) { put("null"); return; }
        import std.utf : validate, UTFException;
        try validate(value);
        catch (UTFException) { ok = false; return; }
        immutable hex = "0123456789abcdef";
        put("\"");
        foreach (ubyte c; cast(const(ubyte)[]) value) {
            if (!ok) break;
            if (c == '"' || c == '\\') {
                char[2] pair = ['\\', cast(char) c];
                put(cast(string) pair[]);
            } else if (c < 0x20) {
                char[6] control = ['\\', 'u', '0', '0', hex[c >> 4], hex[c & 15]];
                put(cast(string) control[]);
            } else {
                char[1] literal = [cast(char) c];
                put(cast(string) literal[]);
            }
        }
        put("\"");
    }
}

/// Canonical bounded JSON for liveblog-updates:v1. Returns null on budget
/// overflow, malformed UTF-8, or invariant violation for atomic fallback.
package string encodeLiveBlogUpdatesV1(const ref LiveBlogProjectionV1 projection, size_t maxBytes) pure {
    if (!projection.selected || projection.ownerRoot >= maxNodes ||
            projection.updates.length < 2 || projection.updates.length > maxLiveBlogUpdates)
        return null;
    if (maxBytes > 2 * 1024 * 1024) maxBytes = 2 * 1024 * 1024;
    auto w = LiveBlogJsonWriter(null, maxBytes);
    w.put(`{"version":"` ~ liveBlogUpdatesSectionV1 ~ `","ownerRoot":`);
    w.ordinal(projection.ownerRoot);
    w.put(`,"updates":[`);
    foreach (i, ref const u; projection.updates) {
        if (!w.ok || u.sourceRoot >= maxNodes || !u.publishedDate.length ||
                u.publishedDateSource >= maxNodes || !u.ownedNodes.length ||
                (i && u.sourceRoot <= projection.updates[i - 1].sourceRoot))
            return null;
        if (i) w.put(",");
        w.put(`{"sourceRoot":`);
        w.ordinal(u.sourceRoot);
        w.put(`,"publishedDate":`);
        w.quote(u.publishedDate);
        w.put(`,"publishedDateSource":`);
        w.ordinal(u.publishedDateSource);
        w.put(`,"modifiedDate":`);
        w.quote(u.modifiedDate);
        w.put(`,"modifiedDateSource":`);
        w.ordinal(u.modifiedDateSource);
        w.put(`,"headline":`);
        w.quote(u.headline);
        w.put(`,"headlineSource":`);
        w.ordinal(u.headlineSource);
        w.put(`,"author":`);
        w.quote(u.author);
        w.put(`,"authorSource":`);
        w.ordinal(u.authorSource);
        w.put(`,"bodySource":`);
        w.ordinal(u.bodySource);
        w.put(`,"ownedNodes":[`);
        foreach (j, src; u.ownedNodes) {
            if (src >= maxNodes || (j && src <= u.ownedNodes[j - 1])) return null;
            if (j) w.put(",");
            w.ordinal(src);
            if (!w.ok) return null;
        }
        w.put("]}");
    }
    w.put("]}");
    return w.ok ? w.bytes.idup : null;
}

unittest {
    import effects.html_tree : parseHtml;
    import effects.html_semantic_features : analyzeSemanticHtml;
    import std.json : parseJSON;
    enum html = `<html><body><main><article itemscope itemtype="https://schema.org/LiveBlogPosting">` ~
        `<h1 itemprop="headline">Storm response updates</h1>` ~
        `<div itemprop="liveBlogUpdate" itemscope itemtype="https://schema.org/BlogPosting">` ~
        `<h2 itemprop="headline">09:00 — Crews deployed</h2>` ~
        `<time itemprop="datePublished" datetime="2026-05-01T09:00:00Z">09:00</time>` ~
        `<div itemprop="articleBody"><p>Utility crews arrived in the northern district to clear fallen lines.</p></div></div>` ~
        `<div itemprop="liveBlogUpdate" itemscope itemtype="https://schema.org/BlogPosting">` ~
        `<h2 itemprop="headline">10:15 — Power restored (日本語 / العربية)</h2>` ~
        `<time itemprop="datePublished" datetime="2026-05-01T10:15:00Z">10:15</time>` ~
        `<time itemprop="dateModified" datetime="2026-05-01T10:20:00Z">10:20</time>` ~
        `<div itemprop="articleBody"><p>Electricity has been restored to 4,200 homes across three neighborhoods.</p></div></div>` ~
        `</article></main></body></html>`;
    auto parsed = parseHtml(cast(const(ubyte)[]) html);
    auto facts = analyzeSemanticHtml(parsed.tree);
    auto proj = selectLiveBlogUpdatesFromFacts(parsed.tree, facts);
    assert(proj.selected && proj.updates.length == 2);
    assert(proj.updates[0].publishedDate == "2026-05-01T09:00:00Z");
    assert(proj.updates[1].modifiedDate == "2026-05-01T10:20:00Z");
    auto json = encodeLiveBlogUpdatesV1(proj, 65536);
    assert(json.length);
    auto parsedJson = parseJSON(json);
    assert(parsedJson["version"].str == liveBlogUpdatesSectionV1);
    assert(parsedJson["updates"].array.length == 2);
    // Budget cap overflow returns null atomically.
    assert(encodeLiveBlogUpdatesV1(proj, 32).length == 0);
    // Foreign itemscope directly wrapping a liveBlogUpdate must abstain.
    enum wrappedHtml = `<html><body><main><article itemscope itemtype="https://schema.org/LiveBlogPosting">` ~
        `<h1 itemprop="headline">Storm response updates</h1>` ~
        `<div itemscope itemtype="https://schema.org/NewsArticle">` ~
        `<div itemprop="liveBlogUpdate" itemscope itemtype="https://schema.org/BlogPosting">` ~
        `<time itemprop="datePublished" datetime="2026-05-01T09:00:00Z">09:00</time>` ~
        `<div itemprop="articleBody"><p>Utility crews arrived in the northern district to clear fallen lines.</p></div></div></div>` ~
        `<div itemprop="liveBlogUpdate" itemscope itemtype="https://schema.org/BlogPosting">` ~
        `<time itemprop="datePublished" datetime="2026-05-01T10:15:00Z">10:15</time>` ~
        `<div itemprop="articleBody"><p>Electricity has been restored to 4,200 homes across three neighborhoods.</p></div></div>` ~
        `</article></main></body></html>`;
    auto wrappedParsed = parseHtml(cast(const(ubyte)[]) wrappedHtml);
    auto wrappedFacts = analyzeSemanticHtml(wrappedParsed.tree);
    assert(!selectLiveBlogUpdatesFromFacts(wrappedParsed.tree, wrappedFacts).selected);
}
