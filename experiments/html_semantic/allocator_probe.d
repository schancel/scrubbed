/// Experimental allocation micro/pipeline benchmark. No production registration.
module experiments.html_semantic.allocator_probe;

import core.memory : GC;
import core.stdc.stdlib : malloc, free;
import core.stdc.string : memcpy;
import core.thread : Thread;
import core.atomic : atomicLoad, atomicOp, atomicStore;
import effects.html_tree : HtmlTree, HtmlNodeKind, parseHtml, maxNodes;
import std.array : appender;
import std.conv : to;
import std.datetime.stopwatch : StopWatch;
import std.file : read;
import std.stdio : writeln;
import std.traits : hasIndirections;

enum Mode { append, exact, arena, growfresh, growreuse }
enum size_t retainedCap = 512 * 1024;
enum size_t arenaCap = 8 * 1024 * 1024;
enum size_t maxBlocks = 8192;
enum uint none = uint.max;

// Fixed-width POD representative of shared ownership, extents, text and
// link aggregates, structural flags, sibling and region features.
struct NodeFacts {
    uint parent, end, ownText, totalText, linkText, directChildren;
    uint depth, flags, paragraphs, headings, lists, tables;
}
struct BlockFacts {
    uint node, end, parent, text, links, flags, depth, ordinal;
}

static assert(NodeFacts.sizeof == 48 && BlockFacts.sizeof == 32);
enum bits = 48;
struct Output {
    ulong[bits] features;
    ulong fingerprint;
}
struct Allocation {
    ulong requestedEvents, requestedBytes, copiedBytes;
    ulong arenaMallocEvents, arenaMallocBytes, retainedBytes, arenaPeakBytes, retainedPeakBytes, arenaCopiedBytes;
}

// Exact byte accounting and a private, noncopyable per-worker region. Only
// pointer-free, naturally-aligned values can be allocated; no scratch
// pointer or slice is returned by the analysis function.
struct Arena {
    @disable this(this);
    private ubyte* base;
    private size_t capacity, cursor, generation = 1;
    ~this() { release(); }
    private void release() {
        free(base);
        base = null;
        capacity = cursor = 0;
    }
    bool begin(size_t bytes, ref Allocation a, bool forceFailure = false) {
        assert(cursor == 0);
        if (bytes > arenaCap || forceFailure) return false;
        if (capacity >= bytes) return true;
        release();
        if (!bytes) return true;
        auto candidate = cast(ubyte*)malloc(bytes);
        if (candidate is null) return false;
        base = candidate;
        capacity = bytes;
        ++a.arenaMallocEvents;
        a.arenaMallocBytes += bytes;
        if (capacity > a.arenaPeakBytes) a.arenaPeakBytes = capacity;
        return true;
    }
    T[] take(T)(size_t count) {
        static assert(!hasIndirections!T);
        static assert(T.alignof <= (void*).sizeof * 2);
        static assert((T.alignof & (T.alignof - 1)) == 0);
        if (cursor > size_t.max - (T.alignof - 1)) return null;
        const aligned = (cursor + T.alignof - 1) & ~(T.alignof - 1);
        if (aligned > capacity || count > (capacity - aligned) / T.sizeof)
            return null;
        cursor = aligned + count * T.sizeof;
        if (!count) return null;
        auto ptr = cast(T*)(base + aligned);
        assert((cast(size_t)ptr % T.alignof) == 0);
        return ptr[0 .. count];
    }
    // Offset handles survive any relocation. No pointer from view() may
    // survive growTake(); callers get a typed view only after checking bounds.
    struct Handle(T) {
        private size_t offset = size_t.max;
        private size_t count, generation;
        bool valid() const { return offset != size_t.max; }
    }
    Handle!T growTake(T)(size_t count, ref Allocation a, bool forceFailure = false) {
        static assert(!hasIndirections!T);
        static assert(T.alignof <= (void*).sizeof * 2);
        static assert((T.alignof & (T.alignof - 1)) == 0);
        if (cursor > size_t.max - (T.alignof - 1)) return Handle!T.init;
        const aligned = (cursor + T.alignof - 1) & ~(T.alignof - 1);
        if (aligned > arenaCap || count > (arenaCap - aligned) / T.sizeof)
            return Handle!T.init;
        const required = aligned + count * T.sizeof;
        if (required > capacity) {
            size_t next = capacity ? capacity : 4096;
            while (next < required) {
                if (next > arenaCap / 2) { next = arenaCap; break; }
                next *= 2;
            }
            if (forceFailure || next < required) return Handle!T.init;
            auto candidate = cast(ubyte*)malloc(next);
            if (candidate is null) return Handle!T.init;
            if (cursor) memcpy(candidate, base, cursor);
            a.arenaCopiedBytes += cursor;
            free(base);
            base = candidate;
            capacity = next;
            ++a.arenaMallocEvents;
            a.arenaMallocBytes += next;
            if (next > a.arenaPeakBytes) a.arenaPeakBytes = next;
        }
        cursor = required;
        return Handle!T(aligned, count, generation);
    }
    T[] view(T)(Handle!T h) {
        if (!h.valid || h.generation != generation || h.offset > cursor || h.offset % T.alignof ||
                h.count > (cursor - h.offset) / T.sizeof) return null;
        if (!h.count) return null;
        return (cast(T*)(base + h.offset))[0 .. h.count];
    }
    void finish(ref Allocation a, bool fresh = false) {
        cursor = 0;
        // Fail closed on generation exhaustion, not stale-handle aliasing.
        assert(generation < size_t.max);
        ++generation;
        if (fresh || capacity > retainedCap) release();
        a.retainedBytes = capacity;
        if (capacity > a.retainedPeakBytes) a.retainedPeakBytes = capacity;
    }
}

