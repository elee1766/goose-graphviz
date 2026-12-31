// Pure-Goose test suite for goose-graphviz (zero C dependencies).
import std;
import goose_graphviz from "..";

fn contains_sub(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if hay.len < needle.len { return false; }
    for i in 0..hay.len - needle.len + 1 {
        if hay[i..i + needle.len] == needle { return true; }
    }
    return false;
}

fn test_colors() {
    let c1 = graphviz::parse_color("#ff8800");
    assert(c1.valid && c1.r > 0.99 && c1.g > 0.52 && c1.g < 0.55 && c1.b < 0.01);
    let c2 = graphviz::parse_color("steelblue");
    assert(c2.valid && c2.b > c2.r);
    let c3 = graphviz::parse_color("0.0,1.0,1.0"); // pure red in HSV
    assert(c3.valid && c3.r > 0.99 && c3.g < 0.01 && c3.b < 0.01);
    let c4 = graphviz::parse_color("gray50");
    assert(c4.valid && c4.r > 0.48 && c4.r < 0.52);
    print("  [ok] colors (hex, X11, HSV, gray)\n");
}

fn test_sugiyama_features() {
    let dot = """
digraph G {
    rankdir=TB;
    compound=true;
    label="Compiler Pipeline";
    labelloc=t;
    node [shape=box, style="rounded,filled", fillcolor="#eef4ff", color="#3366aa"];

    subgraph cluster_front {
        label="Frontend";
        style="rounded,filled";
        fillcolor="#f8fafc";
        lex [label="Lexer"];
        parse [label="LALR Parser"];
        ast [label="Typed AST"];
        lex -> parse -> ast;
    }

    subgraph cluster_back {
        label="Backend";
        style="dashed,rounded";
        ir [label="SSA IR"];
        opt [label="Optimizer"];
        cg [label="Codegen"];
        ir -> opt -> cg;
        opt -> opt [label="iterate"];
    }

    ast -> ir [label="lower", ltail=cluster_front, lhead=cluster_back];
    { rank=same; lex; ir; }
    cg -> lex [label="cycle back-edge", style=dashed];
}
""";
    var g = graphviz::Graph { .. };
    assert(graphviz::parse_graph(dot, g, false));
    assert(g.nodes.len == 6);
    assert(g.clusters.len >= 2);
    graphviz::layout_graph(g, graphviz::Engine.Dot);
    assert(g.bb_w > 150.0 && g.bb_h > 150.0);

    // Verify rank=same held for lex and ir
    let id_lex = graphviz::find_node(g, "lex");
    let id_ir = graphviz::find_node(g, "ir");
    assert(id_lex >= 0 && id_ir >= 0);
    assert(g.nodes[id_lex].rank == g.nodes[id_ir].rank);

    // Verify SVG, plain, JSON outputs
    var svg: u8[>..] = [];
    graphviz::render_svg(g, svg);
    assert(contains_sub(svg, "<svg "));
    assert(contains_sub(svg, "Compiler Pipeline"));
    assert(contains_sub(svg, "Frontend"));
    assert(contains_sub(svg, "iterate"));

    var plain: u8[>..] = [];
    graphviz::render_plain(g, plain);
    assert(contains_sub(plain, "graph 1 "));
    assert(contains_sub(plain, "node lex "));
    assert(contains_sub(plain, "stop\n"));

    var js: u8[>..] = [];
    graphviz::render_json(g, js);
    assert(contains_sub(js, "\"nodes\":["));
    assert(contains_sub(js, "\"clusters\":["));
    print("  [ok] dot Sugiyama (clusters, rank=same, cycles, self-loop, lhead/ltail, SVG/plain/JSON)\n");
}

