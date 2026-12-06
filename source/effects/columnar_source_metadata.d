/// Versioned internal source-metadata Parquet relation (`internal-source-metadata:v1`).
///
/// Strictly separate from the licensed v1 editorial allowlist (`licensed-editorial-fields:v1`).
/// Projects only fields outside the 4 standard licensed keys (`declared_language`,
/// `publisher_name`, `site_name`, `modified_date`) plus explicit conflict provenance,
/// each with individual permission gating, explicit `present|absent|withheld|ambiguous`
/// state, and source-stage provenance. Source modification literals remain UTF-8 strings
/// and are never cast to the typed UTC `observed_at` timestamp.
module effects.columnar_source_metadata;

import crypto.sha256 : Sha256;
import domain.document : Document, DocumentId, OutputName, SourceLocator;
import effects.columnar_transport : inputSchema, maxFileBytes, maxGroupRows,
    maxGroups, maxInputRows, maxRootProjectionBytes, maxSourceBytes, scanRows;
import effects.html_metadata : HtmlMetadata, MetadataCandidate, MetadataField,
    extractHtmlMetadata, maxMetadataCandidates, maxMetadataJsonBytes,
    maxMetadataValueBytes;
import effects.html_metadata_annotation : htmlMetadataAnnotateStageKeyV1;
import effects.html_tree : HtmlFailure, HtmlTree, withParsedHtml;
import parquet.writer : ColumnSpec, ColumnType, ParquetValue, ParquetWriter,
    WriterOptions;
import core.sys.posix.fcntl : O_CREAT, O_EXCL, O_NOFOLLOW, O_WRONLY, open;
import core.sys.posix.unistd : close, fsync, link, unlink;
import std.algorithm.searching : canFind;
import std.digest : LetterCase, toHexString;
import std.exception : enforce;
import std.file : exists, isDir, isSymlink;
import std.json : JSONOptions, JSONType, JSONValue, parseJSON;
import std.path : baseName, buildPath, dirName;
import std.stdio : File;
import std.utf : validate;
import std.uuid : randomUUID;

enum internalSourceMetadataSchemaVersion = 1;
enum internalSourceMetadataRelation = "internal-source-metadata:v1";
enum internalReconciledProfile = "internal-source-metadata-reconciled:v1";
enum internalOwnedProfile = "internal-source-metadata-owned:v1";
enum conflictProvenanceVersion = "source-metadata-conflicts:v1";
enum sourceMetadataStageKey = htmlMetadataAnnotateStageKeyV1;
enum maxConflictProvenanceBytes = maxMetadataJsonBytes;

private alias CT = ColumnType;
private alias PV = ParquetValue;

/// Column indices for `sourceMetadataSchema()`.
enum SM : size_t {
    version_, relation, profile, commit, executableSha, custodyId,
    allowDeclaredLanguage, allowPublisherName, allowSiteName,
    allowModifiedDate, allowConflictProvenance,
    inputOrdinal, captureId, namespace_, sourceKey, recordKey,
    observedAt, rootId, documentId, parentId, childOrdinal, status,
    declaredLanguageState, declaredLanguage, declaredLanguageStage,
    declaredLanguageRule, declaredLanguageHasConflict,
    publisherNameState, publisherName, publisherNameStage,
    publisherNameRule, publisherNameHasConflict,
    siteNameState, siteName, siteNameStage,
    siteNameRule, siteNameHasConflict,
    modifiedDateState, modifiedDate, modifiedDateStage,
    modifiedDateRule, modifiedDateHasConflict,
    conflictProvenanceState, conflictProvenance, conflictProvenanceStage,
    count
}

private enum fieldNames = [
    "declared_language",
    "publisher_name",
    "site_name",
    "modified_date",
];

private ColumnSpec spec(string name, CT type, bool nullable = false) {
    return ColumnSpec(name, type, nullable);
}

