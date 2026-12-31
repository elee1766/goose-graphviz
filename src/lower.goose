// Lower `dot_parser::DotDoc` AST into flat `Graph` IR with full Graphviz attribute cascading,
// scoped defaults, strict deduplication, clusters, compound lhead/ltail, and cartesian subgraph edges.
namespace graphviz;

import std;
import .dot_parser;
import .color;
import .graph;

struct NodeDefaults {
    shape:     Shape       = Shape.Ellipse,
    style:     StrokeStyle = StrokeStyle.Solid,
    filled:    bool        = false,
    rounded:   bool        = false,
    diagonals: bool        = false,
    color:     Color       = Color { r: 0.0, g: 0.0, b: 0.0, a: 1.0, valid: true },
    fillcolor: Color       = Color { r: 0.827, g: 0.827, b: 0.827, a: 1.0, valid: true },
    fontcolor: Color       = Color { r: 0.0, g: 0.0, b: 0.0, a: 1.0, valid: true },
    has_fill:  bool        = false,
    fontname:  Span        = Span { .. },
    fontsize:  f64         = 14.0,
    penwidth:  f64         = 1.0,
    fixedsize: bool        = false,
    req_w:     f64         = 0.0,
    req_h:     f64         = 0.0,
    margin_x:  f64         = 8.0,
    margin_y:  f64         = 4.0,
}

struct EdgeDefaults {
    color:      Color       = Color { r: 0.0, g: 0.0, b: 0.0, a: 1.0, valid: true },
    fontcolor:  Color       = Color { r: 0.0, g: 0.0, b: 0.0, a: 1.0, valid: true },
    fontname:   Span        = Span { .. },
    fontsize:   f64         = 14.0,
    penwidth:   f64         = 1.0,
    style:      StrokeStyle = StrokeStyle.Solid,
    dir:        EdgeDir     = EdgeDir.Forward,
    arrowhead:  ArrowType   = ArrowType.Normal,
    arrowtail:  ArrowType   = ArrowType.None,
    weight:     f64         = 1.0,
    minlen:     i32         = 1,
    constraint: bool        = true,
}

struct LowerScope {
    nd:         NodeDefaults   = NodeDefaults { .. },
    ed:         EdgeDefaults   = EdgeDefaults { .. },
    cluster_id: i32            = -1,
    rank_kind:  RankConstraint = RankConstraint.None,
    rank_group: i32            = -1,
}

struct LowerState {
    next_rank_group: i32 = 0,
}

// Extract unquoted / unescaped text from a `DotNode.Id` or `DotNode.Concat` chain.
// Returns `is_html = true` if the raw token was an HTML-like `<...>` string.
recursive fn extract_id_text(src: const u8[:], n: const dot_parser::DotNode..&, out: u8[>..]&) -> bool {
    match n {
        Id &x => {
            let raw = src[x.start..x.start + x.len];
            match x.kind {
                Quoted => {
                    if raw.len >= 2 && raw[0] == '"' && raw[raw.len - 1] == '"' {
                        let inner = raw[1..raw.len - 1];
                        var i: i64 = 0;
                        while i < inner.len {
                            if inner[i] == '\\' && i + 1 < inner.len {
                                let nx = inner[i + 1];
                                if nx == '"' { out.push('"'); i += 2; continue; }
                                if nx == '\n' { i += 2; continue; }
                                if nx == '\r' && i + 2 < inner.len && inner[i + 2] == '\n' { i += 3; continue; }
                            }
                            out.push(inner[i]);
                            i += 1;
                        }
                    } else {
                        out.append(raw);
                    }
                    return false;
                },
                Html => {
                    if raw.len >= 2 && raw[0] == '<' && raw[raw.len - 1] == '>' {
                        out.append(raw[1..raw.len - 1]);
                    } else {
                        out.append(raw);
                    }
                    return true;
                },
                _ => {
                    out.append(raw);
                    return false;
                },
            }
        },
        Concat &c => {
            let _ = extract_id_text(src, c.lhs, out);
            let _ = extract_id_text(src, c.rhs, out);
            return false;
        },
        _ => { return false; },
    }
}

