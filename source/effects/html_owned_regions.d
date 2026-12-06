/// Experimental source-owner-first editorial region projection. This is an
/// additive conservative expansion of a prior editorial selection, not a
/// substitute for proving an owner. Every retained node has exact source
/// provenance; independent scopes are never joined by a text score.
module effects.html_owned_regions;

import effects.html_tree : HtmlTree, HtmlNode, HtmlNodeKind, HtmlAttribute, maxNodes, maxDepth;
import effects.html_tree_walk : attribute, white;
import effects.html_semantic_features : SemanticAnalysis, SemanticNodeFlag, analyzeSemanticHtml;
import effects.html_semantic_blocks : SemanticRegion, SemanticRegionKind;
import effects.html_ownership_projection : sourceTableColumnWitnessesFromFacts, sourceTableScopedHeaderRowFromFacts;
import effects.html_main_content : extractMainContent, MainContentStatus, ExtractionMode,
    selectedContentTreeWithSourceNodes;

enum ownedEditorialVersion = "scrubbed.owned-editorial.v1";
enum size_t maxOwnedEditorialFragments = 64;
private enum none = size_t.max;

enum OwnedRegionRole : ubyte { editorialText, supportingFigure, supportingTable }
struct OwnedRegionDescriptor {
    size_t sourceRoot;
    size_t sourceEnd; // enclosing range; actual retained nodes are region.sourceNodes
    size_t ownerRoot;
    OwnedRegionRole role;
}

struct OwnedEditorialProjection {
    bool selected;
    string reason; // static reason on abstention
    SemanticRegion region;
    size_t[] regionRoots;
    OwnedRegionDescriptor[] descriptors;
}

private bool equalAscii(string a, string b) pure nothrow @nogc {
    if (a.length != b.length) return false;
    foreach (i, ch; a) {
        char c = ch, d = b[i];
        if (c >= 'A' && c <= 'Z') c += 'a' - 'A';
        if (d >= 'A' && d <= 'Z') d += 'a' - 'A';
        if (c != d) return false;
    }
    return true;
}

private bool token(string value, string wanted) pure {
    size_t i;
    while (i < value.length) {
        while (i < value.length && white(value[i])) ++i;
        size_t begin = i;
        while (i < value.length && !white(value[i])) ++i;
        if (equalAscii(value[begin .. i], wanted)) return true;
    }
    return false;
}

private bool scopePresent(const ref HtmlNode n) pure {
    foreach (ref const a; n.attributes) if (a.name == "itemscope") return true;
    return false;
}

private bool typedEditorial(const ref HtmlNode n) pure {
    const string[] roles = ["Article", "NewsArticle", "AnalysisNewsArticle", "AskPublicNewsArticle",
        "BackgroundNewsArticle", "OpinionNewsArticle", "ReportageNewsArticle", "ReviewNewsArticle",
        "TechArticle", "BlogPosting", "LiveBlogPosting", "Report", "ScholarlyArticle",
        "MedicalScholarlyArticle"];
    if (!scopePresent(n)) return false;
    auto types = attribute(n, "itemtype");
    size_t i;
    bool found;
    while (i < types.length) {
        while (i < types.length && white(types[i])) ++i;
        size_t begin = i;
        while (i < types.length && !white(types[i])) ++i;
        if (begin == i) break;
        auto type = types[begin .. i];
        bool known;
        foreach (prefix; ["https://schema.org/", "http://schema.org/"])
            if (type.length > prefix.length && type[0 .. prefix.length] == prefix)
                foreach (role; roles)
                    if (type[prefix.length .. $] == role) known = true;
        if (!known) return false; // mixed or unknown types do not confer authority
        found = true;
    }
    return found;
}

private bool articleOwner(const ref HtmlNode n) pure {
    if (n.kind != HtmlNodeKind.element) return false;
    if (scopePresent(n)) return typedEditorial(n);
    return n.name == "article" || attribute(n, "role") == "article";
}

private bool blockedPathNode(const ref HtmlTree tree, const ref SemanticAnalysis facts,
        size_t i, size_t owner) pure {
    const ref n = tree.nodes[i];
    const ref f = facts.nodes[i];
    if (f.has(SemanticNodeFlag.hidden) || f.has(SemanticNodeFlag.discussion) ||
            f.has(SemanticNodeFlag.reply) || f.has(SemanticNodeFlag.nav) ||
            f.has(SemanticNodeFlag.chrome)) return true;
    if (i != owner && (articleOwner(n) || scopePresent(n))) return true;
    foreach (tag; ["aside", "header", "footer", "form", "textarea", "button", "select", "input", "iframe"])
        if (n.name == tag) return true;
    // The existing discussion-v1 proof catches richer thread aliases. Even
    // an unqualified collection cannot lend new content to this owner.
    foreach (marker; ["commentlist", "messageList", "wp-block-comments", "forum", "forum-post", "comment-list", "reader-comments"])
        if (token(attribute(n, "class"), marker) || token(attribute(n, "id"), marker)) return true;
    return false;
}

private bool validFacts(const ref HtmlTree tree, const ref SemanticAnalysis facts) pure {
    if (!facts.valid || !tree.nodes.length || tree.nodes.length > maxNodes ||
            facts.nodes.length != tree.nodes.length) return false;
    const n = tree.nodes.length;
    size_t[maxDepth + 1] stack;
    size_t active;
    foreach (i, ref const node; tree.nodes) {
        while (active && facts.nodes[stack[active-1]].subtreeEnd == i) --active;
        if ((active && facts.nodes[stack[active-1]].subtreeEnd < i) ||
                node.parentIndex != (active ? stack[active-1] : none) || active == stack.length) return false;
        const end = facts.nodes[i].subtreeEnd;
        if (end <= i || end > n || (node.kind == HtmlNodeKind.text && end != i+1)) return false;
        if (node.parentIndex != none && (node.parentIndex >= i ||
                end > facts.nodes[node.parentIndex].subtreeEnd)) return false;
        // Next source node must be a child/descendant while the current
        // subtree is open, and an outside sibling/ancestor when it closes.
        if (i+1 < n && end > i+1 && tree.nodes[i+1].parentIndex != i) return false;
        stack[active++] = i;
    }
    return true;
}

/// Revalidate an internal fallback selection before attributing protected
/// alternate evidence to the visible editorial owner. Containment alone is
/// insufficient: every retained node must have an unambiguous source path
/// to the same explicit article owner. No foreign, hidden, or chrome path
/// can lend authority, even when a substantive sibling is also retained.
package bool isOwnedEditorialSelectionFromFacts(const ref HtmlTree source,
        const ref SemanticAnalysis facts, size_t ownerRoot,
        scope const(size_t)[] selectedSourceNodes) pure {
    if (!validFacts(source, facts) || ownerRoot >= source.nodes.length ||
            !articleOwner(source.nodes[ownerRoot]) || !selectedSourceNodes.length ||
            selectedSourceNodes.length > source.nodes.length) return false;
    for (size_t p = ownerRoot; p != none; p = source.nodes[p].parentIndex) {
        // A nested article or any foreign scope above the purported owner
        // is ambiguous, just as in the independently expanded selector.
        if (blockedPathNode(source, facts, p, ownerRoot)) return false;
    }
    const end = facts.nodes[ownerRoot].subtreeEnd;
    const root = selectedSourceNodes[0];
    if (root < ownerRoot || root >= end) return false;
    const selectionEnd = facts.nodes[root].subtreeEnd;
    auto permitted = new bool[end - ownerRoot];
    auto retained = new bool[end - ownerRoot];
    permitted[0] = true;
    for (size_t p = ownerRoot + 1; p < end; ++p)
        permitted[p - ownerRoot] = permitted[source.nodes[p].parentIndex - ownerRoot] &&
            !blockedPathNode(source, facts, p, ownerRoot);
    bool substantive;
    foreach (i, p; selectedSourceNodes) {
        if (p < root || p >= selectionEnd || (i && p <= selectedSourceNodes[i-1]) ||
                !permitted[p - ownerRoot]) return false;
        if (i) {
            const parent = source.nodes[p].parentIndex;
            if (parent < root || !retained[parent - ownerRoot]) return false;
        }
        retained[p - ownerRoot] = true;
        if (source.nodes[p].kind == HtmlNodeKind.text &&
                !facts.nodes[p].has(SemanticNodeFlag.inLink) && facts.nodes[p].ownTextBytes)
            substantive = true;
    }
    return substantive;
}

