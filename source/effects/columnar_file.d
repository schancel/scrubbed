/// Exclusive local-file boundary and command shell for explicit columnar export.
module effects.columnar_file;

import effects.columnar_transport;
import parquet.writer : ParquetWriter;
import crypto.sha256 : Sha256;
import std.digest : toHexString, LetterCase;
import std.file : thisExePath, exists, isSymlink, isDir, isFile;
import std.stdio : File, writeln, stderr;
import std.path : dirName, baseName, buildPath;
import std.uuid : randomUUID;
import std.algorithm.searching : startsWith;
import std.exception : enforce;
import std.json : JSONValue;
import core.sys.posix.fcntl : open, O_CREAT, O_EXCL, O_WRONLY, O_NOFOLLOW;
import core.sys.posix.unistd : close, link, unlink, fsync;

string executableSha() {
    auto file = File(thisExePath(), "rb");
    auto digest = Sha256.create();
    ubyte[64 * 1024] chunk;
    while (true) {
        auto bytes = file.rawRead(chunk[]);
        if (bytes.length == 0) break;
        digest.put(bytes);
    }
    return toHexString!(LetterCase.lower)(digest.finish()).idup;
}

Verification runAtomic(string input, string output, ref const ExportContext context) {
    enforce(!exists(output), "columnar destination exists");
    auto directory = dirName(output);
    if (directory.length == 0) directory = ".";
    enforce(isDir(directory) && !isSymlink(directory), "columnar unsafe destination directory");
    auto temporary = buildPath(directory, "." ~ baseName(output) ~ ".columnar-" ~ randomUUID().toString ~ ".tmp");
    auto z = temporary ~ "\0";
    auto fd = open(z.ptr, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW, 384);
    enforce(fd >= 0, "columnar failed to create private temporary");
    scope(exit) unlink(z.ptr);
    auto file = File.init;
    try file.fdopen(fd, "wb");
    catch (Exception e) {
        close(fd);
        throw e;
    }
    scope(exit) if (file.isOpen) file.close();
    auto writer = new ParquetWriter(eventSchema(), file, boundedWriterOptions());
    executeInput(input, context, writer);
    writer.finishStream();
    file.flush();
    enforce(fsync(file.fileno()) == 0, "columnar output sync failed");
    file.close();
    // Validate the exact complete temporary file before any publication.
    auto result = verifyEvents(temporary, context);
    auto destination = output ~ "\0";
    enforce(link(z.ptr, destination.ptr) == 0, "columnar publication collision or failure");
    return result;
}

void report(Verification result) {
    writeln(JSONValue(["roots": JSONValue(result.roots), "rows": JSONValue(result.rows),
        "retained": JSONValue(result.retained), "withheld": JSONValue(result.withheld),
        "null_input": JSONValue(result.nullInput), "semantic_sha256": JSONValue(result.digest)]).toString);
}

/// This tightly scoped command surface deliberately bypasses generic run
/// flags. Unknown options (including journal/V4/JSONL flags) cannot route to
/// another pipeline or echo private caller arguments.
int runColumnarCommand(string verb, const string[] args) {
    try {
        enforce(verb == "columnar-export" || verb == "columnar-verify");
        const exporting = verb == "columnar-export";
        string input, output;
        ExportContext context;
        bool[string] seen;
        for (size_t i; i < args.length; ++i) {
            auto key = args[i];
            enforce(key !in seen, "duplicate columnar flag");
            seen[key] = true;
            if (key == "--source-authors") {
                context.sourceAuthors = true;
                continue;
            }
            if (key == "--source-region") {
                context.sourceRegion = true;
                continue;
            }
            enforce(i + 1 < args.length, "missing columnar value");
            auto value = args[++i];
            enforce(value.length && !value.startsWith("--"), "invalid columnar value");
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
            case "--approval-id": context.approvalId = value; break;
            default: enforce(false, "unknown columnar flag");
            }
        }
        enforce(input.length && (!exporting || output.length), "missing columnar path");
        if (exporting) context.executableSha256 = executableSha();
        context.check();
        report(exporting ? runAtomic(input, output, context) : verifyEvents(input, context));
        return 0;
    } catch (Exception) {
        stderr.writeln("scrubbed: columnar-operation-failed");
        return 1;
    }
}