// Parse comma-separated DOT `style="..."` flags into `(stroke, filled, rounded, diagonals)`.
fn parse_style_flags(
    raw:       const u8[:],
    stroke:    StrokeStyle&,
    filled:    bool&,
    rounded:   bool&,
    diagonals: bool&,
) {
    var i: i64 = 0;
    let n = raw.len;
    while i < n {
        while i < n && (raw[i] == ',' || raw[i] == ' ' || raw[i] == '\t') { i += 1; }
        let st = i;
        while i < n && raw[i] != ',' && raw[i] != ' ' && raw[i] != '\t' { i += 1; }
        if i <= st { break; }
        let tok = raw[st..i];
        if eq_lower(tok, "filled") { filled = true; }
        else if eq_lower(tok, "rounded") { rounded = true; }
        else if eq_lower(tok, "diagonals") { diagonals = true; }
        else if eq_lower(tok, "dashed") { stroke = StrokeStyle.Dashed; }
        else if eq_lower(tok, "dotted") { stroke = StrokeStyle.Dotted; }
        else if eq_lower(tok, "invis") { stroke = StrokeStyle.Invis; }
        else if eq_lower(tok, "bold") { stroke = StrokeStyle.Bold; }
        else if eq_lower(tok, "solid") { stroke = StrokeStyle.Solid; }
    }
}

fn parse_margin(raw: const u8[:], mx: f64&, my: f64&) {
    var comma: i64 = -1;
    for i in raw.len {
        if raw[i] == ',' { comma = i; break; }
    }
    if comma >= 0 {
        let vx, ox = parse_float(trim_ws(raw[..comma]));
        let vy, oy = parse_float(trim_ws(raw[comma + 1..]));
        if ox { mx = vx * 72.0; }
        if oy { my = vy * 72.0; }
    } else {
        let v, ok = parse_float(trim_ws(raw));
        if ok { mx = v * 72.0; my = v * 72.0; }
    }
}

fn apply_node_attr_to_defaults(g: Graph&, nd: NodeDefaults&, k: const u8[:], v: const u8[:]) {
    if eq_lower(k, "shape") { nd.shape = parse_shape(v); }
    else if eq_lower(k, "style") { parse_style_flags(v, nd.style, nd.filled, nd.rounded, nd.diagonals); }
    else if eq_lower(k, "color") { let c = parse_color(v); if c.valid { nd.color = c; } }
    else if eq_lower(k, "fillcolor") { let c = parse_color(v); if c.valid { nd.fillcolor = c; nd.has_fill = true; } }
    else if eq_lower(k, "fontcolor") { let c = parse_color(v); if c.valid { nd.fontcolor = c; } }
    else if eq_lower(k, "fontname") { nd.fontname = pool_put(g, v); }
    else if eq_lower(k, "fontsize") { let f, ok = parse_float(v); if ok && f > 1.0 { nd.fontsize = f; } }
    else if eq_lower(k, "penwidth") { let f, ok = parse_float(v); if ok && f >= 0.0 { nd.penwidth = f; } }
    else if eq_lower(k, "width") { let f, ok = parse_float(v); if ok && f > 0.0 { nd.req_w = f * 72.0; } }
    else if eq_lower(k, "height") { let f, ok = parse_float(v); if ok && f > 0.0 { nd.req_h = f * 72.0; } }
    else if eq_lower(k, "fixedsize") { nd.fixedsize = eq_lower(v, "true") || v == "1"; }
    else if eq_lower(k, "margin") { parse_margin(v, nd.margin_x, nd.margin_y); }
}

