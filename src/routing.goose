// Shared edge spline routing, self-loops, multi-edge fanout, lhead/ltail clipping, and bounds normalization.
namespace graphviz;

import std;
import .color;
import .graph;
import .label;
import .shapes;

// Evaluates a cubic Bezier B(t) for t in [0, 1].
fn cubic_eval(p0: f64, p1: f64, p2: f64, p3: f64, t: f64) -> f64 {
    let u = 1.0 - t;
    return u * u * u * p0 + 3.0 * u * u * t * p1 + 3.0 * u * t * t * p2 + t * t * t * p3;
}

// Evaluates derivative B'(t) of a cubic Bezier.
fn cubic_deriv(p0: f64, p1: f64, p2: f64, p3: f64, t: f64) -> f64 {
    let u = 1.0 - t;
    return 3.0 * u * u * (p1 - p0) + 6.0 * u * t * (p2 - p1) + 3.0 * t * t * (p3 - p2);
}

// Converts a polyline of N >= 2 waypoints into a smooth sequence of cubic Bezier control points
// (3*(N-1) + 1 points: P0, C1, C2, P1, C3, C4, P2, ...).
fn polyline_to_cubics(wx: const f64[:], wy: const f64[:], out_x: f64[>..]&, out_y: f64[>..]&) {
    let n = wx.len;
    if n < 2 { return; }
    out_x.push(wx[0]);
    out_y.push(wy[0]);
    if n == 2 {
        let dx = wx[1] - wx[0];
        let dy = wy[1] - wy[0];
        out_x.push(wx[0] + dx / 3.0);
        out_y.push(wy[0] + dy / 3.0);
        out_x.push(wx[0] + dx * (2.0 / 3.0));
        out_y.push(wy[0] + dy * (2.0 / 3.0));
        out_x.push(wx[1]);
        out_y.push(wy[1]);
        return;
    }
    // Catmull-Rom to Bezier conversion (tension = 0.5 => scale 1/6)
    let alpha = 1.0 / 6.0;
    for i in n - 1 {
        let p0x = if i > 0 { wx[i - 1] } else { wx[0] - (wx[1] - wx[0]) };
        let p0y = if i > 0 { wy[i - 1] } else { wy[0] - (wy[1] - wy[0]) };
        let p1x = wx[i];
        let p1y = wy[i];
        let p2x = wx[i + 1];
        let p2y = wy[i + 1];
        let p3x = if i + 2 < n { wx[i + 2] } else { wx[n - 1] + (wx[n - 1] - wx[n - 2]) };
        let p3y = if i + 2 < n { wy[i + 2] } else { wy[n - 1] + (wy[n - 1] - wy[n - 2]) };

        let c1x = p1x + (p2x - p0x) * alpha;
        let c1y = p1y + (p2y - p0y) * alpha;
        let c2x = p2x - (p3x - p1x) * alpha;
        let c2y = p2y - (p3y - p1y) * alpha;

        out_x.push(c1x); out_y.push(c1y);
        out_x.push(c2x); out_y.push(c2y);
        out_x.push(p2x); out_y.push(p2y);
    }
}

