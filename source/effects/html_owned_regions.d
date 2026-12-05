/// Experimental source-owner-first editorial region projection. This is an
/// additive conservative expansion of a prior editorial selection, not a
/// substitute for proving an owner. Every retained node has exact source
/// provenance; independent scopes are never joined by a text score.
module effects.html_owned_regions;

import effects.html_tree : HtmlTree, HtmlNode, HtmlNodeKind, HtmlAttribute, maxNodes, maxDepth;
import effects.html_tree_walk : attribute, white;
import effects.html_semantic_features : SemanticAnalysis, SemanticNodeFlag;
import effects.html_semantic_blocks : SemanticRegion, SemanticRegionKind;
import effects.html_main_content : extractMainContent, MainContentStatus, ExtractionMode,
    selectedContentTreeWithSourceNodes;

enum ownedEditorialVersion = "scrubbed.owned-editorial.v1";
enum size_t maxOwnedEditorialFragments = 64;
private enum none = size_t.max;

enum OwnedRegionRole : ubyte { editorialText, supportingFigure, supportingTable, editorialBody, supportingHeading, supportingList, supportingQuote, supportingDefinition, supportingCode }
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

enum OwnedEditorialPolicy : ubyte { supporting, adjacentProse, explicitBodies, figureAlt, anchoredSection, emptyFigure, siblingSections, mainLandmark, visibleTable }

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
        if (end <= i || end > n) return false;
        if (node.parentIndex != none && (node.parentIndex >= i ||
                end > facts.nodes[node.parentIndex].subtreeEnd)) return false;
        // Next source node must be a child/descendant while the current
        // subtree is open, and an outside sibling/ancestor when it closes.
        if (i+1 < n && end > i+1 && tree.nodes[i+1].parentIndex != i) return false;
        stack[active++] = i;
    }
    return true;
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
        scope const(size_t)[] origins, bool preserveJoinControls, OwnedEditorialPolicy policy) pure {
    OwnedEditorialProjection result;
    size_t origin(size_t i) pure { return origins.length ? origins[i] : i; }
    auto winner = extractMainContent(working, false, ExtractionMode.standard, preserveJoinControls);
    if (winner.status != MainContentStatus.selected || winner.node >= working.nodes.length) { result.reason="legacy-no-dom"; return result; }
    size_t baselineRoot = origin(winner.node);
    size_t owner = none, landmark = none;
    // Establish the owner by source role, not by matching a class substring
    // or expanding until a score gets larger. Distinct nested articles and
    // foreign typed ancestors above a native article are ambiguous.
    for (size_t p = baselineRoot; p != none; p = source.nodes[p].parentIndex) {
        if (articleOwner(source.nodes[p])) {
            if (owner != none) { result.reason="nested-owner"; return result; }
            owner = p;
            if (blockedPathNode(source, facts, p, p)) { result.reason="blocked-owner"; return result; }
        } else if (blockedPathNode(source, facts, p, p) || scopePresent(source.nodes[p])) { result.reason="blocked-owner-ancestry"; return result; }
        else if (source.nodes[p].name == "main" || attribute(source.nodes[p],"role") == "main")
            landmark = landmark == none ? p : none;
    }
    bool mainOwner;
    if (owner == none && policy == OwnedEditorialPolicy.mainLandmark && landmark != none) {
        size_t visibleMain;
        foreach(i,ref const node; source.nodes) if (!facts.nodes[i].has(SemanticNodeFlag.hidden) &&
                (node.name=="main" || attribute(node,"role")=="main")) ++visibleMain;
        if (visibleMain==1) { owner=landmark; mainOwner=true; }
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
        bool caption, image, alt;
        size_t images;
        for (size_t j = root + 1; j < facts.nodes[root].subtreeEnd; ++j) {
            if (!safe[j]) continue;
            const ref node = source.nodes[j];
            caption |= node.name == "figcaption" && facts.nodes[j].visibleTextBytes > 0;
            image |= node.name == "img" && attribute(node, "src").length != 0;
            images += node.name == "img" && attribute(node, "src").length != 0;
            alt |= node.name == "img" && attribute(node, "alt").length > 0;
        }
        return image && (caption || (policy == OwnedEditorialPolicy.figureAlt && alt) ||
            ((policy == OwnedEditorialPolicy.emptyFigure || policy == OwnedEditorialPolicy.visibleTable) && images == 1 && !alt && facts.nodes[root].visibleTextBytes == 0));
    }
    size_t section = none;
    if (policy == OwnedEditorialPolicy.anchoredSection || policy == OwnedEditorialPolicy.siblingSections ||
            policy == OwnedEditorialPolicy.mainLandmark) {
        // A native section enclosing an already-selected substantive body
        // is an independently source-declared local context. Broader
        // article ownership alone does not identify every sibling's role.
        for (size_t p = baselineRoot; p != owner; p = source.nodes[p].parentIndex)
            if (source.nodes[p].name == "section") { section = p; break; }
        if (section == baselineRoot && policy != OwnedEditorialPolicy.siblingSections) section = none;
    }
    bool withinSection(size_t node) pure {
        return section != none && node >= section && node < facts.nodes[section].subtreeEnd;
    }
    struct ScopeStats { uint bytes, links, paragraphs; bool heading; }
    ScopeStats scopeStats(size_t root) pure {
        ScopeStats counts;
        foreach(k; root .. facts.nodes[root].subtreeEnd) if (safe[k]) {
            const ref f = facts.nodes[k];
            if (source.nodes[k].kind == HtmlNodeKind.text) {
                counts.bytes += f.visibleTextBytes;
                if (f.has(SemanticNodeFlag.inLink)) counts.links += f.visibleTextBytes;
            } else {
                counts.paragraphs += f.has(SemanticNodeFlag.paragraph);
                counts.heading |= f.has(SemanticNodeFlag.heading);
            }
        }
        return counts;
    }
    auto siblingScope = new bool[n];
    if (policy == OwnedEditorialPolicy.siblingSections && section != none) {
        const parent = source.nodes[section].parentIndex;
        const auto baseBytes = scopeStats(section).bytes;
        if (parent != none) {
            for (size_t j = parent + 1; j < facts.nodes[parent].subtreeEnd;
                    j = facts.nodes[j].subtreeEnd) {
                const ref node = source.nodes[j];
                const ref fact = facts.nodes[j];
                // Candidate siblings must be actual source section elements
                // under the same owner. A score never establishes ownership.
                // Require a distinctly more substantial independently
                // structured body, not a linked teaser or a header-only card.
                if (j == section || !safe[j] || node.name != "section") continue;
                auto stats = scopeStats(j);
                if (stats.paragraphs < 3 || stats.bytes < 120 ||
                        stats.bytes * 4 < baseBytes * 5 ||
                        stats.links * 5 > stats.bytes) continue;
                if (stats.heading) siblingScope[j .. fact.subtreeEnd] = true;
            }
        }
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
        else if ((policy == OwnedEditorialPolicy.adjacentProse || policy == OwnedEditorialPolicy.explicitBodies) && node.name == "p" &&
                node.parentIndex == source.nodes[baselineRoot].parentIndex && fact.visibleTextBytes >= 80 &&
                fact.linkTextBytes * 5 <= fact.visibleTextBytes) {
            role = OwnedRegionRole.editorialBody; include = true;
        } else if (policy == OwnedEditorialPolicy.explicitBodies && token(attribute(node,"itemprop"),"articlebody") &&
                fact.paragraphCount && fact.visibleTextBytes >= 80 && fact.linkTextBytes * 5 <= fact.visibleTextBytes) {
            role = OwnedRegionRole.editorialBody; include = true;
        }
        if (!include && (withinSection(i) || siblingScope[i]) &&
                fact.visibleTextBytes > 0) {
            // Roles are independent of authority: the local native section
            // supplies ownership context, role tags describe the projection.
            if (node.name == "p" && fact.linkTextBytes * 3 <= fact.visibleTextBytes) {
                role = OwnedRegionRole.editorialBody; include = true;
            } else if (fact.has(SemanticNodeFlag.heading) && fact.linkTextBytes == 0) {
                role = OwnedRegionRole.supportingHeading; include = true;
            } else if ((node.name == "ul" || node.name == "ol") && fact.linkTextBytes * 3 <= fact.visibleTextBytes) {
                role = OwnedRegionRole.supportingList; include = true;
            } else if (node.name == "blockquote") { role = OwnedRegionRole.supportingQuote; include = true; }
            else if (node.name == "dl") { role = OwnedRegionRole.supportingDefinition; include = true; }
            else if (node.name == "pre") { role = OwnedRegionRole.supportingCode; include = true; }
        }
        if (!include) continue;
        const end = fact.subtreeEnd;
        // Do not partially project a table or figure to hide malformed or
        // foreign evidence. A disjoint safe retained subtree is required.
        bool entire = true;
        for (size_t j = i; j < end; ++j) {
            if (keep[j] || (j >= baselineRoot && j < baselineEnd)) { entire=false; break; }
            if (safe[j]) continue;
            // Explicit hidden inline evidence cannot lend visible text to a
            // source region. A table may still keep its visible cell/row
            // anchors when only an inline hidden span (or inert script/style)
            // is excluded; never suppress hidden structural cells or rows.
            if (policy == OwnedEditorialPolicy.visibleTable && role == OwnedRegionRole.supportingTable &&
                    facts.nodes[j].has(SemanticNodeFlag.hidden) && source.nodes[j].kind == HtmlNodeKind.element &&
                    (source.nodes[j].name == "span" || source.nodes[j].name == "script" || source.nodes[j].name == "style")) {
                j = facts.nodes[j].subtreeEnd - 1;
                continue;
            }
            entire=false; break;
        }
        if (!entire) continue;
        if (result.regionRoots.length >= maxOwnedEditorialFragments) return OwnedEditorialProjection.init;
        ancestors(node.parentIndex);
        foreach (j; i .. end) if (safe[j]) keep[j] = true;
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
    result.region.kind = mainOwner ? SemanticRegionKind.other : SemanticRegionKind.article;
    result.region.sourceRoot = owner;
    result.selected = true;
    return result;
}

/// Variant selector for controlled experiments. All inputs must describe
/// the same parsed tree and excluded roots must be source-ordered disjoint.
OwnedEditorialProjection selectOwnedEditorialVariant(const ref HtmlTree tree,
        const ref SemanticAnalysis facts, scope const(size_t)[] excludedRoots,
        bool preserveJoinControls, OwnedEditorialPolicy policy) pure {
    if (!validFacts(tree, facts)) return OwnedEditorialProjection.init;
    if (!excludedRoots.length)
        return selectWorking(tree, facts, tree, null, preserveJoinControls, policy);
    auto projected = withoutRoots(tree, facts, excludedRoots);
    if (!projected.valid) return OwnedEditorialProjection.init;
    return selectWorking(tree, facts, projected.tree, projected.origins, preserveJoinControls, policy);
}

OwnedEditorialProjection selectOwnedEditorial(const ref HtmlTree tree,
        const ref SemanticAnalysis facts, scope const(size_t)[] excludedRoots = null,
        bool preserveJoinControls = false) pure {
    return selectOwnedEditorialVariant(tree, facts, excludedRoots, preserveJoinControls, OwnedEditorialPolicy.supporting);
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
    auto projected = selectOwnedEditorial(parsed.tree, facts);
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
    assert(!selectOwnedEditorial(parsed.tree, facts, [size_t.max]).selected);
    auto malformed = facts;
    malformed.nodes = facts.nodes.dup;
    malformed.nodes[0].subtreeEnd = uint.max;
    assert(!selectOwnedEditorial(parsed.tree, malformed).selected);

    // A foreign or reader-owned figure/table is not authorized by nearby
    // editorial text. A mutation there cannot change the chosen article.
    foreach (wrapper; [`<aside>`, `<section class="comments">`, `<div itemscope itemtype="https://schema.org/Product">`]) {
        auto foreign = parseHtml(cast(const(ubyte)[])("<article>" ~ body ~ wrapper ~ figure ~ table ~ "</article>"));
        assert(foreign.isParsed);
        auto f = analyzeSemanticHtml(foreign.tree);
        assert(!selectOwnedEditorial(foreign.tree, f).selected);
    }
}

unittest {
    import effects.html_tree : parseHtml;
    import effects.html_semantic_features : analyzeSemanticHtml;
    import effects.html_main_content_markdown : extractMainContentMarkdown;
    import effects.html_markdown : renderMarkdownFrom;
    import std.algorithm.searching : canFind;
    enum p = "Residents discussed the municipal project during a public council meeting last week. The independent report contains contextual details about the schedule, costs and consultation period. Local officials published the timetable after receiving community feedback. ";
    enum body = `<div class="article-content"><p>` ~ p ~ p ~ p ~ p ~ `</p><p>` ~ p ~ p ~ `</p></div>`;
    string first = `<article><section><div><p>PRECEDING local marker.</p></div>` ~ body ~
        `<div><h2>What changed</h2><p>FOLLOWING local marker.</p></div></section>`;
    enum separate = `<section><h2>Separate additional publication</h2><p>Other independent section.</p></section></article>`;
    auto parsed = parseHtml(cast(const(ubyte)[])(first ~ separate));
    auto facts = analyzeSemanticHtml(parsed.tree);
    auto prior = extractMainContentMarkdown(parsed.tree).markdown;
    assert(!prior.canFind("PRECEDING") && !prior.canFind("FOLLOWING"));
    auto selected = selectOwnedEditorialVariant(parsed.tree, facts, null, false, OwnedEditorialPolicy.anchoredSection);
    assert(selected.selected);
    auto render = renderMarkdownFrom(selected.region.tree,0);
    assert(render.canFind("PRECEDING") && render.canFind("FOLLOWING") && render.canFind("What changed"));
    assert(!render.canFind("Separate additional"));
    foreach(d;selected.descriptors) assert(d.ownerRoot == selected.region.sourceRoot);

    // A figure with no caption and explicitly empty alt retains an image
    // reference without adding invented text when this experimental variant
    // is selected. It is a separate measured policy, not a default change.
    auto imageOnly = parseHtml(cast(const(ubyte)[])("<article>" ~ body ~
        `<figure><img src="https://example.invalid/photo.png" alt=""></figure></article>`));
    auto imageFacts = analyzeSemanticHtml(imageOnly.tree);
    assert(!selectOwnedEditorial(imageOnly.tree,imageFacts).selected);
    auto imageResult = selectOwnedEditorialVariant(imageOnly.tree,imageFacts,null,false,OwnedEditorialPolicy.emptyFigure);
    assert(imageResult.selected && renderMarkdownFrom(imageResult.region.tree,0).canFind("https://example.invalid/photo.png"));
}

unittest {
    import effects.html_tree : parseHtml;
    import effects.html_semantic_features : analyzeSemanticHtml;
    import effects.html_markdown : renderMarkdownFrom;
    import std.algorithm.searching : canFind;
    enum p = "Residents discussed the municipal project during a public council meeting last week. The independent report contains contextual details about the schedule, costs and consultation period. Local officials published the timetable after receiving community feedback. ";
    enum body = `<div class="article-content"><p>` ~ p ~ p ~ p ~ `</p><p>` ~ p ~ p ~ `</p></div>`;
    enum table = `<table><tr><th>Route</th><th>Hour</th></tr><tr><td>A<span hidden>FOREIGN HIDDEN</span></td><td>17:30</td></tr></table>`;
    auto parsed = parseHtml(cast(const(ubyte)[])("<article>" ~ body ~ table ~ "</article>"));
    auto facts = analyzeSemanticHtml(parsed.tree);
    assert(!selectOwnedEditorial(parsed.tree,facts).selected);
    auto restored = selectOwnedEditorialVariant(parsed.tree, facts, null, false, OwnedEditorialPolicy.visibleTable);
    assert(restored.selected);
    auto rendered = renderMarkdownFrom(restored.region.tree,0);
    assert(rendered.canFind("17:30") && rendered.canFind("| A | 17:30 |") && !rendered.canFind("FOREIGN HIDDEN"));
    auto hiddenCell = parseHtml(cast(const(ubyte)[])("<article>" ~ body ~
        `<table><tr><th>Route</th><th>Hour</th></tr><tr><td hidden>A</td><td>17:30</td></tr></table></article>`));
    auto hFacts=analyzeSemanticHtml(hiddenCell.tree);
    assert(!selectOwnedEditorialVariant(hiddenCell.tree,hFacts,null,false,OwnedEditorialPolicy.visibleTable).selected);
}
