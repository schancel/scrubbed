/// Bounded, synchronous JSONL effects adapter. No CLI policy is owned here.
module effects.jsonl_stream;

import domain.document : DocumentId, SourceLocator;
import std.array : Appender, appender;
import std.conv : to;
import std.json : JSONType, JSONValue, parseJSON;
import std.utf : encode, validate;

alias ReadBytes = size_t delegate(ubyte[] destination);
alias WriteBytes = void delegate(const(ubyte)[] bytes);
alias TextTransform = string delegate(string field, string text, DocumentId id);
alias DocumentTransform = string delegate(string field, string text,
    SourceLocator source, size_t selectedOrdinal);
/// Called synchronously only after the complete encoded record was accepted
/// by the writer; framing/output failures never call it for the current line.
alias DocumentCommit = void delegate(SourceLocator source);
/// Optional hook called after all selected fields on a record finish, returning
/// an inline JSON value to attach under `metaField` before bounded encoding.
alias DocumentMetaBuilder = JSONValue delegate(SourceLocator source);

/// One child record to emit in split-fanout JSONL mode.
struct JsonlSplitChildRecord {
    DocumentId documentId;
    DocumentId parentId;
    size_t childOrdinal;
    string text;
}

/// Complete per-root fanout outcome returned by `SplitDocumentTransform`.
struct JsonlSplitBatchResult {
    bool quarantined;
    string reason;
    JsonlSplitChildRecord[] children;
}

/// Summary statistics for `processJsonlSplitDocuments`.
struct JsonlSplitStats {
    size_t emittedRoots;
    size_t emittedChildren;
    size_t quarantinedRoots;
}

alias SplitDocumentTransform = JsonlSplitBatchResult delegate(
    string field, string text, SourceLocator source);
/// Called synchronously BEFORE any child stdout lines for a root are written.
/// Return a non-empty reason to atomically quarantine the entire root record.
alias SplitBatchPrepare = string delegate(SourceLocator source,
    const(JsonlSplitChildRecord)[] children);
/// Called synchronously AFTER all child stdout lines for a root are written.
alias SplitBatchCommit = void delegate(SourceLocator source);
/// Called synchronously whenever a root record is atomically quarantined.
alias SplitBatchQuarantine = void delegate(size_t line, DocumentId rootId,
    string reason);

enum JsonlFailureKind {
    inputLimit, malformedJson, invalidText, outputLimit, reader, writer,
    rejected, quarantined, unsupportedFanout,
}

enum JsonlDecisionKind { rejected, quarantined, unsupportedFanout }

/// A selected-field adapter can report a typed document decision without
/// teaching the JSON framing layer how that decision was produced.
final class JsonlDecisionFailure : Exception {
    JsonlDecisionKind kind;

    this(JsonlDecisionKind kind, string detail) {
        super(detail);
        this.kind = kind;
    }
}

final class JsonlFailure : Exception {
    JsonlFailureKind kind;
    size_t line;
    DocumentId documentId;
    size_t completedRecords;
    bool partialOutputPossible;
    Exception original;
    size_t selectedOrdinal = size_t.max;

    this(JsonlFailureKind kind, size_t line, DocumentId id, size_t completed,
        bool partial, string detail, Exception original = null,
        size_t selectedOrdinal = size_t.max) {
        super(detail);
        this.kind = kind;
        this.line = line;
        documentId = id;
        completedRecords = completed;
        partialOutputPossible = partial;
        this.original = original;
        this.selectedOrdinal = selectedOrdinal;
    }
}

struct JsonlLimits {
    size_t rawLineBytes;
    size_t outputRecordBytes;
}

/// The caller supplies a stable logical source key; transport/output names are not IDs.
/// A failing record stops processing. Earlier completed records remain written.
size_t processJsonl(ReadBytes read, WriteBytes write, string datasetNamespace,
    string sourceKey, const(string)[] fields, TextTransform transform,
    JsonlLimits limits) {
    if (transform is null)
        throw new Exception("JSONL callbacks and byte caps must be configured");
    return processJsonlDocuments(read, write, datasetNamespace, sourceKey, fields,
        (string field, string text, SourceLocator source,
                size_t selectedOrdinal) =>
            transform(field, text, DocumentId.from(source)), limits);
}