private size_t bytesFor(size_t n, size_t blocks) {
    if (n > maxNodes || blocks > n || blocks > maxBlocks) return size_t.max;
    // NodeFacts.sizeof is a multiple of BlockFacts.alignof, so no padding.
    static assert(NodeFacts.sizeof % BlockFacts.alignof == 0);
    return n * NodeFacts.sizeof + blocks * BlockFacts.sizeof;
}

private uint flag(string tag) {
    switch (tag) {
        case "p": return 1;
        case "h1": case "h2": case "h3": case "h4": case "h5": case "h6": return 2;
        case "a": return 4;
        case "ul": case "ol": case "li": return 8;
        case "table": case "tr": case "td": case "th": return 16;
        case "article": case "main": case "section": return 32;
        case "blockquote": case "figure": case "pre": case "code": return 64;
        case "nav": case "header": case "footer": case "aside": return 128;
        default: return 0;
    }
}
private bool isBlock(string tag) {
    return tag == "p" || tag == "blockquote" || tag == "li" ||
        tag == "pre" || tag == "td" || tag == "th" || tag == "h1" ||
        tag == "h2" || tag == "h3" || tag == "figcaption" || tag == "div";
}
private NodeFacts nodeFact(const ref HtmlTree tree, size_t i) {
    auto node = tree.nodes[i];
    NodeFacts f;
    f.parent = node.parentIndex == size_t.max ? none : cast(uint)node.parentIndex;
    f.end = cast(uint)(i + 1);
    f.ownText = node.kind == HtmlNodeKind.text ? cast(uint)node.text.length : 0;
    f.totalText = f.ownText;
    f.flags = flag(node.name);
    f.paragraphs = (f.flags & 1) != 0;
    f.headings = (f.flags & 2) != 0;
    f.lists = (f.flags & 8) != 0;
    f.tables = (f.flags & 16) != 0;
    return f;
}

private void appendFact(T, A)(ref A a, T value, ref Allocation counts) {
    auto old = a.capacity;
    auto length = a.data.length;
    a.put(value);
    if (a.capacity != old) {
        ++counts.requestedEvents;
        counts.requestedBytes += a.capacity * T.sizeof;
        counts.copiedBytes += length * T.sizeof;
    }
}

