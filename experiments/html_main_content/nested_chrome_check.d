module experiments.html_main_content.nested_chrome_check;

import effects.html_main_content : extractMainContent, ExtractionMode, MainContentStatus;
import effects.html_main_content_markdown : extractMainContentMarkdown;
import effects.html_tree : parseHtml;
import effects.html_metadata : extractHtmlMetadata;
import effects.html_markdown : MarkdownRenderOptions;

import std.algorithm.searching : canFind;
import std.file : readText;
import std.stdio : writeln;

void main() {
    auto parsed = parseHtml(cast(const(ubyte)[]) readText("experiments/html_main_content/fixtures/nested-news-chrome.html"));
    assert(parsed.isParsed);
    auto metadata = extractHtmlMetadata(parsed.tree);
    assert(metadata.title.value == "City water report");
    assert(metadata.author.value == "Reporter");
    assert(metadata.url.value == "https://example.test/water");
    assert(metadata.date.value.canFind("2026-11-20"));
    foreach (mode; [ExtractionMode.standard, ExtractionMode.recall]) {
        auto plain = extractMainContent(parsed.tree, true, mode);
        auto markdown = extractMainContentMarkdown(parsed.tree, MarkdownRenderOptions.init, mode);
        assert(plain.status == MainContentStatus.selected);
        assert(markdown.status == MainContentStatus.selected);
        foreach (marker; ["HEADLINE","BYLINE","LEDE","MIDDLE","QUOTE","LIST","CAPTION","END"]) {
            assert(plain.text.canFind("BODY_" ~ marker), "plain omitted " ~ marker);
            assert(markdown.markdown.canFind("BODY\\_" ~ marker), "markdown omitted " ~ marker);
        }
        foreach (marker; ["ADVERTISEMENT","COMMENT","NAVIGATION","FOOTER"]) {
            assert(!plain.text.canFind("CHROME_" ~ marker), "plain leaked " ~ marker);
            assert(!markdown.markdown.canFind("CHROME\\_" ~ marker), "markdown leaked " ~ marker);
        }
        assert(plain.commentsExtracted && plain.comments.canFind("CHROME_COMMENT"));
        assert(markdown.markdown.canFind("https://example.test/reservoir.jpg"));
    }
    auto split = parseHtml(cast(const(ubyte)[]) readText("experiments/html_main_content/fixtures/split-article-body.html"));
    assert(split.isParsed);
    auto plain = extractMainContent(split.tree, false);
    auto md = extractMainContentMarkdown(split.tree);
    foreach (marker; ["FIRST", "SECOND", "THIRD"]) {
        assert(plain.text.canFind("BODY_" ~ marker), "split body lost " ~ marker);
        assert(md.markdown.canFind("BODY\\_" ~ marker), "split markdown lost " ~ marker);
    }
    assert(!plain.text.canFind("CHROME_OUTSIDE"));
    assert(!md.markdown.canFind("CHROME\\_OUTSIDE"));
    writeln("nested chrome: 8 body markers and 4 chrome markers, plain/Markdown, standard/recall");
}
