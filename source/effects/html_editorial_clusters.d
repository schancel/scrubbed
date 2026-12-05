/// Experimental recovery of independently source-owned, fragmented editorial
/// prose. Never called by the ordinary main-content selector. The legacy
/// winner is a locality witness, not authority to join unrelated source roots.
module effects.html_editorial_clusters;

import effects.html_tree : HtmlTree, HtmlNode, HtmlNodeKind, HtmlAttribute, maxNodes;
import effects.html_tree_walk : attribute;
import effects.html_semantic_features : SemanticAnalysis, SemanticNodeFlag, analyzeSemanticHtml;
import effects.html_semantic_blocks : SemanticRegion, SemanticRegionKind;
import effects.html_main_content : selectedContentTreeWithSourceNodes, explicitEditorialRecoveryVisibilityBoundary;
import effects.html_owned_regions : isOwnedEditorialSelectionFromFacts;

private enum none = size_t.max;

private bool blocked(const ref HtmlTree source, const ref SemanticAnalysis facts,
        size_t i, size_t owner) pure {
    const ref n = source.nodes[i];
    const ref f = facts.nodes[i];
    if (f.has(SemanticNodeFlag.hidden) || f.has(SemanticNodeFlag.nav) ||
            f.has(SemanticNodeFlag.chrome) || f.has(SemanticNodeFlag.discussion) ||
            f.has(SemanticNodeFlag.reply) || explicitEditorialRecoveryVisibilityBoundary(n)) return true;
    if (i != owner) {
        if (f.has(SemanticNodeFlag.article)) return true;
        foreach (ref const a; n.attributes) if (a.name == "itemscope") return true;
    }
    foreach (tag; ["aside", "header", "footer", "nav", "form", "textarea", "button",
            "select", "input", "iframe"])
        if (n.name == tag) return true;
    foreach (name; ["class", "id"]) {
        auto value = attribute(n, name);
        import std.array : split;
        foreach (token; value.split)
            foreach (marker; ["commentlist", "messageList", "wp-block-comments", "forum",
                    "forum-post", "comment-list", "reader-comments"])
                if (token == marker) return true;
    }
    return false;
}

private size_t unicodeUnits(string text) pure nothrow @nogc {
    import std.uni : isSpace, isControl, isFormat;
    import std.utf : decode, UseReplacementDchar;
    size_t units;
    for (size_t at; at < text.length;) {
        const c = decode!(UseReplacementDchar.yes)(text, at);
        if (!isSpace(c) && !isControl(c) && !isFormat(c)) ++units;
    }
    return units;
}

