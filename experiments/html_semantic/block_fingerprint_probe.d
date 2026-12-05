/// Private exact semantic-output parity adapter. Emits only a content digest;
/// no source prose, author names, or retained HTML is written to stdout.
module experiments.html_semantic.block_fingerprint_probe;

import effects.html_tree : parseHtml;
import effects.html_semantic_blocks : extractSemanticBlocks;
import std.digest.sha : SHA256;
import std.digest : toHexString;
import std.file : read;
import std.stdio : writeln;

private void number(ref SHA256 hash, ulong value) {
    ubyte[8] bytes;
    foreach (i; 0 .. 8) bytes[i] = cast(ubyte)(value >> (i * 8));
    hash.put(bytes[]);
}
private void field(ref SHA256 hash, string value) {
    number(hash, value.length);
    hash.put(cast(const(ubyte)[])value);
}

void main(string[] args) {
    foreach (path; args[1 .. $]) {
        auto parsed = parseHtml(cast(const(ubyte)[])read(path), "UTF-8", path, 1048576);
        if (!parsed.isParsed) { writeln("parse_failed"); continue; }
        auto result = extractSemanticBlocks(parsed.tree);
        SHA256 hash;
        hash.start();
        number(hash, result.abstained);
        number(hash, result.limitExceeded);
        number(hash, result.discussionEvidence);
        number(hash, result.regions.length);
        foreach (ref const region; result.regions) {
            number(hash, region.kind);
            number(hash, region.sourceRoot);
            number(hash, region.compatibilityFallback);
            number(hash, region.tree.observedBytes);
            number(hash, region.tree.nodes.length);
            foreach (ref const node; region.tree.nodes) {
                number(hash, node.kind);
                number(hash, node.parentIndex);
                field(hash, node.name);
                field(hash, node.text);
                number(hash, node.attributes.length);
                foreach (ref const attr; node.attributes) {
                    field(hash, attr.name);
                    field(hash, attr.value);
                }
            }
            number(hash, region.sourceNodes.length);
            foreach (origin; region.sourceNodes) number(hash, origin);
            number(hash, region.blocks.length);
            foreach (ref const block; region.blocks) {
                number(hash, block.sourceRoot);
                number(hash, block.sourceEnd);
                number(hash, block.kind);
                number(hash, block.visibleBytes);
                number(hash, block.linkBytes);
                number(hash, block.score);
            }
            number(hash, region.replies.length);
            foreach (ref const reply; region.replies) {
                number(hash, reply.sourceRoot);
                number(hash, reply.parentReply);
                field(hash, reply.author);
                field(hash, reply.timestamp);
                number(hash, reply.authorSource);
                number(hash, reply.timestampSource);
                field(hash, reply.body);
                number(hash, reply.bodySource);
            }
        }
        writeln(toHexString(hash.finish()));
    }
}