/// Prove whether an already-selected compatibility region has a single,
/// unambiguous native/typed editorial article owner with substantive non-link
/// prose and no unblocked peer article siblings in its container (ruling out
/// multi-article index listings, nav-only pages, forum threads, and thin stubs).
package size_t ownedArticleOwnerFromFacts(const ref HtmlTree source,
        const ref SemanticAnalysis facts,
        scope const(size_t)[] selectedSourceNodes) pure {
    if (!validFacts(source, facts) || !selectedSourceNodes.length ||
            selectedSourceNodes.length > source.nodes.length) return none;
    const baselineRoot = selectedSourceNodes[0];
    if (baselineRoot >= source.nodes.length) return none;
    size_t owner = none;
    for (size_t p = baselineRoot; p != none; p = source.nodes[p].parentIndex) {
        if (articleOwner(source.nodes[p])) {
            if (owner != none || blockedPathNode(source, facts, p, p)) return none;
            owner = p;
        } else if (blockedPathNode(source, facts, p, p) || scopePresent(source.nodes[p])) {
            return none;
        }
    }
    if (owner == none) return none;
    if (!isOwnedEditorialSelectionFromFacts(source, facts, owner, selectedSourceNodes))
        return none;

    // Require substantive non-link body prose (not a heading-only or thin stub
    // and not a link-dominated directory card).
    size_t nonLinkBytes, nonHeadingNonLinkBytes, linkBytes;
    foreach (p; selectedSourceNodes) {
        if (source.nodes[p].kind != HtmlNodeKind.text) continue;
        const bytes = facts.nodes[p].ownTextBytes;
        if (!bytes) continue;
        if (facts.nodes[p].has(SemanticNodeFlag.inLink)) {
            linkBytes += bytes;
            continue;
        }
        nonLinkBytes += bytes;
        bool inHeading;
        for (size_t a = source.nodes[p].parentIndex; a != none && a >= owner; a = source.nodes[a].parentIndex) {
            if (facts.nodes[a].has(SemanticNodeFlag.heading)) { inHeading = true; break; }
            if (a == owner) break;
        }
        if (!inHeading) nonHeadingNonLinkBytes += bytes;
    }
    if (nonHeadingNonLinkBytes < 80 || nonLinkBytes < linkBytes) return none;

    // Reject multi-article index listings: if the enclosing <main> (or <body> /
    // document root when outside <main>) contains another independent, unblocked
    // article owner outside `owner`'s subtree, do not classify as a single article.
    size_t container = none;
    size_t bodyContainer = none;
    size_t rootContainer = none;
    for (size_t p = source.nodes[owner].parentIndex; p != none; p = source.nodes[p].parentIndex) {
        if (facts.nodes[p].has(SemanticNodeFlag.main)) { container = p; break; }
        if (bodyContainer == none && source.nodes[p].name == "body") bodyContainer = p;
        rootContainer = p;
    }
    if (container == none) container = bodyContainer != none ? bodyContainer : rootContainer;
    if (container != none) {
        const containerEnd = facts.nodes[container].subtreeEnd;
        const ownerEnd = facts.nodes[owner].subtreeEnd;
        for (size_t i = container + 1; i < containerEnd;) {
            if (i == owner) { i = ownerEnd; continue; }
            if (blockedPathNode(source, facts, i, i)) {
                i = facts.nodes[i].subtreeEnd;
                continue;
            }
            if (articleOwner(source.nodes[i])) return none;
            ++i;
        }
    }
    return owner;
}

private struct WorkingTree {
    HtmlTree tree;
    size_t[] origins;
    bool valid;
}

private WorkingTree withoutRoots(const ref HtmlTree source, const ref SemanticAnalysis facts,
        scope const(size_t)[] roots) pure {
    WorkingTree result;
    auto n = source.nodes.length;
    size_t previousEnd;
    foreach (root; roots) {
        if (root >= n || root < previousEnd) return result;
        previousEnd = facts.nodes[root].subtreeEnd;
    }
    auto remap = new size_t[n];
    size_t at;
    for (size_t i; i < n;) {
        if (at < roots.length && i == roots[at]) {
            i = facts.nodes[i].subtreeEnd; ++at; continue;
        }
        const ref node = source.nodes[i];
        remap[i] = result.tree.nodes.length;
        result.tree.nodes ~= HtmlNode(node.kind, node.parentIndex == none ? none : remap[node.parentIndex],
            node.name, node.text, node.attributes.dup);
        result.origins ~= i++;
    }
    result.tree.observedBytes = source.observedBytes;
    result.valid = true;
    return result;
}

private OwnedEditorialProjection selectWorking(const ref HtmlTree source,
        const ref SemanticAnalysis facts, const ref HtmlTree working,
        scope const(size_t)[] origins, bool preserveJoinControls) pure {
    OwnedEditorialProjection result;
    size_t origin(size_t i) pure { return origins.length ? origins[i] : i; }
    auto winner = extractMainContent(working, false, ExtractionMode.standard, preserveJoinControls);
    if (winner.status != MainContentStatus.selected || winner.node >= working.nodes.length) { result.reason="legacy-no-dom"; return result; }
    size_t baselineRoot = origin(winner.node);
    size_t owner = none;
    // Establish the owner by source role, not by matching a class substring
    // or expanding until a score gets larger. Distinct nested articles and
    // foreign typed ancestors above a native article are ambiguous.
    for (size_t p = baselineRoot; p != none; p = source.nodes[p].parentIndex) {
        if (articleOwner(source.nodes[p])) {
            if (owner != none) { result.reason="nested-owner"; return result; }
            owner = p;
            if (blockedPathNode(source, facts, p, p)) { result.reason="blocked-owner"; return result; }
        } else if (blockedPathNode(source, facts, p, p) || scopePresent(source.nodes[p])) { result.reason="blocked-owner-ancestry"; return result; }
    }
    if (owner == none || owner == baselineRoot) { result.reason=owner==none?"no-owner":"already-owner"; return result; }
    const size_t ownerEnd = facts.nodes[owner].subtreeEnd;
    const size_t baselineEnd = facts.nodes[baselineRoot].subtreeEnd;
    size_t ownerAt = owner;
    if (origins.length) {
        ownerAt = none;
        foreach (i, sourceIndex; origins) if (sourceIndex == owner) { ownerAt = i; break; }
    }
    if (ownerAt == none) { result.reason="owner-missing"; return result; }
    const auto baseline = selectedContentTreeWithSourceNodes(working, winner.node);
    const auto whole = selectedContentTreeWithSourceNodes(working, ownerAt);
    const n = source.nodes.length;
    auto keep = new bool[n];
    auto permitted = new bool[n];
    auto safe = new bool[n];
    foreach (i; whole.sourceNodes) permitted[origin(i)] = true;
    safe[owner] = true;
    for (size_t p = owner + 1; p < ownerEnd; ++p) {
        const ref node = source.nodes[p];
        safe[p] = permitted[p] && safe[node.parentIndex] && !blockedPathNode(source, facts, p, owner);
    }
    auto ancestors(size_t from) pure {
        for (size_t p = from; p != owner && !keep[p]; p = source.nodes[p].parentIndex)
            keep[p] = true;
        keep[owner] = true;
    }
    // Never drop even a baseline-visible correction to justify expansion.
    // Refuse if the baseline already includes a foreign/unproven region.
    foreach (at; baseline.sourceNodes) {
        auto p = origin(at);
        if (p < owner || p >= ownerEnd || !safe[p]) { result.reason="baseline-not-safe"; return result; }
        keep[p] = true;
    }
    ancestors(baselineRoot == owner ? owner : source.nodes[baselineRoot].parentIndex);
    result.regionRoots ~= baselineRoot;
    result.descriptors ~= OwnedRegionDescriptor(baselineRoot, baselineEnd, owner, OwnedRegionRole.editorialText);

    bool qualifiedTable(size_t root) pure {
        uint rows;
        bool headerOrCaption;
        for (size_t j = root + 1; j < facts.nodes[root].subtreeEnd; ++j) {
            if (!safe[j]) continue;
            rows += source.nodes[j].name == "tr";
            headerOrCaption |= source.nodes[j].name == "th" || source.nodes[j].name == "caption";
        }
        return rows >= 2 && headerOrCaption;
    }
    bool qualifiedFigure(size_t root) pure {
        bool caption, image, emptyAltImage;
        size_t images;
        for (size_t j = root + 1; j < facts.nodes[root].subtreeEnd; ++j) {
            if (!safe[j]) continue;
            const ref node = source.nodes[j];
            caption |= node.name == "figcaption" && facts.nodes[j].visibleTextBytes > 0;
            if (node.name != "img") continue;
            ++images;
            if (!attribute(node, "src").length) continue;
            image = true;
            foreach (ref const attr; node.attributes)
                if (attr.name == "alt" && !attr.value.length &&
                        !facts.nodes[j].has(SemanticNodeFlag.inLink)) emptyAltImage = true;
        }
        // A caption corroborates the image's source role. A single native,
        // unlinked figure with explicitly empty alt and no source text
        // adds only image provenance, not speculative editorial prose.
        return image && (caption || (images == 1 && emptyAltImage &&
            facts.nodes[root].visibleTextBytes == 0));
    }
    bool additional;
    for (size_t i = owner + 1; i < ownerEnd; ++i) {
        if (i >= baselineRoot && i < baselineEnd) { i = baselineEnd - 1; continue; }
        if (!safe[i]) continue;
        const ref node = source.nodes[i];
        const ref fact = facts.nodes[i];
        OwnedRegionRole role;
        bool include;
        if (node.name == "figure" && qualifiedFigure(i)) { role = OwnedRegionRole.supportingFigure; include = true; }
        else if (node.name == "table" && qualifiedTable(i)) { role = OwnedRegionRole.supportingTable; include = true; }
        if (!include) continue;
        const end = fact.subtreeEnd;
        // Do not partially project a table or figure to hide malformed or
        // foreign evidence. A disjoint safe retained subtree is required.
        bool entire = true;
        foreach (j; i .. end) if (!safe[j] || keep[j] || (j >= baselineRoot && j < baselineEnd)) {
            entire = false; break;
        }
        if (!entire) continue;
        if (result.regionRoots.length >= maxOwnedEditorialFragments) return OwnedEditorialProjection.init;
        ancestors(node.parentIndex);
        foreach (j; i .. end) keep[j] = true;
        result.regionRoots ~= i;
        result.descriptors ~= OwnedRegionDescriptor(i, end, owner, role);
        additional = true;
        i = end - 1;
    }
    if (!additional) { result = OwnedEditorialProjection.init; result.reason="no-additional-region"; return result; }
    import std.algorithm.sorting : sort;
    sort(result.regionRoots);
    sort!((a,b) => a.sourceRoot < b.sourceRoot)(result.descriptors);
    auto remap = new size_t[n];
    // No generated wrapper or reparented source node: connective ancestors
    // are retained without adding unrelated text. Direct parent relation and
    // exact source ordinal mapping hold by construction.
    foreach (i; owner .. ownerEnd) if (keep[i]) {
        const ref node = source.nodes[i];
        if (i != owner && !keep[node.parentIndex]) return OwnedEditorialProjection.init;
        remap[i] = result.region.tree.nodes.length;
        result.region.tree.nodes ~= HtmlNode(node.kind, i == owner ? none : remap[node.parentIndex],
            node.name, node.text, node.attributes.dup);
        result.region.sourceNodes ~= i;
        result.region.tree.observedBytes += HtmlNode.sizeof + node.name.length + node.text.length;
        foreach (ref const attr; node.attributes)
            result.region.tree.observedBytes += HtmlAttribute.sizeof + attr.name.length + attr.value.length;
    }
    result.region.kind = SemanticRegionKind.article;
    result.region.sourceRoot = owner;
    result.selected = true;
    return result;
}