ColumnSpec[] sourceMetadataSchema() {
    ColumnSpec[] schema = [
        spec("schema_version", CT.int32),
        spec("relation", CT.string_),
        spec("profile", CT.string_),
        spec("producer_commit", CT.string_),
        spec("producer_executable_sha256", CT.string_),
        spec("custody_id", CT.string_),
        spec("allow_declared_language", CT.boolean),
        spec("allow_publisher_name", CT.boolean),
        spec("allow_site_name", CT.boolean),
        spec("allow_modified_date", CT.boolean),
        spec("allow_conflict_provenance", CT.boolean),
        spec("input_ordinal", CT.int64),
        spec("capture_id", CT.string_),
        spec("dataset_namespace", CT.string_),
        spec("source_key", CT.string_),
        spec("record_key", CT.string_),
        spec("observed_at", CT.timestampMicrosUtc),
        spec("root_id", CT.string_),
        spec("document_id", CT.string_),
        spec("parent_id", CT.string_, true),
        spec("child_ordinal", CT.int64, true),
        spec("status", CT.string_),
    ];
    foreach (prefix; fieldNames) {
        schema ~= spec(prefix ~ "_state", CT.string_);
        schema ~= spec(prefix, CT.string_, true);
        schema ~= spec(prefix ~ "_stage", CT.string_, true);
        schema ~= spec(prefix ~ "_rule", CT.string_, true);
        schema ~= spec(prefix ~ "_has_conflict", CT.boolean);
    }
    schema ~= spec("conflict_provenance_state", CT.string_);
    schema ~= spec("conflict_provenance", CT.binary, true);
    schema ~= spec("conflict_provenance_stage", CT.string_, true);
    enforce(schema.length == SM.count, "internal-source-metadata: schema count mismatch");
    return schema;
}

private bool isLowerHex(string text, size_t width) {
    if (text.length != width) return false;
    foreach (ch; text)
        if (!(ch >= '0' && ch <= '9') && !(ch >= 'a' && ch <= 'f')) return false;
    return true;
}

private void checkIdentityField(string text) {
    enforce(text.length > 0 && text.length <= 1024 && !text.canFind('\0'),
        "internal-source-metadata: bounded nonempty identity required");
    validate(text);
}

bool isInternalSourceMetadataProfile(string profile) {
    return profile == internalReconciledProfile || profile == internalOwnedProfile;
}

/// Custody-authorized context for internal source-metadata export and verification.
/// Each non-standard field and conflict provenance is gated individually.
struct SourceMetadataContext {
    string profile;
    string producerCommit;
    string executableSha256;
    string custodyId;
    bool allowDeclaredLanguage;
    bool allowPublisherName;
    bool allowSiteName;
    bool allowModifiedDate;
    bool allowConflictProvenance;

    void check() const {
        enforce(isInternalSourceMetadataProfile(profile),
            "internal-source-metadata: unknown or non-internal profile");
        enforce(isLowerHex(producerCommit, 40) && isLowerHex(executableSha256, 64),
            "internal-source-metadata: explicit immutable producer pins required");
        checkIdentityField(custodyId);
    }

    bool fieldAllowed(size_t index) const {
        final switch (index) {
        case 0: return allowDeclaredLanguage;
        case 1: return allowPublisherName;
        case 2: return allowSiteName;
        case 3: return allowModifiedDate;
        }
    }
}

WriterOptions boundedSourceMetadataWriterOptions() {
    auto options = WriterOptions.init;
    options.createdBy = "scrubbed-internal-source-metadata:v1";
    options.rowGroupTargetBytes = 2 * 1024 * 1024;
    options.maxRowGroupRows = maxGroupRows;
    options.maxOutputBytes = maxFileBytes;
    options.maxRowGroups = maxGroups;
    return options;
}

struct SourceMetadataVerification {
    long rows;
    long extracted;
    long nullInput;
    long invalidInput;
    long presentFields;
    long ambiguousFields;
    long withheldFields;
    long conflictRows;
    string digest;
}

private struct ParsedRootInput {
    long ordinal;
    string captureId;
    SourceLocator source;
    long observedAt;
    const(ubyte)[] input;
    bool nullInput;
    Document document() const { return Document(source, OutputName("source.html")); }
}

private ParsedRootInput parseRootInput(const(PV)[] row, long ordinal) {
    enforce(row[0].integer == internalSourceMetadataSchemaVersion,
        "internal-source-metadata: unsupported input version");
    foreach (i; 1 .. 5) checkIdentityField(row[i].text);
    auto source = SourceLocator(row[2].text, row[3].text, row[4].text);
    enforce(source.datasetNamespace == row[2].text &&
        source.sourceKey == row[3].text && source.recordKey == row[4].text,
        "internal-source-metadata: source locator not canonical");
    enforce(row[6].bytes.length <= maxSourceBytes,
        "internal-source-metadata: source byte budget exceeded");
    return ParsedRootInput(ordinal, row[1].text, source, row[5].integer,
        row[6].bytes, row[6].isNull);
}

