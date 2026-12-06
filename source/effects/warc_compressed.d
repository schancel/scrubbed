/// Bounded per-record gzip/zstd WARC/1.1 decoder; see docs/warc-reader.md.
module effects.warc_compressed;

import warc_reader : WarcError, WarcReader, WarcRecord, WarcVisit,
    warcBlockLimit, warcMaxConfiguredLimit, warcRecordLimit;
import effects.zstd_ffi;
import etc.c.zlib : z_stream,
    Z_OK, Z_STREAM_END, Z_DATA_ERROR, Z_NO_FLUSH;
import core.sys.posix.dlfcn : dlopen, dlsym, dlclose, dladdr, Dl_info,
    RTLD_NOW;
version (OSX) import core.sys.posix.dlfcn : RTLD_FIRST;
import std.string : fromStringz;

// Portability (issue #353): see effects.zlib_ffi's header comment for the
// real evidence behind macOS's single pinned path vs. Linux's bare-soname
// dlopen -- this module's system-libz access mirrors that module exactly,
// since effects.zlib_ffi was itself originally modeled on this one.
version (OSX) {
    private enum int systemZlibOpenFlags = RTLD_NOW | RTLD_FIRST;
    private enum string[] systemZlibCandidates = ["/usr/lib/libz.1.dylib"];
} else version (linux) {
    private enum int systemZlibOpenFlags = RTLD_NOW;
    private enum string[] systemZlibCandidates = ["libz.so.1", "libz.so"];
} else static assert(0,
    "system libz ABI is only verified for macOS arm64 and Linux x86_64/aarch64");

private alias InflateInit2 = extern(C) int function(z_stream*, int, const(char)*, int);
private alias Inflate = extern(C) int function(z_stream*, int);
private alias InflateReset = extern(C) int function(z_stream*);
private alias InflateEnd = extern(C) int function(z_stream*);
private alias ZlibVersion = extern(C) const(char)* function();

enum Compression { gzip, zstd }
enum CompressedReason {
    empty, truncated, checksum, overCap, ratio, unsupported, invalidWarc,
    cancelled, stopped, reentrant
}

final class CompressedWarcError : Exception {
    CompressedReason reason;
    this(CompressedReason reason, string detail) {
        super(detail);
        this.reason = reason;
    }
}

enum size_t compressedMemberLimit = 1_048_576;
enum size_t compressedMaxMemberLimit = warcMaxConfiguredLimit;
enum size_t compressedOutputChunk = 16_384;
enum size_t zstdWindowLimit = 131_072;
enum size_t expansionRatioLimit = 64;

/// One independently compressed member/frame must contain exactly one record.
/// A record is staged until the native checksum/footer and WARC boundary pass.
final class WarcCompressedReader {
    private Compression format;
    private string key;
    private WarcVisit visit;
    private WarcReader parser;
    private WarcRecord staged;
    private bool hasStaged;
    private bool active;
    private bool stopped;
    private bool inCallback;
    private size_t completed;
    private size_t compressed;
    private size_t expanded;
    private size_t blockLimit;
    private size_t recordLimit;
    private size_t memberLimit;
    private int zstdWindowLog;
    private size_t effectiveZstdWindowLimit;
    private z_stream gzip;
    private void* zlibHandle;
    private InflateInit2 zInflateInit;
    private Inflate zInflate;
    private InflateReset zInflateReset;
    private InflateEnd zInflateEnd;
    private ZlibVersion zVersion;
    private ZstdDStream* zstd;
    private ubyte[] zstdHeader;
    private bool zstdHeaderReady;

