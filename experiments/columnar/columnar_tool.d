/// Independently linkable experiment wrapper around actual root effect API.
module experiments.columnar.columnar_tool;
import effects.columnar_transport;
import effects.columnar_file : executableSha, runAtomic, report;
import std.stdio : writeln, stderr;
import std.exception : enforce;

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