// Builds a self-loop cubic Bezier curve exiting and re-entering node `u`:
// on the top side for horizontal layouts (`LR`/`RL`), or on the right side for vertical layouts (`TB`/`BT`).
fn route_self_loop(g: Graph&, ei: i32, multi_idx: i32) {
    let u = g.edges[ei].src;
    let n = g.nodes[u];
    let rx = n.w * 0.5;
    let ry = n.h * 0.5;
    let is_horiz = g.rankdir == RankDir.LR || g.rankdir == RankDir.RL;

    var sx: f64 = 0.0;
    var sy: f64 = 0.0;
    var ex: f64 = 0.0;
    var ey: f64 = 0.0;
    var c1x: f64 = 0.0;
    var c1y: f64 = 0.0;
    var c2x: f64 = 0.0;
    var c2y: f64 = 0.0;

    if is_horiz {
        let loop_h = 28.0 + multi_idx * 18.0;
        let loop_w = if rx * 0.45 > 14.0 { rx * 0.45 } else { 14.0 };
        let loop_w2 = loop_w + multi_idx * 6.0;
        sx, sy = clip_to_node(g, u, n.x - rx * 0.35, n.y - ry - 10.0);
        ex, ey = clip_to_node(g, u, n.x + rx * 0.35, n.y - ry - 10.0);
        c1x = n.x - loop_w2 - 8.0;
        c1y = n.y - ry - loop_h;
        c2x = n.x + loop_w2 + 8.0;
        c2y = n.y - ry - loop_h;
    } else {
        let loop_w = 28.0 + multi_idx * 18.0;
        let loop_h = if ry * 0.65 > 12.0 { ry * 0.65 } else { 12.0 };
        let loop_h2 = loop_h + multi_idx * 6.0;
        sx, sy = clip_to_node(g, u, n.x + rx + 10.0, n.y - ry * 0.35);
        ex, ey = clip_to_node(g, u, n.x + rx + 10.0, n.y + ry * 0.35);
        c1x = n.x + rx + loop_w;
        c1y = n.y - loop_h2 - 8.0;
        c2x = n.x + rx + loop_w;
        c2y = n.y + loop_h2 + 8.0;
    }

    let off = g.pts_x.len as! i32;
    g.pts_x.push(sx);  g.pts_y.push(sy);
    g.pts_x.push(c1x); g.pts_y.push(c1y);
    g.pts_x.push(c2x); g.pts_y.push(c2y);
    g.pts_x.push(ex);  g.pts_y.push(ey);
    g.edges[ei].pts_off = off;
    g.edges[ei].pts_len = 4;
    g.edges[ei].is_cubic = true;

    if g.edges[ei].label.len > 0 {
        let lw, lh, _ = measure_multiline(g, pool_str(g, g.edges[ei].fontname), g.edges[ei].fontsize, false, pool_str(g, g.edges[ei].label));
        let mx = cubic_eval(sx, c1x, c2x, ex, 0.5);
        let my = cubic_eval(sy, c1y, c2y, ey, 0.5);
        if is_horiz {
            g.edges[ei].label_x = mx;
            g.edges[ei].label_y = my - lh * 0.65 - 4.0;
        } else {
            g.edges[ei].label_x = mx + lw * 0.5 + 6.0;
            g.edges[ei].label_y = my;
        }
        g.edges[ei].label_w = lw;
        g.edges[ei].label_h = lh;
        g.edges[ei].has_label_p = true;
    }
}