    this(Compression format, string sourceKey, WarcVisit onRecord,
        size_t maxRecordBytes = warcRecordLimit,
        size_t maxMemberBytes = compressedMemberLimit) {
        if (format != Compression.gzip && format != Compression.zstd)
            fail(CompressedReason.unsupported, "unsupported compression format");
        if (maxRecordBytes == 0 || maxRecordBytes > warcMaxConfiguredLimit ||
            maxMemberBytes == 0 || maxMemberBytes > compressedMaxMemberLimit)
            fail(CompressedReason.overCap, "invalid compressed reader limit");
        auto innerBlockLimit = maxRecordBytes == warcRecordLimit
            ? warcBlockLimit : maxRecordBytes;
        // Reuse the uncompressed reader's source-key validation, without
        // starting a member or allocating native state for an empty stream.
        auto validation = new WarcReader(sourceKey, onRecord, false,
            innerBlockLimit, maxRecordBytes);
        this.format = format;
        key = sourceKey.idup;
        visit = onRecord;
        this.blockLimit = innerBlockLimit;
        this.recordLimit = maxRecordBytes;
        this.memberLimit = maxMemberBytes;
        int wlog = 17;
        while ((cast(size_t) 1 << wlog) < maxRecordBytes && wlog < 23)
            ++wlog;
        this.zstdWindowLog = wlog;
        this.effectiveZstdWindowLimit = cast(size_t) 1 << wlog;
        if (format == Compression.gzip) loadSystemZlib();
    }

    size_t completedRecords() const { return completed; }

    /// Diagnostic identity of the actual system decoder, not the SDK header.
    string systemZlibVersion() const {
        if (format != Compression.gzip || zlibHandle is null)
            fail(CompressedReason.stopped, "system zlib is not open");
        return fromStringz(zVersion()).idup;
    }

    string systemZlibImage() const {
        if (format != Compression.gzip || zlibHandle is null)
            fail(CompressedReason.stopped, "system zlib is not open");
        Dl_info info;
        if (dladdr(cast(const(void)*) zInflate, &info) == 0 || info.dli_fname is null)
            fail(CompressedReason.unsupported, "cannot identify system zlib image");
        return fromStringz(info.dli_fname).idup;
    }

    void feed(const(ubyte)[] bytes) {
        if (inCallback) fail(CompressedReason.reentrant, "reentrant compressed reader call");
        if (stopped) fail(CompressedReason.stopped, "compressed reader stopped");
        try {
            size_t at;
            while (at < bytes.length) {
                if (!active) beginMember();
                if (format == Compression.gzip)
                    at += decodeGzip(bytes[at .. $]);
                else if (!zstdHeaderReady)
                    at += collectZstdHeader(bytes[at .. $]);
                else
                    at += decodeZstd(bytes[at .. $], false);
            }
        } catch (Exception error) {
            poison();
            throw error;
        }
    }

    void finish() {
        if (inCallback) fail(CompressedReason.reentrant, "reentrant compressed reader call");
        if (stopped) fail(CompressedReason.stopped, "compressed reader stopped");
        if (active || completed == 0) {
            auto wasEmpty = completed == 0 && !active;
            poison();
            fail(wasEmpty ? CompressedReason.empty : CompressedReason.truncated,
                wasEmpty ? "empty compressed archive" : "truncated compressed member");
        }
        stopped = true;
        releaseNative();
        closeZlib();
    }

    /// Idempotent explicit release for callers that abandon a stream.
    void close() {
        if (inCallback) fail(CompressedReason.reentrant, "reentrant compressed reader call");
        poison();
    }
    ~this() { releaseNative(); closeZlib(); }

    private void loadSystemZlib() {
        foreach (candidate; systemZlibCandidates) {
            zlibHandle = dlopen(candidate.ptr, systemZlibOpenFlags);
            if (zlibHandle !is null) break;
        }
        if (zlibHandle is null)
            fail(CompressedReason.unsupported, "system libz unavailable");
        zInflateInit = cast(InflateInit2) dlsym(zlibHandle, "inflateInit2_");
        zInflate = cast(Inflate) dlsym(zlibHandle, "inflate");
        zInflateReset = cast(InflateReset) dlsym(zlibHandle, "inflateReset");
        zInflateEnd = cast(InflateEnd) dlsym(zlibHandle, "inflateEnd");
        zVersion = cast(ZlibVersion) dlsym(zlibHandle, "zlibVersion");
        if (zInflateInit is null || zInflate is null || zInflateReset is null ||
            zInflateEnd is null || zVersion is null) {
            closeZlib();
            fail(CompressedReason.unsupported, "system libz ABI unavailable");
        }
    }

