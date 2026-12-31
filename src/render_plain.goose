// Graphviz `plain` format and structured JSON layout serializers.
namespace graphviz;

import std;
import .color;
import .graph;
import .label;
import .render_svg;

fn plain_push_f(out: u8[>..]&, v: f64) {
    // 4 decimal places in inches
    var x = v;
    if x < 0.0 {
        out.push('-');
        x = -x;
    }
    let scaled = (x * 10000.0 + 0.5) as! i64;
    let whole = scaled / 10000;
    let frac = scaled % 10000;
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
        var d: u8[4] = [
            ('0' + ((frac / 1000) % 10)) as! u8,
            ('0' + ((frac / 100) % 10)) as! u8,
            ('0' + ((frac / 10) % 10)) as! u8,
            ('0' + (frac % 10)) as! u8,
        ];
        var len: i32 = 4;
        while len > 1 && d[len - 1] == '0' { len -= 1; }
        for k in len { out.push(d[k]); }
    }
}

fn plain_push_i(out: u8[>..]&, v: i64) {
    var x = v;
    if x < 0 { out.push('-'); x = -x; }
    if x == 0 { out.push('0'); return; }
    var tmp: u8[..32] = [];
    while x > 0 { tmp.push(('0' + (x % 10)) as! u8); x /= 10; }
    var k = tmp.len - 1;
    while k >= 0 { out.push(tmp[k]); k -= 1; }
}

fn plain_push_tok(out: u8[>..]&, s: const u8[:]) {
    var need_q = s.len == 0;
    for c in s {
        if c == ' ' || c == '\t' || c == '"' || c == '\n' || c == '\\' { need_q = true; break; }
    }
    if !need_q {
        out.append(s);
        return;
    }
    out.push('"');
    for c in s {
        if c == '"' { out.append("\\\""); }
        else if c == '\n' { out.append("\\n"); }
        else { out.push(c); }
    }
    out.push('"');
}

fn shape_name(s: Shape) -> const u8[:] {
    match s {
        Ellipse => { return "ellipse"; },
        Oval => { return "oval"; },
        Circle => { return "circle"; },
        DoubleCircle => { return "doublecircle"; },
        Box => { return "box"; },
        Square => { return "square"; },
        Diamond => { return "diamond"; },
        Triangle => { return "triangle"; },
        InvTriangle => { return "invtriangle"; },
        Pentagon => { return "pentagon"; },
        Hexagon => { return "hexagon"; },
        Octagon => { return "octagon"; },
        Parallelogram => { return "parallelogram"; },
        Trapezium => { return "trapezium"; },
        InvTrapezium => { return "invtrapezium"; },
        House => { return "house"; },
        InvHouse => { return "invhouse"; },
        Cylinder => { return "cylinder"; },
        Note => { return "note"; },
        Folder => { return "folder"; },
        Component => { return "component"; },
        Tab => { return "tab"; },
        Record => { return "record"; },
        MRecord => { return "Mrecord"; },
        Plaintext => { return "plaintext"; },
        Point => { return "point"; },
        Cds => { return "cds"; },
        Star => { return "star"; },
    }
}

fn style_name(st: StrokeStyle, filled: bool) -> const u8[:] {
    if filled { return "filled"; }
    match st {
        Solid => { return "solid"; },
        Dashed => { return "dashed"; },
        Dotted => { return "dotted"; },
        Invis => { return "invis"; },
        Bold => { return "bold"; },
    }
}

// Emits official Graphviz `plain` layout format (inches, origin bottom-left).
fn render_plain(g: const Graph&, out: u8[>..]&) {
    let w_in = g.bb_w / 72.0;
    let h_in = g.bb_h / 72.0;
    out.append("graph 1 ");
    plain_push_f(out, w_in); out.push(' ');
    plain_push_f(out, h_in); out.push('\n');

    for n in g.nodes {
        out.append("node ");
        plain_push_tok(out, pool_str(g, n.name)); out.push(' ');
        plain_push_f(out, n.x / 72.0); out.push(' ');
        plain_push_f(out, (g.bb_h - n.y) / 72.0); out.push(' ');
        plain_push_f(out, n.w / 72.0); out.push(' ');
        plain_push_f(out, n.h / 72.0); out.push(' ');
        let lbl = if n.has_label { pool_str(g, n.label) } else { pool_str(g, n.name) };
        plain_push_tok(out, lbl); out.push(' ');
        out.append(style_name(n.style, n.filled)); out.push(' ');
        out.append(shape_name(n.shape)); out.push(' ');
        format_hex_color(n.color, out); out.push(' ');
        format_hex_color(if n.has_fill { n.fillcolor } else { n.color }, out);
        out.push('\n');
    }

    for e in g.edges {
        if e.src < 0 || e.dst < 0 { continue; }
        out.append("edge ");
        plain_push_tok(out, pool_str(g, g.nodes[e.src].name)); out.push(' ');
        plain_push_tok(out, pool_str(g, g.nodes[e.dst].name)); out.push(' ');
        plain_push_i(out, e.pts_len);
        for k in 0..e.pts_len {
            out.push(' ');
            plain_push_f(out, g.pts_x[e.pts_off + k] / 72.0);
            out.push(' ');
            plain_push_f(out, (g.bb_h - g.pts_y[e.pts_off + k]) / 72.0);
        }
        if e.has_label_p && e.label.len > 0 {
            out.push(' ');
            plain_push_tok(out, pool_str(g, e.label));
            out.push(' ');
            plain_push_f(out, e.label_x / 72.0);
            out.push(' ');
            plain_push_f(out, (g.bb_h - e.label_y) / 72.0);
        }
        out.push(' ');
        out.append(style_name(e.style, false)); out.push(' ');
        format_hex_color(e.color, out);
        out.push('\n');
    }
    out.append("stop\n");
}

