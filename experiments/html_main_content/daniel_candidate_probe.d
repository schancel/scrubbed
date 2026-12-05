// Evaluation-only native candidate facts; no article text is emitted.
module experiments.html_main_content.daniel_candidate_probe;
import effects.html_tree : parseHtml;
import effects.html_main_content : extractMainContent;
import std.file : read;
import std.json : JSONValue;
import std.conv : to;
import std.stdio : writeln;
void main(string[] args) {
    foreach(path; args[1 .. $]) {
        auto parsed = parseHtml(cast(const(ubyte)[]) read(path), "UTF-8", path, 1048576);
        if (!parsed.isParsed) {
            writeln(JSONValue(["status": JSONValue("parse_failed"),
                "failure": JSONValue(to!string(parsed.failure.reason)),
                "decodeReason": JSONValue(to!string(parsed.failure.decodeReason))]).toString);
            continue;
        }
        auto r = extractMainContent(parsed.tree,false);
        JSONValue[] candidates;
        foreach(c;r.candidates) {
            candidates ~= JSONValue(["tag":JSONValue(c.tag),"score":JSONValue(c.score),"bytes":JSONValue(c.textLength)]);
        }
        string selectedTag = r.node<parsed.tree.nodes.length ? parsed.tree.nodes[r.node].name : "";
        writeln(JSONValue(["status":JSONValue(to!string(r.status)),
            "selectedTag":JSONValue(selectedTag),"selectedScore":JSONValue(r.score),
            "selectedBytes":JSONValue(r.text.length),"candidates":JSONValue(candidates),
            "nodes":JSONValue(parsed.tree.nodes.length)]).toString);
    }
}