/// Variant for typed document execution. The line locator is constructed once
/// at the framing boundary and remains the selected field's document identity.
size_t processJsonlDocuments(ReadBytes read, WriteBytes write,
    string datasetNamespace, string sourceKey, const(string)[] fields,
    DocumentTransform transform, JsonlLimits limits,
    scope DocumentCommit committed = null, string metaField = null,
    scope DocumentMetaBuilder buildMeta = null) {
    if (read is null || write is null || transform is null || !limits.rawLineBytes ||
        !limits.outputRecordBytes)
        throw new Exception("JSONL callbacks and byte caps must be configured");
    // Validate identity before reading or writing.
    SourceLocator(datasetNamespace, sourceKey, "1");
    foreach (field; fields) validate(field);
    if (metaField.length) validate(metaField);

    size_t lineNumber, completed;
    ubyte[] line;
    ubyte[4096] chunk;
    for (;;) {
        size_t n;
        try n = read(chunk[]);
        catch (Exception error) {
            auto ordinal = lineNumber + 1;
            throw new JsonlFailure(JsonlFailureKind.reader, ordinal,
                DocumentId.from(SourceLocator(datasetNamespace, sourceKey,
                    ordinal.to!string)), completed, false,
                "JSONL reader failed: " ~ error.msg);
        }
        if (n > chunk.length) throw new Exception("JSONL reader exceeded its buffer");
        size_t start;
        foreach (i, c; chunk[0 .. n]) if (c == '\n') {
            if (start < i) {
                auto bytes = chunk[start .. i];
                if (bytes.length > size_t.max - line.length ||
                    line.length + bytes.length > limits.rawLineBytes &&
                    !(line.length + bytes.length == limits.rawLineBytes + 1 &&
                        bytes[$ - 1] == '\r'))
                    throw new JsonlFailure(JsonlFailureKind.inputLimit, lineNumber + 1,
                        DocumentId.from(SourceLocator(datasetNamespace, sourceKey,
                            (lineNumber + 1).to!string)), completed, false,
                        "JSONL raw line exceeds byte cap");
                line ~= bytes;
            }
            ++lineNumber;
            processLine(line, lineNumber, completed, write, datasetNamespace,
                sourceKey, fields, transform, limits, committed, metaField,
                buildMeta);
            line.length = 0;
            ++completed;
            start = i + 1;
        }
        if (start < n) {
            auto bytes = chunk[start .. n];
            if (bytes.length > size_t.max - line.length ||
                line.length + bytes.length > limits.rawLineBytes &&
                !(line.length + bytes.length == limits.rawLineBytes + 1 &&
                    bytes[$ - 1] == '\r'))
                throw new JsonlFailure(JsonlFailureKind.inputLimit, lineNumber + 1,
                    DocumentId.from(SourceLocator(datasetNamespace, sourceKey,
                        (lineNumber + 1).to!string)), completed, false,
                    "JSONL raw line exceeds byte cap");
            line ~= bytes;
        }
        if (!n) break;
    }
    if (line.length) {
        ++lineNumber;
        processLine(line, lineNumber, completed, write, datasetNamespace,
            sourceKey, fields, transform, limits, committed, metaField,
            buildMeta);
        ++completed;
    }
    return completed;
}

