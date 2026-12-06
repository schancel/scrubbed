/// Explicit, versioned private-to-licensed editorial event projection.
/// Explicit experimental effect library; never implicitly exports a whole
/// DocumentMetadata, sidecar, reader/alternate payload, or raw failed input.
module effects.columnar_transport;

import parquet.reader : ParquetReader, ReaderOptions, ColumnDescriptor;
import parquet.writer : ParquetWriter, WriterOptions, Compression, ColumnType,
    ColumnSpec, ParquetValue;
import parquet.thrift_codec : PhysicalType, ConvertedType;
import composition.compiler : compileJob, CompiledJob;
import composition.job_executor : runCompiledJob;
import content.pieces : Content, ContentPiece;
import crypto.sha256 : Sha256, sha256Of;
import domain.document : Document, DocumentId, SourceLocator, OutputName;
import domain.document_metadata : DocumentMetadata, StandardMetadataKey,
    maxStandardValueBytes, maxStructuredSectionPayloadBytes;
import domain.similarity_signature : similaritySignatures, maxSimilarityInputBytes;
import effects.html_main_content_markdown_stage;
import effects.html_semantic_split_stage;
import effects.similarity_signature_annotate_stage :
    similaritySignatureSectionIdV1, similaritySignatureAnnotateStageKeyV1,
    decodeSimilaritySignaturePayload, encodeSimilaritySignaturePayload;
import job.json : parseJobJson;
import stages.contract : StageDocument, StageEvent, EventKind;
import std.exception : enforce;
import std.utf : validate;
import std.algorithm.searching : canFind;
import std.digest : toHexString, LetterCase;
import std.json : parseJSON, JSONType, JSONValue, JSONOptions;

/// Bound even a genuine valid compressed file; row-group decoded bytes are
/// also enforced by a per-column page-header budget against its footer.
enum maxFileBytes = 512L * 1024 * 1024;
enum maxFooterBytes = 8L * 1024 * 1024;
enum maxGroupBytes = 12L * 1024 * 1024;
enum maxGroupRows = 2048L;
enum maxGroups = 2048;
enum maxInputRows = 100_000L;
enum maxOutputRows = 1_600_000L;
enum maxEvents = 16L;
enum maxCellBytes = 2L * 1024 * 1024;
enum maxSourceBytes = 1024L * 1024;
enum maxRootProjectionBytes = 8L * 1024 * 1024;
enum rootProfile = "licensed-main-content-markdown:v1";
enum ownershipProfile = "licensed-ownership-all9:v1";
enum generalizedOwnershipProfile = "licensed-ownership-generalized:v1";

bool isOwnershipProfile(string profile) {
    return profile == ownershipProfile || profile == generalizedOwnershipProfile;
}
enum policyVersion = "licensed-editorial-fields:v1";
enum ownershipStageId = "owned";
enum schemaVersion = 1;

alias CT = ColumnType;
alias PV = ParquetValue;
enum inputSchema = [
    ColumnSpec("schema_version", CT.int32, false),
    ColumnSpec("capture_id", CT.string_, false),
    ColumnSpec("dataset_namespace", CT.string_, false),
    ColumnSpec("source_key", CT.string_, false),
    ColumnSpec("record_key", CT.string_, false),
    ColumnSpec("observed_at", CT.timestampMicrosUtc, false),
    ColumnSpec("input", CT.binary)
];

/// A single row per terminal event, including deliberately withheld child
/// events and an explicit null-input outcome. No nested Parquet representation
/// is implied. Evidence is opaque native binary in typed nullable columns.
enum C : size_t {
    version_, policy, profile, jobId, commit, executableSha, approval,
    sourceAuthors, sourceRegion, inputOrdinal, captureId, namespace_, sourceKey,
    recordKey, observedAt, rootId, documentId, parentId, childOrdinal,
    eventOrdinal, eventCount, status, role, contentState, content, contentBytes,
    contentSha, titleState, title, titleStage, authorState, author, authorStage,
    dateState, date, dateStage, urlState, url, urlStage, signatureState,
    signature, signatureStage, regionState, region, regionStage,
    count
}

private ColumnSpec spec(string name, CT type, bool nullable = false) {
    return ColumnSpec(name, type, nullable);
}

ColumnSpec[] eventSchema() {
    ColumnSpec[] schema = [
        spec("schema_version", CT.int32), spec("policy", CT.string_),
        spec("profile", CT.string_), spec("job_id", CT.string_),
        spec("producer_commit", CT.string_), spec("producer_executable_sha256", CT.string_),
        spec("approval_id", CT.string_), spec("source_authors", CT.boolean),
        spec("source_region", CT.boolean), spec("input_ordinal", CT.int64),
        spec("capture_id", CT.string_), spec("dataset_namespace", CT.string_),
        spec("source_key", CT.string_), spec("record_key", CT.string_),
        spec("observed_at", CT.timestampMicrosUtc), spec("root_id", CT.string_),
        spec("document_id", CT.string_), spec("parent_id", CT.string_, true),
        spec("child_ordinal", CT.int64, true), spec("event_ordinal", CT.int32),
        spec("event_count", CT.int32), spec("status", CT.string_), spec("role", CT.string_),
        spec("content_state", CT.string_), spec("content", CT.binary, true),
        spec("content_bytes", CT.int64, true), spec("content_sha256", CT.binary, true)];
    foreach (prefix; ["title", "author", "published", "url", "signature", "source_region_evidence"]) {
        schema ~= spec(prefix ~ "_state", CT.string_);
        schema ~= spec(prefix, prefix == "signature" || prefix == "source_region_evidence"
            ? CT.binary : CT.string_, true);
        schema ~= spec(prefix ~ "_stage", CT.string_, true);
    }
    enforce(schema.length == C.count);
    return schema;
}

