// Offline baseline adapter only. Expose legacy main text and optional comments
// as separate channels without pretending legacy output has reply annotations.
module experiments.html_semantic.baseline_split_probe;
import effects.html_tree : parseHtml;
import effects.html_main_content : extractMainContent;
import std.file : read;
import std.json : JSONValue;
import std.conv : to;
import std.stdio : writeln;

void main(string[] args) {
    foreach (path; args[1 .. $]) {
        auto parsed = parseHtml(cast(const(ubyte)[]) read(path), "UTF-8", path, 1048576);
        JSONValue[] documents;
        string status = "parse_failed";
        if (parsed.isParsed) {
            auto result = extractMainContent(parsed.tree, true);
            status = to!string(result.status);
            if (result.text.length)
                documents ~= JSONValue(["type": "article", "text": result.text]);
            if (result.comments.length)
                documents ~= JSONValue(["type": "discussion", "text": result.comments]);
        }
        JSONValue row = JSONValue(["status": JSONValue(status), "documents": JSONValue(documents)]);
        writeln(row.toString);
    }
}
