// Aggregate-only native phase timing. Same parser, then either legacy
// Markdown or shared features + optional model + semantic region rendering.
// Does not include executor metadata/identity materialization; that is
// deliberately measured separately by stage_probe.
module experiments.html_semantic.phase_probe;
import core.memory : GC;
import effects.html_tree : parseHtml, defaultExtractHtmlBytes;
import effects.html_semantic_features : analyzeSemanticHtml;
import effects.html_semantic_classifier : classifySemanticPage;
import effects.html_semantic_blocks : extractSemanticBlocks;
import effects.html_main_content_markdown : extractMainContentMarkdown;
import effects.html_markdown : renderMarkdown;
import effects.html_main_content : sectioningBlockTag;
import std.datetime.stopwatch : StopWatch;
import std.json : JSONValue;
import std.stdio : File, writeln;

void main(string[] args) {
    if (args.length < 3) return;
    const mode = args[1];
    auto raw = new ubyte[defaultExtractHtmlBytes + 1];
    foreach (path; args[2 .. $]) {
        long parseNs, featureNs, inferenceNs, selectNs, renderNs;
        size_t bytes, documents, nodes, allocated;
        int primary = -1;
        string status = "parse_failed";
        try {
            auto file = File(path, "rb");
            auto input = file.rawRead(raw);
            StopWatch timer;
            auto before = GC.stats.allocatedInCurrentThread;
            timer.start();
            auto parsed = parseHtml(input, "UTF-8", path, defaultExtractHtmlBytes);
            timer.stop();
            parseNs = timer.peek.total!"nsecs";
            if (parsed.isParsed) {
                nodes = parsed.tree.nodes.length;
                if (mode == "legacy") {
                    timer.reset(); timer.start();
                    auto legacy = extractMainContentMarkdown(parsed.tree);
                    timer.stop();
                    renderNs = timer.peek.total!"nsecs";
                    bytes = legacy.markdown.length;
                    documents = bytes != 0;
                    status = bytes ? "emitted" : "abstained";
                } else {
                    timer.reset(); timer.start();
                    auto analysis = analyzeSemanticHtml(parsed.tree);
                    timer.stop(); featureNs = timer.peek.total!"nsecs";
                    if (mode == "model") {
                        timer.reset(); timer.start();
                        auto pred = classifySemanticPage(analysis.page);
                        timer.stop(); inferenceNs = timer.peek.total!"nsecs";
                        primary = pred.primary;
                    }
                    timer.reset(); timer.start();
                    auto result = extractSemanticBlocks(parsed.tree, analysis);
                    timer.stop(); selectNs = timer.peek.total!"nsecs";
                    timer.reset(); timer.start();
                    if (result.abstained && !result.limitExceeded && !result.discussionEvidence) {
                        auto legacy = extractMainContentMarkdown(parsed.tree);
                        bytes = legacy.markdown.length;
                        documents = bytes != 0;
                    } else if (!result.limitExceeded) {
                        foreach (ref region; result.regions) {
                            auto tree = region.tree;
                            tree.nodes = tree.nodes.dup;
                            foreach (ref node; tree.nodes)
                                if (sectioningBlockTag(node.name)) node.name = "div";
                            bytes += renderMarkdown(tree).length;
                            ++documents;
                        }
                    }
                    timer.stop(); renderNs = timer.peek.total!"nsecs";
                    status = result.limitExceeded ? "limit" : documents ? "emitted" : "abstained";
                }
            }
            allocated = GC.stats.allocatedInCurrentThread - before;
        } catch (Exception) {
            status = "failed";
        }
        writeln(JSONValue([
            "status": JSONValue(status), "mode": JSONValue(mode),
            "parse_ns": JSONValue(parseNs), "features_ns": JSONValue(featureNs),
            "inference_ns": JSONValue(inferenceNs), "select_ns": JSONValue(selectNs),
            "render_ns": JSONValue(renderNs), "gc_bytes": JSONValue(allocated),
            "nodes": JSONValue(nodes), "documents": JSONValue(documents),
            "output_bytes": JSONValue(bytes), "primary": JSONValue(primary)]).toString);
    }
}
