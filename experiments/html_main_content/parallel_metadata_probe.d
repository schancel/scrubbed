/// Standalone metadata-only benchmark with no extracted article content.
module experiments.html_main_content.parallel_metadata_probe;
import effects.html_tree : parseHtml, HtmlNodeKind;
import effects.html_metadata : extractHtmlMetadata, MetadataField;
import std.file : read;
import std.json : JSONValue;
import std.stdio : writeln;
void main(string[] args) {
    foreach(path; args[1..$]) {
        auto parsed=parseHtml(cast(const(ubyte)[])read(path), "UTF-8", path, 1048576);
        if (!parsed.isParsed) {
            writeln(JSONValue(["parse":"failed"]).toString);
            continue;
        }
        auto m=extractHtmlMetadata(parsed.tree);
        string[string] row = ["parse":"ok"];
        foreach (k, field; ["title":m.title, "author":m.author, "publish_date":m.date,
          "modified_date":m.modifiedDate, "canonical_url":m.url, "site_name":m.siteName,
          "description":m.description]) {
            row[k] = field.value;
            row[k ~ "_status"] = field.status;
            row[k ~ "_rule"] = field.rule;
        }
        foreach (ref const node; parsed.tree.nodes) {
            if (node.kind != HtmlNodeKind.element || node.name != "html") continue;
            foreach (ref const attr; node.attributes)
                if (attr.name == "lang") row["declared_language"] = attr.value;
            break;
        }
        writeln(JSONValue(row).toString);
    }
}
