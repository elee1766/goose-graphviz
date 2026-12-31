// Force-directed layout engines:
//   - `neato`: Gansner-Koren-North Stress Majorization (parallelized via `par for`)
//   - `sfdp`:  Barnes-Hut Quadtree spring-electrical layout (parallel force evaluation via `par for`)
namespace graphviz;

import std;
import .color;
import .graph;
import .label;
import .shapes;
import .routing;

// Deterministic initial placement on a golden-angle spiral so layouts are reproducible.
fn init_spiral_positions(nv: i32, scale: f64, x: f64[>..]&, y: f64[>..]&) {
    x.clear();
    y.clear();
    let golden = 2.39996322972865332;
    for i in nv {
        let r = scale * sqrt(i + 1.0);
        let a = i * golden;
        x.push(r * cos(a));
        y.push(r * sin(a));
    }
}

// Gentle iterative overlap removal so node boxes never collide.
fn remove_node_overlaps(g: Graph&, x: f64[>..]&, y: f64[>..]&, pad_gap: f64) {
    let nv = g.nodes.len as! i32;
    if nv <= 1 { return; }
    let max_iters: i32 = if nv <= 300 { 40 } else { 15 };
    for _ in max_iters {
        var any = false;
        for i in nv {
            let wi = g.nodes[i].w * 0.5 + pad_gap * 0.5;
            let hi = g.nodes[i].h * 0.5 + pad_gap * 0.5;
            for j in i + 1..nv {
                let wj = g.nodes[j].w * 0.5 + pad_gap * 0.5;
                let hj = g.nodes[j].h * 0.5 + pad_gap * 0.5;
                let dx = x[j] - x[i];
                let dy = y[j] - y[i];
                let ox = (wi + wj) - abs(dx);
                let oy = (hi + hj) - abs(dy);
                if ox > 0.0 && oy > 0.0 {
                    any = true;
                    if ox < oy {
                        let push = ox * 0.52;
                        let sgn = if dx >= 0.0 { 1.0 } else { -1.0 };
                        x[i] -= sgn * push;
                        x[j] += sgn * push;
                    } else {
                        let push = oy * 0.52;
                        let sgn = if dy >= 0.0 { 1.0 } else { -1.0 };
                        y[i] -= sgn * push;
                        y[j] += sgn * push;
                    }
                }
            }
        }
        if !any { break; }
    }
}

// ============================================================================
// Barnes-Hut Quadtree (`sfdp`)
// ============================================================================

struct QuadNode {
    cx:    f64 = 0.0, // cell center
    cy:    f64 = 0.0,
    half:  f64 = 0.0, // half side length
    com_x: f64 = 0.0, // center of mass
    com_y: f64 = 0.0,
    mass:  f64 = 0.0,
    body:  i32 = -1,  // >=0 if leaf with single body; -2 if internal; -1 if empty
    c0:    i32 = -1,  // NW
    c1:    i32 = -1,  // NE
    c2:    i32 = -1,  // SW
    c3:    i32 = -1,  // SE
}

inline fn quad_child_idx(qn: QuadNode, px: f64, py: f64) -> i32 {
    let east = px >= qn.cx;
    let south = py >= qn.cy;
    if !south && !east { return 0; }
    if !south && east  { return 1; }
    if south  && !east { return 2; }
    return 3;
}

inline fn quad_get_child(qn: QuadNode, q: i32) -> i32 {
    if q == 0 { return qn.c0; }
    if q == 1 { return qn.c1; }
    if q == 2 { return qn.c2; }
    return qn.c3;
}

inline fn quad_set_child(qt: QuadNode[>..]&, nid: i32, q: i32, cid: i32) {
    if q == 0 { qt[nid].c0 = cid; }
    else if q == 1 { qt[nid].c1 = cid; }
    else if q == 2 { qt[nid].c2 = cid; }
    else { qt[nid].c3 = cid; }
}

fn quad_alloc_child(qt: QuadNode[>..]&, nid: i32, q: i32) -> i32 {
    let p = qt[nid];
    let nh = p.half * 0.5;
    let dx = if q == 1 || q == 3 { nh } else { -nh };
    let dy = if q == 2 || q == 3 { nh } else { -nh };
    let cid = qt.len as! i32;
    qt.push(QuadNode { cx: p.cx + dx, cy: p.cy + dy, half: nh, .. });
    quad_set_child(qt, nid, q, cid);
    return cid;
}

