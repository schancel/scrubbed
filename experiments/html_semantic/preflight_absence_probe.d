// Aggregate-only correctness/coverage for the optional preflight prototype.
module experiments.html_semantic.preflight_absence_probe;
import effects.html_tree : parseHtml, defaultExtractHtmlBytes;
import effects.html_semantic_features : analyzeSemanticHtml;
import effects.html_semantic_blocks : mayContainDiscussion, extractDiscussionBlocks;
import std.exception : enforce;
import std.stdio : File, writeln;
import std.json : JSONValue;

void main(string[] args) {
    enforce(args.length > 1 && args.length <= 129, "bounded dev batch only");
    size_t parsedCount, absent, potential;
    auto raw = new ubyte[defaultExtractHtmlBytes + 1];
    foreach(path; args[1 .. $]) {
        auto file = File(path, "rb");
        auto parsed = parseHtml(file.rawRead(raw), "UTF-8", null, defaultExtractHtmlBytes);
        if (!parsed.isParsed) continue;
        ++parsedCount;
        if (mayContainDiscussion(parsed.tree)) {
            ++potential;
            continue;
        }
        auto analysis = analyzeSemanticHtml(parsed.tree);
        enforce(analysis.valid, "parser-owned tree failed semantic validity");
        auto full = extractDiscussionBlocks(parsed.tree, analysis);
        enforce(!full.discussionEvidence && !full.limitExceeded && !full.regions.length,
            "preflight false negative");
        ++absent;
    }
    writeln(JSONValue(["attempts":JSONValue(args.length-1),"parsed":JSONValue(parsedCount),
        "proved_absent":JSONValue(absent),"potential":JSONValue(potential)]).toString);
}
