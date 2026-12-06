/// Experimental recovery of independently source-owned, fragmented editorial
/// prose. Never called by the ordinary main-content selector. The legacy
/// winner is a locality witness, not authority to join unrelated source roots.
module effects.html_editorial_clusters;

import effects.html_tree : HtmlTree, HtmlNode, HtmlNodeKind, HtmlAttribute, maxNodes;
import effects.html_tree_walk : attribute, hiddenTag;
import effects.html_semantic_features : SemanticAnalysis, SemanticNodeFlag, analyzeSemanticHtml;
import effects.html_semantic_blocks : SemanticRegion, SemanticRegionKind;
import effects.html_main_content : selectedContentTreeWithSourceNodes, explicitEditorialRecoveryVisibilityBoundary;
import effects.html_owned_regions : isOwnedEditorialSelectionFromFacts;

private enum none = size_t.max;

private bool asciiEqual(string a, string b) pure nothrow @nogc {
    if (a.length != b.length) return false;
    foreach (i, ch; a) {
        char c = ch, d = b[i];
        if (c >= 'A' && c <= 'Z') c += 'a' - 'A';
        if (d >= 'A' && d <= 'Z') d += 'a' - 'A';
        if (c != d) return false;
    }
    return true;
}

private bool tokenSpace(char c) pure nothrow @nogc {
    return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f';
}

private bool hasToken(string values, string wanted) pure nothrow @nogc {
    size_t p;
    while (p < values.length) {
        while (p < values.length && tokenSpace(values[p])) ++p;
        auto start = p;
        while (p < values.length && !tokenSpace(values[p])) ++p;
        if (asciiEqual(values[start .. p], wanted)) return true;
    }
    return false;
}

private string languagePrimary(string lang) pure nothrow @nogc {
    size_t end;
    while (end < lang.length && lang[end] != '-') ++end;
    return lang[0 .. end];
}

private string nearestLanguage(const ref HtmlTree tree, size_t i) pure {
    for (size_t p = i; p != none; p = tree.nodes[p].parentIndex) {
        auto lang = attribute(tree.nodes[p], "lang");
        if (!lang.length) lang = attribute(tree.nodes[p], "xml:lang");
        if (lang.length) return languagePrimary(lang);
    }
    return null;
}

/// A new detached language-labelled block is ambiguity, not proof of either
/// editorial ownership or foreign text. Abstain rather than drop it or mix
/// it into the primary. Inline words and explicit quotes remain intact.
private bool ambiguousLanguage(const ref HtmlTree source, size_t i, string primary, bool hasExplicitOwner) pure {
    const ref node = source.nodes[i];
    if (node.name != "div" && node.name != "section" &&
            (hasExplicitOwner || node.name != "p") && node.name != "article") return false;
    auto lang = attribute(node, "lang");
    auto xml = attribute(node, "xml:lang");
    if (lang.length && xml.length && !asciiEqual(languagePrimary(lang),languagePrimary(xml))) return true;
    if (!lang.length) lang = xml;
    if (!lang.length || asciiEqual(languagePrimary(lang),primary)) return false;
    for (size_t p = node.parentIndex; p != none; p = source.nodes[p].parentIndex)
        if (source.nodes[p].name == "blockquote" || source.nodes[p].name == "q") return false;
    return true;
}

private bool blocked(const ref HtmlTree source, const ref SemanticAnalysis facts,
        size_t i, size_t owner, bool titlePath = false) pure {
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
            "select", "input", "iframe", "dialog", "menu"])
        if (n.name == tag && !(titlePath && tag == "header")) return true;
    foreach (role; ["dialog", "alertdialog", "feed", "toolbar", "menu", "menubar",
            "tablist", "listbox", "application", "navigation", "complementary",
            "search", "banner", "contentinfo"])
        if (hasToken(attribute(n, "role"),role)) return true;
    foreach (ref const a; n.attributes)
        if (a.name == "popover" || (a.name == "aria-modal" && asciiEqual(a.value,"true"))) return true;
    foreach (name; ["class", "id"])
        foreach (marker; ["commentlist", "messageList", "wp-block-comments", "forum",
                "forum-post", "comment-list", "reader-comments"])
            if (hasToken(attribute(n,name),marker)) return true;
    return false;
}