// Computes bottom-up bounding boxes for all clusters (`is_cluster == true`).
fn compute_cluster_boxes(g: Graph&) {
    let nc = g.clusters.len;
    if nc == 0 { return; }
    var depth: i32[>..] = [];
    var max_d: i32 = 0;
    for i in nc {
        var d: i32 = 0;
        var p = g.clusters[i].parent;
        var hops: i32 = 0;
        while p >= 0 && hops < 64 {
            d += 1;
            p = g.clusters[p].parent;
            hops += 1;
        }
        depth.push(d);
        if d > max_d { max_d = d; }
        g.clusters[i].has_box = false;
    }

    var cur_d = max_d;
    while cur_d >= 0 {
        for ci in nc {
            if depth[ci] != cur_d || !g.clusters[ci].is_cluster { continue; }
            var min_x: f64 = 1e18;
            var min_y: f64 = 1e18;
            var max_x: f64 = -1e18;
            var max_y: f64 = -1e18;
            var any = false;

            // Include direct member nodes
            for nid in g.nodes.len {
                if g.nodes[nid].cluster == (ci as! i32) {
                    let nx0 = g.nodes[nid].x - g.nodes[nid].w * 0.5;
                    let nx1 = g.nodes[nid].x + g.nodes[nid].w * 0.5;
                    let ny0 = g.nodes[nid].y - g.nodes[nid].h * 0.5;
                    let ny1 = g.nodes[nid].y + g.nodes[nid].h * 0.5;
                    if nx0 < min_x { min_x = nx0; }
                    if nx1 > max_x { max_x = nx1; }
                    if ny0 < min_y { min_y = ny0; }
                    if ny1 > max_y { max_y = ny1; }
                    any = true;
                }
            }
            // Include child cluster boxes
            for cj in nc {
                if g.clusters[cj].parent == (ci as! i32) && g.clusters[cj].has_box {
                    let cx0 = g.clusters[cj].x;
                    let cy0 = g.clusters[cj].y;
                    let cx1 = cx0 + g.clusters[cj].w;
                    let cy1 = cy0 + g.clusters[cj].h;
                    if cx0 < min_x { min_x = cx0; }
                    if cx1 > max_x { max_x = cx1; }
                    if cy0 < min_y { min_y = cy0; }
                    if cy1 > max_y { max_y = cy1; }
                    any = true;
                }
            }
            if !any { continue; }

            let pad_x = 16.0;
            let pad_y = 14.0;
            var top_extra: f64 = 0.0;
            var bot_extra: f64 = 0.0;
            var min_label_w: f64 = 0.0;
            if g.clusters[ci].label.len > 0 {
                let lw, lh, _ = measure_multiline(
                    g,
                    pool_str(g, g.clusters[ci].fontname),
                    g.clusters[ci].fontsize,
                    g.clusters[ci].style == StrokeStyle.Bold,
                    pool_str(g, g.clusters[ci].label),
                );
                min_label_w = lw + pad_x * 2.0;
                if g.clusters[ci].label_top {
                    top_extra = lh + 12.0;
                } else {
                    bot_extra = lh + 12.0;
                }
            }
            var bx = min_x - pad_x;
            var by = min_y - pad_y - top_extra;
            var bw = (max_x - min_x) + pad_x * 2.0;
            let bh = (max_y - min_y) + pad_y * 2.0 + top_extra + bot_extra;
            if bw < min_label_w {
                let diff = min_label_w - bw;
                bx -= diff * 0.5;
                bw = min_label_w;
            }
            g.clusters[ci].x = bx;
            g.clusters[ci].y = by;
            g.clusters[ci].w = bw;
            g.clusters[ci].h = bh;
            g.clusters[ci].has_box = true;
        }
        cur_d -= 1;
    }
}

