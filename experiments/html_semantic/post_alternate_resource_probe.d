// Development-only actual native parse + shared facts; mode 0 no evidence, mode 1 all released alternate options, mode 2 lexical, mode 3 UI proof, mode 4 both new options.
module effects.post_alternate_resource_probe;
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
    ulong[][5] times;
    size_t[5] bytes, attempts, admitted, emitted;
    size_t skipped;
    foreach (cycle; 0 .. 10) {
        foreach (i, input; pages) {
            foreach (offset; 0 .. 5) {
                const mode = (offset + i + cycle) % 5;
                StopWatch sw;
                sw.start();
                ++attempts[mode];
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
                    auto result = collectAlternateRepresentationsTrusted(parsed.tree,a,roots,true,true,mode == 2 || mode == 4,mode == 3 || mode == 4);
                    bytes[mode] += encodeAlternateRepresentationEvidence(result).length;
                    emitted[mode] += result.records.length;
                }
                sw.stop();
                times[mode] ~= cast(ulong)sw.peek.total!"nsecs";
                admitted[mode]++;
            }
        }
    }
    writeln("{\"skipped\":",skipped,",\"modes\":[");
    foreach (mode, ref t; times) {
        sort(t);
        if (!t.length) return 1;
        if (mode) writeln(",");
        writeln("{\"mode\":",mode,",\"attempts\":",attempts[mode],
            ",\"admitted\":",admitted[mode],",\"emitted\":",emitted[mode],
            ",\"p50_ns\":",t[t.length/2],",\"p95_ns\":",t[(t.length*95-1)/100],
            ",\"wire_bytes\":",bytes[mode],"}");
    }
    writeln("]}");
    return 0;
}