private void processLine(ubyte[] raw, size_t ordinal, size_t completed,
    WriteBytes write, string datasetNamespace, string sourceKey,
    const(string)[] fields, DocumentTransform transform, JsonlLimits limits,
    scope DocumentCommit committed, string metaField = null,
    scope DocumentMetaBuilder buildMeta = null) {
    if (raw.length && raw[$ - 1] == '\r') raw = raw[0 .. $ - 1];
    auto source = SourceLocator(datasetNamespace, sourceKey, ordinal.to!string);
    auto id = DocumentId.from(source);
    if (raw.length > limits.rawLineBytes)
        throw new JsonlFailure(JsonlFailureKind.inputLimit, ordinal, id, completed,
            false, "JSONL raw line exceeds byte cap");
    JSONValue record;
    try {
        auto text = cast(string) raw;
        validate(text);
        auto scanner = JsonSafety(text);
        scanner.check();
        record = parseJSON(text);
        if (record.type != JSONType.object) throw new Exception("record is not an object");
    } catch (Exception error) {
        throw new JsonlFailure(JsonlFailureKind.malformedJson, ordinal, id,
            completed, false, "invalid JSONL object: " ~ error.msg);
    }
    foreach (selectedOrdinal, field; fields) {
        auto found = field in record.object;
        if (found is null) continue;
        if (found.type != JSONType.string)
            throw new JsonlFailure(JsonlFailureKind.invalidText, ordinal, id,
                completed, false, "selected field is not text: " ~ field,
                null, selectedOrdinal);
        try {
            auto changed = transform(field, found.str, source, selectedOrdinal);
            validate(changed);
            if (changed.length > limits.outputRecordBytes)
                throw new JsonlFailure(JsonlFailureKind.outputLimit, ordinal, id,
                    completed, false, "transformed text exceeds output cap",
                    null, selectedOrdinal);
            *found = JSONValue(changed);
        } catch (JsonlFailure error) { throw error; }
        catch (JsonlDecisionFailure error) {
            JsonlFailureKind kind;
            final switch (error.kind) {
            case JsonlDecisionKind.rejected:
                kind = JsonlFailureKind.rejected;
                break;
            case JsonlDecisionKind.quarantined:
                kind = JsonlFailureKind.quarantined;
                break;
            case JsonlDecisionKind.unsupportedFanout:
                kind = JsonlFailureKind.unsupportedFanout;
                break;
            }
            throw new JsonlFailure(kind, ordinal, id, completed, false,
                error.msg, error, selectedOrdinal);
        }
        catch (Exception error) {
            throw new JsonlFailure(JsonlFailureKind.invalidText, ordinal, id,
                completed, false, "selected text rejected: " ~ error.msg,
                error, selectedOrdinal);
        }
    }
    if (metaField.length && buildMeta !is null)
        record[metaField] = buildMeta(source);
    auto encoded = appender!string();
    try {
        encodeBounded(record, encoded, limits.outputRecordBytes - 1);
    } catch (Exception error) {
        throw new JsonlFailure(JsonlFailureKind.outputLimit, ordinal, id,
            completed, false, "serialized JSONL record exceeds output cap: " ~ error.msg);
    }
    encoded.put("\n");
    try write(cast(const(ubyte)[]) encoded.data);
    catch (Exception error) {
        throw new JsonlFailure(JsonlFailureKind.writer, ordinal, id,
            completed, true, "JSONL writer failed; current record may be partial: " ~ error.msg);
    }
    if (committed !is null) committed(source);
}

/// Bounded split-fanout JSONL stream processor. For each root JSONL object,
/// transforms `field` into 1..N child records, buffers and cap-checks every
/// child JSONL line and optional `prepare` hook BEFORE flushing a single byte
/// to `write`. Any stage quarantine, missing/non-string field, child output-cap
/// overflow, or `prepare` quarantine atomically drops the entire root record
/// (zero stdout lines, zero commit) and continues to the next root record.
JsonlSplitStats processJsonlSplitDocuments(ReadBytes read, WriteBytes write,
    string datasetNamespace, string sourceKey, string field,
    SplitDocumentTransform transform, JsonlLimits limits,
    scope SplitBatchPrepare prepare = null,
    scope SplitBatchCommit committed = null,
    scope SplitBatchQuarantine onQuarantine = null) {
    if (read is null || write is null || transform is null || !limits.rawLineBytes ||
        !limits.outputRecordBytes || !field.length)
        throw new Exception("JSONL split callbacks, field, and byte caps must be configured");
    SourceLocator(datasetNamespace, sourceKey, "1");
    validate(field);

    JsonlSplitStats stats;
    size_t lineNumber;
    ubyte[] line;
    ubyte[4096] chunk;
    for (;;) {
        size_t n;
        try n = read(chunk[]);
        catch (Exception error) {
            auto ordinal = lineNumber + 1;
            throw new JsonlFailure(JsonlFailureKind.reader, ordinal,
                DocumentId.from(SourceLocator(datasetNamespace, sourceKey,
                    ordinal.to!string)), stats.emittedRoots, false,
                "JSONL reader failed: " ~ error.msg);
        }
        if (n > chunk.length) throw new Exception("JSONL reader exceeded its buffer");
        size_t start;
        foreach (i, c; chunk[0 .. n]) if (c == '\n') {
            if (start < i) {
                auto bytes = chunk[start .. i];
                if (bytes.length > size_t.max - line.length ||
                    line.length + bytes.length > limits.rawLineBytes &&
                    !(line.length + bytes.length == limits.rawLineBytes + 1 &&
                        bytes[$ - 1] == '\r'))
                    throw new JsonlFailure(JsonlFailureKind.inputLimit, lineNumber + 1,
                        DocumentId.from(SourceLocator(datasetNamespace, sourceKey,
                            (lineNumber + 1).to!string)), stats.emittedRoots, false,
                        "JSONL raw line exceeds byte cap");
                line ~= bytes;
            }
            ++lineNumber;
            processSplitLine(line, lineNumber, stats, write, datasetNamespace,
                sourceKey, field, transform, limits, prepare, committed,
                onQuarantine);
            line.length = 0;
            start = i + 1;
        }
        if (start < n) {
            auto bytes = chunk[start .. n];
            if (bytes.length > size_t.max - line.length ||
                line.length + bytes.length > limits.rawLineBytes &&
                !(line.length + bytes.length == limits.rawLineBytes + 1 &&
                    bytes[$ - 1] == '\r'))
                throw new JsonlFailure(JsonlFailureKind.inputLimit, lineNumber + 1,
                    DocumentId.from(SourceLocator(datasetNamespace, sourceKey,
                        (lineNumber + 1).to!string)), stats.emittedRoots, false,
                    "JSONL raw line exceeds byte cap");
            line ~= bytes;
        }
        if (!n) break;
    }
    if (line.length) {
        ++lineNumber;
        processSplitLine(line, lineNumber, stats, write, datasetNamespace,
            sourceKey, field, transform, limits, prepare, committed,
            onQuarantine);
    }
    return stats;
}

