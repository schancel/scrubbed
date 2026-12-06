// Native sustained executor benchmark, aggregate only. Each worker owns
// a compiled job and results; shared source bytes are immutable.
module experiments.html_semantic.followup_resource_probe;
import composition.compiler : compileJob;
import composition.job_executor : runCompiledJob;
import content.pieces : Content, ContentPiece;
import domain.document : Document, SourceLocator, OutputName;
import domain.document_metadata : encodeDocumentMetadataV2, StandardMetadataKey;
// Stage registration is module-initializer driven. Import the reference
// unconditionally, and opt into the experimental stage in candidate builds.
import effects.html_main_content_markdown_stage;
import effects.html_main_content_stage;
import effects.html_markdown_stage;
import effects.html_metadata_annotate_stage;
version (FollowupDiscussionStage) import effects.html_semantic_split_stage;
version (PriorSemanticStage) import effects.html_semantic_split_stage;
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
version (FollowupAllocationProbe) {
    import experiments.html_semantic.followup_gc_counter : GcRequestCounts,
        gcRequests, gcCounterActive;
    import experiments.html_semantic.followup_lexbor_counter : LexborRequestCounts,
        lexborRequests, installLexborCounter;
}

version (ParallelParseCount)
    import experiments.html_semantic.parallel_parse_counter : nativeParseCalls;

struct Input {
    immutable(ubyte)[] bytes;
    string key;
}
struct Sample {
    long elapsedNs;
    size_t emitted, rejected, quarantined, bytes;
    uint sizeBucket;
    ulong stageGcBytes;
    version (FollowupAllocationProbe) {
        GcRequestCounts stageRequests;
        LexborRequestCounts nativeRequests;
    }
    version (ParallelParseCount) ulong parseCalls;
    long verificationNs;
    ubyte[32] digest, contentDigest, payloadValuesDigest, failedPayloadDigest;
}
struct WorkerResult {
    Sample[] samples;
    ulong gcBytes;
}
shared uint ready, go;