/// The actual winning subtree must be inside the exact explicit article
/// owner. A narrow div/section may be chosen only when three or more of its
/// independent *direct* container children carry credible prose. This models
/// CMS layouts in which each paragraph is wrapped in its own generic block.
/// Source order and exact parent mapping are preserved, including headings,
/// quotations, tables, image elements and ambiguous same-owner text. Explicit
/// independent owners, reader regions and non-editorial controls never lend
/// authority. All visible nodes of the prior retained subtree must survive.
/// The returned root is the proven article owner, not the selected cluster's
/// layout wrapper; connective ancestors are retained without additional text.
package SemanticRegion selectFragmentedEditorialClusterFromFacts(
        const ref HtmlTree source, const ref SemanticAnalysis facts, size_t legacyRoot,
        scope const(size_t)[] excludedRoots = null) pure {
    const n = source.nodes.length;
    if (!facts.valid || n == 0 || n > maxNodes || facts.nodes.length != n ||
            legacyRoot >= n || source.nodes[legacyRoot].kind != HtmlNodeKind.element)
        return SemanticRegion.init;
    size_t owner = none;
    for (size_t p = legacyRoot; p != none;) {
        if (facts.nodes[p].has(SemanticNodeFlag.article)) {
            // Final shared validator establishes explicit owner authority,
            // including exclusive recognized microdata and foreign ancestors.
            if (owner != none) return SemanticRegion.init;
            owner = p;
        }
        auto next = source.nodes[p].parentIndex;
        if (next != none && next >= p) return SemanticRegion.init;
        p = next;
    }
    if (owner == none || owner == legacyRoot) return SemanticRegion.init;
    for (size_t p = legacyRoot; p != owner; p = source.nodes[p].parentIndex)
        if (blocked(source, facts, p, owner)) return SemanticRegion.init;
    const ownerEnd = facts.nodes[owner].subtreeEnd;
    if (ownerEnd <= legacyRoot || ownerEnd > n) return SemanticRegion.init;
    size_t previousEnd;
    foreach (root; excludedRoots) {
        if (root >= n || root < previousEnd) return SemanticRegion.init;
        const end = facts.nodes[root].subtreeEnd;
        if (end <= root || end > n || (root <= owner && owner < end) ||
                (root <= legacyRoot && legacyRoot < end)) return SemanticRegion.init;
        previousEnd = end;
    }

    // Most pages need no work. The initial witness count is deliberately
    // inexpensive and later checked on the actual retained source map.
    size_t cluster = none;
    for (size_t p = source.nodes[legacyRoot].parentIndex; p != owner;
            p = source.nodes[p].parentIndex) {
        if (source.nodes[p].name != "div" && source.nodes[p].name != "section") continue;
        const end = facts.nodes[p].subtreeEnd;
        if (end <= legacyRoot || end > ownerEnd ||
                facts.nodes[p].visibleTextBytes < 2UL * facts.nodes[legacyRoot].visibleTextBytes)
            continue;
        size_t preliminary;
        for (size_t i = p + 1; i < end;) {
            const next = facts.nodes[i].subtreeEnd;
            if (next <= i || next > end || source.nodes[i].parentIndex != p)
                return SemanticRegion.init;
            const ref f = facts.nodes[i];
            if ((source.nodes[i].name == "div" || source.nodes[i].name == "section" ||
                    source.nodes[i].name == "blockquote") &&
                    f.paragraphCount != 0 && f.visibleTextBytes >= 80 &&
                    f.linkTextBytes * 4UL <= f.visibleTextBytes && !blocked(source, facts, i, owner))
                ++preliminary;
            if (preliminary >= 3) { cluster = p; break; }
            i = next;
        }
        if (cluster != none) break; // never broaden to a more remote ancestor
    }
    if (cluster == none) return SemanticRegion.init;

    auto mask = new bool[ownerEnd - owner];
    // Exact connective ancestor chain (no unrelated header, nav or sibling).
    for (size_t p = cluster;; p = source.nodes[p].parentIndex) {
        if (blocked(source, facts, p, owner)) return SemanticRegion.init;
        mask[p-owner] = true;
        if (p == owner) break;
    }
    const clusterEnd = facts.nodes[cluster].subtreeEnd;
    size_t at;
    while (at < excludedRoots.length && excludedRoots[at] < cluster) {
        if (facts.nodes[excludedRoots[at]].subtreeEnd > cluster) return SemanticRegion.init;
        ++at;
    }
    for (size_t i = cluster+1; i < clusterEnd;) {
        const end = facts.nodes[i].subtreeEnd;
        if (end <= i || end > clusterEnd || source.nodes[i].parentIndex < cluster ||
                source.nodes[i].parentIndex >= i || !mask[source.nodes[i].parentIndex-owner])
            return SemanticRegion.init;
        if ((at < excludedRoots.length && excludedRoots[at] == i) ||
                blocked(source, facts, i, owner)) {
            while (at < excludedRoots.length && excludedRoots[at] < end) ++at;
            i = end;
            continue;
        }
        mask[i-owner] = true;
        ++i;
    }

    // Retained paragraph text evidence uses Unicode scalar units rather than
    // byte-length biased script thresholds. Only non-linked visible text
    // inside structural paragraph descendants can confer the strong signal.
    size_t paragraphUnits, allUnits, linkUnits, witnesses;
    for (size_t i = cluster+1; i < clusterEnd;) {
        const end = facts.nodes[i].subtreeEnd;
        if (end <= i || end > clusterEnd) return SemanticRegion.init;
        if (mask[i-owner] && (source.nodes[i].name == "div" ||
                source.nodes[i].name == "section" || source.nodes[i].name == "blockquote")) {
            size_t u, prose, links;
            size_t paragraphEnd;
            foreach (j; i+1 .. end) {
                if (!mask[j-owner]) continue;
                if (source.nodes[j].name == "p") paragraphEnd = facts.nodes[j].subtreeEnd;
                if (source.nodes[j].kind != HtmlNodeKind.text) continue;
                size_t value = unicodeUnits(source.nodes[j].text);
                u += value;
                if (facts.nodes[j].has(SemanticNodeFlag.inLink)) links += value;
                else if (j < paragraphEnd) prose += value;
            }
            // A generic wrapper is a witness only if it has actual retained,
            // substantially unlinked paragraph content. Do not count card
            // headings, alt labels, menus or aggregate parent byte lengths.
            if (prose >= 40 && prose * 2 >= u && links * 4 <= u) {
                ++witnesses;
                paragraphUnits += prose;
            }
        }
        i = end;
    }
    foreach (i; cluster+1 .. clusterEnd)
        if (mask[i-owner] && source.nodes[i].kind == HtmlNodeKind.text) {
            auto units = unicodeUnits(source.nodes[i].text);
            allUnits += units;
            if (facts.nodes[i].has(SemanticNodeFlag.inLink)) linkUnits += units;
        }
    if (witnesses < 3 || paragraphUnits < 240 || paragraphUnits * 2 < allUnits ||
            linkUnits * 4 > allUnits) return SemanticRegion.init;

    const auto baseline = selectedContentTreeWithSourceNodes(source, legacyRoot);
    size_t baselineUnits;
    foreach (i; baseline.sourceNodes) {
        if (i >= n) return SemanticRegion.init;
        if (facts.nodes[i].has(SemanticNodeFlag.hidden)) continue;
        if (i < owner || i >= ownerEnd || !mask[i-owner]) return SemanticRegion.init;
        if (source.nodes[i].kind == HtmlNodeKind.text)
            baselineUnits += unicodeUnits(source.nodes[i].text);
    }
    if (!baselineUnits || paragraphUnits < 2 * baselineUnits) return SemanticRegion.init;

    SemanticRegion outp;
    auto remap = new size_t[ownerEnd - owner];
    foreach (i; owner .. ownerEnd) if (mask[i-owner]) {
        const ref original = source.nodes[i];
        if (i != owner && (original.parentIndex < owner || !mask[original.parentIndex-owner]))
            return SemanticRegion.init;
        remap[i-owner] = outp.tree.nodes.length;
        outp.tree.nodes ~= HtmlNode(original.kind,
            i == owner ? none : remap[original.parentIndex-owner], original.name,
            original.text, original.attributes.dup);
        outp.sourceNodes ~= i;
        outp.tree.observedBytes += HtmlNode.sizeof + original.name.length + original.text.length;
        foreach (ref const a; original.attributes)
            outp.tree.observedBytes += HtmlAttribute.sizeof + a.name.length + a.value.length;
    }
    if (!isOwnedEditorialSelectionFromFacts(source, facts, owner, outp.sourceNodes))
        return SemanticRegion.init;
    outp.kind = SemanticRegionKind.article;
    outp.sourceRoot = owner;
    return outp;
}