/// Recover an omitted native header only through explicit same-table
/// `headers` IDREF or a native column scope in a retained thead and a
/// separately retained data cell. Physical table membership, exact retained
/// row/source paths, and global unique ID where supplied establish authority. Generic class/id scoring cannot override that
/// relationship. This does not broaden article selection or reclassify a
/// compatibility fallback. It never inserts a row, table or data cell.
package bool repairSelectedTableHeadersFromFacts(const ref HtmlTree source,
        const ref SemanticAnalysis facts, ref SemanticRegion region,
        scope const(size_t)[] excludedRoots = null) pure {
    if (!validFacts(source, facts) || region.kind == SemanticRegionKind.discussion ||
            region.kind == SemanticRegionKind.forum ||
            !region.sourceNodes.length || region.sourceRoot != region.sourceNodes[0] ||
            region.sourceNodes.length != region.tree.nodes.length ||
            region.sourceRoot >= source.nodes.length) return false;
    const n = source.nodes.length;
    const end = facts.nodes[region.sourceRoot].subtreeEnd;
    auto keep = new bool[n];
    bool hasTable;
    foreach (i, src; region.sourceNodes) {
        if (src < region.sourceRoot || src >= end || (i && src <= region.sourceNodes[i-1])) return false;
        const ref a = source.nodes[src];
        const ref b = region.tree.nodes[i];
        if (a.kind != b.kind || a.name != b.name || a.text != b.text || a.attributes != b.attributes ||
                (!i && b.parentIndex != none) ||
                (i && (b.parentIndex >= i || region.sourceNodes[b.parentIndex] != a.parentIndex))) return false;
        keep[src] = true;
        hasTable |= a.kind == HtmlNodeKind.element && a.name == "table";
    }
    if (!hasTable) return false;

    // IDs are case-sensitive and unique within the document, not merely
    // within this selected table. Duplicate or foreign IDs convey no proof.
    size_t[string] ids;
    auto tableFor = new size_t[n];
    auto excluded = new bool[n];
    size_t previousEnd;
    foreach (root; excludedRoots) {
        if (root >= n || root < previousEnd) return false;
        previousEnd = facts.nodes[root].subtreeEnd;
        excluded[root .. previousEnd] = true;
    }
    size_t retainedTables;
    foreach (i, ref const node; source.nodes) {
        const p = node.parentIndex;
        tableFor[i] = node.kind == HtmlNodeKind.element && node.name == "table" ? i :
            p == none ? none : tableFor[p];
        if (node.kind != HtmlNodeKind.element) continue;
        const id = attribute(node, "id");
        if (id.length) {
            auto existing = id in ids;
            if (existing !is null) *existing = none;
            else ids[id] = i;
        }
        if (tableFor[i] == i && keep[i] && ++retainedTables > 256) return false;
    }

    bool physicalCell(size_t i, size_t table) pure {
        auto row = source.nodes[i].parentIndex;
        if (row == none || source.nodes[row].name != "tr") return false;
        auto group = source.nodes[row].parentIndex;
        if (group == table) return true;
        if (group == none) return false;
        const tag = source.nodes[group].name;
        return (tag == "thead" || tag == "tbody" || tag == "tfoot") && source.nodes[group].parentIndex == table;
    }
    // The selected table must itself be in an unambiguous explicit article
    // owner. Source-role proof does not borrow from a nearby independent
    // article, nested table in a reply, or a generic page layout grid.
    auto tableAuthority = new ubyte[n]; // 0 unknown, 1 no, 2 yes
    bool ownedTable(size_t table) pure {
        if (tableAuthority[table]) return tableAuthority[table] == 2;
        tableAuthority[table] = 1;
        const role = attribute(source.nodes[table], "role");
        if (excluded[table] || (role.length && role != "table")) return false;
        size_t owner = none;
        for (auto p = table; p != none; p = source.nodes[p].parentIndex) {
            if (articleOwner(source.nodes[p])) {
                if (owner != none || blockedPathNode(source, facts, p, p)) return false;
                owner = p;
            } else if (blockedPathNode(source, facts, p, p) || scopePresent(source.nodes[p])) return false;
        }
        if (owner == none) return false;
        tableAuthority[table] = 2;
        return true;
    }
    bool safeCellPath(size_t i, size_t table) pure {
        for (auto p = i; p != table; p = source.nodes[p].parentIndex)
            if (excluded[p] || blockedPathNode(source, facts, p, table)) return false;
        return true;
    }
    bool interactive(const ref HtmlNode node) pure {
        foreach (ref const a; node.attributes) {
            if (a.name == "contenteditable" || a.name == "tabindex" || a.name == "aria-haspopup" ||
                    (a.name.length > 2 && a.name[0..2] == "on")) return true;
        }
        return false;
    }
    // An IDREF is not permission to restore an interactive/foreign or
    // hidden subtree; permit plain text and a narrowly bounded inline
    // source label only. Refusal leaves geometry incomplete as before.
    bool safeHeader(size_t i, size_t table) pure {
        const ref cell = source.nodes[i];
        if (cell.kind != HtmlNodeKind.element || cell.name != "th" || keep[i] ||
                tableFor[i] != table || !physicalCell(i, table) ||
                !keep[cell.parentIndex] || !safeCellPath(i, table) ||
                !facts.nodes[i].visibleTextBytes || interactive(cell)) return false;
        foreach (j; i+1 .. facts.nodes[i].subtreeEnd) {
            const ref node = source.nodes[j];
            if (keep[j] || excluded[j] || blockedPathNode(source, facts, j, table)) return false;
            if (node.kind == HtmlNodeKind.text) continue;
            bool inlineLabel;
            foreach (tag; ["span", "strong", "em", "b", "i", "u", "small", "sup", "sub",
                    "abbr", "dfn", "code", "br", "wbr", "s", "mark", "a"])
                if (node.name == tag) { inlineLabel = true; break; }
            if (!inlineLabel) return false;
            // A link can carry a label, not an independent action control.
            auto role = attribute(node,"role");
            if (role.length && (role != "link" || node.name != "a")) return false;
            if (interactive(node)) return false;
        }
        return !attribute(cell,"role").length;
    }
    bool changed;
    size_t restored;
    auto hasRetainedData = new bool[n];
    auto retainedData = new bool[n];
    foreach (src; region.sourceNodes) {
        const ref cell = source.nodes[src];
        if (cell.kind != HtmlNodeKind.element || (cell.name != "td" && cell.name != "th")) continue;
        auto table = tableFor[src];
        auto references = attribute(cell, "headers");
        if (table == none || !keep[table] || !ownedTable(table) ||
                !physicalCell(src, table) || !safeCellPath(src, table)) continue;
        // A retained explicit body row label is a physical column anchor,
        // independently of a td. Header-to-header IDREF recovery remains
        // disallowed; only the geometry-checked scope route uses this proof.
        if (cell.name == "th") {
            auto group=source.nodes[cell.parentIndex].parentIndex;
            if (group == none || source.nodes[group].name != "tbody" ||
                    attribute(cell,"scope") != "row") continue;
        }
        hasRetainedData[table] = true;
        retainedData[src] = true;
        if (cell.name!="td" || !references.length) continue;
        size_t at;
        while (at < references.length) {
            while (at < references.length && white(references[at])) ++at;
            const begin = at;
            while (at < references.length && !white(references[at])) ++at;
            if (begin == at) break;
            const found = references[begin..at] in ids;
            if (found is null || *found == none || !safeHeader(*found, table)) continue;
            if (++restored > 8192) return false; // same physical-anchor cap as source projection
            keep[*found .. facts.nodes[*found].subtreeEnd] = true;
            changed = true;
        }
    }
    // HTML also supplies explicit ordinary column ownership without IDREFs:
    // a native scope=col header in its own retained thead row, with a
    // retained body-cell (data or explicit tbody row label) witness spanning its exact physical source column.
    // Restrict this route to one source slot; malformed or hidden source
    // geometry and ambiguous/group/multislot scope are not inferred.
    auto builtScopeWitness = new bool[n];
    auto witnessedHeaders = new bool[n];
    foreach (src; region.sourceRoot .. end) {
        const ref cell = source.nodes[src];
        if (cell.name != "th" || keep[src] || !equalAscii(attribute(cell,"scope"),"col")) continue;
        auto table = tableFor[src];
        if (table == none || !hasRetainedData[table] || !safeHeader(src,table)) continue;
        auto row = cell.parentIndex;
        auto group = source.nodes[row].parentIndex;
        if (group == none || source.nodes[group].name != "thead" || source.nodes[group].parentIndex != table)
            continue;
        bool single = true;
        foreach (ref const a; cell.attributes)
            if ((a.name == "colspan" || a.name == "rowspan") && a.value != "1") single = false;
        if (!single) continue;
        auto id = attribute(cell,"id");
        if (id.length) {
            auto found = id in ids;
            if (found is null || *found != src) continue;
        }
        if (!builtScopeWitness[table]) {
            builtScopeWitness[table] = true;
            sourceTableColumnWitnessesFromFacts(source,facts,table,retainedData,witnessedHeaders);
        }
        if (!witnessedHeaders[src]) continue;
        if (++restored > 8192) return false;
        keep[src .. facts.nodes[src].subtreeEnd] = true;
        changed = true;
    }
    if (!changed) return false;

    HtmlTree repaired;
    repaired.observedBytes = region.tree.observedBytes;
    size_t[] repairedNodes;
    auto remap = new size_t[n];
    foreach (i; region.sourceRoot .. end) if (keep[i]) {
        const ref node = source.nodes[i];
        if (i != region.sourceRoot && !keep[node.parentIndex]) return false;
        remap[i] = repaired.nodes.length;
        repaired.nodes ~= HtmlNode(node.kind, i == region.sourceRoot ? none : remap[node.parentIndex],
            node.name, node.text, node.attributes.dup);
        repairedNodes ~= i;
    }
    region.tree = repaired;
    region.sourceNodes = repairedNodes;
    return true;
}

