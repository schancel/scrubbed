// Actual V3 ownership stage -> real native similarity stage. Per-source hash
// rows are captured only in the private aggregate Python harness, never stored.
module experiments.html_semantic.post_release_fingerprint_probe;
import composition.compiler : compileJob;
import composition.job_executor : runCompiledJob;
import content.pieces : Content, ContentPiece;
import domain.document : Document, SourceLocator, OutputName;
import domain.document_metadata : encodeDocumentMetadataV2;
import effects.html_semantic_split_stage : semanticSplitKindV1;
import effects.similarity_signature_annotate_stage : similaritySignatureSectionIdV1,
    decodeSimilaritySignaturePayload;
import effects.html_tree : defaultExtractHtmlBytes;
import experiments.html_semantic.generalization_resource_modes : generalizationModeOptions;
import job.json : parseJobJson;
import stages.contract : StageDocument, EventKind;
import crypto.sha256 : sha256Of;
import std.digest : toHexString, LetterCase;
import std.json : JSONValue;
import std.exception : enforce;
import std.stdio : File, writeln;
import std.conv : to;

private string hex(const(ubyte)[] value) {
    return toHexString!(LetterCase.lower)(sha256Of(value)).idup;
}

void main(string[] args) {
    enforce(args.length >= 3 && args.length <= 130);
    auto options = generalizationModeOptions(args[1]);
    enforce(options.length > 0, "invalid probe mode");
    auto spec = parseJobJson(`{"version":3,"stages":[
        {"id":"extract","implementation":"html-ownership-split","options":{"charset":"UTF-8"` ~ options ~ `},"filters":[]},
        {"id":"native-minhash","implementation":"similarity-signature-annotate","options":{},"filters":[]}]}`);
    auto plan = compileJob(spec);
    auto buffer = new ubyte[defaultExtractHtmlBytes + 1];
    foreach (i, path; args[2 .. $]) {
        auto file = File(path, "rb");
        auto bytes = file.rawRead(buffer).idup;
        auto document = Document(SourceLocator("semantic-resource:v1", "private-corpus",
            "https://resource.invalid/capture/" ~ i.to!string ~ ".html"), OutputName("probe.html"));
        auto events = runCompiledJob(StageDocument(document, new Content([ContentPiece.own(bytes)])), plan);
        JSONValue[] emitted;
        size_t failures;
        foreach (event; events) {
            if (event.kind != EventKind.emitted) { ++failures; continue; }
            auto meta = event.payload.metadata;
            string role, signature;
            bool keys;
            foreach (field; meta.extensionFields)
                if (field.key == semanticSplitKindV1) role = cast(string) field.value;
            foreach (section; meta.structuredSections) {
                if (section.sectionId != similaritySignatureSectionIdV1) continue;
                enforce(!signature.length);
                auto decoded = decodeSimilaritySignaturePayload(section.payload);
                keys = decoded.hasKeys;
                enforce(decoded.contentLength == event.payload.content.size);
                signature = hex(section.payload);
            }
            enforce(signature.length);
            emitted ~= JSONValue(["role": JSONValue(role), "content": JSONValue(hex(event.payload.content.copy)),
                "signature": JSONValue(signature), "keys": JSONValue(keys),
                "id": JSONValue(hex(cast(const(ubyte)[])event.payload.document.id.text))]);
        }
        writeln(JSONValue(["input": JSONValue(hex(bytes)), "emitted": JSONValue(emitted),
                          "failures": JSONValue(failures)]).toString);
    }
}
