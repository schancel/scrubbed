/// Single-worker paired native V3 jobs. A normal build measures wall-clock
/// stage execution; a separately linked counted build measures actual native
/// parse entry calls. All output is aggregate-only. No source paths or text.
module experiments.html_main_content.shared_parse_probe;

import composition.compiler : compileJob, CompiledJob;
import composition.job_executor : runCompiledJob;
import content.pieces : Content, ContentPiece;
import domain.document : Document, OutputName, SourceLocator;
import domain.document_metadata : DocumentMetadata,
    encodeDocumentMetadataV2;
import effects.html_metadata_annotate_stage;
import effects.html_main_content_stage;
import effects.html_main_content_markdown_stage;
import effects.html_tree : defaultExtractHtmlBytes;
import job.json : parseJobJson;
import stages.contract : EventKind, StageDocument, StageEvent;
import core.memory : GC;
import std.algorithm : sort;
import std.conv : to;
import std.datetime.stopwatch : StopWatch;
import std.exception : enforce;
import std.file : read;
import std.json : JSONValue;
import std.stdio : writeln;

version (SharedParseCount)
    import experiments.html_main_content.shared_parse_counter : nativeParseCalls;

struct Observation {
    StageEvent event;
    long nanoseconds;
    ulong allocated;
    ulong parses;
}

Observation observe(StageDocument document, const ref CompiledJob plan) {
    Observation result;
    auto before = GC.allocatedInCurrentThread;
    version (SharedParseCount) auto start = nativeParseCalls;
    StopWatch timer;
    timer.start();
    auto events = runCompiledJob(document, plan);
    timer.stop();
    result.nanoseconds = timer.peek.total!"nsecs";
    result.allocated = GC.allocatedInCurrentThread - before;
    version (SharedParseCount) result.parses = nativeParseCalls - start;
    enforce(events.length == 1, "route must yield exactly one event");
    result.event = events[0];
    return result;
}

struct Summary {
    long[] timings;
    ulong bytes, parses, emitted, quarantined;
    void add(Observation result) {
        timings ~= result.nanoseconds;
        bytes += result.allocated;
        parses += result.parses;
        emitted += result.event.kind == EventKind.emitted;
        quarantined += result.event.kind == EventKind.quarantined;
    }
    JSONValue report() {
        sort(timings);
        auto fields = [
            "attempts": JSONValue(timings.length),
            "emitted": JSONValue(emitted), "quarantined": JSONValue(quarantined),
            "p50_ns": JSONValue(timings[(timings.length - 1) / 2]),
            "p95_ns": JSONValue(timings[(timings.length - 1) * 95 / 100]),
            "gc_allocated_bytes": JSONValue(bytes)];
        version (SharedParseCount)
            fields["native_parse_entries"] = JSONValue(parses);
        return JSONValue(fields);
    }
}

CompiledJob plan(string stage, bool fused) {
    string beginJob = `{"version":3,"stages":[`;
    string annotation = `{"id":"meta","implementation":"html-metadata-annotate",` ~
        `"options":{"charset":"UTF-8"},"filters":[]},`;
    string extract = `{"id":"extract","implementation":"` ~ stage ~
        `","options":{"charset":"UTF-8"` ~
        (fused ? `,"annotate-source-metadata":true` : "") ~ `},"filters":[]}]}`;
    auto spec = parseJobJson(beginJob ~ (fused ? "" : annotation) ~ extract);
    return compileJob(spec);
}

int main(string[] args) {
    enforce(args.length >= 4, "repeat stage html-file...");
    auto repeats = args[1].to!uint;
    enforce(repeats > 0 && repeats <= 128, "repeat outside benchmark bounds");
    auto stage = args[2];
    enforce(stage == "html-main-content" || stage == "html-main-content-markdown");
    auto sequential = plan(stage, false);
    auto fused = plan(stage, true);

    StageDocument[] documents;
    auto prior = DocumentMetadata.empty().withExtensionField("fixture",
        cast(immutable(ubyte)[]) "retained", "benchmark-fixture");
    foreach (i, path; args[3 .. $]) {
        auto raw = cast(immutable(ubyte)[]) read(path);
        auto document = Document(SourceLocator("shared-parse-probe:v1", "fixture",
            i.to!string), OutputName("article.txt"));
        documents ~= StageDocument(document, new Content([ContentPiece.own(raw)]), prior);
    }
    // Explicit cases for parse/decode/selector boundaries in addition to
    // the real corpus. The abstention has selected metadata in the head.
    foreach (i, raw; [cast(const(ubyte)[]) "<title>Source Title</title><nav>Home About</nav>",
            new ubyte[defaultExtractHtmlBytes + 1], cast(const(ubyte)[]) [0xff,0xff]]) {
        auto document = Document(SourceLocator("shared-parse-probe:v1", "fixture",
            "guard-" ~ i.to!string), OutputName("article.txt"));
        documents ~= StageDocument(document, new Content([ContentPiece.own(raw)]), prior);
    }

    Summary a, b;
    size_t differentFailureMetadata;
    foreach (r; 0 .. repeats) foreach (i, input; documents) {
        Observation x, y;
        if ((r + i) % 2 == 0) {
            x = observe(input, sequential);
            y = observe(input, fused);
        } else {
            y = observe(input, fused);
            x = observe(input, sequential);
        }
        enforce(x.event.kind == y.event.kind && x.event.reason == y.event.reason);
        enforce(x.event.payload.document.id == y.event.payload.document.id);
        enforce(x.event.payload.content.copy() == y.event.payload.content.copy());
        if (x.event.kind == EventKind.emitted) {
            enforce(encodeDocumentMetadataV2(input.document.id, x.event.payload.metadata) ==
                encodeDocumentMetadataV2(input.document.id, y.event.payload.metadata),
                "successful metadata bytes/provenance differ");
        } else {
            enforce(y.event.kind == EventKind.quarantined);
            enforce(y.event.payload.metadata == input.metadata,
                "failed fused route changed metadata before commit");
            differentFailureMetadata += x.event.payload.metadata != y.event.payload.metadata;
            if (i == documents.length - 3)
                enforce(x.event.payload.metadata != input.metadata,
                    "synthetic selector must annotate before sequential abstention");
            if (i >= documents.length - 2)
                enforce(x.event.payload.metadata == input.metadata,
                    "preparse guards must not annotate either path");
        }
        // A successful first stage of the sequential job invokes the parser
        // twice total, even when selection later abstains; fused calls once.
        // Pre-parse guards call zero. Parser failures may call once for both.
        version (SharedParseCount) {
            enforce(y.parses <= 1 && x.parses <= 2);
            if (x.event.kind == EventKind.emitted || i == documents.length - 3)
                enforce(x.parses == 2 && y.parses == 1);
            if (i >= documents.length - 2)
                enforce(x.parses == 0 && y.parses == 0);
        }
        a.add(x);
        b.add(y);
    }
    version (SharedParseCount) enum counted = true;
    else enum counted = false;
    writeln(JSONValue(["stage": JSONValue(stage), "counted": JSONValue(counted),
        "documents": JSONValue(documents.length), "repeats": JSONValue(repeats),
        "sequential": a.report(), "fused": b.report(),
        "different_failure_metadata": JSONValue(differentFailureMetadata),
        "success_and_failure_content_parity": JSONValue(true),
        "success_metadata_parity": JSONValue(true)]).toString());
    return 0;
}
