/// Benchmark-only Lexbor entry interposition; no production code or state.
module experiments.html_main_content.shared_parse_counter;

ulong nativeParseCalls;

extern(C) nothrow @nogc {
    private int scrubd_bench_lexbor_document_parse(void* document,
        const(ubyte)* utf8, size_t length);
    int lxb_html_document_parse(void* document, const(ubyte)* utf8, size_t length) {
        ++nativeParseCalls;
        return scrubd_bench_lexbor_document_parse(document, utf8, length);
    }
}
