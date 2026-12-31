// Pure-Goose SVG renderer (zero C dependencies).
namespace graphviz;

import std;
import .color;
import .graph;
import .label;
import .shapes;

fn svg_push_f(out: u8[>..]&, v: f64) {
    // Format fixed-2 decimal (e.g. 123.45, stripping trailing ".00")
    var x = v;
    if x < 0.0 {
        out.push('-');
        x = -x;
    }
    let scaled = (x * 100.0 + 0.5) as! i64;
    let whole = scaled / 100;
    let frac = scaled % 100;
    var tmp: u8[..32] = [];
    if whole == 0 {
        tmp.push('0');
    } else {
        var w = whole;
        while w > 0 {
            tmp.push(('0' + (w % 10)) as! u8);
            w /= 10;
        }
        var k = tmp.len - 1;
        while k >= 0 { out.push(tmp[k]); k -= 1; }
    }
    if frac != 0 {
        out.push('.');
        out.push(('0' + (frac / 10)) as! u8);
        if frac % 10 != 0 {
            out.push(('0' + (frac % 10)) as! u8);
        }
    }
}

fn svg_push_esc(out: u8[>..]&, s: const u8[:]) {
    for c in s {
        if c == '&' { out.append("&amp;"); }
        else if c == '<' { out.append("&lt;"); }
        else if c == '>' { out.append("&gt;"); }
        else if c == '"' { out.append("&quot;"); }
        else if c == '\'' { out.append("&#39;"); }
        else { out.push(c); }
    }
}

fn svg_push_color(out: u8[>..]&, c: Color) {
    if !c.valid || c.a <= 0.001 {
        out.append("none");
        return;
    }
    format_hex_color(c, out);
}

fn svg_push_dasharray(out: u8[>..]&, st: StrokeStyle) {
    if st == StrokeStyle.Dashed {
        out.append(" stroke-dasharray=\"6,4\"");
    } else if st == StrokeStyle.Dotted {
        out.append(" stroke-dasharray=\"2,3\"");
    }
}

fn svg_stroke_width(pw: f64, st: StrokeStyle) -> f64 {
    if st == StrokeStyle.Bold {
        return if pw < 2.0 { 2.2 } else { pw * 1.5 };
    }
    return pw;
}

// Renders multiline text (splitting on \n, \l, \r, and literal newlines) centered vertically around (cx, cy).
fn svg_draw_multiline(
    out: u8[>..]&,
    cx: f64,
    cy: f64,
    box_w: f64,
    font: const u8[:],
    fontsize: f64,
    bold: bool,
    italic: bool,
    default_align: i32,
    fg: Color,
    text: const u8[:],
) {
    if text.len == 0 { return; }
    // Collect line slices and per-line alignments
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
    // Drop trailing empty line caused by trailing \l or \n
    if starts.len > 1 && starts[starts.len - 1] == ends[ends.len - 1] {
        starts.pop(); ends.pop(); aligns.pop();
    }

    let nlines = starts.len;
    let line_h = fontsize * 1.28;
    let total_h = nlines * line_h;
    let first_y = cy - total_h * 0.5 + line_h * 0.5 + fontsize * 0.34;

    let fam = if font.len > 0 { font } else { "Sans, Helvetica, Arial, sans-serif" };
    for li in nlines {
        let s = starts[li];
        let e = ends[li];
        if e <= s { continue; }
        let al = aligns[li];
        var tx = cx;
        var anchor: const u8[:] = "middle";
        if al == 1 {
            tx = cx - box_w * 0.5 + 8.0;
            anchor = "start";
        } else if al == 2 {
            tx = cx + box_w * 0.5 - 8.0;
            anchor = "end";
        }
        let ty = first_y + li * line_h;
        out.append("<text x=\""); svg_push_f(out, tx);
        out.append("\" y=\""); svg_push_f(out, ty);
        out.append("\" text-anchor=\""); out.append(anchor);
        out.append("\" font-family=\""); svg_push_esc(out, fam);
        out.append("\" font-size=\""); svg_push_f(out, fontsize);
        out.append("\" fill=\""); svg_push_color(out, fg); out.push('"');
        if bold { out.append(" font-weight=\"bold\""); }
        if italic { out.append(" font-style=\"italic\""); }
        out.push('>');
        svg_push_esc(out, text[s..e]);
        out.append("</text>\n");
    }
}

