// Flat arena-backed Graphviz IR shared by all layout engines and renderers.
namespace graphviz;

import std;
import .color;

enum Engine { Dot, Neato, Sfdp, Twopi, Circo }
enum RankDir { TB, BT, LR, RL }
enum SplineMode { Spline, Polyline, Line, Ortho, Curved, None }

enum Shape {
    Ellipse,
    Oval,
    Circle,
    DoubleCircle,
    Box,
    Square,
    Diamond,
    Triangle,
    InvTriangle,
    Pentagon,
    Hexagon,
    Octagon,
    Parallelogram,
    Trapezium,
    InvTrapezium,
    House,
    InvHouse,
    Cylinder,
    Note,
    Folder,
    Component,
    Tab,
    Record,
    MRecord,
    Plaintext,
    Point,
    Cds,
    Star,
}

enum ArrowType {
    Normal,
    ONormal,
    Vee,
    Dot,
    ODot,
    Diamond,
    ODiamond,
    Box,
    OBox,
    Crow,
    Tee,
    Inv,
    None,
}

enum EdgeDir { Forward, Back, Both, None }
enum StrokeStyle { Solid, Dashed, Dotted, Invis, Bold }
enum RankConstraint { None, Same, Min, Max, Source, Sink }
enum Compass { None, N, NE, E, SE, S, SW, W, NW, C }

struct Span {
    off: i32 = 0,
    len: i32 = 0,
}

// A laid-out cell inside a Record/Mrecord or HTML `<TABLE>` node label.
struct LabelCell {
    text:        Span  = Span { .. },
    port:        Span  = Span { .. },
    bg:          Color = Color { .. },
    fg:          Color = Color { .. },
    has_bg:      bool  = false,
    has_fg:      bool  = false,
    bold:        bool  = false,
    italic:      bool  = false,
    fontsize:    f64   = 14.0,
    draw_border: bool  = true,
    align:       i32   = 0, // 0=center, 1=left, 2=right
    rel_x:       f64   = 0.0, // relative to node top-left (x - w/2, y - h/2)
    rel_y:       f64   = 0.0,
    w:           f64   = 0.0,
    h:           f64   = 0.0,
}

struct Node {
    name:        Span           = Span { .. },
    label:       Span           = Span { .. },
    has_label:   bool           = false,
    is_html:     bool           = false,
    shape:       Shape          = Shape.Ellipse,
    style:       StrokeStyle    = StrokeStyle.Solid,
    filled:      bool           = false,
    rounded:     bool           = false,
    diagonals:   bool           = false,
    color:       Color          = Color { r: 0.0, g: 0.0, b: 0.0, a: 1.0, valid: true },
    fillcolor:   Color          = Color { r: 0.827, g: 0.827, b: 0.827, a: 1.0, valid: true },
    fontcolor:   Color          = Color { r: 0.0, g: 0.0, b: 0.0, a: 1.0, valid: true },
    has_fill:    bool           = false,
    fontname:    Span           = Span { .. },
    fontsize:    f64            = 14.0,
    penwidth:    f64            = 1.0,
    fixedsize:   bool           = false,
    req_w:       f64            = 0.0, // requested width in points (from inches * 72)
    req_h:       f64            = 0.0,
    margin_x:    f64            = 8.0,
    margin_y:    f64            = 4.0,
    cluster:     i32            = -1,
    rank_kind:   RankConstraint = RankConstraint.None,
    rank_group:  i32            = -1,
    // Layout outputs (in points, origin top-left, +y down)
    x:           f64            = 0.0,
    y:           f64            = 0.0,
    w:           f64            = 54.0,
    h:           f64            = 36.0,
    rank:        i32            = 0,
    order:       i32            = 0,
    // Structured label cells (for Record / MRecord / HTML `<TABLE>`)
    cells_off:   i32            = 0,
    cells_len:   i32            = 0,
}