private bool hex(string text, size_t width) {
    if (text.length != width) return false;
    foreach (ch; text)
        if (!(ch >= '0' && ch <= '9') && !(ch >= 'a' && ch <= 'f')) return false;
    return true;
}

private void identityField(string text) {
    enforce(text.length > 0 && text.length <= 1024 && !text.canFind('\0'),
        "columnar: bounded nonempty identity required");
    validate(text);
}

/// Approval is provided by the operator for a specifically licensed source
/// and verified executable/pipeline. This adapter is not a rights verifier.
/// The root profile is for independently reviewed editorial-only captures.
struct ExportContext {
    string profile;
    string producerCommit;
    string executableSha256;
    string approvalId;
    bool sourceAuthors;
    bool sourceRegion;

    void check() const {
        enforce(profile == rootProfile || isOwnershipProfile(profile), "columnar: unknown profile");
        enforce(hex(producerCommit, 40) && hex(executableSha256, 64),
            "columnar: explicit immutable producer pins required");
        identityField(approvalId);
        enforce(isOwnershipProfile(profile) || !sourceRegion,
            "columnar: source regions require owned-region profile");
    }
}

/// These are the only executable experiment profiles; arbitrary stage
/// injection could otherwise exfiltrate raw input through a purported role.
CompiledJob compileProfile(const ref ExportContext context) {
    context.check();
    string options;
    string stage;
    if (context.profile == rootProfile) {
        stage = "html-main-content-markdown";
        options = `"charset":"UTF-8","annotate-source-metadata":true,"preserve-join-controls":true`;
    } else {
        stage = "html-ownership-split";
        options = `"charset":"UTF-8","annotate-source-metadata":true,"owned-editorial":true,"preserve-join-controls":true,` ~
            `"include-alternates":true,"include-region-evidence":true,"include-discussion-graph":true,` ~
            `"recover-fragmented-editorial":true,"recover-unclassified-editorial":true,` ~
            `"repair-source-table-headers":true,"include-document-support":true,` ~
            `"include-primary-column-support":true,"generalize-alternates":true,` ~
            `"generalize-structured-alternates":true,"generalize-discussion":true,` ~
            `"reconcile-source-evidence":true`;
        // Independently versioned profile: never mutate the released all9
        // option set or expand the data/permission allowlist implicitly.
        if (context.profile == generalizedOwnershipProfile)
            options ~= `,"corroborate-alternate-markup":true,"generalize-ui-controls":true,` ~
                `"generalize-conventional-discussion":true,"reconcile-owned-metadata":true,` ~
                `"include-scoped-header-row-support":true,"recover-equivalent-editorial-ties":true,` ~
                `"recover-complete-native-list":true,"recover-source-lazy-images":true`;
    }
    auto spec = parseJobJson(`{"version":3,"stages":[{"id":"` ~ ownershipStageId ~
        `","implementation":"` ~ stage ~ `","options":{` ~ options ~
        `},"filters":[]},{"id":"signature","implementation":"similarity-signature-annotate",` ~
        `"options":{},"filters":[]}]}`);
    return compileJob(spec);
}

WriterOptions boundedWriterOptions() {
    auto options = WriterOptions.init;
    options.createdBy = "scrubbed-columnar-events:v1";
    options.rowGroupTargetBytes = 2 * 1024 * 1024;
    options.maxRowGroupRows = maxGroupRows;
    options.maxOutputBytes = maxFileBytes;
    options.maxRowGroups = maxGroups;
    return options;
}