private PV[] baseMetadataRow(ref const ParsedRootInput root,
        ref const SourceMetadataContext context, string status) {
    auto row = new PV[SM.count];
    row[SM.version_] = PV(internalSourceMetadataSchemaVersion);
    row[SM.relation] = PV(internalSourceMetadataRelation);
    row[SM.profile] = PV(context.profile);
    row[SM.commit] = PV(context.producerCommit);
    row[SM.executableSha] = PV(context.executableSha256);
    row[SM.custodyId] = PV(context.custodyId);
    row[SM.allowDeclaredLanguage] = PV(context.allowDeclaredLanguage);
    row[SM.allowPublisherName] = PV(context.allowPublisherName);
    row[SM.allowSiteName] = PV(context.allowSiteName);
    row[SM.allowModifiedDate] = PV(context.allowModifiedDate);
    row[SM.allowConflictProvenance] = PV(context.allowConflictProvenance);
    row[SM.inputOrdinal] = PV(root.ordinal);
    row[SM.captureId] = PV(root.captureId);
    row[SM.namespace_] = PV(root.source.datasetNamespace);
    row[SM.sourceKey] = PV(root.source.sourceKey);
    row[SM.recordKey] = PV(root.source.recordKey);
    row[SM.observedAt] = PV(root.observedAt);
    const rootId = DocumentId.from(root.source).text;
    row[SM.rootId] = PV(rootId);
    row[SM.documentId] = PV(rootId);
    row[SM.status] = PV(status);
    foreach (i; 0 .. fieldNames.length) {
        const size_t at = SM.declaredLanguageState + i * 5;
        row[at] = PV("withheld");
        row[at + 4] = PV(false);
    }
    row[SM.conflictProvenanceState] = PV("withheld");
    return row;
}

private void fillFieldSlot(PV[] row, size_t at, ref const MetadataField field, bool allowed) {
    if (!allowed) {
        row[at] = PV("withheld");
        row[at + 1] = PV.null_;
        row[at + 2] = PV.null_;
        row[at + 3] = PV.null_;
        row[at + 4] = PV(false);
        return;
    }
    if (field.status == "selected") {
        row[at] = PV("present");
        row[at + 1] = PV(field.value.idup);
        row[at + 2] = PV(sourceMetadataStageKey);
        row[at + 3] = PV(field.rule.idup);
        row[at + 4] = PV(field.conflict);
    } else if (field.status == "ambiguous") {
        row[at] = PV("ambiguous");
        row[at + 1] = PV.null_;
        row[at + 2] = PV(sourceMetadataStageKey);
        row[at + 3] = PV.null_;
        row[at + 4] = PV(true);
    } else {
        row[at] = PV("absent");
        row[at + 1] = PV.null_;
        row[at + 2] = PV.null_;
        row[at + 3] = PV.null_;
        row[at + 4] = PV(false);
    }
}

private bool fieldHasProvenanceRecord(ref const MetadataField field) {
    return field.status == "ambiguous" || field.conflict ||
        field.invalidEvidence || field.overflow;
}

private string encodeConflictProvenance(const MetadataField[4] fields,
        ref const SourceMetadataContext context) {
    JSONValue[] entries;
    foreach (i, name; fieldNames) {
        if (!context.fieldAllowed(i)) continue;
        if (!fieldHasProvenanceRecord(fields[i])) continue;
        JSONValue[] cands;
        foreach (ref const c; fields[i].candidates) {
            cands ~= JSONValue([
                "value": JSONValue(c.value),
                "rule": JSONValue(c.rule),
                "node": JSONValue(cast(long) c.node),
                "priority": JSONValue(cast(long) c.priority),
            ]);
        }
        entries ~= JSONValue([
            "field": JSONValue(name),
            "status": JSONValue(fields[i].status),
            "conflict": JSONValue(fields[i].conflict),
            "invalidEvidence": JSONValue(fields[i].invalidEvidence),
            "overflow": JSONValue(fields[i].overflow),
            "candidates": JSONValue(cands),
        ]);
    }
    if (entries.length == 0) return null;
    auto payload = JSONValue([
        "version": JSONValue(conflictProvenanceVersion),
        "fields": JSONValue(entries),
    ]).toString();
    enforce(payload.length <= maxConflictProvenanceBytes,
        "internal-source-metadata: conflict provenance byte budget exceeded");
    return payload;
}