fn apply_edge_attr_to_defaults(g: Graph&, ed: EdgeDefaults&, k: const u8[:], v: const u8[:]) {
    if eq_lower(k, "color") { let c = parse_color(v); if c.valid { ed.color = c; } }
    else if eq_lower(k, "fontcolor") { let c = parse_color(v); if c.valid { ed.fontcolor = c; } }
    else if eq_lower(k, "fontname") { ed.fontname = pool_put(g, v); }
    else if eq_lower(k, "fontsize") { let f, ok = parse_float(v); if ok && f > 1.0 { ed.fontsize = f; } }
    else if eq_lower(k, "penwidth") { let f, ok = parse_float(v); if ok && f >= 0.0 { ed.penwidth = f; } }
    else if eq_lower(k, "style") {
        var dummy1 = false; var dummy2 = false; var dummy3 = false;
        parse_style_flags(v, ed.style, dummy1, dummy2, dummy3);
    } else if eq_lower(k, "dir") {
        if eq_lower(v, "forward") { ed.dir = EdgeDir.Forward; }
        else if eq_lower(v, "back") { ed.dir = EdgeDir.Back; }
        else if eq_lower(v, "both") { ed.dir = EdgeDir.Both; }
        else if eq_lower(v, "none") { ed.dir = EdgeDir.None; }
    } else if eq_lower(k, "arrowhead") { ed.arrowhead = parse_arrow(v); }
    else if eq_lower(k, "arrowtail") { ed.arrowtail = parse_arrow(v); }
    else if eq_lower(k, "weight") { let f, ok = parse_float(v); if ok && f >= 0.0 { ed.weight = f; } }
    else if eq_lower(k, "minlen") { let m, ok = parse_int(v); if ok && m >= 0 { ed.minlen = m as! i32; } }
    else if eq_lower(k, "constraint") { ed.constraint = !(eq_lower(v, "false") || v == "0"); }
}

fn apply_graph_attr(g: Graph&, sc: LowerScope&, st: LowerState&, k: const u8[:], v: const u8[:]) {
    if sc.cluster_id >= 0 && g.clusters[sc.cluster_id].is_cluster {
        let cid = sc.cluster_id;
        if eq_lower(k, "label") { g.clusters[cid].label = pool_put(g, v); return; }
        if eq_lower(k, "color") { let c = parse_color(v); if c.valid { g.clusters[cid].color = c; } return; }
        if eq_lower(k, "fillcolor") || eq_lower(k, "bgcolor") {
            let c = parse_color(v);
            if c.valid { g.clusters[cid].fillcolor = c; g.clusters[cid].has_fill = true; g.clusters[cid].filled = true; }
            return;
        }
        if eq_lower(k, "fontcolor") { let c = parse_color(v); if c.valid { g.clusters[cid].fontcolor = c; } return; }
        if eq_lower(k, "fontname") { g.clusters[cid].fontname = pool_put(g, v); return; }
        if eq_lower(k, "fontsize") { let f, ok = parse_float(v); if ok && f > 1.0 { g.clusters[cid].fontsize = f; } return; }
        if eq_lower(k, "penwidth") { let f, ok = parse_float(v); if ok && f >= 0.0 { g.clusters[cid].penwidth = f; } return; }
        if eq_lower(k, "style") {
            var d = false;
            parse_style_flags(v, g.clusters[cid].style, g.clusters[cid].filled, g.clusters[cid].rounded, d);
            return;
        }
        if eq_lower(k, "labelloc") { g.clusters[cid].label_top = !eq_lower(v, "b"); return; }
    }
    if eq_lower(k, "rank") {
        if eq_lower(v, "same") {
            sc.rank_kind = RankConstraint.Same;
            sc.rank_group = st.next_rank_group;
            st.next_rank_group += 1;
        } else if eq_lower(v, "min") { sc.rank_kind = RankConstraint.Min; }
        else if eq_lower(v, "max") { sc.rank_kind = RankConstraint.Max; }
        else if eq_lower(v, "source") { sc.rank_kind = RankConstraint.Source; }
        else if eq_lower(v, "sink") { sc.rank_kind = RankConstraint.Sink; }
        return;
    }
    if eq_lower(k, "rankdir") {
        if eq_lower(v, "lr") { g.rankdir = RankDir.LR; }
        else if eq_lower(v, "rl") { g.rankdir = RankDir.RL; }
        else if eq_lower(v, "bt") { g.rankdir = RankDir.BT; }
        else { g.rankdir = RankDir.TB; }
    } else if eq_lower(k, "nodesep") {
        let f, ok = parse_float(v);
        if ok && f >= 0.0 { g.nodesep = f * 72.0; }
    } else if eq_lower(k, "ranksep") {
        let f, ok = parse_float(v);
        if ok && f >= 0.0 { g.ranksep = f * 72.0; }
    } else if eq_lower(k, "pad") {
        let f, ok = parse_float(v);
        if ok && f >= 0.0 { g.graph_pad = f * 72.0; }
    } else if eq_lower(k, "bgcolor") {
        let c = parse_color(v);
        if c.valid { g.bgcolor = c; }
    } else if eq_lower(k, "label") {
        g.label = pool_put(g, v);
    } else if eq_lower(k, "labelloc") {
        g.label_top = eq_lower(v, "t");
    } else if eq_lower(k, "fontname") {
        g.fontname = pool_put(g, v);
    } else if eq_lower(k, "fontsize") {
        let f, ok = parse_float(v);
        if ok && f > 1.0 { g.fontsize = f; }
    } else if eq_lower(k, "fontcolor") {
        let c = parse_color(v);
        if c.valid { g.fontcolor = c; }
    } else if eq_lower(k, "compound") {
        g.compound = eq_lower(v, "true") || v == "1";
    } else if eq_lower(k, "concentrate") {
        g.concentrate = eq_lower(v, "true") || v == "1";
    } else if eq_lower(k, "splines") {
        if eq_lower(v, "none") || eq_lower(v, "false") { g.splines = SplineMode.None; }
        else if eq_lower(v, "line") { g.splines = SplineMode.Line; }
        else if eq_lower(v, "polyline") { g.splines = SplineMode.Polyline; }
        else if eq_lower(v, "ortho") { g.splines = SplineMode.Ortho; }
        else if eq_lower(v, "curved") { g.splines = SplineMode.Curved; }
        else { g.splines = SplineMode.Spline; }
    }
}

