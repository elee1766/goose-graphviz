// Optional native Pango + Cairo subpackage for goose-graphviz.
// Provides exact Pango font measurement (`layout_graph_pango`) and Cairo PNG/PDF rendering (`render_png`, `render_pdf`).
namespace graphviz_cairo;

import std;
import goose_graphviz from "..";

extern fn pango_measure(
    family: const u8[:],
    size_pt: f64,
    bold: bool,
    italic: bool,
    text: const u8[:],
    out_w: f64&,
    out_h: f64&,
) = "gv_pango_measure";

extern fn cairo_begin_png(w: f64, h: f64, scale: f64, r: f64, g: f64, b: f64, a: f64) -> u64 = "gv_cairo_begin_png";
extern fn cairo_begin_pdf(path: const u8[:], w: f64, h: f64, r: f64, g: f64, b: f64, a: f64) -> u64 = "gv_cairo_begin_pdf";
extern fn cairo_set_stroke(h: u64, w: f64, style: i32) = "gv_cairo_set_stroke";
extern fn cairo_rect(
    h: u64, x: f64, y: f64, w: f64, hgt: f64, rad: f64,
    do_fill: bool, fr: f64, fg: f64, fb: f64, fa: f64,
    do_stroke: bool, sr: f64, sg: f64, sb: f64, sa: f64,
) = "gv_cairo_rect";
extern fn cairo_ellipse(
    h: u64, cx: f64, cy: f64, rx: f64, ry: f64,
    do_fill: bool, fr: f64, fg: f64, fb: f64, fa: f64,
    do_stroke: bool, sr: f64, sg: f64, sb: f64, sa: f64,
) = "gv_cairo_ellipse";
extern fn cairo_polygon(
    h: u64, xs: const f64[:], ys: const f64[:],
    do_fill: bool, fr: f64, fg: f64, fb: f64, fa: f64,
    do_stroke: bool, sr: f64, sg: f64, sb: f64, sa: f64,
) = "gv_cairo_polygon";
extern fn cairo_polyline(
    h: u64, xs: const f64[:], ys: const f64[:],
    sr: f64, sg: f64, sb: f64, sa: f64,
) = "gv_cairo_polyline";
extern fn cairo_cubics(
    h: u64, xs: const f64[:], ys: const f64[:],
    sr: f64, sg: f64, sb: f64, sa: f64,
) = "gv_cairo_cubics";
extern fn cairo_text(
    h: u64, x: f64, y: f64,
    family: const u8[:], size_pt: f64, bold: bool, italic: bool, align: i32,
    r: f64, g: f64, b: f64, a: f64,
    text: const u8[:],
) = "gv_cairo_text";
extern fn cairo_finish_png(h: u64, path: const u8[:]) -> bool = "gv_cairo_finish_png";
extern fn cairo_finish_pdf(h: u64) -> bool = "gv_cairo_finish_pdf";

// Pango line measurer compatible with `graphviz::layout_graph_with<M>`.
fn pango_measure_line(font: const u8[:], size_pt: f64, bold: bool, italic: bool, text: const u8[:]) -> f64, f64 {
    if text.len == 0 { return 0.0, size_pt * 1.25; }
    var w: f64 = 0.0;
    var h: f64 = 0.0;
    pango_measure(font, size_pt, bold, italic, text, w, h);
    return w, h;
}

// Measures all node/edge labels with native Pango and runs the selected layout engine.
fn layout_graph_pango(g: graphviz::Graph&, engine: graphviz::Engine) {
    graphviz::layout_graph_with(g, engine, pango_measure_line);
}

fn cairo_style_code(st: graphviz::StrokeStyle) -> i32 {
    if st == graphviz::StrokeStyle.Dashed { return 1; }
    if st == graphviz::StrokeStyle.Dotted { return 2; }
    return 0;
}