/// An unclassified compatibility selection can retain independently declared
/// source-document support without claiming it is an article. This path
/// expands only full disjoint native data tables within a single source
/// document landmark, never arbitrary sibling prose.
package bool expandSelectedDocumentSupportFromFacts(const ref HtmlTree source,
        const ref SemanticAnalysis facts, ref SemanticRegion region,
        scope const(size_t)[] excludedRoots = null, bool allowPrimaryColumn = false,
        bool allowScopedHeaderRow = false) pure {
    if (!validFacts(source, facts) || region.kind != SemanticRegionKind.other ||
            !region.compatibilityFallback || !region.sourceNodes.length ||
            region.sourceRoot >= source.nodes.length || region.sourceNodes[0] != region.sourceRoot ||
            region.sourceNodes.length != region.tree.nodes.length ||
            region.explicitEditorialOwner != none) return false;
    const n = source.nodes.length;
    const originalRoot = region.sourceRoot;
    const originalEnd = facts.nodes[originalRoot].subtreeEnd;
    auto retained = new bool[n];
    foreach (i, src; region.sourceNodes) {
        if (src < originalRoot || src >= originalEnd || (i && src <= region.sourceNodes[i-1])) return false;
        const ref from = source.nodes[src]; const ref held = region.tree.nodes[i];
        if (from.kind != held.kind || from.name != held.name || from.text != held.text || from.attributes != held.attributes ||
                (!i && held.parentIndex != none) ||
                (i && (held.parentIndex >= i || region.sourceNodes[held.parentIndex] != from.parentIndex))) return false;
        retained[src] = true;
    }

    auto excluded = new bool[n];
    size_t previousEnd;
    foreach (root; excludedRoots) {
        if (root >= n || root < previousEnd) return false;
        previousEnd = facts.nodes[root].subtreeEnd;
        excluded[root .. previousEnd] = true;
    }
    // We do not compute CSS/JS visibility. Explicit tabs/panels, ambiguous
    // collapsed UI and common hidden-presentation markers withhold authority
    // for *new* tables; they cannot expand a compatibility selection.
    bool ambiguousPresentation(const ref HtmlNode node) pure {
        foreach (role; ["tabpanel", "tab", "tablist", "dialog", "menu", "presentation", "none"])
            if (token(attribute(node,"role"),role)) return true;
        foreach (marker; ["tab", "tabs", "tabpanel", "tab-panel", "tab_panel", "tab-content", "tab_content",
                "tab-pane", "tab_pane", "page-tabs", "page_tabs", "collapse", "collapsed", "hidden",
                "is-hidden", "visually-hidden", "sr-only", "display-none", "d-none",
                "side-col", "side_col", "side-column", "side_column", "sidebar", "right-col", "right_col",
                "right-column", "right_column", "related-content", "related_content", "related-links",
                "related-articles", "related_articles", "recommended-content", "recommendations",
                "sponsored", "advertisement", "popover", "modal", "dialog"])
            if (token(attribute(node,"class"),marker) || token(attribute(node,"id"),marker)) return true;
        const label=attribute(node,"aria-label");
        foreach (marker; ["sidebar","related","recommended","recommendations","sponsored","advertisement"])
            if (token(label,marker)) return true;
        if (token(label,"column") && (token(label,"side") || token(label,"right"))) return true;
        foreach (tag; ["dialog","summary","object","embed","canvas","video","audio","label"])
            if (node.name==tag) return true;
        foreach (ref const a; node.attributes)
            if (a.name=="popover" || a.name=="popovertarget" || a.name=="aria-modal" ||
                    a.name=="aria-controls" || a.name=="aria-haspopup" || a.name=="contenteditable" ||
                    a.name=="tabindex" || (a.name=="aria-expanded" && equalAscii(a.value,"false")) ||
                    (a.name.length>2 && a.name[0..2]=="on")) return true;
        const id = attribute(node,"id");
        if (id.length > 5 && equalAscii(id[0..5],"tabs-")) return true;
        if (node.name == "details") {
            bool open;
            foreach (ref const a; node.attributes) if (a.name == "open") open = true;
            if (!open) return true;
        }
        foreach (ref const a; node.attributes)
            if (a.name == "role" && (a.value == "button" || a.value == "switch")) return true;
        return false;
    }
    bool pathRole(const ref HtmlNode node, bool owner) pure {
        const role=attribute(node,"role");
        if (!role.length || (owner && equalAscii(role,"main")) ||
                (node.name=="table" && equalAscii(role,"table"))) return true;
        foreach (allowed; ["region","group","document","list","listitem","heading","paragraph","note"])
            if (equalAscii(role,allowed)) return true;
        return false;
    }
    bool allowedPath(size_t i, size_t root) pure {
        for (auto p=i; p!=none; p=source.nodes[p].parentIndex) {
            if (excluded[p] || blockedPathNode(source,facts,p,root) || ambiguousPresentation(source.nodes[p]) ||
                    !pathRole(source.nodes[p],p==root))
                return false;
            if (p==root) return true;
        }
        return false;
    }
    bool visibleLandmark(size_t i) pure {
        for (auto p=i; p!=none; p=source.nodes[p].parentIndex)
            if (facts.nodes[p].has(SemanticNodeFlag.hidden) || excluded[p] ||
                    ambiguousPresentation(source.nodes[p])) return false;
        return true;
    }
    bool nativeMain(const ref HtmlNode node) pure {
        if (node.kind != HtmlNodeKind.element) return false;
        auto role = attribute(node,"role");
        return (node.name == "main" && (!role.length || equalAscii(role,"main"))) || equalAscii(role,"main");
    }
    bool primaryColumn(const ref HtmlNode node) pure {
        if (node.kind != HtmlNodeKind.element || (node.name != "div" && node.name != "section") ||
                attribute(node,"role").length) return false;
        foreach (marker; ["main-col","main_col","main-column","main_column",
                          "primary-col","primary_col","primary-column","primary_column"])
            if (token(attribute(node,"class"),marker)) return true;
        return false;
    }
    size_t owner = none;
    bool column;
    foreach (i, ref const node; source.nodes) {
        if (!nativeMain(node) || !visibleLandmark(i)) continue;
        if (owner != none) return false;
        owner = i;
    }
    if (owner == none && allowPrimaryColumn) {
        foreach (i, ref const node; source.nodes) {
            if (!primaryColumn(node) || !visibleLandmark(i)) continue;
            if (owner != none) return false;
            owner = i;
        }
        column = owner != none;
    }
    if (owner == none || owner >= originalRoot || originalEnd > facts.nodes[owner].subtreeEnd ||
            scopePresent(source.nodes[owner]) || articleOwner(source.nodes[owner]) ||
            !allowedPath(originalRoot,owner)) return false;
    for (size_t p=owner; p!=none; p=source.nodes[p].parentIndex)
        if (excluded[p] || blockedPathNode(source,facts,p,owner) || ambiguousPresentation(source.nodes[p]) ||
                !pathRole(source.nodes[p],p==owner)) return false;
    const end = facts.nodes[owner].subtreeEnd;
    // A document landmark with another explicit article/typed editorial
    // region is not authority to join that independent publication.
    foreach (i; owner+1 .. end)
        if (!facts.nodes[i].has(SemanticNodeFlag.hidden) &&
                (articleOwner(source.nodes[i]) || facts.nodes[i].has(SemanticNodeFlag.articleBody))) return false;

    if (column) {
        // A layout class is not a standardized landmark. Its narrower trial
        // requires independent document structure: direct visible h1 plus
        // multiple substantial low-link prose/list siblings; the existing
        // primary must belong to one of those content branches.
        uint headings, branches;
        bool baselineBranch;
        for (size_t i=owner+1; i<end; i=facts.nodes[i].subtreeEnd) {
            const ref node=source.nodes[i];
            const ref fact=facts.nodes[i];
            if (node.kind != HtmlNodeKind.element || !allowedPath(i,owner)) continue;
            if (node.name=="h1" && fact.visibleTextBytes && !fact.linkTextBytes) ++headings;
            if ((node.name=="p" || node.name=="ul" || node.name=="ol") &&
                    fact.visibleTextBytes>=80 && cast(ulong)fact.linkTextBytes*4<=fact.visibleTextBytes) {
                ++branches;
                baselineBranch |= originalRoot>=i && originalEnd<=fact.subtreeEnd;
            }
        }
        if (headings != 1 || branches < 2 || !baselineBranch) return false;
    }

    void preserveAncestors(size_t p) pure {
        for (; p!=none && !retained[p]; p=source.nodes[p].parentIndex) {
            retained[p] = true;
            if (p==owner) break;
        }
    }
    bool tableRole(const ref HtmlNode node) pure {
        auto role=attribute(node,"role");
        if (!role.length) return true;
        if (node.name=="table") return equalAscii(role,"table");
        if (node.name=="tr") return equalAscii(role,"row");
        if (node.name=="thead" || node.name=="tbody" || node.name=="tfoot") return equalAscii(role,"rowgroup");
        if (node.name=="th") return equalAscii(role,"columnheader") || equalAscii(role,"rowheader");
        if (node.name=="td") return equalAscii(role,"cell");
        if (node.name=="a") return equalAscii(role,"link");
        if (node.name=="img") return equalAscii(role,"img");
        return false; // arbitrary interactive or foreign roles cannot lend support authority
    }
    bool nativeDataTable(size_t root) pure {
        const role=attribute(source.nodes[root],"role");
        if (role.length && role!="table") return false;
        const ref f=facts.nodes[root];
        if (f.visibleTextBytes == 0 || cast(ulong)f.linkTextBytes*3>f.visibleTextBytes) return false;
        uint rows, heads, data;
        bool headGroup, caption;
        foreach (i; root .. f.subtreeEnd) {
            const ref node=source.nodes[i];
            if (retained[i] || excluded[i] || blockedPathNode(source,facts,i,owner) ||
                    ambiguousPresentation(node) || (i!=root && node.name=="table")) return false;
            if (node.kind!=HtmlNodeKind.element) continue;
            if (!tableRole(node)) return false;
            if (node.name=="caption" && node.parentIndex==root && facts.nodes[i].visibleTextBytes)
                caption = true;
            if (node.name=="tr") {
                auto p=node.parentIndex;
                if (p!=root && ((source.nodes[p].name!="thead" && source.nodes[p].name!="tbody" &&
                        source.nodes[p].name!="tfoot") || source.nodes[p].parentIndex!=root)) return false;
                ++rows;
            }
            if (node.name=="td" || node.name=="th") {
                auto p=node.parentIndex;
                if (p==none || source.nodes[p].name!="tr") return false;
                if (node.name=="th" && facts.nodes[i].visibleTextBytes) {
                    ++heads;
                    auto group=source.nodes[p].parentIndex;
                    headGroup |= group!=root && source.nodes[group].name=="thead";
                } else if (node.name=="td" && facts.nodes[i].visibleTextBytes) ++data;
            }
        }
        // Explicit first-row column scope is a native structural proof but
        // never borrowed by the weaker class-derived primary-column route.
        return rows>=2 && heads && data && (caption || headGroup ||
            (allowScopedHeaderRow && !column && sourceTableScopedHeaderRowFromFacts(source,facts,root)));
    }
    size_t tables;
    for (size_t i=owner+1; i<end; ++i) {
        const ref node=source.nodes[i];
        if (node.kind!=HtmlNodeKind.element || node.name!="table" || retained[i] ||
                (column && node.parentIndex!=owner) || !allowedPath(i,owner) || !nativeDataTable(i)) continue;
        if (++tables>maxOwnedEditorialFragments) return false;
        preserveAncestors(node.parentIndex);
        retained[i .. facts.nodes[i].subtreeEnd] = true;
        i=facts.nodes[i].subtreeEnd-1;
    }
    if (!tables) return false;
    preserveAncestors(source.nodes[originalRoot].parentIndex);
    if (!retained[owner]) return false;
    HtmlTree map;
    map.observedBytes=region.tree.observedBytes;
    size_t[] mapped;
    auto remap=new size_t[n];
    foreach (i; owner .. end) if (retained[i]) {
        const ref node=source.nodes[i];
        if (i!=owner && !retained[node.parentIndex]) return false;
        remap[i]=map.nodes.length;
        map.nodes~=HtmlNode(node.kind,i==owner?none:remap[node.parentIndex],
            node.name,node.text,node.attributes.dup);
        mapped~=i;
    }
    region.sourceRoot=owner;
    region.tree=map;
    region.sourceNodes=mapped;
    return true;
}

