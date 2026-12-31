// Radial & circular layout engines: `twopi` (concentric BFS tree) and `circo` (crossing-reduced ring).
namespace graphviz;

import std;
import .color;
import .graph;
import .label;
import .shapes;
import .routing;

// ============================================================================
// `twopi`: Concentric Radial Tree Layout
// ============================================================================

fn layout_twopi(g: Graph&) {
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

    // Build undirected adjacency list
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

    // Pick center root as highest-degree node
    var root: i32 = 0;
    for i in 1..nv {
        if deg[i] > deg[root] { root = i; }
    }

    // BFS spanning forest (attach disconnected components as children of root at depth 1)
    var parent: i32[>..] = [];
    var depth: i32[>..] = [];
    var bfs_order: i32[>..] = [];
    for _ in nv { parent.push(-1); depth.push(-1); }

    var qh: i64 = 0;
    depth[root] = 0;
    bfs_order.push(root);
    while qh < bfs_order.len {
        let u = bfs_order[qh]; qh += 1;
        for k in off[u]..off[u + 1] {
            let v = adj[k];
            if depth[v] < 0 {
                depth[v] = depth[u] + 1;
                parent[v] = u;
                bfs_order.push(v);
            }
        }
    }
    // Attach any remaining disconnected components to root
    for s in nv {
        if depth[s] >= 0 { continue; }
        depth[s] = 1;
        parent[s] = root;
        let st = bfs_order.len;
        bfs_order.push(s);
        var lh = st;
        while lh < bfs_order.len {
            let u = bfs_order[lh]; lh += 1;
            for k in off[u]..off[u + 1] {
                let v = adj[k];
                if depth[v] < 0 {
                    depth[v] = depth[u] + 1;
                    parent[v] = u;
                    bfs_order.push(v);
                }
            }
        }
    }

    // Compute subtree leaf weights bottom-up
    var sub_w: f64[>..] = [];
    for _ in nv { sub_w.push(0.0); }
    var bi = (bfs_order.len as! i32) - 1;
    while bi >= 0 {
        let u = bfs_order[bi];
        if sub_w[u] < 1.0 { sub_w[u] = 1.0; }
        if parent[u] >= 0 { sub_w[parent[u]] += sub_w[u]; }
        bi -= 1;
    }

    // Compute per-ring required circumference so nodes don't overlap on any ring
    var max_d: i32 = 0;
    for i in nv { if depth[i] > max_d { max_d = depth[i]; } }
    var ring_perim: f64[>..] = [];
    for _ in max_d + 1 { ring_perim.push(0.0); }
    var avg_diag: f64 = 0.0;
    for i in nv {
        let diag = sqrt(g.nodes[i].w * g.nodes[i].w + g.nodes[i].h * g.nodes[i].h) + g.nodesep;
        ring_perim[depth[i]] += diag;
        avg_diag += diag;
    }
    avg_diag /= nv;
    let base_step = if avg_diag * 1.35 > 90.0 { avg_diag * 1.35 } else { 90.0 };

    var ring_r: f64[>..] = [];
    ring_r.push(0.0);
    for d in 1..max_d + 1 {
        let min_r = ring_r[d - 1] + base_step;
        let perim_r = ring_perim[d] / (2.0 * PI);
        ring_r.push(if perim_r > min_r { perim_r } else { min_r });
    }

    // Assign angular wedges top-down
    var ang_lo: f64[>..] = [];
    var ang_hi: f64[>..] = [];
    for _ in nv { ang_lo.push(0.0); ang_hi.push(2.0 * PI); }

    g.nodes[root].x = 0.0;
    g.nodes[root].y = 0.0;

    for idx in bfs_order.len {
        let u = bfs_order[idx];
        // Collect direct tree children of u
        var tot: f64 = 0.0;
        for j in nv {
            if parent[j] == u { tot += sub_w[j]; }
        }
        if tot <= 0.0 { continue; }
        let span = ang_hi[u] - ang_lo[u];
        var cur = ang_lo[u];
        for j in nv {
            if parent[j] != u { continue; }
            let frac = sub_w[j] / tot;
            let nxt = cur + span * frac;
            ang_lo[j] = cur;
            ang_hi[j] = nxt;
            let mid = (cur + nxt) * 0.5;
            let r = ring_r[depth[j]];
            g.nodes[j].x = r * cos(mid);
            g.nodes[j].y = r * sin(mid);
            cur = nxt;
        }
    }

    compute_cluster_boxes(g);
    route_direct_edges(g);
    normalize_graph_bounds(g);
}

// ============================================================================
// `circo`: Circular Ring Layout (DFS Ordering)
// ============================================================================

fn layout_circo(g: Graph&) {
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

    // Build undirected adjacency list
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

    // DFS ordering keeps connected paths adjacent around the perimeter
    var vis: bool[>..] = [];
    var order: i32[>..] = [];
    for _ in nv { vis.push(false); }
    for s in nv {
        if vis[s] { continue; }
        var stk: i32[>..] = [];
        stk.push(s);
        while stk.len > 0 {
            let u = stk[stk.len - 1];
            stk.pop();
            if vis[u] { continue; }
            vis[u] = true;
            order.push(u);
            var k = off[u + 1] - 1;
            while k >= off[u] {
                let v = adj[k];
                if !vis[v] { stk.push(v); }
                k -= 1;
            }
        }
    }

    // Size ring perimeter from node diagonals + nodesep
    var perim: f64 = 0.0;
    for i in nv {
        let n = g.nodes[i];
        perim += sqrt(n.w * n.w + n.h * n.h) + g.nodesep * 1.4;
    }
    let r = if perim / (2.0 * PI) > 80.0 { perim / (2.0 * PI) } else { 80.0 };

    for idx in order.len {
        let u = order[idx];
        let ang = -PI * 0.5 + (idx * 2.0 * PI) / nv;
        g.nodes[u].x = r * cos(ang);
        g.nodes[u].y = r * sin(ang);
        g.nodes[u].order = idx as! i32;
    }

    compute_cluster_boxes(g);
    route_direct_edges(g);
    normalize_graph_bounds(g);
}
