/// Generates a CycloneDX 1.5 JSON SBOM for scrubbed from VERSION,
/// dub.selections.json, and THIRD_PARTY_NOTICES.md.
///
/// Usage:
///   ldc2 -run scripts/generate_sbom.d [--output <path>] [--repo <dir>] [--version <ver>]
module generate_sbom;

import std.algorithm.sorting : sort;
import std.datetime.systime : Clock;
import std.datetime.timezone : UTC;
import std.file : exists, readText, write;
import std.format : format;
import std.json : JSONOptions, JSONType, JSONValue, parseJSON;
import std.path : buildPath;
import std.regex : matchFirst, regex;
import std.stdio : stderr, writeln;
import std.string : strip;
import std.uuid : randomUUID;

private struct ComponentSpec {
    string name;
    string versionStr;
    string purl;
    string licenseId;
    string licenseName;
    string description;
    string linkage;
    string supplier;
}

private string extractRequiredVersion(string text, string pattern, string label) {
    auto m = matchFirst(text, regex(pattern));
    if (m.empty || m.length < 2 || m[1].length == 0) {
        throw new Exception("failed to extract version for " ~ label ~
            " from THIRD_PARTY_NOTICES.md");
    }
    return m[1].idup;
}

private JSONValue makeLicenseEntry(string licenseId, string licenseName) {
    JSONValue lic = JSONValue.emptyObject;
    if (licenseId.length > 0) {
        lic["id"] = licenseId;
    } else {
        lic["name"] = licenseName;
    }
    JSONValue wrapper = JSONValue.emptyObject;
    wrapper["license"] = lic;
    JSONValue arr = JSONValue.emptyArray;
    arr.array ~= wrapper;
    return arr;
}

private JSONValue makeComponentJson(const ComponentSpec spec) {
    JSONValue comp = JSONValue.emptyObject;
    comp["type"] = "library";
    comp["bom-ref"] = spec.name ~ "@" ~ spec.versionStr;
    comp["name"] = spec.name;
    comp["version"] = spec.versionStr;
    comp["purl"] = spec.purl;
    comp["description"] = spec.description;
    comp["licenses"] = makeLicenseEntry(spec.licenseId, spec.licenseName);

    if (spec.supplier.length > 0) {
        JSONValue sup = JSONValue.emptyObject;
        sup["name"] = spec.supplier;
        comp["supplier"] = sup;
    }

    JSONValue prop = JSONValue.emptyObject;
    prop["name"] = "scrubbed:linkage";
    prop["value"] = spec.linkage;
    JSONValue props = JSONValue.emptyArray;
    props.array ~= prop;
    comp["properties"] = props;

    return comp;
}

private ComponentSpec[] loadDubDependencies(string selectionsPath) {
    auto raw = readText(selectionsPath);
    auto parsed = parseJSON(raw);
    if (parsed.type != JSONType.object || ("versions" !in parsed)) {
        throw new Exception("dub.selections.json missing top-level \"versions\" object");
    }
    auto versionsObj = parsed["versions"];
    if (versionsObj.type != JSONType.object) {
        throw new Exception("dub.selections.json \"versions\" is not an object");
    }

    string[] names;
    foreach (k, _; versionsObj.object) {
        names ~= k;
    }
    sort(names);

    ComponentSpec[] deps;
    foreach (name; names) {
        auto val = versionsObj[name];
        if (val.type != JSONType.string) {
            continue;
        }
        auto ver = val.str.strip;
        string licId;
        string licName;
        string desc;
        switch (name) {
            case "argparse":
                licId = "BSL-1.0";
                desc = "D command-line argument parser (DUB dependency)";
                break;
            case "dxml":
                licId = "BSL-1.0";
                desc = "D XML parser used for DOCX extraction (DUB dependency)";
                break;
            default:
                licName = "See upstream DUB package";
                desc = "DUB dependency";
                break;
        }
        deps ~= ComponentSpec(
            name,
            ver,
            format("pkg:dub/%s@%s", name, ver),
            licId,
            licName,
            desc,
            "dub",
            ""
        );
    }
    return deps;
}