/// Borrow facts for this exact parsed source. Excluded roots are supplied
/// by independently proven owner lanes (discussion or a separately preserved
/// hidden alternate); sorted disjoint source ordinals only. If expansion does
/// not earn explicit source-role evidence, retain prior selection on that
/// same excluded projection; never reintroduce a preserved/foreign region.
package OwnedEditorialProjection selectOwnedEditorialFromFacts(const ref HtmlTree tree,
        const ref SemanticAnalysis facts, scope const(size_t)[] excludedRoots = null,
        bool preserveJoinControls = false) pure {
    if (!validFacts(tree, facts)) return OwnedEditorialProjection.init;
    if (!excludedRoots.length)
        return selectWorking(tree, facts, tree, null, preserveJoinControls);
    auto projected = withoutRoots(tree, facts, excludedRoots);
    if (!projected.valid) return OwnedEditorialProjection.init;
    return selectWorking(tree, facts, projected.tree, projected.origins, preserveJoinControls);
}

/// Public source-only entry point. Exclusion authority and borrowed facts
/// are reserved for internal stages that establish ownership independently.
OwnedEditorialProjection selectOwnedEditorial(const ref HtmlTree tree,
        bool preserveJoinControls = false) pure {
    const auto facts = analyzeSemanticHtml(tree);
    return selectOwnedEditorialFromFacts(tree, facts, null, preserveJoinControls);
}

unittest {
    import effects.html_tree : parseHtml;
    import effects.html_semantic_features : analyzeSemanticHtml;
    import effects.html_main_content_markdown : extractMainContentMarkdown;
    import effects.html_markdown : renderMarkdownFrom;
    import std.algorithm.searching : canFind;
    enum p = "Residents discussed the municipal project during a public council meeting last week. The independent report contains contextual details about the schedule, costs and consultation period. Local officials published the timetable after receiving community feedback. ";
    enum body = `<div class="article-content"><p>` ~ p ~ p ~ p ~ `</p><p>` ~ p ~ p ~ `</p></div>`;
    enum figure = `<figure><img src="https://example.invalid/photo.png" alt="The meeting"><figcaption>Municipal hall during the council meeting.</figcaption></figure>`;
    enum table = `<table><tr><th>Route</th><th>Hour</th></tr><tr><td>A</td><td>17:30</td></tr></table>`;
    auto parsed = parseHtml(cast(const(ubyte)[])("<article>" ~ body ~ figure ~ table ~ "</article>"));
    assert(parsed.isParsed);
    auto facts = analyzeSemanticHtml(parsed.tree);
    auto baseline = extractMainContentMarkdown(parsed.tree);
    assert(!baseline.markdown.canFind("Municipal hall") && !baseline.markdown.canFind("17:30"));
    auto projected = selectOwnedEditorialFromFacts(parsed.tree, facts);
    assert(projected.selected && projected.regionRoots.length == 3 && projected.descriptors.length == 3);
    assert(projected.region.tree.nodes.length == projected.region.sourceNodes.length);
    const source = parsed.tree.nodes;
    foreach (i, ref n; projected.region.tree.nodes) {
        auto held = projected.region.sourceNodes[i];
        assert(n.kind == source[held].kind && n.name == source[held].name && n.text == source[held].text &&
            n.attributes == source[held].attributes);
        if (!i) assert(n.parentIndex == size_t.max);
        else assert(held > projected.region.sourceNodes[i-1] &&
            projected.region.sourceNodes[n.parentIndex] == source[held].parentIndex);
    }
    auto rendered = renderMarkdownFrom(projected.region.tree,0);
    assert(rendered.canFind("Municipal hall") && rendered.canFind("17:30") && rendered.canFind("community feedback"));
    foreach (d; projected.descriptors) assert(d.ownerRoot == projected.region.sourceRoot);
    assert(projected.descriptors[1].role == OwnedRegionRole.supportingFigure);
    assert(projected.descriptors[2].role == OwnedRegionRole.supportingTable);
    assert(!selectOwnedEditorialFromFacts(parsed.tree, facts, [size_t.max]).selected);
    auto malformed = facts;
    malformed.nodes = facts.nodes.dup;
    malformed.nodes[0].subtreeEnd = uint.max;
    assert(!selectOwnedEditorialFromFacts(parsed.tree, malformed).selected);

    // A foreign or reader-owned figure/table is not authorized by nearby
    // editorial text. A mutation there cannot change the chosen article.
    foreach (wrapper; [`<aside>`, `<section class="comments">`, `<div itemscope itemtype="https://schema.org/Product">`]) {
        auto foreign = parseHtml(cast(const(ubyte)[])("<article>" ~ body ~ wrapper ~ figure ~ table ~ "</article>"));
        assert(foreign.isParsed);
        auto f = analyzeSemanticHtml(foreign.tree);
        assert(!selectOwnedEditorialFromFacts(foreign.tree, f).selected);
    }
}