private Output reduce(scope NodeFacts[] nodes, scope BlockFacts[] blocks) {
    Output o;
    foreach (i; 0 .. nodes.length) {
        ref f = nodes[i];
        if (f.parent != none) {
            auto p = &nodes[f.parent];
            f.depth = p.depth + 1;
            ++p.directChildren;
        }
    }
    for (size_t i = nodes.length; i-- > 0;) {
        ref f = nodes[i];
        if (f.flags & 4) f.linkText = f.totalText;
        if (f.parent != none) {
            auto p = &nodes[f.parent];
            if (f.end > p.end) p.end = f.end;
            p.totalText += f.totalText;
            p.linkText += f.linkText;
            p.paragraphs += f.paragraphs;
            p.headings += f.headings;
            p.lists += f.lists;
            p.tables += f.tables;
        }
    }
    foreach (i, ref b; blocks) {
        auto f = nodes[b.node];
        b = BlockFacts(b.node, f.end, f.parent, f.totalText, f.linkText,
                      f.flags, f.depth, cast(uint)i);
        o.features[16 + (b.flags % 16)] += b.text;
        o.features[32 + (b.depth % 16)] += b.links;
    }
    // Consume every fact, not only the digest: exact equality checked
    // separately across all policies for each source page.
    o.fingerprint = 14695981039346656037UL;
    foreach (ref f; nodes) {
        uint[12] fields = [f.parent, f.end, f.ownText, f.totalText, f.linkText,
            f.directChildren, f.depth, f.flags, f.paragraphs, f.headings, f.lists, f.tables];
        foreach (i, v; fields) {
            o.features[i] += v;
            o.fingerprint = (o.fingerprint ^ v) * 1099511628211UL;
        }
    }
    foreach (ref b; blocks) {
        uint[8] fields = [b.node, b.end, b.parent, b.text, b.links, b.flags, b.depth, b.ordinal];
        foreach (v; fields) o.fingerprint = (o.fingerprint ^ v) * 1099511628211UL;
    }
    o.features[12] = nodes.length;
    o.features[13] = blocks.length;
    return o;
}

private bool analyze(const ref HtmlTree tree, Mode mode, ref Arena arena,
                     ref Allocation counts, out Output result, bool failArena = false) {
    const n = tree.nodes.length;
    if (n > maxNodes) return false;
    if (mode == Mode.append) {
        auto nodes = appender!(NodeFacts[])();
        auto blocks = appender!(BlockFacts[])();
        foreach (i, ref node; tree.nodes) {
            appendFact!(NodeFacts)(nodes, nodeFact(tree, i), counts);
            if (isBlock(node.name)) {
                if (blocks.data.length == maxBlocks) return false;
                appendFact!(BlockFacts)(blocks, BlockFacts(cast(uint)i), counts);
            }
        }
        result = reduce(nodes.data, blocks.data);
        return true;
    }
    if (mode == Mode.growfresh || mode == Mode.growreuse) {
        if (failArena) return false;
        scope(exit) arena.finish(counts, mode == Mode.growfresh);
        // Node cardinality is known; block count is not. Allocate the
        // node span, then append adjacent block records without a count
        // prepass. Store only offsets across any potential relocation.
        auto nodeHandle = arena.growTake!NodeFacts(n, counts);
        if (!nodeHandle.valid) return false;
        Arena.Handle!BlockFacts blockHandle;
        foreach (i, ref node; tree.nodes) {
            // View temporary, consumed before the next allocation.
            arena.view(nodeHandle)[i] = nodeFact(tree, i);
            if (isBlock(node.name)) {
                if (blockHandle.count == maxBlocks) return false;
                auto h = arena.growTake!BlockFacts(1, counts);
                if (!h.valid) return false;
                arena.view(h)[0] = BlockFacts(cast(uint)i);
                if (!blockHandle.valid) blockHandle = h;
                else {
                    assert(h.offset == blockHandle.offset + blockHandle.count * BlockFacts.sizeof);
                    ++blockHandle.count;
                }
            }
        }
        // No resizing from here on; resolve typed slices exactly once.
        result = reduce(arena.view(nodeHandle), arena.view(blockHandle));
        return true;
    }
    size_t b;
    foreach (ref node; tree.nodes) b += isBlock(node.name);
    if (b > maxBlocks) return false;
    NodeFacts[] nodes;
    BlockFacts[] blocks;
    if (mode == Mode.arena) {
        if (!arena.begin(bytesFor(n, b), counts, failArena)) return false;
        nodes = arena.take!NodeFacts(n);
        blocks = arena.take!BlockFacts(b);
        if (nodes.length != n || blocks.length != b) {
            arena.finish(counts);
            return false;
        }
    } else {
        counts.requestedEvents += (n != 0) + (b != 0);
        counts.requestedBytes += bytesFor(n, b);
        nodes = new NodeFacts[n];
        blocks = new BlockFacts[b];
    }
    scope(exit) if (mode == Mode.arena) arena.finish(counts);
    // Overwrite every field before any read, including reused slabs.
    size_t j;
    foreach (i, ref node; tree.nodes) {
        nodes[i] = nodeFact(tree, i);
        if (isBlock(node.name)) blocks[j++] = BlockFacts(cast(uint)i);
    }
    assert(j == b);
    result = reduce(nodes, blocks);
    return true;
}

