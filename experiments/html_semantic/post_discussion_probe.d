// Offline native discussion graph experiment. The `--quality` mode prints
// private source-derived text; consume only through aggregate evaluator.
module experiments.html_semantic.post_discussion_probe;
import effects.html_tree : parseHtml, defaultExtractHtmlBytes;
import effects.html_semantic_features : analyzeSemanticHtml;
import effects.html_semantic_blocks : extractDiscussionBlocks, SemanticRegionKind;
import effects.html_discussion_graph;
import effects.html_markdown : renderMarkdown;
import std.json : JSONValue;
import std.stdio : File, writeln;
import std.conv : to;

void main(string[] args) {
    bool additional = args.length > 1 && args[1]=="--additional-quality";
    bool architecture = additional || (args.length > 1 && args[1] == "--architecture-quality");
    bool explicitBody = architecture || (args.length > 1 && args[1] == "--graph-quality");
    bool quality = explicitBody || (args.length > 1 && args[1] == "--quality");
    auto buffer = new ubyte[defaultExtractHtmlBytes+1];
    foreach (path; args[quality ? 2 : 1 .. $]) {
        auto file = File(path,"rb");
        auto parsed = parseHtml(file.rawRead(buffer),"UTF-8",path,defaultExtractHtmlBytes);
        size_t regions, replies, validGraphs, withId, posted, modified, conflicts, explicitParent, structuralParent, ownedNodes, bodyBytes, explicitBodies, outsideBytes;
        JSONValue[] documents;
        if (parsed.isParsed) {
            auto facts = analyzeSemanticHtml(parsed.tree);
            auto split = architecture ? extractGeneralizedDiscussionBlocks(parsed.tree,additional) : extractDiscussionBlocks(parsed.tree, facts);
            foreach (ref const region; split.regions) {
                if (region.kind != SemanticRegionKind.discussion && region.kind != SemanticRegionKind.forum) continue;
                ++regions;
                auto graph = buildDiscussionGraph(parsed.tree,region.sourceRoot,architecture,architecture,additional);
                if (!graph.valid) continue;
                ++validGraphs;
                JSONValue[] posts;
                foreach (ref const v; graph.vertices) {
                    ++replies;
                    withId += v.sourceId.length != 0;
                    posted += v.posted.state == DiscussionFieldState.present;
                    modified += v.modified.state == DiscussionFieldState.present;
                    conflicts += v.modified.state == DiscussionFieldState.conflicting;
                    explicitParent += v.parentEvidence == DiscussionParentEvidence.explicitId;
                    structuralParent += v.parentEvidence == DiscussionParentEvidence.retainedStructure;
                    ownedNodes += v.ownedNodes.length;
                    bodyBytes += v.body.length;
                    explicitBodies += v.explicitBody.length != 0;
                    outsideBytes += v.outsideBodyText.length;
                    if (!quality) continue;
                    JSONValue reply = JSONValue.emptyObject;
                    reply["id"] = JSONValue(v.sourceRoot);
                    reply["parent_id"] = v.parentOrdinal == discussionNoSource ? JSONValue(null) : JSONValue(graph.vertices[v.parentOrdinal].sourceRoot);
                    reply["author"] = JSONValue(v.author.value);
                    reply["timestamp"] = JSONValue(v.posted.value);
                    reply["modified"] = JSONValue(v.modified.value);
                    reply["text"] = JSONValue(explicitBody && v.explicitBody.length ? v.explicitBody : v.body);
                    posts ~= reply;
                }
                if (quality) {
                    JSONValue doc = JSONValue.emptyObject;
                    doc["type"] = JSONValue(region.kind.to!string);
                    doc["text"] = JSONValue(renderMarkdown(region.tree));
                    doc["text_format"] = JSONValue("markdown");
                    doc["replies"] = JSONValue(posts);
                    documents ~= doc;
                }
            }
        }
        JSONValue result = JSONValue.emptyObject;
        result["parse"] = JSONValue(parsed.isParsed);
        result["regions"] = JSONValue(regions);
        result["graphs"] = JSONValue(validGraphs);
        result["replies"] = JSONValue(replies);
        result["uniqueSourceId"] = JSONValue(withId);
        result["posted"] = JSONValue(posted);
        result["modified"] = JSONValue(modified);
        result["modifiedConflict"] = JSONValue(conflicts);
        result["explicitParent"] = JSONValue(explicitParent);
        result["structuralParent"] = JSONValue(structuralParent);
        result["ownedNodes"] = JSONValue(ownedNodes);
        result["bodyBytes"] = JSONValue(bodyBytes);
        result["explicitBodies"] = JSONValue(explicitBodies);
        result["outsideBytes"] = JSONValue(outsideBytes);
        if(quality) result["documents"] = JSONValue(documents);
        writeln(result.toString);
    }
}
