// Native sustained executor benchmark, aggregate only. Each worker owns
// a compiled job and results; shared source bytes are immutable.
module experiments.html_semantic.stage_resource_probe;
import composition.compiler : compileJob;
import composition.job_executor : runCompiledJob;
import content.pieces : Content, ContentPiece;
import domain.document : Document, SourceLocator, OutputName;
import domain.document_metadata : encodeDocumentMetadataV2;
import effects.html_main_content_markdown_stage;
import effects.html_semantic_split_stage;
import effects.html_tree : defaultExtractHtmlBytes;
import job.json : parseJobJson;
import stages.contract : StageDocument, EventKind;
import core.atomic : atomicOp, atomicLoad, atomicStore;
import core.thread : Thread;
import core.memory : GC;
import crypto.sha256 : sha256Of;
import std.algorithm : sort;
import std.conv : to;
import std.datetime.stopwatch : StopWatch;
import std.exception : enforce;
import std.stdio : File, writeln;
import std.json : JSONValue;

struct Input {
    immutable(ubyte)[] bytes;
    string key;
}
struct Sample {
    long elapsedNs;
    size_t emitted, quarantined, bytes;
    ubyte[32] digest;
}
struct WorkerResult {
    Sample[] samples;
    size_t gcBytes;
}
shared uint ready, go;

private auto planFor(string stage) {
    auto spec = parseJobJson(`{"version":3,"stages":[{"id":"bench","implementation":"` ~ stage ~
        `","options":{"charset":"UTF-8"},"filters":[]}]}`);
    return compileJob(spec);
}

private Sample runInput(Plan)(const ref Input input, ref Plan plan) {
    Sample result;
    auto document = Document(SourceLocator("semantic-resource:v1", "private-corpus", input.key),
        OutputName("probe.html"));
    auto content = new Content([ContentPiece.own(input.bytes)]);
    StopWatch timer;
    timer.start();
    auto events = runCompiledJob(StageDocument(document, content), plan);
    timer.stop();
    result.elapsedNs = timer.peek.total!"nsecs";
    // Digest check outside measured executor work. It includes event ordering,
    // output bytes and structured metadata evidence, not source text in logs.
    ubyte[] fingerprint;
    foreach (ref event; events) {
        fingerprint ~= cast(ubyte)event.kind;
        fingerprint ~= cast(ubyte)event.isChild;
        auto ordinal = event.childOrdinal.to!string;
        fingerprint ~= sha256Of(cast(const(ubyte)[])ordinal)[];
        fingerprint ~= sha256Of(cast(const(ubyte)[])event.parentId.text)[];
        fingerprint ~= sha256Of(cast(const(ubyte)[])event.payload.document.id.text)[];
        fingerprint ~= sha256Of(cast(const(ubyte)[])event.payload.document.outputName.text)[];
        enforce(!event.sideOutputs.length, "unexpected terminal side output");
        if (event.kind != EventKind.emitted) {
            enforce(event.kind == EventKind.quarantined, "unexpected rejection");
            ++result.quarantined;
            fingerprint ~= sha256Of(cast(const(ubyte)[])event.reason)[];
            continue;
        }
        ++result.emitted;
        result.bytes += event.payload.content.size;
        fingerprint ~= sha256Of(event.payload.content.copy)[];
        auto metadata = encodeDocumentMetadataV2(event.payload.document.id,event.payload.metadata);
        fingerprint ~= sha256Of(cast(const(ubyte)[])metadata)[];
    }
    result.digest = sha256Of(fingerprint);
    return result;
}
private Thread workerThread(size_t id, string stage, const Input[] inputs,
        const Sample[] expected, size_t docs, WorkerResult[] results) {
    // Separate factory invocation gives each closure a distinct worker ID.
    return new Thread({
        auto plan = planFor(stage);
        auto samples = new Sample[docs];
        atomicOp!"+="(ready,1u);
        while (!atomicLoad(go)) Thread.yield();
        auto before = GC.stats.allocatedInCurrentThread;
        foreach (i; 0 .. docs) {
            auto index = (i + id * 17) % inputs.length;
            samples[i] = runInput(inputs[index],plan);
            enforce(samples[i].digest == expected[index].digest &&
                samples[i].emitted == expected[index].emitted &&
                samples[i].quarantined == expected[index].quarantined &&
                samples[i].bytes == expected[index].bytes, "nondeterministic stage event");
        }
        results[id].gcBytes = GC.stats.allocatedInCurrentThread - before;
        results[id].samples = samples;
    });
}

void main(string[] args) {
    enforce(args.length >= 5, "usage: stage-resource-probe legacy|semantic workers docs-per-worker HTML...");
    auto stage = args[1] == "legacy" ? "html-main-content-markdown" : "html-semantic-split";
    enforce(args[1] == "legacy" || args[1] == "semantic", "invalid stage mode");
    auto workers = to!size_t(args[2]), docs = to!size_t(args[3]);
    enforce(workers && workers <= 16 && docs && docs <= 100000 && args.length <= 132,
        "benchmark bounds exceeded");
    Input[] inputs;
    auto buffer = new ubyte[defaultExtractHtmlBytes+1];
    foreach (i,path;args[4 .. $]) {
        auto file=File(path,"rb");
        inputs ~= Input(file.rawRead(buffer).idup,i.to!string);
    }
    auto plan = planFor(stage);
    auto expected = new Sample[inputs.length];
    foreach (i,ref input; inputs) expected[i] = runInput(input,plan);
    auto results = new WorkerResult[workers];
    Thread[] threads;
    foreach(i; 0 .. workers) {
        threads ~= workerThread(i,stage,inputs,expected,docs,results);
        threads[$-1].start();
    }
    while (atomicLoad(ready) < workers) Thread.yield();
    auto gcBefore=GC.profileStats;
    StopWatch wall;
    wall.start();
    atomicStore(go,1u);
    foreach (thread;threads) thread.join();
    wall.stop();
    auto gcAfter=GC.profileStats;
    long[] latency;
    size_t emitted, quarantined, bytes, gcBytes;
    foreach (ref result;results) {
        enforce(result.samples.length==docs,"worker result cardinality mismatch");
        gcBytes += result.gcBytes;
        foreach (ref sample;result.samples) {
            latency ~= sample.elapsedNs;
            emitted += sample.emitted;
            quarantined += sample.quarantined;
            bytes += sample.bytes;
        }
    }
    sort(latency);
    enforce(latency.length==docs*workers,"missing document attempts");
    writeln(JSONValue([
        "mode":JSONValue(args[1]),"workers":JSONValue(workers),
        "attempts":JSONValue(latency.length),"emitted":JSONValue(emitted),
        "quarantined":JSONValue(quarantined),"output_bytes":JSONValue(bytes),
        "wall_ns":JSONValue(wall.peek.total!"nsecs"),
        "p50_ns":JSONValue(latency[(latency.length*50-1)/100]),
        "p95_ns":JSONValue(latency[(latency.length*95-1)/100]),
        "gc_bytes":JSONValue(gcBytes),
        "gc_cycles":JSONValue(gcAfter.numCollections-gcBefore.numCollections),
        "gc_pause_ns":JSONValue((gcAfter.totalPauseTime-gcBefore.totalPauseTime).total!"nsecs"),
        "deterministic_attempts":JSONValue(latency.length)]).toString);
}
