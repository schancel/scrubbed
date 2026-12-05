// Private offline prototype. Output text is consumed by the evaluator only.
module experiments.html_semantic.owned_editorial_probe;
import effects.html_tree : parseHtml, HtmlTree, HtmlNode, defaultExtractHtmlBytes;
import effects.html_semantic_features : analyzeSemanticHtml;
import effects.html_semantic_blocks : extractDiscussionBlocks;
import effects.html_main_content_markdown : extractMainContentMarkdown;
import effects.html_main_content : sectioningBlockTag;
import effects.html_markdown : renderMarkdownFrom, MarkdownRenderOptions;
import effects.html_owned_regions : selectOwnedEditorialVariant, OwnedEditorialPolicy;
import std.stdio : File, writeln;
import std.json : JSONValue;
import std.exception : enforce;

void main(string[] args) {
    enforce(args.length >= 3, "expected policy and private paths");
    auto mode = args[1];
    bool baseline = mode == "baseline";
    enforce(baseline || mode == "supporting" || mode == "adjacent" || mode == "explicit" || mode == "figure-alt" || mode == "section" || mode == "empty-figure" || mode == "siblings" || mode == "main" || mode == "visible-table", "unknown policy");
    auto policy = mode == "visible-table" ? OwnedEditorialPolicy.visibleTable : mode == "empty-figure" ? OwnedEditorialPolicy.emptyFigure : mode == "siblings" ? OwnedEditorialPolicy.siblingSections : mode == "main" ? OwnedEditorialPolicy.mainLandmark : mode == "figure-alt" ? OwnedEditorialPolicy.figureAlt : mode == "section" ? OwnedEditorialPolicy.anchoredSection : mode == "explicit" ? OwnedEditorialPolicy.explicitBodies : mode == "adjacent" ?
        OwnedEditorialPolicy.adjacentProse : OwnedEditorialPolicy.supporting;
    auto buffer = new ubyte[defaultExtractHtmlBytes + 1];
    foreach (path; args[2 .. $]) {
        auto file = File(path, "rb");
        auto raw = file.rawRead(buffer);
        auto parsed = parseHtml(raw, "UTF-8", "private", defaultExtractHtmlBytes);
        string text;
        bool chosen;
        string reason;
        size_t regions;
        if (parsed.isParsed) {
            auto facts = analyzeSemanticHtml(parsed.tree);
            auto discussions = extractDiscussionBlocks(parsed.tree, facts);
            if (facts.valid && !discussions.limitExceeded) {
                size_t[] excluded;
                foreach (ref region; discussions.regions) excluded ~= region.sourceRoot;
                if (!baseline) {
                    auto candidate = selectOwnedEditorialVariant(parsed.tree, facts, excluded, false, policy);
                    reason = candidate.reason;
                    if (candidate.selected) {
                        auto tree = candidate.region.tree;
                        foreach (ref node; tree.nodes) if (sectioningBlockTag(node.name)) node.name = "div";
                        text = renderMarkdownFrom(tree, 0);
                        chosen = true;
                        regions = candidate.regionRoots.length;
                    }
                }
                if (!chosen) {
                    if (excluded.length) {
                        HtmlTree projection;
                        auto remap = new size_t[parsed.tree.nodes.length];
                        size_t at;
                        for (size_t i; i < parsed.tree.nodes.length;) {
                            if (at < excluded.length && excluded[at] == i) { i = facts.nodes[i].subtreeEnd; ++at; continue; }
                            const ref node = parsed.tree.nodes[i];
                            remap[i] = projection.nodes.length;
                            projection.nodes ~= HtmlNode(node.kind, node.parentIndex == size_t.max ? size_t.max : remap[node.parentIndex],
                                node.name, node.text, node.attributes.dup);
                            ++i;
                        }
                        projection.observedBytes = parsed.tree.observedBytes;
                        text = extractMainContentMarkdown(projection).markdown;
                    } else text = extractMainContentMarkdown(parsed.tree).markdown;
                }
            }
        }
        JSONValue result = JSONValue.emptyObject;
        result["text"] = JSONValue(text);
        result["selected"] = JSONValue(chosen);
        result["reason"] = JSONValue(reason);
        result["regions"] = JSONValue(regions);
        writeln(result.toString);
    }
}
