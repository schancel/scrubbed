/// Private benchmark adapter. Emits source-owned regions and supplied reply
/// evidence; aggregate evaluator captures output without logging prose.
module experiments.html_semantic.block_probe;

import effects.html_tree : parseHtml;
import effects.html_semantic_blocks : extractSemanticBlocks, renderSemanticPlainText, SemanticOutputLimit;
import effects.html_main_content : extractMainContent, MainContentStatus;
import std.file : read;
import std.json : JSONValue;
import std.conv : to;
import std.stdio : writeln;

void main(string[] args) {
    foreach (path; args[1 .. $]) {
        auto parsed = parseHtml(cast(const(ubyte)[])read(path), "UTF-8", path, 1048576);
        if (!parsed.isParsed) {
            writeln(JSONValue(["status": JSONValue("parse_failed"),
                "documents": JSONValue(cast(JSONValue[])[])]).toString);
            continue;
        }
        auto result = extractSemanticBlocks(parsed.tree);
        JSONValue[] documents;
        try {
            foreach (region; result.regions) {
                JSONValue[] replies;
                foreach (i, reply; region.replies) {
                    replies ~= JSONValue(["id": JSONValue(to!string(i)),
                        "parent_id": reply.parentReply == size_t.max ? JSONValue(null) : JSONValue(to!string(reply.parentReply)),
                        "author": JSONValue(reply.author), "timestamp": JSONValue(reply.timestamp),
                        "text": JSONValue(reply.body)]);
                }
                documents ~= JSONValue(["type": JSONValue(to!string(region.kind)),
                    "text": JSONValue(renderSemanticPlainText(region.tree)),
                    "source_root": JSONValue(region.sourceRoot),
                    "block_count": JSONValue(region.blocks.length),
                    "replies": JSONValue(replies)]);
            }
        } catch (SemanticOutputLimit) {
            documents = null;
            result.limitExceeded = true;
            result.abstained = true;
        }
        writeln(JSONValue(["status": JSONValue(result.limitExceeded ? "limit" :
            result.abstained ? "abstained" : "selected"),
            "discussion_evidence": JSONValue(result.discussionEvidence),
            "documents": JSONValue(documents)]).toString);
    }
}