unittest {
    Arena arena;
    Allocation a;
    assert(arena.begin(128, a));
    assert(arena.take!ubyte(1).length == 1);
    auto aligned = arena.take!ulong(2);
    assert(aligned.length == 2 && cast(size_t)aligned.ptr % ulong.alignof == 0);
    assert(arena.take!ulong(size_t.max).length == 0);
    assert(arena.take!ulong(100).length == 0);
    arena.finish(a);
    assert(a.retainedBytes == 128);
    assert(!arena.begin(arenaCap + 1, a));
    assert(!arena.begin(128, a, true));
    assert(arena.begin(retainedCap + 1, a));
    arena.finish(a);
    assert(a.retainedBytes == 0);
    assert(arena.begin(128, a));
    arena.finish(a);
    assert(bytesFor(maxNodes + 1, 0) == size_t.max);
    assert(bytesFor(4, 5) == size_t.max);
    assert(bytesFor(maxNodes, maxBlocks) <= arenaCap);
    assert(bytesFor(maxNodes, maxBlocks + 1) == size_t.max);
    auto h = arena.growTake!ulong(1, a);
    assert(h.valid);
    arena.view(h)[0] = 0xfedcba9876543210UL;
    assert(!arena.growTake!ubyte(size_t.max, a).valid);
    assert(!arena.growTake!ubyte(4096, a, true).valid);
    assert(arena.view(h)[0] == 0xfedcba9876543210UL);
    auto grown = arena.growTake!ubyte(4096, a);
    assert(grown.valid && arena.view(h)[0] == 0xfedcba9876543210UL);
    assert(arena.view(Arena.Handle!ulong(1, 1, h.generation)).length == 0);
    assert(arena.view(Arena.Handle!ulong(size_t.max, 1, h.generation)).length == 0);
    assert(arena.view(Arena.Handle!ulong(h.offset, size_t.max, h.generation)).length == 0);
    arena.finish(a, true);
    assert(a.retainedBytes == 0);
    auto again = arena.growTake!ulong(1, a);
    assert(again.valid && arena.view(h).length == 0);
    arena.finish(a, true);
}

