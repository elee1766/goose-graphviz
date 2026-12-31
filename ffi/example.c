/* C host example & integration test for pure-Goose libgoose_graphviz.so */
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "goose_graphviz.h"

int main(int argc, char **argv) {
    goose_init(argc, argv);

    const char *dot1 =
        "digraph Pipeline {\n"
        "  rankdir=LR;\n"
        "  a [label=\"Parse\", shape=box, style=\"rounded,filled\", fillcolor=\"#dbeafe\"];\n"
        "  b [label=\"Layout\", shape=box];\n"
        "  c [label=\"SVG\", shape=ellipse];\n"
        "  a -> b -> c;\n"
        "}\n";

    /* 1. Handle-based Graphviz workflow */
    int32_t g1 = ggv_parse(ggv_cstr(dot1));
    assert(g1 > 0);
    assert(ggv_node_count(g1) == 3);
    assert(ggv_edge_count(g1) == 2);
    assert(ggv_layout(g1, GGV_ENGINE_DOT) == 1);

    double w = ggv_graph_width(g1);
    double h = ggv_graph_height(g1);
    assert(w > 150.0 && h > 40.0);

    int32_t idx_a = ggv_find_node(g1, ggv_cstr("a"));
    int32_t idx_c = ggv_find_node(g1, ggv_cstr("c"));
    assert(idx_a >= 0 && idx_c >= 0);
    assert(ggv_node_x(g1, idx_c) > ggv_node_x(g1, idx_a)); /* rankdir=LR */

    int64_t nlen = 0;
    const uint8_t *nname = ggv_node_name(g1, idx_a, &nlen);
    assert(nlen == 1 && nname[0] == 'a');

    /* 2. Concurrent second handle */
    int32_t g2 = ggv_parse(ggv_cstr("graph { x -- y -- z -- x; }"));
    assert(g2 > 0 && g2 != g1);
    assert(ggv_layout_name(g2, ggv_cstr("neato")) == 1);
    assert(ggv_node_count(g2) == 3);

    int64_t svg_len = 0;
    const uint8_t *svg = ggv_render_svg(g1, &svg_len);
    assert(svg != NULL && svg_len > 200);
    assert(strstr((const char *)svg, "<svg ") != NULL);

    int64_t json_len = 0;
    const uint8_t *js = ggv_render_json(g2, &json_len);
    assert(js != NULL && json_len > 50);

    int64_t plain_len = 0;
    const uint8_t *pl = ggv_render_plain(g1, &plain_len);
    assert(pl != NULL && plain_len > 40);

    ggv_free(g1);
    ggv_free(g2);

    /* 3. One-shot convenience API */
    int64_t oneshot_len = 0;
    const uint8_t *oneshot = ggv_dot_to_svg(ggv_cstr("digraph { p -> q; }"), GGV_ENGINE_DOT, &oneshot_len);
    assert(oneshot != NULL && oneshot_len > 100);

    /* 4. Error reporting */
    int32_t bad = ggv_parse(ggv_cstr("digraph { broken -> -> }"));
    assert(bad == 0);
    int64_t err_len = 0;
    const uint8_t *err = ggv_last_error(&err_len);
    assert(err != NULL && err_len > 0);

    printf("  [ok] C FFI pure-Goose (w=%.1f h=%.1f svg=%lldB json=%lldB plain=%lldB)\n",
           w, h, (long long)svg_len, (long long)json_len, (long long)plain_len);

    goose_exit();
    return 0;
}
