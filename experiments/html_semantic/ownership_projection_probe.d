/// Native evidence-only probe. Its raw rows stay in private evaluator memory.
/// The selected path uses the same legacy root and retained node map as the
/// ordinary primary selector; the whole-tree path is only a diagnostic upper
/// bound, never an editorial ownership claim.
module experiments.html_semantic.ownership_projection_probe;
import effects.html_tree : parseHtml, HtmlTree, HtmlNode, HtmlNodeKind, defaultExtractHtmlBytes;
import effects.html_semantic_features : analyzeSemanticHtml, SemanticNodeFlag, SemanticAnalysis;
import effects.html_semantic_blocks : SemanticRegion, SemanticRegionKind;
import effects.html_main_content : extractMainContent, selectedContentTreeWithSourceNodes, MainContentStatus, ExtractionMode;
import effects.html_main_content_markdown : extractMainContentMarkdown;
import effects.html_markdown : MarkdownRenderOptions;
import effects.html_ownership_projection : projectRegionEvidence, ProjectionStatus;
import std.file : read;
import std.stdio : writeln;
import std.json : JSONValue, JSONType, parseJSON;
import std.conv : to;

private SemanticRegion whole(const ref HtmlTree tree, const ref SemanticAnalysis facts) {
    SemanticRegion region;
    region.kind = SemanticRegionKind.other;
    region.compatibilityFallback = true;
    region.sourceRoot = size_t.max;
    foreach (i, ref const n; tree.nodes) if (n.kind == HtmlNodeKind.element && n.name == "html") {
        region.sourceRoot = i; break;
    }
    if (region.sourceRoot == size_t.max) return region;
    size_t[] remap = new size_t[tree.nodes.length]; remap[] = size_t.max;
    for(size_t i = region.sourceRoot; i<facts.nodes[region.sourceRoot].subtreeEnd;) {
        if (facts.nodes[i].has(SemanticNodeFlag.hidden)) { i=facts.nodes[i].subtreeEnd; continue; }
        const ref n=tree.nodes[i];
        auto parent = i == region.sourceRoot ? size_t.max : remap[n.parentIndex];
        remap[i] = region.tree.nodes.length;
        region.tree.nodes ~= HtmlNode(n.kind,parent,n.name,n.text,n.attributes.dup);
        region.sourceNodes ~= i;
        ++i;
    }
    return region;
}

void main(string[] args) {
    foreach (path; args[1..$]) {
        auto parsed = parseHtml(cast(const(ubyte)[])read(path),null,"fixture.html",defaultExtractHtmlBytes);
        JSONValue row = JSONValue(["status":JSONValue("invalid"),"selected":JSONValue(null),
            "whole":JSONValue(null),"markdown":JSONValue("")]);
        if (parsed.isParsed) {
            auto facts = analyzeSemanticHtml(parsed.tree);
            if (facts.valid) {
                auto result = extractMainContent(parsed.tree,true,ExtractionMode.standard,true);
                auto markdown = extractMainContentMarkdown(parsed.tree,MarkdownRenderOptions(
                    gfmHeaderlessTables:true,gfmTableSpans:true,preserveJoinControls:true));
                row["markdown"] = JSONValue(markdown.markdown);
                row["status"] = JSONValue(result.status.to!string);
                if (result.status == MainContentStatus.selected) {
                    SemanticRegion region;
                    region.kind = SemanticRegionKind.other;
                    region.compatibilityFallback = true;
                    region.sourceRoot = result.node;
                    auto mapped = selectedContentTreeWithSourceNodes(parsed.tree,result.node);
                    region.tree = mapped.tree;
                    region.sourceNodes = mapped.sourceNodes;
                    size_t sourceTables, mappedTables, hidden, changed, parentMismatch;
                    foreach (n; parsed.tree.nodes) sourceTables += n.name=="table";
                    foreach(i,src; region.sourceNodes) {
                        const ref a=parsed.tree.nodes[src]; const ref b=region.tree.nodes[i];
                        mappedTables += b.name=="table";
                        hidden += facts.nodes[src].has(SemanticNodeFlag.hidden);
                        changed += a.kind!=b.kind || a.name!=b.name || a.text!=b.text || a.attributes!=b.attributes;
                        parentMismatch += i && (b.parentIndex >= i || region.sourceNodes[b.parentIndex] != a.parentIndex);
                    }
                    row["mapDiagnostics"] = JSONValue(["sourceTables":sourceTables,"mappedTables":mappedTables,
                        "hidden":hidden,"changed":changed,"parentMismatch":parentMismatch]);
                    auto ev = projectRegionEvidence(parsed.tree,region);
                    row["projectionStatus"] = JSONValue(ev.status.to!string);
                    if (ev.status == ProjectionStatus.projected) row["selected"] = parseJSON(ev.json);
                }
                auto diagnostic = whole(parsed.tree,facts);
                auto ev = projectRegionEvidence(parsed.tree,diagnostic);
                row["wholeStatus"] = JSONValue(ev.status.to!string);
                if (ev.status == ProjectionStatus.projected) row["whole"] = parseJSON(ev.json);
            }
        }
        writeln(row.toString);
    }
}