private void processSplitLine(ubyte[] raw, size_t ordinal,
    ref JsonlSplitStats stats, WriteBytes write, string datasetNamespace,
    string sourceKey, string field, SplitDocumentTransform transform,
    JsonlLimits limits, scope SplitBatchPrepare prepare,
    scope SplitBatchCommit committed,
    scope SplitBatchQuarantine onQuarantine) {
    if (raw.length && raw[$ - 1] == '\r') raw = raw[0 .. $ - 1];
    auto source = SourceLocator(datasetNamespace, sourceKey, ordinal.to!string);
    auto id = DocumentId.from(source);
    if (raw.length > limits.rawLineBytes)
        throw new JsonlFailure(JsonlFailureKind.inputLimit, ordinal, id,
            stats.emittedRoots, false, "JSONL raw line exceeds byte cap");
    JSONValue record;
    try {
        auto text = cast(string) raw;
        validate(text);
        auto scanner = JsonSafety(text);
        scanner.check();
        record = parseJSON(text);
        if (record.type != JSONType.object) throw new Exception("record is not an object");
    } catch (Exception error) {
        throw new JsonlFailure(JsonlFailureKind.malformedJson, ordinal, id,
            stats.emittedRoots, false, "invalid JSONL object: " ~ error.msg);
    }

    void quarantineRoot(string reason) {
        ++stats.quarantinedRoots;
        if (onQuarantine !is null) onQuarantine(ordinal, id, reason);
    }

    if ("documentId" in record.object || "parentId" in record.object ||
            "childOrdinal" in record.object) {
        quarantineRoot("reservedIdentityFieldCollision");
        return;
    }

    auto found = field in record.object;
    if (found is null) {
        quarantineRoot("missingSelectedField:" ~ field);
        return;
    }
    if (found.type != JSONType.string) {
        quarantineRoot("nonStringSelectedField:" ~ field);
        return;
    }

    JsonlSplitBatchResult batch;
    try {
        batch = transform(field, found.str, source);
    } catch (Exception error) {
        quarantineRoot("transformError:" ~ error.msg);
        return;
    }
    if (batch.quarantined || batch.children.length == 0) {
        quarantineRoot(batch.reason.length ? batch.reason : "emptyFanout");
        return;
    }

    // Buffer and cap-check ALL child JSONL lines before emitting a single byte.
    string[] encodedLines;
    encodedLines.reserve(batch.children.length);
    foreach (ref child; batch.children) {
        try {
            validate(child.text);
        } catch (Exception error) {
            quarantineRoot("invalidChildUtf8:" ~ error.msg);
            return;
        }
        if (child.text.length > limits.outputRecordBytes) {
            quarantineRoot("outputLimit:child text exceeds output cap");
            return;
        }
        JSONValue[string] childObj;
        foreach (k, v; record.object) childObj[k] = v;
        childObj[field] = JSONValue(child.text);
        childObj["documentId"] = JSONValue(child.documentId.text);
        childObj["parentId"] = JSONValue(child.parentId.text);
        childObj["childOrdinal"] = JSONValue(child.childOrdinal);
        auto encoded = appender!string();
        try {
            encodeBounded(JSONValue(childObj), encoded, limits.outputRecordBytes - 1);
        } catch (Exception error) {
            quarantineRoot("outputLimit:" ~ error.msg);
            return;
        }
        encoded.put("\n");
        encodedLines ~= encoded.data;
    }

    // Validate/stage sidecars (if any) BEFORE writing any stdout line.
    if (prepare !is null) {
        string prepError;
        try {
            prepError = prepare(source, batch.children);
        } catch (Exception error) {
            prepError = "sidecarPrepareError:" ~ error.msg;
        }
        if (prepError.length) {
            quarantineRoot(prepError);
            return;
        }
    }

    // All children and sidecars passed every cap: flush atomically per root.
    foreach (lineBytes; encodedLines) {
        try write(cast(const(ubyte)[]) lineBytes);
        catch (Exception error) {
            throw new JsonlFailure(JsonlFailureKind.writer, ordinal, id,
                stats.emittedRoots, true,
                "JSONL writer failed; current record may be partial: " ~ error.msg);
        }
    }
    if (committed !is null) committed(source);
    ++stats.emittedRoots;
    stats.emittedChildren += encodedLines.length;
}

