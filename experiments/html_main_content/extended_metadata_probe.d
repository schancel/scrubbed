/// Audit explicit metadata independently of the selected article body.
module experiments.html_main_content.extended_metadata_probe;
import effects.html_tree : parseHtml, HtmlNodeKind;
import effects.html_metadata : extractHtmlMetadata;
import effects.html_main_content : extractMainContent;
import std.file : read;
import std.json : JSONValue;
import std.stdio : writeln;
void main(string[] args) {
    foreach(path; args[1..$]) {
        auto parsed=parseHtml(cast(const(ubyte)[])read(path),"UTF-8",path,1048576);
        if (!parsed.isParsed) {
            writeln(JSONValue(["title":"","author":"","publish_date":"","modified_date":"",
                "canonical_url":"","site_name":"","declared_language":"","text":""]).toString);
            continue;
        }
        auto m=extractHtmlMetadata(parsed.tree);
        auto c=extractMainContent(parsed.tree,false);
        string language;
        foreach (ref const node; parsed.tree.nodes) {
            if (node.kind != HtmlNodeKind.element || node.name != "html") continue;
            foreach (ref const attr; node.attributes) {
                if (attr.name == "lang") language=attr.value;
            }
            break;
        }
        writeln(JSONValue(["title":m.title.value,"author":m.author.value,
            "publish_date":m.date.value,"modified_date":m.modifiedDate.value,
            "canonical_url":m.url.value,"site_name":m.siteName.value,
            "declared_language":language,"text":c.text]).toString);
    }
}
