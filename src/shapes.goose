// Node shape polygons, exact ray-to-shape boundary clipping, port/compass anchors, and arrowheads.
namespace graphviz;

import std;
import .color;
import .graph;
import .label;

const PI: f64 = 3.14159265358979323846;

// Generates polygon vertices (clockwise) for polygonal node shapes.
// Returns true if the shape is drawn as a polygon; false for ellipse/circle/cylinder/point.
fn shape_polygon(shape: Shape, cx: f64, cy: f64, w: f64, h: f64, xs: f64[>..]&, ys: f64[>..]&) -> bool {
    xs.clear();
    ys.clear();
    let hw = w * 0.5;
    let hh = h * 0.5;
    match shape {
        Box, Square, Record, MRecord, Plaintext => {
            xs.push(cx - hw); ys.push(cy - hh);
            xs.push(cx + hw); ys.push(cy - hh);
            xs.push(cx + hw); ys.push(cy + hh);
            xs.push(cx - hw); ys.push(cy + hh);
            return true;
        },
        Diamond => {
            xs.push(cx);      ys.push(cy - hh);
            xs.push(cx + hw); ys.push(cy);
            xs.push(cx);      ys.push(cy + hh);
            xs.push(cx - hw); ys.push(cy);
            return true;
        },
        Triangle => {
            xs.push(cx);      ys.push(cy - hh);
            xs.push(cx + hw); ys.push(cy + hh);
            xs.push(cx - hw); ys.push(cy + hh);
            return true;
        },
        InvTriangle => {
            xs.push(cx - hw); ys.push(cy - hh);
            xs.push(cx + hw); ys.push(cy - hh);
            xs.push(cx);      ys.push(cy + hh);
            return true;
        },
        Pentagon => {
            for k in 5 {
                let ang = -PI * 0.5 + k * (2.0 * PI / 5.0);
                xs.push(cx + hw * cos(ang));
                ys.push(cy + hh * sin(ang));
            }
            return true;
        },
        Hexagon => {
            let cut = hw * 0.25;
            xs.push(cx - hw + cut); ys.push(cy - hh);
            xs.push(cx + hw - cut); ys.push(cy - hh);
            xs.push(cx + hw);       ys.push(cy);
            xs.push(cx + hw - cut); ys.push(cy + hh);
            xs.push(cx - hw + cut); ys.push(cy + hh);
            xs.push(cx - hw);       ys.push(cy);
            return true;
        },
        Octagon => {
            let ox = hw * 0.41421356;
            let oy = hh * 0.41421356;
            xs.push(cx - ox); ys.push(cy - hh);
            xs.push(cx + ox); ys.push(cy - hh);
            xs.push(cx + hw); ys.push(cy - oy);
            xs.push(cx + hw); ys.push(cy + oy);
            xs.push(cx + ox); ys.push(cy + hh);
            xs.push(cx - ox); ys.push(cy + hh);
            xs.push(cx - hw); ys.push(cy + oy);
            xs.push(cx - hw); ys.push(cy - oy);
            return true;
        },
        Parallelogram => {
            let skew = hw * 0.22;
            xs.push(cx - hw + skew); ys.push(cy - hh);
            xs.push(cx + hw);        ys.push(cy - hh);
            xs.push(cx + hw - skew); ys.push(cy + hh);
            xs.push(cx - hw);        ys.push(cy + hh);
            return true;
        },
        Trapezium => {
            let inset = hw * 0.24;
            xs.push(cx - hw + inset); ys.push(cy - hh);
            xs.push(cx + hw - inset); ys.push(cy - hh);
            xs.push(cx + hw);         ys.push(cy + hh);
            xs.push(cx - hw);         ys.push(cy + hh);
            return true;
        },
        InvTrapezium => {
            let inset = hw * 0.24;
            xs.push(cx - hw);         ys.push(cy - hh);
            xs.push(cx + hw);         ys.push(cy - hh);
            xs.push(cx + hw - inset); ys.push(cy + hh);
            xs.push(cx - hw + inset); ys.push(cy + hh);
            return true;
        },
        House => {
            let roof = hh * 0.35;
            xs.push(cx);      ys.push(cy - hh);
            xs.push(cx + hw); ys.push(cy - hh + roof);
            xs.push(cx + hw); ys.push(cy + hh);
            xs.push(cx - hw); ys.push(cy + hh);
            xs.push(cx - hw); ys.push(cy - hh + roof);
            return true;
        },
        InvHouse => {
            let roof = hh * 0.35;
            xs.push(cx - hw); ys.push(cy - hh);
            xs.push(cx + hw); ys.push(cy - hh);
            xs.push(cx + hw); ys.push(cy + hh - roof);
            xs.push(cx);      ys.push(cy + hh);
            xs.push(cx - hw); ys.push(cy + hh - roof);
            return true;
        },
        Note => {
            let dog = if w < h { w * 0.18 } else { h * 0.18 };
            let d = if dog > 12.0 { 12.0 } else if dog < 6.0 { 6.0 } else { dog };
            xs.push(cx - hw);     ys.push(cy - hh);
            xs.push(cx + hw - d); ys.push(cy - hh);
            xs.push(cx + hw);     ys.push(cy - hh + d);
            xs.push(cx + hw);     ys.push(cy + hh);
            xs.push(cx - hw);     ys.push(cy + hh);
            return true;
        },
        Folder => {
            let tab_w = hw * 0.7;
            let tab_h = 7.0;
            xs.push(cx - hw);          ys.push(cy - hh);
            xs.push(cx - hw + tab_w);  ys.push(cy - hh);
            xs.push(cx - hw + tab_w + 5.0); ys.push(cy - hh + tab_h);
            xs.push(cx + hw);          ys.push(cy - hh + tab_h);
            xs.push(cx + hw);          ys.push(cy + hh);
            xs.push(cx - hw);          ys.push(cy + hh);
            return true;
        },
        Tab => {
            let tab_w = hw * 0.65;
            let tab_h = 7.0;
            xs.push(cx - hw);         ys.push(cy - hh);
            xs.push(cx - hw + tab_w); ys.push(cy - hh);
            xs.push(cx - hw + tab_w); ys.push(cy - hh + tab_h);
            xs.push(cx + hw);         ys.push(cy - hh + tab_h);
            xs.push(cx + hw);         ys.push(cy + hh);
            xs.push(cx - hw);         ys.push(cy + hh);
            return true;
        },
        Component => {
            xs.push(cx - hw); ys.push(cy - hh);
            xs.push(cx + hw); ys.push(cy - hh);
            xs.push(cx + hw); ys.push(cy + hh);
            xs.push(cx - hw); ys.push(cy + hh);
            return true;
        },
        Cds => {
            let tip = if hw * 0.35 > 16.0 { 16.0 } else { hw * 0.35 };
            xs.push(cx - hw);       ys.push(cy - hh);
            xs.push(cx + hw - tip); ys.push(cy - hh);
            xs.push(cx + hw);       ys.push(cy);
            xs.push(cx + hw - tip); ys.push(cy + hh);
            xs.push(cx - hw);       ys.push(cy + hh);
            return true;
        },
        Star => {
            for k in 10 {
                let ang = -PI * 0.5 + k * (PI / 5.0);
                let scale = if k % 2 == 0 { 1.0 } else { 0.42 };
                xs.push(cx + hw * scale * cos(ang));
                ys.push(cy + hh * scale * sin(ang));
            }
            return true;
        },
        _ => {
            return false;
        },
    }
}