private void putBounded(ref Appender!string output, const(char)[] piece, size_t cap) {
    if (piece.length > cap - output.data.length)
        throw new Exception("byte cap reached");
    output.put(piece);
}

private struct BoundedJsonSink {
    Appender!string* output;
    size_t cap;

    void put(char value) {
        if (output.data.length == cap)
            throw new Exception("byte cap reached");
        output.put(value);
    }

    void put(const(char)[] value) {
        putBounded(*output, value, cap);
    }

    void put(dchar value) {
        char[4] bytes;
        auto length = encode(bytes, value);
        putBounded(*output, bytes[0 .. length], cap);
    }
}

private void scalarBounded(ref Appender!string output, JSONValue value, size_t cap) {
    auto sink = BoundedJsonSink(&output, cap);
    value.toString(sink);
}

private void quotedBounded(ref Appender!string output, string value, size_t cap) {
    // Refuse an impossible string before entering std.json's scalar encoder.
    // Its sink overload preserves the library's escaping while enforcing the
    // cap directly in the destination buffer.
    if (value.length > cap - output.data.length)
        throw new Exception("string exceeds remaining byte cap");
    scalarBounded(output, JSONValue(value), cap);
}

private void encodeBounded(JSONValue value, ref Appender!string output, size_t cap) {
    final switch (value.type) {
        case JSONType.object:
            putBounded(output, "{", cap);
            bool first = true;
            foreach (key, child; value.object) {
                if (!first) putBounded(output, ",", cap);
                first = false;
                quotedBounded(output, key, cap);
                putBounded(output, ":", cap);
                encodeBounded(child, output, cap);
            }
            putBounded(output, "}", cap);
            return;
        case JSONType.array:
            putBounded(output, "[", cap);
            foreach (i, child; value.array) {
                if (i) putBounded(output, ",", cap);
                encodeBounded(child, output, cap);
            }
            putBounded(output, "]", cap);
            return;
        case JSONType.string:
            quotedBounded(output, value.str, cap);
            return;
        case JSONType.integer:
        case JSONType.uinteger:
        case JSONType.float_:
        case JSONType.true_:
        case JSONType.false_:
        case JSONType.null_:
            scalarBounded(output, value, cap);
            return;
    }
}

/// Preflight ambiguous values that std.json would otherwise silently collapse:
/// duplicate decoded keys at any depth and numbers outside exact signed/unsigned
/// 64-bit integer semantics. Decimal/exponent forms are deliberately rejected.
private struct JsonSafety {
    string input;
    size_t at;
    size_t depth;

