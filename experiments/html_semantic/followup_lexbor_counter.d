// Experiment-only counters through the pinned Lexbor allocator callback ABI.
// Delegate to the same libc methods; do not substitute an allocator. Count
// requests, not live memory or net realloc growth. Start before worker threads;
// pointers installed globally and then read-only for the process duration.
module experiments.html_semantic.followup_lexbor_counter;

import core.stdc.stdlib : malloc, calloc, realloc, free;
import std.exception : enforce;

struct LexborRequestCounts {
    ulong allocRequests;
    ulong reallocRequests;
    ulong freeRequests;
    ulong requestedBytes;

    LexborRequestCounts delta(LexborRequestCounts prior) nothrow @nogc {
        return LexborRequestCounts(allocRequests - prior.allocRequests,
            reallocRequests - prior.reallocRequests,
            freeRequests - prior.freeRequests, requestedBytes - prior.requestedBytes);
    }
    void add(LexborRequestCounts value) nothrow @nogc {
        allocRequests += value.allocRequests;
        reallocRequests += value.reallocRequests;
        freeRequests += value.freeRequests;
        requestedBytes += value.requestedBytes;
    }
}

LexborRequestCounts lexborRequests;

extern(C) nothrow @nogc {
    private void* countedMalloc(size_t size) {
        ++lexborRequests.allocRequests;
        lexborRequests.requestedBytes += size;
        return malloc(size);
    }
    private void* countedCalloc(size_t count, size_t size) {
        ++lexborRequests.allocRequests;
        // Match libc's overflow behavior; report only definite byte requests.
        if (!count || size <= size_t.max / count)
            lexborRequests.requestedBytes += count * size;
        return calloc(count,size);
    }
    private void* countedRealloc(void* storage, size_t size) {
        ++lexborRequests.reallocRequests;
        lexborRequests.requestedBytes += size;
        return realloc(storage,size);
    }
    private void countedFree(void* storage) {
        ++lexborRequests.freeRequests;
        free(storage);
    }
    private uint lexbor_memory_setup(typeof(&countedMalloc),
        typeof(&countedRealloc), typeof(&countedCalloc), typeof(&countedFree));
}

void installLexborCounter() {
    enforce(lexbor_memory_setup(&countedMalloc, &countedRealloc,
        &countedCalloc, &countedFree) == 0, "lexbor allocator counter installation failed");
}