    private void closeZlib() {
        if (zlibHandle !is null) {
            dlclose(zlibHandle);
            zlibHandle = null;
        }
    }

    private void beginMember() {
        parser = new WarcReader(key, (WarcRecord record) {
            if (hasStaged) fail(CompressedReason.invalidWarc, "multiple records in compressed member");
            staged = record;
            hasStaged = true;
            return true;
        }, true, blockLimit, recordLimit);
        compressed = expanded = 0;
        active = true;
        if (format == Compression.gzip) {
            if (gzip.state is null) {
                gzip = z_stream.init;
                if (zInflateInit(&gzip, 31, zVersion(), cast(int) z_stream.sizeof) != Z_OK)
                    fail(CompressedReason.unsupported, "system zlib initialization failed");
            } else {
                gzip.next_in = null;
                gzip.avail_in = 0;
                gzip.next_out = null;
                gzip.avail_out = 0;
                if (zInflateReset(&gzip) != Z_OK)
                    fail(CompressedReason.unsupported, "system zlib reset failed");
            }
        } else {
            zstdHeader = [];
            zstdHeaderReady = false;
        }
    }

    private size_t decodeGzip(const(ubyte)[] bytes) {
        auto room = memberLimit - compressed;
        if (room == 0) fail(CompressedReason.overCap, "gzip member byte cap");
        auto offered = bytes.length < room ? bytes.length : room;
        gzip.next_in = bytes.ptr;
        gzip.avail_in = cast(uint) offered;
        size_t consumed;
        do {
            ubyte[compressedOutputChunk] output;
            gzip.next_out = output.ptr;
            gzip.avail_out = cast(uint) output.length;
            auto before = gzip.avail_in;
            auto result = zInflate(&gzip, Z_NO_FLUSH);
            auto used = before - gzip.avail_in;
            consumed += used;
            compressed += used;
            auto produced = output.length - gzip.avail_out;
            appendPlain(output[0 .. produced]);
            if (result == Z_STREAM_END) {
                completeMember();
                return consumed;
            }
            if (result != Z_OK) {
                auto message = gzip.msg is null ? "" : fromStringz(gzip.msg);
                if (result == Z_DATA_ERROR &&
                    (message == "incorrect data check" || message == "incorrect length check"))
                    fail(CompressedReason.checksum, "gzip footer checksum or size mismatch");
                fail(CompressedReason.unsupported, "invalid or unsupported gzip member");
            }
            if (used == 0 && produced == 0) {
                if (gzip.avail_in == 0) break;
                fail(CompressedReason.unsupported, "gzip decoder made no progress");
            }
        } while (gzip.avail_in != 0 || gzip.avail_out == 0);
        if (compressed == memberLimit)
            fail(CompressedReason.overCap, "gzip member byte cap");
        return consumed;
    }

