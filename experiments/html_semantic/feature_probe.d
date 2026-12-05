/// One privacy-preserving JSON feature record per ordered local HTML path.
module feature_probe;

import effects.html_semantic_features : analyzeSemanticHtml, semanticFeatureSchema;
import effects.html_tree : parseHtml, defaultExtractHtmlBytes;
import std.json : JSONValue;
import std.stdio : writeln, File;

void main(string[] args) {
    auto buffer = new ubyte[defaultExtractHtmlBytes + 1];
    foreach (path; args[1 .. $]) {
        JSONValue row = JSONValue([ "schema": JSONValue(semanticFeatureSchema) ]);
        try {
            auto file = File(path, "rb");
            // Bound offline probe input before invoking the native parser.
            const raw = file.rawRead(buffer);
            auto parsed = parseHtml(raw, "UTF-8", path, defaultExtractHtmlBytes);
            if (!parsed.isParsed) row["status"] = JSONValue("parse_failed");
            else {
                auto analysis = analyzeSemanticHtml(parsed.tree);
                if (!analysis.valid) row["status"] = JSONValue("invalid_tree");
                else {
                    row["status"] = JSONValue("ok");
                    row["features"] = JSONValue(analysis.page[]);
                }
            }
        } catch (Exception) {
            row["status"] = JSONValue("parse_failed");
        }
        writeln(row.toString);
    }
}