unittest {
    import effects.html_tree : parseHtml;
    import effects.html_main_content_markdown : extractMainContentMarkdown;
    import effects.html_main_content : MainContentStatus, sectioningBlockTag;
    import effects.html_markdown : renderMarkdown;
    import std.algorithm.searching : canFind;
    // Each independent source paragraph sits underneath a generic wrapper;
    // no class name says "article body", and the owner is the native article.
    enum p1 = "FIRST Council officials released the full engineering inspection on Monday. " ~
        "The bridge repair schedule requires continued monitoring over the next six months, and the " ~
        "public consultation will be held at the municipal hall before the budget is submitted.";
    enum p2 = "SECOND The construction engineer explained the design to residents in a separate briefing. " ~
        "The selected material minimizes maintenance costs and preserves pedestrian access during the " ~
        "rainy season, with two temporary pedestrian routes to be clearly marked by the contractor.";
    enum p3 = "THIRD Several residents described a different concern about work at night. " ~
        "The procurement plan will include limits on operating hours near the school and hospital " ~
        "and publish updated progress measurements after each scheduled site visit.";
    enum p4 = "FOURTH The public record also documents a follow-up meeting with the local transport board. " ~
        "The independent inspectors will maintain an open log of corrective actions and the full " ~
        "project documentation will remain available for review at the library.";
    enum fragments = "<div><div><p>" ~ p1 ~ p1 ~ "</p></div>" ~
        "<div><p>" ~ p2 ~ "</p></div>" ~
        "<h2>Supplemental heading</h2><div><p>" ~ p3 ~ "</p></div>" ~
        "<div>Meaningful same-owner correction, not a paragraph.</div>" ~
        "<blockquote><p>" ~ p4 ~ "</p></blockquote>" ~
        "<figure><img src='photo.jpg' alt='Project site'><figcaption>Site photograph.</figcaption></figure>" ~
        "<table><tr><th>Route</th></tr><tr><td>17:30</td></tr></table>" ~
        "<aside><p>COMPLEMENTARY NOTICE</p></aside>" ~
        "<nav><p>GLOBAL NAVIGATION</p></nav>" ~
        "<article><p>OTHER ARTICLE not part of this story</p></article>" ~
        "<div hidden><p>HIDDEN NOT BODY</p></div>" ~
        "<div style='color: red; display: none'><p>COMPOUND HIDDEN NOT BODY</p></div></div>";
    auto parsed = parseHtml(cast(const(ubyte)[])("<article>" ~ fragments ~ "</article>"));
    assert(parsed.isParsed);
    auto facts = analyzeSemanticHtml(parsed.tree);
    auto baseline = extractMainContentMarkdown(parsed.tree);
    assert(baseline.status == MainContentStatus.selected);
    assert(baseline.markdown.canFind("FIRST") && !baseline.markdown.canFind("FOURTH"));
    auto candidate = selectFragmentedEditorialClusterFromFacts(parsed.tree,facts,baseline.node);
    assert(candidate.tree.nodes.length, "actual legacy fragment must recover");
    foreach(i, ref n; candidate.tree.nodes) {
        auto origin = candidate.sourceNodes[i];
        assert(n.kind == parsed.tree.nodes[origin].kind && n.name == parsed.tree.nodes[origin].name &&
            n.text == parsed.tree.nodes[origin].text && n.attributes == parsed.tree.nodes[origin].attributes);
        if (!i) assert(n.parentIndex == size_t.max && candidate.sourceRoot == origin);
        else assert(candidate.sourceNodes[n.parentIndex] == parsed.tree.nodes[origin].parentIndex &&
            origin > candidate.sourceNodes[i-1]);
    }
    size_t otherArticle = size_t.max, excludedCorrection = size_t.max;
    foreach(i, ref const n; parsed.tree.nodes) {
        if (n.name == "article" && i != candidate.sourceRoot) otherArticle = i;
        if (n.text.canFind("Meaningful same-owner correction")) excludedCorrection = n.parentIndex;
    }
    assert(otherArticle != size_t.max && !candidate.sourceNodes.canFind(otherArticle));
    auto selectedTree = candidate.tree;
    selectedTree.nodes = selectedTree.nodes.dup;
    foreach(ref n; selectedTree.nodes) if (sectioningBlockTag(n.name)) n.name="div";
    auto output = renderMarkdown(selectedTree);
    assert(output.canFind("FIRST") && output.canFind("SECOND") && output.canFind("THIRD") &&
        output.canFind("FOURTH") && output.canFind("Supplemental heading") &&
        output.canFind("Meaningful same\\-owner correction") && output.canFind("Site photograph") &&
        output.canFind("17:30") && !output.canFind("COMPLEMENTARY NOTICE") &&
        !output.canFind("GLOBAL NAVIGATION") && !output.canFind("OTHER ARTICLE") &&
        !output.canFind("HIDDEN NOT BODY") && !output.canFind("COMPOUND HIDDEN NOT BODY"), output);
    auto excluded = selectFragmentedEditorialClusterFromFacts(parsed.tree,facts,baseline.node,[excludedCorrection]);
    assert(excluded.tree.nodes.length && !excluded.sourceNodes.canFind(excludedCorrection));
    assert(!selectFragmentedEditorialClusterFromFacts(parsed.tree,facts,baseline.node,[baseline.node]).tree.nodes.length);
    assert(!selectFragmentedEditorialClusterFromFacts(parsed.tree,facts,baseline.node,[size_t.max]).tree.nodes.length);
    auto noOwner = parseHtml(cast(const(ubyte)[])("<main>" ~ fragments ~ "</main>"));
    auto noOwnerFacts = analyzeSemanticHtml(noOwner.tree);
    auto noOwnerBaseline = extractMainContentMarkdown(noOwner.tree);
    assert(!selectFragmentedEditorialClusterFromFacts(noOwner.tree,noOwnerFacts,noOwnerBaseline.node).tree.nodes.length);
    foreach (outer; ["<article><article>", "<div itemscope itemtype='https://schema.org/Product'><article>",
                    "<div hidden><article>", "<div class='reader-comments'><article>"]) {
        auto nested = parseHtml(cast(const(ubyte)[])(outer ~ fragments ~ "</article></div>"));
        if (!nested.isParsed) continue;
        auto nestedFacts = analyzeSemanticHtml(nested.tree);
        auto nestedBaseline = extractMainContentMarkdown(nested.tree);
        assert(!selectFragmentedEditorialClusterFromFacts(nested.tree,nestedFacts,nestedBaseline.node).tree.nodes.length);
    }
}