fn apply_node_attr(g: Graph&, nid: i32, k: const u8[:], v: const u8[:], is_html: bool) {
    if eq_lower(k, "label") {
        // Expand `\N` (node name) and `\G` (graph name) in non-HTML labels
        if !is_html {
            var exp: u8[>..] = [];
            var i: i64 = 0;
            while i < v.len {
                if v[i] == '\\' && i + 1 < v.len && v[i + 1] == 'N' {
                    exp.append(pool_str(g, g.nodes[nid].name));
                    i += 2;
                    continue;
                }
                if v[i] == '\\' && i + 1 < v.len && v[i + 1] == 'G' {
                    exp.append(pool_str(g, g.name));
                    i += 2;
                    continue;
                }
                exp.push(v[i]);
                i += 1;
            }
            g.nodes[nid].label = pool_put(g, exp);
        } else {
            g.nodes[nid].label = pool_put(g, v);
        }
        g.nodes[nid].has_label = true;
        g.nodes[nid].is_html = is_html;
        return;
    }
    if eq_lower(k, "shape") { g.nodes[nid].shape = parse_shape(v); }
    else if eq_lower(k, "style") {
        parse_style_flags(v, g.nodes[nid].style, g.nodes[nid].filled, g.nodes[nid].rounded, g.nodes[nid].diagonals);
    } else if eq_lower(k, "color") { let c = parse_color(v); if c.valid { g.nodes[nid].color = c; } }
    else if eq_lower(k, "fillcolor") { let c = parse_color(v); if c.valid { g.nodes[nid].fillcolor = c; g.nodes[nid].has_fill = true; } }
    else if eq_lower(k, "fontcolor") { let c = parse_color(v); if c.valid { g.nodes[nid].fontcolor = c; } }
    else if eq_lower(k, "fontname") { g.nodes[nid].fontname = pool_put(g, v); }
    else if eq_lower(k, "fontsize") { let f, ok = parse_float(v); if ok && f > 1.0 { g.nodes[nid].fontsize = f; } }
    else if eq_lower(k, "penwidth") { let f, ok = parse_float(v); if ok && f >= 0.0 { g.nodes[nid].penwidth = f; } }
    else if eq_lower(k, "width") { let f, ok = parse_float(v); if ok && f > 0.0 { g.nodes[nid].req_w = f * 72.0; } }
    else if eq_lower(k, "height") { let f, ok = parse_float(v); if ok && f > 0.0 { g.nodes[nid].req_h = f * 72.0; } }
    else if eq_lower(k, "fixedsize") { g.nodes[nid].fixedsize = eq_lower(v, "true") || v == "1"; }
    else if eq_lower(k, "margin") { parse_margin(v, g.nodes[nid].margin_x, g.nodes[nid].margin_y); }
}

