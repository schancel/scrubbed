// Experiment-only C symbol interposition through a private renamed Lexbor
// archive. Real source and ordinary timing binaries are unchanged. Count the
// D-to-native document parse entry calls, including failed native parse calls;
// early admission/decode quarantine does not reach the counter.
module experiments.html_semantic.parallel_parse_counter;

ulong nativeParseCalls;

extern(C) nothrow @nogc {
    private int scrubd_bench_lexbor_document_parse(void* document,
        const(ubyte)* utf8, size_t length);
    int lxb_html_document_parse(void* document, const(ubyte)* utf8, size_t length) {
        ++nativeParseCalls;
        return scrubd_bench_lexbor_document_parse(document, utf8, length);
    }
}
