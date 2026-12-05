/// Run the actual V3 stage on each private input; emits per-page JSON only
/// for the local evaluator. Never commit its raw output.
module experiments.html_main_content.structure_probe;
import composition.compiler : compileJob;
import composition.executor : runCompiledStage;
import content.pieces : Content, ContentPiece;
import domain.document : Document, OutputName, SourceLocator;
import effects.html_markdown_stage;
import effects.html_main_content_markdown_stage;
import job.json : parseJobJson;
import stages.contract : StageDocument, EventKind;
import std.file : read;
import std.json : JSONValue;
import std.stdio : writeln;
import std.conv : to;

void main(string[] args) {
    auto paths = args[1 .. $];
    string options = "{}";
    string stage = "html-main-content-markdown";
    if (paths.length && paths[0] == "--whole") {
        paths = paths[1 .. $];
        stage = "html-markdown";
    }
    if (paths.length && paths[0] == "--options") {
        options = paths[1];
        paths = paths[2 .. $];
    }
    auto spec = parseJobJson(`{"version":3,"stages":[{"id":"extract","implementation":"` ~
        stage ~ `","options":` ~ options ~ `,"filters":[]}]}`);
    auto plan = compileJob(spec);
    foreach (path; paths) {
        auto document = Document(SourceLocator("local-html:v1", "/tmp", "fixture.html"), OutputName("fixture.md"));
        auto input = StageDocument(document, new Content([ContentPiece.own(cast(const(ubyte)[])read(path))]));
        auto result = runCompiledStage([input], plan.stages[0]);
        if (result.events.length != 1 || result.events[0].kind != EventKind.emitted) {
            writeln(JSONValue(["status":"abstained","text":""]).toString);
            continue;
        }
        writeln(JSONValue(["status":"selected","text":cast(string)result.events[0].payload.content.copy()]).toString);
    }
}