/// Before mapping/Thrift decode, cap actual file and footer. Before allocating
/// a row group, cap declared aggregate and use native per-column checked page
/// accumulation against those declared bytes. Schema is fixed, not inferred.
void scanRows(string path, const ColumnSpec[] schema,
        long rowLimit, scope void delegate(const(PV)[] row) consume) {
    import std.file : getSize, isFile, isSymlink;
    import std.stdio : File;
    import std.bitmanip : littleEndianToNative;
    enforce(isFile(path) && !isSymlink(path), "columnar: expected regular input file");
    auto size = getSize(path);
    enforce(size >= 12 && size <= maxFileBytes, "columnar: file budget exceeded");
    {
        auto file = File(path, "rb");
        file.seek(-8, 2);
        ubyte[8] trailer;
        enforce(file.rawRead(trailer[]).length == 8 && trailer[4 .. 8] == "PAR1",
            "columnar: invalid Parquet trailer");
        ubyte[4] field = trailer[0 .. 4];
        auto length = littleEndianToNative!uint(field);
        enforce(length > 0 && length <= maxFooterBytes && length <= size - 12,
            "columnar: footer budget exceeded");
    }
    auto limits = ReaderOptions.init;
    limits.maxRowGroupRows = maxGroupRows;
    limits.maxPageBytes = maxGroupBytes;
    limits.maxColumnPageBytes = maxGroupBytes;
    limits.boundColumnPagesByFooter = true;
    auto reader = ParquetReader.open(path, limits);
    scope(exit) reader.close();
    enforce(reader.numRows <= rowLimit && reader.numRowGroups <= maxGroups,
        "columnar: row/group budget exceeded");
    enforce(reader.columns.length == schema.length, "columnar: unsupported schema width");
    foreach (i, expected; schema)
        enforce(exactColumn(reader.columns[i], expected), "columnar: schema mismatch: " ~ expected.name);

    foreach (g; 0 .. reader.numRowGroups) {
        long total;
        foreach (ref const chunk; reader.metadata.rowGroups[g].columns) {
            auto bytes = chunk.metaData.totalUncompressedSize;
            enforce(chunk.hasMetaData && bytes >= 0 && bytes <= maxGroupBytes - total,
                "columnar: row-group bytes exceed budget");
            total += bytes;
        }
        auto columns = reader.readRowGroup(g);
        const count = reader.rowGroupNumRows(g);
        foreach (r; 0 .. cast(size_t) count) {
            auto row = new PV[schema.length];
            foreach (c, ref expected; schema) {
                auto col = &columns[c];
                enforce(col.length == count, "columnar: row-group shape disagreement");
                if (col.isNull(r)) {
                    enforce(expected.nullable, "columnar: null required field");
                    continue;
                }
                final switch (expected.type) {
                case CT.binary:
                    enforce(col.binaries[r].length <= maxCellBytes, "columnar: binary field budget");
                    row[c] = PV.binary(col.binaries[r]);
                    break;
                case CT.string_:
                    enforce(col.binaries[r].length <= maxCellBytes, "columnar: string field budget");
                    auto value = col.text(r).idup;
                    validate(value);
                    row[c] = PV(value);
                    break;
                case CT.int32: row[c] = PV(col.int32s[r]); break;
                case CT.int64:
                case CT.timestampMicrosUtc: row[c] = PV(col.int64s[r]); break;
                case CT.double_: row[c] = PV(col.doubles[r]); break;
                case CT.boolean: row[c] = PV(col.booleans[r]); break;
                }
            }
            consume(row);
        }
    }
}

private bool exactColumn(ref const ColumnDescriptor got, ref const ColumnSpec wanted) {
    if (got.name != wanted.name || got.nullable != wanted.nullable) return false;
    bool plain = got.logicalType == 0 && !got.hasConvertedType;
    final switch (wanted.type) {
    case CT.string_:
        return got.type == PhysicalType.byteArray && got.isString &&
            (got.logicalType == 0 || got.logicalType == 1) &&
            (!got.hasConvertedType || got.convertedType == ConvertedType.utf8);
    case CT.binary: return got.type == PhysicalType.byteArray && plain;
    case CT.int32: return got.type == PhysicalType.int32 && plain;
    case CT.int64: return got.type == PhysicalType.int64 && plain;
    case CT.double_: return got.type == PhysicalType.double_ && plain;
    case CT.boolean: return got.type == PhysicalType.boolean && plain;
    case CT.timestampMicrosUtc:
        return got.type == PhysicalType.int64 && got.isTimestampMicrosUtc;
    }
}

private struct RootInput {
    long ordinal;
    string captureId;
    SourceLocator source;
    long observedAt;
    const(ubyte)[] input;
    bool nullInput;
    Document document() const { return Document(source, OutputName("source.html")); }
}

private RootInput inputRow(const(PV)[] row, long ordinal) {
    enforce(row[0].integer == schemaVersion, "columnar: unsupported input version");
    foreach (i; 1 .. 5) identityField(row[i].text);
    auto source = SourceLocator(row[2].text, row[3].text, row[4].text);
    // Reject noncanonical input rather than silently rewriting source keys.
    enforce(source.datasetNamespace == row[2].text &&
        source.sourceKey == row[3].text && source.recordKey == row[4].text,
        "columnar: source locator not canonical");
    enforce(row[6].bytes.length <= maxSourceBytes, "columnar: source byte budget exceeded");
    return RootInput(ordinal, row[1].text, source, row[5].integer,
        row[6].bytes, row[6].isNull);
}

private string eventRole(ref const StageEvent event, ref const ExportContext context) {
    if (event.kind != EventKind.emitted) return "unavailable";
    if (context.profile == rootProfile && !event.isChild) return "reviewed-editorial-root";
    if (!isOwnershipProfile(context.profile) || !event.isChild) return "unknown";
    foreach (field; event.payload.metadata.extensionFields) {
        if (field.key != "semantic-document-kind") continue;
        if (field.sourceStage != "html-ownership-split") return "unknown";
        auto kind = cast(string) field.value;
        if (["article", "discussion", "forum", "other"].canFind(kind)) return kind;
        return "unknown";
    }
    return "unknown";
}

