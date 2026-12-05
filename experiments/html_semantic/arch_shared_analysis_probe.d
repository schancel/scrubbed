// Experiment-only bounded paired parse/analysis probe. No source strings,
// paths or per-document records are printed. The actual fused V3 stage and
// terminal event checks are separately measured by the integration lane.
module effects.arch_shared_analysis_probe;

import effects.html_tree : HtmlFailure, HtmlFailureReason, parseHtml, defaultExtractHtmlBytes;
import effects.html_semantic_features : SemanticNodeFacts, SemanticPageVector,
    analyzeSemanticHtml;
import effects.html_document_analysis : parseHtmlDocument;
import effects.html_metadata_annotate_stage : annotateHtmlMetadataFromTree;
import stages.contract : StageDocument;
import domain.document : Document, SourceLocator, OutputName;
import domain.document_metadata : DocumentMetadata, encodeDocumentMetadataV2;
import content.pieces : Content, ContentPiece;
import core.memory : GC;
import std.datetime.stopwatch : StopWatch;
import std.stdio : writeln;
import std.algorithm : sort;
import std.conv : to;
import std.file : read;
import std.json : JSONValue;
import std.exception : enforce;

version (ParallelParseCount)
    import experiments.html_semantic.parallel_parse_counter : nativeParseCalls;

struct Observation {
    bool parsed;
    HtmlFailure failure;
    bool valid;
    const(SemanticNodeFacts)[] facts;
    SemanticPageVector page = 0;
    DocumentMetadata metadata;
}

// Recreate the two actual source parse boundaries with identical metadata,
// input settings and facts consumers. Deliberate no executor/renderer
// timing: this is specifically the isolated parse+facts reuse hypothesis.
Observation separate(StageDocument input) {
    Observation observation;
    if (input.content.size > defaultExtractHtmlBytes) {
        observation.failure.reason = HtmlFailureReason.rawLimit;
        return observation;
    }
    auto first = parseHtml(input.content.copy(), "UTF-8",
        input.document.source.recordKey, defaultExtractHtmlBytes);
    if (!first.isParsed) {
        observation.failure = first.failure;
        return observation;
    }
    observation.metadata = annotateHtmlMetadataFromTree(input, first.tree, true, true).metadata;
    auto second = parseHtml(input.content.copy(), "UTF-8",
        input.document.source.recordKey, defaultExtractHtmlBytes);
    enforce(second.isParsed, "identical input parse changed");
    const facts = analyzeSemanticHtml(second.tree);
    observation.parsed = true;
    observation.valid = facts.valid;
    observation.facts = facts.nodes;
    observation.page = facts.page;
    return observation;
}

Observation sharedParse(StageDocument input) {
    Observation observation;
    if (input.content.size > defaultExtractHtmlBytes) {
        observation.failure.reason = HtmlFailureReason.rawLimit;
        return observation;
    }
    auto analysis = parseHtmlDocument(input.content.copy(), "UTF-8",
        input.document.source.recordKey, defaultExtractHtmlBytes);
    if (!analysis.isParsed) {
        observation.failure = analysis.failure;
        return observation;
    }
    observation.metadata = annotateHtmlMetadataFromTree(input, analysis.tree, true, true).metadata;
    observation.parsed = true;
    observation.valid = analysis.semantic.valid;
    observation.facts = analysis.semantic.nodes;
    observation.page = analysis.semantic.page;
    return observation;
}

struct Trial {
    Observation output;
    long ns;
    ulong bytes;
    ulong parses;
}

Trial timed(alias run)(StageDocument input) {
    Trial trial;
    auto before = GC.allocatedInCurrentThread;
    version (ParallelParseCount) auto start = nativeParseCalls;
    StopWatch timer;
    timer.start();
    trial.output = run(input);
    timer.stop();
    trial.ns = timer.peek.total!"nsecs";
    trial.bytes = GC.allocatedInCurrentThread - before;
    version (ParallelParseCount) trial.parses = nativeParseCalls - start;
    return trial;
}

struct Summary {
    long[] timing;
    ulong bytes, parses;
    size_t attempts, parsed;
    void add(Trial trial) {
        timing ~= trial.ns;
        bytes += trial.bytes;
        parses += trial.parses;
        ++attempts;
        parsed += trial.output.parsed;
    }
    JSONValue json() {
        sort(timing);
        return JSONValue(["attempts": JSONValue(attempts),
            "parsed": JSONValue(parsed),
            "p50_ns": JSONValue(timing[(timing.length - 1) / 2]),
            "p95_ns": JSONValue(timing[(timing.length - 1) * 95 / 100]),
            "gc_allocated_bytes": JSONValue(bytes),
            "native_parse_entries": JSONValue(parses)]);
    }
}

int main(string[] args) {
    try {
        enforce(args.length > 2, "repeat and source paths required");
        auto repeats = args[1].to!uint;
        enforce(repeats > 0 && repeats <= 32);
        StageDocument[] inputs;
        foreach (i, path; args[2 .. $]) {
            auto bytes = cast(immutable(ubyte)[]) read(path);
            auto doc = Document(SourceLocator("shared-analysis-probe:v1", "fixture",
                "https://example.invalid/input/" ~ i.to!string), OutputName("input.html"));
            inputs ~= StageDocument(doc, new Content([ContentPiece.own(bytes)]));
        }
        Summary baseline, fused;
        foreach (r; 0 .. repeats) foreach (i, input; inputs) {
            Trial a, b;
            if ((r + i) % 2) {
                a = timed!separate(input); b = timed!sharedParse(input);
            } else {
                b = timed!sharedParse(input); a = timed!separate(input);
            }
            enforce(a.output.parsed == b.output.parsed &&
                a.output.failure == b.output.failure &&
                a.output.valid == b.output.valid &&
                a.output.facts == b.output.facts &&
                a.output.page == b.output.page &&
                encodeDocumentMetadataV2(input.document.id, a.output.metadata) ==
                    encodeDocumentMetadataV2(input.document.id, b.output.metadata),
                "metadata/facts parity failure");
            baseline.add(a); fused.add(b);
        }
        writeln(JSONValue(["separate": baseline.json(), "shared": fused.json(),
            "same_input_paths": JSONValue(inputs.length), "repeats": JSONValue(repeats),
            "exact_parity": JSONValue(true)]).toString);
        return 0;
    } catch (Exception) {
        // Source paths/text/errors are private; never emit exception messages.
        writeln("{\"status\":\"private_probe_failed\"}");
        return 1;
    }
}
