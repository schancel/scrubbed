/// Independently built experimental native CLI. No root CLI/registry change.
module experiments.columnar.columnar_tool;

import experiments.columnar.columnar_transport;
import parquet.writer : ParquetWriter;
import crypto.sha256 : Sha256;
import std.digest : toHexString, LetterCase;
import std.file : thisExePath, exists, isSymlink, isDir, isFile;
import std.stdio : File, writeln, stderr;
import std.path : dirName, baseName, buildPath;
import std.uuid : randomUUID;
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

int main(string[] args) {
    try {
        if (args.length == 2 && args[1] == "digest") {
            writeln(executableSha());
            return 0;
        }
        enforce(args.length >= 7, "columnar arguments");
        ExportContext context;
        context.profile = args[4];
        context.producerCommit = args[5];
        context.approvalId = args[6];
        // run INPUT OUTPUT PROFILE COMMIT APPROVAL [--source-authors] [--source-region]
        // verify INPUT EXPECTED_EXECUTABLE_SHA PROFILE COMMIT APPROVAL [flags]
        context.executableSha256 = args[1] == "run" ? executableSha() : args[3];
        foreach (flag; args[7 .. $]) {
            if (flag == "--source-authors") {
                enforce(!context.sourceAuthors, "duplicate flag");
                context.sourceAuthors = true;
            } else if (flag == "--source-region") {
                enforce(!context.sourceRegion, "duplicate flag");
                context.sourceRegion = true;
            } else enforce(false, "unknown flag");
        }
        context.check();
        if (args[1] == "run")
            report(runAtomic(args[2], args[3], context));
        else if (args[1] == "verify")
            report(verifyEvents(args[2], context));
        else enforce(false, "unknown command");
        return 0;
    } catch (Exception e) {
        // No source record, text, identifier, or producer exception is printed.
        stderr.writeln("columnar operation failed");
        return 1;
    }
}