fn quad_insert(qt: QuadNode[>..]&, x: const f64[:], y: const f64[:], body: i32) {
    let px = x[body];
    let py = y[body];
    var cur: i32 = 0;
    for _ in 36 {
        let b = qt[cur].body;
        if b == -1 {
            qt[cur].body = body;
            qt[cur].com_x = px;
            qt[cur].com_y = py;
            qt[cur].mass = 1.0;
            return;
        }
        // Update running mass / center of mass
        let m = qt[cur].mass;
        let nm = m + 1.0;
        qt[cur].com_x = (qt[cur].com_x * m + px) / nm;
        qt[cur].com_y = (qt[cur].com_y * m + py) / nm;
        qt[cur].mass = nm;

        if b >= 0 {
            // Leaf -> subdivide and push existing body down one level
            let old = b;
            qt[cur].body = -2;
            let q_old = quad_child_idx(qt[cur], x[old], y[old]);
            var c_old = quad_get_child(qt[cur], q_old);
            if c_old < 0 { c_old = quad_alloc_child(qt, cur, q_old); }
            qt[c_old].body = old;
            qt[c_old].com_x = x[old];
            qt[c_old].com_y = y[old];
            qt[c_old].mass = 1.0;
        }
        let q_new = quad_child_idx(qt[cur], px, py);
        var c_new = quad_get_child(qt[cur], q_new);
        if c_new < 0 { c_new = quad_alloc_child(qt, cur, q_new); }
        cur = c_new;
    }
}

// Stackless Barnes-Hut repulsive force evaluation for node `i` (safe inside `par for`).
fn bh_repulsion_one(
    qt: const QuadNode[:],
    i: i32,
    px: f64,
    py: f64,
    k2: f64,
    theta2: f64,
) -> f64, f64 {
    var fx: f64 = 0.0;
    var fy: f64 = 0.0;
    var stk: i32[..64] = [];
    stk.push(0);
    while stk.len > 0 {
        let nid = stk[stk.len - 1];
        stk.pop();
        let qn = qt[nid];
        if qn.mass <= 0.0 { continue; }
        if qn.body == i { continue; }
        let dx = px - qn.com_x;
        let dy = py - qn.com_y;
        let dist2 = dx * dx + dy * dy + 1.0;
        let size = qn.half * 2.0;
        if qn.body >= 0 || (size * size) < theta2 * dist2 {
            // Repulsive force: C * K^2 / d (vector * C * K^2 / d^2)
            let mag = (k2 * qn.mass) / dist2;
            fx += dx * mag;
            fy += dy * mag;
        } else {
            if qn.c0 >= 0 && stk.len < 64 { stk.push(qn.c0); }
            if qn.c1 >= 0 && stk.len < 64 { stk.push(qn.c1); }
            if qn.c2 >= 0 && stk.len < 64 { stk.push(qn.c2); }
            if qn.c3 >= 0 && stk.len < 64 { stk.push(qn.c3); }
        }
    }
    return fx, fy;
}