private bool allowedPrimary(string role, ref const ExportContext context) {
    return (context.profile == rootProfile && role == "reviewed-editorial-root") ||
        (isOwnershipProfile(context.profile) && role == "article");
}

private void fillStandard(PV[] row, size_t at, const ref DocumentMetadata metadata,
        StandardMetadataKey key, bool approved) {
    row[at] = PV("withheld");
    if (!approved) return;
    if (!metadata.hasStandardField(key)) {
        row[at] = PV("absent");
        return;
    }
    if (metadata.standardSourceStage(key) != "html-metadata-annotate") return;
    row[at] = PV("present");
    row[at+1] = PV(metadata.standardValue(key));
    row[at+2] = PV("html-metadata-annotate");
}

private void fillSection(PV[] row, size_t at, const ref DocumentMetadata metadata,
        string sectionId, string producer, bool approved) {
    row[at] = PV("withheld");
    if (!approved) return;
    foreach (field; metadata.structuredSections) {
        if (field.sectionId != sectionId) continue;
        if (field.sourceStage != producer) return;
        row[at] = PV("present");
        row[at+1] = PV.binary(field.payload);
        row[at+2] = PV(producer);
        return;
    }
    row[at] = PV("absent");
}

private PV[] baseRow(ref const RootInput root, ref const ExportContext context,
        string jobId, long eventOrdinal, long eventCount) {
    auto row = new PV[C.count];
    row[C.version_] = PV(schemaVersion);
    row[C.policy] = PV(policyVersion);
    row[C.profile] = PV(context.profile);
    row[C.jobId] = PV(jobId);
    row[C.commit] = PV(context.producerCommit);
    row[C.executableSha] = PV(context.executableSha256);
    row[C.approval] = PV(context.approvalId);
    row[C.sourceAuthors] = PV(context.sourceAuthors);
    row[C.sourceRegion] = PV(context.sourceRegion);
    row[C.inputOrdinal] = PV(root.ordinal);
    row[C.captureId] = PV(root.captureId);
    row[C.namespace_] = PV(root.source.datasetNamespace);
    row[C.sourceKey] = PV(root.source.sourceKey);
    row[C.recordKey] = PV(root.source.recordKey);
    row[C.observedAt] = PV(root.observedAt);
    row[C.rootId] = PV(DocumentId.from(root.source).text);
    row[C.documentId] = row[C.rootId];
    row[C.eventOrdinal] = PV(eventOrdinal);
    row[C.eventCount] = PV(eventCount);
    foreach (at; [C.titleState,C.authorState,C.dateState,C.urlState,C.signatureState,C.regionState])
        row[at] = PV("withheld");
    return row;
}

private PV[] projectEvent(ref const RootInput root, ref const ExportContext context,
        string jobId, const ref StageEvent event, long ordinal, long count) {
    auto row = baseRow(root, context, jobId, ordinal, count);
    row[C.documentId] = PV(event.payload.document.id.text);
    if (event.isChild) {
        row[C.parentId] = PV(event.parentId.text);
        row[C.childOrdinal] = PV(cast(long) event.childOrdinal);
    }
    final switch (event.kind) {
    case EventKind.emitted: row[C.status] = PV("emitted"); break;
    case EventKind.rejected: row[C.status] = PV("rejected"); break;
    case EventKind.quarantined: row[C.status] = PV("quarantined"); break;
    }
    const role = eventRole(event, context);
    row[C.role] = PV(role);
    const retained = allowedPrimary(role, context) && event.kind == EventKind.emitted;
    row[C.contentState] = PV(retained ? "present" :
        (event.kind == EventKind.emitted ? "withheld" : "unavailable"));
    if (!retained) return row;
    enforce(event.payload.content.size <= maxSourceBytes, "columnar: output byte budget");
    auto bytes = event.payload.content.copy();
    row[C.content] = PV.binary(bytes);
    row[C.contentBytes] = PV(cast(long) bytes.length);
    auto digest = sha256Of(bytes);
    row[C.contentSha] = PV.binary(digest[]);
    auto metadata = event.payload.metadata;
    fillStandard(row, C.titleState, metadata, StandardMetadataKey.title, true);
    fillStandard(row, C.authorState, metadata, StandardMetadataKey.author, context.sourceAuthors);
    fillStandard(row, C.dateState, metadata, StandardMetadataKey.date, true);
    fillStandard(row, C.urlState, metadata, StandardMetadataKey.url, true);
    fillSection(row, C.signatureState, metadata, similaritySignatureSectionIdV1,
        similaritySignatureAnnotateStageKeyV1, true);
    fillSection(row, C.regionState, metadata, "ownership-region:v1",
        "html-ownership-split", context.sourceRegion);
    // The opaque region may carry an independently source-local author.
    // Never rewrite it; withhold the complete region if author export is
    // not approved. Main editorial Markdown is separately source-reviewed.
    if (row[C.regionState].text == "present") {
        // The explicit generalized profile and source-region permission
        // admit only the native inert-placeholder witness with an exact
        // destination in the retained primary. Old profiles reject it.
        auto admission = inspectRegion(row[C.region].bytes, row[C.content].bytes,
            context.profile == generalizedOwnershipProfile);
        if (!context.sourceAuthors && admission.hasAuthor) {
            row[C.regionState] = PV("withheld");
            row[C.region] = PV.null_;
            row[C.regionStage] = PV.null_;
        }
    }
    return row;
}

