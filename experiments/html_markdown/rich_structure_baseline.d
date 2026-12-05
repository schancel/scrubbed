/// Release-optimized behavior pin for the explicitly enabled rich renderer.
module experiments.html_markdown.rich_structure_baseline;

import effects.html_markdown : HtmlMarkdownOutputLimit, MarkdownRenderOptions,
    maxMarkdownBytes, renderMarkdown;
import effects.html_tree : HtmlFailureReason, HtmlNode, HtmlNodeKind, HtmlTree,
    maxRawBytes, parseHtml;
import std.algorithm.searching : canFind;
import std.file : readText;
import std.path : buildPath;
import std.stdio : writeln;

private void need(bool condition, string label) {
    if (!condition) throw new Exception("rich Markdown baseline: " ~ label);
}

private string fixture(string root, string name, string extension) {
    return readText(buildPath(root, name ~ extension));
}

// Pin the behavior of all seven existing fidelity switches. These goldens
// are not an implicit assertion about whichever defaults a caller may use.
private MarkdownRenderOptions richOptions() pure {
    return MarkdownRenderOptions(formatting: true, links: true, images: true,
        tables: true, lists: true, quotes: true, code: true);
}

private string exactGolden(string root, string name) {
    auto html = fixture(root, name, ".html");
    auto expected = fixture(root, name, ".md");
    auto parsed = parseHtml(cast(const(ubyte)[]) html);
    need(parsed.isParsed, name ~ " did not parse");
    auto first = renderMarkdown(parsed.tree, richOptions());
    need(first == expected, name ~ " exact output changed");
    need(renderMarkdown(parsed.tree, richOptions()) == first, name ~ " repeat changed");
    return first;
}

private void expectParserFailure(string root, string name,
        HtmlFailureReason reason) {
    auto html = fixture(root, name, ".html");
    auto first = parseHtml(cast(const(ubyte)[]) html);
    auto second = parseHtml(cast(const(ubyte)[]) html);
    need(!first.isParsed && first.failure.reason == reason,
        name ~ " parser outcome changed");
    need(!second.isParsed && second.failure.reason == reason,
        name ~ " parser outcome was not deterministic");
}

private void parserOwnershipProof(string root) {
    auto input = fixture(root, "wikipedia-like", ".html").dup;
    auto parsed = parseHtml(cast(const(ubyte)[]) input);
    need(parsed.isParsed, "ownership input did not parse");
    auto before = renderMarkdown(parsed.tree, richOptions());
    input[] = 'x';
    need(renderMarkdown(parsed.tree, richOptions()) == before,
        "parsed tree retained or reread caller input");
}

private void capProof() {
    auto raw = new ubyte[maxRawBytes + 1];
    raw[] = 'x';
    auto rejected = parseHtml(cast(const(ubyte)[]) raw);
    need(!rejected.isParsed &&
        rejected.failure.reason == HtmlFailureReason.rawLimit,
        "raw cap+1 did not return rawLimit");

    auto expanding = new char[maxMarkdownBytes / 2 + 1];
    expanding[] = '*';
    HtmlTree tree;
    tree.nodes = [HtmlNode(HtmlNodeKind.text, size_t.max, "",
        cast(string) expanding)];
    bool outputRejected;
    try renderMarkdown(tree, richOptions());
    catch (HtmlMarkdownOutputLimit) outputRejected = true;
    need(outputRejected, "escaped output cap+1 did not throw");
}

void main(string[] args) {
    need(args.length == 1 || args.length == 2,
        "usage: rich-structure-baseline [fixture-root]");
    auto root = args.length == 2 ? args[1] :
        buildPath("experiments", "html_markdown", "fixtures", "rich");

    auto wiki = exactGolden(root, "wikipedia-like");
    auto ordinary = exactGolden(root, "ordinary-page");
    auto malformed = exactGolden(root, "malformed");
    auto mathml = exactGolden(root, "mathml");

    // Exact authored goldens establish that no unrecorded prose is invented.
    need(wiki.canFind("| Known for | Analytical Engine notes |") &&
        malformed.canFind("| Alpha | One |") &&
        ordinary.canFind("| Quarter | Revenue |") &&
        ordinary.canFind("| Q2 pending |  |") &&
        wiki.canFind("|---|---|") &&
        malformed.canFind("|---|---|") &&
        !wiki.canFind("person-box") && !wiki.canFind("firstHeading") &&
        !wiki.canFind("data-file-width") && !wiki.canFind("srcset") &&
        !wiki.canFind("cite_ref-1"),
        "table or dropped rich attributes changed");
    need(wiki.canFind("Navigation template") &&
        ordinary.canFind("preliminary figures") &&
        !wiki.canFind("navbox") && !ordinary.canFind("data-kind"),
        "box-like region behavior changed");
    need(wiki.canFind("[\\[1\\]](<#cite_note-1>)") &&
        !wiki.canFind("broken-article"),
        "citation or ID behavior changed");
    need(!ordinary.canFind("javascript:") && !ordinary.canFind("data:text") &&
        ordinary.canFind("do not run") && ordinary.canFind("blocked image"),
        "unsafe URI became active or visible fallback disappeared");
    need(wiki.canFind("![Portrait of Ada](</images/ada.jpg>)\n\n1840 portrait by") &&
        ordinary.canFind("![Revenue chart](<https://example.test/chart.png>)\n\nRevenue by quarter.") &&
        malformed.canFind("![Broken image](</broken.png>)\n\nBroken caption") &&
        wiki.canFind("She described an algorithm.") &&
        !wiki.canFind("220") && !wiki.canFind("310") &&
        !ordinary.canFind("640") && !ordinary.canFind("480"),
        "figure, caption, or image-attribute behavior changed");

    // The established table opt-out remains a content-preserving linear
    // fallback, not a request to discard cells or fabricate a grid.
    auto linear = parseHtml(cast(const(ubyte)[]) fixture(root, "wikipedia-like", ".html"));
    need(linear.isParsed, "linear table input did not parse");
    auto options = richOptions();
    options.tables = false;
    auto linearText = renderMarkdown(linear.tree, options);
    need(linearText.canFind("- Known for | Analytical Engine notes") &&
        !linearText.canFind("|---|---|"), "linear table fallback changed");

    // A foreign-namespace element (native MathML here) is pruned as a
    // subtree rather than aborting the parse: the surrounding page still
    // renders, and no MathML content/tag leaks into the Markdown.
    need(mathml == "Formula:\n" && !mathml.canFind("<m") &&
        !mathml.canFind("equation-1"),
        "foreign-namespace pruning of MathML changed");

    expectParserFailure(root, "oversized-depth",
        HtmlFailureReason.depthLimit);
    parserOwnershipProof(root);
    capProof();

    writeln("rich Markdown baseline: 4 exact goldens, determinism, " ~
        "URI inertness, ownership, MathML pruning, depth/raw/output caps pass");
}