fn json_push_str(out: u8[>..]&, s: const u8[:]) {
    out.push('"');
    for c in s {
        if c == '"' { out.append("\\\""); }
        else if c == '\\' { out.append("\\\\"); }
        else if c == '\n' { out.append("\\n"); }
        else if c == '\r' { out.append("\\r"); }
        else if c == '\t' { out.append("\\t"); }
        else if c < 32 { out.push(' '); }
        else { out.push(c); }
    }
    out.push('"');
}

// Emits structured JSON representation of the laid-out graph (points, origin top-left).
fn render_json(g: const Graph&, out: u8[>..]&) {
    out.append("{\"name\":"); json_push_str(out, pool_str(g, g.name));
    out.append(",\"directed\":"); out.append(if g.is_digraph { "true" } else { "false" });
    out.append(",\"width\":"); svg_push_f(out, g.bb_w);
    out.append(",\"height\":"); svg_push_f(out, g.bb_h);

    out.append(",\"clusters\":[");
    var first_c = true;
    for c, ci in g.clusters {
        if !c.is_cluster || !c.has_box { continue; }
        if !first_c { out.push(','); }
        first_c = false;
        out.append("{\"id\":"); plain_push_i(out, ci);
        out.append(",\"name\":"); json_push_str(out, pool_str(g, c.name));
        out.append(",\"label\":"); json_push_str(out, pool_str(g, c.label));
        out.append(",\"x\":"); svg_push_f(out, c.x);
        out.append(",\"y\":"); svg_push_f(out, c.y);
        out.append(",\"w\":"); svg_push_f(out, c.w);
        out.append(",\"h\":"); svg_push_f(out, c.h);
        out.push('}');
    }

    out.append("],\"nodes\":[");
    for n, ni in g.nodes {
        if ni > 0 { out.push(','); }
        out.append("{\"id\":"); plain_push_i(out, ni);
        out.append(",\"name\":"); json_push_str(out, pool_str(g, n.name));
        let lbl = if n.has_label { pool_str(g, n.label) } else { pool_str(g, n.name) };
        out.append(",\"label\":"); json_push_str(out, lbl);
        out.append(",\"shape\":"); json_push_str(out, shape_name(n.shape));
        out.append(",\"x\":"); svg_push_f(out, n.x);
        out.append(",\"y\":"); svg_push_f(out, n.y);
        out.append(",\"w\":"); svg_push_f(out, n.w);
        out.append(",\"h\":"); svg_push_f(out, n.h);
        out.append(",\"rank\":"); plain_push_i(out, n.rank);
        out.append(",\"cluster\":"); plain_push_i(out, n.cluster);
        out.push('}');
    }

    out.append("],\"edges\":[");
    for e, ei in g.edges {
        if ei > 0 { out.push(','); }
        out.append("{\"src\":"); plain_push_i(out, e.src);
        out.append(",\"dst\":"); plain_push_i(out, e.dst);
        out.append(",\"label\":"); json_push_str(out, pool_str(g, e.label));
        out.append(",\"is_cubic\":"); out.append(if e.is_cubic { "true" } else { "false" });
        out.append(",\"points\":[");
        for k in 0..e.pts_len {
            if k > 0 { out.push(','); }
            out.push('['); svg_push_f(out, g.pts_x[e.pts_off + k]);
            out.push(','); svg_push_f(out, g.pts_y[e.pts_off + k]); out.push(']');
        }
        out.append("]}");
    }
    out.append("]}\n");
}
