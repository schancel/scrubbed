// Private offline probe for exact frozen ablations. stdout contains source
// text: only consume it through aggregate evaluation, never a public log.
module experiments.html_semantic.architecture_quality_probe;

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
    enforce(args.length >= 4 && (args.length - 4) % 2 == 0, "expected mode, extraction options, metadata options and path/url pairs");
    const mode = args[1];
    const ownership = mode == "ownership";
    const independent = mode == "discussion" || ownership;
    const legacyComments = mode == "legacy-mixed";
    const metadataOnly = mode == "metadata";
    enforce(independent || legacyComments || metadataOnly || mode == "article", "unknown extraction mode");
    version(FollowupDiscussionStage) {} else
        enforce(!independent, "discussion stage not present in this revision");
    const implementation = ownership ? "html-ownership-split" : independent ? "html-discussion-split" : "html-main-content-markdown";
    auto extractOptions = parseJSON(args[2]);
    auto metadataOptions = parseJSON(args[3]);
    enforce(extractOptions.type == JSONType.object && metadataOptions.type == JSONType.object, "expected option objects");
    extractOptions["charset"] = JSONValue("UTF-8");
    metadataOptions["charset"] = JSONValue("UTF-8");
    auto job = `{"version":3,"stages":[`;
    const fused = ownership && extractOptions.object.get("annotate-source-metadata", JSONValue(false)).boolean;
    if (!fused) job ~= `{"id":"source-metadata","implementation":"html-metadata-annotate","options":` ~ metadataOptions.toString ~ `,"filters":[]}`;
    if (!metadataOnly) job ~= (fused ? "" : ",") ~ `{"id":"extract","implementation":"` ~ implementation ~ `","options":` ~ extractOptions.toString ~ `,"filters":[]}`;
    auto spec = parseJobJson(job ~ `]}`);
    auto plan = compileJob(spec);
    auto buffer = new ubyte[defaultExtractHtmlBytes + 1];
    for (size_t argIndex=4; argIndex<args.length; argIndex+=2) {
        auto path=args[argIndex];
        auto sourceUrl=args[argIndex+1];
        auto file = File(path,"rb");
        auto raw = file.rawRead(buffer);
        auto identity = Document(SourceLocator("offline-parallel-quality:v1","private-corpus",sourceUrl),OutputName("probe.html"));
        auto events = runCompiledJob(StageDocument(identity,new Content([ContentPiece.own(raw)])),plan);
        JSONValue result = JSONValue.emptyObject;
        result["status"] = JSONValue("emitted");
        JSONValue[] docs;
        foreach (ref event; events) {
            if(event.kind != EventKind.emitted) { result["status"] = JSONValue(event.reason); continue; }
            auto payload = event.payload;
            JSONValue item = JSONValue.emptyObject;
            item["type"] = JSONValue("article");
            item["text"] = JSONValue(metadataOnly ? "" : cast(string)payload.content.copy);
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
                "modified_date":"", "site_name":"", "publisher_name":"", "declared_language":""]);
            foreach(ref entry; meta.extensionFields) {
                if(entry.key == htmlMetadataAnnotateModifiedDateKeyV1) metadata["modified_date"] = JSONValue(cast(string)entry.value);
                if(entry.key == htmlMetadataAnnotateSiteNameKeyV1) metadata["site_name"] = JSONValue(cast(string)entry.value);
                if(entry.key == "publisher-name") metadata["publisher_name"] = JSONValue(cast(string)entry.value);
                if(entry.key == "declared-language") metadata["declared_language"] = JSONValue(cast(string)entry.value);
            }
            item["metadata"] = metadata;
            if(ownership) {
                foreach(entry; meta.structuredSections)
                    if(entry.sectionId == "ownership-region:v1" ||
                       entry.sectionId == "discussion-graph:v1" ||
                       entry.sectionId == "alternate-representations:v1")
                        item[entry.sectionId] = parseJSON(cast(string)entry.payload);
            }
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