fn test_records_and_html_tables() {
    let dot = """
digraph Structs {
    rankdir=LR;
    rec [shape=Mrecord, style=filled, fillcolor="#fff8e1", label="<f0> Header | { <f1> left | <f2> right } | <f3> Tail"];
    tbl [shape=plaintext, label=<
        <TABLE BORDER="1" CELLBORDER="1" CELLSPACING="0">
            <TR><TD COLSPAN="2" BGCOLOR="#1e3a5f"><FONT COLOR="white"><B>OrderBook</B></FONT></TD></TR>
            <TR><TD PORT="bids" ALIGN="LEFT">bids</TD><TD>Vec&lt;Level&gt;</TD></TR>
            <TR><TD PORT="asks" ALIGN="LEFT">asks</TD><TD>Vec&lt;Level&gt;</TD></TR>
        </TABLE>
    >];
    rec:f1:e -> tbl:bids:w [label="match"];
    rec:f2:e -> tbl:asks:w [style=dashed];
}
""";
    var g = graphviz::Graph { .. };
    assert(graphviz::parse_graph(dot, g, false));
    assert(g.nodes.len == 2);
    graphviz::layout_graph(g, graphviz::Engine.Dot);
    assert(g.nodes[0].cells_len >= 4);
    assert(g.nodes[1].cells_len == 5);
    assert(g.nodes[1].x > g.nodes[0].x); // LR ordering

    let px, py, pw, ph, found = graphviz::find_node_port(g, 1, "bids");
    assert(found && pw > 10.0 && ph > 10.0 && px > 0.0 && py > 0.0);

    var svg: u8[>..] = [];
    graphviz::render_svg(g, svg);
    assert(contains_sub(svg, "OrderBook"));
    assert(contains_sub(svg, "Vec&lt;Level&gt;"));
    print("  [ok] Record/Mrecord + HTML <TABLE> + ports + rankdir=LR\n");
}

fn test_all_engines_pure() {
    let dot = """
graph Mesh {
    node [shape=ellipse, style=filled, fillcolor="#e0f2fe", color="#0369a1"];
    a -- b; b -- c; c -- d; d -- e; e -- a;
    a -- c; b -- d; c -- e;
    f -- a; f -- b; g -- d; g -- e;
}
""";
    let engines: graphviz::Engine[5] = [
        graphviz::Engine.Dot,
        graphviz::Engine.Neato,
        graphviz::Engine.Sfdp,
        graphviz::Engine.Twopi,
        graphviz::Engine.Circo,
    ];
    for eng in engines {
        var g = graphviz::Graph { .. };
        assert(graphviz::parse_graph(dot, g, false));
        graphviz::layout_graph(g, eng);
        assert(g.bb_w > 80.0 && g.bb_h > 80.0);
        for n in g.nodes {
            assert(n.x > 0.0 && n.x < g.bb_w);
            assert(n.y > 0.0 && n.y < g.bb_h);
        }
    }
    print("  [ok] all 5 engines pure-Goose (dot/neato/sfdp/twopi/circo)\n");
}

fn test_large_parallel_sfdp() {
    // 120-node grid graph -> triggers `par for` Barnes-Hut quadtree & `par for` neato stress majorization
    var dot: u8[>..] = [];
    dot.append("graph Grid {\n");
    for r in 10 {
        for c in 12 {
            let id = r * 12 + c;
            if c + 1 < 12 {
                dot.append("  n"); graphviz::plain_push_i(dot, id);
                dot.append(" -- n"); graphviz::plain_push_i(dot, id + 1);
                dot.append(";\n");
            }
            if r + 1 < 10 {
                dot.append("  n"); graphviz::plain_push_i(dot, id);
                dot.append(" -- n"); graphviz::plain_push_i(dot, id + 12);
                dot.append(";\n");
            }
        }
    }
    dot.append("}\n");

    var g1 = graphviz::Graph { .. };
    assert(graphviz::parse_graph(dot, g1, false));
    assert(g1.nodes.len == 120);
    graphviz::layout_graph(g1, graphviz::Engine.Sfdp);
    assert(g1.bb_w > 300.0 && g1.bb_h > 300.0);

    var g2 = graphviz::Graph { .. };
    assert(graphviz::parse_graph(dot, g2, false));
    graphviz::layout_graph(g2, graphviz::Engine.Neato);
    assert(g2.bb_w > 300.0 && g2.bb_h > 300.0);

    print("  [ok] 120-node parallel sfdp (Barnes-Hut par for) & neato (Stress par for)\n");
}

fn main() {
    print("Running pure-Goose goose-graphviz tests (zero C deps)...\n");
    test_colors();
    test_sugiyama_features();
    test_records_and_html_tables();
    test_all_engines_pure();
    test_large_parallel_sfdp();
    print("ALL PURE-GOOSE TESTS PASSED!\n");
}
