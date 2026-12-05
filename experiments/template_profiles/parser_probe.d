/// Offline experiment; stdout is a private pipe consumed by parser_evaluation.py.
/// No application runtime caller or profile learning is introduced.
module experiments.template_profiles.parser_probe;

import effects.html_tree : parseHtml, HtmlTree, HtmlNodeKind;
import effects.html_main_content : extractMainContent;
import domain.template_profiles : BlockTree, BlockNode, BlockNodeKind, BlockAttribute,
    directElementChildren, blockSignalsAt, maxBlockTreeNodes;
import std.algorithm : canFind;
import std.array : appender;
import std.file : read, getSize;
import std.json : JSONValue;
import std.stdio : writeln;
import std.string : toLower, split, strip;
import std.conv : to;
import std.regex : regex, matchAll;
import std.range : take;

// Independent explicit semantics only; no data-* oracle from the saved pages.
private enum string[] chromeTokens = ["advertisement", "advert", "ads", "ad", "navigation", "menu", "cookie", "consent", "recommendation", "recommendations", "related", "account", "share", "sharing", "breadcrumb", "breadcrumbs", "footer", "sidebar"];
private enum string[] preservedTags = ["article", "main", "table", "blockquote", "q", "cite", "figure", "figcaption", "pre", "code", "ol", "ul", "dl", "caption", "h1", "h2", "h3", "h4", "h5", "h6"];
private enum string[] preservedRoles = ["article", "main", "table", "list", "citation", "caption", "code", "infobox"];
private enum size_t maxBlocks = 256;
private enum size_t maxTextBytes = 256 * 1024;
private enum size_t noNode = size_t.max;

bool namedChrome(const ref BlockNode node) {
    if (["nav", "header", "footer"].canFind(node.name)) return true;
    foreach (a; node.attributes) {
        if (a.name != "class" && a.name != "id" && a.name != "role") continue;
        foreach (m; a.value.toLower.matchAll(regex("[a-z]+")))
            if (chromeTokens.canFind(m.hit)) return true;
    }
    return false;
}

bool preserved(const ref BlockTree tree, size_t index) {
    // Preserve both the block and meaningful structured descendants. A
    // link-heavy repeated list may be chrome, but recurrence never overrules
    // a genuine structured list; false negatives are intentional.
    for (size_t i = index; i < tree.nodes.length; i++) {
        auto n = tree.nodes[i];
        if (i != index) {
            size_t p = n.parentIndex;
            while (p != noNode && p > index) p = tree.nodes[p].parentIndex;
            if (p != index) break;
        }
        if (n.kind != BlockNodeKind.element) continue;
        if (preservedTags.canFind(n.name)) return true;
        foreach (a; n.attributes)
            if (a.name == "role" && preservedRoles.canFind(a.value)) return true;
    }
    return false;
}

BlockTree adapt(const ref HtmlTree input) {
    if (input.nodes.length > maxBlockTreeNodes) return BlockTree.init;
    auto nodes = new BlockNode[input.nodes.length];
    foreach (i, ref const n; input.nodes) {
        nodes[i].kind = n.kind == HtmlNodeKind.element ? BlockNodeKind.element : BlockNodeKind.text;
        nodes[i].parentIndex = n.parentIndex;
        nodes[i].name = n.name;
        nodes[i].text = n.text;
        // The domain's synthetic fixture attributes are never trusted here.
        foreach (ref const a; n.attributes)
            if (a.name == "role" || a.name == "class" || a.name == "id")
                nodes[i].attributes ~= BlockAttribute(a.name, a.value);
    }
    return BlockTree(nodes);
}

string layoutKey(const ref BlockTree tree, size_t root) {
    string[] chain;
    for (size_t at = root; at != noNode; at = tree.nodes[at].parentIndex)
        chain = [tree.nodes[at].name] ~ chain;
    import std.array : join;
    return chain.join("/");
}

JSONValue probe(string path) {
    if (getSize(path) > 1024*1024) return JSONValue(["status":JSONValue("raw-cap")]);
    auto parsed = parseHtml(cast(const(ubyte)[]) read(path), "UTF-8", "", 1024*1024);
    if (!parsed.isParsed) return JSONValue(["status":JSONValue("parse-abstain")]);
    auto selected = extractMainContent(parsed.tree, false);
    if (selected.node == noNode) return JSONValue(["status":JSONValue("selector-abstain-or-nondom")]);
    auto tree = adapt(parsed.tree);
    if (!tree.nodes.length) return JSONValue(["status":JSONValue("profile-tree-cap")]);
    if (selected.node >= tree.nodes.length) return JSONValue(["status":JSONValue("selector-root-unavailable")]);
    auto kids = directElementChildren(tree, selected.node);
    if (!kids.length || kids.length > maxBlocks) return JSONValue(["status":JSONValue("profile-block-cap-or-empty")]);
    JSONValue[] blocks;
    size_t textBytes;
    foreach (i, child; kids) {
        auto s = blockSignalsAt(tree, selected.node, child);
        if (s.text.strip.length == 0) continue;
        textBytes += s.text.length;
        if (textBytes > maxTextBytes || s.signature.length > 1024)
            return JSONValue(["status":JSONValue("profile-text-or-signature-cap")]);
        // Source text is ephemeral private IPC only. The evaluator retains
        // hashes/aggregate counts and never emits source/gold text.
        blocks ~= JSONValue(["index":JSONValue(i), "signature":JSONValue(s.signature),
            "text":JSONValue(s.text), "chrome":JSONValue(namedChrome(tree.nodes[child])),
            "preserve":JSONValue(preserved(tree, child)), "role":JSONValue(s.role),
            "edge":JSONValue(s.position == "top" || s.position == "bottom" || s.position == "rail"),
            "lowDensity":JSONValue(s.density == "low"), "highLinks":JSONValue(s.links == "high")]);
    }
    return JSONValue(["status":JSONValue("selected"), "layout":JSONValue(layoutKey(tree,selected.node)),
        "nodes":JSONValue(tree.nodes.length), "blocks":JSONValue(blocks)]);
}

void main(string[] args) {
    import std.exception : enforce;
    enforce(args.length >= 2 && args[1] == "--private-pipe", "explicit private IPC option required");
    foreach(path; args[2..$]) {
        try writeln(probe(path).toString);
        catch (Exception ex) writeln(JSONValue(["status":JSONValue("bounded-failure")]).toString);
    }
}
