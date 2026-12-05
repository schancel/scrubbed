/// Numeric-only native prediction adapter and inference timing. No HTML.
module experiments.html_semantic.classifier_probe;
import effects.html_semantic_classifier;
import std.stdio : stdin, writeln;
import std.json : parseJSON, JSONValue;
import std.datetime.stopwatch : StopWatch;
import std.algorithm.iteration : map;
import std.array : array;
void main() {
    foreach(line; stdin.byLine) {
        auto json=parseJSON(line);
        float[48] v;
        assert(json.array.length==v.length);
        foreach(i,ref val;v) val=cast(float)json.array[i].floating;
        StopWatch timer; timer.start();
        auto p=classifySemanticPage(v);
        timer.stop();
        writeln(JSONValue(["scores":JSONValue(p.primaryScores[].map!(x=>JSONValue(x)).array),
            "primary":JSONValue(p.primary),"elapsed_ns":JSONValue(timer.peek.total!"nsecs"),
            "presence":JSONValue(p.presenceScores[].map!(x=>JSONValue(x)).array),
            "presenceKnown":JSONValue(p.presenceKnown[].map!(x=>JSONValue(x)).array)]).toString());
    }
}