private void inspectConflictProvenance(const(ubyte)[] bytes,
        const(PV)[] row, ref const SourceMetadataContext context) {
    enforce(bytes.length > 0 && bytes.length <= maxConflictProvenanceBytes,
        "internal-source-metadata: conflict provenance budget");
    validate(cast(const(char)[]) bytes);
    auto json = parseJSON(cast(string) bytes, 16, JSONOptions.strictParsing);

    static void exactKeys(const ref JSONValue value, const string[] keys) {
        enforce(value.type == JSONType.object && value.object.length == keys.length,
            "internal-source-metadata: unexpected conflict provenance shape");
        foreach (key; keys)
            enforce(key in value.object, "internal-source-metadata: missing conflict key");
    }

    static bool isBool(const ref JSONValue value) {
        return value.type == JSONType.true_ || value.type == JSONType.false_;
    }

    exactKeys(json, ["version", "fields"]);
    enforce(json["version"].type == JSONType.string &&
        json["version"].str == conflictProvenanceVersion,
        "internal-source-metadata: unsupported conflict provenance version");
    enforce(json["fields"].type == JSONType.array && json["fields"].array.length > 0 &&
        json["fields"].array.length <= fieldNames.length,
        "internal-source-metadata: invalid conflict fields array");

    bool[4] seen;
    long prevIdx = -1;
    foreach (ref const entry; json["fields"].array) {
        exactKeys(entry, ["field", "status", "conflict", "invalidEvidence", "overflow", "candidates"]);
        enforce(entry["field"].type == JSONType.string, "internal-source-metadata: field name shape");
        const fname = entry["field"].str;
        long idx = -1;
        foreach (i, allowedName; fieldNames) {
            if (fname == allowedName) { idx = cast(long) i; break; }
        }
        enforce(idx >= 0 && idx > prevIdx && !seen[cast(size_t) idx],
            "internal-source-metadata: unknown, duplicate, or out-of-order conflict field");
        // Never allow conflict provenance to leak a withheld field.
        enforce(context.fieldAllowed(cast(size_t) idx),
            "internal-source-metadata: conflict provenance leaks withheld field");
        seen[cast(size_t) idx] = true;
        prevIdx = idx;

        enforce(entry["status"].type == JSONType.string &&
            ["selected", "absent", "invalid", "ambiguous"].canFind(entry["status"].str),
            "internal-source-metadata: invalid conflict field status");
        enforce(isBool(entry["conflict"]) && isBool(entry["invalidEvidence"]) &&
            isBool(entry["overflow"]),
            "internal-source-metadata: invalid conflict flags");
        const isAmbiguous = entry["status"].str == "ambiguous";
        const hasConflict = entry["conflict"].type == JSONType.true_;
        const hasInvalid = entry["invalidEvidence"].type == JSONType.true_;
        const hasOverflow = entry["overflow"].type == JSONType.true_;
        enforce(isAmbiguous || hasConflict || hasInvalid || hasOverflow,
            "internal-source-metadata: empty conflict entry");

        // Cross-check against the row's typed state & has_conflict columns.
        const size_t at = SM.declaredLanguageState + cast(size_t) idx * 5;
        const rowState = row[at].text;
        const rowConflict = row[at + 4].boolean;
        if (isAmbiguous)
            enforce(rowState == "ambiguous" && rowConflict,
                "internal-source-metadata: ambiguous conflict disagrees with row state");
        if (entry["status"].str == "selected")
            enforce(rowState == "present" && rowConflict == hasConflict,
                "internal-source-metadata: selected conflict disagrees with row state");

        enforce(entry["candidates"].type == JSONType.array &&
            entry["candidates"].array.length <= maxMetadataCandidates,
            "internal-source-metadata: invalid candidates array");
        foreach (ref const c; entry["candidates"].array) {
            exactKeys(c, ["value", "rule", "node", "priority"]);
            enforce(c["value"].type == JSONType.string &&
                c["value"].str.length <= maxMetadataValueBytes,
                "internal-source-metadata: invalid candidate value");
            enforce(c["rule"].type == JSONType.string && c["rule"].str.length > 0 &&
                c["rule"].str.length <= 128,
                "internal-source-metadata: invalid candidate rule");
            enforce(c["node"].type == JSONType.integer && c["node"].integer >= 0,
                "internal-source-metadata: invalid candidate node");
            enforce(c["priority"].type == JSONType.integer,
                "internal-source-metadata: invalid candidate priority");
        }
    }
}