struct Edge {
    src:         i32         = -1,
    dst:         i32         = -1,
    label:       Span        = Span { .. },
    headlabel:   Span        = Span { .. },
    taillabel:   Span        = Span { .. },
    src_port:    Span        = Span { .. },
    dst_port:    Span        = Span { .. },
    src_compass: Compass     = Compass.None,
    dst_compass: Compass     = Compass.None,
    lhead:       i32         = -1, // compound cluster id
    ltail:       i32         = -1,
    color:       Color       = Color { r: 0.0, g: 0.0, b: 0.0, a: 1.0, valid: true },
    fontcolor:   Color       = Color { r: 0.0, g: 0.0, b: 0.0, a: 1.0, valid: true },
    fontname:    Span        = Span { .. },
    fontsize:    f64         = 14.0,
    penwidth:    f64         = 1.0,
    style:       StrokeStyle = StrokeStyle.Solid,
    dir:         EdgeDir     = EdgeDir.Forward,
    arrowhead:   ArrowType   = ArrowType.Normal,
    arrowtail:   ArrowType   = ArrowType.None,
    weight:      f64         = 1.0,
    minlen:      i32         = 1,
    constraint:  bool        = true,
    // Layout outputs (control points in `g.pts_x[pts_off..pts_off+pts_len]`)
    pts_off:     i32         = 0,
    pts_len:     i32         = 0,
    is_cubic:    bool        = false,
    label_x:     f64         = 0.0,
    label_y:     f64         = 0.0,
    label_w:     f64         = 0.0,
    label_h:     f64         = 0.0,
    has_label_p: bool        = false,
}

struct Cluster {
    name:        Span        = Span { .. },
    label:       Span        = Span { .. },
    is_cluster:  bool        = false,
    parent:      i32         = -1,
    style:       StrokeStyle = StrokeStyle.Solid,
    filled:      bool        = false,
    rounded:     bool        = false,
    color:       Color       = Color { r: 0.0, g: 0.0, b: 0.0, a: 1.0, valid: true },
    fillcolor:   Color       = Color { r: 0.96, g: 0.96, b: 0.96, a: 1.0, valid: true },
    fontcolor:   Color       = Color { r: 0.0, g: 0.0, b: 0.0, a: 1.0, valid: true },
    has_fill:    bool        = false,
    fontname:    Span        = Span { .. },
    fontsize:    f64         = 14.0,
    penwidth:    f64         = 1.0,
    label_top:   bool        = true,
    // Layout bounding box
    x:           f64         = 0.0,
    y:           f64         = 0.0,
    w:           f64         = 0.0,
    h:           f64         = 0.0,
    has_box:     bool        = false,
}

root struct Graph {
    pool:        u8[>..]        = [],
    name:        Span           = Span { .. },
    label:       Span           = Span { .. },
    fontname:    Span           = Span { .. },
    fontsize:    f64            = 14.0,
    fontcolor:   Color          = Color { r: 0.0, g: 0.0, b: 0.0, a: 1.0, valid: true },
    bgcolor:     Color          = Color { r: 1.0, g: 1.0, b: 1.0, a: 1.0, valid: true },
    label_top:   bool           = false,
    is_digraph:  bool           = true,
    is_strict:   bool           = false,
    compound:    bool           = false,
    concentrate: bool           = false,
    rankdir:     RankDir        = RankDir.TB,
    splines:     SplineMode     = SplineMode.Spline,
    nodesep:     f64            = 18.0, // 0.25 in * 72
    ranksep:     f64            = 36.0, // 0.50 in * 72
    graph_pad:   f64            = 16.0,
    use_pango:   bool           = false,
    nodes:       Node[>..]      = [],
    edges:       Edge[>..]      = [],
    clusters:    Cluster[>..]   = [],
    cells:       LabelCell[>..] = [],
    pts_x:       f64[>..]       = [],
    pts_y:       f64[>..]       = [],
    bb_w:        f64            = 100.0,
    bb_h:        f64            = 100.0,
}

fn reset_graph(g: Graph&) {
    g.pool.clear();
    g.name = Span { .. };
    g.label = Span { .. };
    g.fontname = Span { .. };
    g.fontsize = 14.0;
    g.fontcolor = Color { r: 0.0, g: 0.0, b: 0.0, a: 1.0, valid: true };
    g.bgcolor = Color { r: 1.0, g: 1.0, b: 1.0, a: 1.0, valid: true };
    g.label_top = false;
    g.is_digraph = true;
    g.is_strict = false;
    g.compound = false;
    g.concentrate = false;
    g.rankdir = RankDir.TB;
    g.splines = SplineMode.Spline;
    g.nodesep = 18.0;
    g.ranksep = 36.0;
    g.graph_pad = 16.0;
    g.use_pango = false;
    g.nodes.clear();
    g.edges.clear();
    g.clusters.clear();
    g.cells.clear();
    g.pts_x.clear();
    g.pts_y.clear();
    g.bb_w = 100.0;
    g.bb_h = 100.0;
}

fn pool_put(g: Graph&, s: const u8[:]) -> Span {
    if s.len == 0 { return Span { off: 0, len: 0 }; }
    let off = g.pool.len as! i32;
    g.pool.append(s);
    return Span { off: off, len: s.len as! i32 };
}

inline fn pool_str(g: const Graph&, sp: Span) -> const u8[:] {
    if sp.len <= 0 { return ""; }
    return g.pool[sp.off..sp.off + sp.len];
}

