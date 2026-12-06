// Private evaluation helper. stdout is private evidence; never commit/log
// raw per-case rows. Actual native parser and alternate collector.
module effects.post_alternate_evidence_probe;

import effects.html_tree : parseHtml, HtmlNodeKind, defaultExtractHtmlBytes;
import effects.html_semantic_features : analyzeSemanticHtml, SemanticNodeFlag;
import effects.html_alternate_representations : collectAlternateRepresentationsTrusted,
    encodeAlternateRepresentationEvidence;
import std.stdio : writeln;
import std.file : read;
import std.json : JSONValue;
int main(string[] args) {
    bool controls, structured, corroborate, ui, typed;
    size_t first=1;
    while (first < args.length) {
        if (args[first] == "--generalize-declared-controls") controls = true;
        else if (args[first] == "--generalize-structured-bodies") structured = true;
        else if (args[first] == "--corroborate-markup") corroborate=true;
        else if (args[first] == "--generalize-ui-controls") ui=true;
        else if (args[first] == "--corroborate-typed-blocks") typed=true;
        else break;
        ++first;
    }
    foreach (path; args[first .. $]) {
        auto raw = cast(ubyte[]) read(path);
        auto parsed = parseHtml(raw, "UTF-8", "", defaultExtractHtmlBytes);
        if (!parsed.isParsed) { writeln("{\"status\":\"parse-failed\"}"); continue; }
        auto analysis = analyzeSemanticHtml(parsed.tree);
        size_t[] roots;
        foreach (i, ref const n; parsed.tree.nodes) {
            if (n.kind != HtmlNodeKind.element || !analysis.valid) continue;
            const ref f = analysis.nodes[i];
            if (f.has(SemanticNodeFlag.article) || f.has(SemanticNodeFlag.articleBody)) {
                // Independently typed/semantic editorial roots; nested
                // articleBody is a dependent block of the outer article.
                if (n.parentIndex != size_t.max && analysis.nodes[n.parentIndex].nearestArticle != uint.max)
                    continue;
                roots ~= i;
            }
        }
        if (!roots.length)
            foreach (i, ref const n; parsed.tree.nodes)
                if (analysis.valid && analysis.nodes[i].has(SemanticNodeFlag.main)) roots ~= i;
        auto result = collectAlternateRepresentationsTrusted(parsed.tree,analysis,roots,controls,structured,corroborate,ui,typed);
        auto wire = encodeAlternateRepresentationEvidence(result);
        if (!result.valid || result.limitExceeded || !wire.length) writeln("{\"status\":\"abstained\"}");
        else writeln(wire);
    }
    return 0;
}