/// Validate a single `internal-source-metadata:v1` row against policy, pins,
/// identity derivation, per-field permissions, and conflict provenance invariants.
void validateSourceMetadataRow(const(PV)[] row, ref const SourceMetadataContext context) {
    enforce(row.length == SM.count, "internal-source-metadata: invalid row width");
    enforce(row[SM.version_].integer == internalSourceMetadataSchemaVersion &&
        row[SM.relation].text == internalSourceMetadataRelation &&
        row[SM.profile].text == context.profile &&
        row[SM.commit].text == context.producerCommit &&
        row[SM.executableSha].text == context.executableSha256 &&
        row[SM.custodyId].text == context.custodyId &&
        row[SM.allowDeclaredLanguage].boolean == context.allowDeclaredLanguage &&
        row[SM.allowPublisherName].boolean == context.allowPublisherName &&
        row[SM.allowSiteName].boolean == context.allowSiteName &&
        row[SM.allowModifiedDate].boolean == context.allowModifiedDate &&
        row[SM.allowConflictProvenance].boolean == context.allowConflictProvenance,
        "internal-source-metadata: pin/relation/permission mismatch");

    foreach (at; [SM.captureId, SM.namespace_, SM.sourceKey, SM.recordKey])
        checkIdentityField(row[at].text);
    auto source = SourceLocator(row[SM.namespace_].text, row[SM.sourceKey].text,
        row[SM.recordKey].text);
    enforce(source.datasetNamespace == row[SM.namespace_].text &&
        source.sourceKey == row[SM.sourceKey].text &&
        source.recordKey == row[SM.recordKey].text,
        "internal-source-metadata: source locator not canonical");
    const root = Document(source, OutputName("source.html"));
    enforce(row[SM.rootId].text == root.id.text, "internal-source-metadata: root_id mismatch");
    enforce(row[SM.inputOrdinal].integer >= 0, "internal-source-metadata: negative input_ordinal");

    const hasParent = !row[SM.parentId].isNull;
    enforce(hasParent == !row[SM.childOrdinal].isNull,
        "internal-source-metadata: incomplete child identity");
    if (hasParent) {
        enforce(row[SM.parentId].text == root.id.text && row[SM.childOrdinal].integer >= 0,
            "internal-source-metadata: invalid child lineage");
        checkIdentityField(row[SM.documentId].text);
    } else {
        enforce(row[SM.documentId].text == root.id.text,
            "internal-source-metadata: root document_id mismatch");
    }

    const status = row[SM.status].text;
    enforce(["extracted", "null-input", "invalid-input"].canFind(status),
        "internal-source-metadata: invalid status");
    const extracted = status == "extracted";

    bool anyPermittedConflict = false;
    foreach (i; 0 .. fieldNames.length) {
        const size_t at = SM.declaredLanguageState + i * 5;
        const allowed = extracted && context.fieldAllowed(i);
        const state = row[at].text;
        enforce(["present", "absent", "withheld", "ambiguous"].canFind(state),
            "internal-source-metadata: invalid field state");
        if (!allowed)
            enforce(state == "withheld", "internal-source-metadata: withheld field exposed");

        const present = state == "present";
        const ambiguous = state == "ambiguous";
        enforce(!row[at + 1].isNull == present,
            "internal-source-metadata: value nullability disagrees with state");
        enforce(!row[at + 2].isNull == (present || ambiguous),
            "internal-source-metadata: stage provenance disagrees with state");
        enforce(!row[at + 3].isNull == present,
            "internal-source-metadata: rule provenance disagrees with state");
        if (present) {
            enforce(row[at + 1].text.length <= maxMetadataValueBytes,
                "internal-source-metadata: field value byte budget");
            validate(row[at + 1].text);
            enforce(row[at + 2].text == sourceMetadataStageKey,
                "internal-source-metadata: unexpected stage provenance");
            enforce(row[at + 3].text.length > 0 && row[at + 3].text.length <= 128,
                "internal-source-metadata: invalid rule provenance");
            validate(row[at + 3].text);
        } else if (ambiguous) {
            enforce(row[at + 2].text == sourceMetadataStageKey,
                "internal-source-metadata: unexpected ambiguous stage provenance");
            enforce(row[at + 4].boolean,
                "internal-source-metadata: ambiguous field must set has_conflict");
        } else {
            enforce(!row[at + 4].boolean,
                "internal-source-metadata: absent/withheld field cannot set has_conflict");
        }
        if (row[at + 4].boolean) anyPermittedConflict = true;
    }

    const cpState = row[SM.conflictProvenanceState].text;
    const cpAllowed = extracted && context.allowConflictProvenance;
    enforce(["present", "absent", "withheld"].canFind(cpState),
        "internal-source-metadata: invalid conflict_provenance_state");
    if (!cpAllowed)
        enforce(cpState == "withheld", "internal-source-metadata: conflict provenance withheld");
    const cpPresent = cpState == "present";
    enforce(!row[SM.conflictProvenance].isNull == cpPresent &&
        !row[SM.conflictProvenanceStage].isNull == cpPresent,
        "internal-source-metadata: conflict provenance payload/stage mismatch");
    if (cpPresent) {
        enforce(row[SM.conflictProvenanceStage].text == sourceMetadataStageKey,
            "internal-source-metadata: conflict provenance stage mismatch");
        inspectConflictProvenance(row[SM.conflictProvenance].bytes, row, context);
    } else if (cpAllowed && anyPermittedConflict) {
        enforce(false, "internal-source-metadata: missing conflict provenance for conflicted row");
    }
}