// Routes a single edge from its raw intermediate waypoints (in screen coords, excluding endpoints).
// Handles port/compass anchoring, compound lhead/ltail clipping, parallel fanout, spline/ortho/line modes, and edge label placement.
fn route_single_edge(
    g: Graph&,
    ei: i32,
    mid_x: const f64[:],
    mid_y: const f64[:],
    fan_offset: f64,
) {
    let u = g.edges[ei].src;
    let v = g.edges[ei].dst;
    if u < 0 || v < 0 { return; }
    if g.splines == SplineMode.None {
        g.edges[ei].pts_off = 0;
        g.edges[ei].pts_len = 0;
        return;
    }

    let ux = g.nodes[u].x;
    let uy = g.nodes[u].y;
    let vx = g.nodes[v].x;
    let vy = g.nodes[v].y;

    // Build full waypoint polyline: [src_anchor, ...mids..., dst_anchor]
    var wx: f64[>..] = [];
    var wy: f64[>..] = [];

    let first_tx = if mid_x.len > 0 { mid_x[0] } else { vx };
    let first_ty = if mid_y.len > 0 { mid_y[0] } else { vy };
    let last_tx  = if mid_x.len > 0 { mid_x[mid_x.len - 1] } else { ux };
    let last_ty  = if mid_y.len > 0 { mid_y[mid_y.len - 1] } else { uy };

    // Apply lateral fanout to straight/direct edges if parallel edges share (u, v)
    var sx: f64 = 0.0;
    var sy: f64 = 0.0;
    var ex: f64 = 0.0;
    var ey: f64 = 0.0;

    if g.edges[ei].ltail >= 0 && g.clusters[g.edges[ei].ltail].has_box {
        let c = g.clusters[g.edges[ei].ltail];
        sx, sy = clip_to_rect(c.x, c.y, c.w, c.h, first_tx, first_ty);
    } else {
        sx, sy = node_anchor(g, u, g.edges[ei].src_port, g.edges[ei].src_compass, first_tx, first_ty);
    }

    if g.edges[ei].lhead >= 0 && g.clusters[g.edges[ei].lhead].has_box {
        let c = g.clusters[g.edges[ei].lhead];
        ex, ey = clip_to_rect(c.x, c.y, c.w, c.h, last_tx, last_ty);
    } else {
        ex, ey = node_anchor(g, v, g.edges[ei].dst_port, g.edges[ei].dst_compass, last_tx, last_ty);
    }

    wx.push(sx);
    wy.push(sy);
    if mid_x.len > 0 {
        for i in mid_x.len {
            // Apply subtle fan offset perpendicular to overall direction if parallel
            var mx = mid_x[i];
            var my = mid_y[i];
            if abs(fan_offset) > 0.1 {
                let ddx = ex - sx;
                let ddy = ey - sy;
                let dl = sqrt(ddx * ddx + ddy * ddy);
                if dl > 1e-6 {
                    mx += (-ddy / dl) * fan_offset;
                    my += (ddx / dl) * fan_offset;
                }
            }
            wx.push(mx);
            wy.push(my);
        }
    } else if abs(fan_offset) > 0.1 {
        let ddx = ex - sx;
        let ddy = ey - sy;
        let dl = sqrt(ddx * ddx + ddy * ddy);
        if dl > 1e-6 {
            let px = -ddy / dl;
            let py = ddx / dl;
            wx.push((sx + ex) * 0.5 + px * fan_offset);
            wy.push((sy + ey) * 0.5 + py * fan_offset);
        }
    }
    wx.push(ex);
    wy.push(ey);

    // Emit points according to spline mode
    let off = g.pts_x.len as! i32;
    if g.splines == SplineMode.Ortho {
        // Orthogonal routing: axis-aligned dogleg steps between waypoints
        g.pts_x.push(wx[0]); g.pts_y.push(wy[0]);
        for i in wx.len - 1 {
            let x0 = wx[i];
            let y0 = wy[i];
            let x1 = wx[i + 1];
            let y1 = wy[i + 1];
            if abs(x1 - x0) > 1.0 && abs(y1 - y0) > 1.0 {
                if g.rankdir == RankDir.LR || g.rankdir == RankDir.RL {
                    let xm = (x0 + x1) * 0.5;
                    g.pts_x.push(xm); g.pts_y.push(y0);
                    g.pts_x.push(xm); g.pts_y.push(y1);
                } else {
                    let ym = (y0 + y1) * 0.5;
                    g.pts_x.push(x0); g.pts_y.push(ym);
                    g.pts_x.push(x1); g.pts_y.push(ym);
                }
            }
            g.pts_x.push(x1); g.pts_y.push(y1);
        }
        g.edges[ei].is_cubic = false;
    } else if g.splines == SplineMode.Line || g.splines == SplineMode.Polyline {
        for i in wx.len {
            g.pts_x.push(wx[i]);
            g.pts_y.push(wy[i]);
        }
        g.edges[ei].is_cubic = false;
    } else {
        // Smooth cubic Bezier splines (`Spline` or `Curved`)
        polyline_to_cubics(wx, wy, g.pts_x, g.pts_y);
        g.edges[ei].is_cubic = true;
    }
    let cnt = (g.pts_x.len as! i32) - off;
    g.edges[ei].pts_off = off;
    g.edges[ei].pts_len = cnt;

    // Place edge label at geometric midpoint of the routed curve
    if g.edges[ei].label.len > 0 && cnt >= 2 {
        let lw, lh, _ = measure_multiline(
            g,
            pool_str(g, g.edges[ei].fontname),
            g.edges[ei].fontsize,
            false,
            pool_str(g, g.edges[ei].label),
        );
        var mx: f64 = 0.0;
        var my: f64 = 0.0;
        var tx: f64 = 0.0;
        var ty: f64 = 1.0;
        if g.edges[ei].is_cubic && cnt >= 4 {
            let nseg = (cnt - 1) / 3;
            let mid_seg = nseg / 2;
            let b = off + mid_seg * 3;
            let t = if nseg % 2 == 1 { 0.5 } else { 0.0 };
            mx = cubic_eval(g.pts_x[b], g.pts_x[b + 1], g.pts_x[b + 2], g.pts_x[b + 3], t);
            my = cubic_eval(g.pts_y[b], g.pts_y[b + 1], g.pts_y[b + 2], g.pts_y[b + 3], t);
            tx = cubic_deriv(g.pts_x[b], g.pts_x[b + 1], g.pts_x[b + 2], g.pts_x[b + 3], t);
            ty = cubic_deriv(g.pts_y[b], g.pts_y[b + 1], g.pts_y[b + 2], g.pts_y[b + 3], t);
        } else {
            let mid = off + cnt / 2;
            mx = (g.pts_x[mid - 1] + g.pts_x[mid]) * 0.5;
            my = (g.pts_y[mid - 1] + g.pts_y[mid]) * 0.5;
            tx = g.pts_x[mid] - g.pts_x[mid - 1];
            ty = g.pts_y[mid] - g.pts_y[mid - 1];
        }
        let tl = sqrt(tx * tx + ty * ty);
        var ox: f64 = 0.0;
        var oy: f64 = -lh * 0.6;
        if tl > 1e-6 {
            // Place label cleanly centered on the edge (with subtle normal offset on mostly-horizontal edges)
            let nx = -ty / tl;
            let ny = tx / tl;
            if abs(tx) > abs(ty) * 1.4 {
                // Mostly horizontal edge: sit neatly just above the curve
                ox = 0.0;
                oy = -(lh * 0.55 + 4.0);
            } else {
                // Diagonal or vertical edge: sit centered directly on the curve (with clean background pill!)
                ox = nx * 2.0;
                oy = ny * 2.0;
            }
        }
        g.edges[ei].label_x = mx + ox;
        g.edges[ei].label_y = my + oy;
        g.edges[ei].label_w = lw;
        g.edges[ei].label_h = lh;
        g.edges[ei].has_label_p = true;
    }
}

