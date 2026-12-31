// Sugiyama hierarchical layout engine (`dot`):
// 1. Cycle breaking (DFS back-edge reversal with rank=same supernodes)
// 2. Optimal ranking (topological longest-path + cut-value tightening + min/max/source/sink)
// 3. Virtual/dummy nodes for multi-rank edges
// 4. Crossing minimization (weighted median/barycenter sweeps + adjacent transpose + cluster contiguity)
// 5. Brandes-Kopf X-coordinate assignment + cluster-aware spacing + Y-rank placement
// 6. RankDir transform (TB/BT/LR/RL), cluster bounding boxes, and cubic/ortho spline routing.
namespace graphviz;

import std;
import .color;
import .graph;
import .label;
import .shapes;
import .routing;

// Union-find helpers for rank=same collapsing.
fn uf_find(parent: i32[>..]&, x: i32) -> i32 {
    var r = x;
    while parent[r] != r { r = parent[r]; }
    var c = x;
    while parent[c] != r {
        let nxt = parent[c];
        parent[c] = r;
        c = nxt;
    }
    return r;
}

fn uf_union(parent: i32[>..]&, a: i32, b: i32) {
    let ra = uf_find(parent, a);
    let rb = uf_find(parent, b);
    if ra != rb { parent[rb] = ra; }
}

// Top-level cluster id for a node (or -1 if not in any visible cluster).
fn root_cluster_of(g: const Graph&, cid: i32) -> i32 {
    var c = cid;
    var best: i32 = -1;
    var hops: i32 = 0;
    while c >= 0 && hops < 64 {
        if g.clusters[c].is_cluster { best = c; }
        c = g.clusters[c].parent;
        hops += 1;
    }
    return best;
}

// Counts edge crossings between two adjacent layers using inversion count on target positions.
fn count_layer_crossings(
    upper: const i32[:],
    adj_off: const i32[:],
    adj_to: const i32[:],
    pos: const i32[:],
    lower_len: i32,
) -> i64 {
    if upper.len <= 1 || lower_len <= 1 { return 0; }
    // Collect target positions in order of upper layer, sorted ascending within each upper node
    var targets: i32[>..] = [];
    for u in upper {
        let st = adj_off[u];
        let en = adj_off[u + 1];
        let base = targets.len;
        for k in st..en {
            targets.push(pos[adj_to[k]]);
        }
        // Insertion sort small neighbor list of node u
        for i in base + 1..targets.len {
            let key = targets[i];
            var j = i - 1;
            while j >= base && targets[j] > key {
                targets[j + 1] = targets[j];
                j -= 1;
            }
            targets[j + 1] = key;
        }
    }
    // Fenwick tree inversion count over [0..lower_len-1]
    var bit: i64[>..] = [];
    for _ in lower_len + 2 { bit.push(0); }
    var cross: i64 = 0;
    var total_seen: i64 = 0;
    for t in targets {
        // Count already-inserted elements strictly greater than t
        var idx = t + 1;
        var le: i64 = 0;
        while idx > 0 {
            le += bit[idx];
            idx -= idx & (-idx);
        }
        cross += total_seen - le;
        var u = t + 1;
        while u <= lower_len + 1 {
            bit[u] += 1;
            u += u & (-u);
        }
        total_seen += 1;
    }
    return cross;
}

// Counts crossings between a specific adjacent pair (u, v) in `layer` against neighbors in an adjacent layer.
fn pair_crossings(
    u: i32,
    v: i32,
    adj_off: const i32[:],
    adj_to: const i32[:],
    pos: const i32[:],
) -> i64 {
    var c: i64 = 0;
    let us = adj_off[u];
    let ue = adj_off[u + 1];
    let vs = adj_off[v];
    let ve = adj_off[v + 1];
    for i in us..ue {
        let pu = pos[adj_to[i]];
        for j in vs..ve {
            if pu > pos[adj_to[j]] { c += 1; }
        }
    }
    return c;
}

