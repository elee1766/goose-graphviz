// Pure-Goose C FFI shared library (`libgoose_graphviz.so` + `goose_graphviz.h`).
// Zero C runtime dependencies beyond libc/libm/libpthread.
//
// Build with:
//   goose build --shared --header ffi/goose_graphviz.h -o ffi/libgoose_graphviz.so ffi/goose_graphviz_ffi.goose
import std;
import os;
import goose_graphviz from "..";

// 8 concurrent zero-copy graph slots (unlimited sequential parse/free reuse).
var g0 = graphviz::Graph { .. };
var g1 = graphviz::Graph { .. };
var g2 = graphviz::Graph { .. };
var g3 = graphviz::Graph { .. };
var g4 = graphviz::Graph { .. };
var g5 = graphviz::Graph { .. };
var g6 = graphviz::Graph { .. };
var g7 = graphviz::Graph { .. };
var slot_alive: bool[8] = [false; 8];

var out_buf: u8[>..] = [];
var err_buf: u8[>..] = [];
var name_buf: u8[>..] = [];

fn with_slot<F>(idx: i32) {
    if idx == 0 { F(g0); }
    else if idx == 1 { F(g1); }
    else if idx == 2 { F(g2); }
    else if idx == 3 { F(g3); }
    else if idx == 4 { F(g4); }
    else if idx == 5 { F(g5); }
    else if idx == 6 { F(g6); }
    else if idx == 7 { F(g7); }
}

fn set_err(msg: const u8[:]) {
    err_buf.clear();
    err_buf.append(msg);
}

fn engine_from_code(code: i32) -> graphviz::Engine {
    if code == 1 { return graphviz::Engine.Neato; }
    if code == 2 { return graphviz::Engine.Sfdp; }
    if code == 3 { return graphviz::Engine.Twopi; }
    if code == 4 { return graphviz::Engine.Circo; }
    return graphviz::Engine.Dot;
}

fn valid_handle(h: i32) -> bool {
    return h >= 1 && h <= 8 && slot_alive[h - 1];
}

// Parse DOT source into a new graph handle (1..8 on success, 0 on error).
export "ggv_parse" fn ffi_parse(dot_src: const u8[:]) -> i32 {
    err_buf.clear();
    var slot: i32 = -1;
    for i in 8 {
        if !slot_alive[i] { slot = i as! i32; break; }
    }
    if slot < 0 {
        set_err("all 8 concurrent graph handles are in use; call ggv_free");
        return 0;
    }
    var ok = false;
    with_slot(slot) { g =>
        graphviz::reset_graph(g);
        let parsed, err = graphviz::parse_graph(dot_src, g, false);
        ok = parsed;
        if !parsed { set_err(err); }
    };
    if !ok { return 0; }
    slot_alive[slot] = true;
    return slot + 1;
}

// Release a graph handle so its slot can be reused.
export "ggv_free" fn ffi_free(handle: i32) {
    if !valid_handle(handle) { return; }
    let idx = handle - 1;
    with_slot(idx) { g => graphviz::reset_graph(g); };
    slot_alive[idx] = false;
}

// Return the last error message (empty if the last call succeeded).
export "ggv_last_error" fn ffi_last_error() -> const u8[:] {
    return err_buf;
}

// Run layout by numeric engine code: 0=dot, 1=neato, 2=sfdp, 3=twopi, 4=circo.
export "ggv_layout" fn ffi_layout(handle: i32, engine: i32) -> bool {
    if !valid_handle(handle) { set_err("invalid graph handle"); return false; }
    err_buf.clear();
    let eng = engine_from_code(engine);
    with_slot(handle - 1) { g => graphviz::layout_graph(g, eng); };
    return true;
}

// Run layout by engine name ("dot", "neato", "sfdp", "twopi", "circo").
export "ggv_layout_name" fn ffi_layout_name(handle: i32, engine_name: const u8[:]) -> bool {
    if !valid_handle(handle) { set_err("invalid graph handle"); return false; }
    err_buf.clear();
    let eng = graphviz::parse_engine(engine_name);
    with_slot(handle - 1) { g => graphviz::layout_graph(g, eng); };
    return true;
}