private PV[] projectSourceMetadata(ref const ParsedRootInput root,
        ref const SourceMetadataContext context) {
    if (root.nullInput)
        return baseMetadataRow(root, context, "null-input");

    return withParsedHtml!(
        (const ref HtmlTree tree) {
            const reconcileOwned = context.profile == internalOwnedProfile;
            auto extracted = extractHtmlMetadata(tree, null, true, reconcileOwned);
            auto row = baseMetadataRow(root, context, "extracted");

            const MetadataField[4] fields = [
                extracted.declaredLanguage,
                extracted.publisherName,
                extracted.siteName,
                extracted.modifiedDate,
            ];
            foreach (i; 0 .. fields.length) {
                fillFieldSlot(row, SM.declaredLanguageState + i * 5, fields[i],
                    context.fieldAllowed(i));
            }

            if (!context.allowConflictProvenance) {
                row[SM.conflictProvenanceState] = PV("withheld");
            } else {
                auto payload = encodeConflictProvenance(fields, context);
                if (payload.length > 0) {
                    row[SM.conflictProvenanceState] = PV("present");
                    row[SM.conflictProvenance] = PV.binary(cast(const(ubyte)[]) payload.idup);
                    row[SM.conflictProvenanceStage] = PV(sourceMetadataStageKey);
                } else {
                    row[SM.conflictProvenanceState] = PV("absent");
                }
            }
            return row;
        },
        (HtmlFailure) => baseMetadataRow(root, context, "invalid-input")
    )(root.input, "UTF-8", root.source.recordKey, maxSourceBytes);
}

/// Execute internal source-metadata extraction over a strict `inputSchema` Parquet
/// capture file and stream validated `internal-source-metadata:v1` rows to `writer`.
void executeSourceMetadataInput(string inputPath,
        ref const SourceMetadataContext context, ParquetWriter writer) {
    context.check();
    long ordinal;
    string previousCapture;
    scanRows(inputPath, inputSchema, maxInputRows, (row) {
        auto root = parseRootInput(row, ordinal++);
        enforce(previousCapture < root.captureId,
            "internal-source-metadata: unique capture IDs must be strictly increasing");
        previousCapture = root.captureId;
        auto projected = projectSourceMetadata(root, context);
        long total;
        foreach (ref cell; projected) {
            const len = cell.text.length + cell.bytes.length;
            enforce(len <= maxRootProjectionBytes - total,
                "internal-source-metadata: root projection budget");
            total += len;
        }
        validateSourceMetadataRow(projected, context);
        writer.addRow(projected);
    });
}

