/// Independent authored-only comparator: actual compiled native events versus
/// restored Parquet columns, not a self-comparison of encoded row bytes.
module experiments.columnar.native_roundtrip_check;

import effects.columnar_transport;
import domain.document : Document, SourceLocator, OutputName;
import domain.document_metadata : StandardMetadataKey;
import composition.job_executor : runCompiledJob;
import content.pieces : Content, ContentPiece;
import stages.contract : StageDocument, StageEvent, EventKind;
import std.exception : enforce;
import std.stdio : writeln;
import std.algorithm.searching : canFind;

struct ExpectedRoot {
    StageEvent[] events;
    bool absent;
}

int main(string[] args) {
    enforce(args.length == 8, "input, output, profile, commit, executable SHA, sourceAuthors, sourceRegion");
    auto ctx = ExportContext(args[3], args[4], args[5], "fixture-approval",
        args[6] == "true", args[7] == "true");
    auto job = compileProfile(ctx);
    ExpectedRoot[] expected;
    scanRows(args[1], inputSchema, 32, (cells) {
        if (cells[6].isNull) expected ~= ExpectedRoot([], true);
        else {
            auto source = SourceLocator(cells[2].text, cells[3].text, cells[4].text);
            auto doc = Document(source, OutputName("source.html"));
            auto content = new Content([ContentPiece.own(cells[6].bytes)]);
            expected ~= ExpectedRoot(runCompiledJob(StageDocument(doc, content), job));
        }
    });
    long retained, withheld, regional, signature, alternate, reader, conventional, fallback;
    scanRows(args[2], eventSchema(), 64, (row) {
        auto root = &expected[cast(size_t)row[C.inputOrdinal].integer];
        if (root.absent) {
            enforce(row[C.status].text == "null-input" && row[C.content].isNull);
            return;
        }
        auto ev = &root.events[cast(size_t)row[C.eventOrdinal].integer];
        enforce(row[C.eventCount].integer == root.events.length && row[C.documentId].text == ev.payload.document.id.text);
        if (ev.isChild) {
            enforce(row[C.parentId].text == ev.parentId.text && row[C.childOrdinal].integer == ev.childOrdinal);
        }
        else enforce(row[C.parentId].isNull && row[C.childOrdinal].isNull);
        string role;
        foreach (ref field; ev.payload.metadata.extensionFields)
            if (field.key == "semantic-document-kind") role = cast(string)field.value;
        if (ev.kind == EventKind.emitted && (ctx.profile == rootProfile || role == "article")) {
            enforce(row[C.contentState].text == "present" && row[C.content].bytes == ev.payload.content.copy());
            auto restored = admittedMetadata(row, ctx, job.identity);
            foreach (key; [StandardMetadataKey.title, StandardMetadataKey.author, StandardMetadataKey.date, StandardMetadataKey.url]) {
                auto allowed = key != StandardMetadataKey.author || ctx.sourceAuthors;
                if (allowed && ev.payload.metadata.hasStandardField(key)) {
                    enforce(restored.standardValue(key) == ev.payload.metadata.standardValue(key));
                    enforce(restored.standardSourceStage(key) == ev.payload.metadata.standardSourceStage(key));
                } else enforce(!restored.hasStandardField(key));
            }
            foreach (ref section; restored.structuredSections) {
                bool equal;
                foreach (ref native; ev.payload.metadata.structuredSections)
                    if (section.sectionId == native.sectionId) {
                        equal = section.payload == native.payload && section.sourceStage == native.sourceStage;
                        if (section.sectionId == "ownership-region:v1") ++regional;
                        if (section.sectionId == "similarity-signature-v1") ++signature;
                    }
                enforce(equal, "opaque native evidence differs");
            }
            ++retained;
        } else {
            enforce(row[C.content].isNull && row[C.signature].isNull && row[C.region].isNull);
            if (ev.kind == EventKind.emitted) ++withheld;
        }
        foreach (ref native; ev.payload.metadata.structuredSections) {
            if (native.sectionId == "alternate-representations:v1" &&
                    (cast(string)native.payload).canFind("RESTRICTED ALTERNATE")) ++alternate;
            if (native.sectionId == "discussion-graph:v1" &&
                    (cast(string)native.payload).canFind("PRIVATE READER")) ++reader;
        }
        if (ctx.profile == generalizedOwnershipProfile && row[C.inputOrdinal].integer >= 10) {
            auto body = cast(string) ev.payload.content.copy();
            enforce(role == "other" && row[C.contentState].text == "withheld");
            enforce(row[C.inputOrdinal].integer == 10 ?
                body.canFind("First, the independent engineering team") && body.canFind("Second, residents asked") :
                body.canFind("市民代表在公开会议上") && body.canFind("公共会议记录明确"));
            ++fallback;
        }
        if (ctx.profile == generalizedOwnershipProfile && row[C.inputOrdinal].integer == 8) {
            enforce(role == "forum" && row[C.contentState].text == "withheld");
            foreach (ref native; ev.payload.metadata.structuredSections)
                if (native.sectionId == "discussion-graph:v1" &&
                    (cast(string)native.payload).canFind("PRIVATE READER 1") &&
                    (cast(string)native.payload).canFind("PRIVATE READER 2"))
                    ++conventional;
        }
    });
    if (ctx.profile == generalizedOwnershipProfile) enforce(conventional == 1 && fallback == 2);
    enforce(retained > 0 && signature == retained, "positive native signature denominator");
    if (isOwnershipProfile(ctx.profile)) {
        enforce(withheld > 0 && reader > 0 && alternate > 0, "positive restricted reader and alternate denominator");
        if (ctx.sourceRegion) enforce(regional > 0, "positive native source-region denominator");
    }
    writeln("native roundtrip retained=", retained, " signatures=", signature,
        " source_regions=", regional, " reader_payloads_withheld=", reader,
        " alternate_payloads_withheld=", alternate, " emitted_restricted_rows=", withheld,
        " conventional_forum_graphs_withheld=", conventional, " unclassified_fallbacks_withheld=", fallback);
    return 0;
}