// Clips the ray from rectangle center toward (fx, fy) against [rx, rx+rw] x [ry, ry+rh].
fn clip_to_rect(rx: f64, ry: f64, rw: f64, rh: f64, fx: f64, fy: f64) -> f64, f64 {
    let cx = rx + rw * 0.5;
    let cy = ry + rh * 0.5;
    let dx = fx - cx;
    let dy = fy - cy;
    let hw = rw * 0.5;
    let hh = rh * 0.5;
    if abs(dx) < 1e-6 && abs(dy) < 1e-6 { return cx, cy; }
    var t: f64 = 1e18;
    if abs(dx) > 1e-9 {
        let tx = hw / abs(dx);
        if tx < t { t = tx; }
    }
    if abs(dy) > 1e-9 {
        let ty = hh / abs(dy);
        if ty < t { t = ty; }
    }
    return cx + dx * t, cy + dy * t;
}

// Clips the ray from (cx, cy) toward (fx, fy) against an axis-aligned ellipse (rx, ry).
fn clip_to_ellipse(cx: f64, cy: f64, rx: f64, ry: f64, fx: f64, fy: f64) -> f64, f64 {
    let dx = fx - cx;
    let dy = fy - cy;
    if abs(dx) < 1e-6 && abs(dy) < 1e-6 { return cx, cy; }
    let a = if rx > 0.5 { rx } else { 0.5 };
    let b = if ry > 0.5 { ry } else { 0.5 };
    let denom = sqrt((dx / a) * (dx / a) + (dy / b) * (dy / b));
    if denom < 1e-9 { return cx, cy; }
    return cx + dx / denom, cy + dy / denom;
}