// Computes parallel-edge fanout offsets for every edge in `g` so multi-edges don't overlap.
fn compute_parallel_offsets(g: const Graph&, out_fan: f64[>..]&, out_self_idx: i32[>..]&) {
    out_fan.clear();
    out_self_idx.clear();
    let ne = g.edges.len;
    for _ in ne {
        out_fan.push(0.0);
        out_self_idx.push(0);
    }
    var seen: bool[>..] = [];
    for _ in ne { seen.push(false); }

    for i in ne {
        if seen[i] { continue; }
        let u = g.edges[i].src;
        let v = g.edges[i].dst;
        if u < 0 || v < 0 { continue; }
        var grp: i32[>..] = [];
        for j in i..ne {
            if seen[j] { continue; }
            let a = g.edges[j].src;
            let b = g.edges[j].dst;
            if (a == u && b == v) || (a == v && b == u) {
                seen[j] = true;
                grp.push(j as! i32);
            }
        }
        if u == v {
            for k in grp.len {
                out_self_idx[grp[k]] = k as! i32;
            }
        } else if grp.len > 1 {
            let step = 18.0;
            let mid = (grp.len - 1) * 0.5;
            for k in grp.len {
                let ei = grp[k];
                var off = (k - mid) * step;
                // Flip sign for reverse-direction edges so fanout stays symmetric in screen space
                if g.edges[ei].src != u { off = -off; }
                out_fan[ei] = off;
            }
        }
    }
}