// Render laid-out graph to SVG. Returned bytes remain valid until the next render call.
export "ggv_render_svg" fn ffi_render_svg(handle: i32) -> const u8[:] {
    out_buf.clear();
    if !valid_handle(handle) { set_err("invalid graph handle"); return out_buf; }
    err_buf.clear();
    with_slot(handle - 1) { g => graphviz::render_svg(g, out_buf); };
    return out_buf;
}

// Render laid-out graph to Graphviz `plain` format.
export "ggv_render_plain" fn ffi_render_plain(handle: i32) -> const u8[:] {
    out_buf.clear();
    if !valid_handle(handle) { set_err("invalid graph handle"); return out_buf; }
    err_buf.clear();
    with_slot(handle - 1) { g => graphviz::render_plain(g, out_buf); };
    return out_buf;
}

// Render laid-out graph to JSON.
export "ggv_render_json" fn ffi_render_json(handle: i32) -> const u8[:] {
    out_buf.clear();
    if !valid_handle(handle) { set_err("invalid graph handle"); return out_buf; }
    err_buf.clear();
    with_slot(handle - 1) { g => graphviz::render_json(g, out_buf); };
    return out_buf;
}

// Render laid-out graph directly to a file ("svg", "plain", or "json").
export "ggv_render_file" fn ffi_render_file(handle: i32, fmt: const u8[:], path: const u8[:]) -> bool {
    if !valid_handle(handle) { set_err("invalid graph handle"); return false; }
    err_buf.clear();
    out_buf.clear();
    with_slot(handle - 1) { g =>
        if graphviz::eq_lower(fmt, "plain") {
            graphviz::render_plain(g, out_buf);
        } else if graphviz::eq_lower(fmt, "json") {
            graphviz::render_json(g, out_buf);
        } else {
            graphviz::render_svg(g, out_buf);
        }
    };
    if !write_file(path, out_buf) {
        set_err("failed to write output file");
        return false;
    }
    return true;
}

// One-shot parse + layout + SVG render. Returns empty slice on error (check ggv_last_error).
export "ggv_dot_to_svg" fn ffi_dot_to_svg(dot_src: const u8[:], engine: i32) -> const u8[:] {
    out_buf.clear();
    err_buf.clear();
    var g = graphviz::Graph { .. };
    let ok, err = graphviz::parse_graph(dot_src, g, false);
    if !ok { set_err(err); return out_buf; }
    graphviz::layout_graph(g, engine_from_code(engine));
    graphviz::render_svg(g, out_buf);
    return out_buf;
}

// One-shot parse + layout + JSON render.
export "ggv_dot_to_json" fn ffi_dot_to_json(dot_src: const u8[:], engine: i32) -> const u8[:] {
    out_buf.clear();
    err_buf.clear();
    var g = graphviz::Graph { .. };
    let ok, err = graphviz::parse_graph(dot_src, g, false);
    if !ok { set_err(err); return out_buf; }
    graphviz::layout_graph(g, engine_from_code(engine));
    graphviz::render_json(g, out_buf);
    return out_buf;
}

// One-shot parse + layout + `plain` render.
export "ggv_dot_to_plain" fn ffi_dot_to_plain(dot_src: const u8[:], engine: i32) -> const u8[:] {
    out_buf.clear();
    err_buf.clear();
    var g = graphviz::Graph { .. };
    let ok, err = graphviz::parse_graph(dot_src, g, false);
    if !ok { set_err(err); return out_buf; }
    graphviz::layout_graph(g, engine_from_code(engine));
    graphviz::render_plain(g, out_buf);
    return out_buf;
}

// Graph & element introspection.
export "ggv_graph_width" fn ffi_graph_width(handle: i32) -> f64 {
    if !valid_handle(handle) { return 0.0; }
    var v: f64 = 0.0;
    with_slot(handle - 1) { g => v = g.bb_w; };
    return v;
}

