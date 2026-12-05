// Offline adapter for benchmark manifests and private HTML snapshots.
module experiments.html_main_content.corpus_probe;
import effects.html_tree : parseHtml;
import effects.html_main_content : extractMainContent;
import std.file : read;
import std.json : JSONValue;
import std.conv : to;
import std.stdio : writeln;

void main(string[] args) {
    foreach (path; args[1 .. $]) {
        auto parsed = parseHtml(cast(const(ubyte)[]) read(path), "UTF-8", path, 1048576);
        if (!parsed.isParsed) {
            writeln(JSONValue(["status": "parse_failed", "text": ""]).toString);
            continue;
        }
        auto result = extractMainContent(parsed.tree, false);
        writeln(JSONValue(["status": to!string(result.status), "text": result.text]).toString);
    }
}
