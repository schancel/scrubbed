/// Research-only source-ordered atomic text probe for authored fixtures.
/// It exposes text to the private offline evaluator for exact independent
/// annotation matching; never use stdout as a public artifact.
module classifier_block_probe;
import effects.html_semantic_features : analyzeSemanticHtml, SemanticNodeFlag, semanticNoNode;
import effects.html_tree : parseHtml, defaultExtractHtmlBytes, HtmlNodeKind;
import std.json : JSONValue;
import std.stdio : File, writeln;
import std.string : strip;
import std.math : log1p;

void main(string[] args) {
    auto buffer = new ubyte[defaultExtractHtmlBytes + 1];
    foreach (path; args[1 .. $]) {
        JSONValue row = JSONValue(["schema":JSONValue("scrubbed.atomic-block-research.v1")]);
        try {
            auto file = File(path, "rb");
            auto parsed = parseHtml(file.rawRead(buffer), "UTF-8", path, defaultExtractHtmlBytes);
            if (!parsed.isParsed) {
                row["status"] = JSONValue("parse_failed");
            } else {
                const ref tree = parsed.tree;
                auto analysis = analyzeSemanticHtml(tree);
                JSONValue[] blocks;
                if (!analysis.valid) {
                    row["status"] = JSONValue("invalid_tree");
                } else {
                    foreach (i, ref const node; tree.nodes) {
                        const ref fact = analysis.nodes[i];
                        if (node.kind != HtmlNodeKind.text || fact.has(SemanticNodeFlag.hidden) ||
                            !node.text.strip.length || node.parentIndex == size_t.max) continue;
                        const ref parent = analysis.nodes[node.parentIndex];
                        uint flags;
                        for (size_t a = node.parentIndex; a != size_t.max; a = tree.nodes[a].parentIndex)
                            flags |= analysis.nodes[a].flags;
                        const article = fact.nearestArticle;
                        const discussion = fact.nearestDiscussion;
                        const uint owner = article == semanticNoNode ? discussion :
                            discussion == semanticNoNode ? article :
                            article > discussion ? article : discussion;
                        const hardChrome = owner == semanticNoNode &&
                            (flags & (cast(uint)SemanticNodeFlag.nav | cast(uint)SemanticNodeFlag.chrome)) != 0;
                        // Numeric, structural and language-independent feature
                        // vector. Owner IDs are sequence boundaries only.
                        double[25] x = 0;
                        x[0] = log1p(cast(double)node.text.length);
                        x[1] = cast(double)fact.depth;
                        x[2] = cast(double)i / tree.nodes.length;
                        x[3] = log1p(cast(double)parent.visibleTextBytes);
                        x[4] = parent.visibleTextBytes ? cast(double)parent.linkTextBytes / parent.visibleTextBytes : 0;
                        x[5] = log1p(cast(double)parent.elementChildCount);
                        x[6] = log1p(cast(double)parent.siblingCount);
                        x[7] = article != semanticNoNode;
                        x[8] = discussion != semanticNoNode;
                        x[9] = fact.nearestReply != semanticNoNode;
                        foreach (j, flag; [SemanticNodeFlag.inLink, SemanticNodeFlag.main,
                                SemanticNodeFlag.articleBody, SemanticNodeFlag.nav, SemanticNodeFlag.chrome,
                                SemanticNodeFlag.paragraph, SemanticNodeFlag.heading, SemanticNodeFlag.list,
                                SemanticNodeFlag.quote, SemanticNodeFlag.code, SemanticNodeFlag.table,
                                SemanticNodeFlag.definition, SemanticNodeFlag.byline, SemanticNodeFlag.timestamp,
                                SemanticNodeFlag.form])
                            x[j+10] = (flags & cast(uint)flag) != 0;
                        blocks ~= JSONValue(["text":JSONValue(node.text),"node":JSONValue(i),
                            "owner":JSONValue(owner), "hard_chrome":JSONValue(hardChrome),
                            "features":JSONValue(x[])]);
                    }
                    row["status"] = JSONValue("ok");
                    row["blocks"] = JSONValue(blocks);
                }
            }
        } catch (Exception) {
            row["status"] = JSONValue("parse_failed");
        }
        writeln(row.toString);
    }
}