// Clips the ray from (cx, cy) toward (fx, fy) against a closed polygon.
fn clip_to_polygon(cx: f64, cy: f64, xs: const f64[:], ys: const f64[:], fx: f64, fy: f64) -> f64, f64 {
    let dx = fx - cx;
    let dy = fy - cy;
    let n = xs.len;
    if n < 3 || (abs(dx) < 1e-6 && abs(dy) < 1e-6) { return cx, cy; }
    var best_t: f64 = 1e18;
    var found = false;
    for i in n {
        let j = (i + 1) % n;
        let x1 = xs[i];
        let y1 = ys[i];
        let sx = xs[j] - x1;
        let sy = ys[j] - y1;
        // Solve (cx, cy) + t*(dx, dy) = (x1, y1) + u*(sx, sy), t >= 0, u in [0, 1]
        let det = dx * sy - dy * sx;
        if abs(det) < 1e-12 { continue; }
        let qx = x1 - cx;
        let qy = y1 - cy;
        let t = (qx * sy - qy * sx) / det;
        let u = (qx * dy - qy * dx) / det;
        if t >= 0.0 && u >= -1e-6 && u <= 1.0 + 1e-6 {
            if t < best_t {
                best_t = t;
                found = true;
            }
        }
    }
    if found {
        return cx + dx * best_t, cy + dy * best_t;
    }
    return cx, cy;
}

// Clips the ray from node `nid`'s center toward (fx, fy) against the node's exact shape.
fn clip_to_node(g: const Graph&, nid: i32, fx: f64, fy: f64) -> f64, f64 {
    let n = g.nodes[nid];
    if n.is_html || n.shape == Shape.Box || n.shape == Shape.Square || n.shape == Shape.Record
        || n.shape == Shape.MRecord || n.shape == Shape.Plaintext || n.shape == Shape.Cylinder
        || n.shape == Shape.Component {
        return clip_to_rect(n.x - n.w * 0.5, n.y - n.h * 0.5, n.w, n.h, fx, fy);
    }
    if n.shape == Shape.Ellipse || n.shape == Shape.Oval || n.shape == Shape.Circle
        || n.shape == Shape.DoubleCircle || n.shape == Shape.Point {
        return clip_to_ellipse(n.x, n.y, n.w * 0.5, n.h * 0.5, fx, fy);
    }
    var xs: f64[>..] = [];
    var ys: f64[>..] = [];
    if shape_polygon(n.shape, n.x, n.y, n.w, n.h, xs, ys) {
        return clip_to_polygon(n.x, n.y, xs, ys, fx, fy);
    }
    return clip_to_rect(n.x - n.w * 0.5, n.y - n.h * 0.5, n.w, n.h, fx, fy);
}