/// Decode/validate a terminal event projection without ever reconstructing a
/// reader identity or arbitrary metadata. Reconstruct the exact allowlisted
/// metadata, preserving opaque section IDs/provenance/bytes.
DocumentMetadata admittedMetadata(const(PV)[] row, const ref ExportContext context,
        string jobId) {
    enforce(row.length == C.count, "columnar: invalid event width");
    enforce(row[C.version_].integer == schemaVersion && row[C.policy].text == policyVersion &&
        row[C.profile].text == context.profile && row[C.jobId].text == jobId &&
        row[C.commit].text == context.producerCommit && row[C.executableSha].text == context.executableSha256 &&
        row[C.approval].text == context.approvalId &&
        row[C.sourceAuthors].boolean == context.sourceAuthors &&
        row[C.sourceRegion].boolean == context.sourceRegion,
        "columnar: profile/pin/approval mismatch");
    foreach (at; [C.captureId,C.namespace_,C.sourceKey,C.recordKey]) identityField(row[at].text);
    auto source = SourceLocator(row[C.namespace_].text, row[C.sourceKey].text, row[C.recordKey].text);
    enforce(source.datasetNamespace == row[C.namespace_].text &&
        source.sourceKey == row[C.sourceKey].text && source.recordKey == row[C.recordKey].text,
        "columnar: source identity not canonical");
    auto root = Document(source, OutputName("source.html"));
    enforce(root.id.text == row[C.rootId].text, "columnar: root identity mismatch");
    enforce(row[C.inputOrdinal].integer >= 0 && row[C.eventCount].integer > 0 &&
        row[C.eventCount].integer <= maxEvents && row[C.eventOrdinal].integer >= 0 &&
        row[C.eventOrdinal].integer < row[C.eventCount].integer,
        "columnar: invalid root event cardinality");
    const child = !row[C.parentId].isNull;
    enforce(child == !row[C.childOrdinal].isNull, "columnar: incomplete child identity");
    if (child) {
        enforce(isOwnershipProfile(context.profile) && row[C.parentId].text == root.id.text &&
            row[C.childOrdinal].integer >= 0 && row[C.childOrdinal].integer < maxEvents &&
            row[C.childOrdinal].integer == row[C.eventOrdinal].integer,
            "columnar: unsupported child lineage");
        auto derived = Document.derivedChild(root, ownershipStageId,
            cast(size_t) row[C.childOrdinal].integer, OutputName("child.md"));
        enforce(derived.id.text == row[C.documentId].text, "columnar: child identity mismatch");
    } else {
        enforce(row[C.documentId].text == root.id.text && row[C.eventCount].integer == 1,
            "columnar: root-only event identity mismatch");
    }
    const status = row[C.status].text;
    const role = row[C.role].text;
    enforce(["emitted","rejected","quarantined","null-input"].canFind(status), "columnar: invalid status");
    if (status == "emitted")
        enforce((context.profile == rootProfile && !child && role == "reviewed-editorial-root") ||
            (isOwnershipProfile(context.profile) && child && ["article","other","discussion","forum","unknown"].canFind(role)),
            "columnar: invalid emitted role");
    else
        enforce(role == "unavailable" && (status != "null-input" || !child),
            "columnar: invalid unavailable role");
    const permitted = status == "emitted" && allowedPrimary(role, context);
    const expectedContent = permitted ? "present" : status == "emitted" ? "withheld" :
        status == "null-input" ? "absent" : "unavailable";
    enforce(row[C.contentState].text == expectedContent &&
        !row[C.content].isNull == permitted && !row[C.contentBytes].isNull == permitted &&
        !row[C.contentSha].isNull == permitted,
        "columnar: content state violates role/policy");
    if (permitted) {
        auto bytes = row[C.content].bytes;
        enforce(bytes.length <= maxSourceBytes && row[C.contentBytes].integer == bytes.length &&
            row[C.contentSha].bytes == sha256Of(bytes), "columnar: content revision mismatch");
        validate(cast(const(char)[]) bytes);
    }

    auto metadata = DocumentMetadata.empty();
    foreach (i, key; [StandardMetadataKey.title, StandardMetadataKey.author,
            StandardMetadataKey.date, StandardMetadataKey.url]) {
        const size_t at = C.titleState + 3 * i;
        bool mayExpose = permitted && (key != StandardMetadataKey.author || context.sourceAuthors);
        checkSlot(row, at, mayExpose, "html-metadata-annotate");
        if (row[at].text == "present") {
            enforce(row[at+1].text.length <= maxStandardValueBytes,
                "columnar: standard metadata budget");
            metadata = metadata.withStandardField(key, row[at+1].text, row[at+2].text);
        }
    }
    checkSlot(row, C.signatureState, permitted, similaritySignatureAnnotateStageKeyV1);
    enforce(!permitted || row[C.signatureState].text == "present",
        "columnar: pinned signature stage output missing");
    if (row[C.signatureState].text == "present") {
        auto signature = decodeSimilaritySignaturePayload(row[C.signature].bytes);
        enforce(signature.contentLength == row[C.content].bytes.length,
            "columnar: signature length mismatch");
        auto actual = similaritySignatures(DocumentId.fromCanonicalText(row[C.documentId].text),
            row[C.content].bytes);
        enforce(row[C.signature].bytes == encodeSimilaritySignaturePayload(actual.document,
            row[C.content].bytes.length), "columnar: signature revision mismatch");
        metadata = metadata.withStructuredSection(similaritySignatureSectionIdV1,
            row[C.signature].bytes.idup, row[C.signatureStage].text);
    }
    checkSlot(row, C.regionState, permitted && role == "article" && context.sourceRegion,
        "html-ownership-split");
    if (row[C.regionState].text == "present") {
        auto bytes = row[C.region].bytes;
        enforce(bytes.length <= maxStructuredSectionPayloadBytes, "columnar: region budget");
        const admission = inspectRegion(bytes, row[C.content].bytes,
            context.profile == generalizedOwnershipProfile);
        enforce(context.sourceAuthors || !admission.hasAuthor, "columnar: region author withheld");
        metadata = metadata.withStructuredSection("ownership-region:v1", bytes.idup, row[C.regionStage].text);
    }
    return metadata;
}

