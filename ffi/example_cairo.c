/* C host example & integration test for optional libgoose_graphviz_cairo.so (Pango + Cairo PNG/PDF) */
#include <assert.h>
#include <stdio.h>
#include "goose_graphviz.h"

int main(int argc, char **argv) {
    goose_init(argc, argv);

    const char *dot =
        "digraph G {\n"
        "  rankdir=LR;\n"
        "  node [shape=box, style=\"rounded,filled\", fillcolor=\"#e0f2fe\", color=\"#0369a1\"];\n"
        "  c_app [label=\"C Host\"];\n"
        "  gv [label=\"goose-graphviz\\n(Pango + Cairo)\", shape=cylinder];\n"
        "  c_app -> gv [label=\"FFI\"];\n"
        "}\n";

    assert(ggv_dot_to_png(ggv_cstr(dot), GGV_ENGINE_DOT, ggv_cstr("/tmp/ggv_ffi_test.png"), 2.0) == 1);
    assert(ggv_dot_to_pdf(ggv_cstr(dot), GGV_ENGINE_DOT, ggv_cstr("/tmp/ggv_ffi_test.pdf")) == 1);

    FILE *f = fopen("/tmp/ggv_ffi_test.png", "rb");
    assert(f != NULL);
    unsigned char hdr[4] = {0};
    assert(fread(hdr, 1, 4, f) == 4 && hdr[0] == 137 && hdr[1] == 'P' && hdr[2] == 'N' && hdr[3] == 'G');
    fclose(f);
    remove("/tmp/ggv_ffi_test.png");
    remove("/tmp/ggv_ffi_test.pdf");

    printf("  [ok] C FFI Cairo/Pango (PNG + PDF verified)\n");

    goose_exit();
    return 0;
}