unittest {
    import effects.html_tree : parseHtml;
    import effects.html_semantic_features : analyzeSemanticHtml;
    import effects.html_markdown : renderMarkdownFrom;
    import std.algorithm.searching : canFind;
    enum p = "Residents discussed the municipal project during a public council meeting last week. The independent report contains contextual details about the schedule, costs and consultation period. Local officials published the timetable after receiving community feedback. ";
    enum body = `<div class="article-content"><p>` ~ p ~ p ~ p ~ `</p><p>` ~ p ~ p ~ `</p></div>`;
    auto imageOnly = parseHtml(cast(const(ubyte)[])("<article>" ~ body ~
        `<figure><img src="https://example.invalid/photo.png" alt=""></figure></article>`));
    auto imageFacts = analyzeSemanticHtml(imageOnly.tree);
    auto imageResult = selectOwnedEditorialFromFacts(imageOnly.tree,imageFacts);
    assert(imageResult.selected && renderMarkdownFrom(imageResult.region.tree,0).canFind("https://example.invalid/photo.png"));
    // Missing/meaningful alt without caption do not establish retained
    // image attribution; linked/independent images also abstain.
    foreach (fig; [`<figure><img src="https://example.invalid/photo.png"></figure>`,
        `<figure><img src="https://example.invalid/photo.png" alt="unlabelled details"></figure>`,
        `<figure><a href="https://example.invalid/"><img src="https://example.invalid/photo.png" alt=""></a></figure>`]) {
        auto unknown = parseHtml(cast(const(ubyte)[])("<article>" ~ body ~ fig ~ "</article>"));
        auto f = analyzeSemanticHtml(unknown.tree);
        assert(!selectOwnedEditorialFromFacts(unknown.tree,f).selected);
    }
    // Hidden inline spans and cells prevent a table from qualifying. This
    // deliberately avoids claiming a partially interpreted grid as exact.
    foreach (tab; [`<table><tr><th>Route</th><th>Hour</th></tr><tr><td>A<span hidden>FOREIGN HIDDEN</span></td><td>17:30</td></tr></table>`,
        `<table><tr><th>Route</th><th>Hour</th></tr><tr><td hidden>A</td><td>17:30</td></tr></table>`]) {
        auto hidden = parseHtml(cast(const(ubyte)[])("<article>" ~ body ~ tab ~ "</article>"));
        auto f = analyzeSemanticHtml(hidden.tree);
        assert(!selectOwnedEditorialFromFacts(hidden.tree,f).selected);
    }
}


unittest {
    import effects.html_tree : parseHtml;
    enum html = `<article><div id="body"><p>Independent substantive article text about the local council.</p>
        <aside>Foreign chrome</aside><div hidden>Hidden control</div><article>Nested owner</article>
        <div itemscope itemtype="https://schema.org/Product">Foreign scope</div>
        <section class="comments">Reader text</section>
        <nav>Navigation</nav></div><div>Outside selected root</div></article>`;
    auto parsed = parseHtml(cast(const(ubyte)[])html);
    assert(parsed.isParsed);
    const facts = analyzeSemanticHtml(parsed.tree);
    size_t owner = none, root = none, paragraph = none, text = none;
    size_t[] blocked;
    foreach (i, ref const node; parsed.tree.nodes) {
        if (owner == none && node.name == "article") owner = i;
        if (attribute(node,"id") == "body") root = i;
        if (node.name == "p") paragraph = i;
        if (node.kind == HtmlNodeKind.text && node.parentIndex == paragraph) text = i;
        if (node.name == "aside" || node.name == "nav" || node.name == "section" ||
                (node.name == "article" && i != owner) || scopePresent(node) ||
                facts.nodes[i].has(SemanticNodeFlag.hidden) && node.parentIndex == root)
            blocked ~= i;
    }
    assert(owner != none && root != none && paragraph != none && text != none);
    const selection = [root, paragraph, text];
    assert(isOwnedEditorialSelectionFromFacts(parsed.tree, facts, owner, selection));
    assert(!isOwnedEditorialSelectionFromFacts(parsed.tree, facts, owner, [root, text]));
    assert(!isOwnedEditorialSelectionFromFacts(parsed.tree, facts, owner, [root, paragraph]));
    assert(!isOwnedEditorialSelectionFromFacts(parsed.tree, facts, root, selection));
    assert(!isOwnedEditorialSelectionFromFacts(parsed.tree, facts, owner, [root, paragraph, paragraph, text]));
    assert(blocked.length >= 6);
    foreach (i; blocked)
        assert(!isOwnedEditorialSelectionFromFacts(parsed.tree, facts, owner, selection ~ i));
    auto foreign = parseHtml(cast(const(ubyte)[])`<div itemscope itemtype="https://schema.org/Product"><article><p>Foreign scope.</p></article></div>`);
    const f = analyzeSemanticHtml(foreign.tree);
    foreach (i, ref const n; foreign.tree.nodes) if (n.name == "article") {
        size_t[] nodes;
        foreach (p; i .. f.nodes[i].subtreeEnd) nodes ~= p;
        assert(!isOwnedEditorialSelectionFromFacts(foreign.tree, f, i, nodes));
    }
}