private auto planFor(string stage) {
    // Benchmark-only aliases construct the exact V3 stage pipeline and opt-in
    // table options. Unknown registration/options still fail in compileJob.
    string prefix, extraOptions;
    auto original = stage;
    switch (original) {
        case "ownership-default":
        case "ownership-fused":
        case "ownership-fused-source":
        case "ownership-fused-source-render":
        case "ownership-editorial":
        case "ownership-alternates":
        case "ownership-region":
        case "ownership-discussion":
        case "ownership-all":
        case "ownership-all-source":
            stage = "html-ownership-split";
            break;
        case "metadata-plain":
        case "native-shared-plain":
            stage = "html-main-content";
            break;
        case "native-shared-article":
        case "native-shared-article-all":
        case "native-shared-article-auto":
        case "metadata-article-auto":
        case "metadata-article":
        case "metadata-article-gfm":
        case "metadata-article-spans":
        case "metadata-article-all":
        case "metadata-article-source":
        case "metadata-article-source-all":
            stage = "html-main-content-markdown";
            break;
        case "metadata-discussion":
        case "metadata-discussion-gfm":
        case "metadata-discussion-spans":
        case "metadata-discussion-all":
        case "metadata-discussion-source":
        case "metadata-discussion-source-all":
            stage = "html-discussion-split";
            break;
        case "html-main-content-markdown-all":
            stage = "html-main-content-markdown";
            break;
        case "html-discussion-split-all":
            stage = "html-discussion-split";
            break;
        case "html-markdown-gfm":
        case "html-markdown-spans":
        case "html-markdown-all":
            stage = "html-markdown";
            break;
        default:
            break;
    }
    import std.algorithm : startsWith, endsWith;
    const automaticCharset = original.endsWith("-auto");
    string configuredOptions(string flags) {
        // Every legacy alias continues explicitly UTF-8. Only named -auto
        // modes omit the charset key, exercising released default detection.
        if (!automaticCharset) return `"charset":"UTF-8"` ~ flags;
        return flags.length ? flags[1 .. $] : "";
    }
    if (original.startsWith("metadata-")) {
        string metadataOptions;
        if (original == "metadata-article-source" || original == "metadata-discussion-source" ||
            original == "metadata-article-source-all" || original == "metadata-discussion-source-all")
            metadataOptions = `,"source-url-from-record-key":true,"include-source-identity":true`;
        prefix = `{"id":"source-metadata","implementation":"html-metadata-annotate","options":{` ~
            configuredOptions(metadataOptions) ~ `},"filters":[]},`;
    }
    if (!original.startsWith("ownership-") &&
        (original.endsWith("-gfm") || original.endsWith("-spans") || original.endsWith("-all")))
        extraOptions = `,"gfm-headerless-tables":true`;
    if (!original.startsWith("ownership-") && (original.endsWith("-spans") || original.endsWith("-all")))
        extraOptions ~= `,"gfm-table-spans":true`;
    if (!original.startsWith("ownership-") && original.endsWith("-all"))
        extraOptions ~= `,"preserve-join-controls":true`;
    if (original.startsWith("native-shared-"))
        extraOptions ~= `,"annotate-source-metadata":true`;
    // Ownership modes are explicit actual registration/option combinations, never
    // silently fall back to the previous stages. Default/fused comparisons use
    // the same extraction options; independent modes toggle one evidence lane.
    if (original == "ownership-fused" || original == "ownership-fused-source" || original == "ownership-fused-source-render" ||
        original == "ownership-all" || original == "ownership-all-source")
        extraOptions ~= `,"annotate-source-metadata":true`;
    if (original == "ownership-fused-source" || original == "ownership-fused-source-render" || original == "ownership-all-source")
        extraOptions ~= `,"source-url-from-record-key":true,"include-source-identity":true`;
    if (original == "ownership-editorial" || original == "ownership-all" || original == "ownership-all-source")
        extraOptions ~= `,"owned-editorial":true`;
    if (original == "ownership-alternates" || original == "ownership-all" || original == "ownership-all-source")
        extraOptions ~= `,"include-alternates":true`;
    if (original == "ownership-region" || original == "ownership-all" || original == "ownership-all-source")
        extraOptions ~= `,"include-region-evidence":true`;
    if (original == "ownership-discussion" || original == "ownership-all" || original == "ownership-all-source")
        extraOptions ~= `,"include-discussion-graph":true`;
    // "ownership-all" means all architecture evidence options; explicit
    // source/structure options are a distinct mode, not conflated with them.
    if (original == "ownership-all-source" || original == "ownership-fused-source-render")
        extraOptions ~= `,"gfm-headerless-tables":true,"gfm-table-spans":true,"preserve-join-controls":true`;
    import experiments.html_semantic.generalization_resource_modes : generalizationModeOptions;
    if (auto generalized = generalizationModeOptions(original)) {
        stage = "html-ownership-split";
        extraOptions = generalized;
    }
    auto spec = parseJobJson(`{"version":3,"stages":[` ~ prefix ~ `{"id":"bench","implementation":"` ~ stage ~
        `","options":{` ~ configuredOptions(extraOptions) ~ `},"filters":[]}]}`);
    return compileJob(spec);
}