fn apply_edge_attr(g: Graph&, eid: i32, k: const u8[:], v: const u8[:]) {
    if eq_lower(k, "label") || eq_lower(k, "xlabel") { g.edges[eid].label = pool_put(g, v); }
    else if eq_lower(k, "headlabel") { g.edges[eid].headlabel = pool_put(g, v); }
    else if eq_lower(k, "taillabel") { g.edges[eid].taillabel = pool_put(g, v); }
    else if eq_lower(k, "color") { let c = parse_color(v); if c.valid { g.edges[eid].color = c; } }
    else if eq_lower(k, "fontcolor") { let c = parse_color(v); if c.valid { g.edges[eid].fontcolor = c; } }
    else if eq_lower(k, "fontname") { g.edges[eid].fontname = pool_put(g, v); }
    else if eq_lower(k, "fontsize") { let f, ok = parse_float(v); if ok && f > 1.0 { g.edges[eid].fontsize = f; } }
    else if eq_lower(k, "penwidth") { let f, ok = parse_float(v); if ok && f >= 0.0 { g.edges[eid].penwidth = f; } }
    else if eq_lower(k, "style") {
        var d1 = false; var d2 = false; var d3 = false;
        parse_style_flags(v, g.edges[eid].style, d1, d2, d3);
    } else if eq_lower(k, "dir") {
        if eq_lower(v, "forward") { g.edges[eid].dir = EdgeDir.Forward; }
        else if eq_lower(v, "back") { g.edges[eid].dir = EdgeDir.Back; }
        else if eq_lower(v, "both") { g.edges[eid].dir = EdgeDir.Both; }
        else if eq_lower(v, "none") { g.edges[eid].dir = EdgeDir.None; }
    } else if eq_lower(k, "arrowhead") { g.edges[eid].arrowhead = parse_arrow(v); }
    else if eq_lower(k, "arrowtail") { g.edges[eid].arrowtail = parse_arrow(v); }
    else if eq_lower(k, "weight") { let f, ok = parse_float(v); if ok && f >= 0.0 { g.edges[eid].weight = f; } }
    else if eq_lower(k, "minlen") { let m, ok = parse_int(v); if ok && m >= 0 { g.edges[eid].minlen = m as! i32; } }
    else if eq_lower(k, "constraint") { g.edges[eid].constraint = !(eq_lower(v, "false") || v == "0"); }
    else if eq_lower(k, "lhead") {
        let cid = find_cluster(g, v);
        if cid >= 0 { g.edges[eid].lhead = cid; }
    } else if eq_lower(k, "ltail") {
        let cid = find_cluster(g, v);
        if cid >= 0 { g.edges[eid].ltail = cid; }
    }
}

fn ensure_node(g: Graph&, sc: const LowerScope&, name: const u8[:]) -> i32 {
    let existing = find_node(g, name);
    if existing >= 0 {
        if sc.cluster_id >= 0 && g.clusters[sc.cluster_id].is_cluster && g.nodes[existing].cluster < 0 {
            g.nodes[existing].cluster = sc.cluster_id;
        }
        if sc.rank_kind != RankConstraint.None && g.nodes[existing].rank_kind == RankConstraint.None {
            g.nodes[existing].rank_kind = sc.rank_kind;
            g.nodes[existing].rank_group = sc.rank_group;
        }
        return existing;
    }
    let nid = g.nodes.len as! i32;
    let nd = sc.nd;
    g.nodes.push(Node {
        name:       pool_put(g, name),
        shape:      nd.shape,
        style:      nd.style,
        filled:     nd.filled,
        rounded:    nd.rounded,
        diagonals:  nd.diagonals,
        color:      nd.color,
        fillcolor:  nd.fillcolor,
        fontcolor:  nd.fontcolor,
        has_fill:   nd.has_fill,
        fontname:   nd.fontname,
        fontsize:   nd.fontsize,
        penwidth:   nd.penwidth,
        fixedsize:  nd.fixedsize,
        req_w:      nd.req_w,
        req_h:      nd.req_h,
        margin_x:   nd.margin_x,
        margin_y:   nd.margin_y,
        cluster:    if sc.cluster_id >= 0 && g.clusters[sc.cluster_id].is_cluster { sc.cluster_id } else { -1 },
        rank_kind:  sc.rank_kind,
        rank_group: sc.rank_group,
        ..
    });
    return nid;
}

