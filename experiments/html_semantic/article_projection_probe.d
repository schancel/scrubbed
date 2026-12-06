// Offline projection for paired legacy news-quality evaluation. First source-
// ordered article is the primary output; additional children are not merged.
// A safe compatibility fallback uses the old plain selector, not a new label.
// This is a lexical diagnostic, not the public Markdown stage output.
module experiments.html_semantic.article_projection_probe;
import effects.html_tree : parseHtml, defaultExtractHtmlBytes;
import effects.html_semantic_blocks : extractSemanticBlocks, renderSemanticPlainText,
    SemanticRegionKind, SemanticOutputLimit;
import effects.html_main_content : extractMainContent;
import std.json : JSONValue;
import std.stdio : writeln, File;

void main(string[] args) {
    auto buffer = new ubyte[defaultExtractHtmlBytes + 1];
    foreach (path; args[1 .. $]) {
        string status = "parse_failed", text;
        try {
            auto file = File(path, "rb");
            auto parsed = parseHtml(file.rawRead(buffer), "UTF-8", path, defaultExtractHtmlBytes);
            if (parsed.isParsed) {
                auto result = extractSemanticBlocks(parsed.tree);
                status = result.limitExceeded ? "limit" : "no_article";
                foreach (ref region; result.regions) {
                    if (region.kind != SemanticRegionKind.article && !region.compatibilityFallback) continue;
                    text = renderSemanticPlainText(region.tree);
                    status = region.compatibilityFallback ? "safe_compatibility" : "article";
                    break;
                }
                if (result.abstained && !result.limitExceeded && !result.discussionEvidence) {
                    text = extractMainContent(parsed.tree, false).text;
                    status = text.length ? "compatibility" : "abstained";
                }
            }
        } catch (SemanticOutputLimit) {
            status = "limit";
        } catch (Exception) {
            status = "failed";
        }
        writeln(JSONValue(["status": status, "text": text]).toString);
    }
}