    private size_t collectZstdHeader(const(ubyte)[] bytes) {
        size_t used;
        while (used < bytes.length) {
            if (compressed == memberLimit)
                fail(CompressedReason.overCap, "zstd frame byte cap");
            zstdHeader ~= bytes[used++];
            ++compressed;
            ZstdFrameHeader header;
            auto result = ZSTD_getFrameHeader(&header, zstdHeader.ptr, zstdHeader.length);
            if (ZSTD_isError(result)) fail(CompressedReason.unsupported, "invalid zstd frame header");
            if (result > 18) fail(CompressedReason.unsupported, "oversized zstd frame header");
            if (result != 0) continue;
            if (header.frameType != zstdFrame || header.dictID != 0 ||
                header.checksumFlag != 1 || header.frameContentSize == ulong.max ||
                header.frameContentSize == ulong.max - 1)
                fail(CompressedReason.unsupported, "unsupported zstd frame metadata");
            if (header.frameContentSize > recordLimit ||
                header.windowSize > effectiveZstdWindowLimit)
                fail(CompressedReason.overCap, "zstd declared size or window cap");
            zstdHeaderReady = true;
            zstd = ZSTD_createDStream();
            if (zstd is null) fail(CompressedReason.unsupported, "zstd context allocation failed");
            if (ZSTD_isError(ZSTD_DCtx_setParameter(zstd, zstdWindowLogMax, zstdWindowLog)) ||
                ZSTD_isError(ZSTD_initDStream(zstd)))
                fail(CompressedReason.unsupported, "zstd window setup failed");
            // Header was already counted against the compressed cap.
            auto headerLength = zstdHeader.length;
            if (decodeZstd(zstdHeader, true) != headerLength)
                fail(CompressedReason.unsupported, "incomplete zstd header decode");
            return used;
        }
        return used;
    }

    private size_t decodeZstd(const(ubyte)[] bytes, bool countedHeader) {
        auto room = memberLimit - compressed;
        if (!countedHeader && room == 0) fail(CompressedReason.overCap, "zstd frame byte cap");
        auto offered = countedHeader ? bytes.length : (bytes.length < room ? bytes.length : room);
        ZstdInBuffer input = ZstdInBuffer(bytes.ptr, offered, 0);
        size_t previous;
        do {
            ubyte[compressedOutputChunk] output;
            ZstdOutBuffer outBuffer = ZstdOutBuffer(output.ptr, output.length, 0);
            previous = input.pos;
            auto result = ZSTD_decompressStream(zstd, &outBuffer, &input);
            if (ZSTD_isError(result)) {
                auto name = fromStringz(ZSTD_getErrorName(result));
                if (name == "Restored data doesn't match checksum")
                    fail(CompressedReason.checksum, "zstd checksum mismatch");
                fail(CompressedReason.unsupported, "invalid zstd frame");
            }
            if (!countedHeader) compressed += input.pos - previous;
            appendPlain(output[0 .. outBuffer.pos]);
            if (result == 0) {
                completeMember();
                return input.pos;
            }
            if (input.pos == previous && outBuffer.pos == 0) {
                if (input.pos == input.size) break;
                fail(CompressedReason.unsupported, "zstd decoder made no progress");
            }
            if (input.pos == input.size && outBuffer.pos < outBuffer.size) break;
        } while (true);
        if (!countedHeader && compressed == memberLimit)
            fail(CompressedReason.overCap, "zstd frame byte cap");
        return input.pos;
    }

    private void appendPlain(const(ubyte)[] bytes) {
        if (bytes.length == 0) return;
        if (bytes.length > recordLimit - expanded)
            fail(CompressedReason.overCap, "expanded record byte cap");
        expanded += bytes.length;
        if (expanded > compressed * expansionRatioLimit)
            fail(CompressedReason.ratio, "compressed expansion ratio cap");
        // Single-record WarcReader rejects the very first byte after the
        // staged record's terminator, so feeding the whole decompressed chunk
        // preserves strict one-record-per-member framing without per-byte calls.
        if (hasStaged)
            fail(CompressedReason.invalidWarc, "bytes after WARC record in member");
        try parser.feed(bytes);
        catch (WarcError error) fail(CompressedReason.invalidWarc, error.msg);
    }

    private void completeMember() {
        try parser.finish();
        catch (WarcError error) fail(CompressedReason.invalidWarc, error.msg);
        if (!hasStaged) fail(CompressedReason.invalidWarc, "no WARC record in member");
        if (completed == size_t.max) fail(CompressedReason.overCap, "record ordinal overflow");
        auto record = staged;
        record.ordinal = completed + 1;
        // Keep the gzip z_stream allocated across members so beginMember can
        // reuse it via inflateReset; releaseNative() ends it on finish/close.
        if (zstd !is null) {
            ZSTD_freeDStream(zstd);
            zstd = null;
        }
        zstdHeader = null;
        zstdHeaderReady = false;
        active = false;
        parser = null;
        staged = WarcRecord.init;
        hasStaged = false;
        inCallback = true;
        scope(exit) inCallback = false;
        if (!visit(record)) fail(CompressedReason.cancelled, "record callback cancelled");
        ++completed;
    }

