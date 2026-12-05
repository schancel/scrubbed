/// In-process parser + selector timing; no content or paths in output.
module experiments.html_main_content.timed_probe;
import effects.html_tree : parseHtml;
import effects.html_main_content : extractMainContent;
import std.datetime.stopwatch : StopWatch;
import std.file : read;
import std.json : JSONValue;
import std.stdio : writeln;
import std.conv : to;
void main(string[] args) {
    foreach(path; args[1..$]) {
        auto bytes=cast(const(ubyte)[])read(path);
        StopWatch timer;
        timer.start();
        auto parsed=parseHtml(bytes,"UTF-8",path,1048576);
        string status="parse_failed";
        size_t outputBytes;
        if(parsed.isParsed) {
            auto result=extractMainContent(parsed.tree,false);
            status=to!string(result.status);
            outputBytes=result.text.length;
        }
        timer.stop();
        JSONValue row=["status":JSONValue(status),
                       "elapsed_us":JSONValue(timer.peek().total!"usecs"),
                       "output_bytes":JSONValue(outputBytes)];
        writeln(row.toString);
    }
}
