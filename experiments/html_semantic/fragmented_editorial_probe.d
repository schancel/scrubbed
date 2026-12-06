// Private offline exploratory probe. Text only consumed by the evaluator.
module effects.fragmented_editorial_probe;
import effects.html_editorial_clusters : selectFragmentedEditorialClusterFromFacts, selectUnclassifiedEditorialClusterFromFacts;
import effects.html_tree : parseHtml, HtmlTree, HtmlNode, defaultExtractHtmlBytes;
import effects.html_semantic_features : analyzeSemanticHtml;
import effects.html_semantic_blocks : extractDiscussionBlocks, SemanticRegionKind;
import effects.html_main_content_markdown : extractMainContentMarkdown;
import effects.html_main_content : MainContentStatus, sectioningBlockTag;
import effects.html_markdown : renderMarkdown, renderMarkdownFrom, MarkdownRenderOptions;
import std.stdio : File, writeln;
import std.json : JSONValue;
import std.exception : enforce;

void main(string[] args) {
    enforce(args.length >= 3, "expected mode and source paths");
    auto mode = args[1];
    bool unknown = mode=="unclassified" || mode=="unclassified-joins";
    bool joins = mode == "baseline-joins" || mode == "cluster-joins" || mode=="unclassified-joins";
    bool candidateEnabled = mode == "cluster" || mode == "cluster-joins" || unknown;
    enforce(mode=="baseline" || candidateEnabled || joins, "unknown mode");
    auto options = MarkdownRenderOptions(preserveJoinControls: joins);
    auto buffer = new ubyte[defaultExtractHtmlBytes + 1];
    foreach (path; args[2..$]) {
        auto file = File(path,"rb");
        auto bytes = file.rawRead(buffer);
        auto parsed = parseHtml(bytes,"UTF-8","private",defaultExtractHtmlBytes);
        string text;
        bool selected;
        size_t retained;
        if (parsed.isParsed) {
            auto facts = analyzeSemanticHtml(parsed.tree);
            auto discussions = extractDiscussionBlocks(parsed.tree,facts);
            if(facts.valid && !discussions.limitExceeded) {
                size_t[] excluded;
                bool forum;
                foreach(ref const region; discussions.regions) {
                    excluded ~= region.sourceRoot;
                    forum |= region.kind == SemanticRegionKind.forum;
                }
                // Mirror the registered editorial route's exclusion projection
                // before locating its native baseline winner.
                auto remap = new size_t[parsed.tree.nodes.length];
                size_t[] origins;
                HtmlTree working;
                size_t at;
                for(size_t i; i<parsed.tree.nodes.length;) {
                    if(at<excluded.length && excluded[at]==i) {
                        i=facts.nodes[i].subtreeEnd; ++at; continue;
                    }
                    const ref node=parsed.tree.nodes[i];
                    remap[i]=working.nodes.length;
                    working.nodes ~= HtmlNode(node.kind,
                        node.parentIndex == size_t.max ? size_t.max : remap[node.parentIndex],
                        node.name,node.text,node.attributes.dup);
                    origins ~= i;
                    ++i;
                }
                working.observedBytes=parsed.tree.observedBytes;
                auto baseline=extractMainContentMarkdown(working,options);
                text=baseline.markdown;
                if(candidateEnabled && baseline.status==MainContentStatus.selected && !forum) {
                    auto candidate=unknown ?
                        selectUnclassifiedEditorialClusterFromFacts(parsed.tree,facts,origins[baseline.node],excluded) :
                        selectFragmentedEditorialClusterFromFacts(parsed.tree,facts,origins[baseline.node],excluded);
                    if(candidate.tree.nodes.length) {
                        foreach(ref node; candidate.tree.nodes)
                            if(sectioningBlockTag(node.name)) node.name="div";
                        text=unknown ? renderMarkdownFrom(candidate.tree,0,options) : renderMarkdown(candidate.tree,options);
                        retained=candidate.sourceNodes.length;
                        selected=true;
                    }
                }
            }
        }
        writeln(JSONValue(["text":JSONValue(text),"selected":JSONValue(selected),
            "retained":JSONValue(retained)]).toString);
    }
}
