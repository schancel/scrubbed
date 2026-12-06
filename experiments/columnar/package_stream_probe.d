/// Authored opaque-byte workload; compare retained full output versus true
/// streamed row-group sink using exactly identical row sequence and schema.
module experiments.columnar.package_stream_probe;
import parquet.writer;
import std.stdio : File, writeln;
import std.conv : to;
import std.exception : enforce;
import std.file : getSize;

int main(string[] args) {
    enforce(args.length == 4 && (args[1] == "stream" || args[1] == "memory"),
        "stream|memory rows output");
    const rows = args[2].to!size_t;
    enforce(rows > 0 && rows <= 16_384);
    auto schema = [ColumnSpec("ordinal",ColumnType.int64,false),
        ColumnSpec("opaque",ColumnType.binary,false)];
    auto options = WriterOptions(Compression.uncompressed);
    options.rowGroupTargetBytes = 1024 * 1024;
    bool stream = args[1] == "stream";
    File file;
    if (stream) file = File(args[3], "wb");
    auto writer = stream ? new ParquetWriter(schema, file, options) : new ParquetWriter(schema, options);
    ubyte[] bytes = new ubyte[32768];
    uint state = 0x9e3779b9;
    foreach (i; 0 .. rows) {
        foreach (ref b; bytes) {
            state ^= state << 13; state ^= state >> 17; state ^= state << 5;
            b = cast(ubyte) state;
        }
        writer.addRow([ParquetValue(cast(long)i), ParquetValue.binary(bytes)]);
    }
    if (stream) {
        writer.finishStream();
        file.close();
    } else writer.writeFile(args[3]);
    writeln("rows=", rows, " row_groups=", writer.rowGroupCount, " bytes=", getSize(args[3]));
    return 0;
}