fn svg_draw_arrow(out: u8[>..]&, at: ArrowType, tip_x: f64, tip_y: f64, ux: f64, uy: f64, pw: f64, col: Color, bg: Color) {
    if at == ArrowType.None { return; }
    var xs: f64[>..] = [];
    var ys: f64[>..] = [];
    var kind: i32 = 0;
    var filled = true;
    var cx: f64 = 0.0;
    var cy: f64 = 0.0;
    var rad: f64 = 0.0;
    build_arrow(at, tip_x, tip_y, ux, uy, pw, xs, ys, kind, filled, cx, cy, rad);
    if kind == 1 && xs.len >= 3 {
        out.append("<polygon points=\"");
        for i in xs.len {
            if i > 0 { out.push(' '); }
            svg_push_f(out, xs[i]); out.push(','); svg_push_f(out, ys[i]);
        }
        out.append("\" fill=\"");
        if filled { svg_push_color(out, col); } else { svg_push_color(out, bg); }
        out.append("\" stroke=\""); svg_push_color(out, col);
        out.append("\" stroke-width=\""); svg_push_f(out, pw);
        out.append("\"/>\n");
    } else if kind == 2 && rad > 0.0 {
        out.append("<circle cx=\""); svg_push_f(out, cx);
        out.append("\" cy=\""); svg_push_f(out, cy);
        out.append("\" r=\""); svg_push_f(out, rad);
        out.append("\" fill=\"");
        if filled { svg_push_color(out, col); } else { svg_push_color(out, bg); }
        out.append("\" stroke=\""); svg_push_color(out, col);
        out.append("\" stroke-width=\""); svg_push_f(out, pw);
        out.append("\"/>\n");
    } else if kind == 3 && xs.len >= 2 {
        out.append("<polyline points=\"");
        for i in xs.len {
            if i > 0 { out.push(' '); }
            svg_push_f(out, xs[i]); out.push(','); svg_push_f(out, ys[i]);
        }
        out.append("\" fill=\"none\" stroke=\""); svg_push_color(out, col);
        out.append("\" stroke-width=\""); svg_push_f(out, pw);
        out.append("\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>\n");
    }
}

// Computes unit tangent direction (ux, uy) at the head or tail of a routed edge.
fn edge_end_tangent(g: const Graph&, e: Edge, at_head: bool) -> f64, f64 {
    let off = e.pts_off;
    let cnt = e.pts_len;
    if cnt < 2 { return 1.0, 0.0; }
    var dx: f64 = 0.0;
    var dy: f64 = 0.0;
    if at_head {
        dx = g.pts_x[off + cnt - 1] - g.pts_x[off + cnt - 2];
        dy = g.pts_y[off + cnt - 1] - g.pts_y[off + cnt - 2];
        if abs(dx) < 1e-5 && abs(dy) < 1e-5 && cnt >= 3 {
            dx = g.pts_x[off + cnt - 1] - g.pts_x[off + cnt - 3];
            dy = g.pts_y[off + cnt - 1] - g.pts_y[off + cnt - 3];
        }
    } else {
        dx = g.pts_x[off] - g.pts_x[off + 1];
        dy = g.pts_y[off] - g.pts_y[off + 1];
        if abs(dx) < 1e-5 && abs(dy) < 1e-5 && cnt >= 3 {
            dx = g.pts_x[off] - g.pts_x[off + 2];
            dy = g.pts_y[off] - g.pts_y[off + 2];
        }
    }
    let l = sqrt(dx * dx + dy * dy);
    if l < 1e-6 { return 1.0, 0.0; }
    return dx / l, dy / l;
}