unittest {
    import effects.html_tree : parseHtml;
    import effects.html_markdown : renderMarkdownFrom;
    import effects.html_ownership_projection : projectRegionEvidence, ProjectionStatus;
    import std.algorithm.searching : canFind;
    import std.json : parseJSON;
    enum p = "Water levels and connected infrastructure are measured every week by the regional council. These observations cover the annual survey and record significant differences between regions. ";
    enum prefix = "<article><section><p>" ~ p ~ p ~ "</p><p>" ~ p ~ "</p>";
    enum suffix = "</section></article>";
    enum header = "<th id='header-year'><span>Reference year</span></th>";
    enum table = "<table><thead><tr>" ~ header ~ "<th id='site'>Location</th></tr></thead><tbody><tr><td headers='header-year'>2042</td><td headers='site'>North</td></tr></tbody></table>";
    SemanticRegion baseline(const ref HtmlTree tree) {
        size_t root = none;
        foreach (i, ref const n; tree.nodes) if (n.name == "section") { root = i; break; }
        assert(root != none);
        auto mapped = selectedContentTreeWithSourceNodes(tree,root);
        // Issue #681 fixed `selectedContentTree` so `<th>`/`<td>` cells with
        // `id='header-...'` are no longer pruned; omit those synthetic fixture
        // cells here so `repairSelectedTableHeadersFromFacts` continues to be
        // exercised on an incomplete retained table.
        const n = mapped.tree.nodes.length;
        auto remap = new size_t[n];
        remap[] = none;
        HtmlTree filtered;
        filtered.observedBytes = mapped.tree.observedBytes;
        size_t[] filteredSources;
        for (size_t i = 0; i < n;) {
            ref const node = mapped.tree.nodes[i];
            const cellId = node.kind == HtmlNodeKind.element ? attribute(node, "id") : null;
            if ((node.name == "th" || node.name == "td") &&
                    (cellId == "header-year" || cellId == "header-pruned")) {
                size_t next = i + 1;
                while (next < n) {
                    size_t p = mapped.tree.nodes[next].parentIndex;
                    bool descendant;
                    while (p != none) {
                        if (p == i) { descendant = true; break; }
                        p = mapped.tree.nodes[p].parentIndex;
                    }
                    if (!descendant) break;
                    ++next;
                }
                i = next;
                continue;
            }
            remap[i] = filtered.nodes.length;
            size_t parent = i == 0 ? none : remap[node.parentIndex];
            filtered.nodes ~= HtmlNode(node.kind, parent, node.name, node.text, node.attributes.dup);
            filteredSources ~= mapped.sourceNodes[i];
            ++i;
        }
        SemanticRegion region;
        region.kind = SemanticRegionKind.other;
        region.compatibilityFallback = true;
        region.sourceRoot = root;
        region.tree = filtered;
        region.sourceNodes = filteredSources;
        return region;
    }
    auto parsed = parseHtml(cast(const(ubyte)[])(prefix ~ table ~ suffix));
    assert(parsed.isParsed);
    const facts = analyzeSemanticHtml(parsed.tree);
    auto region = baseline(parsed.tree);
    const originalMap = region.sourceNodes.dup;
    const originalTree = region.tree.nodes.dup;
    assert(!renderMarkdownFrom(region.tree,0).canFind("Reference year"));
    auto prior = projectRegionEvidence(parsed.tree,region);
    assert(prior.status == ProjectionStatus.projected);
    assert(parseJSON(prior.json)["tables"][0]["status"].str == "incomplete");
    assert(repairSelectedTableHeadersFromFacts(parsed.tree, facts, region));
    assert(region.kind == SemanticRegionKind.other && region.compatibilityFallback);
    assert(renderMarkdownFrom(region.tree,0).canFind("Reference year"));
    foreach (j, src; originalMap) {
        bool found;
        foreach (i, retained; region.sourceNodes) if (src == retained) {
            const ref a = originalTree[j]; const ref b = region.tree.nodes[i];
            assert(a.name == b.name && a.kind == b.kind && a.text == b.text && a.attributes == b.attributes);
            if (j) assert(originalMap[a.parentIndex] == region.sourceNodes[b.parentIndex]);
            found = true; break;
        }
        assert(found);
    }
    auto repaired = projectRegionEvidence(parsed.tree,region);
    assert(repaired.status == ProjectionStatus.projected);
    auto grid = parseJSON(repaired.json)["tables"][0];
    assert(grid["status"].str == "complete" && grid["rows"].integer == 2 && grid["columns"].integer == 2);
    assert(grid["anchors"][0]["text"].str == "Reference year");
    assert(grid["anchors"][0]["header"].boolean && grid["anchors"][0]["column"].integer == 0);
    assert(!repairSelectedTableHeadersFromFacts(parsed.tree,facts,region));
    // No role/ID inference from duplicate or foreign IDs, absent references,
    // interactive descendants, hidden/reader content, or independently
    // excluded subtree. Abstention preserves exact baseline map/payload.
    enum deniedHeaders = [
        "<th id='header-year'><button>Reference year</button></th>",
        "<th id='header-year' role='button'>Reference year</th>",
        "<th id='header-year' tabindex='0'>Reference year</th>",
        "<th id='header-year'><span hidden>Private label</span>Reference year</th>",
        "<th id='header-year'><span class='comments'>Reader text</span>Reference year</th>",
        "<th id='header-year'><span itemscope itemtype='https://schema.org/Product'>Foreign label</span></th>"
    ];
    import std.array : replace;
    foreach (invalid; deniedHeaders) {
        auto bad = parseHtml(cast(const(ubyte)[])(prefix ~ table.replace(header,invalid) ~ suffix));
        assert(bad.isParsed);
        auto f = analyzeSemanticHtml(bad.tree);
        auto r = baseline(bad.tree);
        const map = r.sourceNodes.dup;
        assert(!repairSelectedTableHeadersFromFacts(bad.tree,f,r));
        assert(r.sourceNodes == map);
    }
    foreach (badText; [
        prefix ~ table ~ "<div id='header-year'>Foreign duplicate</div>" ~ suffix,
        prefix ~ table.replace("headers='header-year'", "headers='HEADER-year'") ~ suffix,
        prefix ~ table.replace("headers='header-year'", "headers='unrelated'") ~ suffix,
        prefix.replace("article","main") ~ table ~ suffix.replace("article","main"),
        prefix ~ table.replace("<table>","<table role='presentation'>") ~ suffix,
        prefix ~ table.replace("headers='header-year'","headers='unrelated'") ~
            "<table><tr><td headers='header-year'>Outside table</td></tr></table>" ~ suffix
    ]) {
        auto bad = parseHtml(cast(const(ubyte)[])badText);
        assert(bad.isParsed);
        auto f = analyzeSemanticHtml(bad.tree);
        auto r = baseline(bad.tree);
        assert(!repairSelectedTableHeadersFromFacts(bad.tree,f,r));
    }
    auto scopedPage = prefix ~ table.replace("headers='header-year'","headers='missing'")
        .replace("id='header-year'","id='header-year' scope='col'") ~ suffix;
    auto scoped = parseHtml(cast(const(ubyte)[])scopedPage);
    const scopedFacts = analyzeSemanticHtml(scoped.tree);
    auto scopedRegion = baseline(scoped.tree);
    assert(repairSelectedTableHeadersFromFacts(scoped.tree,scopedFacts,scopedRegion));
    assert(parseJSON(projectRegionEvidence(scoped.tree,scopedRegion).json)["tables"][0]["status"].str == "complete");
    foreach (invalidScope; ["scope='colgroup'", "scope='row'", "scope='col colgroup'",
            "scope='col' colspan='2'", "scope='col' rowspan='0'", "scope='col' colspan='bad'"]) {
        auto bad = parseHtml(cast(const(ubyte)[])scopedPage.replace("scope='col'",invalidScope));
        auto r = baseline(bad.tree);
        const f = analyzeSemanticHtml(bad.tree);
        assert(!repairSelectedTableHeadersFromFacts(bad.tree,f,r));
    }
    // Physical column witness must correspond to a retained data cell, not
    // merely any data cell elsewhere in a partially pruned grid. Hidden or
    // malformed whole-source geometry cannot confer an implicit scope.
    foreach (invalidData; [
        "<td id='header-pruned' headers='missing'>2042</td>",
        "<td hidden headers='missing'>2042</td>",
        "<td colspan='bad' headers='missing'>2042</td>"
    ]) {
        auto bad = parseHtml(cast(const(ubyte)[])scopedPage.replace("<td headers='missing'>2042</td>",invalidData));
        auto r = baseline(bad.tree);
        const f = analyzeSemanticHtml(bad.tree);
        assert(!repairSelectedTableHeadersFromFacts(bad.tree,f,r));
    }
    // A legitimate spanning retained cell does witness its occupied source
    // columns; retained geometry includes exact declared spans.
    auto spanning = parseHtml(cast(const(ubyte)[])scopedPage.replace(
        "<td headers='missing'>2042</td><td headers='site'>North</td>",
        "<td colspan='2'>2042 and North</td>"));
    const spanFacts = analyzeSemanticHtml(spanning.tree);
    auto spanRegion = baseline(spanning.tree);
    assert(repairSelectedTableHeadersFromFacts(spanning.tree,spanFacts,spanRegion));
    // A native tbody row header explicitly labels the retained source
    // row and therefore witnesses the physical column it occupies.
    auto rowScopePage=scopedPage.replace("<td headers='missing'>2042</td>","<th scope='row'>2042</th>");
    auto rowScope=parseHtml(cast(const(ubyte)[])rowScopePage);
    const rowFacts=analyzeSemanticHtml(rowScope.tree);
    auto rowRegion=baseline(rowScope.tree);
    assert(repairSelectedTableHeadersFromFacts(rowScope.tree,rowFacts,rowRegion));
    foreach (invalidRow; ["<th>2042</th>","<th scope='col'>2042</th>",
            "<th scope='rowgroup'>2042</th>","<th id='header-pruned' scope='row'>2042</th>"]) {
        auto bad=parseHtml(cast(const(ubyte)[])rowScopePage.replace("<th scope='row'>2042</th>",invalidRow));
        const badFacts=analyzeSemanticHtml(bad.tree);
        auto b=baseline(bad.tree);
        assert(!repairSelectedTableHeadersFromFacts(bad.tree,badFacts,b));
    }
    auto outsideBody=parseHtml(cast(const(ubyte)[])rowScopePage.replace("<tbody>","<tfoot>").replace("</tbody>","</tfoot>"));
    const outsideFacts=analyzeSemanticHtml(outsideBody.tree);
    auto outsideRegion=baseline(outsideBody.tree);
    assert(!repairSelectedTableHeadersFromFacts(outsideBody.tree,outsideFacts,outsideRegion));
    auto wrongGroup = parseHtml(cast(const(ubyte)[])scopedPage.replace("<thead>","<tbody>").replace("</thead>","</tbody>"));
    auto wrongRegion = baseline(wrongGroup.tree);
    const wrongFacts = analyzeSemanticHtml(wrongGroup.tree);
    assert(!repairSelectedTableHeadersFromFacts(wrongGroup.tree,wrongFacts,wrongRegion));
    auto excluded = baseline(parsed.tree);
    size_t headerRoot = none;
    foreach (i, ref const n; parsed.tree.nodes)
        if (attribute(n,"id") == "header-year") { headerRoot = i; break; }
    assert(headerRoot != none);
    assert(!repairSelectedTableHeadersFromFacts(parsed.tree,facts,excluded,[headerRoot]));
    auto inconsistent = excluded;
    inconsistent.tree.nodes = inconsistent.tree.nodes.dup;
    inconsistent.tree.nodes[0].name = "div";
    assert(!repairSelectedTableHeadersFromFacts(parsed.tree,facts,inconsistent));
}