    void check() {
        value();
        space();
        if (at != input.length) throw new Exception("trailing JSON content");
    }

    void space() {
        while (at < input.length && (input[at] == ' ' || input[at] == '\t' ||
            input[at] == '\r' || input[at] == '\n')) ++at;
    }

    void need(char c) {
        space();
        if (at == input.length || input[at] != c) throw new Exception("invalid JSON punctuation");
        ++at;
    }

    string quoted() {
        space();
        auto start = at;
        need('"');
        bool escape;
        while (at < input.length) {
            auto c = input[at++];
            if (escape) { escape = false; continue; }
            if (c == '\\') { escape = true; continue; }
            if (c == '"') return parseJSON(input[start .. at]).str;
        }
        throw new Exception("unterminated JSON string");
    }

    void value() {
        space();
        if (at == input.length) throw new Exception("missing JSON value");
        if (input[at] == '"') { quoted(); return; }
        if (input[at] == '{' || input[at] == '[') {
            if (++depth > 64) throw new Exception("JSON nesting exceeds 64");
            auto object = input[at++] == '{';
            space();
            if (at < input.length && input[at] == (object ? '}' : ']')) {
                ++at; --depth; return;
            }
            bool[string] keys;
            for (;;) {
                if (object) {
                    auto key = quoted();
                    if (key in keys) throw new Exception("duplicate JSON object key");
                    keys[key] = true;
                    need(':');
                }
                value();
                space();
                if (at < input.length && input[at] == ',') { ++at; continue; }
                need(object ? '}' : ']');
                --depth;
                return;
            }
        }
        auto start = at;
        while (at < input.length && input[at] != ',' && input[at] != '}' &&
            input[at] != ']' && input[at] != ' ' && input[at] != '\t' &&
            input[at] != '\r' && input[at] != '\n') ++at;
        auto token = input[start .. at];
        if (token.length && (token[0] == '-' || (token[0] >= '0' && token[0] <= '9'))) {
            foreach (c; token)
                if (c == '.' || c == 'e' || c == 'E')
                    throw new Exception("decimal/exponent number is not lossless");
            // parseJSON validates lexical grammar and integer range.
        }
        parseJSON(token);
    }
}

unittest {
    // Issue #680: bounded split-fanout JSONL streaming with atomic per-root
    // quarantine (zero partial lines on child overflow, sidecar cap overflow,
    // or stage quarantine; subsequent valid roots succeed).
    import std.string : splitLines;

    string input =
        `{"url":"https://a.example/1","html":"ok-two"}` ~ "\n" ~
        `{"url":"https://a.example/2","html":"oversize-second"}` ~ "\n" ~
        `{"url":"https://a.example/3","html":"sidecar-overflow"}` ~ "\n" ~
        `{"url":"https://a.example/4","html":"stage-quarantine"}` ~ "\n" ~
        `{"url":"https://a.example/5","html":"ok-one"}` ~ "\n";
    size_t pos;
    ubyte[] output;
    size_t commitCount;
    size_t[] quarantinedLines;
    string[] quarantineReasons;

    auto childId(SourceLocator src, size_t ord) {
        return DocumentId.from(SourceLocator(src.datasetNamespace, src.sourceKey,
            src.recordKey ~ "#c" ~ ord.to!string));
    }

    auto stats = processJsonlSplitDocuments(
        (ubyte[] dst) {
            if (pos >= input.length) return 0;
            auto n = dst.length < input.length - pos ? dst.length : input.length - pos;
            dst[0 .. n] = cast(const(ubyte)[]) input[pos .. pos + n];
            pos += n;
            return n;
        },
        (const(ubyte)[] bytes) { output ~= bytes; },
        "ns", "src", "html",
        (string field, string text, SourceLocator source) {
            auto rootId = DocumentId.from(source);
            if (text == "ok-two") {
                return JsonlSplitBatchResult(false, null, [
                    JsonlSplitChildRecord(childId(source, 0), rootId, 0, "primary"),
                    JsonlSplitChildRecord(childId(source, 1), rootId, 1, "replies"),
                ]);
            }
            if (text == "oversize-second") {
                char[] huge = new char[400];
                huge[] = 'x';
                return JsonlSplitBatchResult(false, null, [
                    JsonlSplitChildRecord(childId(source, 0), rootId, 0, "fits"),
                    JsonlSplitChildRecord(childId(source, 1), rootId, 1, huge.idup),
                ]);
            }
            if (text == "sidecar-overflow") {
                return JsonlSplitBatchResult(false, null, [
                    JsonlSplitChildRecord(childId(source, 0), rootId, 0, "c0"),
                    JsonlSplitChildRecord(childId(source, 1), rootId, 1, "c1"),
                ]);
            }
            if (text == "stage-quarantine") {
                return JsonlSplitBatchResult(true, "quarantined:empty", null);
            }
            return JsonlSplitBatchResult(false, null, [
                JsonlSplitChildRecord(childId(source, 0), rootId, 0, "final"),
            ]);
        },
        JsonlLimits(4096, 300),
        (SourceLocator source, const(JsonlSplitChildRecord)[] children) {
            if (source.recordKey == "3") return "sidecarLimit";
            return null;
        },
        (SourceLocator _) { ++commitCount; },
        (size_t line, DocumentId _, string reason) {
            quarantinedLines ~= line;
            quarantineReasons ~= reason;
        });

    assert(stats.emittedRoots == 2);
    assert(stats.emittedChildren == 3);
    assert(stats.quarantinedRoots == 3);
    assert(commitCount == 2);
    assert(quarantinedLines == [2, 3, 4]);

    auto lines = (cast(string) output).splitLines();
    assert(lines.length == 3);
    auto r0 = parseJSON(lines[0]);
    auto r1 = parseJSON(lines[1]);
    auto r2 = parseJSON(lines[2]);
    assert(r0["url"].str == "https://a.example/1" && r0["html"].str == "primary" &&
        r0["childOrdinal"].integer == 0);
    assert(r1["url"].str == "https://a.example/1" && r1["html"].str == "replies" &&
        r1["childOrdinal"].integer == 1 &&
        r1["parentId"].str == r0["parentId"].str &&
        r1["documentId"].str != r0["documentId"].str);
    assert(r2["url"].str == "https://a.example/5" && r2["html"].str == "final" &&
        r2["childOrdinal"].integer == 0);
}

