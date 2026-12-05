// Research-only paired article projections. Exact source provenance required
// before model evidence can influence ordinary single-article output.
module classifier_ablation_probe;
import effects.html_tree : parseHtml, defaultExtractHtmlBytes, HtmlNodeKind, HtmlTree, HtmlNode;
import effects.html_semantic_features : analyzeSemanticHtml, SemanticAnalysis, semanticNoNode, SemanticNodeFlag;
import effects.html_semantic_classifier : classifySemanticPage;
import effects.html_semantic_blocks : extractSemanticBlocks, renderSemanticPlainText,
    SemanticExtraction, SemanticRegionKind, SemanticOutputLimit;
import effects.html_main_content : extractMainContent, MainContentStatus, selectedContentTreeWithSourceNodes;
import std.json : JSONValue;
import std.stdio : writeln, File;

bool safeTieBreak(const ref HtmlTree source, const ref SemanticAnalysis analysis,
                  const ref SemanticExtraction result, size_t articleIndex, size_t legacyOrigin,
                  const size_t[] legacyNodes) pure {
    if (result.discussionEvidence || result.limitExceeded || result.regions.length != 1 ||
        articleIndex != 0 || result.regions[0].kind != SemanticRegionKind.article ||
        result.regions[0].compatibilityFallback || legacyOrigin >= source.nodes.length ||
        !legacyNodes.length) return false;
    auto owned = new bool[source.nodes.length];
    foreach (origin; result.regions[0].sourceNodes) {
        if (origin >= owned.length) return false;
        owned[origin] = true;
    }
    if (!owned[legacyOrigin]) return false;
    size_t retainedText;
    foreach (origin; legacyNodes) {
        if (origin >= owned.length) return false;
        const ref f = analysis.nodes[origin];
        // Reject any explicit foreign scope, even before visible-text test.
        if (f.nearestDiscussion != semanticNoNode || f.nearestReply != semanticNoNode)
            return false;
        if (source.nodes[origin].kind != HtmlNodeKind.text || !f.visibleTextBytes)
            continue;
        if (!owned[origin]) return false;
        ++retainedText;
    }
    return retainedText != 0;
}

HtmlTree visibleLegacyTree(const ref HtmlTree tree, const size_t[] sourceNodes,
                           const ref SemanticAnalysis analysis) pure {
    HtmlTree result;
    auto remap = new size_t[tree.nodes.length];
    remap[] = size_t.max;
    foreach (i, ref const old; tree.nodes) {
        const origin = sourceNodes[i];
        if (analysis.nodes[origin].has(SemanticNodeFlag.hidden)) continue;
        auto n = HtmlNode(old.kind, old.parentIndex, old.name, old.text, old.attributes.dup);
        if (old.parentIndex != size_t.max) {
            if (remap[old.parentIndex] == size_t.max) continue;
            n.parentIndex = remap[old.parentIndex];
        }
        remap[i] = result.nodes.length;
        result.nodes ~= n;
    }
    return result;
}

