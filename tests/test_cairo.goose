// Optional Pango + Cairo subpackage test suite.
import std;
import os;
import goose_graphviz from "..";
import graphviz_cairo from "../cairo";

fn main() {
    print("Running optional graphviz_cairo tests (Pango + Cairo PNG/PDF)...\n");
    let dot = """
digraph CairoTest {
    rankdir=LR;
    node [shape=box, style="rounded,filled", fillcolor="#e0f2fe", color="#0369a1"];
    a [label="Pango Text"];
    b [shape=cylinder, label="Cairo PNG/PDF"];
    a -> b [label="render"];
}
""";
    var g = graphviz::Graph { .. };
    assert(graphviz::parse_graph(dot, g, true));
    graphviz_cairo::layout_graph_pango(g, graphviz::Engine.Dot);
    assert(g.bb_w > 100.0 && g.bb_h > 50.0);

    assert(graphviz_cairo::render_png(g, "/tmp/gv_test_cairo.png", 2.0));
    assert(graphviz_cairo::render_pdf(g, "/tmp/gv_test_cairo.pdf"));
    var png_bytes: u8[>..] = [];
    var pdf_bytes: u8[>..] = [];
    assert(read_file("/tmp/gv_test_cairo.png", png_bytes));
    assert(read_file("/tmp/gv_test_cairo.pdf", pdf_bytes));
    assert(png_bytes.len > 1000 && png_bytes[0] == 137 && png_bytes[1] == 'P');
    assert(pdf_bytes.len > 1000 && pdf_bytes[0] == '%' && pdf_bytes[1] == 'P');
    let _ = delete_file("/tmp/gv_test_cairo.png");
    let _ = delete_file("/tmp/gv_test_cairo.pdf");
    print("  [ok] Pango font metrics + Cairo PNG & PDF\n");
    print("ALL CAIRO TESTS PASSED!\n");
}