fn layout_sfdp(g: Graph&) {
    let nv = g.nodes.len as! i32;
    if nv == 0 {
        g.bb_w = 100.0;
        g.bb_h = 100.0;
        return;
    }
    if nv == 1 {
        g.nodes[0].x = 0.0;
        g.nodes[0].y = 0.0;
        compute_cluster_boxes(g);
        route_direct_edges(g);
        normalize_graph_bounds(g);
        return;
    }

    // Ideal spring length K based on average node size
    var avg_diag: f64 = 0.0;
    for n in g.nodes { avg_diag += sqrt(n.w * n.w + n.h * n.h); }
    avg_diag /= nv;
    let k_len = if avg_diag * 1.45 > 78.0 { avg_diag * 1.45 } else { 78.0 };
    let k2 = k_len * k_len;
    let theta2 = 0.75 * 0.75;

    var x: f64[>..] = [];
    var y: f64[>..] = [];
    init_spiral_positions(nv, k_len * 0.65, x, y);

    var fx: f64[>..] = [];
    var fy: f64[>..] = [];
    for _ in nv { fx.push(0.0); fy.push(0.0); }

    let iters: i32 = if nv <= 200 { 160 } else if nv <= 1000 { 110 } else { 70 };
    var step = k_len * 0.9;
    var prev_energy: f64 = 1e30;
    var progress: i32 = 0;

    var qt: QuadNode[>..] = [];

    for _ in iters {
        // Compute bounding square for quadtree
        var min_x = x[0];
        var max_x = x[0];
        var min_y = y[0];
        var max_y = y[0];
        for i in 1..nv {
            if x[i] < min_x { min_x = x[i]; }
            if x[i] > max_x { max_x = x[i]; }
            if y[i] < min_y { min_y = y[i]; }
            if y[i] > max_y { max_y = y[i]; }
        }
        let span_x = max_x - min_x;
        let span_y = max_y - min_y;
        let half = (if span_x > span_y { span_x } else { span_y }) * 0.5 + 16.0;
        let rcx = (min_x + max_x) * 0.5;
        let rcy = (min_y + max_y) * 0.5;

        qt.clear();
        qt.push(QuadNode { cx: rcx, cy: rcy, half: half, .. });
        for i in nv {
            quad_insert(qt, x, y, i);
        }

        // Parallel Barnes-Hut repulsive force evaluation
        let qt_view: const QuadNode[:] = qt;
        let x_view: const f64[:] = x;
        let y_view: const f64[:] = y;
        let fx_mut: f64[:] = fx;
        let fy_mut: f64[:] = fy;

        if nv >= 64 {
            par for i in 0..nv {
                let rfx, rfy = bh_repulsion_one(qt_view, i, x_view[i], y_view[i], k2, theta2);
                // Mild gravity toward origin keeps disconnected components compact
                fx_mut[i] = rfx - x_view[i] * 0.08;
                fy_mut[i] = rfy - y_view[i] * 0.08;
            }
        } else {
            for i in nv {
                let rfx, rfy = bh_repulsion_one(qt_view, i, x_view[i], y_view[i], k2, theta2);
                fx_mut[i] = rfx - x_view[i] * 0.08;
                fy_mut[i] = rfy - y_view[i] * 0.08;
            }
        }

        // Attractive spring forces along edges
        for e in g.edges {
            if e.src < 0 || e.dst < 0 || e.src == e.dst { continue; }
            let u = e.src;
            let v = e.dst;
            let dx = x[v] - x[u];
            let dy = y[v] - y[u];
            let d = sqrt(dx * dx + dy * dy + 1e-4);
            let w = if e.weight > 0.1 { e.weight } else { 1.0 };
            let mag = (d / k_len) * w;
            let ax = dx * mag;
            let ay = dy * mag;
            fx[u] += ax;
            fy[u] += ay;
            fx[v] -= ax;
            fy[v] -= ay;
        }

        // Apply capped displacement & track total energy
        var energy: f64 = 0.0;
        var max_disp: f64 = 0.0;
        for i in nv {
            let fmag = sqrt(fx[i] * fx[i] + fy[i] * fy[i]);
            energy += fmag * fmag;
            if fmag > 1e-6 {
                let disp = if fmag < step { fmag } else { step };
                let dx = (fx[i] / fmag) * disp;
                let dy = (fy[i] / fmag) * disp;
                x[i] += dx;
                y[i] += dy;
                if disp > max_disp { max_disp = disp; }
            }
        }

        // Adaptive step control (Hu 2005)
        if energy < prev_energy {
            progress += 1;
            if progress >= 5 {
                progress = 0;
                step *= 1.08;
            }
        } else {
            progress = 0;
            step *= 0.88;
        }
        prev_energy = energy;
        if max_disp < 0.08 || step < 0.05 { break; }
    }

    remove_node_overlaps(g, x, y, g.nodesep);

    for i in nv {
        g.nodes[i].x = x[i];
        g.nodes[i].y = y[i];
    }
    compute_cluster_boxes(g);
    route_direct_edges(g);
    normalize_graph_bounds(g);
}

// ============================================================================
// Stress Majorization (`neato`)
// ============================================================================

fn stress_step_one(
    i: i32,
    nv: i32,
    dist: const f64[:],
    x_cur: const f64[:],
    y_cur: const f64[:],
) -> f64, f64 {
    let row = (i as i64) * nv;
    let xi = x_cur[i];
    let yi = y_cur[i];
    var sum_w: f64 = 0.0;
    var num_x: f64 = 0.0;
    var num_y: f64 = 0.0;
    for j in nv {
        if j == i { continue; }
        let d = dist[row + j];
        let w = 1.0 / (d * d);
        sum_w += w;
        let dx = xi - x_cur[j];
        let dy = yi - y_cur[j];
        let cur_d = sqrt(dx * dx + dy * dy);
        if cur_d > 1e-4 {
            let s = w * d / cur_d;
            num_x += w * x_cur[j] + s * dx;
            num_y += w * y_cur[j] + s * dy;
        } else {
            num_x += w * x_cur[j];
            num_y += w * y_cur[j];
        }
    }
    if sum_w <= 1e-12 { return xi, yi; }
    return num_x / sum_w, num_y / sum_w;
}

