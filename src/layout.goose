// Unified layout engine dispatcher.
namespace graphviz;

import .color;
import .graph;
import .label;
import .layout_dot;
import .layout_force;
import .layout_radial;

fn parse_engine(raw: const u8[:]) -> Engine {
    let s = trim_ws(raw);
    if eq_lower(s, "neato") { return Engine.Neato; }
    if eq_lower(s, "sfdp") || eq_lower(s, "fdp") { return Engine.Sfdp; }
    if eq_lower(s, "twopi") { return Engine.Twopi; }
    if eq_lower(s, "circo") { return Engine.Circo; }
    return Engine.Dot;
}

// Runs the selected layout engine assuming node/edge dimensions are already measured.
fn layout_graph_measured(g: Graph&, engine: Engine) {
    match engine {
        Dot   => { layout_dot(g); },
        Neato => { layout_neato(g); },
        Sfdp  => { layout_sfdp(g); },
        Twopi => { layout_twopi(g); },
        Circo => { layout_circo(g); },
    }
}

// Measures all node/edge labels with compile-time measurer `M` and runs the selected engine.
fn layout_graph_with<M>(g: Graph&, engine: Engine) {
    measure_all_nodes_with(g, M);
    layout_graph_measured(g, engine);
}

// Measures all node/edge labels with pure-Goose built-in metrics and runs the selected engine.
fn layout_graph(g: Graph&, engine: Engine) {
    measure_all_nodes(g);
    layout_graph_measured(g, engine);
}
