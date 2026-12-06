/// Standalone metadata-only benchmark with no extracted article content.
module experiments.html_main_content.parallel_metadata_probe;
import effects.html_tree : parseHtml, HtmlNodeKind;
import effects.html_metadata : extractHtmlMetadata, MetadataField;
import std.file : read;
import std.json : JSONValue;
import std.stdio : writeln;
void main(string[] args) {
    import std.exception : enforce;
    const useContext = args.length > 1 && args[1] == "--record-key-urls";
    const stride = useContext ? 2 : 1;
    const start = useContext ? 2 : 1;
    enforce((args.length - start) % stride == 0, "expected paired HTML path and trusted URL");
    for (size_t i = start; i < args.length; i += stride) {
        auto path = args[i];
        auto sourceUrl = useContext ? args[i + 1] : null;
        auto parsed=parseHtml(cast(const(ubyte)[])read(path), "UTF-8", path, 1048576);
        if (!parsed.isParsed) {
            writeln(JSONValue(["parse":"failed"]).toString);
            continue;
        }
        static if (__traits(compiles, extractHtmlMetadata(parsed.tree, sourceUrl)))
            auto m=extractHtmlMetadata(parsed.tree, sourceUrl);
        else auto m=extractHtmlMetadata(parsed.tree);
        string[string] row = ["parse":"ok"];
        foreach (k, field; ["title":m.title, "author":m.author, "publish_date":m.date,
          "modified_date":m.modifiedDate, "canonical_url":m.url, "site_name":m.siteName,
          "description":m.description]) {
            row[k] = field.value;
            row[k ~ "_status"] = field.status;
            row[k ~ "_rule"] = field.rule;
        }
        static if (__traits(compiles, m.publisherName)) {
            row["publisher_name"] = m.publisherName.value;
            row["publisher_name_status"] = m.publisherName.status;
            row["publisher_name_rule"] = m.publisherName.rule;
        }
        static if (__traits(compiles, m.declaredLanguage)) {
            row["declared_language"] = m.declaredLanguage.value;
            row["declared_language_status"] = m.declaredLanguage.status;
            row["declared_language_rule"] = m.declaredLanguage.rule;
        } else foreach (ref const node; parsed.tree.nodes) {
            if (node.kind != HtmlNodeKind.element || node.name != "html") continue;
            foreach (ref const attr; node.attributes)
                if (attr.name == "lang") row["declared_language"] = attr.value;
            break;
        }
        writeln(JSONValue(row).toString);
    }
}