void main(string[] args) {
    auto buffer = new ubyte[defaultExtractHtmlBytes + 1];
    foreach (path; args[1 .. $]) {
        string status = "parse_failed", unconditioned, conditioned, reason = "unavailable";
        int primary = -1;
        bool eligible, changed;
        try {
            auto file = File(path, "rb");
            auto parsed = parseHtml(file.rawRead(buffer), "UTF-8", path, defaultExtractHtmlBytes);
            if (parsed.isParsed) {
                auto analysis = analyzeSemanticHtml(parsed.tree);
                if (!analysis.valid) status = "invalid_tree";
                else {
                    auto model = classifySemanticPage(analysis.page);
                    primary = model.primary;
                    auto result = extractSemanticBlocks(parsed.tree, analysis);
                    status = result.limitExceeded ? "limit" : "no_article";
                    size_t articleIndex = size_t.max;
                    foreach (i, ref region; result.regions) {
                        if (region.kind != SemanticRegionKind.article && !region.compatibilityFallback) continue;
                        unconditioned = renderSemanticPlainText(region.tree);
                        status = region.compatibilityFallback ? "safe_compatibility" : "article";
                        articleIndex = i;
                        break;
                    }
                    if (result.abstained && !result.limitExceeded && !result.discussionEvidence) {
                        unconditioned = extractMainContent(parsed.tree, false).text;
                        status = unconditioned.length ? "compatibility" : "abstained";
                    }
                    conditioned = unconditioned;
                    if (status != "article" || result.regions.length != 1 || result.discussionEvidence) {
                        reason = "not_ordinary_article";
                    } else if (primary == 0) {
                        reason = "model_article";
                    } else {
                        // An uncertain/nonarticle model may prefer the prior
                        // safe winner only after exact source ownership proof.
                        try {
                            auto legacy = extractMainContent(parsed.tree, false);
                            if (legacy.status != MainContentStatus.selected ||
                                legacy.node >= parsed.tree.nodes.length) reason = "no_legacy_winner";
                            else {
                                auto selected = selectedContentTreeWithSourceNodes(parsed.tree, legacy.node);
                                if (safeTieBreak(parsed.tree, analysis, result, articleIndex,
                                                 legacy.node, selected.sourceNodes)) {
                                    eligible = true;
                                    // Render only the proven provenance view, not
                                    // any untracked sibling/body expansion text.
                                    auto filtered = visibleLegacyTree(selected.tree, selected.sourceNodes, analysis);
                                    auto candidate = renderSemanticPlainText(filtered);
                                    if (candidate.length) {
                                        conditioned = candidate;
                                        changed = conditioned != unconditioned;
                                        reason = changed ? "legacy_changed" : "legacy_identical";
                                    } else reason = "legacy_empty";
                                } else reason = "ownership_unproven";
                            }
                        } catch (Exception) {
                            conditioned = unconditioned;
                            eligible = changed = false;
                            reason = "candidate_failed";
                        }
                    }
                }
            }
        } catch (SemanticOutputLimit) {
            status = "limit"; unconditioned = conditioned = null;
            eligible = changed = false; reason = "limit";
        } catch (Exception) {
            status = "failed"; unconditioned = conditioned = null;
            eligible = changed = false; reason = "failed";
        }
        writeln(JSONValue(["status":JSONValue(status), "unconditioned":JSONValue(unconditioned),
            "conditioned":JSONValue(conditioned), "reason":JSONValue(reason),
            "primary":JSONValue(primary),"eligible":JSONValue(eligible),
            "changed":JSONValue(changed)]).toString);
    }
}

unittest {
    import effects.html_semantic_blocks : SemanticRegion;
    enum sample = "<main><article><h1>Editorial headline</h1><p>Useful article text.</p>" ~
        "<span hidden>HIDDEN MARKER</span></article><aside>FOREIGN MARKER</aside></main>";
    auto parsed = parseHtml(cast(const(ubyte)[])sample, "UTF-8", "fixture", defaultExtractHtmlBytes);
    assert(parsed.isParsed);
    auto analysis = analyzeSemanticHtml(parsed.tree);
    assert(analysis.valid);
    size_t root = size_t.max, own = size_t.max, foreign = size_t.max;
    foreach (i, ref node; parsed.tree.nodes) {
        if (node.name == "article") root = i;
        if (node.text == "Useful article text.") own = i;
        if (node.text == "FOREIGN MARKER") foreign = i;
    }
    assert(root != size_t.max && own != size_t.max && foreign != size_t.max);
    SemanticExtraction result;
    SemanticRegion region;
    region.kind = SemanticRegionKind.article;
    region.sourceNodes = [root, own];
    result.regions = [region];
    assert(safeTieBreak(parsed.tree, analysis, result, 0, root, [root, own]));
    assert(!safeTieBreak(parsed.tree, analysis, result, 0, root, [root, foreign]));
    result.discussionEvidence = true;
    assert(!safeTieBreak(parsed.tree, analysis, result, 0, root, [root, own]));
    auto legacy = selectedContentTreeWithSourceNodes(parsed.tree, root);
    auto visible = visibleLegacyTree(legacy.tree, legacy.sourceNodes, analysis);
    import std.algorithm.searching : canFind;
    assert(renderSemanticPlainText(visible).canFind("Useful article text."));
    assert(!renderSemanticPlainText(visible).canFind("HIDDEN MARKER"));
}