unittest {
    // Issue #680 review: input records containing reserved split identity keys
    // (`documentId`, `parentId`, `childOrdinal`) must be atomically quarantined
    // rather than silently overwritten.
    import std.string : splitLines;

    string input =
        `{"url":"https://a.example/1","documentId":"user-id","html":"body1"}` ~ "\n" ~
        `{"url":"https://a.example/2","parentId":"user-parent","html":"body2"}` ~ "\n" ~
        `{"url":"https://a.example/3","childOrdinal":9,"html":"body3"}` ~ "\n" ~
        `{"url":"https://a.example/4","html":"ok"}` ~ "\n";
    size_t pos;
    ubyte[] output;
    size_t[] quarantinedLines;
    string[] quarantineReasons;
    size_t transformCalls;

    auto stats = processJsonlSplitDocuments(
        (ubyte[] dst) {
            if (pos >= input.length) return 0;
            auto n = dst.length < input.length - pos ? dst.length : input.length - pos;
            dst[0 .. n] = cast(const(ubyte)[]) input[pos .. pos + n];
            pos += n;
            return n;
        },
        (const(ubyte)[] bytes) { output ~= bytes; },
        "ns", "src", "html",
        (string field, string text, SourceLocator source) {
            ++transformCalls;
            auto rootId = DocumentId.from(source);
            return JsonlSplitBatchResult(false, null, [
                JsonlSplitChildRecord(rootId, rootId, 0, "clean:" ~ text),
            ]);
        },
        JsonlLimits(4096, 512),
        null,
        null,
        (size_t line, DocumentId _, string reason) {
            quarantinedLines ~= line;
            quarantineReasons ~= reason;
        });

    assert(stats.emittedRoots == 1 && stats.emittedChildren == 1);
    assert(stats.quarantinedRoots == 3);
    assert(transformCalls == 1);
    assert(quarantinedLines == [1, 2, 3]);
    assert(quarantineReasons == [
        "reservedIdentityFieldCollision",
        "reservedIdentityFieldCollision",
        "reservedIdentityFieldCollision",
    ]);
    auto lines = (cast(string) output).splitLines();
    assert(lines.length == 1 && parseJSON(lines[0])["url"].str == "https://a.example/4");
}