fn find_node(g: const Graph&, name: const u8[:]) -> i32 {
    for n, i in g.nodes {
        if pool_str(g, n.name) == name { return i as! i32; }
    }
    return -1;
}

fn find_cluster(g: const Graph&, name: const u8[:]) -> i32 {
    for c, i in g.clusters {
        if pool_str(g, c.name) == name { return i as! i32; }
    }
    return -1;
}

fn parse_shape(raw: const u8[:]) -> Shape {
    let s = trim_ws(raw);
    if eq_lower(s, "ellipse") { return Shape.Ellipse; }
    if eq_lower(s, "oval") { return Shape.Oval; }
    if eq_lower(s, "circle") { return Shape.Circle; }
    if eq_lower(s, "doublecircle") { return Shape.DoubleCircle; }
    if eq_lower(s, "box") || eq_lower(s, "rect") || eq_lower(s, "rectangle") { return Shape.Box; }
    if eq_lower(s, "square") { return Shape.Square; }
    if eq_lower(s, "diamond") { return Shape.Diamond; }
    if eq_lower(s, "triangle") { return Shape.Triangle; }
    if eq_lower(s, "invtriangle") { return Shape.InvTriangle; }
    if eq_lower(s, "pentagon") { return Shape.Pentagon; }
    if eq_lower(s, "hexagon") { return Shape.Hexagon; }
    if eq_lower(s, "octagon") || eq_lower(s, "doubleoctagon") || eq_lower(s, "tripleoctagon") { return Shape.Octagon; }
    if eq_lower(s, "parallelogram") { return Shape.Parallelogram; }
    if eq_lower(s, "trapezium") { return Shape.Trapezium; }
    if eq_lower(s, "invtrapezium") { return Shape.InvTrapezium; }
    if eq_lower(s, "house") { return Shape.House; }
    if eq_lower(s, "invhouse") { return Shape.InvHouse; }
    if eq_lower(s, "cylinder") { return Shape.Cylinder; }
    if eq_lower(s, "note") { return Shape.Note; }
    if eq_lower(s, "folder") { return Shape.Folder; }
    if eq_lower(s, "component") { return Shape.Component; }
    if eq_lower(s, "tab") { return Shape.Tab; }
    if eq_lower(s, "record") { return Shape.Record; }
    if eq_lower(s, "mrecord") { return Shape.MRecord; }
    if eq_lower(s, "plaintext") || eq_lower(s, "plain") || eq_lower(s, "none") { return Shape.Plaintext; }
    if eq_lower(s, "point") { return Shape.Point; }
    if eq_lower(s, "cds") { return Shape.Cds; }
    if eq_lower(s, "star") { return Shape.Star; }
    return Shape.Ellipse;
}

fn parse_arrow(raw: const u8[:]) -> ArrowType {
    let s = trim_ws(raw);
    if eq_lower(s, "normal") || eq_lower(s, "lnormal") || eq_lower(s, "rnormal") { return ArrowType.Normal; }
    if eq_lower(s, "onormal") || eq_lower(s, "empty") { return ArrowType.ONormal; }
    if eq_lower(s, "vee") || eq_lower(s, "open") { return ArrowType.Vee; }
    if eq_lower(s, "dot") { return ArrowType.Dot; }
    if eq_lower(s, "odot") { return ArrowType.ODot; }
    if eq_lower(s, "diamond") { return ArrowType.Diamond; }
    if eq_lower(s, "odiamond") || eq_lower(s, "ediamond") { return ArrowType.ODiamond; }
    if eq_lower(s, "box") { return ArrowType.Box; }
    if eq_lower(s, "obox") { return ArrowType.OBox; }
    if eq_lower(s, "crow") { return ArrowType.Crow; }
    if eq_lower(s, "tee") { return ArrowType.Tee; }
    if eq_lower(s, "inv") || eq_lower(s, "oinv") { return ArrowType.Inv; }
    if eq_lower(s, "none") { return ArrowType.None; }
    return ArrowType.Normal;
}

fn parse_compass(raw: const u8[:]) -> Compass {
    let s = trim_ws(raw);
    if eq_lower(s, "n") { return Compass.N; }
    if eq_lower(s, "ne") { return Compass.NE; }
    if eq_lower(s, "e") { return Compass.E; }
    if eq_lower(s, "se") { return Compass.SE; }
    if eq_lower(s, "s") { return Compass.S; }
    if eq_lower(s, "sw") { return Compass.SW; }
    if eq_lower(s, "w") { return Compass.W; }
    if eq_lower(s, "nw") { return Compass.NW; }
    if eq_lower(s, "c") { return Compass.C; }
    return Compass.None;
}