unittest {
    Arena arena;
    Allocation counts;
    foreach (markup; ["<article><p>Русский مثال 新闻</p><p><a>Link</a></p></article>",
            "<div><p>malformed<p>Tail", "<main></main>", "<p>tiny</p>"]) {
        auto parsed = parseHtml(cast(const(ubyte)[])markup);
        assert(parsed.isParsed);
        Output append, exact, reusable, afterReuse;
        assert(analyze(parsed.tree, Mode.append, arena, counts, append));
        assert(analyze(parsed.tree, Mode.exact, arena, counts, exact));
        assert(analyze(parsed.tree, Mode.arena, arena, counts, reusable));
        assert(append == exact && exact == reusable);
        foreach (m; [Mode.growfresh, Mode.growreuse]) {
            Output grow;
            assert(analyze(parsed.tree, m, arena, counts, grow));
            assert(grow == exact);
        }
        auto other = parseHtml(cast(const(ubyte)[])"<p>replacement page</p>");
        assert(analyze(other.tree, Mode.arena, arena, counts, afterReuse));
        assert(reusable == append); // value result has no alias into reuse.
        assert(!analyze(parsed.tree, Mode.arena, arena, counts, afterReuse, true));
    }
    auto capRejected = parseHtml(new ubyte[1024], "UTF-8", "oversize", 512);
    assert(!capRejected.isParsed);
    auto malformed = parseHtml([cast(ubyte)0xff], "UTF-8", "invalid");
    assert(!malformed.isParsed);
    // Block saturation is separate from parser admission. All allocation
    // policies reject the same input; subsequent valid work remains usable.
    string excess;
    foreach (_; 0 .. maxBlocks + 1) excess ~= "<div></div>";
    auto capped = parseHtml(cast(const(ubyte)[])excess, "UTF-8", "blocks", 1024 * 1024);
    assert(capped.isParsed);
    foreach (mode; [Mode.append, Mode.exact, Mode.arena, Mode.growfresh, Mode.growreuse]) {
        Output outValue;
        assert(!analyze(capped.tree, mode, arena, counts, outValue));
        auto small = parseHtml(cast(const(ubyte)[])"<p>small</p>");
        assert(analyze(small.tree, mode, arena, counts, outValue));
    }
}

// Built-in deterministic synthetic fixture sizes and shapes. Real dev
// manifests can provide more realistic inputs through the offline driver.
private struct WorkInput {
    const(ubyte)[] bytes;
    Output expected;
    bool valid, analyzable;
}
private WorkInput makeInput(const(ubyte)[] bytes) {
    WorkInput input;
    input.bytes = bytes;
    auto parsed = parseHtml(bytes, "UTF-8", "", 1024 * 1024);
    input.valid = parsed.isParsed;
    if (input.valid) {
        Arena a;
        Allocation alloc;
        input.analyzable = analyze(parsed.tree, Mode.exact, a, alloc, input.expected);
    }
    return input;
}
private struct Sample { ulong analysisUs, totalUs; uint valid; }
private struct WorkerResult {
    Allocation allocations;
    ulong scratchGcBytes, totalGcBytes;
    ulong valid, invalid, digest;
    Sample[] samples;
}
shared uint ready, go;
private void runWorker(Mode mode, const WorkInput[] inputs, size_t docs, size_t worker,
                       ref WorkerResult result) {
    Arena arena;
    result.samples = new Sample[docs];
    atomicOp!"+="(ready, 1);
    while (!atomicLoad(go)) Thread.yield();
    const gcStart = GC.stats.allocatedInCurrentThread;
    foreach (i; 0 .. docs) {
        // Identical per-worker order across policies; unequal phases avoid
        // all workers hitting large documents simultaneously.
        auto input = inputs[(i + worker * 17) % inputs.length];
        StopWatch total, analysis;
        total.start();
        auto parsed = parseHtml(input.bytes, "UTF-8", "", 1024 * 1024);
        assert(parsed.isParsed == input.valid);
        if (!parsed.isParsed) {
            ++result.invalid;
            total.stop();
            result.samples[i] = Sample(0, total.peek.total!"usecs", 0);
            continue;
        }
        const before = GC.stats.allocatedInCurrentThread;
        analysis.start();
        Output outValue;
        bool ok = analyze(parsed.tree, mode, arena, result.allocations, outValue);
        assert(ok == input.analyzable);
        analysis.stop();
        result.scratchGcBytes += GC.stats.allocatedInCurrentThread - before;
        total.stop();
        if (!ok) {
            ++result.invalid;
            result.samples[i] = Sample(analysis.peek.total!"usecs", total.peek.total!"usecs", 0);
            continue;
        }
        assert(outValue == input.expected);
        result.digest += outValue.fingerprint;
        ++result.valid;
        result.samples[i] = Sample(analysis.peek.total!"usecs", total.peek.total!"usecs", 1);
    }
    result.totalGcBytes = GC.stats.allocatedInCurrentThread - gcStart;
}

