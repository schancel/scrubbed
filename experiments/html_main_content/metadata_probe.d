module experiments.html_main_content.metadata_probe;
import effects.html_tree : parseHtml;
import effects.html_metadata : extractHtmlMetadata;
import effects.html_main_content : extractMainContent;
import std.file : read;
import std.json : JSONValue;
import std.stdio : writeln;
void main(string[] args) {
    foreach(path; args[1..$]) {
        auto parsed=parseHtml(cast(const(ubyte)[])read(path),"UTF-8",path,1048576);
        if (!parsed.isParsed) {
            writeln(JSONValue(["title":"","author":"","publish_date":"","text":""]).toString);
            continue;
        }
        auto m=extractHtmlMetadata(parsed.tree);
        auto c=extractMainContent(parsed.tree,false);
        writeln(JSONValue(["title":m.title.value,"author":m.author.value,
            "publish_date":m.date.value,"text":c.text]).toString);
    }
}