/// Explicit responsive/presentation marker segments establish ambiguity
/// about which DOM copy is visible, not permission to remove a copy. The
/// experimental expansion abstains; it never chooses visibility from CSS
/// classes alone. Detection is language/vendor independent.
private bool responsiveVisibilityAmbiguity(const ref HtmlNode node) pure {
    foreach (field; ["class","id"]) {
        const value = attribute(node,field);
        size_t at;
        while (at < value.length) {
            while (at < value.length && tokenSpace(value[at])) ++at;
            const begin=at;
            while (at < value.length && !tokenSpace(value[at])) ++at;
            const token=value[begin..at];
            bool visibility, device, displayUtility, displayValue;
            size_t segments;
            for (size_t p=0; p<token.length;) {
                while (p<token.length && (token[p]=='-' || token[p]=='_' || token[p]==':')) ++p;
                const start=p;
                while (p<token.length && token[p]!='-' && token[p]!='_' && token[p]!=':') ++p;
                const part=token[start..p];
                if (segments++==0) displayUtility=asciiEqual(part,"d") || asciiEqual(part,"display");
                foreach (marker; ["none","block","inline","flex","grid","table"])
                    if (asciiEqual(part,marker)) { displayValue=true; if (asciiEqual(part,"none")) visibility=true; }
                foreach (marker; ["hidden","hide","visible","show","only"])
                    visibility |= asciiEqual(part,marker);
                foreach (marker; ["desktop","mobile","tablet","print","responsive","sm","md","lg","xl","2xl"])
                    device |= asciiEqual(part,marker);
            }
            // Utility-style declarations (e.g. display-none / d-md-block)
            // can represent CSS-only responsive copies. Their spelling is
            // not proof of which copy is shown; abstain expansion instead.
            if ((visibility && device) ||
                    (displayUtility && displayValue && (visibility || device))) return true;
        }
    }
    return false;
}

private size_t directChildContaining(const ref HtmlTree source, size_t ancestor, size_t child) pure {
    while (child>ancestor && child<source.nodes.length) {
        const parent=source.nodes[child].parentIndex;
        if (parent==ancestor) return child;
        if (parent==none || parent>=child) break;
        child=parent;
    }
    return none;
}