/// Admission validates the reviewed opaque region shape, but does not claim
/// independent source-tree/semantic proof from ordinals. All values remain
/// original native payload bytes, never reserialized into a nested mapping.
private struct RegionAdmission {
    bool hasAuthor;
}
private RegionAdmission inspectRegion(const(ubyte)[] bytes, const(ubyte)[] primary, bool recognizeLazy = false) {
    enforce(bytes.length <= maxStructuredSectionPayloadBytes, "columnar: region budget");
    validate(cast(const(char)[]) bytes);
    auto json = parseJSON(cast(string)bytes, 16, JSONOptions.strictParsing);
    void exactKeys(const ref JSONValue value, const string[] keys) {
        enforce(value.type == JSONType.object && value.object.length == keys.length,
            "columnar: unknown region shape");
        foreach (key; keys) enforce(key in value.object, "columnar: missing region field");
    }
    void node(const ref JSONValue value, bool nullable = false) {
        if (nullable && value.type == JSONType.null_) return;
        enforce(value.integer >= 0 && value.integer < 65536, "columnar: invalid region source ordinal");
    }
    void text(const ref JSONValue value) { enforce(value.type == JSONType.string, "columnar: region text shape"); }
    void number(const ref JSONValue value) {
        if (value.type != JSONType.null_) enforce(value.integer >= 0, "columnar: region count shape");
    }
    const keys = ["version","role","ownerRoot","selection","structuralNodes","tables","regionMetadata"];
    const hasLazy = json.type == JSONType.object && "lazyImageReferences" in json.object;
    enforce(!hasLazy || recognizeLazy, "columnar: unapproved lazy image evidence");
    exactKeys(json, hasLazy ? keys ~ ["lazyImageReferences"] : keys);
    enforce(json["version"].str == "ownership-region:v1" && json["role"].str == "article" &&
        json["selection"].str == "owned-region", "columnar: invalid source region authority");
    node(json["ownerRoot"]);
    const ownerRoot = json["ownerRoot"].integer;
    bool[long] figures, imageNodes;
    foreach (ref const structural; json["structuralNodes"].array) {
        exactKeys(structural, ["node","role","sourceTag"]);
        node(structural["node"]); text(structural["role"]); text(structural["sourceTag"]);
        if (structural["role"].str == "figure" && structural["sourceTag"].str == "figure")
            figures[structural["node"].integer] = true;
        if (structural["role"].str == "image" && structural["sourceTag"].str == "img")
            imageNodes[structural["node"].integer] = true;
    }
    if (hasLazy) {
        import effects.html_source_image_reference : validSerializedLazyImageWitness;
        const ref images = json["lazyImageReferences"].array;
        enforce(images.length && images.length <= 64, "columnar: invalid lazy image count");
        long previous = -1;
        foreach (ref const image; images) {
            exactKeys(image, ["node","figureNode","articleOwnerNode","placeholder",
                "selectedAttribute","target","matchedWidth"]);
            foreach (key; ["node","figureNode","articleOwnerNode"]) node(image[key]);
            foreach (key; ["placeholder","selectedAttribute","target"]) text(image[key]);
            const imageNode = image["node"].integer, figureNode = image["figureNode"].integer;
            const articleOwner = image["articleOwnerNode"].integer, width = image["matchedWidth"].integer;
            enforce(imageNode > previous && articleOwner <= ownerRoot && ownerRoot <= figureNode &&
                figureNode < imageNode && (figureNode in figures) && (imageNode in imageNodes) &&
                image["selectedAttribute"].str == "data-src" && width > 0 && width <= 100000 &&
                validSerializedLazyImageWitness(image["placeholder"].str, image["target"].str, cast(uint) width) &&
                hasSerializedImageDestination(primary, image["target"].str),
                "columnar: invalid native lazy image witness");
            previous = imageNode;
        }
    }
    foreach (ref const table; json["tables"].array) {
        exactKeys(table, ["tableNode","status","rows","columns","captionNodes","anchors"]);
        node(table["tableNode"]); text(table["status"]); number(table["rows"]); number(table["columns"]);
        foreach (ref const caption; table["captionNodes"].array) node(caption);
        foreach (ref const anchor; table["anchors"].array) {
            exactKeys(anchor, ["cellNode","rowNode","rowGroupNode","row","column","declaredRowSpan",
                "declaredColumnSpan","effectiveRowSpan","header","ownedTextComplete","text"]);
            node(anchor["cellNode"]); node(anchor["rowNode"]); node(anchor["rowGroupNode"], true);
            foreach (key; ["row","column","declaredRowSpan","declaredColumnSpan","effectiveRowSpan"])
                number(anchor[key]);
            enforce((anchor["header"].type == JSONType.true_ || anchor["header"].type == JSONType.false_) &&
                (anchor["ownedTextComplete"].type == JSONType.true_ || anchor["ownedTextComplete"].type == JSONType.false_),
                "columnar: region bool shape");
            text(anchor["text"]);
        }
    }
    const ref meta = json["regionMetadata"];
    exactKeys(meta, ["author","publishedDate","modifiedDate"]);
    foreach (key; ["author","publishedDate","modifiedDate"]) {
        const ref field = meta[key];
        if (field.type == JSONType.null_) continue;
        exactKeys(field, ["value","rule","sourceNode"]);
        text(field["value"]); text(field["rule"]); node(field["sourceNode"]);
    }
    return RegionAdmission(meta["author"].type != JSONType.null_);
}