// Isolated lookup test with pseudo-random indices, identical data and
// checked access. A table handle adds one dependent load over an offset.
private void lookupBench(size_t records, size_t rounds) {
    assert(records > 0 && records <= maxNodes && rounds > 0 && rounds <= 1000);
    Arena arena;
    Allocation a;
    auto h = arena.growTake!NodeFacts(records, a);
    assert(h.valid);
    auto table = new Arena.Handle!NodeFacts[records];
    auto facts = arena.view(h);
    foreach (i; 0 .. records) {
        facts[i].totalText = cast(uint)(i * 2654435761UL);
        table[i] = Arena.Handle!NodeFacts(h.offset + i * NodeFacts.sizeof, 1, h.generation);
    }
    void measure(string mode)() {
        StopWatch sw;
        sw.start();
        ulong sum;
        uint state = 0xc31b4a51;
        foreach (_; 0 .. rounds) foreach (i; 0 .. records) {
            state = state * 1664525 + 1013904223;
            auto index = state % records;
            static if (mode == "typed_index") sum += facts[index].totalText;
            else static if (mode == "offset") {
                auto item = Arena.Handle!NodeFacts(h.offset + index * NodeFacts.sizeof, 1, h.generation);
                sum += arena.view(item)[0].totalText;
            } else sum += arena.view(table[index])[0].totalText;
        }
        sw.stop();
        writeln("mode=", mode, " lookups=", records * rounds, " elapsed_us=", sw.peek.total!"usecs", " digest=", sum);
    }
    // Three balanced orders, same number and sequence of accesses.
    measure!"typed_index"(); measure!"offset"(); measure!"handle_table"();
    measure!"offset"(); measure!"handle_table"(); measure!"typed_index"();
    measure!"handle_table"(); measure!"typed_index"(); measure!"offset"();
    arena.finish(a, true);
}

private Thread workerThread(size_t id, Mode mode, const WorkInput[] inputs,
                            size_t docs, WorkerResult[] results) {
    return new Thread({ runWorker(mode, inputs, docs, id, results[id]); });
}

unittest {
    WorkInput[] inputs = [
        makeInput(cast(const(ubyte)[])"<article><p>News</p><p>例</p></article>"),
        makeInput(cast(const(ubyte)[])"<main><p>Second fixture</p></main>"),
    ];
    WorkerResult[] results = new WorkerResult[4];
    Thread[] workers;
    atomicStore(ready, 0u);
    atomicStore(go, 0u);
    foreach (i; 0 .. results.length) {
        workers ~= workerThread(i, Mode.growreuse, inputs, 10, results);
        workers[$-1].start();
    }
    while (atomicLoad(ready) < workers.length) Thread.yield();
    atomicStore(go, 1u);
    foreach (thread; workers) thread.join();
    foreach (ref r; results) {
        assert(r.valid == 10 && r.invalid == 0 && r.samples.length == 10);
        assert(r.allocations.arenaMallocEvents == 1);
        assert(r.digest == results[0].digest);
    }
    atomicStore(ready, 0u);
    atomicStore(go, 0u);
}