fn compass_point(rx: f64, ry: f64, rw: f64, rh: f64, c: Compass) -> f64, f64 {
    let cx = rx + rw * 0.5;
    let cy = ry + rh * 0.5;
    match c {
        N  => { return cx, ry; },
        NE => { return rx + rw, ry; },
        E  => { return rx + rw, cy; },
        SE => { return rx + rw, ry + rh; },
        S  => { return cx, ry + rh; },
        SW => { return rx, ry + rh; },
        W  => { return rx, cy; },
        NW => { return rx, ry; },
        _  => { return cx, cy; },
    }
}

// Resolves edge endpoint anchor on node `nid` (respecting port cells, compass points, and shape).
fn node_anchor(g: const Graph&, nid: i32, port: Span, compass: Compass, toward_x: f64, toward_y: f64) -> f64, f64 {
    let n = g.nodes[nid];
    let nx0 = n.x - n.w * 0.5;
    let ny0 = n.y - n.h * 0.5;
    if port.len > 0 {
        let pname = pool_str(g, port);
        let px, py, pw, ph, found = find_node_port(g, nid, pname);
        if found {
            // Project port anchor onto the outer node border so arrowheads are never occluded by other cells
            match compass {
                E  => { return nx0 + n.w, py; },
                W  => { return nx0, py; },
                N  => { return px, ny0; },
                S  => { return px, ny0 + n.h; },
                NE => { return nx0 + n.w, py - ph * 0.5; },
                SE => { return nx0 + n.w, py + ph * 0.5; },
                NW => { return nx0, py - ph * 0.5; },
                SW => { return nx0, py + ph * 0.5; },
                _  => {
                    // Clip ray from port center (px, py) toward (toward_x, toward_y) against outer node box
                    let dx = toward_x - px;
                    let dy = toward_y - py;
                    if abs(dx) < 1e-6 && abs(dy) < 1e-6 { return px, py; }
                    var t: f64 = 1e18;
                    if dx > 1e-9 { let tx = (nx0 + n.w - px) / dx; if tx >= 0.0 && tx < t { t = tx; } }
                    else if dx < -1e-9 { let tx = (nx0 - px) / dx; if tx >= 0.0 && tx < t { t = tx; } }
                    if dy > 1e-9 { let ty = (ny0 + n.h - py) / dy; if ty >= 0.0 && ty < t { t = ty; } }
                    else if dy < -1e-9 { let ty = (ny0 - py) / dy; if ty >= 0.0 && ty < t { t = ty; } }
                    if t < 1e17 { return px + dx * t, py + dy * t; }
                    return clip_to_rect(nx0, ny0, n.w, n.h, toward_x, toward_y);
                },
            }
        }
    }
    if compass != Compass.None {
        let tx, ty = compass_point(nx0, ny0, n.w, n.h, compass);
        if compass == Compass.C { return n.x, n.y; }
        // Project onto ellipse/polygon for non-box shapes
        return clip_to_node(g, nid, n.x + (tx - n.x) * 2.0, n.y + (ty - n.y) * 2.0);
    }
    return clip_to_node(g, nid, toward_x, toward_y);
}

// Returns the distance to shorten the edge stem before the arrowhead tip.
fn arrow_shorten(at: ArrowType, penwidth: f64) -> f64 {
    let sc = if penwidth > 1.0 { 1.0 + (penwidth - 1.0) * 0.25 } else { 1.0 };
    match at {
        None => { return 0.0; },
        Normal, ONormal, Inv => { return 9.0 * sc; },
        Vee, Crow => { return 4.5 * sc; },
        Dot, ODot => { return 7.0 * sc; },
        Diamond, ODiamond => { return 11.0 * sc; },
        Box, OBox => { return 7.5 * sc; },
        Tee => { return 2.5 * sc; },
    }
}