private ComponentSpec[] loadVendoredComponents(string repoRoot) {
    auto noticesPath = buildPath(repoRoot, "THIRD_PARTY_NOTICES.md");
    auto noticesText = readText(noticesPath);

    auto lexborVer = extractRequiredVersion(
        noticesText, `Lexbor v([0-9]+\.[0-9]+\.[0-9]+)`, "lexbor");
    auto zstdVer = extractRequiredVersion(
        noticesText, `Zstandard v([0-9]+\.[0-9]+\.[0-9]+)`, "zstd");
    auto sqliteVer = extractRequiredVersion(
        noticesText, `SQLite ([0-9]+\.[0-9]+\.[0-9]+)`, "sqlite");

    ComponentSpec[] vendored = [
        ComponentSpec(
            "lexbor",
            lexborVer,
            format("pkg:github/lexbor/lexbor@v%s", lexborVer),
            "Apache-2.0",
            "",
            "Vendored Lexbor HTML parser (statically linked)",
            "vendored-static",
            "Alexander Borisov"
        ),
        ComponentSpec(
            "zstd",
            zstdVer,
            format("pkg:github/facebook/zstd@v%s", zstdVer),
            "BSD-3-Clause",
            "",
            "Vendored Zstandard decompression and level-19 compression subset (BSD-3-Clause selected, statically linked)",
            "vendored-static",
            "Meta Platforms, Inc."
        ),
        ComponentSpec(
            "sqlite",
            sqliteVer,
            format("pkg:generic/sqlite@%s", sqliteVer),
            "blessing",
            "",
            "Vendored SQLite amalgamation (public domain, statically linked with SQLITE_OMIT_LOAD_EXTENSION)",
            "vendored-static",
            "SQLite Consortium"
        ),
    ];

    auto thriftReadme = buildPath(repoRoot, "parquet-d", "third_party", "thrift", "README.md");
    if (exists(thriftReadme)) {
        auto thriftText = readText(thriftReadme);
        auto m = matchFirst(thriftText, regex(`tag ` ~ "`" ~ `v([0-9]+\.[0-9]+\.[0-9]+)` ~ "`"));
        if (!m.empty && m.length >= 2) {
            auto thriftVer = m[1].idup;
            vendored ~= ComponentSpec(
                "apache-thrift",
                thriftVer,
                format("pkg:github/apache/thrift@v%s", thriftVer),
                "Apache-2.0",
                "",
                "Vendored Apache Thrift D compact protocol and memory transport subset (native Parquet)",
                "vendored-source",
                "The Apache Software Foundation"
            );
        }
    }

    return vendored;
}

