// Development-only actual native parse + shared facts + evidence comparison.
module effects.alternate_resource_probe;
import effects.html_tree : parseHtml, HtmlNodeKind, defaultExtractHtmlBytes;
import effects.html_semantic_features : analyzeSemanticHtml, SemanticNodeFlag;
import effects.html_alternate_representations : collectAlternateRepresentationsTrusted, encodeAlternateRepresentationEvidence;
import std.datetime.stopwatch : StopWatch;
import std.file : read;
import std.stdio : writeln;
import std.algorithm.sorting : sort;

int main(string[] args) {
    ubyte[][] pages;
    foreach (path; args[1 .. $]) pages ~= cast(ubyte[])read(path);
    ulong[][2] times;
    size_t[2] bytes, attempts;
    size_t skipped;
    foreach (cycle; 0 .. 12) {
        foreach (i, input; pages) {
            foreach (offset; 0 .. 2) {
                const mode = (offset + i + cycle) % 2;
                StopWatch sw;
                sw.start();
                auto parsed = parseHtml(input,"UTF-8","",defaultExtractHtmlBytes);
                if (!parsed.isParsed) { ++skipped; continue; }
                auto a = analyzeSemanticHtml(parsed.tree);
                size_t[] roots;
                foreach (n, ref const node; parsed.tree.nodes) {
                    if (node.kind != HtmlNodeKind.element || !a.valid) continue;
                    const ref f = a.nodes[n];
                    if (f.has(SemanticNodeFlag.article) || f.has(SemanticNodeFlag.articleBody)) {
                        if (node.parentIndex != size_t.max && a.nodes[node.parentIndex].nearestArticle != uint.max)
                            continue;
                        roots ~= n;
                    }
                }
                if (!roots.length)
                    foreach (n, ref const node; parsed.tree.nodes)
                        if (a.valid && a.nodes[n].has(SemanticNodeFlag.main)) roots ~= n;
                if (mode) {
                    auto result = collectAlternateRepresentationsTrusted(parsed.tree,a,roots);
                    bytes[mode] += encodeAlternateRepresentationEvidence(result).length;
                }
                sw.stop();
                times[mode] ~= cast(ulong)sw.peek.total!"nsecs";
                attempts[mode]++;
            }
        }
    }
    writeln("{\"skipped\":",skipped,",\"modes\":[");
    foreach (mode, ref t; times) {
        sort(t);
        if (!t.length) return 1;
        if (mode) writeln(",");
        writeln("{\"alternate\":",mode ? "true" : "false",",\"attempts\":",attempts[mode],
            ",\"p50_ns\":",t[t.length/2],",\"p95_ns\":",t[(t.length*95-1)/100],
            ",\"wire_bytes\":",bytes[mode],"}");
    }
    writeln("]}");
    return 0;
}