/// Verify an `internal-source-metadata:v1` Parquet file and compute its canonical
/// cross-codec semantic SHA-256 digest.
SourceMetadataVerification verifySourceMetadata(string path,
        ref const SourceMetadataContext context) {
    context.check();
    auto digest = Sha256.create();
    digest.put(cast(const(ubyte)[]) "scrubbed-internal-source-metadata:v1\0");
    SourceMetadataVerification result;
    long previousOrdinal = -1;
    string previousCapture;

    scanRows(path, sourceMetadataSchema(), maxInputRows, (row) {
        validateSourceMetadataRow(row, context);
        const ord = row[SM.inputOrdinal].integer;
        const cap = row[SM.captureId].text;
        enforce(ord == previousOrdinal + 1 && previousCapture < cap,
            "internal-source-metadata: missing or reordered input row");
        previousOrdinal = ord;
        previousCapture = cap;

        ++result.rows;
        const status = row[SM.status].text;
        if (status == "extracted") ++result.extracted;
        else if (status == "null-input") ++result.nullInput;
        else if (status == "invalid-input") ++result.invalidInput;

        foreach (i; 0 .. fieldNames.length) {
            const state = row[SM.declaredLanguageState + i * 5].text;
            if (state == "present") ++result.presentFields;
            else if (state == "ambiguous") ++result.ambiguousFields;
            else if (state == "withheld") ++result.withheldFields;
        }
        if (row[SM.conflictProvenanceState].text == "present")
            ++result.conflictRows;

        long rowBytes;
        foreach (ref cell; row) {
            const n = cell.text.length + cell.bytes.length;
            enforce(n <= maxRootProjectionBytes - rowBytes,
                "internal-source-metadata: row projection budget");
            rowBytes += n;
            digestMetadataCell(digest, cell);
        }
    });

    result.digest = toHexString!(LetterCase.lower)(digest.finish()).idup;
    return result;
}

/// Atomic verified no-replace publication of `internal-source-metadata:v1`.
SourceMetadataVerification exportSourceMetadataAtomic(string inputPath,
        string outputPath, ref const SourceMetadataContext context) {
    context.check();
    enforce(!exists(outputPath), "internal-source-metadata: destination exists");
    auto directory = dirName(outputPath);
    if (directory.length == 0) directory = ".";
    enforce(isDir(directory) && !isSymlink(directory),
        "internal-source-metadata: unsafe destination directory");
    auto temporary = buildPath(directory,
        "." ~ baseName(outputPath) ~ ".srcmeta-" ~ randomUUID().toString ~ ".tmp");
    auto z = temporary ~ "\0";
    auto fd = open(z.ptr, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW, 384);
    enforce(fd >= 0, "internal-source-metadata: failed to create private temporary");
    scope(exit) unlink(z.ptr);
    auto file = File.init;
    try file.fdopen(fd, "wb");
    catch (Exception e) {
        close(fd);
        throw e;
    }
    scope(exit) if (file.isOpen) file.close();
    auto writer = new ParquetWriter(sourceMetadataSchema(), file,
        boundedSourceMetadataWriterOptions());
    executeSourceMetadataInput(inputPath, context, writer);
    writer.finishStream();
    file.flush();
    enforce(fsync(file.fileno()) == 0, "internal-source-metadata: output sync failed");
    file.close();
    auto result = verifySourceMetadata(temporary, context);
    auto destination = outputPath ~ "\0";
    enforce(link(z.ptr, destination.ptr) == 0,
        "internal-source-metadata: publication collision or failure");
    return result;
}

private void digestWord(ref Sha256 digest, ulong word) {
    ubyte[8] bytes;
    foreach (i; 0 .. 8) bytes[i] = cast(ubyte)(word >> (i * 8));
    digest.put(bytes[]);
}

private void digestMetadataCell(ref Sha256 digest, ref const PV cell) {
    ubyte[1] kind = [cast(ubyte) cell.kind];
    digest.put(kind[]);
    final switch (cell.kind) {
    case PV.Kind.null_: break;
    case PV.Kind.string_:
        digestWord(digest, cell.text.length);
        digest.put(cast(const(ubyte)[]) cell.text);
        break;
    case PV.Kind.binary:
        digestWord(digest, cell.bytes.length);
        digest.put(cell.bytes);
        break;
    case PV.Kind.integer: digestWord(digest, cast(ulong) cell.integer); break;
    case PV.Kind.real_: digestWord(digest, *cast(const(ulong)*) &cell.real_); break;
    case PV.Kind.boolean: digestWord(digest, cell.boolean ? 1 : 0); break;
    }
}