export "ggv_graph_height" fn ffi_graph_height(handle: i32) -> f64 {
    if !valid_handle(handle) { return 0.0; }
    var v: f64 = 0.0;
    with_slot(handle - 1) { g => v = g.bb_h; };
    return v;
}

export "ggv_node_count" fn ffi_node_count(handle: i32) -> i32 {
    if !valid_handle(handle) { return 0; }
    var v: i32 = 0;
    with_slot(handle - 1) { g => v = g.nodes.len as! i32; };
    return v;
}

export "ggv_edge_count" fn ffi_edge_count(handle: i32) -> i32 {
    if !valid_handle(handle) { return 0; }
    var v: i32 = 0;
    with_slot(handle - 1) { g => v = g.edges.len as! i32; };
    return v;
}

export "ggv_cluster_count" fn ffi_cluster_count(handle: i32) -> i32 {
    if !valid_handle(handle) { return 0; }
    var v: i32 = 0;
    with_slot(handle - 1) { g => v = g.clusters.len as! i32; };
    return v;
}

export "ggv_find_node" fn ffi_find_node(handle: i32, name: const u8[:]) -> i32 {
    if !valid_handle(handle) { return -1; }
    var v: i32 = -1;
    with_slot(handle - 1) { g => v = graphviz::find_node(g, name); };
    return v;
}

export "ggv_node_name" fn ffi_node_name(handle: i32, idx: i32) -> const u8[:] {
    name_buf.clear();
    if !valid_handle(handle) { return name_buf; }
    with_slot(handle - 1) { g =>
        if idx >= 0 && idx < (g.nodes.len as! i32) {
            name_buf.append(graphviz::pool_str(g, g.nodes[idx].name));
        }
    };
    return name_buf;
}

export "ggv_node_x" fn ffi_node_x(handle: i32, idx: i32) -> f64 {
    if !valid_handle(handle) { return 0.0; }
    var v: f64 = 0.0;
    with_slot(handle - 1) { g => if idx >= 0 && idx < (g.nodes.len as! i32) { v = g.nodes[idx].x; } };
    return v;
}

export "ggv_node_y" fn ffi_node_y(handle: i32, idx: i32) -> f64 {
    if !valid_handle(handle) { return 0.0; }
    var v: f64 = 0.0;
    with_slot(handle - 1) { g => if idx >= 0 && idx < (g.nodes.len as! i32) { v = g.nodes[idx].y; } };
    return v;
}

export "ggv_node_w" fn ffi_node_w(handle: i32, idx: i32) -> f64 {
    if !valid_handle(handle) { return 0.0; }
    var v: f64 = 0.0;
    with_slot(handle - 1) { g => if idx >= 0 && idx < (g.nodes.len as! i32) { v = g.nodes[idx].w; } };
    return v;
}

export "ggv_node_h" fn ffi_node_h(handle: i32, idx: i32) -> f64 {
    if !valid_handle(handle) { return 0.0; }
    var v: f64 = 0.0;
    with_slot(handle - 1) { g => if idx >= 0 && idx < (g.nodes.len as! i32) { v = g.nodes[idx].h; } };
    return v;
}

export "ggv_node_rank" fn ffi_node_rank(handle: i32, idx: i32) -> i32 {
    if !valid_handle(handle) { return -1; }
    var v: i32 = -1;
    with_slot(handle - 1) { g => if idx >= 0 && idx < (g.nodes.len as! i32) { v = g.nodes[idx].rank; } };
    return v;
}

export "ggv_edge_src" fn ffi_edge_src(handle: i32, idx: i32) -> i32 {
    if !valid_handle(handle) { return -1; }
    var v: i32 = -1;
    with_slot(handle - 1) { g => if idx >= 0 && idx < (g.edges.len as! i32) { v = g.edges[idx].src; } };
    return v;
}

export "ggv_edge_dst" fn ffi_edge_dst(handle: i32, idx: i32) -> i32 {
    if !valid_handle(handle) { return -1; }
    var v: i32 = -1;
    with_slot(handle - 1) { g => if idx >= 0 && idx < (g.edges.len as! i32) { v = g.edges[idx].dst; } };
    return v;
}