// Brandes-Kopf single-direction alignment + block compaction.
// dir_down: true = align to upper neighbors, false = align to lower neighbors.
// dir_left: true = sweep left-to-right, false = sweep right-to-left.
fn bk_layout_one(
    layers_off: const i32[:],
    layers_v: const i32[:],
    num_ranks: i32,
    total_v: i32,
    lw: const f64[:],
    v_cluster: const i32[:],
    pos: const i32[:],
    nbr_off: const i32[:],
    nbr_to: const i32[:],
    is_dummy: const bool[:],
    nodesep: f64,
    dir_down: bool,
    dir_left: bool,
    out_x: f64[>..]&,
) {
    out_x.clear();
    var root: i32[>..] = [];
    var align: i32[>..] = [];
    var sink: i32[>..] = [];
    var shift: f64[>..] = [];
    var x: f64[>..] = [];
    var placed: bool[>..] = [];
    for v in total_v {
        root.push(v);
        align.push(v);
        sink.push(v);
        shift.push(1e18);
        x.push(0.0);
        placed.push(false);
    }

    // 1. Vertical alignment
    var ri: i32 = if dir_down { 1 } else { num_ranks - 2 };
    let r_step: i32 = if dir_down { 1 } else { -1 };
    while (dir_down && ri < num_ranks) || (!dir_down && ri >= 0) {
        let st = layers_off[ri];
        let en = layers_off[ri + 1];
        let cnt = en - st;
        var r_bound: i32 = if dir_left { -1 } else { 1000000000 };
        var k: i32 = if dir_left { 0 } else { cnt - 1 };
        let k_step: i32 = if dir_left { 1 } else { -1 };

        while (dir_left && k < cnt) || (!dir_left && k >= 0) {
            let v = layers_v[st + k];
            let ns = nbr_off[v];
            let ne = nbr_off[v + 1];
            let deg = ne - ns;
            if deg > 0 {
                // Collect and sort neighbor positions
                var nbs: i32[>..] = [];
                for j in ns..ne { nbs.push(nbr_to[j]); }
                for a in 1..nbs.len {
                    let kv = nbs[a];
                    let kp = pos[kv];
                    var b = a - 1;
                    while b >= 0 && pos[nbs[b]] > kp {
                        nbs[b + 1] = nbs[b];
                        b -= 1;
                    }
                    nbs[b + 1] = kv;
                }
                let d = nbs.len as! i32;
                var m0 = (d - 1) / 2;
                var m1 = d / 2;
                if !dir_left {
                    let tmp = m0; m0 = m1; m1 = tmp;
                }
                var tried: i32 = 0;
                while tried < 2 {
                    let m = if tried == 0 { m0 } else { m1 };
                    tried += 1;
                    if tried == 2 && m1 == m0 { break; }
                    let u = nbs[m];
                    if align[v] != v { break; }
                    let up = pos[u];
                    let ok_order = if dir_left { r_bound < up } else { r_bound > up };
                    // Prefer keeping inner dummy-to-dummy chains straight, and avoid cross-cluster snapping
                    let same_cl = v_cluster[u] == v_cluster[v] || is_dummy[u] || is_dummy[v];
                    if ok_order && same_cl {
                        align[u] = v;
                        root[v] = root[u];
                        align[v] = root[v];
                        r_bound = up;
                        break;
                    }
                }
            }
            k += k_step;
        }
        ri += r_step;
    }

    // Build rank & predecessor-in-layer lookup for horizontal compaction
    var pred_in_layer: i32[>..] = [];
    for _ in total_v { pred_in_layer.push(-1); }
    for r in num_ranks {
        let st = layers_off[r];
        let en = layers_off[r + 1];
        if dir_left {
            for j in st + 1..en {
                pred_in_layer[layers_v[j]] = layers_v[j - 1];
            }
        } else {
            var j = en - 2;
            while j >= st {
                pred_in_layer[layers_v[j]] = layers_v[j + 1];
                j -= 1;
            }
        }
    }

    // Iterative block placement (topological order via explicit stack to avoid deep recursion)
    var in_stack: bool[>..] = [];
    for _ in total_v { in_stack.push(false); }

    for v0 in total_v {
        let rv = root[v0];
        if placed[rv] { continue; }
        var stk: i32[>..] = [];
        var stk_phase: i32[>..] = [];
        stk.push(rv);
        stk_phase.push(0);

        while stk.len > 0 {
            let top = stk.len - 1;
            let b = stk[top];
            if placed[b] {
                stk.pop();
                stk_phase.pop();
                continue;
            }
            if stk_phase[top] == 0 {
                stk_phase[top] = 1;
                in_stack[b] = true;
                // Push all unplaced predecessor blocks first
                var w = b;
                var hops: i32 = 0;
                while hops <= num_ranks + 2 {
                    let p = pred_in_layer[w];
                    if p >= 0 {
                        let u = root[p];
                        if !placed[u] && !in_stack[u] {
                            stk.push(u);
                            stk_phase.push(0);
                        }
                    }
                    w = align[w];
                    if w == b { break; }
                    hops += 1;
                }
            } else {
                stk.pop();
                stk_phase.pop();
                in_stack[b] = false;
                x[b] = 0.0;
                var w = b;
                var hops: i32 = 0;
                while hops <= num_ranks + 2 {
                    let p = pred_in_layer[w];
                    if p >= 0 {
                        let u = root[p];
                        if placed[u] {
                            let cl_extra = if v_cluster[p] != v_cluster[w] { 24.0 } else { 0.0 };
                            let sep = (lw[p] + lw[w]) * 0.5 + nodesep + cl_extra;
                            if sink[b] == b { sink[b] = sink[u]; }
                            if sink[b] != sink[u] {
                                let cand = x[b] - x[u] - sep;
                                if cand < shift[sink[u]] { shift[sink[u]] = cand; }
                            } else {
                                let cand = x[u] + sep;
                                if cand > x[b] { x[b] = cand; }
                            }
                        }
                    }
                    w = align[w];
                    if w == b { break; }
                    hops += 1;
                }
                placed[b] = true;
            }
        }
    }

    // Apply class shifts and mirror for right-to-left sweep
    for v in total_v {
        var xv = x[root[v]];
        let s = shift[sink[root[v]]];
        if s < 1e17 { xv += s; }
        if !dir_left { xv = -xv; }
        out_x.push(xv);
    }
}

