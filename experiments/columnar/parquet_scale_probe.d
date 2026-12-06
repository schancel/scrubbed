// Synthetic flat-package benchmark; no production article data.
import parquet.writer, parquet.reader;
import std.array : replicate;
import std.conv : to;
import std.digest.sha : sha256Of;
import std.digest : toHexString;
import std.datetime.stopwatch : StopWatch, AutoStart;
import std.exception : enforce;
import std.file : getSize;
import std.stdio : File, writefln;

string content(long ordinal, size_t n, bool entropy) {
    auto prefix = ordinal.to!string ~ ":";
    if (!entropy) {
        auto phrase = "Synthetic editorial body with fixed repeated paragraphs. ";
        return (prefix ~ phrase.replicate((n / phrase.length) + 1))[0 .. n];
    }
    char[] result = prefix.dup;
    long block;
    while (result.length < n) {
        result ~= toHexString(sha256Of(prefix ~ (block++).to!string));
    }
    return result[0 .. n].idup;
}
string title(long i) { return i % 3 == 1 ? "" : "Synthetic عنوان 标题"; }

void main(string[] args) {
    enforce(args.length == 8, "usage: MODE PATH ROWS WIDTH ENTROPY GROUP_BYTES CODEC");
    auto mode = args[1];
    auto path = args[2];
    auto rows = args[3].to!long;
    auto width = args[4].to!size_t;
    auto entropy = args[5] == "entropy";
    auto groupBytes = args[6].to!long;
    enforce(rows > 0 && width >= 32);
    auto timer = StopWatch(AutoStart.yes);
    long groups;
    if (mode == "write") {
        ColumnSpec[] schema = [ColumnSpec("ordinal", ColumnType.int64, false),
            ColumnSpec("content", ColumnType.string_, false),
            ColumnSpec("title", ColumnType.string_),
            ColumnSpec("word_count", ColumnType.int32, false),
            ColumnSpec("score", ColumnType.double_),
            ColumnSpec("retained", ColumnType.boolean),
            ColumnSpec("fingerprint", ColumnType.string_, false)];
        auto options = WriterOptions(
            compression: args[7] == "zstd" ? Compression.zstd : Compression.uncompressed,
            rowGroupTargetBytes: groupBytes);
        version (PostStream) {
            auto destination = File(path, "wb");
            auto writer = new ParquetWriter(schema, destination, options);
        } else {
            auto writer = new ParquetWriter(schema, options);
        }
        foreach (i; 0L .. rows) {
            auto body = content(i, width, entropy);
            writer.addRow([ParquetValue(i), ParquetValue(body),
                i % 3 == 0 ? ParquetValue.null_ : ParquetValue(title(i)),
                ParquetValue(cast(int)(i % 1024)),
                i % 5 == 0 ? ParquetValue.null_ : ParquetValue((i % 32) / 8.0),
                i % 7 == 0 ? ParquetValue.null_ : ParquetValue(i % 2 == 0),
                ParquetValue(toHexString(sha256Of(body)).idup)]);
        }
        version (PostStream) {
            writer.finishStream();
            destination.close();
        } else {
            writer.writeFile(path);
        }
        timer.stop;
        auto reader = ParquetReader.open(path);
        groups = reader.numRowGroups;
        reader.close;
    } else {
        enforce(mode == "read", "unknown mode");
        auto reader = ParquetReader.open(path);
        enforce(reader.numRows == rows && reader.columns.length == 7);
        groups = reader.numRowGroups;
        long i;
        foreach (g; 0 .. reader.numRowGroups) {
            auto cols = reader.readRowGroup(g);
            foreach (r; 0 .. cols[0].length) {
                auto body = content(i, width, entropy);
                enforce(!cols[0].isNull(r) && cols[0].int64s[r] == i);
                enforce(!cols[1].isNull(r) && cols[1].text(r) == body);
                enforce(cols[2].isNull(r) == (i % 3 == 0));
                if (i % 3 != 0) enforce(cols[2].text(r) == title(i));
                enforce(!cols[3].isNull(r) && cols[3].int32s[r] == i % 1024);
                enforce(cols[4].isNull(r) == (i % 5 == 0));
                if (i % 5 != 0) enforce(cols[4].doubles[r] == (i % 32) / 8.0);
                enforce(cols[5].isNull(r) == (i % 7 == 0));
                if (i % 7 != 0) enforce(cols[5].booleans[r] == (i % 2 == 0));
                enforce(!cols[6].isNull(r) && cols[6].text(r) == toHexString(sha256Of(body)));
                ++i;
            }
        }
        enforce(i == rows);
        reader.close;
        timer.stop;
    }
    writefln(`{"rows":%s,"row_groups":%s,"bytes":%s,"elapsed_ns":%s}`, rows, groups,
        getSize(path), timer.peek.total!"nsecs");
}