void main(string[] args) {
    if (args.length == 4 && args[1] == "lookup") {
        lookupBench(to!size_t(args[2]), to!size_t(args[3]));
        return;
    }
    import std.algorithm : sort;
    if (args.length < 5) {
        writeln("usage: allocator-probe append|exact|arena|growfresh|growreuse workers documents-per-worker HTML...");
        return;
    }
    auto mode = to!Mode(args[1]);
    auto workers = to!size_t(args[2]), docs = to!size_t(args[3]);
    assert(workers > 0 && workers <= 16 && docs > 0 && docs <= 100000);
    WorkInput[] inputs;
    foreach (path; args[4 .. $]) inputs ~= makeInput(cast(const(ubyte)[])read(path));
    assert(inputs.length > 0);
    WorkerResult[] results = new WorkerResult[workers];
    Thread[] threads;
    foreach (i; 0 .. workers) {
        threads ~= workerThread(i, mode, inputs, docs, results);
        threads[$-1].start();
    }
    while (atomicLoad(ready) < workers) Thread.yield();
    auto gcBefore = GC.profileStats;
    StopWatch wall;
    wall.start();
    atomicStore(go, 1u);
    foreach (thread; threads) thread.join();
    wall.stop();
    auto gcAfter = GC.profileStats;
    ulong[] analysisUs, totalUs;
    ulong valid, invalid, digest, scratchGcBytes, totalGcBytes, events, requested, copied,
        arenaEvents, arenaBytes, retained, arenaPeak, retainedPeak, arenaCopied;
    foreach (ref r; results) {
        assert(r.valid + r.invalid == docs && r.samples.length == docs);
        valid += r.valid; invalid += r.invalid; digest += r.digest;
        scratchGcBytes += r.scratchGcBytes; totalGcBytes += r.totalGcBytes;
        events += r.allocations.requestedEvents; requested += r.allocations.requestedBytes;
        copied += r.allocations.copiedBytes; arenaEvents += r.allocations.arenaMallocEvents;
        arenaBytes += r.allocations.arenaMallocBytes; retained += r.allocations.retainedBytes;
        arenaPeak += r.allocations.arenaPeakBytes;
        retainedPeak += r.allocations.retainedPeakBytes;
        arenaCopied += r.allocations.arenaCopiedBytes;
        foreach (s; r.samples) {
            if (s.valid) analysisUs ~= s.analysisUs;
            totalUs ~= s.totalUs;
        }
    }
    sort(analysisUs); sort(totalUs);
    assert(analysisUs.length);
    assert(valid + invalid == workers * docs && totalUs.length == workers * docs);
    ulong p(scope const ulong[] v, size_t percentile) {
        return v[(v.length * percentile - 1) / 100];
    }
    writeln("mode=", mode, " workers=", workers, " docs=", docs * workers,
        " valid=", valid, " invalid=", invalid, " digest=", digest,
        " wall_us=", wall.peek.total!"usecs",
        " analysis_p50_us=", p(analysisUs, 50), " analysis_p95_us=", p(analysisUs, 95),
        " pipeline_p50_us=", p(totalUs, 50), " pipeline_p95_us=", p(totalUs, 95),
        " gc_cycles=", gcAfter.numCollections - gcBefore.numCollections,
        " gc_pause_us=", (gcAfter.totalPauseTime - gcBefore.totalPauseTime).total!"usecs",
        " gc_total_us=", (gcAfter.totalCollectionTime - gcBefore.totalCollectionTime).total!"usecs",
        " gc_max_pause_process_us=", gcAfter.maxPauseTime.total!"usecs",
        " scratch_gc_bytes=", scratchGcBytes, " total_gc_bytes=", totalGcBytes,
        " requested_events=", events, " requested_bytes=", requested,
        " estimated_appender_copy_bytes=", copied, " arena_malloc_events=", arenaEvents,
        " arena_malloc_bytes=", arenaBytes, " retained_last_doc_bytes=", retained,
        " sum_worker_arena_peak_bytes=", arenaPeak, " sum_worker_retained_peak_bytes=", retainedPeak,
        " arena_copy_bytes=", arenaCopied);
}