private string buildSbomJson(string repoRoot, string versionOverride) {
    auto versionStr = versionOverride.length > 0
        ? versionOverride
        : readText(buildPath(repoRoot, "VERSION")).strip;
    if (versionStr.length == 0) {
        throw new Exception("VERSION file is empty");
    }

    auto dubDeps = loadDubDependencies(buildPath(repoRoot, "dub.selections.json"));
    auto vendored = loadVendoredComponents(repoRoot);
    auto allComponents = dubDeps ~ vendored;

    auto now = Clock.currTime(UTC());
    auto timestamp = format("%04d-%02d-%02dT%02d:%02d:%02dZ",
        now.year, cast(int) now.month, now.day, now.hour, now.minute, now.second);

    auto rootRef = "scrubbed@" ~ versionStr;

    JSONValue rootComp = JSONValue.emptyObject;
    rootComp["type"] = "application";
    rootComp["bom-ref"] = rootRef;
    rootComp["name"] = "scrubbed";
    rootComp["version"] = versionStr;
    rootComp["purl"] = format("pkg:github/schancel/scrubbed@%s", versionStr);
    rootComp["description"] = "Text sanitization CLI in D: mojibake repair, HTML extraction, PII scanning/redaction, language ID, and dedup";
    rootComp["licenses"] = makeLicenseEntry("MIT", "");

    JSONValue toolComp = JSONValue.emptyObject;
    toolComp["type"] = "application";
    toolComp["name"] = "scrubbed-generate-sbom";
    toolComp["version"] = versionStr;
    JSONValue toolComponents = JSONValue.emptyArray;
    toolComponents.array ~= toolComp;
    JSONValue tools = JSONValue.emptyObject;
    tools["components"] = toolComponents;

    JSONValue metadata = JSONValue.emptyObject;
    metadata["timestamp"] = timestamp;
    metadata["tools"] = tools;
    metadata["component"] = rootComp;

    JSONValue componentsJson = JSONValue.emptyArray;
    JSONValue rootDependsOn = JSONValue.emptyArray;
    JSONValue dependenciesJson = JSONValue.emptyArray;

    foreach (spec; allComponents) {
        componentsJson.array ~= makeComponentJson(spec);
        auto depRef = spec.name ~ "@" ~ spec.versionStr;
        rootDependsOn.array ~= JSONValue(depRef);
    }

    JSONValue rootDepEntry = JSONValue.emptyObject;
    rootDepEntry["ref"] = rootRef;
    rootDepEntry["dependsOn"] = rootDependsOn;
    dependenciesJson.array ~= rootDepEntry;

    foreach (spec; allComponents) {
        JSONValue depEntry = JSONValue.emptyObject;
        depEntry["ref"] = spec.name ~ "@" ~ spec.versionStr;
        depEntry["dependsOn"] = JSONValue.emptyArray;
        dependenciesJson.array ~= depEntry;
    }

    JSONValue bom = JSONValue.emptyObject;
    bom["bomFormat"] = "CycloneDX";
    bom["specVersion"] = "1.5";
    bom["serialNumber"] = "urn:uuid:" ~ randomUUID().toString();
    bom["version"] = 1;
    bom["metadata"] = metadata;
    bom["components"] = componentsJson;
    bom["dependencies"] = dependenciesJson;

    return bom.toPrettyString(JSONOptions.doNotEscapeSlashes) ~ "\n";
}

private void printUsage() {
    writeln("Usage: ldc2 -run scripts/generate_sbom.d [options]");
    writeln("Options:");
    writeln("  --output, -o <path>   Write CycloneDX 1.5 JSON to <path> (default: stdout)");
    writeln("  --repo <dir>          Repository root directory (default: .)");
    writeln("  --version <ver>       Override version from VERSION file");
    writeln("  --help, -h            Show this help message");
}

int main(string[] args) {
    string outputPath;
    string repoRoot = ".";
    string versionOverride;

    for (size_t i = 1; i < args.length; ++i) {
        auto arg = args[i];
        if (arg == "--help" || arg == "-h") {
            printUsage();
            return 0;
        } else if (arg == "--output" || arg == "-o") {
            if (i + 1 >= args.length) {
                stderr.writeln("error: missing argument for ", arg);
                return 1;
            }
            outputPath = args[++i];
        } else if (arg == "--repo") {
            if (i + 1 >= args.length) {
                stderr.writeln("error: missing argument for --repo");
                return 1;
            }
            repoRoot = args[++i];
        } else if (arg == "--version") {
            if (i + 1 >= args.length) {
                stderr.writeln("error: missing argument for --version");
                return 1;
            }
            versionOverride = args[++i];
        } else {
            stderr.writeln("error: unknown argument: ", arg);
            return 1;
        }
    }

    try {
        auto sbom = buildSbomJson(repoRoot, versionOverride);
        if (outputPath.length > 0) {
            write(outputPath, sbom);
        } else {
            writeln(sbom.strip);
        }
        return 0;
    } catch (Exception e) {
        stderr.writeln("generate_sbom FAIL: ", e.msg);
        return 1;
    }
}