/// Only native renderer-hidden tag paths are definitely absent from the
/// old Markdown. The semantic facts also mark bare hidden/aria-hidden,
/// whereas the legacy renderer may retain server-rendered source text
/// under those attributes. Do not use facts.hidden as a license to drop it.
private bool rendererHiddenPath(const ref HtmlTree source, size_t i, size_t root) pure {
    for (size_t p=i; p!=none;) {
        if (hiddenTag(source.nodes[p].name)) return true;
        if (p==root) break;
        auto next=source.nodes[p].parentIndex;
        if (next!=none && next>=p) return false;
        p=next;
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

// Page-level article declaration plus an independent visible title witness
// can justify a better *unclassified* compatibility selection; it cannot
// prove who owns the selected generic DOM wrapper or its source metadata.
private string normalizedTitle(string value) pure {
    import std.array : appender;
    import std.utf : decode, UseReplacementDchar;
    import std.uni : isSpace;
    if (value.length > 4096) return null;
    auto output = appender!string;
    bool pending;
    for (size_t at; at < value.length;) {
        const c = decode!(UseReplacementDchar.yes)(value, at);
        if (isSpace(c)) pending = output.data.length != 0;
        else {
            if (pending) output.put(' ');
            pending = false;
            output.put(c);
        }
    }
    return output.data;
}

private size_t articleTitleWitness(const ref HtmlTree source, const ref SemanticAnalysis facts) pure {
    string title;
    bool sawType, sawTitle;
    size_t headline = none;
    foreach (i, ref const node; source.nodes) {
        if (node.name == "meta") {
            bool inHead;
            for (size_t p = node.parentIndex; p != none && p < i; p = source.nodes[p].parentIndex) {
                if (source.nodes[p].name == "head") { inHead = true; break; }
            }
            if (!inHead) continue;
            auto property = attribute(node,"property");
            if (asciiEqual(property,"og:type")) {
                if (sawType || !asciiEqual(attribute(node,"content"),"article")) return none;
                sawType = true;
            } else if (asciiEqual(property,"og:title")) {
                if (sawTitle) return none;
                sawTitle = true;
                title = normalizedTitle(attribute(node,"content"));
            }
        } else if (node.name == "h1" && facts.nodes[i].visibleTextBytes &&
                !facts.nodes[i].has(SemanticNodeFlag.hidden)) {
            bool hidden;
            for (size_t p = i; p != none;) {
                hidden |= explicitEditorialRecoveryVisibilityBoundary(source.nodes[p]);
                auto next = source.nodes[p].parentIndex;
                if (next != none && next >= p) return none;
                p = next;
            }
            if (hidden) continue;
            if (headline != none || facts.nodes[i].linkTextBytes * 2UL >= facts.nodes[i].visibleTextBytes) return none;
            headline = i;
        }
    }
    if (!sawType || !sawTitle || !title.length || headline == none) return none;
    string observed;
    const end = facts.nodes[headline].subtreeEnd;
    if (end <= headline || end > source.nodes.length) return none;
    foreach (i; headline+1 .. end) {
        if (source.nodes[i].kind != HtmlNodeKind.text ||
                facts.nodes[i].has(SemanticNodeFlag.hidden)) continue;
        bool hidden = false;
        for (size_t p=source.nodes[i].parentIndex; p!=headline;) {
            if (p<=headline || p>=i) return none;
            hidden |= explicitEditorialRecoveryVisibilityBoundary(source.nodes[p]);
            if (blocked(source,facts,p,none,true) || facts.nodes[p].has(SemanticNodeFlag.articleBody) ||
                    responsiveVisibilityAmbiguity(source.nodes[p])) return none;
            auto next=source.nodes[p].parentIndex;
            if (next>=p) return none;
            p=next;
        }
        if (hidden) continue;
        if (observed.length + source.nodes[i].text.length > 4096) return none;
        observed ~= source.nodes[i].text;
    }
    return normalizedTitle(observed) == title ? headline : none;
}

private bool closeTitleContext(const ref HtmlTree source, const ref SemanticAnalysis facts,
        size_t cluster, size_t headline) pure {
    size_t d;
    for (size_t p = cluster; p != none && d <= 3; ++d) {
        auto tag = source.nodes[p].name;
        if (tag == "body" || tag == "html" || tag == "head") break;
        if (p <= headline && headline < facts.nodes[p].subtreeEnd) {
            if (blocked(source,facts,p,none,true) || facts.nodes[p].has(SemanticNodeFlag.articleBody) ||
                    responsiveVisibilityAmbiguity(source.nodes[p])) return false;
            size_t h;
            for (size_t q = headline; q != p;) {
                if (blocked(source,facts,q,none,true) ||
                        facts.nodes[q].has(SemanticNodeFlag.articleBody) || responsiveVisibilityAmbiguity(source.nodes[q])) return false;
                auto next = source.nodes[q].parentIndex;
                if (next == none || next >= q || ++h > 3) return false;
                q = next;
            }
            return true;
        }
        auto next = source.nodes[p].parentIndex;
        if (next != none && next >= p) return false;
        p = next;
    }
    return false;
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
private SemanticRegion recoverClusterFromFacts(
        const ref HtmlTree source, const ref SemanticAnalysis facts, size_t legacyRoot,
        scope const(size_t)[] excludedRoots, bool unclassified) pure {
    const n = source.nodes.length;
    if (!facts.valid || n == 0 || n > maxNodes || facts.nodes.length != n ||
            legacyRoot >= n || source.nodes[legacyRoot].kind != HtmlNodeKind.element)
        return SemanticRegion.init;
    size_t owner = none, bodyOwner = none;
    for (size_t p = legacyRoot; p != none;) {
        if (facts.nodes[p].has(SemanticNodeFlag.articleBody)) {
            if (bodyOwner != none) return SemanticRegion.init;
            bodyOwner = p;
        }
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
    if (unclassified) {
        if (owner != none || bodyOwner != none) return SemanticRegion.init;
    } else if (owner == none || owner == legacyRoot || bodyOwner == legacyRoot ||
            (bodyOwner != none && bodyOwner < owner)) return SemanticRegion.init;
    const explicitOwner = owner;
    const headline = unclassified ? articleTitleWitness(source,facts) : none;
    if (unclassified && headline == none) return SemanticRegion.init;
    const priorLanguage = nearestLanguage(source, legacyRoot);
    for (size_t p = legacyRoot; p != owner; p = source.nodes[p].parentIndex)
        if (blocked(source, facts, p, owner) || responsiveVisibilityAmbiguity(source.nodes[p]))
            return SemanticRegion.init;
    if (owner != none)
        for (size_t p=owner; p!=none; p=source.nodes[p].parentIndex)
            if (responsiveVisibilityAmbiguity(source.nodes[p])) return SemanticRegion.init;
    size_t ownerEnd = unclassified ? n : facts.nodes[owner].subtreeEnd;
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
    size_t cluster = none, anchor = none;
    for (size_t p = source.nodes[legacyRoot].parentIndex; p != owner;
            p = source.nodes[p].parentIndex) {
        if (bodyOwner != none && p < bodyOwner) break;
        if (unclassified && !closeTitleContext(source,facts,p,headline)) continue;
        if (source.nodes[p].name != "div" && source.nodes[p].name != "section") continue;
        const end = facts.nodes[p].subtreeEnd;
        if (end <= legacyRoot || end > ownerEnd ||
                (unclassified ?
                 facts.nodes[p].visibleTextBytes * 2UL < 3UL * facts.nodes[legacyRoot].visibleTextBytes :
                 facts.nodes[p].visibleTextBytes < 2UL * facts.nodes[legacyRoot].visibleTextBytes))
            continue;
        size_t directAnchor = none;
        if (unclassified) {
            directAnchor = directChildContaining(source,p,legacyRoot);
            if (directAnchor==none || source.nodes[directAnchor].name!="div") continue;
        }
        size_t preliminary;
        for (size_t i = p + 1; i < end;) {
            const next = facts.nodes[i].subtreeEnd;
            if (next <= i || next > end || source.nodes[i].parentIndex != p)
                return SemanticRegion.init;
            const ref f = facts.nodes[i];
            if ((source.nodes[i].name == "div" || source.nodes[i].name == "section" ||
                    source.nodes[i].name == "blockquote") &&
                    f.paragraphCount != 0 && f.visibleTextBytes >= 80 &&
                    f.linkTextBytes * 4UL <= f.visibleTextBytes && !blocked(source, facts, i, owner) &&
                    (!unclassified || (source.nodes[i].name=="div" &&
                     attribute(source.nodes[i],"class")==attribute(source.nodes[directAnchor],"class"))))
                ++preliminary;
            if (preliminary >= 3) { cluster = p; anchor = directAnchor; break; }
            i = next;
        }
        if (cluster != none) break; // never broaden to a more remote ancestor
    }
    if (cluster == none) return SemanticRegion.init;
    if (unclassified) {
        owner = cluster; // exact retained DOM root, explicitly not authority
        ownerEnd = facts.nodes[owner].subtreeEnd;
    }

    auto mask = new bool[ownerEnd - owner];
    // Exact connective ancestor chain (no unrelated header, nav or sibling).
    for (size_t p = cluster;; p = source.nodes[p].parentIndex) {
        if (blocked(source, facts, p, explicitOwner)) return SemanticRegion.init;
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
                blocked(source, facts, i, explicitOwner)) {
            while (at < excludedRoots.length && excludedRoots[at] < end) ++at;
            i = end;
            continue;
        }
        if ((facts.nodes[i].has(SemanticNodeFlag.articleBody) && i != bodyOwner) ||
                ambiguousLanguage(source,i,priorLanguage,!unclassified) ||
                (facts.nodes[i].visibleTextBytes>=80 && responsiveVisibilityAmbiguity(source.nodes[i])))
            return SemanticRegion.init;
        mask[i-owner] = true;
        ++i;
    }

    if (unclassified) {
        // Existing compatibility pruning remains authoritative; new
        // selection may broaden only over its actual retained subtree.
        const auto pruned = selectedContentTreeWithSourceNodes(source,cluster);
        auto retained = new bool[ownerEnd-owner];
        foreach (i; pruned.sourceNodes)
            if (i >= owner && i < ownerEnd) retained[i-owner] = true;
        foreach (i; 0 .. mask.length) mask[i] &= retained[i];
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
            size_t u, prose, links, images, paragraphs;
            size_t paragraphEnd;
            foreach (j; i+1 .. end) {
                if (!mask[j-owner]) continue;
                if (source.nodes[j].name == "p") {
                    paragraphEnd = facts.nodes[j].subtreeEnd;
                    ++paragraphs;
                }
                if (source.nodes[j].name == "img") ++images;
                if (source.nodes[j].kind != HtmlNodeKind.text) continue;
                size_t value = unicodeUnits(source.nodes[j].text);
                u += value;
                if (facts.nodes[j].has(SemanticNodeFlag.inLink)) links += value;
                else if (j < paragraphEnd) prose += value;
            }
            // A generic wrapper is a witness only if it has actual retained,
            // substantially unlinked paragraph content. Do not count card
            // headings, alt labels, menus or aggregate parent byte lengths.
            const strong = prose >= 40 && prose * 2 >= u && links * 4 <= u;
            bool matching = !unclassified || (source.nodes[i].name=="div" &&
                attribute(source.nodes[i],"class")==attribute(source.nodes[anchor],"class"));
            if (unclassified && !matching) {
                // Generic layout alone cannot unite independently displayed
                // sections/pages. Retain explicit quotation or compact image
                // context in this compatibility projection, but no such
                // region can count as a repeated prose witness.
                if (source.nodes[i].name=="section" && u>=40) return SemanticRegion.init;
                if (strong && source.nodes[i].name=="div" &&
                        !(images==1 && paragraphs<=2 && prose<=160)) return SemanticRegion.init;
            }
            if (strong && matching) {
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
            linkUnits * 4 > allUnits ||
            (unclassified && (paragraphUnits * 5 < allUnits * 3 || linkUnits * 5 > allUnits)))
        return SemanticRegion.init;

    const auto baseline = selectedContentTreeWithSourceNodes(source, legacyRoot);
    size_t baselineUnits;
    foreach (i; baseline.sourceNodes) {
        if (i >= n) return SemanticRegion.init;
        if (rendererHiddenPath(source,i,legacyRoot)) continue;
        if (i < owner || i >= ownerEnd || !mask[i-owner]) return SemanticRegion.init;
        if (source.nodes[i].kind == HtmlNodeKind.text)
            baselineUnits += unicodeUnits(source.nodes[i].text);
    }
    if (!baselineUnits || (unclassified ? paragraphUnits * 2 < 3 * baselineUnits :
            paragraphUnits < 2 * baselineUnits)) return SemanticRegion.init;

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
    if (!unclassified && !isOwnedEditorialSelectionFromFacts(source, facts, owner, outp.sourceNodes))
        return SemanticRegion.init;
    outp.kind = unclassified ? SemanticRegionKind.other : SemanticRegionKind.article;
    outp.compatibilityFallback = unclassified;
    outp.sourceRoot = owner;
    return outp;
}

package SemanticRegion selectFragmentedEditorialClusterFromFacts(
        const ref HtmlTree source, const ref SemanticAnalysis facts, size_t legacyRoot,
        scope const(size_t)[] excludedRoots = null) pure {
    return recoverClusterFromFacts(source, facts, legacyRoot, excludedRoots, false);
}

/// Separate experimental selection for source-declared article pages with a
/// unique close visible headline/title witness but no explicit local owner.
/// Returned kind is other and compatibilityFallback is true: no source
/// article ownership or contextual metadata authority is asserted.
package SemanticRegion selectUnclassifiedEditorialClusterFromFacts(
        const ref HtmlTree source, const ref SemanticAnalysis facts, size_t legacyRoot,
        scope const(size_t)[] excludedRoots = null) pure {
    return recoverClusterFromFacts(source, facts, legacyRoot, excludedRoots, true);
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
    auto responsive = parseHtml(cast(const(ubyte)[])("<article><section class='layout-hidden-desktop layout-hidden-mobile'>" ~
        fragments ~ "</section></article>"));
    auto responsiveFacts = analyzeSemanticHtml(responsive.tree);
    auto responsiveLegacy = extractMainContentMarkdown(responsive.tree);
    assert(!selectFragmentedEditorialClusterFromFacts(responsive.tree,responsiveFacts,responsiveLegacy.node).tree.nodes.length);
    auto utility = parseHtml(cast(const(ubyte)[])("<article>" ~ fragments[0..$-6] ~
        "<div class='d-none d-md-block'><p>" ~ p2 ~ "</p></div></div></article>"));
    auto utilityFacts = analyzeSemanticHtml(utility.tree);
    auto utilityLegacy = extractMainContentMarkdown(utility.tree);
    assert(!selectFragmentedEditorialClusterFromFacts(utility.tree,utilityFacts,utilityLegacy.node).tree.nodes.length);
    // The old renderer treats bare hidden/aria-hidden as potentially
    // server-rendered content, unlike the semantic analysis. If that old
    // retained source is inside the winner, expansion cannot discard it.
    import std.array : replace;
    foreach (marker; ["hidden", "aria-hidden='true'"]) {
        auto priorSource = parseHtml(cast(const(ubyte)[])("<article>" ~
            fragments.replace(p1 ~ p1, p1 ~ p1 ~ "<span " ~ marker ~ ">LEGACY SOURCE CORRECTION</span>") ~
            "</article>"));
        auto psFacts = analyzeSemanticHtml(priorSource.tree);
        auto psLegacy = extractMainContentMarkdown(priorSource.tree);
        assert(psLegacy.markdown.canFind("LEGACY SOURCE CORRECTION"));
        assert(!selectFragmentedEditorialClusterFromFacts(priorSource.tree,psFacts,psLegacy.node).tree.nodes.length);
    }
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

unittest {
    import effects.html_tree : parseHtml;
    import effects.html_main_content_markdown : extractMainContentMarkdown;
    import effects.html_main_content : sectioningBlockTag;
    import effects.html_markdown : renderMarkdown;
    import std.algorithm.searching : canFind;
    enum prose = "The editorial report presents original evidence about the community budget and the deferred construction plan. " ~
        "The independent accounting estimates are available at the library for residents seeking to verify them.";
    enum blocks = "<div><div><p>Legacy winner " ~ prose ~ prose ~ "</p></div>" ~
        "<div><p>Second " ~ prose ~ "</p></div><div><p>Third " ~ prose ~ "</p></div>" ~
        "<div><p>Fourth " ~ prose ~ "</p></div><div><p>Fifth " ~ prose ~ "</p></div><article><p>Independent trailing article, not editorial.</p></article>";
    foreach (foreign; ["<dialog><p>POISON</p></dialog>", "<dialog open><p>POISON</p></dialog>",
            "<div role='dialog'><p>POISON</p></div>", "<div role='alertdialog'><p>POISON</p></div>",
            "<div role='feed'><p>POISON</p></div>", "<div role='toolbar'><p>POISON</p></div>",
            "<div aria-modal='true'><p>POISON</p></div>", "<div popover><p>POISON</p></div>"]) {
        auto page = parseHtml(cast(const(ubyte)[])("<article lang='fa'>" ~ blocks ~ foreign ~ "</div></article>"));
        auto facts = analyzeSemanticHtml(page.tree);
        auto baseline = extractMainContentMarkdown(page.tree);
        auto selected = selectFragmentedEditorialClusterFromFacts(page.tree,facts,baseline.node);
        if (selected.tree.nodes.length) {
            auto normalized = selected.tree;
            normalized.nodes = normalized.nodes.dup;
            foreach (ref n; normalized.nodes) if (sectioningBlockTag(n.name)) n.name = "div";
            assert(!renderMarkdown(normalized).canFind("POISON"));
        }
    }
    foreach (ambiguous; ["<div itemprop='articleBody'><p>Unrelated body field POISON</p></div>",
            "<div lang='ru'><p>Detached alternate language POISON</p></div>"]) {
        auto page = parseHtml(cast(const(ubyte)[])("<article lang='fa'>" ~ blocks ~ ambiguous ~ "</div></article>"));
        const auto facts = analyzeSemanticHtml(page.tree);
        const auto baseline = extractMainContentMarkdown(page.tree);
        assert(!selectFragmentedEditorialClusterFromFacts(page.tree, facts, baseline.node).tree.nodes.length);
    }
    // Explicit inline foreign text and quotations are not a competing
    // detached article. They remain evidence and must not disappear.
    auto quotation = parseHtml(cast(const(ubyte)[])("<article lang='fa'>" ~ blocks ~
        "<blockquote><p lang='ru'>Foreign quotation belongs to the report.</p></blockquote><div><p lang='en'>Foreign short source-owned paragraph.</p></div></div></article>"));
    auto qfacts = analyzeSemanticHtml(quotation.tree);
    auto qbaseline = extractMainContentMarkdown(quotation.tree);
    auto qselected = selectFragmentedEditorialClusterFromFacts(quotation.tree,qfacts,qbaseline.node);
    auto qt = qselected.tree;
    qt.nodes=qt.nodes.dup;
    foreach(ref node; qt.nodes) if(sectioningBlockTag(node.name)) node.name="div";
    assert(qselected.tree.nodes.length && renderMarkdown(qt).canFind("Foreign quotation belongs") &&
        renderMarkdown(qt).canFind("Foreign short source"));
}

unittest {
    import effects.html_tree : parseHtml;
    import effects.html_main_content_markdown : extractMainContentMarkdown;
    import effects.html_main_content : MainContentStatus, sectioningBlockTag;
    import effects.html_markdown : renderMarkdownFrom;
    import std.algorithm.searching : canFind;
    enum title = "River engineering update";
    enum meta = "<meta property='og:type' content='article'><meta property='og:title' content='" ~ title ~ "'>";
    enum p1 = "FIRST The independent hydrographic survey documented the changes to the river banks " ~
        "and confirmed that the previous seasonal measurements cannot adequately explain the damage. " ~
        "The report contains supplementary context about local public infrastructure spending.";
    enum p2 = "SECOND Residents described the condition of the pedestrian paths near the basin. " ~
        "The inspection team will publish follow-up observations after the temporary structures have " ~
        "been installed, and will explain the budgetary implications to the community representatives.";
    enum p3 = "THIRD The engineering department has released its preliminary recommendations. " ~
        "The council considered different approaches during a public hearing and invited the " ~
        "independent experts to explain the environmental risks and the proposed safeguards.";
    enum p4 = "FOURTH The municipal archive will hold the complete technical documentation " ~
        "for inspection. Officials emphasized that the updated measurements remain provisional " ~
        "until the autumn survey has been completed.";
    enum fragments = "<div><div><p>" ~ p1 ~ p1 ~ "</p></div><div><p>" ~ p2 ~ "</p></div>" ~
        "<div><p>" ~ p3 ~ "</p></div><div><p>" ~ p4 ~ "</p></div>" ~
        "<article><p>OTHER ARTICLE NOT INCLUDED</p></article>" ~
        "<dialog><p>MODAL NOT INCLUDED</p></dialog></div>";
    string doc(string head, string heading, string cluster) {
        return "<html lang='fa'><head>" ~ head ~ "</head><body><main>" ~ heading ~ cluster ~ "</main></body></html>";
    }
    enum heading = "<h1>" ~ title ~ "</h1>";
    auto parsed = parseHtml(cast(const(ubyte)[])doc(meta,heading,fragments));
    auto facts = analyzeSemanticHtml(parsed.tree);
    auto baseline = extractMainContentMarkdown(parsed.tree);
    assert(baseline.status == MainContentStatus.selected && baseline.markdown.canFind("FIRST") &&
        !baseline.markdown.canFind("FOURTH"));
    auto candidate = selectUnclassifiedEditorialClusterFromFacts(parsed.tree,facts,baseline.node);
    assert(candidate.tree.nodes.length && candidate.kind == SemanticRegionKind.other &&
        candidate.compatibilityFallback && parsed.tree.nodes[candidate.sourceRoot].name == "div");
    assert(!selectFragmentedEditorialClusterFromFacts(parsed.tree,facts,baseline.node).tree.nodes.length);
    foreach (i, ref n; candidate.tree.nodes) {
        auto original=candidate.sourceNodes[i];
        assert(n.name==parsed.tree.nodes[original].name && n.text==parsed.tree.nodes[original].text &&
            n.attributes==parsed.tree.nodes[original].attributes);
        if (i) assert(original>candidate.sourceNodes[i-1] &&
            candidate.sourceNodes[n.parentIndex]==parsed.tree.nodes[original].parentIndex);
        else assert(n.parentIndex==size_t.max && original==candidate.sourceRoot);
    }
    auto normalized=candidate.tree;
    normalized.nodes=normalized.nodes.dup;
    foreach(ref n; normalized.nodes) if(sectioningBlockTag(n.name)) n.name="div";
    auto output=renderMarkdownFrom(normalized,0);
    assert(output.canFind("FIRST") && output.canFind("SECOND") && output.canFind("THIRD") &&
        output.canFind("FOURTH") && !output.canFind("OTHER ARTICLE") && !output.canFind("MODAL NOT INCLUDED"));
    // The prior winner already preserves more than half the legitimate
    // body. The cheap *raw* prefilter must permit a real moderate recovery;
    // the matching retained witnesses and exact title/source fences remain.
    enum moderateGain = "<div><div><p>" ~ p1 ~ p1 ~ p1 ~ p1 ~ "</p></div>" ~
        "<div><p>" ~ p2 ~ "</p></div><div><p>" ~ p3 ~ "</p></div><div><p>" ~ p4 ~ "</p></div>" ~
        "<article><p>OTHER ARTICLE NOT INCLUDED</p></article></div>";
    auto partial = parseHtml(cast(const(ubyte)[])doc(meta,heading,moderateGain));
    auto partialFacts=analyzeSemanticHtml(partial.tree);
    auto partialLegacy=extractMainContentMarkdown(partial.tree);
    assert(partialLegacy.markdown.canFind("FIRST") && !partialLegacy.markdown.canFind("FOURTH"));
    auto expanded=selectUnclassifiedEditorialClusterFromFacts(partial.tree,partialFacts,partialLegacy.node);
    assert(expanded.tree.nodes.length && renderMarkdownFrom(expanded.tree,0).canFind("FOURTH"));

    enum pages = "<div><section class='active'><p>" ~ p1 ~ p1 ~ "</p></section>" ~
        "<section><p>" ~ p2 ~ "</p></section><section><p>" ~ p3 ~ "</p></section>" ~
        "<section><p>" ~ p4 ~ "</p></section><article><p>OTHER ARTICLE</p></article></div>";
    enum competing = "<div><div class='primary'><p>" ~ p1 ~ p1 ~ "</p></div>" ~
        "<div class='primary'><p>" ~ p2 ~ "</p></div>" ~
        "<div class='primary'><p>" ~ p3 ~ "</p></div>" ~
        "<div class='other-layout'><p>" ~ p4 ~ "</p></div><article><p>OTHER ARTICLE</p></article></div>";
    foreach (bad; [
            doc(meta,heading,pages),
            doc(meta,heading,competing),
            doc("",heading,fragments),
            doc(meta,"<h1>Conflicting title</h1>",fragments),
            doc(meta ~ "<meta property='og:type' content='website'>",heading,fragments),
            doc(meta ~ "<meta property='og:title' content='Other'>",heading,fragments),
            doc(meta,heading ~ heading,fragments),
            doc(meta,"<dialog open>" ~ heading ~ "</dialog>",fragments),
            doc(meta,"<div role='feed'>" ~ heading ~ "</div>",fragments),
            doc(meta,"<div itemscope itemtype='https://schema.org/Product'>" ~ heading ~ "</div>",fragments),
            doc(meta,"<article>" ~ heading ~ "</article>",fragments),
            doc(meta,"<div itemprop='articleBody'>" ~ heading ~ "</div>",fragments),
            doc(meta,"<h1><span itemscope itemtype='https://schema.org/Product'>" ~ title ~ "</span></h1>",fragments),
            doc(meta,"<h1><span role='toolbar'>" ~ title ~ "</span></h1>",fragments),
            doc(meta,"<div hidden>" ~ heading ~ "</div>",fragments),
            doc(meta,heading,"<div itemscope itemtype='https://schema.org/Product'>" ~ fragments ~ "</div>"),
            doc(meta,heading,"<div itemprop='articleBody'>" ~ fragments ~ "</div>"),
            "<html><head>" ~ meta ~ "</head><body><header>" ~ heading ~ "</header><main>" ~ fragments ~ "</main></body></html>",
            doc(meta,heading,fragments[0..$-6] ~ "<div lang='ru'><p>DETACHED LANGUAGE</p></div></div>")]) {
        auto page=parseHtml(cast(const(ubyte)[])bad);
        assert(page.isParsed);
        auto fs=analyzeSemanticHtml(page.tree);
        auto legacy=extractMainContentMarkdown(page.tree);
        assert(!selectUnclassifiedEditorialClusterFromFacts(page.tree,fs,legacy.node).tree.nodes.length);
    }
}
