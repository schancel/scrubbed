/// Standalone native CLI wrapper for internal-source-metadata:v1 interop tests.
module source_metadata_tool;

import effects.columnar_source_metadata;
import effects.columnar_file : executableSha;
import std.algorithm.searching : startsWith;
import std.exception : enforce;
import std.json : JSONValue;
import std.stdio : stderr, writeln;

int main(string[] args) {
    try {
        enforce(args.length >= 2, "missing verb");
        const verb = args[1];
        enforce(verb == "export" || verb == "verify", "unknown verb");
        const exporting = verb == "export";
        string input, output;
        SourceMetadataContext context;
        bool[string] seen;
        for (size_t i = 2; i < args.length; ++i) {
            auto key = args[i];
            enforce(key !in seen, "duplicate flag");
            seen[key] = true;
            if (key == "--allow-declared-language") { context.allowDeclaredLanguage = true; continue; }
            if (key == "--allow-publisher-name") { context.allowPublisherName = true; continue; }
            if (key == "--allow-site-name") { context.allowSiteName = true; continue; }
            if (key == "--allow-modified-date") { context.allowModifiedDate = true; continue; }
            if (key == "--allow-conflict-provenance") { context.allowConflictProvenance = true; continue; }
            enforce(i + 1 < args.length, "missing value");
            auto value = args[++i];
            enforce(value.length && !value.startsWith("--"), "invalid value");
            switch (key) {
            case "--input": input = value; break;
            case "--output":
                enforce(exporting);
                output = value;
                break;
            case "--profile": context.profile = value; break;
            case "--producer-commit": context.producerCommit = value; break;
            case "--producer-executable-sha256":
                enforce(!exporting);
                context.executableSha256 = value;
                break;
            case "--custody-id": context.custodyId = value; break;
            default: enforce(false, "unknown flag");
            }
        }
        enforce(input.length && (!exporting || output.length), "missing path");
        if (exporting) context.executableSha256 = executableSha();
        context.check();
        auto result = exporting
            ? exportSourceMetadataAtomic(input, output, context)
            : verifySourceMetadata(input, context);
        writeln(JSONValue([
            "rows": JSONValue(result.rows),
            "extracted": JSONValue(result.extracted),
            "null_input": JSONValue(result.nullInput),
            "invalid_input": JSONValue(result.invalidInput),
            "present_fields": JSONValue(result.presentFields),
            "ambiguous_fields": JSONValue(result.ambiguousFields),
            "withheld_fields": JSONValue(result.withheldFields),
            "conflict_rows": JSONValue(result.conflictRows),
            "executable_sha256": JSONValue(context.executableSha256),
            "semantic_sha256": JSONValue(result.digest),
        ]).toString);
        return 0;
    } catch (Exception e) {
        stderr.writeln("source-metadata-tool: failed: ", e.msg);
        return 1;
    }
}