/// Match the native image syntax, including the angle-bracket destination
/// and exact renderer escaping, not a bare URL substring or ordinary link.
private bool hasSerializedImageDestination(const(ubyte)[] primary, string target) {
    import effects.html_markdown : serializedImageDestination;
    const text = cast(const(char)[]) primary;
    const plain = "](<" ~ serializedImageDestination(target) ~ ">)";
    const cell = "](<" ~ serializedImageDestination(target, true) ~ ">)";
    size_t codeRun;
    bool image;
    // Native Markdown rendering emits balanced backtick delimiters for both
    // code spans and fenced code. Ignore everything inside them. A damaged
    // unbalanced stream fails closed rather than authorizing later literals.
    for (size_t at; at < text.length;) {
        const ch = text[at];
        if (!codeRun && ch == '\\' && at + 1 < text.length) {
            at += 2;
            continue;
        }
        if (ch == '`') {
            size_t next = at + 1;
            while (next < text.length && text[next] == '`') ++next;
            const run = next - at;
            if (!codeRun) codeRun = run;
            else if (codeRun == run) codeRun = 0;
            image = false;
            at = next;
            continue;
        }
        if (codeRun) { ++at; continue; }
        if (ch == '!' && at + 1 < text.length && text[at+1] == '[') {
            image = true;
            at += 2;
            continue;
        }
        if (ch == '\n' || ch == '\r') image = false;
        if (ch == ']') {
            if (image && ((plain.length <= text.length - at && text[at..at+plain.length] == plain) ||
                (cell.length <= text.length - at && text[at..at+cell.length] == cell))) return true;
            image = false;
        }
        ++at;
    }
    return false;
}

unittest {
    enum target = "https://example.invalid/image?a=1&b=2";
    enum rendered = "https://example.invalid/image?a=1&amp;b=2";
    bool matches(string text) {
        return hasSerializedImageDestination(cast(const(ubyte)[])text, target);
    }
    assert(matches("![Caption](<" ~ rendered ~ ">)"));
    assert(matches("![Escaped \\] alt](<" ~ rendered ~ ">)"));
    assert(!matches("[ordinary link](<" ~ rendered ~ ">)"));
    assert(!matches("\\![literal](<" ~ rendered ~ ">)"));
    assert(!matches("`![inline code](<" ~ rendered ~ ">)`"));
    assert(!matches("```\n![fenced code](<" ~ rendered ~ ">)\n```"));
    assert(!matches("![wrong](<" ~ rendered ~ "/other>)"));
    assert(matches("`code` ![real](<" ~ rendered ~ ">)"));
}

private void checkSlot(const(PV)[] row, size_t at, bool permitted, string producer) {
    auto state = row[at].text;
    enforce(["present","absent","withheld"].canFind(state) &&
        (permitted || state == "withheld"), "columnar: metadata state violates policy");
    const present = state == "present";
    enforce((!row[at+1].isNull == present) && (!row[at+2].isNull == present) &&
        (!present || row[at+2].text == producer), "columnar: metadata state/provenance mismatch");
}

