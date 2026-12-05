module experiments.html_main_content.markdown_probe;
import effects.html_tree : parseHtml;
import effects.html_main_content_markdown : extractMainContentMarkdown;
import effects.html_markdown : MarkdownRenderOptions;
import std.file : read;
import std.json : JSONValue;
import std.conv : to;
import std.stdio : writeln;
void main(string[] args) {
    auto paths = args[1 .. $];
    bool gfmHeaderlessTables = paths.length && paths[0] == "--gfm-headerless-tables";
    if (gfmHeaderlessTables) paths = paths[1 .. $];
    foreach(path; paths) {
        auto parsed=parseHtml(cast(const(ubyte)[])read(path),"UTF-8",path,1048576);
        if (!parsed.isParsed) {
            writeln(JSONValue(["status":"parse_failed","text":""]).toString);
            continue;
        }
        auto result=extractMainContentMarkdown(parsed.tree,
            MarkdownRenderOptions(gfmHeaderlessTables: gfmHeaderlessTables));
        writeln(JSONValue(["status":to!string(result.status),"text":result.markdown]).toString);
    }
}