fn layout_neato(g: Graph&) {
    let nv = g.nodes.len as! i32;
    if nv == 0 {
        g.bb_w = 100.0;
        g.bb_h = 100.0;
        return;
    }
    if nv == 1 {
        g.nodes[0].x = 0.0;
        g.nodes[0].y = 0.0;
        compute_cluster_boxes(g);
        route_direct_edges(g);
        normalize_graph_bounds(g);
        return;
    }
    // For very large graphs, seamlessly use O(N log N) Barnes-Hut sfdp
    if nv > 550 {
        layout_sfdp(g);
        return;
    }

    // Build undirected adjacency list for all-pairs shortest path BFS
    var deg: i32[>..] = [];
    for _ in nv { deg.push(0); }
    for e in g.edges {
        if e.src < 0 || e.dst < 0 || e.src == e.dst { continue; }
        deg[e.src] += 1;
        deg[e.dst] += 1;
    }
    var off: i32[>..] = [];
    off.push(0);
    for i in nv { off.push(off[i] + deg[i]); }
    var adj: i32[>..] = [];
    for _ in off[nv] { adj.push(0); }
    var fill: i32[>..] = [];
    for i in nv { fill.push(off[i]); }
    for e in g.edges {
        if e.src < 0 || e.dst < 0 || e.src == e.dst { continue; }
        adj[fill[e.src]] = e.dst; fill[e.src] += 1;
        adj[fill[e.dst]] = e.src; fill[e.dst] += 1;
    }

    var avg_diag: f64 = 0.0;
    for n in g.nodes { avg_diag += sqrt(n.w * n.w + n.h * n.h); }
    avg_diag /= nv;
    let edge_len = if avg_diag * 1.4 > 84.0 { avg_diag * 1.4 } else { 84.0 };

    // All-pairs shortest-path hops via BFS
    let n64: i64 = nv;
    var hops: i32[>..] = [];
    for _ in n64 * n64 { hops.push(-1); }
    var q: i32[>..] = [];
    for _ in nv { q.push(0); }

    var max_hop: i32 = 1;
    for s in nv {
        let base = s * n64;
        hops[base + s] = 0;
        var qh: i32 = 0;
        var qt: i32 = 0;
        q[qt] = s; qt += 1;
        while qh < qt {
            let u = q[qh]; qh += 1;
            let du = hops[base + u];
            for k in off[u]..off[u + 1] {
                let v = adj[k];
                if hops[base + v] < 0 {
                    hops[base + v] = du + 1;
                    if du + 1 > max_hop { max_hop = du + 1; }
                    q[qt] = v; qt += 1;
                }
            }
        }
    }

    let disconnected_d = (max_hop + 2) * edge_len;
    var dist: f64[>..] = [];
    for idx in n64 * n64 {
        let h = hops[idx];
        dist.push(if h > 0 { h * edge_len } else if h == 0 { 0.0 } else { disconnected_d });
    }

    var x: f64[>..] = [];
    var y: f64[>..] = [];
    init_spiral_positions(nv, edge_len * 0.7, x, y);
    var nx: f64[>..] = [];
    var ny: f64[>..] = [];
    for _ in nv { nx.push(0.0); ny.push(0.0); }

    let dist_view: const f64[:] = dist;
    for _ in 80 {
        let xc: const f64[:] = x;
        let yc: const f64[:] = y;
        let x_out: f64[:] = nx;
        let y_out: f64[:] = ny;
        if nv >= 32 {
            par for i in 0..nv {
                let rx, ry = stress_step_one(i, nv, dist_view, xc, yc);
                x_out[i] = rx;
                y_out[i] = ry;
            }
        } else {
            for i in nv {
                let rx, ry = stress_step_one(i, nv, dist_view, xc, yc);
                x_out[i] = rx;
                y_out[i] = ry;
            }
        }
        var max_move: f64 = 0.0;
        for i in nv {
            let d = sqrt((nx[i] - x[i]) * (nx[i] - x[i]) + (ny[i] - y[i]) * (ny[i] - y[i]));
            if d > max_move { max_move = d; }
            x[i] = nx[i];
            y[i] = ny[i];
        }
        if max_move < 0.05 { break; }
    }

    remove_node_overlaps(g, x, y, g.nodesep);

    for i in nv {
        g.nodes[i].x = x[i];
        g.nodes[i].y = y[i];
    }
    compute_cluster_boxes(g);
    route_direct_edges(g);
    normalize_graph_bounds(g);
}
