// Full C FFI shared library with optional Pango font shaping & Cairo PNG/PDF rendering
// (`libgoose_graphviz_cairo.so` + `goose_graphviz_cairo.h`).
//
// Build with:
//   goose build --shared --header ffi/goose_graphviz_cairo.h -o ffi/libgoose_graphviz_cairo.so ffi/goose_graphviz_cairo_ffi.goose
import std;
import os;
import goose_graphviz from "..";
import graphviz_cairo from "../cairo";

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
        let parsed, err = graphviz::parse_graph(dot_src, g, true);
        ok = parsed;
        if !parsed { set_err(err); }
    };
    if !ok { return 0; }
    slot_alive[slot] = true;
    return slot + 1;
}

export "ggv_free" fn ffi_free(handle: i32) {
    if !valid_handle(handle) { return; }
    let idx = handle - 1;
    with_slot(idx) { g => graphviz::reset_graph(g); };
    slot_alive[idx] = false;
}

export "ggv_last_error" fn ffi_last_error() -> const u8[:] {
    return err_buf;
}

export "ggv_layout" fn ffi_layout(handle: i32, engine: i32) -> bool {
    if !valid_handle(handle) { set_err("invalid graph handle"); return false; }
    err_buf.clear();
    let eng = engine_from_code(engine);
    with_slot(handle - 1) { g => graphviz::layout_graph(g, eng); };
    return true;
}

export "ggv_layout_pango" fn ffi_layout_pango(handle: i32, engine: i32) -> bool {
    if !valid_handle(handle) { set_err("invalid graph handle"); return false; }
    err_buf.clear();
    let eng = engine_from_code(engine);
    with_slot(handle - 1) { g => graphviz_cairo::layout_graph_pango(g, eng); };
    return true;
}

export "ggv_layout_name" fn ffi_layout_name(handle: i32, engine_name: const u8[:]) -> bool {
    if !valid_handle(handle) { set_err("invalid graph handle"); return false; }
    err_buf.clear();
    let eng = graphviz::parse_engine(engine_name);
    with_slot(handle - 1) { g => graphviz_cairo::layout_graph_pango(g, eng); };
    return true;
}

export "ggv_render_svg" fn ffi_render_svg(handle: i32) -> const u8[:] {
    out_buf.clear();
    if !valid_handle(handle) { set_err("invalid graph handle"); return out_buf; }
    err_buf.clear();
    with_slot(handle - 1) { g => graphviz::render_svg(g, out_buf); };
    return out_buf;
}

export "ggv_render_plain" fn ffi_render_plain(handle: i32) -> const u8[:] {
    out_buf.clear();
    if !valid_handle(handle) { set_err("invalid graph handle"); return out_buf; }
    err_buf.clear();
    with_slot(handle - 1) { g => graphviz::render_plain(g, out_buf); };
    return out_buf;
}

export "ggv_render_json" fn ffi_render_json(handle: i32) -> const u8[:] {
    out_buf.clear();
    if !valid_handle(handle) { set_err("invalid graph handle"); return out_buf; }
    err_buf.clear();
    with_slot(handle - 1) { g => graphviz::render_json(g, out_buf); };
    return out_buf;
}

export "ggv_render_png" fn ffi_render_png(handle: i32, path: const u8[:], scale: f64) -> bool {
    if !valid_handle(handle) { set_err("invalid graph handle"); return false; }
    err_buf.clear();
    var ok = false;
    with_slot(handle - 1) { g => ok = graphviz_cairo::render_png(g, path, scale); };
    if !ok { set_err("failed to write PNG"); return false; }
    return true;
}

export "ggv_render_pdf" fn ffi_render_pdf(handle: i32, path: const u8[:]) -> bool {
    if !valid_handle(handle) { set_err("invalid graph handle"); return false; }
    err_buf.clear();
    var ok = false;
    with_slot(handle - 1) { g => ok = graphviz_cairo::render_pdf(g, path); };
    if !ok { set_err("failed to write PDF"); return false; }
    return true;
}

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

export "ggv_dot_to_png" fn ffi_dot_to_png(dot_src: const u8[:], engine: i32, path: const u8[:], scale: f64) -> bool {
    err_buf.clear();
    var g = graphviz::Graph { .. };
    let ok, err = graphviz::parse_graph(dot_src, g, true);
    if !ok { set_err(err); return false; }
    graphviz_cairo::layout_graph_pango(g, engine_from_code(engine));
    if !graphviz_cairo::render_png(g, path, scale) {
        set_err("failed to write PNG");
        return false;
    }
    return true;
}

export "ggv_dot_to_pdf" fn ffi_dot_to_pdf(dot_src: const u8[:], engine: i32, path: const u8[:]) -> bool {
    err_buf.clear();
    var g = graphviz::Graph { .. };
    let ok, err = graphviz::parse_graph(dot_src, g, true);
    if !ok { set_err(err); return false; }
    graphviz_cairo::layout_graph_pango(g, engine_from_code(engine));
    if !graphviz_cairo::render_pdf(g, path) {
        set_err("failed to write PDF");
        return false;
    }
    return true;
}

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