// Routes straight/curved edges for non-Sugiyama engines (neato, sfdp, twopi, circo).
fn route_direct_edges(g: Graph&) {
    g.pts_x.clear();
    g.pts_y.clear();
    var fans: f64[>..] = [];
    var self_idx: i32[>..] = [];
    compute_parallel_offsets(g, fans, self_idx);
    var empty_x: f64[>..] = [];
    var empty_y: f64[>..] = [];
    for ei in g.edges.len {
        if g.edges[ei].src == g.edges[ei].dst {
            route_self_loop(g, ei as! i32, self_idx[ei]);
        } else {
            route_single_edge(g, ei as! i32, empty_x, empty_y, fans[ei]);
        }
    }
}

// Shifts all coordinates so the diagram fits inside [0, bb_w] x [0, bb_h] with `graph_pad` margin
// and room for an optional top/bottom graph title label.
fn normalize_graph_bounds(g: Graph&) {
    var min_x: f64 = 1e18;
    var min_y: f64 = 1e18;
    var max_x: f64 = -1e18;
    var max_y: f64 = -1e18;
    var any = false;

    for n in g.nodes {
        let x0 = n.x - n.w * 0.5;
        let x1 = n.x + n.w * 0.5;
        let y0 = n.y - n.h * 0.5;
        let y1 = n.y + n.h * 0.5;
        if x0 < min_x { min_x = x0; }
        if x1 > max_x { max_x = x1; }
        if y0 < min_y { min_y = y0; }
        if y1 > max_y { max_y = y1; }
        any = true;
    }
    for c in g.clusters {
        if !c.has_box { continue; }
        if c.x < min_x { min_x = c.x; }
        if c.x + c.w > max_x { max_x = c.x + c.w; }
        if c.y < min_y { min_y = c.y; }
        if c.y + c.h > max_y { max_y = c.y + c.h; }
        any = true;
    }
    for i in g.pts_x.len {
        let px = g.pts_x[i];
        let py = g.pts_y[i];
        if px < min_x { min_x = px; }
        if px > max_x { max_x = px; }
        if py < min_y { min_y = py; }
        if py > max_y { max_y = py; }
        any = true;
    }
    for e in g.edges {
        if !e.has_label_p { continue; }
        let lx0 = e.label_x - e.label_w * 0.5;
        let lx1 = e.label_x + e.label_w * 0.5;
        let ly0 = e.label_y - e.label_h * 0.5;
        let ly1 = e.label_y + e.label_h * 0.5;
        if lx0 < min_x { min_x = lx0; }
        if lx1 > max_x { max_x = lx1; }
        if ly0 < min_y { min_y = ly0; }
        if ly1 > max_y { max_y = ly1; }
    }

    if !any {
        g.bb_w = 100.0;
        g.bb_h = 100.0;
        return;
    }

    var title_w: f64 = 0.0;
    var title_h: f64 = 0.0;
    if g.label.len > 0 {
        let tw, th, _ = measure_multiline(g, pool_str(g, g.fontname), g.fontsize, false, pool_str(g, g.label));
        title_w = tw;
        title_h = th + 12.0;
    }

    let gpad = g.graph_pad;
    let top_title = if g.label.len > 0 && g.label_top { title_h } else { 0.0 };
    let bot_title = if g.label.len > 0 && !g.label_top { title_h } else { 0.0 };

    var content_w = max_x - min_x;
    var extra_x: f64 = 0.0;
    if title_w > content_w {
        extra_x = (title_w - content_w) * 0.5;
        content_w = title_w;
    }
    let dx = gpad + extra_x - min_x;
    let dy = gpad + top_title - min_y;

    for i in g.nodes.len {
        g.nodes[i].x += dx;
        g.nodes[i].y += dy;
    }
    for i in g.clusters.len {
        if g.clusters[i].has_box {
            g.clusters[i].x += dx;
            g.clusters[i].y += dy;
        }
    }
    for i in g.pts_x.len {
        g.pts_x[i] += dx;
        g.pts_y[i] += dy;
    }
    for i in g.edges.len {
        if g.edges[i].has_label_p {
            g.edges[i].label_x += dx;
            g.edges[i].label_y += dy;
        }
    }

    g.bb_w = content_w + gpad * 2.0;
    g.bb_h = (max_y - min_y) + gpad * 2.0 + top_title + bot_title;
}