unittest {
    import effects.html_tree : parseHtml;
    import effects.html_markdown : renderMarkdownFrom;
    import effects.html_ownership_projection : projectRegionEvidence, ProjectionStatus;
    import std.algorithm.searching : canFind;
    import std.json : parseJSON;
    import std.array : replace;
    enum observation = "The engineers examined recorded water levels for several weeks after the regional safety consultation. ";
    enum branch1 = "<ul><li id='chosen'>" ~ observation ~ observation ~ "</li></ul>";
    enum branch2 = "<p>" ~ observation ~ "Independent body not selected by the baseline.</p>";
    enum data = "<table><thead><tr><th>Depth</th><th>Count</th></tr></thead><tbody><tr><td>14</td><td>18</td></tr></tbody></table>";
    enum mainPage = "<main><h1>Measured annual report</h1>" ~ branch1 ~ branch2 ~ data ~ "</main>";
    SemanticRegion baseline(const ref HtmlTree tree) {
        size_t root=none;
        foreach (i,ref const n;tree.nodes)
            if (attribute(n,"id")=="chosen") { root=i; break; }
        assert(root!=none);
        auto held=selectedContentTreeWithSourceNodes(tree,root);
        SemanticRegion r;
        r.kind=SemanticRegionKind.other; r.compatibilityFallback=true;
        r.sourceRoot=root; r.tree=held.tree; r.sourceNodes=held.sourceNodes;
        return r;
    }
    auto parsed=parseHtml(cast(const(ubyte)[])mainPage);
    const facts=analyzeSemanticHtml(parsed.tree);
    auto r=baseline(parsed.tree);
    const original=r.sourceNodes.dup;
    assert(expandSelectedDocumentSupportFromFacts(parsed.tree,facts,r));
    assert(r.kind==SemanticRegionKind.other && r.compatibilityFallback && r.explicitEditorialOwner==none);
    assert(parsed.tree.nodes[r.sourceRoot].name=="main");
    foreach (src;original) assert(r.sourceNodes.canFind(src));
    auto markdown=renderMarkdownFrom(r.tree,0);
    assert(markdown.canFind("recorded water levels") && markdown.canFind("Count") &&
        !markdown.canFind("Independent body not selected"));
    auto evidence=projectRegionEvidence(parsed.tree,r);
    assert(evidence.status==ProjectionStatus.projected);
    auto grid=parseJSON(evidence.json)["tables"][0];
    assert(grid["status"].str=="complete" && grid["columns"].integer==2 && grid["rows"].integer==2);
    auto classPage=mainPage.replace("<main>","<div class='main_col'>").replace("</main>","</div>");
    auto p=parseHtml(cast(const(ubyte)[])classPage);
    const f=analyzeSemanticHtml(p.tree);
    auto c=baseline(p.tree);
    assert(!expandSelectedDocumentSupportFromFacts(p.tree,f,c));
    assert(expandSelectedDocumentSupportFromFacts(p.tree,f,c,null,true));
    assert(c.kind==SemanticRegionKind.other && c.compatibilityFallback && c.explicitEditorialOwner==none);
    assert(renderMarkdownFrom(c.tree,0).canFind("Count"));
    foreach (badPage; [
        mainPage.replace(data,"<section role='tabpanel'>"~data~"</section>"),
        mainPage.replace(data,"<div class='tab-content'>"~data~"</div>"),
        mainPage.replace(data,"<div class='visually-hidden'>"~data~"</div>"),
        mainPage.replace(data,"<div hidden>"~data~"</div>"),
        mainPage.replace(data,"<aside>"~data~"</aside>"),
        mainPage.replace(data,"<div itemscope itemtype='https://schema.org/Product'>"~data~"</div>"),
        mainPage.replace(data,"<article>"~data~"</article>"),
        mainPage.replace(data,"<details>"~data~"</details>"),
        mainPage.replace(data,"<dialog open>"~data~"</dialog>"),
        mainPage.replace(data,"<div popover>"~data~"</div>"),
        mainPage.replace(data,"<div class='side-col'>"~data~"</div>"),
        mainPage.replace(data,"<div class='right_column'>"~data~"</div>"),
        mainPage.replace(data,"<div class='related-content'>"~data~"</div>"),
        mainPage.replace(data,"<div aria-label='Related content'>"~data~"</div>"),
        mainPage.replace(data,"<div role='search'>"~data~"</div>"),
        mainPage.replace("<td>14</td>","<td><span role='checkbox'>14</span></td>"),

        mainPage.replace("<table>","<table role='presentation'>"),
        mainPage.replace("<th>Depth</th>","<td>Depth</td>").replace("<th>Count</th>","<td>Count</td>"),
        mainPage~"<main>Conflicting source owner</main>",
        classPage.replace(data,"<section>"~data~"</section>"), // no class-role nested grid
        classPage.replace("<h1>Measured annual report</h1>",""),
        classPage.replace(branch2,""),
        classPage~"<div class='main_col'>Competing layout</div>"
    ]) {
        auto bad=parseHtml(cast(const(ubyte)[])badPage);
        const badFacts=analyzeSemanticHtml(bad.tree);
        auto b=baseline(bad.tree); const map=b.sourceNodes.dup;
        assert(!expandSelectedDocumentSupportFromFacts(bad.tree,badFacts,b,null,true));
        assert(b.sourceNodes==map);
    }
    auto e=baseline(parsed.tree);
    size_t table=none;
    foreach(i,ref const n;parsed.tree.nodes) if(n.name=="table"){table=i;break;}
    assert(table!=none);
    assert(!expandSelectedDocumentSupportFromFacts(parsed.tree,facts,e,[table]));
}

unittest {
    import effects.html_tree : parseHtml;
    import effects.html_ownership_projection : projectRegionEvidence, ProjectionStatus;
    import effects.html_markdown : renderMarkdownFrom;
    import std.array : replace;
    import std.algorithm.searching : canFind;
    import std.json : parseJSON;
    enum longText="Regional inspectors recorded a series of water measurements and reviewed the results at the public meeting. ";
    enum prose="<h1>Measurements report</h1><ul><li id='chosen'>"~longText~longText~"</li></ul><p>"~longText~"</p>";
    enum table="<table><tbody><tr><th scope='col'>&nbsp;</th><th scope='col'>Depth</th><th scope='col'>Count</th></tr>"~
        "<tr><th scope='row'>North</th><td>14</td><td>18</td><td></td></tr>"~
        "<tr><th scope='row'>South</th><td>17</td><td>21</td></tr></tbody></table>";
    enum page="<main>"~prose~table~"</main>";
    SemanticRegion baseline(const ref HtmlTree tree) {
        size_t root=none;
        foreach(i,ref const n;tree.nodes) if(attribute(n,"id")=="chosen"){root=i;break;}
        assert(root!=none);
        auto mapped=selectedContentTreeWithSourceNodes(tree,root);
        SemanticRegion r;
        r.kind=SemanticRegionKind.other;r.compatibilityFallback=true;
        r.sourceRoot=root;r.tree=mapped.tree;r.sourceNodes=mapped.sourceNodes;
        return r;
    }
    auto parsed=parseHtml(cast(const(ubyte)[])page);
    const facts=analyzeSemanticHtml(parsed.tree);
    auto region=baseline(parsed.tree);
    const originalMap=region.sourceNodes.dup;
    assert(!expandSelectedDocumentSupportFromFacts(parsed.tree,facts,region));
    assert(expandSelectedDocumentSupportFromFacts(parsed.tree,facts,region,null,false,true));
    assert(region.kind==SemanticRegionKind.other && region.compatibilityFallback && region.explicitEditorialOwner==none);
    foreach(src;originalMap) assert(region.sourceNodes.canFind(src));
    auto evidence=projectRegionEvidence(parsed.tree,region);
    assert(evidence.status==ProjectionStatus.projected);
    auto grid=parseJSON(evidence.json)["tables"][0];
    assert(grid["status"].str=="complete" && grid["columns"].integer==4 &&
        grid["rows"].integer==3 && grid["anchors"].array.length==10);
    assert(renderMarkdownFrom(region.tree,0).canFind("Depth"));
    foreach(bad; [
        page.replace("<main>","<div class='main_col'>").replace("</main>","</div>"),
        page.replace(table,"<section role='tabpanel'>"~table~"</section>"),
        page.replace(table,"<dialog open>"~table~"</dialog>"),
        page.replace(table,"<div class='related-content'>"~table~"</div>"),
        page.replace("<td></td>","<td>Unlabelled substantive data</td>"),
        page.replace("<th scope='col'>Depth</th>","<th>Depth</th>")
    ]) {
        auto p=parseHtml(cast(const(ubyte)[])bad);
        const f=analyzeSemanticHtml(p.tree);
        auto r=baseline(p.tree);
        const map=r.sourceNodes.dup;
        assert(!expandSelectedDocumentSupportFromFacts(p.tree,f,r,null,true,true));
        assert(r.sourceNodes==map);
    }
}
