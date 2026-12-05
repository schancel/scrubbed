// Private offline probe for exact frozen ablations. stdout contains source
// text: only consume it through aggregate evaluation, never a public log.
module experiments.html_semantic.followup_quality_probe;

import composition.compiler : compileJob;
import composition.job_executor : runCompiledJob;
import content.pieces : Content, ContentPiece;
import domain.document : Document, SourceLocator, OutputName;
import domain.document_metadata : StandardMetadataKey;
import effects.html_main_content : extractMainContent;
import effects.html_main_content_markdown_stage;
import effects.html_metadata_annotate_stage;
import effects.html_tree : defaultExtractHtmlBytes, parseHtml;
version(FollowupDiscussionStage)
    import effects.html_semantic_split_stage : semanticSplitKindV1, semanticSplitSectionV1;
import job.json : parseJobJson;
import stages.contract : StageDocument, EventKind;
import std.exception : enforce;
import std.json : JSONValue, JSONType, parseJSON;
import std.stdio : writeln, File;

void main(string[] args) {
    enforce(args.length >= 2, "expected extraction mode");
    const mode = args[1];
    const independent = mode == "discussion";
    const legacyComments = mode == "legacy-mixed";
    enforce(independent || legacyComments || mode == "article", "unknown extraction mode");
    version(FollowupDiscussionStage) {} else
        enforce(!independent, "discussion stage not present in this revision");
    const implementation = independent ? "html-discussion-split" : "html-main-content-markdown";
    auto spec = parseJobJson(`{"version":3,"stages":[
        {"id":"source-metadata","implementation":"html-metadata-annotate","options":{"charset":"UTF-8"},"filters":[]},
        {"id":"extract","implementation":"` ~ implementation ~ `","options":{"charset":"UTF-8"},"filters":[]}]}`);
    auto plan = compileJob(spec);
    auto buffer = new ubyte[defaultExtractHtmlBytes + 1];
    foreach(path; args[2..$]) {
        auto file = File(path,"rb");
        auto raw = file.rawRead(buffer);
        auto identity = Document(SourceLocator("offline-followup-quality:v1","private-corpus",path),OutputName("probe.html"));
        auto events = runCompiledJob(StageDocument(identity,new Content([ContentPiece.own(raw)])),plan);
        JSONValue result = JSONValue.emptyObject;
        result["status"] = JSONValue("emitted");
        JSONValue[] docs;
        foreach (ref event; events) {
            if(event.kind != EventKind.emitted) { result["status"] = JSONValue(event.reason); continue; }
            auto payload = event.payload;
            JSONValue item = JSONValue.emptyObject;
            item["type"] = JSONValue("article");
            item["text"] = JSONValue(cast(string)payload.content.copy);
            item["text_format"] = JSONValue("markdown");
            auto meta = payload.metadata;
            string standard(StandardMetadataKey key) {
                return meta.hasStandardField(key) ? meta.standardValue(key) : "";
            }
            JSONValue metadata = JSONValue([
                "title":standard(StandardMetadataKey.title),
                "author":standard(StandardMetadataKey.author),
                "publish_date":standard(StandardMetadataKey.date),
                "canonical_url":standard(StandardMetadataKey.url),
                "modified_date":"", "site_name":""]);
            foreach(ref entry; meta.extensionFields) {
                if(entry.key == htmlMetadataAnnotateModifiedDateKeyV1) metadata["modified_date"] = JSONValue(cast(string)entry.value);
                if(entry.key == htmlMetadataAnnotateSiteNameKeyV1) metadata["site_name"] = JSONValue(cast(string)entry.value);
            }
            item["metadata"] = metadata;
            version(FollowupDiscussionStage) if(independent) {
                string kind;
                JSONValue section;
                foreach(entry; meta.extensionFields)
                    if(entry.key == semanticSplitKindV1) kind = cast(string)entry.value;
                foreach(entry; meta.structuredSections)
                    if(entry.sectionId == semanticSplitSectionV1) section = parseJSON(cast(string)entry.payload);
                enforce(kind.length && section.type==JSONType.object,"split child lacks evidence");
                item["type"] = JSONValue(kind);
                item["selection"] = section["selection"];
                auto replies = section["replies"].array;
                JSONValue[] shaped;
                foreach(i, ref r; replies) {
                    JSONValue reply = JSONValue.emptyObject;
                    reply["id"] = r["sourceRoot"];
                    auto parent = r["parentReply"];
                    if(parent.type == JSONType.null_) reply["parent_id"] = JSONValue(null);
                    else {
                        enforce(parent.integer>=0 && parent.integer<i,"invalid reply parent");
                        reply["parent_id"] = replies[cast(size_t)parent.integer]["sourceRoot"];
                    }
                    reply["author"] = r["author"];
                    reply["timestamp"] = r["timestamp"];
                    reply["text"] = r["body"].type==JSONType.null_?JSONValue(""):r["body"];
                    shaped ~= reply;
                }
                item["replies"] = JSONValue(shaped);
            }
            docs ~= item;
        }
        // The legacy opt-in bounded comments extension supplies plain text,
        // not structured posts. Keep the actual stage article Markdown as
        // the editorial channel; this optional auxiliary comparison is not
        // part of native timing measurements.
        if(legacyComments) {
            auto parsed = parseHtml(raw, "UTF-8", path, defaultExtractHtmlBytes);
            if(parsed.isParsed) {
                auto old = extractMainContent(parsed.tree,true);
                if(old.comments.length)
                    docs ~= JSONValue(["type":"discussion","text":old.comments,"text_format":"plain"]);
            }
        }
        result["documents"] = JSONValue(docs);
        writeln(result.toString);
    }
}
