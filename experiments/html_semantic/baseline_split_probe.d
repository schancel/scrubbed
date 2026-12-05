// Offline baseline adapter only. Expose legacy main text and optional comments
// as separate channels without pretending legacy output has reply annotations.
module experiments.html_semantic.baseline_split_probe;
import effects.html_tree : parseHtml, defaultExtractHtmlBytes;
import effects.html_main_content : extractMainContent;
import std.json : JSONValue;
import std.conv : to;
import std.stdio : writeln, File;

void main(string[] args) {
    auto buffer = new ubyte[defaultExtractHtmlBytes + 1];
    foreach (path; args[1 .. $]) {
        JSONValue[] documents;
        string status = "parse_failed";
        try {
            auto file = File(path, "rb");
            auto parsed = parseHtml(file.rawRead(buffer), "UTF-8", path, defaultExtractHtmlBytes);
            if (parsed.isParsed) {
            auto result = extractMainContent(parsed.tree, true);
            status = to!string(result.status);
            if (result.text.length)
                documents ~= JSONValue(["type": "article", "text": result.text]);
            if (result.comments.length)
                documents ~= JSONValue(["type": "discussion", "text": result.comments]);
            }
        } catch (Exception) { status = "parse_failed"; documents = null; }
        JSONValue row = JSONValue(["status": JSONValue(status), "documents": JSONValue(documents)]);
        writeln(row.toString);
    }
}