fn cairo_draw_multiline(
    h: u64,
    cx: f64,
    cy: f64,
    box_w: f64,
    font: const u8[:],
    fontsize: f64,
    bold: bool,
    italic: bool,
    default_align: i32,
    fg: graphviz::Color,
    text: const u8[:],
) {
    if text.len == 0 { return; }
    var starts: i64[>..] = [];
    var ends: i64[>..] = [];
    var aligns: i32[>..] = [];

    var st: i64 = 0;
    var i: i64 = 0;
    while i < text.len {
        if text[i] == '\n' {
            starts.push(st); ends.push(i); aligns.push(default_align);
            i += 1; st = i;
        } else if text[i] == '\\' && i + 1 < text.len
            && (text[i + 1] == 'n' || text[i + 1] == 'l' || text[i + 1] == 'r') {
            let al = if text[i + 1] == 'l' { 1 } else if text[i + 1] == 'r' { 2 } else { default_align };
            starts.push(st); ends.push(i); aligns.push(al);
            i += 2; st = i;
        } else {
            i += 1;
        }
    }
    if st <= text.len {
        starts.push(st); ends.push(text.len); aligns.push(default_align);
    }
    if starts.len > 1 && starts[starts.len - 1] == ends[ends.len - 1] {
        starts.pop(); ends.pop(); aligns.pop();
    }

    let nlines = starts.len;
    let line_h = fontsize * 1.28;
    let total_h = nlines * line_h;
    let first_y = cy - total_h * 0.5 + line_h * 0.5;
    let fam = if font.len > 0 { font } else { "Sans" };

    for li in nlines {
        let s = starts[li];
        let e = ends[li];
        if e <= s { continue; }
        let al = aligns[li];
        var tx = cx;
        if al == 1 { tx = cx - box_w * 0.5 + 8.0; }
        else if al == 2 { tx = cx + box_w * 0.5 - 8.0; }
        let ty = first_y + li * line_h;
        cairo_text(h, tx, ty, fam, fontsize, bold, italic, al, fg.r, fg.g, fg.b, fg.a, text[s..e]);
    }
}

fn cairo_draw_arrow(
    h: u64,
    at: graphviz::ArrowType,
    tip_x: f64,
    tip_y: f64,
    ux: f64,
    uy: f64,
    pw: f64,
    col: graphviz::Color,
    bg: graphviz::Color,
) {
    if at == graphviz::ArrowType.None { return; }
    var xs: f64[>..] = [];
    var ys: f64[>..] = [];
    var kind: i32 = 0;
    var filled = true;
    var cx: f64 = 0.0;
    var cy: f64 = 0.0;
    var rad: f64 = 0.0;
    graphviz::build_arrow(at, tip_x, tip_y, ux, uy, pw, xs, ys, kind, filled, cx, cy, rad);
    cairo_set_stroke(h, pw, 0);
    let fc = if filled { col } else { bg };
    if kind == 1 && xs.len >= 3 {
        cairo_polygon(h, xs, ys, true, fc.r, fc.g, fc.b, fc.a, true, col.r, col.g, col.b, col.a);
    } else if kind == 2 && rad > 0.0 {
        cairo_ellipse(h, cx, cy, rad, rad, true, fc.r, fc.g, fc.b, fc.a, true, col.r, col.g, col.b, col.a);
    } else if kind == 3 && xs.len >= 2 {
        cairo_polyline(h, xs, ys, col.r, col.g, col.b, col.a);
    }
}