// Collect an attribute chain (stored in reverse parse order) and apply in source order.
fn apply_attrs_to_defaults(
    src:    const u8[:],
    g:      Graph&,
    sc:     LowerScope&,
    st:     LowerState&,
    target: dot_parser::AttrTarget,
    head:   const dot_parser::DotNode..?,
) {
    var chain: (const dot_parser::DotNode..&)[>..] = [];
    var cur: const dot_parser::DotNode..&? = head;
    while cur {
        chain.push(cur);
        cur .= match cur { Attr &a => a.next, _ => null };
    }
    var i = chain.len;
    while i > 0 {
        i -= 1;
        match chain[i] {
            Attr &a => {
                var kbuf: u8[>..] = [];
                var vbuf: u8[>..] = [];
                let _ = extract_id_text(src, a.key, kbuf);
                let av = a.val;
                if av { let _ = extract_id_text(src, av, vbuf); } else { vbuf.append("true"); }
                match target {
                    Graph => apply_graph_attr(g, sc, st, kbuf, vbuf),
                    Node  => apply_node_attr_to_defaults(g, sc.nd, kbuf, vbuf),
                    Edge  => apply_edge_attr_to_defaults(g, sc.ed, kbuf, vbuf),
                }
            },
            _ => {},
        }
    }
}

fn apply_attrs_to_node(src: const u8[:], g: Graph&, nid: i32, head: const dot_parser::DotNode..?) {
    var chain: (const dot_parser::DotNode..&)[>..] = [];
    var cur: const dot_parser::DotNode..&? = head;
    while cur {
        chain.push(cur);
        cur .= match cur { Attr &a => a.next, _ => null };
    }
    var i = chain.len;
    while i > 0 {
        i -= 1;
        match chain[i] {
            Attr &a => {
                var kbuf: u8[>..] = [];
                var vbuf: u8[>..] = [];
                let _ = extract_id_text(src, a.key, kbuf);
                var is_html = false;
                let av = a.val;
                if av { is_html = extract_id_text(src, av, vbuf); } else { vbuf.append("true"); }
                apply_node_attr(g, nid, kbuf, vbuf, is_html);
            },
            _ => {},
        }
    }
}

fn apply_attrs_to_edge(src: const u8[:], g: Graph&, eid: i32, head: const dot_parser::DotNode..?) {
    var chain: (const dot_parser::DotNode..&)[>..] = [];
    var cur: const dot_parser::DotNode..&? = head;
    while cur {
        chain.push(cur);
        cur .= match cur { Attr &a => a.next, _ => null };
    }
    var i = chain.len;
    while i > 0 {
        i -= 1;
        match chain[i] {
            Attr &a => {
                var kbuf: u8[>..] = [];
                var vbuf: u8[>..] = [];
                let _ = extract_id_text(src, a.key, kbuf);
                let av = a.val;
                if av { let _ = extract_id_text(src, av, vbuf); } else { vbuf.append("true"); }
                apply_edge_attr(g, eid, kbuf, vbuf);
            },
            _ => {},
        }
    }
}

struct Endpoint {
    nid:     i32     = -1,
    port:    Span    = Span { .. },
    compass: Compass = Compass.None,
}

fn parse_node_id(src: const u8[:], g: Graph&, sc: const LowerScope&, n: const dot_parser::DotNode..&) -> Endpoint {
    match n {
        NodeId &ni => {
            var nbuf: u8[>..] = [];
            let _ = extract_id_text(src, ni.id, nbuf);
            let nid = ensure_node(g, sc, nbuf);
            var port = Span { .. };
            var comp = Compass.None;
            let p = ni.port;
            if p {
                match p {
                    Port &pt => {
                        var p1: u8[>..] = [];
                        let _ = extract_id_text(src, pt.port, p1);
                        let c2 = pt.compass;
                        if c2 {
                            var p2: u8[>..] = [];
                            let _ = extract_id_text(src, c2, p2);
                            port = pool_put(g, p1);
                            comp = parse_compass(p2);
                        } else {
                            let maybe_c = parse_compass(p1);
                            if maybe_c != Compass.None {
                                comp = maybe_c;
                            } else {
                                port = pool_put(g, p1);
                            }
                        }
                    },
                    _ => {},
                }
            }
            return Endpoint { nid: nid, port: port, compass: comp };
        },
        _ => { return Endpoint { .. }; },
    }
}

