/// Experimental recovery of independently source-owned, fragmented editorial
/// prose. Never called by the ordinary main-content selector. The legacy
/// winner is a locality witness, not authority to join unrelated source roots.
module effects.html_editorial_clusters;

import effects.html_tree : HtmlTree, HtmlNode, HtmlNodeKind, HtmlAttribute, maxNodes;
import effects.html_tree_walk : attribute, hiddenTag;
import effects.html_semantic_features : SemanticAnalysis, SemanticNodeFlag, analyzeSemanticHtml;
import effects.html_semantic_blocks : SemanticRegion, SemanticRegionKind;
import effects.html_main_content : selectedContentTreeWithSourceNodes, explicitEditorialRecoveryVisibilityBoundary,
    MainContentStatus, MainContentCandidate, SelectedContentWithSourceNodes;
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
        size_t i, size_t owner, bool titlePath = false, bool duplicateFormAncestor = false) pure {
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
        if (n.name == tag && !(titlePath && tag == "header") &&
                !(duplicateFormAncestor && tag == "form")) return true;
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
package bool responsiveVisibilityAmbiguity(const ref HtmlNode node) pure {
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

package size_t unicodeUnits(string text) pure nothrow @nogc {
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
package string normalizedTitle(string value) pure {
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

/// Tie-only duplicate-body recovery is an experimental compatibility
/// selection, not an ownership claim. Exact equivalence cannot be inferred
/// from similarity or presentation class names.
private bool equalMappedBody(const ref SelectedContentWithSourceNodes a,
        const ref SelectedContentWithSourceNodes b) pure {
    if (!a.tree.nodes.length || a.tree.nodes.length!=b.tree.nodes.length) return false;
    foreach (i, ref const x; a.tree.nodes) {
        const ref y=b.tree.nodes[i];
        if (x.kind!=y.kind || x.name!=y.name || x.parentIndex!=y.parentIndex ||
                x.text!=y.text || x.attributes!=y.attributes) return false;
    }
    return true;
}

private bool identicalSourceBody(const ref HtmlTree source,const ref SemanticAnalysis facts,
        size_t left,size_t right) pure {
    const le=facts.nodes[left].subtreeEnd,re=facts.nodes[right].subtreeEnd;
    if(le<=left||re<=right||le>source.nodes.length||re>source.nodes.length||
        le-left!=re-right)return false;
    foreach(i;0..le-left){
        const ref a=source.nodes[left+i];const ref b=source.nodes[right+i];
        if(a.kind!=b.kind||a.name!=b.name||a.text!=b.text||a.attributes!=b.attributes)
            return false;
        if(i&&(a.parentIndex<left||b.parentIndex<right||
            a.parentIndex>=left+i||b.parentIndex>=right+i||
            a.parentIndex-left!=b.parentIndex-right))return false;
    }
    return true;
}

package bool publicationDateLiteral(string value) pure nothrow @nogc {
    // Only an explicit source calendar-day declaration, not a derived date.
    if(value.length!=10||value[4]!='-'||value[7]!='-')return false;
    foreach(i;[0,1,2,3,5,6,8,9])if(value[i]<'0'||value[i]>'9')return false;
    const year=(value[0]-'0')*1000+(value[1]-'0')*100+(value[2]-'0')*10+value[3]-'0';
    const month=(value[5]-'0')*10+value[6]-'0';
    const day=(value[8]-'0')*10+value[9]-'0';
    if(!year||month<1||month>12||day<1)return false;
    const int[12] days=[31,28,31,30,31,30,31,31,30,31,30,31];
    int limit=days[month-1];
    if(month==2&&year%4==0&&(year%100!=0||year%400==0))++limit;
    return day<=limit;
}

private bool inDocumentHead(const ref HtmlTree source, size_t i) pure {
    for (size_t p=source.nodes[i].parentIndex;p!=none;) {
        if(p>=i)return false;
        if(source.nodes[p].name=="head")return true;
        if(source.nodes[p].name=="body")return false;
        auto next=source.nodes[p].parentIndex;
        if(next!=none && next>=p)return false;
        p=next;
    }
    return false;
}

private bool titleWithSuffix(string title,string description) pure {
    if(title==description)return true;
    if(!description.length || description.length>=title.length ||
            title[0..description.length]!=description)return false;
    auto suffix=title[description.length..$];
    while(suffix.length && suffix[0]==' ')suffix=suffix[1..$];
    // Require a real delimiter, not a shared prefix of two titles.
    return suffix.length>1 && (suffix[0]=='_' || suffix[0]=='-' ||
        suffix[0]=='|' || suffix[0]==':' || (suffix.length>3 &&
            (suffix[0..3]=="—" || suffix[0..3]=="–")));
}

/// A title claim cannot borrow a byline, date, unrelated microdata role or
/// interactive/independent semantic role merely because its string matches.
private bool titleClaimRoleSafe(const ref HtmlNode node, bool heading,
        bool declaredMeta=false) pure {
    const item=attribute(node,"itemprop"),role=attribute(node,"role");
    if(item.length && !(heading&&asciiEqual(item,"headline")))return false;
    if(role.length && !(heading&&asciiEqual(role,"heading")))return false;
    foreach(ref const a;node.attributes) {
        // Source RDFa and alternate HTML control/metadata claims are not
        // transparent a second time merely because their text happens to
        // equal the publication title. Reject presence, including empty.
        foreach(key;["itemscope","itemtype","itemref","itemid","http-equiv",
                "charset","typeof","about","rel","resource","rev","vocab",
                "prefix","datatype"])
            if(a.name==key)return false;
        if(!declaredMeta&&(a.name=="name"||a.name=="property"||a.name=="content"))
            return false;
    }
    return true;
}

package bool publicationMetaRoleSafe(const ref HtmlNode node,bool byProperty) pure {
    // A single element with contradictory metadata roles is not two
    // independent corroborating witnesses. Do not interpret arbitrary dual
    // property/name declarations, even when one value matches the title.
    if(!titleClaimRoleSafe(node,false,true))return false;
    foreach(ref const a;node.attributes)
        if(a.name==(byProperty?"name":"property"))return false;
    return true;
}

private string duplicatePublicationTitle(const ref HtmlTree source,
        const ref SemanticAnalysis facts) pure {
    string title,description,ogTitle;
    bool sawTitle,sawDescription,sawOgType,sawOgTitle,sawDate,articleType;
    foreach(i,ref const n;source.nodes) {
        if((n.name!="title" && n.name!="meta") || !inDocumentHead(source,i))continue;
        if(n.name=="title"){
            if(sawTitle || !titleClaimRoleSafe(n,false))return null;
            sawTitle=true;
            auto end=facts.nodes[i].subtreeEnd;
            if(end<=i || end>source.nodes.length)return null;
            string raw;
            foreach(j;i+1..end)if(source.nodes[j].kind==HtmlNodeKind.text){
                if(raw.length+source.nodes[j].text.length>4096)return null;
                raw~=source.nodes[j].text;
            }
            title=normalizedTitle(raw);
            continue;
        }
        const name=attribute(n,"name"),prop=attribute(n,"property"),value=attribute(n,"content");
        if(asciiEqual(prop,"og:type")){
            if(sawOgType || !publicationMetaRoleSafe(n,true))return null;
            sawOgType=true;articleType=asciiEqual(value,"article");
        }else if(asciiEqual(prop,"og:title")){
            if(sawOgTitle || !publicationMetaRoleSafe(n,true))return null;
            sawOgTitle=true;ogTitle=normalizedTitle(value);
        }else if(asciiEqual(name,"description")){
            if(sawDescription || !publicationMetaRoleSafe(n,false))return null;
            sawDescription=true;description=normalizedTitle(value);
        }else if(asciiEqual(prop,"article:published_time") || asciiEqual(name,"publishdate") ||
                asciiEqual(name,"datePublished")){
            if(sawDate || !publicationMetaRoleSafe(n,asciiEqual(prop,"article:published_time")) ||
                    !publicationDateLiteral(value))return null;
            sawDate=true;
        }
    }
    if(sawOgType && !articleType)return null;
    if(articleType && sawOgTitle && ogTitle.length){
        // Conflicting explicit document title is not alternate authority.
        if(sawTitle && !titleWithSuffix(title,ogTitle))return null;
        return ogTitle;
    }
    // Older publication templates can declare a literal page title,
    // matching description and explicit published day, without OG.
    // Require the exact title-prefix delimiter and an independent local
    // visible heading before using this only as compatibility evidence.
    if(sawOgTitle&&ogTitle.length&&ogTitle!=description)return null;
    return sawTitle && sawDescription && sawDate && description.length &&
        titleWithSuffix(title,description) ? description : null;
}

package string duplicateVisibleHeading(const ref HtmlTree source,
        const ref SemanticAnalysis facts,size_t heading) pure {
    const end=facts.nodes[heading].subtreeEnd;
    if(end<=heading || end>source.nodes.length ||
            !titleClaimRoleSafe(source.nodes[heading],true) ||
            facts.nodes[heading].has(SemanticNodeFlag.hidden) ||
            !facts.nodes[heading].visibleTextBytes ||
            facts.nodes[heading].linkTextBytes*2UL>=facts.nodes[heading].visibleTextBytes)return null;
    string text;
    foreach(i;heading+1..end)if(source.nodes[i].kind==HtmlNodeKind.text &&
            !facts.nodes[i].has(SemanticNodeFlag.hidden)){
        for(size_t p=source.nodes[i].parentIndex;p!=heading;){
            if(p<=heading || p>=i || blocked(source,facts,p,none,true) ||
                !titleClaimRoleSafe(source.nodes[p],false) ||
                facts.nodes[p].has(SemanticNodeFlag.articleBody) ||
                responsiveVisibilityAmbiguity(source.nodes[p]))return null;
            auto next=source.nodes[p].parentIndex;if(next>=p)return null;p=next;
        }
        if(text.length+source.nodes[i].text.length>4096)return null;
        text~=source.nodes[i].text;
    }
    return normalizedTitle(text);
}

private bool uniqueLocalDuplicateHeadline(const ref HtmlTree source,
        const ref SemanticAnalysis facts,size_t root,string title) pure {
    size_t matches;
    foreach(i,ref const n;source.nodes){
        if(n.name!="h1" && n.name!="h2")continue;
        if(!closeTitleContext(source,facts,root,i))continue;
        bool safePath=true;
        for(size_t p=source.nodes[i].parentIndex;p!=none;){
            if(!titleClaimRoleSafe(source.nodes[p],false) || responsiveVisibilityAmbiguity(source.nodes[p])){
                safePath=false;break;
            }
            const next=source.nodes[p].parentIndex;
            if(next!=none&&next>=p){safePath=false;break;}
            p=next;
        }
        if(!safePath)continue;
        auto text=duplicateVisibleHeading(source,facts,i);
        if(text!=title)continue;
        if(++matches>1)return false;
    }
    return matches==1;
}

private bool duplicatePathSafe(const ref HtmlTree source,const ref SemanticAnalysis facts,
        size_t root,bool allowFormAncestor) pure {
    for(size_t p=root;p!=none;){
        if(blocked(source,facts,p,none,false,allowFormAncestor && p!=root) ||
                facts.nodes[p].has(SemanticNodeFlag.articleBody) ||
                responsiveVisibilityAmbiguity(source.nodes[p]) ||
                attribute(source.nodes[p],"itemprop").length ||
                attribute(source.nodes[p],"property").length ||
                attribute(source.nodes[p],"typeof").length ||
                attribute(source.nodes[p],"about").length ||
                attribute(source.nodes[p],"resource").length ||
                hasToken(attribute(source.nodes[p],"role"),"form"))return false;
        auto next=source.nodes[p].parentIndex;if(next!=none&&next>=p)return false;p=next;
    }
    return true;
}

private bool duplicateBodySafe(const ref HtmlTree source,const ref SemanticAnalysis facts,
        size_t root,const ref SelectedContentWithSourceNodes map) pure {
    if(!map.sourceNodes.length || map.sourceNodes[0]!=root)return false;
    const end=facts.nodes[root].subtreeEnd;
    size_t units,links,paragraphs;
    auto language=nearestLanguage(source,root);
    foreach(j,i;map.sourceNodes){
        if(i<root||i>=end||(j&&i<=map.sourceNodes[j-1]))return false;
        if(rendererHiddenPath(source,i,root))continue;
        if(blocked(source,facts,i,none) || facts.nodes[i].has(SemanticNodeFlag.articleBody) ||
            hasToken(attribute(source.nodes[i],"role"),"form") ||
            ambiguousLanguage(source,i,language,false) ||
            (facts.nodes[i].visibleTextBytes>=80&&responsiveVisibilityAmbiguity(source.nodes[i])))
            return false;
        if(source.nodes[i].name=="p" && facts.nodes[i].visibleTextBytes)++paragraphs;
        if(source.nodes[i].kind==HtmlNodeKind.text){
            const n=unicodeUnits(source.nodes[i].text);units+=n;
            if(facts.nodes[i].has(SemanticNodeFlag.inLink))links+=n;
        }
    }
    return paragraphs>=2 && units>=200 && links*5<=units;
}

/// Separate opt-in for an otherwise unselected exact two-body tie. Both
/// retained trees must be byte/attribute/structure equivalent. One and
/// only one noninteractive source path with a local headline matching
/// explicit document publication metadata may carry the unclassified
/// projection. A second identical body inside a generic form may witness
/// equivalence but cannot lend title/owner metadata; do not choose it.
/// No prior selected content is replaced; no CSS visibility is guessed,
/// no body is merged, and no source article identity is asserted.
package SemanticRegion selectEquivalentEditorialTieFromFacts(const ref HtmlTree source,
        const ref SemanticAnalysis facts,MainContentStatus priorStatus,
        scope const(MainContentCandidate)[] candidates,bool candidatesOverflow,
        scope const(size_t)[] excludedRoots=null) pure {
    const n=source.nodes.length;
    if(priorStatus!=MainContentStatus.abstainedTie || excludedRoots.length ||
        !facts.valid || !n || n>maxNodes || facts.nodes.length!=n || candidates.length<2)
        return SemanticRegion.init;
    if(candidates[0].score!=candidates[1].score ||
        (candidates.length>2&&candidates[2].score==candidates[0].score) ||
        (candidatesOverflow&&candidates[$-1].score==candidates[0].score))
        return SemanticRegion.init;
    const left=candidates[0].node,right=candidates[1].node;
    if(left>=n||right>=n||left==right ||
        (left<right && right<facts.nodes[left].subtreeEnd) ||
        (right<left && left<facts.nodes[right].subtreeEnd))return SemanticRegion.init;
    foreach(root;[left,right]){
        if(source.nodes[root].name!="div" && source.nodes[root].name!="section")return SemanticRegion.init;
        if(!duplicatePathSafe(source,facts,root,true))return SemanticRegion.init;
    }
    if(!identicalSourceBody(source,facts,left,right))return SemanticRegion.init;
    auto title=duplicatePublicationTitle(source,facts);
    if(!title.length)return SemanticRegion.init;
    bool leftCarrier=duplicatePathSafe(source,facts,left,false) &&
        uniqueLocalDuplicateHeadline(source,facts,left,title);
    bool rightCarrier=duplicatePathSafe(source,facts,right,false) &&
        uniqueLocalDuplicateHeadline(source,facts,right,title);
    if(leftCarrier==rightCarrier)return SemanticRegion.init;
    auto a=selectedContentTreeWithSourceNodes(source,left);
    auto b=selectedContentTreeWithSourceNodes(source,right);
    if(!duplicateBodySafe(source,facts,left,a) || !duplicateBodySafe(source,facts,right,b) ||
        !equalMappedBody(a,b))return SemanticRegion.init;
    auto chosen=leftCarrier?a:b;
    SemanticRegion output;
    output.kind=SemanticRegionKind.other;
    output.compatibilityFallback=true;
    output.sourceRoot=leftCarrier?left:right;
    output.tree=chosen.tree;
    output.sourceNodes=chosen.sourceNodes;
    return output;
}

private bool listPathSafe(const ref HtmlTree source,const ref SemanticAnalysis facts,
        size_t root) pure {
    for(size_t p=root;p!=none;){
        const next=source.nodes[p].parentIndex;
        const bool outerForm=source.nodes[p].name=="form" && next<p &&
            source.nodes[next].name=="body";
        if(blocked(source,facts,p,none,false,outerForm) ||
           facts.nodes[p].has(SemanticNodeFlag.articleBody) ||
           responsiveVisibilityAmbiguity(source.nodes[p]) ||
           !titleClaimRoleSafe(source.nodes[p], p==root &&
               (source.nodes[p].name=="h1"||source.nodes[p].name=="h2"||
                source.nodes[p].name=="h3"||source.nodes[p].name=="h4")))return false;
        if(next!=none && next>=p)return false;
        p=next;
    }
    return true;
}

private bool localListPublicationWitness(const ref HtmlTree source,
        const ref SemanticAnalysis facts,size_t root) pure {
    // Article type + exact heading corroborate the page's content, but
    // neither may broaden the native list or create ownership authority.
    // Count single explicit, non-conflicting head declarations only.
    string title;bool declared,sawTitle;
    foreach(i,ref const n;source.nodes){
        if(n.name!="meta" || !inDocumentHead(source,i))continue;
        const prop=attribute(n,"property");
        if(asciiEqual(prop,"og:type")){
            if(declared||!publicationMetaRoleSafe(n,true)||!asciiEqual(attribute(n,"content"),"article"))return false;
            declared=true;
        }else if(asciiEqual(prop,"og:title")){
            if(sawTitle||!publicationMetaRoleSafe(n,true))return false;
            sawTitle=true;title=normalizedTitle(attribute(n,"content"));
        }
    }
    if(!declared||!sawTitle||!title.length)return false;
    size_t witness=none;
    foreach(i,ref const n;source.nodes){
        if(n.name!="h1"&&n.name!="h2"&&n.name!="h3"&&n.name!="h4")continue;
        if(duplicateVisibleHeading(source,facts,i)!=title)continue;
        if(witness!=none||!listPathSafe(source,facts,i))return false;
        witness=i;
    }
    if(witness==none||witness>=root)return false;
    // Bounded generic nesting: the heading and list must share a local
    // ancestor, not merely be on the same page. Never use body/form as LCA.
    size_t depth;
    for(size_t p=root;p!=none&&depth<=16;++depth){
        const tag=source.nodes[p].name;
        if(tag=="body"||tag=="html"||tag=="form"||tag=="head")return false;
        if(p<witness&&witness<facts.nodes[p].subtreeEnd){
            size_t distance;
            for(size_t q=witness;q!=p;){
                const next=source.nodes[q].parentIndex;
                if(next>=q||++distance>16)return false;
                q=next;
            }
            return true;
        }
        const next=source.nodes[p].parentIndex;
        if(next>=p)return false;
        p=next;
    }
    return false;
}

/// Experimental structural closure of a selected direct native list item.
/// Native OL/UL membership proves only list structure, not article ownership.
/// Do not broaden a listing into surrounding generic wrappers or select an
/// independently typed/interactive sibling. A body-level form is permitted
/// solely as an outer document wrapper; local form scopes remain barriers.
package SemanticRegion completeSelectedNativeListFromFacts(const ref HtmlTree source,
        const ref SemanticAnalysis facts, MainContentStatus priorStatus,size_t priorRoot,
        scope const(size_t)[] excludedRoots=null) pure {
    const n=source.nodes.length;
    if(priorStatus!=MainContentStatus.selected || excludedRoots.length ||
        !facts.valid || n>maxNodes || facts.nodes.length!=n || priorRoot>=n ||
        source.nodes[priorRoot].name!="li")return SemanticRegion.init;
    const root=source.nodes[priorRoot].parentIndex;
    if(root>=priorRoot || (source.nodes[root].name!="ol" && source.nodes[root].name!="ul"))
        return SemanticRegion.init;
    if(!listPathSafe(source,facts,root)||!localListPublicationWitness(source,facts,root))
        return SemanticRegion.init;
    const end=facts.nodes[root].subtreeEnd;
    if(end<=root || end>n)return SemanticRegion.init;
    auto retained=selectedContentTreeWithSourceNodes(source,root);
    const auto prior=selectedContentTreeWithSourceNodes(source,priorRoot);
    if(!retained.sourceNodes.length || retained.sourceNodes[0]!=root ||
       !prior.sourceNodes.length || prior.sourceNodes[0]!=priorRoot)return SemanticRegion.init;
    auto mask=new bool[end-root];
    foreach(i;retained.sourceNodes){
        if(i<root||i>=end)return SemanticRegion.init;
        mask[i-root]=true;
    }
    foreach(i;prior.sourceNodes)
        if(i<root||i>=end||!mask[i-root])return SemanticRegion.init;
    size_t count,total,priorUnits;
    const language=nearestLanguage(source,root);
    for(size_t i=root+1;i<end;){
        const stop=facts.nodes[i].subtreeEnd;
        if(stop<=i||stop>end||source.nodes[i].parentIndex!=root)return SemanticRegion.init;
        if(source.nodes[i].kind==HtmlNodeKind.text && !unicodeUnits(source.nodes[i].text)){
            i=stop;continue;
        }
        if(source.nodes[i].name!="li" || !mask[i-root])return SemanticRegion.init;
        size_t units,links;
        foreach(j;i..stop){
            const ref node=source.nodes[j];
            if(blocked(source,facts,j,none) || responsiveVisibilityAmbiguity(node) ||
                facts.nodes[j].has(SemanticNodeFlag.articleBody) ||
                attribute(node,"role").length || ambiguousLanguage(source,j,language,false))
                return SemanticRegion.init;
            if(node.kind!=HtmlNodeKind.text){
                // Allow only transparent phrasing/semantic inline nodes in
                // a native item. Rich cards, nested sections, headings and
                // embedded media are a different evidence problem.
                if(node.kind==HtmlNodeKind.element && j!=i){
                    bool phrasing;
                    foreach(tag;["a","abbr","b","bdi","bdo","br","cite","code",
                            "em","i","mark","q","s","small","span","strong","sub","sup","u"])
                        phrasing|=node.name==tag;
                    if(!phrasing)return SemanticRegion.init;
                }
                continue;
            }
            const u=unicodeUnits(node.text);
            if(u&&!mask[j-root])return SemanticRegion.init;
            units+=u;
            if(facts.nodes[j].has(SemanticNodeFlag.inLink))links+=u;
        }
        // Navigation, indexes and short menu choices cannot supply evidence.
        if(units<40 || links*10>units)return SemanticRegion.init;
        if(i==priorRoot)priorUnits=units;
        ++count;total+=units;i=stop;
    }
    if(count<2 || !priorUnits || total<2*priorUnits)return SemanticRegion.init;
    SemanticRegion result;
    result.kind=SemanticRegionKind.other;
    result.compatibilityFallback=true;
    result.sourceRoot=root;
    result.tree=retained.tree;
    result.sourceNodes=retained.sourceNodes;
    return result;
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

unittest {
    import effects.html_tree : parseHtml;
    import effects.html_main_content_markdown : extractMainContentMarkdown;
    import effects.html_markdown : renderMarkdownFrom;
    import std.algorithm.searching : canFind;
    enum title="Municipal infrastructure review";
    enum head="<title>"~title~" _ Public Record</title><meta name='description' content='"~title~"'>"~
        "<meta name='publishdate' content='2026-12-05'>";
    enum first="First, the independent engineering team presented the preliminary cost estimates to residents. "~
        "The minutes contain the detailed schedule and the date for a follow-up public hearing. "~
        "The report is available for review at the local archive.";
    enum second="Second, residents asked how the proposed repairs would affect the surrounding neighborhood. "~
        "The committee will discuss traffic access, school schedules and the timetable for public updates. "~
        "Additional observations will be recorded in the next engineering inspection.";
    enum body="<div class='document-copy'><p>"~first~"</p><p>"~second~"</p></div>";
    enum formOpen="<div><form method='post' action='/print'><h1>"~title~"</h1>";
    enum formClose="<textarea name='request'></textarea></form></div>";
    enum safeOpen="<section><h2>"~title~"</h2>";
    enum safeClose="</section>";
    string page(string metadata,string leftOpen,string leftBody,string leftClose,
            string rightOpen,string rightBody,string rightClose) {
        return "<html lang='en'><head>"~metadata~"</head><body>"~
            leftOpen~leftBody~leftClose~rightOpen~rightBody~rightClose~"</body></html>";
    }
    auto good=parseHtml(cast(const(ubyte)[])page(head,formOpen,body,formClose,safeOpen,body,safeClose));
    assert(good.isParsed);
    auto facts=analyzeSemanticHtml(good.tree);
    auto prior=extractMainContentMarkdown(good.tree);
    assert(prior.status==MainContentStatus.abstainedTie,"actual legacy duplicate tie must be reproduced");
    auto recovered=selectEquivalentEditorialTieFromFacts(good.tree,facts,prior.status,
        prior.candidates,prior.candidatesOverflow);
    assert(recovered.sourceNodes.length && recovered.kind==SemanticRegionKind.other &&
        recovered.compatibilityFallback);
    foreach(p;recovered.sourceNodes)
        assert(good.tree.nodes[p].name!="form" && good.tree.nodes[p].name!="textarea");
    foreach(i,ref const n;recovered.tree.nodes) {
        const src=recovered.sourceNodes[i];
        assert(n.kind==good.tree.nodes[src].kind && n.name==good.tree.nodes[src].name &&
            n.text==good.tree.nodes[src].text && n.attributes==good.tree.nodes[src].attributes);
        if(i)assert(recovered.sourceNodes[n.parentIndex]==good.tree.nodes[src].parentIndex);
        else assert(src==recovered.sourceRoot && n.parentIndex==size_t.max);
    }
    auto outp=renderMarkdownFrom(recovered.tree,0);
    assert(outp.canFind("First,") && outp.canFind("Second,") && !outp.canFind(title));
    enum zhTitle="社区道路工程进度公告";
    enum zhHead="<title>"~zhTitle~" _ 公开资料</title><meta name='description' content='"~zhTitle~"'>"~
        "<meta name='publishdate' content='2026-12-05'>";
    enum zhFirst="市民代表在公开会议上讨论道路工程进度，工程团队公布阶段性检查记录和后续工作安排。"~
        "详细资料将在公共档案室开放查询，居民可以提出书面意见并了解下一次会议的具体时间。";
    enum zhSecond="有关部门将继续记录现场测量结果，并在完成临时设施设置后更新交通组织方案。"~
        "公共会议记录明确列出了各项工程的职责、审查程序与预计完成时间，后续报告会向社区公开。";
    enum zhBody="<div><p>"~zhFirst~zhFirst~"</p><p>"~zhSecond~zhSecond~"</p></div>";
    auto translated=parseHtml(cast(const(ubyte)[])("<html lang='zh'><head>"~zhHead~
        "</head><body><form method='post' action='/print'><h1>"~zhTitle~"</h1>"~
        zhBody~"</form><section><h2>"~zhTitle~"</h2>"~zhBody~"</section></body></html>"));
    assert(translated.isParsed);
    auto zf=analyzeSemanticHtml(translated.tree);auto zp=extractMainContentMarkdown(translated.tree);
    assert(zp.status==MainContentStatus.abstainedTie);
    auto zr=selectEquivalentEditorialTieFromFacts(translated.tree,zf,zp.status,zp.candidates,zp.candidatesOverflow);
    assert(zr.sourceNodes.length && renderMarkdownFrom(zr.tree,0).canFind(zhSecond));
    assert(!selectEquivalentEditorialTieFromFacts(good.tree,facts,MainContentStatus.selected,
        prior.candidates,prior.candidatesOverflow).sourceNodes.length);
    assert(!selectEquivalentEditorialTieFromFacts(good.tree,facts,prior.status,
        prior.candidates,prior.candidatesOverflow,[prior.candidates[0].node]).sourceNodes.length);
    // Exact equivalent bodies cannot borrow identity from separate semantic
    // article scopes, dialogs, Product or reader contexts.
    foreach(bad;[
        page("<meta property='og:type' content='article'><meta property='og:title' http-equiv='refresh' content='"~title~"'>",
            formOpen,body,formClose,safeOpen,body,safeClose),
        page(head,formOpen,body,formClose,"<section><h2 property='article:published_time'>"~title~"</h2>",body,safeClose),
        page(head,formOpen,body,formClose,"<section><h2><span typeof='Person'>"~title~"</span></h2>",body,safeClose),
        page(head,formOpen,body,formClose,"<div class='d-none d-md-block'>"~safeOpen,body,safeClose~"</div>"),
        page(head,formOpen,body,formClose,"<section><h2 itemprop='author'>"~title~"</h2>",body,safeClose),
        page("<meta property='og:type' content='article'><meta property='og:title' itemprop='author' content='"~title~"'>",
            formOpen,body,formClose,safeOpen,body,safeClose),
        page(head,"<article><h1>"~title~"</h1>",body,"</article>",safeOpen,body,safeClose),
        page(head,"<dialog open><h1>"~title~"</h1>",body,"</dialog>",safeOpen,body,safeClose),
        page(head,"<div itemscope itemtype='https://schema.org/Product'><h1>"~title~"</h1>",
             body,"</div>",safeOpen,body,safeClose),
        page(head,formOpen,body,formClose,"<section><h2><span role='toolbar'>"~title~"</span></h2>",body,safeClose),
        page(head,formOpen,body,formClose,"<section><h2><span itemscope itemtype='https://schema.org/Product'>"~title~"</span></h2>",body,safeClose),
        page(head,"<section><h1>"~title~"</h1>",body,"</section>",safeOpen,body,safeClose),
        page("<title>"~title~"</title><meta name='description' content='"~title~"'>",
             formOpen,body,formClose,safeOpen,body,safeClose),
        page("<title>"~title~"</title><meta name='description' content='"~title~"'><meta name='publishdate' content='2026-02-30'>",
             formOpen,body,formClose,safeOpen,body,safeClose),
        page(head~"<meta property='og:title' content='Other title'>",formOpen,body,formClose,safeOpen,body,safeClose),
        page(head~"<meta name='description' content='"~title~"'>",formOpen,body,formClose,safeOpen,body,safeClose),
        page(head,formOpen,body,formClose,safeOpen~body,body,safeClose),
        page(head,formOpen,body,formClose,safeOpen,"<div class='document-copy'><p>"~
             first~"</p><p>"~second[0..$-1]~"!</p></div>",safeClose),
        page(head,formOpen,"<div class='document-copy'><p>"~first~"</p><p>"~second~
             "</p><nav>Other A</nav></div>",formClose,safeOpen,
             "<div class='document-copy'><p>"~first~"</p><p>"~second~
             "</p><nav>Other B</nav></div>",safeClose),
        page(head,formOpen,body,formClose,safeOpen,
             "<div class='document-copy'><p>"~first~"</p><p><a href='/other'>"~second~"</a></p></div>",safeClose)]){
        auto invalid=parseHtml(cast(const(ubyte)[])bad);
        assert(invalid.isParsed);
        auto fs=analyzeSemanticHtml(invalid.tree);auto base=extractMainContentMarkdown(invalid.tree);
        assert(!selectEquivalentEditorialTieFromFacts(invalid.tree,fs,base.status,
            base.candidates,base.candidatesOverflow).sourceNodes.length);
    }
}

unittest {
    import effects.html_tree : parseHtml;
    import effects.html_main_content_markdown : extractMainContentMarkdown;
    import effects.html_markdown : renderMarkdownFrom;
    import std.algorithm.searching : canFind;
    enum title="社区道路工程进度公告";
    enum first="市民代表在公开会议上讨论道路工程进度，工程团队公布阶段性检查记录和后续工作安排。";
    enum second="有关部门将继续记录现场测量结果，并在完成临时设施设置后更新交通组织方案。";
    enum third="公共会议记录明确列出了各项工程的职责、审查程序与预计完成时间，后续报告会向社区公开。";
    enum head="<meta property='og:type' content='article'><meta property='og:title' content='"~title~"'>";
    enum l1="<li>"~first~first~first~"</li>";
    enum l2="<li>"~second~second~second~"</li>";
    enum l3="<li>"~third~third~"</li>";
    enum list="<ol>"~l1~l2~l3~"</ol>";
    string page(string meta,string heading,string body){
        return "<html lang='zh'><head>"~meta~"</head><body><form>"~
            "<div>"~heading~"<div><p><span>"~body~"</span></p></div></div></form></body></html>";
    }
    enum h="<h3>"~title~"</h3>";
    auto good=parseHtml(cast(const(ubyte)[])page(head,h,list));
    assert(good.isParsed);
    auto facts=analyzeSemanticHtml(good.tree);
    auto old=extractMainContentMarkdown(good.tree);
    assert(old.status==MainContentStatus.selected && good.tree.nodes[old.node].name=="li");
    assert(!old.markdown.canFind(second) || !old.markdown.canFind(third));
    auto now=completeSelectedNativeListFromFacts(good.tree,facts,old.status,old.node);
    assert(now.kind==SemanticRegionKind.other && now.compatibilityFallback &&
        good.tree.nodes[now.sourceRoot].name=="ol");
    auto rendered=renderMarkdownFrom(now.tree,0);
    assert(rendered.canFind(first)&&rendered.canFind(second)&&rendered.canFind(third));
    foreach(i,ref const n;now.tree.nodes){
        auto src=now.sourceNodes[i];
        assert(n.kind==good.tree.nodes[src].kind&&n.text==good.tree.nodes[src].text&&
            n.name==good.tree.nodes[src].name&&n.attributes==good.tree.nodes[src].attributes);
        if(i)assert(now.sourceNodes[n.parentIndex]==good.tree.nodes[src].parentIndex);
        else assert(src==now.sourceRoot&&n.parentIndex==size_t.max);
    }
    assert(!completeSelectedNativeListFromFacts(good.tree,facts,old.status,old.node,[old.node]).sourceNodes.length);
    foreach(bad;[
        page("<meta property='og:type' content='article'><meta property='og:title' itemprop='author' content='"~title~"'>",h,list),
        page("<meta property='og:type' content='article'><meta property='og:title' http-equiv='refresh' content='"~title~"'>",h,list),
        page(head,"<h3 property='article:published_time'>"~title~"</h3>",list),
        page(head,"<h3><span typeof='Person'>"~title~"</span></h3>",list),
        page(head,"<h3 itemprop='author'>"~title~"</h3>",list),
        page(head,"<h3><span itemprop='author'>"~title~"</span></h3>",list),
        page("",h,list),
        page(head,"<h3>Other title</h3>",list),
        page(head,h~h,list),
        page(head,"<h3><span role='toolbar'>"~title~"</span></h3>",list),
        page(head,"<div itemscope itemtype='https://schema.org/Product'>"~h~"</div>",list),
        page(head,"<dialog open>"~h~"</dialog>",list),
        page(head,h,"<ol>"~l1~"<li role='menuitem'>"~second~second~second~"</li>"~l3~"</ol>"),
        page(head,h,"<ol>"~l1~"<li><h4>Independent card</h4>"~second~second~second~"</li>"~l3~"</ol>"),
        page(head,h,"<ol>"~l1~"<li><a href='/other'>"~second~second~second~"</a></li>"~l3~"</ol>"),
        page(head,h,"<ol>"~l1~"<li hidden>"~second~second~second~"</li>"~l3~"</ol>"),
        page(head,h,"<ol>"~l1~"<li class='d-none d-md-block'>"~second~second~second~"</li>"~l3~"</ol>"),
        page(head,h,"<ol>"~l1~"<li><input value='control'>"~second~second~second~"</li>"~l3~"</ol>"),
        page(head,h,"<ol>"~l1~"<li>Brief menu</li>"~l3~"</ol>"),
        page(head,h,"<div role='feed'>"~list~"</div>"),
        page(head,h,"<article>"~list~"</article>"),
        page(head,h,"<dialog open>"~list~"</dialog>"),
        "<html><head>"~head~"</head><body>"~h~list~"</body></html>"]){
        auto parsed=parseHtml(cast(const(ubyte)[])bad);
        assert(parsed.isParsed);
        auto f=analyzeSemanticHtml(parsed.tree);auto p=extractMainContentMarkdown(parsed.tree);
        assert(!completeSelectedNativeListFromFacts(parsed.tree,f,p.status,p.node).sourceNodes.length);
    }
}