fn cairo_paint_graph(h: u64, g: const graphviz::Graph&) {
    // 1. Clusters (shallowest to deepest)
    var cl_depth: i32[>..] = [];
    var max_cd: i32 = 0;
    for i in g.clusters.len {
        var d: i32 = 0;
        var p = g.clusters[i].parent;
        var hops: i32 = 0;
        while p >= 0 && hops < 64 {
            d += 1;
            p = g.clusters[p].parent;
            hops += 1;
        }
        cl_depth.push(d);
        if d > max_cd { max_cd = d; }
    }
    for d in max_cd + 1 {
        for ci in g.clusters.len {
            let c = g.clusters[ci];
            if !c.is_cluster || !c.has_box || cl_depth[ci] != d { continue; }
            if c.style == graphviz::StrokeStyle.Invis { continue; }
            let sw = graphviz::svg_stroke_width(c.penwidth, c.style);
            let fc = if c.has_fill { c.fillcolor } else { c.color };
            cairo_set_stroke(h, sw, cairo_style_code(c.style));
            cairo_rect(
                h, c.x, c.y, c.w, c.h, if c.rounded { 8.0 } else { 0.0 },
                c.filled, fc.r, fc.g, fc.b, fc.a,
                true, c.color.r, c.color.g, c.color.b, c.color.a,
            );
            if c.label.len > 0 {
                let lbl = graphviz::pool_str(g, c.label);
                let _, lh, _ = graphviz::measure_multiline_with(
                    graphviz::pool_str(g, c.fontname), c.fontsize, c.style == graphviz::StrokeStyle.Bold, lbl, pango_measure_line,
                );
                let ty = if c.label_top { c.y + 8.0 + lh * 0.5 } else { c.y + c.h - 8.0 - lh * 0.5 };
                cairo_draw_multiline(
                    h, c.x + c.w * 0.5, ty, c.w,
                    graphviz::pool_str(g, c.fontname), c.fontsize,
                    c.style == graphviz::StrokeStyle.Bold, false, 0, c.fontcolor, lbl,
                );
            }
        }
    }

    // 2. Edges
    var exs: f64[>..] = [];
    var eys: f64[>..] = [];
    for e in g.edges {
        if e.style == graphviz::StrokeStyle.Invis || e.pts_len < 2 { continue; }
        let off = e.pts_off;
        let cnt = e.pts_len;
        let sw = graphviz::svg_stroke_width(e.penwidth, e.style);
        let draw_head = (e.dir == graphviz::EdgeDir.Forward || e.dir == graphviz::EdgeDir.Both)
            && e.arrowhead != graphviz::ArrowType.None;
        let draw_tail = (e.dir == graphviz::EdgeDir.Back || e.dir == graphviz::EdgeDir.Both)
            && e.arrowtail != graphviz::ArrowType.None;

        let hux, huy = graphviz::edge_end_tangent(g, e, true);
        let tux, tuy = graphviz::edge_end_tangent(g, e, false);
        let h_short = if draw_head { graphviz::arrow_shorten(e.arrowhead, sw) } else { 0.0 };
        let t_short = if draw_tail { graphviz::arrow_shorten(e.arrowtail, sw) } else { 0.0 };

        exs.clear();
        eys.clear();
        for k in 0..cnt {
            var px = g.pts_x[off + k];
            var py = g.pts_y[off + k];
            if k == 0 { px -= tux * t_short; py -= tuy * t_short; }
            if k == cnt - 1 { px -= hux * h_short; py -= huy * h_short; }
            exs.push(px);
            eys.push(py);
        }

        cairo_set_stroke(h, sw, cairo_style_code(e.style));
        if e.is_cubic && cnt >= 4 {
            cairo_cubics(h, exs, eys, e.color.r, e.color.g, e.color.b, e.color.a);
        } else {
            cairo_polyline(h, exs, eys, e.color.r, e.color.g, e.color.b, e.color.a);
        }

        if draw_head {
            cairo_draw_arrow(h, e.arrowhead, g.pts_x[off + cnt - 1], g.pts_y[off + cnt - 1], hux, huy, sw, e.color, g.bgcolor);
        }
        if draw_tail {
            cairo_draw_arrow(h, e.arrowtail, g.pts_x[off], g.pts_y[off], tux, tuy, sw, e.color, g.bgcolor);
        }
        if e.has_label_p && e.label.len > 0 {
            let bg = if g.bgcolor.valid { g.bgcolor } else { graphviz::color_white() };
            cairo_rect(
                h,
                e.label_x - e.label_w * 0.5 - 2.5,
                e.label_y - e.label_h * 0.5 - 1.0,
                e.label_w + 5.0,
                e.label_h + 2.0,
                3.0,
                true, bg.r, bg.g, bg.b, 0.88,
                false, 0.0, 0.0, 0.0, 0.0,
            );
            cairo_draw_multiline(
                h, e.label_x, e.label_y, e.label_w + 8.0,
                graphviz::pool_str(g, e.fontname), e.fontsize, false, false, 0,
                e.fontcolor, graphviz::pool_str(g, e.label),
            );
        }
    }

    // 3. Nodes
    var pxs: f64[>..] = [];
    var pys: f64[>..] = [];
    for n in g.nodes {
        if n.style == graphviz::StrokeStyle.Invis { continue; }
        let sw = graphviz::svg_stroke_width(n.penwidth, n.style);
        let fc = if n.has_fill { n.fillcolor } else { n.color };
        let x0 = n.x - n.w * 0.5;
        let y0 = n.y - n.h * 0.5;
        cairo_set_stroke(h, sw, cairo_style_code(n.style));

        if n.cells_len > 0 {
            let rad: f64 = if n.shape == graphviz::Shape.MRecord || n.rounded { 8.0 } else { 0.0 };
            if !n.is_html {
                cairo_rect(h, x0, y0, n.w, n.h, rad, n.filled, fc.r, fc.g, fc.b, fc.a, true, n.color.r, n.color.g, n.color.b, n.color.a);
            }
            for k in 0..n.cells_len {
                let cell = g.cells[n.cells_off + k];
                let cx0 = x0 + cell.rel_x;
                let cy0 = y0 + cell.rel_y;
                if cell.has_bg || cell.draw_border {
                    cairo_set_stroke(h, sw, 0);
                    cairo_rect(
                        h, cx0, cy0, cell.w, cell.h, 0.0,
                        cell.has_bg, cell.bg.r, cell.bg.g, cell.bg.b, cell.bg.a,
                        cell.draw_border, n.color.r, n.color.g, n.color.b, n.color.a,
                    );
                }
                if cell.text.len > 0 {
                    let fg = if cell.has_fg { cell.fg } else { n.fontcolor };
                    cairo_draw_multiline(
                        h, cx0 + cell.w * 0.5, cy0 + cell.h * 0.5, cell.w,
                        graphviz::pool_str(g, n.fontname), cell.fontsize, cell.bold, cell.italic,
                        cell.align, fg, graphviz::pool_str(g, cell.text),
                    );
                }
            }
            continue;
        }

        if n.shape == graphviz::Shape.Plaintext {
            // Text only
        } else if n.shape == graphviz::Shape.Box || n.shape == graphviz::Shape.Square {
            cairo_rect(
                h, x0, y0, n.w, n.h, if n.rounded { 8.0 } else { 0.0 },
                n.filled, fc.r, fc.g, fc.b, fc.a,
                true, n.color.r, n.color.g, n.color.b, n.color.a,
            );
        } else if n.shape == graphviz::Shape.Ellipse || n.shape == graphviz::Shape.Oval
            || n.shape == graphviz::Shape.Circle || n.shape == graphviz::Shape.DoubleCircle
            || n.shape == graphviz::Shape.Point {
            let rx = n.w * 0.5;
            let ry = n.h * 0.5;
            let pf = if n.shape == graphviz::Shape.Point { n.color } else { fc };
            let do_f = n.filled || n.shape == graphviz::Shape.Point;
            cairo_ellipse(h, n.x, n.y, rx, ry, do_f, pf.r, pf.g, pf.b, pf.a, true, n.color.r, n.color.g, n.color.b, n.color.a);
            if n.shape == graphviz::Shape.DoubleCircle && rx > 5.0 && ry > 5.0 {
                cairo_ellipse(h, n.x, n.y, rx - 4.0, ry - 4.0, false, 0.0, 0.0, 0.0, 0.0, true, n.color.r, n.color.g, n.color.b, n.color.a);
            }
        } else if n.shape == graphviz::Shape.Cylinder {
            let rx = n.w * 0.5;
            let cap_ry = if n.h * 0.14 > 9.0 { 9.0 } else { n.h * 0.14 };
            let top_y = y0 + cap_ry;
            let bot_y = y0 + n.h - cap_ry;
            cairo_ellipse(h, n.x, bot_y, rx, cap_ry, n.filled, fc.r, fc.g, fc.b, fc.a, true, n.color.r, n.color.g, n.color.b, n.color.a);
            cairo_rect(h, x0, top_y, n.w, bot_y - top_y, 0.0, n.filled, fc.r, fc.g, fc.b, fc.a, false, 0.0, 0.0, 0.0, 0.0);
            var lxs: f64[>..] = [x0, x0];
            var lys: f64[>..] = [top_y, bot_y];
            cairo_polyline(h, lxs, lys, n.color.r, n.color.g, n.color.b, n.color.a);
            var rxs: f64[>..] = [x0 + n.w, x0 + n.w];
            cairo_polyline(h, rxs, lys, n.color.r, n.color.g, n.color.b, n.color.a);
            cairo_ellipse(h, n.x, top_y, rx, cap_ry, n.filled, fc.r, fc.g, fc.b, fc.a, true, n.color.r, n.color.g, n.color.b, n.color.a);
        } else if graphviz::shape_polygon(n.shape, n.x, n.y, n.w, n.h, pxs, pys) {
            cairo_polygon(h, pxs, pys, n.filled, fc.r, fc.g, fc.b, fc.a, true, n.color.r, n.color.g, n.color.b, n.color.a);
            if n.shape == graphviz::Shape.Note {
                let dog = if n.w < n.h { n.w * 0.18 } else { n.h * 0.18 };
                let d = if dog > 12.0 { 12.0 } else if dog < 6.0 { 6.0 } else { dog };
                var fxs: f64[>..] = [x0 + n.w - d, x0 + n.w - d, x0 + n.w];
                var fys: f64[>..] = [y0, y0 + d, y0 + d];
                cairo_polyline(h, fxs, fys, n.color.r, n.color.g, n.color.b, n.color.a);
            } else if n.shape == graphviz::Shape.Component {
                let tc = if n.filled { fc } else { g.bgcolor };
                for ti in 2 {
                    let ty = y0 + n.h * (if ti == 0 { 0.22 } else { 0.62 });
                    cairo_rect(h, x0 - 6.0, ty, 12.0, 6.0, 0.0, true, tc.r, tc.g, tc.b, tc.a, true, n.color.r, n.color.g, n.color.b, n.color.a);
                }
            }
        }

        if n.shape != graphviz::Shape.Point {
            let lbl = if n.has_label { graphviz::pool_str(g, n.label) } else { graphviz::pool_str(g, n.name) };
            let cy_adj = if n.shape == graphviz::Shape.Cylinder { n.y + 4.0 } else { n.y };
            cairo_draw_multiline(
                h, n.x, cy_adj, n.w,
                graphviz::pool_str(g, n.fontname), n.fontsize,
                n.style == graphviz::StrokeStyle.Bold, false, 0, n.fontcolor, lbl,
            );
        }
    }

    // 4. Graph title
    if g.label.len > 0 {
        let lbl = graphviz::pool_str(g, g.label);
        let _, lh, _ = graphviz::measure_multiline_with(
            graphviz::pool_str(g, g.fontname), g.fontsize, false, lbl, pango_measure_line,
        );
        let ty = if g.label_top { g.graph_pad + lh * 0.5 } else { g.bb_h - g.graph_pad - lh * 0.5 };
        cairo_draw_multiline(h, g.bb_w * 0.5, ty, g.bb_w, graphviz::pool_str(g, g.fontname), g.fontsize, false, false, 0, g.fontcolor, lbl);
    }
}

fn render_png(g: const graphviz::Graph&, path: const u8[:], scale: f64) -> bool {
    let sc = if scale > 0.1 { scale } else { 2.0 };
    let bg = if g.bgcolor.valid { g.bgcolor } else { graphviz::color_white() };
    let h = cairo_begin_png(g.bb_w, g.bb_h, sc, bg.r, bg.g, bg.b, bg.a);
    if h == 0 { return false; }
    cairo_paint_graph(h, g);
    return cairo_finish_png(h, path);
}

fn render_pdf(g: const graphviz::Graph&, path: const u8[:]) -> bool {
    let bg = if g.bgcolor.valid { g.bgcolor } else { graphviz::color_white() };
    let h = cairo_begin_pdf(path, g.bb_w, g.bb_h, bg.r, bg.g, bg.b, bg.a);
    if h == 0 { return false; }
    cairo_paint_graph(h, g);
    return cairo_finish_pdf(h);
}