fn layout_dot(g: Graph&) {
    let nv = g.nodes.len as! i32;
    if nv == 0 {
        g.bb_w = 100.0;
        g.bb_h = 100.0;
        return;
    }

    let is_horiz = g.rankdir == RankDir.LR || g.rankdir == RankDir.RL;
    // Working node dimensions in canonical TB orientation
    var node_lw: f64[>..] = [];
    var node_lh: f64[>..] = [];
    for n in g.nodes {
        if is_horiz {
            node_lw.push(n.h);
            node_lh.push(n.w);
        } else {
            node_lw.push(n.w);
            node_lh.push(n.h);
        }
    }

    // -------------------------------------------------------------------------
    // Step 1: Collapse rank=same groups via Union-Find
    // -------------------------------------------------------------------------
    var uf_p: i32[>..] = [];
    for i in nv { uf_p.push(i); }
    for i in nv {
        if g.nodes[i].rank_kind == RankConstraint.Same && g.nodes[i].rank_group >= 0 {
            let grp = g.nodes[i].rank_group;
            for j in i + 1..nv {
                if g.nodes[j].rank_kind == RankConstraint.Same && g.nodes[j].rank_group == grp {
                    uf_union(uf_p, i, j);
                }
            }
        }
    }
    var rep_id: i32[>..] = [];
    var rep_map: i32[>..] = [];
    for _ in nv { rep_map.push(-1); }
    var n_reps: i32 = 0;
    for i in nv {
        let r = uf_find(uf_p, i);
        if rep_map[r] < 0 {
            rep_map[r] = n_reps;
            n_reps += 1;
        }
        rep_id.push(rep_map[r]);
    }

    // -------------------------------------------------------------------------
    // Step 2: Cycle breaking (DFS on supernode graph)
    // -------------------------------------------------------------------------
    let ne = g.edges.len as! i32;
    var e_active: bool[>..] = [];
    var e_rev: bool[>..] = [];
    for ei in ne {
        let e = g.edges[ei];
        let active = e.constraint && e.src >= 0 && e.dst >= 0 && rep_id[e.src] != rep_id[e.dst];
        e_active.push(active);
        e_rev.push(false);
    }

    // Build adjacency list on supernodes for DFS
    var deg_out: i32[>..] = [];
    var deg_in: i32[>..] = [];
    for _ in n_reps { deg_out.push(0); deg_in.push(0); }
    for ei in ne {
        if !e_active[ei] { continue; }
        deg_out[rep_id[g.edges[ei].src]] += 1;
        deg_in[rep_id[g.edges[ei].dst]] += 1;
    }
    var s_off: i32[>..] = [];
    s_off.push(0);
    for r in n_reps { s_off.push(s_off[r] + deg_out[r]); }
    var s_edge: i32[>..] = [];
    for _ in s_off[n_reps] { s_edge.push(0); }
    var cur_fill: i32[>..] = [];
    for r in n_reps { cur_fill.push(s_off[r]); }
    for ei in ne {
        if !e_active[ei] { continue; }
        let u = rep_id[g.edges[ei].src];
        s_edge[cur_fill[u]] = ei;
        cur_fill[u] += 1;
    }

    // Iterative DFS with 3 colors: 0=unvisited, 1=on-stack, 2=done
    var vis: i32[>..] = [];
    for _ in n_reps { vis.push(0); }
    // Visit sources (in-degree 0) first for cleaner DAG orientation
    for pass in 2 {
        for start in n_reps {
            if vis[start] != 0 { continue; }
            if pass == 0 && deg_in[start] > 0 { continue; }
            var stk_v: i32[>..] = [];
            var stk_i: i32[>..] = [];
            stk_v.push(start);
            stk_i.push(s_off[start]);
            vis[start] = 1;
            while stk_v.len > 0 {
                let top = stk_v.len - 1;
                let u = stk_v[top];
                let idx = stk_i[top];
                if idx >= s_off[u + 1] {
                    vis[u] = 2;
                    stk_v.pop();
                    stk_i.pop();
                    continue;
                }
                stk_i[top] = idx + 1;
                let ei = s_edge[idx];
                let v = rep_id[g.edges[ei].dst];
                if vis[v] == 1 {
                    e_rev[ei] = true;
                } else if vis[v] == 0 {
                    vis[v] = 1;
                    stk_v.push(v);
                    stk_i.push(s_off[v]);
                }
            }
        }
    }

    // -------------------------------------------------------------------------
    // Step 3: Optimal Ranking (Longest-Path + Iterative Cut-Value Tightening)
    // -------------------------------------------------------------------------
    var r_in_deg: i32[>..] = [];
    var r_out_deg: i32[>..] = [];
    for _ in n_reps { r_in_deg.push(0); r_out_deg.push(0); }
    for ei in ne {
        if !e_active[ei] { continue; }
        let u = if e_rev[ei] { rep_id[g.edges[ei].dst] } else { rep_id[g.edges[ei].src] };
        let v = if e_rev[ei] { rep_id[g.edges[ei].src] } else { rep_id[g.edges[ei].dst] };
        r_out_deg[u] += 1;
        r_in_deg[v] += 1;
    }

    var dag_out_off: i32[>..] = [];
    var dag_in_off: i32[>..] = [];
    dag_out_off.push(0);
    dag_in_off.push(0);
    for r in n_reps {
        dag_out_off.push(dag_out_off[r] + r_out_deg[r]);
        dag_in_off.push(dag_in_off[r] + r_in_deg[r]);
    }
    var dag_out_e: i32[>..] = [];
    var dag_in_e: i32[>..] = [];
    for _ in dag_out_off[n_reps] { dag_out_e.push(0); }
    for _ in dag_in_off[n_reps] { dag_in_e.push(0); }
    var fo: i32[>..] = [];
    var fi: i32[>..] = [];
    for r in n_reps { fo.push(dag_out_off[r]); fi.push(dag_in_off[r]); }
    for ei in ne {
        if !e_active[ei] { continue; }
        let u = if e_rev[ei] { rep_id[g.edges[ei].dst] } else { rep_id[g.edges[ei].src] };
        let v = if e_rev[ei] { rep_id[g.edges[ei].src] } else { rep_id[g.edges[ei].dst] };
        dag_out_e[fo[u]] = ei; fo[u] += 1;
        dag_in_e[fi[v]] = ei;  fi[v] += 1;
    }

    // Kahn topological longest-path initial ranking
    var rem_in: i32[>..] = [];
    var rep_rank: i32[>..] = [];
    var q: i32[>..] = [];
    for r in n_reps {
        rem_in.push(r_in_deg[r]);
        rep_rank.push(0);
        if r_in_deg[r] == 0 { q.push(r); }
    }
    var qh: i64 = 0;
    while qh < q.len {
        let u = q[qh];
        qh += 1;
        for k in dag_out_off[u]..dag_out_off[u + 1] {
            let ei = dag_out_e[k];
            let v = if e_rev[ei] { rep_id[g.edges[ei].src] } else { rep_id[g.edges[ei].dst] };
            let ml = if g.edges[ei].minlen > 0 { g.edges[ei].minlen } else { 1 };
            if rep_rank[u] + ml > rep_rank[v] {
                rep_rank[v] = rep_rank[u] + ml;
            }
            rem_in[v] -= 1;
            if rem_in[v] == 0 { q.push(v); }
        }
    }

    // Iterative slack tightening: pull nodes toward the weighted median of neighbors
    // while strictly preserving rank[v] - rank[u] >= minlen
    for _ in 32 {
        var moved = false;
        for u in n_reps {
            var lo: i32 = -1000000;
            var hi: i32 = 1000000;
            var w_in: f64 = 0.0;
            var w_out: f64 = 0.0;
            for k in dag_in_off[u]..dag_in_off[u + 1] {
                let ei = dag_in_e[k];
                let p = if e_rev[ei] { rep_id[g.edges[ei].dst] } else { rep_id[g.edges[ei].src] };
                let ml = if g.edges[ei].minlen > 0 { g.edges[ei].minlen } else { 1 };
                if rep_rank[p] + ml > lo { lo = rep_rank[p] + ml; }
                w_in += g.edges[ei].weight;
            }
            for k in dag_out_off[u]..dag_out_off[u + 1] {
                let ei = dag_out_e[k];
                let c = if e_rev[ei] { rep_id[g.edges[ei].src] } else { rep_id[g.edges[ei].dst] };
                let ml = if g.edges[ei].minlen > 0 { g.edges[ei].minlen } else { 1 };
                if rep_rank[c] - ml < hi { hi = rep_rank[c] - ml; }
                w_out += g.edges[ei].weight;
            }
            if lo < -500000 && hi > 500000 { continue; }
            if lo < -500000 { lo = 0; }
            if hi > 500000 { hi = rep_rank[u]; }
            if hi < lo { continue; }
            var target = rep_rank[u];
            if w_out > w_in + 1e-6 && hi > target {
                target = hi;
            } else if w_in > w_out + 1e-6 && lo < target {
                target = lo;
            }
            if target != rep_rank[u] {
                rep_rank[u] = target;
                moved = true;
            }
        }
        if !moved { break; }
    }

    // Apply rank=min/source/max/sink constraints
    var min_r: i32 = 1000000;
    var max_r: i32 = -1000000;
    for r in n_reps {
        if rep_rank[r] < min_r { min_r = rep_rank[r]; }
        if rep_rank[r] > max_r { max_r = rep_rank[r]; }
    }
    for r in n_reps { rep_rank[r] -= min_r; }
    max_r -= min_r;

    for i in nv {
        let rk = g.nodes[i].rank_kind;
        let r = rep_id[i];
        if rk == RankConstraint.Min || rk == RankConstraint.Source {
            rep_rank[r] = 0;
        } else if rk == RankConstraint.Max || rk == RankConstraint.Sink {
            rep_rank[r] = max_r;
        }
    }
    // Re-normalize in case ranks shifted
    min_r = 1000000;
    max_r = -1000000;
    for r in n_reps {
        if rep_rank[r] < min_r { min_r = rep_rank[r]; }
        if rep_rank[r] > max_r { max_r = rep_rank[r]; }
    }
    for r in n_reps { rep_rank[r] -= min_r; }
    max_r -= min_r;
    let num_ranks = max_r + 1;

    for i in nv { g.nodes[i].rank = rep_rank[rep_id[i]]; }

    // -------------------------------------------------------------------------
    // Step 4: Insert Virtual (Dummy) Nodes for Long Edges
    // -------------------------------------------------------------------------
    var v_rank: i32[>..] = [];
    var v_lw: f64[>..] = [];
    var v_lh: f64[>..] = [];
    var v_cluster: i32[>..] = [];
    var is_dummy: bool[>..] = [];

    for i in nv {
        v_rank.push(g.nodes[i].rank);
        v_lw.push(node_lw[i]);
        v_lh.push(node_lh[i]);
        v_cluster.push(root_cluster_of(g, g.nodes[i].cluster));
        is_dummy.push(false);
    }

    // Track dummy chains per edge (in original edge direction: src -> dst)
    var edge_d_off: i32[>..] = [];
    var edge_d_len: i32[>..] = [];
    var edge_d_rev: bool[>..] = []; // true if edge goes upward in rank (rank[src] > rank[dst])
    var edge_dummies: i32[>..] = [];

    // Layered graph edges (strictly rank[a] + 1 == rank[b])
    var lg_u: i32[>..] = [];
    var lg_v: i32[>..] = [];

    for ei in ne {
        let u0 = g.edges[ei].src;
        let v0 = g.edges[ei].dst;
        edge_d_off.push(edge_dummies.len as! i32);
        edge_d_len.push(0);
        edge_d_rev.push(false);
        if u0 < 0 || v0 < 0 || u0 == v0 { continue; }
        let ru0 = g.nodes[u0].rank;
        let rv0 = g.nodes[v0].rank;
        if ru0 == rv0 { continue; }

        let go_up = ru0 > rv0;
        let top_v = if go_up { v0 } else { u0 };
        let bot_v = if go_up { u0 } else { v0 };
        let r_top = if go_up { rv0 } else { ru0 };
        let r_bot = if go_up { ru0 } else { rv0 };
        edge_d_rev[ei] = go_up;

        let span = r_bot - r_top;
        if span == 1 {
            lg_u.push(top_v);
            lg_v.push(bot_v);
        } else {
            let shared_cl = if v_cluster[top_v] == v_cluster[bot_v] { v_cluster[top_v] } else { -1 };
            var prev = top_v;
            for step in 1..span {
                let d_id = v_rank.len as! i32;
                v_rank.push(r_top + step);
                v_lw.push(12.0);
                v_lh.push(4.0);
                v_cluster.push(shared_cl);
                is_dummy.push(true);
                edge_dummies.push(d_id);
                lg_u.push(prev);
                lg_v.push(d_id);
                prev = d_id;
            }
            lg_u.push(prev);
            lg_v.push(bot_v);
            edge_d_len[ei] = span - 1;
        }
    }

    let total_v = v_rank.len as! i32;

    // Build upward and downward adjacency lists for layered graph
    var down_deg: i32[>..] = [];
    var up_deg: i32[>..] = [];
    for _ in total_v { down_deg.push(0); up_deg.push(0); }
    for k in lg_u.len {
        down_deg[lg_u[k]] += 1;
        up_deg[lg_v[k]] += 1;
    }
    var down_off: i32[>..] = [];
    var up_off: i32[>..] = [];
    down_off.push(0);
    up_off.push(0);
    for v in total_v {
        down_off.push(down_off[v] + down_deg[v]);
        up_off.push(up_off[v] + up_deg[v]);
    }
    var down_to: i32[>..] = [];
    var up_to: i32[>..] = [];
    for _ in down_off[total_v] { down_to.push(0); }
    for _ in up_off[total_v] { up_to.push(0); }
    var fd: i32[>..] = [];
    var fu: i32[>..] = [];
    for v in total_v { fd.push(down_off[v]); fu.push(up_off[v]); }
    for k in lg_u.len {
        let a = lg_u[k];
        let b = lg_v[k];
        down_to[fd[a]] = b; fd[a] += 1;
        up_to[fu[b]] = a;   fu[b] += 1;
    }

    // -------------------------------------------------------------------------
    // Step 5: Build Initial Layer Ordering + Crossing Minimization
    // -------------------------------------------------------------------------
    var layer_cnt: i32[>..] = [];
    for _ in num_ranks { layer_cnt.push(0); }
    for v in total_v { layer_cnt[v_rank[v]] += 1; }
    var layers_off: i32[>..] = [];
    layers_off.push(0);
    for r in num_ranks { layers_off.push(layers_off[r] + layer_cnt[r]); }
    var layers_v: i32[>..] = [];
    for _ in total_v { layers_v.push(0); }
    var lf: i32[>..] = [];
    for r in num_ranks { lf.push(layers_off[r]); }

    // DFS-based initial fill grouped by cluster so cluster members start contiguous
    var init_seen: bool[>..] = [];
    for _ in total_v { init_seen.push(false); }
    for v in total_v {
        if init_seen[v] { continue; }
        var stk: i32[>..] = [];
        stk.push(v);
        while stk.len > 0 {
            let u = stk[stk.len - 1];
            stk.pop();
            if init_seen[u] { continue; }
            init_seen[u] = true;
            let r = v_rank[u];
            layers_v[lf[r]] = u;
            lf[r] += 1;
            var k = down_off[u + 1] - 1;
            while k >= down_off[u] {
                let w = down_to[k];
                if !init_seen[w] { stk.push(w); }
                k -= 1;
            }
        }
    }

    // Group each layer so same-cluster nodes are contiguous
    for r in num_ranks {
        let st = layers_off[r];
        let en = layers_off[r + 1];
        for i in st + 1..en {
            let key = layers_v[i];
            let kc = v_cluster[key];
            var j = i - 1;
            while j >= st && v_cluster[layers_v[j]] > kc {
                layers_v[j + 1] = layers_v[j];
                j -= 1;
            }
            layers_v[j + 1] = key;
        }
    }

    var pos: i32[>..] = [];
    for _ in total_v { pos.push(0); }
    for r in num_ranks {
        let st = layers_off[r];
        let en = layers_off[r + 1];
        for j in st..en { pos[layers_v[j]] = j - st; }
    }

    // Helper: compute total crossings
    var best_layers: i32[>..] = [];
    for x in layers_v { best_layers.push(x); }
    var best_cross: i64 = 0;
    for r in num_ranks - 1 {
        let st = layers_off[r];
        let en = layers_off[r + 1];
        let l_len = layers_off[r + 2] - layers_off[r + 1];
        best_cross += count_layer_crossings(layers_v[st..en], down_off, down_to, pos, l_len);
    }

    // Weighted median sweeps + adjacent transpose
    var med_key: f64[>..] = [];
    for _ in total_v { med_key.push(0.0); }

    let num_sweeps: i32 = if num_ranks > 1 && best_cross > 0 { 24 } else { 0 };
    for sweep in num_sweeps {
        let top_down = sweep % 2 == 0;
        var r: i32 = if top_down { 1 } else { num_ranks - 2 };
        let r_end: i32 = if top_down { num_ranks } else { -1 };
        let r_step: i32 = if top_down { 1 } else { -1 };

        while r != r_end {
            let st = layers_off[r];
            let en = layers_off[r + 1];
            // Compute weighted median position of neighbors in adjacent layer
            for j in st..en {
                let v = layers_v[j];
                let ns = if top_down { up_off[v] } else { down_off[v] };
                let ne2 = if top_down { up_off[v + 1] } else { down_off[v + 1] };
                let deg = ne2 - ns;
                if deg == 0 {
                    med_key[v] = (j - st) * 1.0;
                } else {
                    var ps: i32[>..] = [];
                    for k in ns..ne2 {
                        let nb = if top_down { up_to[k] } else { down_to[k] };
                        ps.push(pos[nb]);
                    }
                    // Sort neighbor positions
                    for a in 1..ps.len {
                        let kv = ps[a];
                        var b = a - 1;
                        while b >= 0 && ps[b] > kv {
                            ps[b + 1] = ps[b];
                            b -= 1;
                        }
                        ps[b + 1] = kv;
                    }
                    let d = ps.len as! i32;
                    let mid = d / 2;
                    if d % 2 == 1 {
                        med_key[v] = ps[mid] * 1.0;
                    } else if d == 2 {
                        med_key[v] = (ps[0] + ps[1]) * 0.5;
                    } else {
                        let left = ps[mid - 1] - ps[0];
                        let right = ps[d - 1] - ps[mid];
                        if left + right == 0 {
                            med_key[v] = (ps[mid - 1] + ps[mid]) * 0.5;
                        } else {
                            med_key[v] = (ps[mid - 1] * right + ps[mid] * left) / (left + right);
                        }
                    }
                }
            }

            // Compute cluster average median so cluster members stay contiguous while clusters can reorder!
            var cl_key: f64[>..] = [];
            for j in st..en {
                let c = v_cluster[layers_v[j]];
                if c < 0 {
                    cl_key.push(med_key[layers_v[j]]);
                } else {
                    var sum: f64 = 0.0;
                    var cnt: i32 = 0;
                    for jj in st..en {
                        if v_cluster[layers_v[jj]] == c {
                            sum += med_key[layers_v[jj]];
                            cnt += 1;
                        }
                    }
                    cl_key.push(if cnt > 0 { sum / cnt } else { med_key[layers_v[j]] });
                }
            }

            // Sort layer r by (cluster_avg_median, cluster_id, node_median)
            var idx_k: f64[>..] = [];
            for j in st..en { idx_k.push(cl_key[j - st]); }
            for i in st + 1..en {
                let kv = layers_v[i];
                let kck = idx_k[i - st];
                let kcl = v_cluster[kv];
                let km = med_key[kv];
                var j = i - 1;
                while j >= st {
                    let jv = layers_v[j];
                    let jck = idx_k[j - st];
                    let jcl = v_cluster[jv];
                    let jm = med_key[jv];
                    var swap = false;
                    if jck > kck + 1e-6 { swap = true; }
                    else if abs(jck - kck) <= 1e-6 {
                        if jcl > kcl { swap = true; }
                        else if jcl == kcl && jm > km + 1e-6 { swap = true; }
                    }
                    if !swap { break; }
                    layers_v[j + 1] = jv;
                    idx_k[j + 1 - st] = jck;
                    j -= 1;
                }
                layers_v[j + 1] = kv;
                idx_k[j + 1 - st] = kck;
            }
            for j in st..en { pos[layers_v[j]] = j - st; }
            r += r_step;
        }

        // Adjacent-pair transpose refinement (preserves cluster contiguity)
        var improved = true;
        var t_iter: i32 = 0;
        while improved && t_iter < 6 {
            improved = false;
            t_iter += 1;
            for rr in num_ranks {
                let st = layers_off[rr];
                let en = layers_off[rr + 1];
                if en - st <= 1 { continue; }
                for j in st..en - 1 {
                    let u = layers_v[j];
                    let v = layers_v[j + 1];
                    // Only swap if both are in the same cluster (or both unclustered)
                    if v_cluster[u] != v_cluster[v] { continue; }
                    var before: i64 = 0;
                    var after: i64 = 0;
                    if rr > 0 {
                        before += pair_crossings(u, v, up_off, up_to, pos);
                        after  += pair_crossings(v, u, up_off, up_to, pos);
                    }
                    if rr + 1 < num_ranks {
                        before += pair_crossings(u, v, down_off, down_to, pos);
                        after  += pair_crossings(v, u, down_off, down_to, pos);
                    }
                    if after < before {
                        layers_v[j] = v;
                        layers_v[j + 1] = u;
                        pos[v] = j - st;
                        pos[u] = j + 1 - st;
                        improved = true;
                    }
                }
            }
        }

        // Evaluate total crossings
        var total_c: i64 = 0;
        for rr in num_ranks - 1 {
            let st = layers_off[rr];
            let en = layers_off[rr + 1];
            let l_len = layers_off[rr + 2] - layers_off[rr + 1];
            total_c += count_layer_crossings(layers_v[st..en], down_off, down_to, pos, l_len);
        }
        if total_c < best_cross {
            best_cross = total_c;
            for k in total_v { best_layers[k] = layers_v[k]; }
            if best_cross == 0 { break; }
        }
    }

    // Restore best ordering
    for k in total_v { layers_v[k] = best_layers[k]; }
    for r in num_ranks {
        let st = layers_off[r];
        let en = layers_off[r + 1];
        for j in st..en {
            let v = layers_v[j];
            pos[v] = j - st;
            if v < nv { g.nodes[v].order = pos[v]; }
        }
    }

    // -------------------------------------------------------------------------
    // Step 6: Brandes-Kopf X-Coordinate Assignment (4 directions -> median)
    // -------------------------------------------------------------------------
    var x_ul: f64[>..] = [];
    var x_ur: f64[>..] = [];
    var x_dl: f64[>..] = [];
    var x_dr: f64[>..] = [];
    bk_layout_one(layers_off, layers_v, num_ranks, total_v, v_lw, v_cluster, pos, up_off, up_to, is_dummy, g.nodesep, true, true, x_ul);
    bk_layout_one(layers_off, layers_v, num_ranks, total_v, v_lw, v_cluster, pos, up_off, up_to, is_dummy, g.nodesep, true, false, x_ur);
    bk_layout_one(layers_off, layers_v, num_ranks, total_v, v_lw, v_cluster, pos, down_off, down_to, is_dummy, g.nodesep, false, true, x_dl);
    bk_layout_one(layers_off, layers_v, num_ranks, total_v, v_lw, v_cluster, pos, down_off, down_to, is_dummy, g.nodesep, false, false, x_dr);

    // Align the 4 candidate layouts to the narrowest one
    var mins: f64[4] = [1e18; 4];
    var maxs: f64[4] = [-1e18; 4];
    for v in total_v {
        if x_ul[v] < mins[0] { mins[0] = x_ul[v]; }
        if x_ul[v] > maxs[0] { maxs[0] = x_ul[v]; }
        if x_ur[v] < mins[1] { mins[1] = x_ur[v]; }
        if x_ur[v] > maxs[1] { maxs[1] = x_ur[v]; }
        if x_dl[v] < mins[2] { mins[2] = x_dl[v]; }
        if x_dl[v] > maxs[2] { maxs[2] = x_dl[v]; }
        if x_dr[v] < mins[3] { mins[3] = x_dr[v]; }
        if x_dr[v] > maxs[3] { maxs[3] = x_dr[v]; }
    }
    var ref_i: i32 = 0;
    var best_w = maxs[0] - mins[0];
    for k in 1..4 {
        let wk = maxs[k] - mins[k];
        if wk < best_w { best_w = wk; ref_i = k as! i32; }
    }
    let d0 = mins[ref_i] - mins[0];
    let d1 = maxs[ref_i] - maxs[1];
    let d2 = mins[ref_i] - mins[2];
    let d3 = maxs[ref_i] - maxs[3];

    var vx: f64[>..] = [];
    for v in total_v {
        var vals: f64[4] = [x_ul[v] + d0, x_ur[v] + d1, x_dl[v] + d2, x_dr[v] + d3];
        // Sort 4 values
        for a in 1..4 {
            let kv = vals[a];
            var b = a - 1;
            while b >= 0 && vals[b] > kv {
                vals[b + 1] = vals[b];
                b -= 1;
            }
            vals[b + 1] = kv;
        }
        vx.push((vals[1] + vals[2]) * 0.5);
    }

    // Guarantee strict non-overlap within every layer after median averaging
    for r in num_ranks {
        let st = layers_off[r];
        let en = layers_off[r + 1];
        for j in st + 1..en {
            let prev = layers_v[j - 1];
            let curr = layers_v[j];
            let cl_extra = if v_cluster[prev] != v_cluster[curr] { 24.0 } else { 0.0 };
            let min_gap = (v_lw[prev] + v_lw[curr]) * 0.5 + g.nodesep + cl_extra;
            if vx[curr] < vx[prev] + min_gap {
                vx[curr] = vx[prev] + min_gap;
            }
        }
    }

    // -------------------------------------------------------------------------
    // Step 7: Y-Coordinates per Rank (with cluster header/footer gaps)
    // -------------------------------------------------------------------------
    var rank_h: f64[>..] = [];
    for r in num_ranks {
        var mh: f64 = 16.0;
        for j in layers_off[r]..layers_off[r + 1] {
            let h = v_lh[layers_v[j]];
            if h > mh { mh = h; }
        }
        rank_h.push(mh);
    }

    // Detect if a cluster begins or ends between rank r-1 and r to add breathing room
    var cl_min_r: i32[>..] = [];
    var cl_max_r: i32[>..] = [];
    for _ in g.clusters.len { cl_min_r.push(1000000); cl_max_r.push(-1); }
    for i in nv {
        var c = g.nodes[i].cluster;
        var hops: i32 = 0;
        while c >= 0 && hops < 64 {
            if g.clusters[c].is_cluster {
                if g.nodes[i].rank < cl_min_r[c] { cl_min_r[c] = g.nodes[i].rank; }
                if g.nodes[i].rank > cl_max_r[c] { cl_max_r[c] = g.nodes[i].rank; }
            }
            c = g.clusters[c].parent;
            hops += 1;
        }
    }

    var rank_y: f64[>..] = [];
    var cur_y: f64 = 0.0;
    for r in num_ranks {
        if r > 0 {
            var extra: f64 = 0.0;
            for ci in g.clusters.len {
                if !g.clusters[ci].is_cluster || cl_max_r[ci] < 0 { continue; }
                if cl_min_r[ci] == r {
                    extra += if g.clusters[ci].label.len > 0 { 44.0 } else { 20.0 };
                }
                if cl_max_r[ci] == r - 1 {
                    extra += 22.0;
                }
            }
            if extra > 64.0 { extra = 64.0; }
            // Ensure room for edge labels crossing directly between rank r-1 and rank r
            var lbl_gap: f64 = 0.0;
            for e in g.edges {
                if e.src < 0 || e.dst < 0 || e.label.len == 0 { continue; }
                let ra = g.nodes[e.src].rank;
                let rb = g.nodes[e.dst].rank;
                if (ra == r - 1 && rb == r) || (rb == r - 1 && ra == r) {
                    let need = if is_horiz { e.label_w + 22.0 } else { e.label_h + 18.0 };
                    if need > lbl_gap { lbl_gap = need; }
                }
            }
            let base_sep = if lbl_gap > g.ranksep { lbl_gap } else { g.ranksep };
            cur_y += rank_h[r - 1] * 0.5 + base_sep + extra + rank_h[r] * 0.5;
        } else {
            cur_y = rank_h[0] * 0.5;
        }
        rank_y.push(cur_y);
    }

    // Apply RankDir transform to every real node AND dummy vertex
    var screen_x: f64[>..] = [];
    var screen_y: f64[>..] = [];
    for v in total_v {
        let lx = vx[v];
        let ly = rank_y[v_rank[v]];
        var sx = lx;
        var sy = ly;
        match g.rankdir {
            TB => { sx = lx;  sy = ly; },
            BT => { sx = lx;  sy = -ly; },
            LR => { sx = ly;  sy = lx; },
            RL => { sx = -ly; sy = lx; },
        }
        screen_x.push(sx);
        screen_y.push(sy);
    }
    for i in nv {
        g.nodes[i].x = screen_x[i];
        g.nodes[i].y = screen_y[i];
    }

    // -------------------------------------------------------------------------
    // Step 8: Cluster Bounding Boxes + Spline Edge Routing + Bounds Normalization
    // -------------------------------------------------------------------------
    compute_cluster_boxes(g);

    g.pts_x.clear();
    g.pts_y.clear();
    var fans: f64[>..] = [];
    var self_idx: i32[>..] = [];
    compute_parallel_offsets(g, fans, self_idx);

    var mid_x: f64[>..] = [];
    var mid_y: f64[>..] = [];
    for ei in ne {
        if g.edges[ei].src == g.edges[ei].dst {
            route_self_loop(g, ei, self_idx[ei]);
            continue;
        }
        mid_x.clear();
        mid_y.clear();
        let d_off = edge_d_off[ei];
        let d_len = edge_d_len[ei];
        if d_len > 0 {
            if edge_d_rev[ei] {
                // Edge goes upward (rank[src] > rank[dst]); reverse dummy order to follow src -> dst
                var k = d_len - 1;
                while k >= 0 {
                    let dv = edge_dummies[d_off + k];
                    mid_x.push(screen_x[dv]);
                    mid_y.push(screen_y[dv]);
                    k -= 1;
                }
            } else {
                for k in d_len {
                    let dv = edge_dummies[d_off + k];
                    mid_x.push(screen_x[dv]);
                    mid_y.push(screen_y[dv]);
                }
            }
        } else if g.nodes[g.edges[ei].src].rank == g.nodes[g.edges[ei].dst].rank {
            // Flat (same-rank) edge: arc gently if nodes aren't immediately adjacent
            let u = g.edges[ei].src;
            let v = g.edges[ei].dst;
            let gap = g.nodes[u].order - g.nodes[v].order;
            if gap > 1 || gap < -1 {
                let mx = (g.nodes[u].x + g.nodes[v].x) * 0.5;
                let my = (g.nodes[u].y + g.nodes[v].y) * 0.5;
                if is_horiz {
                    mid_x.push(mx - 26.0);
                    mid_y.push(my);
                } else {
                    mid_x.push(mx);
                    mid_y.push(my - 26.0);
                }
            }
        }
        route_single_edge(g, ei, mid_x, mid_y, fans[ei]);
    }

    normalize_graph_bounds(g);
}