fn render_svg(g: const Graph&, out: u8[>..]&) {
    out.append("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"no\"?>\n");
    out.append("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"");
    svg_push_f(out, g.bb_w); out.append("pt\" height=\"");
    svg_push_f(out, g.bb_h); out.append("pt\" viewBox=\"0 0 ");
    svg_push_f(out, g.bb_w); out.push(' '); svg_push_f(out, g.bb_h);
    out.append("\">\n");

    // 1. Background
    if g.bgcolor.valid && g.bgcolor.a > 0.001 {
        out.append("<rect width=\"100%\" height=\"100%\" fill=\"");
        svg_push_color(out, g.bgcolor);
        out.append("\"/>\n");
    }

    // 2. Clusters (shallowest to deepest)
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
            if c.style == StrokeStyle.Invis { continue; }
            let fill_c = if c.filled {
                if c.has_fill { c.fillcolor } else { c.color }
            } else {
                color_none()
            };
            let sw = svg_stroke_width(c.penwidth, c.style);
            out.append("<g class=\"cluster\">\n");
            out.append("<rect x=\""); svg_push_f(out, c.x);
            out.append("\" y=\""); svg_push_f(out, c.y);
            out.append("\" width=\""); svg_push_f(out, c.w);
            out.append("\" height=\""); svg_push_f(out, c.h);
            if c.rounded { out.append("\" rx=\"8\" ry=\"8"); }
            out.append("\" fill=\""); svg_push_color(out, fill_c);
            out.append("\" stroke=\""); svg_push_color(out, c.color);
            out.append("\" stroke-width=\""); svg_push_f(out, sw); out.push('"');
            svg_push_dasharray(out, c.style);
            out.append("/>\n");

            if c.label.len > 0 {
                let lbl = pool_str(g, c.label);
                let _, lh, _ = measure_multiline(g, pool_str(g, c.fontname), c.fontsize, c.style == StrokeStyle.Bold, lbl);
                let ty = if c.label_top { c.y + 8.0 + lh * 0.5 } else { c.y + c.h - 8.0 - lh * 0.5 };
                svg_draw_multiline(out, c.x + c.w * 0.5, ty, c.w, pool_str(g, c.fontname), c.fontsize, c.style == StrokeStyle.Bold, false, 0, c.fontcolor, lbl);
            }
            out.append("</g>\n");
        }
    }

    // 3. Edges
    for e in g.edges {
        if e.style == StrokeStyle.Invis || e.pts_len < 2 { continue; }
        let off = e.pts_off;
        let cnt = e.pts_len;
        let sw = svg_stroke_width(e.penwidth, e.style);
        let draw_head = (e.dir == EdgeDir.Forward || e.dir == EdgeDir.Both) && e.arrowhead != ArrowType.None;
        let draw_tail = (e.dir == EdgeDir.Back || e.dir == EdgeDir.Both) && e.arrowtail != ArrowType.None;

        let hux, huy = edge_end_tangent(g, e, true);
        let tux, tuy = edge_end_tangent(g, e, false);
        let h_short = if draw_head { arrow_shorten(e.arrowhead, sw) } else { 0.0 };
        let t_short = if draw_tail { arrow_shorten(e.arrowtail, sw) } else { 0.0 };

        let x_start = g.pts_x[off] - tux * t_short;
        let y_start = g.pts_y[off] - tuy * t_short;
        let x_end = g.pts_x[off + cnt - 1] - hux * h_short;
        let y_end = g.pts_y[off + cnt - 1] - huy * h_short;

        out.append("<g class=\"edge\">\n");
        out.append("<path d=\"M ");
        svg_push_f(out, x_start); out.push(','); svg_push_f(out, y_start);
        if e.is_cubic && cnt >= 4 {
            var k: i32 = 1;
            while k + 2 < cnt {
                let c1x = g.pts_x[off + k];
                let c1y = g.pts_y[off + k + 0];
                let c2x = g.pts_x[off + k + 1];
                let c2y = g.pts_y[off + k + 1];
                let px = if k + 2 == cnt - 1 { x_end } else { g.pts_x[off + k + 2] };
                let py = if k + 2 == cnt - 1 { y_end } else { g.pts_y[off + k + 2] };
                out.append(" C ");
                svg_push_f(out, c1x); out.push(','); svg_push_f(out, c1y); out.push(' ');
                svg_push_f(out, c2x); out.push(','); svg_push_f(out, c2y); out.push(' ');
                svg_push_f(out, px);  out.push(','); svg_push_f(out, py);
                k += 3;
            }
        } else {
            for k in 1..cnt {
                let px = if k == cnt - 1 { x_end } else { g.pts_x[off + k] };
                let py = if k == cnt - 1 { y_end } else { g.pts_y[off + k] };
                out.append(" L ");
                svg_push_f(out, px); out.push(','); svg_push_f(out, py);
            }
        }
        out.append("\" fill=\"none\" stroke=\""); svg_push_color(out, e.color);
        out.append("\" stroke-width=\""); svg_push_f(out, sw); out.push('"');
        svg_push_dasharray(out, e.style);
        out.append("/>\n");

        if draw_head {
            svg_draw_arrow(out, e.arrowhead, g.pts_x[off + cnt - 1], g.pts_y[off + cnt - 1], hux, huy, sw, e.color, g.bgcolor);
        }
        if draw_tail {
            svg_draw_arrow(out, e.arrowtail, g.pts_x[off], g.pts_y[off], tux, tuy, sw, e.color, g.bgcolor);
        }
        if e.has_label_p && e.label.len > 0 {
            // Subtle background pill keeps edge labels readable over lines
            let px0 = e.label_x - e.label_w * 0.5 - 2.0;
            let py0 = e.label_y - e.label_h * 0.5 - 1.0;
            out.append("<rect x=\""); svg_push_f(out, px0);
            out.append("\" y=\""); svg_push_f(out, py0);
            out.append("\" width=\""); svg_push_f(out, e.label_w + 4.0);
            out.append("\" height=\""); svg_push_f(out, e.label_h + 2.0);
            out.append("\" rx=\"3\" ry=\"3\" fill=\""); svg_push_color(out, g.bgcolor);
            out.append("\" fill-opacity=\"0.88\"/>\n");
            svg_draw_multiline(
                out, e.label_x, e.label_y, e.label_w + 8.0,
                pool_str(g, e.fontname), e.fontsize, false, false, 0,
                e.fontcolor, pool_str(g, e.label),
            );
        }
        out.append("</g>\n");
    }

    // 4. Nodes
    var pxs: f64[>..] = [];
    var pys: f64[>..] = [];
    for n in g.nodes {
        if n.style == StrokeStyle.Invis { continue; }
        let sw = svg_stroke_width(n.penwidth, n.style);
        let fill_c = if n.filled {
            if n.has_fill { n.fillcolor } else { n.color }
        } else {
            color_none()
        };
        let x0 = n.x - n.w * 0.5;
        let y0 = n.y - n.h * 0.5;

        out.append("<g class=\"node\">\n");

        if n.cells_len > 0 {
            // Structured Record / MRecord / HTML `<TABLE>` node
            let rad: f64 = if n.shape == Shape.MRecord || n.rounded { 8.0 } else { 0.0 };
            if !n.is_html {
                out.append("<rect x=\""); svg_push_f(out, x0);
                out.append("\" y=\""); svg_push_f(out, y0);
                out.append("\" width=\""); svg_push_f(out, n.w);
                out.append("\" height=\""); svg_push_f(out, n.h);
                if rad > 0.0 {
                    out.append("\" rx=\""); svg_push_f(out, rad);
                    out.append("\" ry=\""); svg_push_f(out, rad);
                }
                out.append("\" fill=\""); svg_push_color(out, fill_c);
                out.append("\" stroke=\""); svg_push_color(out, n.color);
                out.append("\" stroke-width=\""); svg_push_f(out, sw); out.push('"');
                svg_push_dasharray(out, n.style);
                out.append("/>\n");
            }
            for k in 0..n.cells_len {
                let cell = g.cells[n.cells_off + k];
                let cx0 = x0 + cell.rel_x;
                let cy0 = y0 + cell.rel_y;
                if cell.has_bg || cell.draw_border {
                    out.append("<rect x=\""); svg_push_f(out, cx0);
                    out.append("\" y=\""); svg_push_f(out, cy0);
                    out.append("\" width=\""); svg_push_f(out, cell.w);
                    out.append("\" height=\""); svg_push_f(out, cell.h);
                    out.append("\" fill=\"");
                    if cell.has_bg { svg_push_color(out, cell.bg); } else { out.append("none"); }
                    out.append("\" stroke=\"");
                    if cell.draw_border { svg_push_color(out, n.color); } else { out.append("none"); }
                    out.append("\" stroke-width=\""); svg_push_f(out, sw);
                    out.append("\"/>\n");
                }
                if cell.text.len > 0 {
                    let fg = if cell.has_fg { cell.fg } else { n.fontcolor };
                    svg_draw_multiline(
                        out, cx0 + cell.w * 0.5, cy0 + cell.h * 0.5, cell.w,
                        pool_str(g, n.fontname), cell.fontsize, cell.bold, cell.italic,
                        cell.align, fg, pool_str(g, cell.text),
                    );
                }
            }
            out.append("</g>\n");
            continue;
        }

        // Standard shapes
        if n.shape == Shape.Plaintext {
            // Text only, no border
        } else if n.shape == Shape.Box || n.shape == Shape.Square {
            out.append("<rect x=\""); svg_push_f(out, x0);
            out.append("\" y=\""); svg_push_f(out, y0);
            out.append("\" width=\""); svg_push_f(out, n.w);
            out.append("\" height=\""); svg_push_f(out, n.h);
            if n.rounded { out.append("\" rx=\"8\" ry=\"8"); }
            out.append("\" fill=\""); svg_push_color(out, fill_c);
            out.append("\" stroke=\""); svg_push_color(out, n.color);
            out.append("\" stroke-width=\""); svg_push_f(out, sw); out.push('"');
            svg_push_dasharray(out, n.style);
            out.append("/>\n");
        } else if n.shape == Shape.Ellipse || n.shape == Shape.Oval || n.shape == Shape.Circle
            || n.shape == Shape.DoubleCircle || n.shape == Shape.Point {
            let rx = n.w * 0.5;
            let ry = n.h * 0.5;
            let pfill = if n.shape == Shape.Point { n.color } else { fill_c };
            out.append("<ellipse cx=\""); svg_push_f(out, n.x);
            out.append("\" cy=\""); svg_push_f(out, n.y);
            out.append("\" rx=\""); svg_push_f(out, rx);
            out.append("\" ry=\""); svg_push_f(out, ry);
            out.append("\" fill=\""); svg_push_color(out, pfill);
            out.append("\" stroke=\""); svg_push_color(out, n.color);
            out.append("\" stroke-width=\""); svg_push_f(out, sw); out.push('"');
            svg_push_dasharray(out, n.style);
            out.append("/>\n");
            if n.shape == Shape.DoubleCircle && rx > 5.0 && ry > 5.0 {
                out.append("<ellipse cx=\""); svg_push_f(out, n.x);
                out.append("\" cy=\""); svg_push_f(out, n.y);
                out.append("\" rx=\""); svg_push_f(out, rx - 4.0);
                out.append("\" ry=\""); svg_push_f(out, ry - 4.0);
                out.append("\" fill=\"none\" stroke=\""); svg_push_color(out, n.color);
                out.append("\" stroke-width=\""); svg_push_f(out, sw);
                out.append("\"/>\n");
            }
        } else if n.shape == Shape.Cylinder {
            let rx = n.w * 0.5;
            let cap_ry = if n.h * 0.14 > 9.0 { 9.0 } else { n.h * 0.14 };
            let top_y = y0 + cap_ry;
            let bot_y = y0 + n.h - cap_ry;
            // Body path
            out.append("<path d=\"M "); svg_push_f(out, x0); out.push(','); svg_push_f(out, top_y);
            out.append(" L "); svg_push_f(out, x0); out.push(','); svg_push_f(out, bot_y);
            out.append(" A "); svg_push_f(out, rx); out.push(','); svg_push_f(out, cap_ry);
            out.append(" 0 0,0 "); svg_push_f(out, x0 + n.w); out.push(','); svg_push_f(out, bot_y);
            out.append(" L "); svg_push_f(out, x0 + n.w); out.push(','); svg_push_f(out, top_y);
            out.append(" Z\" fill=\""); svg_push_color(out, fill_c);
            out.append("\" stroke=\""); svg_push_color(out, n.color);
            out.append("\" stroke-width=\""); svg_push_f(out, sw); out.push('"');
            svg_push_dasharray(out, n.style);
            out.append("/>\n");
            // Top cap ellipse
            out.append("<ellipse cx=\""); svg_push_f(out, n.x);
            out.append("\" cy=\""); svg_push_f(out, top_y);
            out.append("\" rx=\""); svg_push_f(out, rx);
            out.append("\" ry=\""); svg_push_f(out, cap_ry);
            out.append("\" fill=\""); svg_push_color(out, fill_c);
            out.append("\" stroke=\""); svg_push_color(out, n.color);
            out.append("\" stroke-width=\""); svg_push_f(out, sw);
            out.append("\"/>\n");
        } else if shape_polygon(n.shape, n.x, n.y, n.w, n.h, pxs, pys) {
            out.append("<polygon points=\"");
            for i in pxs.len {
                if i > 0 { out.push(' '); }
                svg_push_f(out, pxs[i]); out.push(','); svg_push_f(out, pys[i]);
            }
            out.append("\" fill=\""); svg_push_color(out, fill_c);
            out.append("\" stroke=\""); svg_push_color(out, n.color);
            out.append("\" stroke-width=\""); svg_push_f(out, sw); out.push('"');
            svg_push_dasharray(out, n.style);
            out.append("/>\n");
            if n.shape == Shape.Note {
                let dog = if n.w < n.h { n.w * 0.18 } else { n.h * 0.18 };
                let d = if dog > 12.0 { 12.0 } else if dog < 6.0 { 6.0 } else { dog };
                out.append("<polyline points=\"");
                svg_push_f(out, x0 + n.w - d); out.push(','); svg_push_f(out, y0); out.push(' ');
                svg_push_f(out, x0 + n.w - d); out.push(','); svg_push_f(out, y0 + d); out.push(' ');
                svg_push_f(out, x0 + n.w); out.push(','); svg_push_f(out, y0 + d);
                out.append("\" fill=\"none\" stroke=\""); svg_push_color(out, n.color);
                out.append("\" stroke-width=\""); svg_push_f(out, sw);
                out.append("\"/>\n");
            } else if n.shape == Shape.Component {
                // Two UML component tabs on left border
                for ti in 2 {
                    let ty = y0 + n.h * (if ti == 0 { 0.22 } else { 0.62 });
                    out.append("<rect x=\""); svg_push_f(out, x0 - 6.0);
                    out.append("\" y=\""); svg_push_f(out, ty);
                    out.append("\" width=\"12\" height=\"6\" fill=\""); svg_push_color(out, if n.filled { fill_c } else { g.bgcolor });
                    out.append("\" stroke=\""); svg_push_color(out, n.color);
                    out.append("\" stroke-width=\""); svg_push_f(out, sw);
                    out.append("\"/>\n");
                }
            }
        }

        // Draw node text label (unless shape is Point)
        if n.shape != Shape.Point {
            let lbl = if n.has_label { pool_str(g, n.label) } else { pool_str(g, n.name) };
            let cy_adj = if n.shape == Shape.Cylinder { n.y + 4.0 } else { n.y };
            svg_draw_multiline(
                out, n.x, cy_adj, n.w,
                pool_str(g, n.fontname), n.fontsize, n.style == StrokeStyle.Bold, false,
                0, n.fontcolor, lbl,
            );
        }
        out.append("</g>\n");
    }

    // 5. Graph title label
    if g.label.len > 0 {
        let lbl = pool_str(g, g.label);
        let _, lh, _ = measure_multiline(g, pool_str(g, g.fontname), g.fontsize, false, lbl);
        let ty = if g.label_top { g.graph_pad + lh * 0.5 } else { g.bb_h - g.graph_pad - lh * 0.5 };
        svg_draw_multiline(out, g.bb_w * 0.5, ty, g.bb_w, pool_str(g, g.fontname), g.fontsize, false, false, 0, g.fontcolor, lbl);
    }

    out.append("</svg>\n");
}
