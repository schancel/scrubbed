/// Development-only paired native facts analysis benchmark; no source text.
module facts_only_probe;

import effects.html_tree : parseHtml, defaultExtractHtmlBytes;
import effects.html_semantic_features : analyzeSemanticHtml, analyzeSemanticHtmlFacts,
    SemanticAnalysis, SemanticNodeFacts;
version (SemanticSelectorBenchmark)
    import effects.html_semantic_blocks : extractSemanticBlocks, SemanticExtraction;
import std.datetime.stopwatch : StopWatch;
import std.algorithm.sorting : sort;
import std.stdio : File, writeln;
import std.json : JSONValue;
import core.stdc.string : memcmp;

void sameFacts(const ref SemanticAnalysis full, const ref SemanticAnalysis facts) {
    assert(full.valid == facts.valid && full.nodes.length == facts.nodes.length);
    assert(full.nodes == facts.nodes);
    if (full.nodes.length)
        assert(memcmp(full.nodes.ptr, facts.nodes.ptr,
            full.nodes.length * SemanticNodeFacts.sizeof) == 0);
    assert(full.hasPageVector == full.valid && !facts.hasPageVector);
}

void main(string[] args) {
    auto buffer = new ubyte[defaultExtractHtmlBytes + 1];
    foreach (path; args[1 .. $]) {
        auto file = File(path, "rb");
        auto parsed = parseHtml(file.rawRead(buffer), "UTF-8", path, defaultExtractHtmlBytes);
        if (!parsed.isParsed) {
            writeln(JSONValue(["status": JSONValue("parse_failed")]).toString);
            continue;
        }
        // Warm-up and proof outside timed intervals. Then alternate
        // order and verify every pair after timing the calls themselves.
        version (SemanticSelectorBenchmark) {
            // Same existing selector overload, differing only in the
            // initial facts computation; inner selector calls unchanged.
            auto select(bool factsOnly)() {
                static if (factsOnly) auto analysis = analyzeSemanticHtmlFacts(parsed.tree);
                else auto analysis = analyzeSemanticHtml(parsed.tree);
                return extractSemanticBlocks(parsed.tree, analysis);
            }
            auto full = select!false();
            auto facts = select!true();
            assert(full == facts);
            long[6] fullNs, factsNs;
            foreach (round; 0 .. fullNs.length) {
                void fullCall() {
                    StopWatch watch; watch.start();
                    full = select!false();
                    watch.stop(); fullNs[round] = watch.peek.total!"nsecs";
                }
                void factsCall() {
                    StopWatch watch; watch.start();
                    facts = select!true();
                    watch.stop(); factsNs[round] = watch.peek.total!"nsecs";
                }
                if (round % 2) { factsCall(); fullCall(); }
                else { fullCall(); factsCall(); }
                assert(full == facts);
            }
            enum status = "ok";
            const nodes = parsed.tree.nodes.length;
        } else {
            auto full = analyzeSemanticHtml(parsed.tree);
            auto facts = analyzeSemanticHtmlFacts(parsed.tree);
            sameFacts(full, facts);
            long[6] fullNs, factsNs;
            foreach (round; 0 .. fullNs.length) {
                void fullCall() {
                    StopWatch watch; watch.start();
                    full = analyzeSemanticHtml(parsed.tree);
                    watch.stop(); fullNs[round] = watch.peek.total!"nsecs";
                }
                void factsCall() {
                    StopWatch watch; watch.start();
                    facts = analyzeSemanticHtmlFacts(parsed.tree);
                    watch.stop(); factsNs[round] = watch.peek.total!"nsecs";
                }
                if (round % 2) { factsCall(); fullCall(); }
                else { fullCall(); factsCall(); }
                sameFacts(full, facts);
            }
            const status = full.valid ? "ok" : "invalid_tree";
            const nodes = full.nodes.length;
        }
        sort(fullNs[]); sort(factsNs[]);
        writeln(JSONValue(["status": JSONValue(status),
            "nodes": JSONValue(nodes),
            "full_ns": JSONValue((fullNs[2] + fullNs[3]) / 2),
            "facts_ns": JSONValue((factsNs[2] + factsNs[3]) / 2)]).toString);
    }
}