private Sample runInput(Plan)(const ref Input input, ref Plan plan) {
    Sample result;
    result.sizeBucket = input.bytes.length < 65_536 ? 0 :
        input.bytes.length <= defaultExtractHtmlBytes ? 1 : 2;
    auto document = Document(SourceLocator("semantic-resource:v1", "private-corpus", input.key),
        OutputName("probe.html"));
    auto content = new Content([ContentPiece.own(input.bytes)]);
    StopWatch timer;
    auto stageGcBefore = GC.allocatedInCurrentThread;
    version (FollowupAllocationProbe) {
        auto requestsBefore = gcRequests;
        auto nativeBefore = lexborRequests;
    }
    version (ParallelParseCount) auto parseBefore = nativeParseCalls;
    timer.start();
    auto events = runCompiledJob(StageDocument(document, content), plan);
    timer.stop();
    version (ParallelParseCount) result.parseCalls = nativeParseCalls - parseBefore;
    result.elapsedNs = timer.peek.total!"nsecs";
    result.stageGcBytes = GC.allocatedInCurrentThread - stageGcBefore;
    version (FollowupAllocationProbe) {
        result.stageRequests = gcRequests.delta(requestsBefore);
        result.nativeRequests = lexborRequests.delta(nativeBefore);
    }
    StopWatch verify;
    verify.start();
    // Digest check outside measured executor work. It includes event ordering,
    // output bytes and structured metadata evidence, not source text in logs.
    ubyte[] fingerprint, contentFingerprint, valuesFingerprint, failedFingerprint;
    foreach (ref event; events) {
        contentFingerprint ~= cast(ubyte)event.kind;
        contentFingerprint ~= cast(ubyte)event.isChild;
        contentFingerprint ~= sha256Of(cast(const(ubyte)[])event.childOrdinal.to!string)[];
        valuesFingerprint ~= cast(ubyte)event.kind;
        {
            fingerprint ~= cast(ubyte)event.kind;
            fingerprint ~= cast(ubyte)event.isChild;
            auto ordinal = event.childOrdinal.to!string;
            fingerprint ~= sha256Of(cast(const(ubyte)[])ordinal)[];
            fingerprint ~= sha256Of(cast(const(ubyte)[])event.parentId.text)[];
            fingerprint ~= sha256Of(cast(const(ubyte)[])event.payload.document.id.text)[];
            fingerprint ~= sha256Of(cast(const(ubyte)[])event.payload.document.outputName.text)[];
        }
        enforce(!event.sideOutputs.length, "unexpected terminal side output");
        if (event.kind != EventKind.emitted) {
            if (event.kind == EventKind.quarantined) ++result.quarantined;
            else {
                enforce(event.kind == EventKind.rejected, "unexpected event kind");
                ++result.rejected;
            }
            auto reason = sha256Of(cast(const(ubyte)[])event.reason);
            fingerprint ~= reason[];
            contentFingerprint ~= reason[];
            // Non-emitted payloads carry the stage input. A fused stage may
            // legitimately differ from a prior pipeline here, but each exact
            // mode must replay its raw failed payload and metadata exactly.
            failedFingerprint ~= cast(ubyte)event.kind;
            failedFingerprint ~= reason[];
            failedFingerprint ~= sha256Of(cast(const(ubyte)[])event.payload.document.id.text)[];
            failedFingerprint ~= sha256Of(event.payload.content.copy)[];
            failedFingerprint ~= sha256Of(cast(const(ubyte)[])encodeDocumentMetadataV2(
                event.payload.document.id, event.payload.metadata))[];
            continue;
        }
        ++result.emitted;
        result.bytes += event.payload.content.size;
        {
            const bytesHash = sha256Of(event.payload.content.copy);
            fingerprint ~= bytesHash[];
            contentFingerprint ~= bytesHash[];
            // Cross-stage value parity ignores stage-specific output identities
            // and sourceStage labels, not the values, presence or source-node
            // evidence inside structured payloads. Complete event digest above
            // remains authoritative for deterministic replay and provenance.
            auto payloadMetadata = event.payload.metadata;
            foreach (field; [StandardMetadataKey.title, StandardMetadataKey.author, StandardMetadataKey.date, StandardMetadataKey.url]) {
                bool present = payloadMetadata.hasStandardField(field);
                valuesFingerprint ~= cast(ubyte)present;
                if (present) valuesFingerprint ~= sha256Of(cast(const(ubyte)[])payloadMetadata.standardValue(field))[];
            }
            valuesFingerprint ~= sha256Of(cast(const(ubyte)[])payloadMetadata.extensionFields.length.to!string)[];
            foreach (field; payloadMetadata.extensionFields) {
                valuesFingerprint ~= sha256Of(cast(const(ubyte)[])field.key)[];
                valuesFingerprint ~= sha256Of(field.value)[];
            }
            valuesFingerprint ~= sha256Of(cast(const(ubyte)[])payloadMetadata.structuredSections.length.to!string)[];
            foreach (section; payloadMetadata.structuredSections) {
                valuesFingerprint ~= sha256Of(cast(const(ubyte)[])section.sectionId)[];
                valuesFingerprint ~= sha256Of(section.payload)[];
            }
            auto metadata = encodeDocumentMetadataV2(event.payload.document.id,event.payload.metadata);
            fingerprint ~= sha256Of(cast(const(ubyte)[])metadata)[];
        }
    }
    result.digest = sha256Of(fingerprint);
    result.contentDigest = sha256Of(contentFingerprint);
    result.payloadValuesDigest = sha256Of(valuesFingerprint);
    result.failedPayloadDigest = sha256Of(failedFingerprint);
    verify.stop();
    result.verificationNs = verify.peek.total!"nsecs";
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
        auto before = GC.allocatedInCurrentThread;
        foreach (i; 0 .. docs) {
            auto index = (i + id * 17) % inputs.length;
            samples[i] = runInput(inputs[index],plan);
            enforce(samples[i].digest == expected[index].digest &&
                samples[i].contentDigest == expected[index].contentDigest &&
                samples[i].payloadValuesDigest == expected[index].payloadValuesDigest &&
                samples[i].failedPayloadDigest == expected[index].failedPayloadDigest &&
                samples[i].emitted == expected[index].emitted &&
                samples[i].rejected == expected[index].rejected &&
                samples[i].quarantined == expected[index].quarantined &&
                samples[i].bytes == expected[index].bytes, "nondeterministic stage event");
        }
        results[id].gcBytes = GC.allocatedInCurrentThread - before;
        results[id].samples = samples;
    });
}