fn add_edge_if_allowed(
    src:  const u8[:],
    g:    Graph&,
    sc:   const LowerScope&,
    ep0:  Endpoint,
    ep1:  Endpoint,
    attr: const dot_parser::DotNode..?,
) {
    if ep0.nid < 0 || ep1.nid < 0 { return; }
    if g.is_strict {
        for e in g.edges {
            if e.src == ep0.nid && e.dst == ep1.nid { return; }
            if !g.is_digraph && e.src == ep1.nid && e.dst == ep0.nid { return; }
        }
    }
    let ed = sc.ed;
    let eid = g.edges.len as! i32;
    g.edges.push(Edge {
        src:         ep0.nid,
        dst:         ep1.nid,
        src_port:    ep0.port,
        dst_port:    ep1.port,
        src_compass: ep0.compass,
        dst_compass: ep1.compass,
        color:       ed.color,
        fontcolor:   ed.fontcolor,
        fontname:    ed.fontname,
        fontsize:    ed.fontsize,
        penwidth:    ed.penwidth,
        style:       ed.style,
        dir:         if g.is_digraph { ed.dir } else { EdgeDir.None },
        arrowhead:   ed.arrowhead,
        arrowtail:   ed.arrowtail,
        weight:      ed.weight,
        minlen:      ed.minlen,
        constraint:  ed.constraint,
        ..
    });
    apply_attrs_to_edge(src, g, eid, attr);
}

// Lower a `StmtList` chain into `g`, appending any top-level node endpoints declared inside it to `members`.
recursive fn lower_stmt_list(
    src:     const u8[:],
    g:       Graph&,
    sc:      LowerScope&,
    st:      LowerState&,
    head:    const dot_parser::DotNode..?,
    members: Endpoint[>..]&,
) {
    // Collect reverse-order `StmtList` into an iterative buffer in a nested block before recursion.
    var count: i64 = 0;
    {
        var cur: const dot_parser::DotNode..&? = head;
        while cur {
            count += 1;
            cur .= match cur { StmtList &sl => sl.next, _ => null };
        }
    }
    // Walk statements in source order by indexing from the tail (O(1) stack per level).
    var idx = count;
    while idx > 0 {
        idx -= 1;
        var cur: const dot_parser::DotNode..&? = head;
        var step: i64 = 0;
        while cur && step < idx {
            cur .= match cur { StmtList &sl => sl.next, _ => null };
            step += 1;
        }
        guard cur else { continue; }
        match cur {
            StmtList &sl => {
                lower_stmt(src, g, sc, st, sl.stmt, members);
            },
            _ => {},
        }
    }
}

recursive fn lower_subgraph(
    src:     const u8[:],
    g:       Graph&,
    parent:  const LowerScope&,
    st:      LowerState&,
    sg:      const dot_parser::DotNode..&,
    members: Endpoint[>..]&,
) {
    match sg {
        Subgraph &sub => {
            var child_sc = parent;
            child_sc.rank_kind = RankConstraint.None;
            child_sc.rank_group = -1;
            var name_sp = Span { .. };
            var is_clus = false;
            let sid = sub.id;
            if sid {
                var nbuf: u8[>..] = [];
                let _ = extract_id_text(src, sid, nbuf);
                name_sp = pool_put(g, nbuf);
                if nbuf.len >= 7 && eq_lower(nbuf[..7], "cluster") {
                    is_clus = true;
                }
            }
            if is_clus {
                let existing = find_cluster(g, pool_str(g, name_sp));
                if existing >= 0 {
                    child_sc.cluster_id = existing;
                } else {
                    let cid = g.clusters.len as! i32;
                    g.clusters.push(Cluster {
                        name:       name_sp,
                        is_cluster: true,
                        parent:     parent.cluster_id,
                        fontname:   g.fontname,
                        fontsize:   g.fontsize,
                        fontcolor:  g.fontcolor,
                        ..
                    });
                    child_sc.cluster_id = cid;
                }
            }
            lower_stmt_list(src, g, child_sc, st, sub.stmts, members);
        },
        _ => {},
    }
}