    private void releaseNative() {
        if (zstd !is null) {
            ZSTD_freeDStream(zstd);
            zstd = null;
        }
        if (format == Compression.gzip && gzip.state !is null) {
            zInflateEnd(&gzip);
            gzip = z_stream.init;
        }
        zstdHeader = null;
        zstdHeaderReady = false;
    }

    private void poison() {
        releaseNative();
        parser = null;
        staged = WarcRecord.init;
        hasStaged = active = false;
        stopped = true;
        releaseNative();
        closeZlib();
    }

    private static void fail(CompressedReason reason, string detail) {
        throw new CompressedWarcError(reason, detail);
    }
}

unittest {
    import std.array : appender;
    import std.conv : to;
    import std.zlib : Compress, HeaderFormat;

    // Build a realistic >128 KiB HTML response payload whose entropy stays
    // well below the 64x compression ratio cap (proves both block and record caps elevated).
    auto bodyBuf = appender!string;
    bodyBuf.put("HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=UTF-8\r\n\r\n<html><body>");
    uint state = 0x1234_5678;
    while (bodyBuf.data.length < 150 * 1024) {
        state = state * 1664525u + 1013904223u;
        bodyBuf.put("<p>");
        foreach (_; 0 .. 16) {
            state = state * 1664525u + 1013904223u;
            bodyBuf.put(cast(char) ('a' + ((state >> 24) % 26)));
        }
        bodyBuf.put("</p>\n");
    }
    bodyBuf.put("</body></html>");
    auto htmlBlock = cast(const(ubyte)[]) bodyBuf.data;
    assert(htmlBlock.length > warcRecordLimit);

    auto warcHeader = "WARC/1.1\r\nWARC-Type: response\r\n" ~
        "WARC-Record-ID: <urn:uuid:large-gz>\r\n" ~
        "WARC-Target-URI: https://example.org/large\r\n" ~
        "WARC-Date: 2026-12-06T00:00:00Z\r\n" ~
        "Content-Type: application/http; msgtype=response\r\n" ~
        "Content-Length: " ~ htmlBlock.length.to!string ~ "\r\n\r\n";
    auto rawWarc = (cast(const(ubyte)[]) warcHeader) ~ htmlBlock ~ (cast(const(ubyte)[]) "\r\n\r\n");

    auto compressor = new Compress(HeaderFormat.gzip);
    auto gzBytes = cast(const(ubyte)[]) (compressor.compress(rawWarc) ~ compressor.flush());

    // Default limit rejects >64 KiB block / >128 KiB record.
    bool defaultRejected;
    try {
        auto defaultReader = new WarcCompressedReader(Compression.gzip, "archive/large.warc.gz",
            (WarcRecord r) => true);
        scope(exit) defaultReader.close();
        defaultReader.feed(gzBytes);
        defaultReader.finish();
    } catch (CompressedWarcError) {
        defaultRejected = true;
    }
    assert(defaultRejected, "default WarcCompressedReader must reject >64 KiB record");

    // Elevated limit parses >100 KiB gzipped HTML record cleanly.
    WarcRecord[] captured;
    auto elevated = new WarcCompressedReader(Compression.gzip, "archive/large.warc.gz",
        (WarcRecord r) {
            captured ~= r;
            return true;
        }, 512 * 1024, 1024 * 1024);
    scope(exit) elevated.close();
    elevated.feed(gzBytes);
    elevated.finish();
    assert(captured.length == 1);
    assert(captured[0].block == htmlBlock);
}