void main(string[] args) {
    version (FollowupAllocationProbe) {
        enforce(gcCounterActive, "instrumented build requires --DRT-gcopt=gc:scrubd-bench");
        installLexborCounter();
    }
    enforce(args.length >= 5, "usage: followup-resource-probe IMPLEMENTATION workers docs-per-worker HTML...");
    auto stage = args[1];
    // This is an internal experiment, not a generic job loader: a stage may
    // only be named by a registry key, and options are always identical.
    foreach(c; stage) enforce(c >= 'a' && c <= 'z' ||
        c >= '0' && c <= '9' || c == '-', "invalid implementation key");
    enforce(stage.length && stage.length <= 128, "invalid implementation key");
    auto workers = to!size_t(args[2]), docs = to!size_t(args[3]);
    enforce(workers && workers <= 16 && docs && docs <= 100000 && args.length <= 132,
        "benchmark bounds exceeded");
    Input[] inputs;
    auto buffer = new ubyte[defaultExtractHtmlBytes+1];
    foreach (i,path;args[4 .. $]) {
        auto file=File(path,"rb");
        // Every mode uses the same deterministic synthetic capture URL. This
        // permits explicit source-url-from-record-key resolution without
        // putting real private capture URLs into process arguments or logs.
        inputs ~= Input(file.rawRead(buffer).idup,"https://resource.invalid/capture/" ~ i.to!string ~ ".html");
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
    long[][3] groupedLatency;
    ulong[3] groupedStageGc;
    size_t emitted, rejected, quarantined, bytes;
    ulong gcBytes, stageGcBytes;
    version (FollowupAllocationProbe) {
        GcRequestCounts stageRequests;
        LexborRequestCounts nativeRequests;
    }
    version (ParallelParseCount) ulong parseCalls;
    long stageNs, verificationNs;
    foreach (ref result;results) {
        enforce(result.samples.length==docs,"worker result cardinality mismatch");
        gcBytes += result.gcBytes;
        foreach (ref sample;result.samples) {
            version (ParallelParseCount) parseCalls += sample.parseCalls;
            latency ~= sample.elapsedNs;
            groupedLatency[sample.sizeBucket] ~= sample.elapsedNs;
            groupedStageGc[sample.sizeBucket] += sample.stageGcBytes;
            emitted += sample.emitted;
            rejected += sample.rejected;
            stageGcBytes += sample.stageGcBytes;
            version (FollowupAllocationProbe) {
                stageRequests.add(sample.stageRequests);
                nativeRequests.add(sample.nativeRequests);
            }
            stageNs += sample.elapsedNs;
            verificationNs += sample.verificationNs;
            quarantined += sample.quarantined;
            bytes += sample.bytes;
        }
    }
    sort(latency);
    enforce(latency.length==docs*workers,"missing document attempts");
    ubyte[] expectedFingerprint, expectedContent, expectedPayloadValues, expectedFailures;
    foreach(ref sample; expected) {
        expectedFingerprint ~= sample.digest[];
        expectedContent ~= sample.contentDigest[];
        expectedPayloadValues ~= sample.payloadValuesDigest[];
        expectedFailures ~= sample.failedPayloadDigest[];
    }
    import std.digest : toHexString;
    import std.string : toLower;
    auto cohortHash = toHexString(sha256Of(expectedFingerprint));
    auto cohortDigest = toLower(cohortHash[]);
    auto cohortContent = toHexString(sha256Of(expectedContent));
    auto cohortValues = toHexString(sha256Of(expectedPayloadValues));
    auto cohortFailures = toHexString(sha256Of(expectedFailures));
    JSONValue[string] groupMetrics;
    string[] bucketNames = ["small", "medium", "oversized"];
    foreach(i, ref group; groupedLatency) {
        if (!group.length) continue;
        sort(group);
        groupMetrics[bucketNames[i]] = JSONValue([
            "attempts":JSONValue(group.length),
            "p50_ns":JSONValue(group[(group.length*50-1)/100]),
            "p95_ns":JSONValue(group[(group.length*95-1)/100]),
            "stage_gc_bytes":JSONValue(groupedStageGc[i])]);
    }
    JSONValue[string] result = [
        "size_metrics":JSONValue(groupMetrics),
        "implementation":JSONValue(stage),"workers":JSONValue(workers),
        "attempts":JSONValue(latency.length),"emitted":JSONValue(emitted),
        "rejected":JSONValue(rejected),"quarantined":JSONValue(quarantined),"output_bytes":JSONValue(bytes),
        "wall_ns":JSONValue(wall.peek.total!"nsecs"),
        "p50_ns":JSONValue(latency[(latency.length*50-1)/100]),
        "p95_ns":JSONValue(latency[(latency.length*95-1)/100]),
        "gc_bytes":JSONValue(gcBytes),"stage_gc_bytes":JSONValue(stageGcBytes),
        "stage_ns":JSONValue(stageNs),"verification_ns":JSONValue(verificationNs),
        "cohort_output_sha256":JSONValue(cohortDigest),
        "cohort_content_sha256":JSONValue(toLower(cohortContent[])),
        "cohort_metadata_values_sha256":JSONValue(toLower(cohortValues[])),
        "cohort_failed_payload_sha256":JSONValue(toLower(cohortFailures[])),
        "gc_cycles":JSONValue(gcAfter.numCollections-gcBefore.numCollections),
        "gc_pause_ns":JSONValue((gcAfter.totalPauseTime-gcBefore.totalPauseTime).total!"nsecs"),
        "deterministic_attempts":JSONValue(latency.length)];
    version (FollowupAllocationProbe) {
        result["gc_request_instrumented"] = JSONValue(true);
        result["stage_gc_alloc_requests"] = JSONValue(stageRequests.allocationRequests);
        result["stage_gc_realloc_requests"] = JSONValue(stageRequests.reallocRequests);
        result["stage_gc_extend_requests"] = JSONValue(stageRequests.extendRequests);
        result["stage_gc_extend_successes"] = JSONValue(stageRequests.extendSuccesses);
        result["stage_lexbor_alloc_requests"] = JSONValue(nativeRequests.allocRequests);
        result["stage_lexbor_realloc_requests"] = JSONValue(nativeRequests.reallocRequests);
        result["stage_lexbor_free_requests"] = JSONValue(nativeRequests.freeRequests);
        result["stage_lexbor_requested_bytes"] = JSONValue(nativeRequests.requestedBytes);
    }
    version (ParallelParseCount)
        result["stage_native_parse_calls"] = JSONValue(parseCalls);
    writeln(JSONValue(result).toString);
}