unittest {
    import std.exception : assertThrown;
    import std.file : mkdirRecurse, read, rmdirRecurse, tempDir;

    auto rootDir = buildPath(tempDir(), "scrubbed-srcmeta-ut-" ~ randomUUID().toString());
    mkdirRecurse(rootDir);
    scope(exit) rmdirRecurse(rootDir);

    // Licensed v1 profiles must be rejected by SourceMetadataContext.
    SourceMetadataContext bad;
    bad.profile = "licensed-ownership-all9:v1";
    bad.producerCommit = "0123456789abcdef0123456789abcdef01234567";
    bad.executableSha256 = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
    bad.custodyId = "custody-001";
    assertThrown(bad.check());

    // Build an input capture file covering:
    //  0: all 4 fields present (with non-UTC literal modified_date + conflict on site_name)
    //  1: ambiguous site_name (two equal-priority og:site_name metas) + absent publisher/modified_date
    //  2: null input
    //  3: invalid UTF-8 input
    const htmlRich =
        `<html lang="en-US"><head>` ~
        `<meta property="og:site_name" content="Metro Chronicle">` ~
        `<meta name="application-name" content="Metro Web">` ~
        `<meta property="article:modified_time" content="2026-04-05T14:30:00+02:00">` ~
        `<script type="application/ld+json">{"@type":"NewsArticle","publisher":{"@type":"Organization","name":"Metro Publishing Group"}}</script>` ~
        `</head><body><article><p>Body text.</p></article></body></html>`;
    const htmlAmbiguous =
        `<html lang="fr"><head>` ~
        `<meta property="og:site_name" content="Journal Alpha">` ~
        `<meta property="og:site_name" content="Journal Beta">` ~
        `</head><body><p>Texte.</p></body></html>`;
    const ubyte[] invalidUtf8 = [0xff, 0xfe, 0x3c, 0x70, 0x3e];

    auto inputPath = buildPath(rootDir, "captures.parquet");
    {
        auto inFile = File(inputPath, "wb");
        auto w = new ParquetWriter(inputSchema, inFile);
        w.addRow([PV(1), PV("cap-001"), PV("ns"), PV("src"), PV("rec-1"),
            PV(1_775_399_400_000_000L), PV.binary(cast(const(ubyte)[]) htmlRich)]);
        w.addRow([PV(1), PV("cap-002"), PV("ns"), PV("src"), PV("rec-2"),
            PV(1_775_399_460_000_000L), PV.binary(cast(const(ubyte)[]) htmlAmbiguous)]);
        w.addRow([PV(1), PV("cap-003"), PV("ns"), PV("src"), PV("rec-3"),
            PV(1_775_399_520_000_000L), PV.null_]);
        w.addRow([PV(1), PV("cap-004"), PV("ns"), PV("src"), PV("rec-4"),
            PV(1_775_399_580_000_000L), PV.binary(invalidUtf8)]);
        w.finishStream();
        inFile.close();
    }

    SourceMetadataContext full;
    full.profile = internalReconciledProfile;
    full.producerCommit = "0123456789abcdef0123456789abcdef01234567";
    full.executableSha256 = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
    full.custodyId = "internal-custody-2026-01";
    full.allowDeclaredLanguage = true;
    full.allowPublisherName = true;
    full.allowSiteName = true;
    full.allowModifiedDate = true;
    full.allowConflictProvenance = true;

    auto out1 = buildPath(rootDir, "out1.parquet");
    auto out2 = buildPath(rootDir, "out2.parquet");
    auto v1 = exportSourceMetadataAtomic(inputPath, out1, full);
    auto v2 = exportSourceMetadataAtomic(inputPath, out2, full);

    // Deterministic byte-identical replay and semantic digest.
    assert(cast(const(ubyte)[]) read(out1) == cast(const(ubyte)[]) read(out2));
    assert(v1.digest == v2.digest);
    assert(v1.rows == 4);
    assert(v1.extracted == 2);
    assert(v1.nullInput == 1);
    assert(v1.invalidInput == 1);
    assert(v1.presentFields == 5); // row0: 4 present, row1: declared_language present
    assert(v1.ambiguousFields == 1); // row1: site_name ambiguous
    assert(v1.withheldFields == 8); // row2 + row3: 4 fields each withheld
    assert(v1.conflictRows == 2); // row0 site_name conflict + row1 site_name ambiguous

    // Output collision must fail closed.
    assertThrown(exportSourceMetadataAtomic(inputPath, out1, full));

    // Partial permissions: withhold site_name and verify conflict_provenance does NOT leak it!
    SourceMetadataContext partial = full;
    partial.allowSiteName = false;
    auto outPartial = buildPath(rootDir, "out-partial.parquet");
    auto vp = exportSourceMetadataAtomic(inputPath, outPartial, partial);
    assert(vp.rows == 4);
    assert(vp.ambiguousFields == 0); // site_name is withheld, not ambiguous
    assert(vp.conflictRows == 0); // only site_name had conflicts, and it is withheld!
    // Verifying partial file with full context must fail closed.
    assertThrown(verifySourceMetadata(outPartial, full));
}
