// Experiment-only LDC druntime GC request instrumentation. Retain the same
// conservative collector; count public request methods by thread. Never link
// this collector into a production executable or use its timings as normal
// resource results. This is not a count of Lexbor/native malloc calls.
module experiments.html_semantic.followup_gc_counter;

import core.gc.gcinterface : GC, BlkInfo;
import core.gc.registry : registerGCFactory;
import core.internal.gc.impl.conservative.gc : ConservativeGC;
import core.lifetime : emplace;
import core.stdc.stdlib : malloc;

struct GcRequestCounts {
    ulong allocationRequests;
    ulong reallocRequests;
    ulong extendRequests;
    ulong extendSuccesses;

    GcRequestCounts delta(GcRequestCounts previous) nothrow @nogc {
        return GcRequestCounts(allocationRequests - previous.allocationRequests,
            reallocRequests - previous.reallocRequests,
            extendRequests - previous.extendRequests,
            extendSuccesses - previous.extendSuccesses);
    }
    void add(GcRequestCounts value) nothrow @nogc {
        allocationRequests += value.allocationRequests;
        reallocRequests += value.reallocRequests;
        extendRequests += value.extendRequests;
        extendSuccesses += value.extendSuccesses;
    }
}

// Druntime creates the collector before worker threads. The request counters
// are TLS so instrumentation adds neither global atomics nor coordination.
__gshared bool gcCounterActive;
GcRequestCounts gcRequests;

private class CountingGC : ConservativeGC {
    override void* malloc(size_t size, uint bits=0, const TypeInfo ti=null) nothrow {
        if (size) ++gcRequests.allocationRequests;
        return super.malloc(size,bits,ti);
    }
    override BlkInfo qalloc(size_t size, uint bits, const scope TypeInfo ti) nothrow {
        if (size) ++gcRequests.allocationRequests;
        return super.qalloc(size,bits,ti);
    }
    override void* calloc(size_t size, uint bits=0, const TypeInfo ti=null) nothrow {
        if (size) ++gcRequests.allocationRequests;
        return super.calloc(size,bits,ti);
    }
    override void* realloc(void* p, size_t size, uint bits=0, const TypeInfo ti=null) nothrow {
        if (size) ++gcRequests.reallocRequests;
        return super.realloc(p,size,bits,ti);
    }
    override size_t extend(void* p, size_t minsize, size_t maxsize, const TypeInfo ti) nothrow {
        ++gcRequests.extendRequests;
        auto result = super.extend(p,minsize,maxsize,ti);
        if (result) ++gcRequests.extendSuccesses;
        return result;
    }
}

private GC factory() {
    auto storage = cast(CountingGC) malloc(__traits(classInstanceSize,CountingGC));
    if (!storage) assert(0);
    gcCounterActive = true;
    return emplace(storage);
}

private pragma(crt_constructor) void register() {
    registerGCFactory("scrubd-bench", &factory);
}