// Builds geometry for an arrowhead pointing from tail toward (tip_x, tip_y) along unit vector (ux, uy).
// Outputs:
//   kind: 0 = none, 1 = filled/stroked polygon (xs, ys), 2 = circle (cx, cy, rad), 3 = open polyline (xs, ys)
fn build_arrow(
    at: ArrowType,
    tip_x: f64,
    tip_y: f64,
    ux: f64,
    uy: f64,
    penwidth: f64,
    xs: f64[>..]&,
    ys: f64[>..]&,
    kind: i32&,
    filled: bool&,
    cx: f64&,
    cy: f64&,
    rad: f64&,
) {
    xs.clear();
    ys.clear();
    kind = 0;
    filled = true;
    cx = tip_x;
    cy = tip_y;
    rad = 0.0;
    if at == ArrowType.None { return; }

    let sc = if penwidth > 1.0 { 1.0 + (penwidth - 1.0) * 0.25 } else { 1.0 };
    let px = -uy; // perpendicular
    let py = ux;

    match at {
        Normal, ONormal => {
            let l = 10.0 * sc;
            let w = 3.8 * sc;
            xs.push(tip_x); ys.push(tip_y);
            xs.push(tip_x - ux * l + px * w); ys.push(tip_y - uy * l + py * w);
            xs.push(tip_x - ux * l - px * w); ys.push(tip_y - uy * l - py * w);
            kind = 1;
            filled = at == ArrowType.Normal;
        },
        Inv => {
            let l = 10.0 * sc;
            let w = 3.8 * sc;
            xs.push(tip_x - ux * l); ys.push(tip_y - uy * l);
            xs.push(tip_x + px * w); ys.push(tip_y + py * w);
            xs.push(tip_x - px * w); ys.push(tip_y - py * w);
            kind = 1;
            filled = true;
        },
        Vee => {
            let l = 10.0 * sc;
            let w = 4.6 * sc;
            xs.push(tip_x - ux * l + px * w); ys.push(tip_y - uy * l + py * w);
            xs.push(tip_x);                   ys.push(tip_y);
            xs.push(tip_x - ux * l - px * w); ys.push(tip_y - uy * l - py * w);
            kind = 3;
            filled = false;
        },
        Crow => {
            let l = 10.0 * sc;
            let w = 4.6 * sc;
            xs.push(tip_x + px * w); ys.push(tip_y + py * w);
            xs.push(tip_x - ux * l); ys.push(tip_y - uy * l);
            xs.push(tip_x - px * w); ys.push(tip_y - py * w);
            kind = 3;
            filled = false;
        },
        Tee => {
            let w = 5.5 * sc;
            let d = 2.0 * sc;
            xs.push(tip_x - ux * d + px * w); ys.push(tip_y - uy * d + py * w);
            xs.push(tip_x - ux * d - px * w); ys.push(tip_y - uy * d - py * w);
            kind = 3;
            filled = false;
        },
        Dot, ODot => {
            let r = 3.8 * sc;
            cx = tip_x - ux * r;
            cy = tip_y - uy * r;
            rad = r;
            kind = 2;
            filled = at == ArrowType.Dot;
        },
        Diamond, ODiamond => {
            let l = 12.0 * sc;
            let w = 4.5 * sc;
            xs.push(tip_x); ys.push(tip_y);
            xs.push(tip_x - ux * (l * 0.5) + px * w); ys.push(tip_y - uy * (l * 0.5) + py * w);
            xs.push(tip_x - ux * l); ys.push(tip_y - uy * l);
            xs.push(tip_x - ux * (l * 0.5) - px * w); ys.push(tip_y - uy * (l * 0.5) - py * w);
            kind = 1;
            filled = at == ArrowType.Diamond;
        },
        Box, OBox => {
            let l = 7.5 * sc;
            let w = 3.75 * sc;
            xs.push(tip_x + px * w);          ys.push(tip_y + py * w);
            xs.push(tip_x - px * w);          ys.push(tip_y - py * w);
            xs.push(tip_x - ux * l - px * w); ys.push(tip_y - uy * l - py * w);
            xs.push(tip_x - ux * l + px * w); ys.push(tip_y - uy * l + py * w);
            kind = 1;
            filled = at == ArrowType.Box;
        },
        None => {},
    }
}