/// Execute exact registered V3 stages over each input row, preserving input
/// order and null semantics. The caller writes to an unpublished private
/// temporary file and discards it on any exception/partial sink failure.
void executeInput(string path, ref const ExportContext context, ParquetWriter writer) {
    auto job = compileProfile(context);
    long ordinal, outputRows;
    string previousCapture;
    scanRows(path, inputSchema, maxInputRows, (row) {
        auto root = inputRow(row, ordinal++);
        enforce(previousCapture < root.captureId,
            "columnar: unique capture IDs must be strictly increasing");
        previousCapture = root.captureId;
        PV[][] projected;
        if (root.nullInput) {
            auto absent = baseRow(root, context, job.identity, 0, 1);
            absent[C.status] = PV("null-input");
            absent[C.role] = PV("unavailable");
            absent[C.contentState] = PV("absent");
            projected ~= absent;
        } else {
            auto input = StageDocument(root.document,
                new Content([ContentPiece.own(root.input)]));
            auto events = runCompiledJob(input, job);
            enforce(events.length > 0 && events.length <= maxEvents, "columnar: terminal event budget");
            long total;
            foreach (i, ref event; events) {
                auto candidate = projectEvent(root, context, job.identity, event, cast(long)i, cast(long)events.length);
                foreach (ref cell; candidate) {
                    auto length = cell.text.length + cell.bytes.length;
                    enforce(length <= maxRootProjectionBytes - total, "columnar: root projection budget");
                    total += length;
                }
                projected ~= candidate;
            }
        }
        // Entire root checked before adding its first row. Overall file is
        // atomic (temp publication), so a later sink failure exposes no root.
        foreach (candidate; projected) admittedMetadata(candidate, context, job.identity);
        enforce(projected.length <= maxOutputRows - outputRows, "columnar: total output rows");
        foreach (candidate; projected) writer.addRow(candidate);
        outputRows += projected.length;
    });
}

/// Canonical cross-codec event stream digest: versioned column ordering, type
/// tags, byte length prefixes, and little-endian exact scalar bytes. No entire
/// file retention; retain only root counters and constant-size SHA state.
struct Verification {
    long roots;
    long rows;
    long retained;
    long withheld;
    long nullInput;
    string digest;
}

Verification verifyEvents(string path, ref const ExportContext context) {
    auto job = compileProfile(context);
    auto digest = Sha256.create();
    digest.put(cast(const(ubyte)[]) "scrubbed-columnar-events:v1\0");
    Verification result;
    long expectedOrdinal, expectedCount, previousInputOrdinal = -1;
    string captureId, currentRoot, previousCapture;
    long observedAt, rootBytes;
    scanRows(path, eventSchema(), maxOutputRows, (row) {
        admittedMetadata(row, context, job.identity);
        const inputOrdinal = row[C.inputOrdinal].integer;
        const ordinal = row[C.eventOrdinal].integer;
        if (expectedOrdinal == expectedCount) {
            enforce(ordinal == 0 && inputOrdinal == previousInputOrdinal + 1 &&
                previousCapture < row[C.captureId].text, "columnar: missing/reordered root");
            expectedOrdinal = 0;
            expectedCount = row[C.eventCount].integer;
            previousInputOrdinal = inputOrdinal;
            currentRoot = row[C.rootId].text;
            captureId = row[C.captureId].text;
            previousCapture = captureId;
            observedAt = row[C.observedAt].integer;
            rootBytes = 0;
            ++result.roots;
        }
        enforce(inputOrdinal == previousInputOrdinal && ordinal == expectedOrdinal &&
            row[C.eventCount].integer == expectedCount && row[C.rootId].text == currentRoot &&
            row[C.captureId].text == captureId && row[C.observedAt].integer == observedAt,
            "columnar: incomplete or inconsistent root group");
        ++expectedOrdinal;
        ++result.rows;
        if (row[C.contentState].text == "present") ++result.retained;
        if (row[C.contentState].text == "withheld") ++result.withheld;
        if (row[C.status].text == "null-input") ++result.nullInput;
        foreach (ref cell; row) {
            auto n = cell.text.length + cell.bytes.length;
            enforce(n <= maxRootProjectionBytes - rootBytes, "columnar: root projection budget");
            rootBytes += n;
            digestCell(digest, cell);
        }
    });
    enforce(expectedOrdinal == expectedCount, "columnar: incomplete final root");
    result.digest = toHexString!(LetterCase.lower)(digest.finish()).idup;
    return result;
}

private void digestWord(ref Sha256 digest, ulong word) {
    ubyte[8] bytes;
    foreach (i; 0 .. 8) bytes[i] = cast(ubyte)(word >> (i*8));
    digest.put(bytes[]);
}
private void digestCell(ref Sha256 digest, ref const PV cell) {
    ubyte[1] kind = [cast(ubyte) cell.kind];
    digest.put(kind[]);
    final switch (cell.kind) {
    case PV.Kind.null_: break;
    case PV.Kind.string_:
        digestWord(digest, cell.text.length);
        digest.put(cast(const(ubyte)[])cell.text);
        break;
    case PV.Kind.binary:
        digestWord(digest, cell.bytes.length);
        digest.put(cell.bytes);
        break;
    case PV.Kind.integer: digestWord(digest, cast(ulong)cell.integer); break;
    case PV.Kind.real_: digestWord(digest, *cast(const(ulong)*)&cell.real_); break;
    case PV.Kind.boolean: digestWord(digest, cell.boolean ? 1 : 0); break;
    }
}