recursive fn lower_edge_target(
    src:    const u8[:],
    g:      Graph&,
    sc:     LowerScope&,
    st:     LowerState&,
    target: const dot_parser::DotNode..&,
    out:    Endpoint[>..]&,
) {
    match target {
        NodeId &_ => {
            out.push(parse_node_id(src, g, sc, target));
        },
        Subgraph &_ => {
            lower_subgraph(src, g, sc, st, target, out);
        },
        _ => {},
    }
}

recursive fn lower_stmt(
    src:     const u8[:],
    g:       Graph&,
    sc:      LowerScope&,
    st:      LowerState&,
    stmt:    const dot_parser::DotNode..&,
    members: Endpoint[>..]&,
) {
    match stmt {
        AttrStmt &a => {
            apply_attrs_to_defaults(src, g, sc, st, a.target, a.attrs);
        },
        GraphAttr &ga => {
            var kbuf: u8[>..] = [];
            var vbuf: u8[>..] = [];
            let _ = extract_id_text(src, ga.key, kbuf);
            let _ = extract_id_text(src, ga.val, vbuf);
            apply_graph_attr(g, sc, st, kbuf, vbuf);
        },
        NodeStmt &ns => {
            let ep = parse_node_id(src, g, sc, ns.node);
            if ep.nid >= 0 {
                apply_attrs_to_node(src, g, ep.nid, ns.attrs);
                members.push(ep);
            }
        },
        Subgraph &_ => {
            lower_subgraph(src, g, sc, st, stmt, members);
        },
        EdgeStmt &es => {
            // Collect hop chain into source order and expand cartesian product per hop!
            var hop_cnt: i64 = 0;
            {
                var c: const dot_parser::DotNode..&? = es.hops;
                while c {
                    hop_cnt += 1;
                    c .= match c { EdgeHop &h => h.next, _ => null };
                }
            }
            let base_prev = members.len;
            lower_edge_target(src, g, sc, st, es.src, members);
            var prev_lo = base_prev;
            var prev_hi = members.len;

            var hi = hop_cnt;
            while hi > 0 {
                hi -= 1;
                var cur: const dot_parser::DotNode..&? = es.hops;
                var step: i64 = 0;
                while cur && step < hi {
                    cur .= match cur { EdgeHop &h => h.next, _ => null };
                    step += 1;
                }
                guard cur else { continue; }
                match cur {
                    EdgeHop &h => {
                        let next_lo = members.len;
                        lower_edge_target(src, g, sc, st, h.target, members);
                        let next_hi = members.len;
                        for a in prev_lo..prev_hi {
                            for b in next_lo..next_hi {
                                add_edge_if_allowed(src, g, sc, members[a], members[b], es.attrs);
                            }
                        }
                        prev_lo = next_lo;
                        prev_hi = next_hi;
                    },
                    _ => {},
                }
            }
        },
        _ => {},
    }
}

// Parse DOT source text and lower the first graph into `Graph` IR.
fn parse_graph(src: const u8[:], g: Graph&, use_pango: bool = false) -> bool, u8[>..] {
    var doc = dot_parser::DotDoc { .. };
    let ok, err = dot_parser::parse_dot(src, doc);
    if !ok { return false, err; }
    let root = dot_parser::dot_root(doc);
    guard root else { return false, str("empty DOT document"); }

    g.use_pango = use_pango;
    let def_font = pool_put(g, "Sans");
    g.fontname = def_font;

    match root {
        Graph &gr => {
            g.is_strict = gr.strict;
            g.is_digraph = gr.kind == dot_parser::GraphKind.Digraph;
            let gid = gr.id;
            if gid {
                var nbuf: u8[>..] = [];
                let _ = extract_id_text(src, gid, nbuf);
                g.name = pool_put(g, nbuf);
            }
            var sc = LowerScope { .. };
            sc.nd.fontname = def_font;
            sc.ed.fontname = def_font;
            var st = LowerState { .. };
            var members: Endpoint[>..] = [];
            lower_stmt_list(src, g, sc, st, gr.stmts, members);
        },
        _ => { return false, str("expected graph root"); },
    }
    return true, str("");
}
