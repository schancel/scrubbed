// Offline adapter. stdout is private probe data including raw source text;
// feed it directly to the aggregate evaluator, never to a public log.
module experiments.html_semantic.stage_probe;

import composition.compiler : compileJob;
import composition.job_executor : runCompiledJob;
import content.pieces : Content, ContentPiece;
import domain.document : Document, SourceLocator, OutputName;
import effects.html_semantic_split_stage : semanticSplitKindV1, semanticSplitSectionV1;
import job.json : parseJobJson;
import stages.contract : StageDocument, EventKind;
import std.exception : enforce;
import effects.html_tree : defaultExtractHtmlBytes;
import std.json : JSONValue, JSONType, parseJSON;
import std.stdio : writeln, File;

void main(string[] args) {
    bool independent = args.length > 1 && args[1] == "--independent-discussion";
    auto implementation = independent ? "html-discussion-split" : "html-semantic-split";
    auto spec = parseJobJson(`{"version":3,"stages":[
        {"id":"semantic-v1","implementation":"` ~ implementation ~ `","options":{"charset":"UTF-8"},"filters":[]}]}`);
    auto plan = compileJob(spec);
    auto buffer = new ubyte[defaultExtractHtmlBytes + 1];
    foreach (path; args[(independent ? 2 : 1) .. $]) {
        auto document = Document(SourceLocator("offline-semantic-probe:v1", "private-corpus", path),
            OutputName("probe.html"));
        auto file = File(path, "rb");
        auto rawHtml = file.rawRead(buffer);
        auto input = StageDocument(document, new Content([ContentPiece.own(rawHtml)]));
        auto events = runCompiledJob(input, plan);
        JSONValue result = JSONValue.emptyObject;
        result["status"] = JSONValue("emitted");
        JSONValue[] docs;
        foreach (ref event; events) {
            if (event.kind != EventKind.emitted) {
                result["status"] = JSONValue(event.reason);
                continue;
            }
            auto payload = event.payload;
            string kind;
            JSONValue section;
            foreach (entry; payload.metadata.extensionFields)
                if (entry.key == semanticSplitKindV1) kind = cast(string) entry.value;
            foreach (entry; payload.metadata.structuredSections)
                if (entry.sectionId == semanticSplitSectionV1)
                    section = parseJSON(cast(string) entry.payload);
            enforce(kind.length && section.type == JSONType.object, "semantic child lacks evidence");
            JSONValue item = JSONValue.emptyObject;
            item["type"] = JSONValue(kind);
            item["text"] = JSONValue(cast(string) payload.content.copy);
            item["selection"] = section["selection"];
            item["kindEvidence"] = section["kindEvidence"];
            if (auto evidence = "articleEvidence" in section.object)
                item["articleEvidence"] = *evidence;
            auto rawReplies = section["replies"].array;
            JSONValue[] replies;
            foreach (i, ref raw; rawReplies) {
                JSONValue reply = JSONValue.emptyObject;
                reply["id"] = raw["sourceRoot"];
                auto parent = raw["parentReply"];
                if (parent.type == JSONType.null_) reply["parent_id"] = JSONValue(null);
                else {
                    auto parentIndex = parent.integer;
                    enforce(parentIndex >= 0 && parentIndex < i, "invalid reply parent");
                    reply["parent_id"] = rawReplies[cast(size_t)parentIndex]["sourceRoot"];
                }
                reply["author"] = raw["author"];
                reply["timestamp"] = raw["timestamp"];
                reply["bodySource"] = raw["bodySource"];
                reply["text"] = raw["body"].type == JSONType.null_ ? JSONValue("") : raw["body"];
                replies ~= reply;
            }
            item["replies"] = JSONValue(replies);
            docs ~= item;
        }
        result["documents"] = JSONValue(docs);
        writeln(result.toString);
    }
}
