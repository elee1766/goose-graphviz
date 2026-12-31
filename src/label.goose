// Text measurement (pure-Goose built-in metrics + generic compile-time measurer hook),
// Record/Mrecord parser & layout, and HTML `<TABLE>` label parser & layout.
namespace graphviz;

import std;
import math;
import .color;
import .graph;

// Proportional advance widths (in em * 100) for printable ASCII 32..126 (Helvetica/Sans-like).
const ASCII_WIDTHS: u8[95] = [
    28, 28, 35, 56, 56, 89, 67, 19, 33, 33, 39, 58, 28, 33, 28, 28, // ' '..'/'
    56, 56, 56, 56, 56, 56, 56, 56, 56, 56, 28, 28, 58, 58, 58, 56, // '0'..'?'
    101, 67, 67, 72, 72, 67, 61, 78, 72, 28, 50, 67, 56, 83, 72, 78, // '@'..'O'
    67, 78, 72, 67, 61, 72, 67, 94, 67, 67, 61, 28, 28, 28, 47, 56, // 'P'..'_'
    33, 56, 56, 50, 56, 56, 28, 56, 56, 22, 22, 50, 22, 83, 56, 56, // '`'..'o'
    56, 56, 33, 50, 28, 56, 50, 72, 50, 50, 50, 33, 26, 33, 58,     // 'p'..'~'
];

fn measure_line_builtin(text: const u8[:], font_size: f64, bold: bool) -> f64, f64 {
    var ems: f64 = 0.0;
    var i:   i64 = 0;
    let n = text.len;
    while i < n {
        let c = text[i];
        if c >= 32 && c <= 126 {
            ems += ASCII_WIDTHS[c - 32] / 100.0;
            i += 1;
        } else if c < 32 {
            if c == '\t' { ems += 2.0; }
            i += 1;
        } else {
            // UTF-8 multi-byte codepoint
            var step: i64 = 1;
            if (c & 0xE0) == 0xC0 { step = 2; ems += 0.62; }
            else if (c & 0xF0) == 0xE0 { step = 3; ems += 0.95; }
            else if (c & 0xF8) == 0xF0 { step = 4; ems += 1.0; }
            else { ems += 0.6; }
            i += step;
        }
    }
    if bold { ems *= 1.06; }
    let w = ems * font_size;
    let h = font_size * 1.25;
    return w, h;
}

fn measure_line_default(font: const u8[:], size_pt: f64, bold: bool, italic: bool, text: const u8[:]) -> f64, f64 {
    let _ = font;
    let _ = italic;
    if text.len == 0 { return 0.0, size_pt * 1.25; }
    return measure_line_builtin(text, size_pt, bold);
}

// Measure a plain DOT label with `\n`, `\l`, `\r`, or literal newline splits using measurer `M`.
fn measure_multiline_with<M>(font: const u8[:], size_pt: f64, bold: bool, text: const u8[:]) -> f64, f64, i32 {
    if text.len == 0 { return 0.0, size_pt * 1.25, 0; }
    var max_w:   f64 = 0.0;
    var total_h: f64 = 0.0;
    var lines:   i32 = 0;
    var i:       i64 = 0;
    var st:      i64 = 0;
    let n = text.len;
    while i <= n {
        let at_end = i == n;
        let is_nl = !at_end && text[i] == '\n';
        let is_esc_nl = !at_end && text[i] == '\\' && i + 1 < n
            && (text[i + 1] == 'n' || text[i + 1] == 'l' || text[i + 1] == 'r');
        if at_end || is_nl || is_esc_nl {
            let lw, lh = M(font, size_pt, bold, false, text[st..i]);
            if lw > max_w { max_w = lw; }
            total_h += lh;
            lines += 1;
            if is_esc_nl { i += 2; } else { i += 1; }
            st = i;
        } else {
            i += 1;
        }
    }
    if lines == 0 { return 0.0, size_pt * 1.25, 1; }
    return max_w, total_h, lines;
}

fn measure_multiline(g: const Graph&, font: const u8[:], size_pt: f64, bold: bool, text: const u8[:]) -> f64, f64, i32 {
    let _ = g;
    return measure_multiline_with(font, size_pt, bold, text, measure_line_default);
}

// ============================================================================
// Record / Mrecord Label Parser & Box Layout
// ============================================================================

struct RecBox {
    is_leaf: bool = true,
    horiz:   bool = true,
    text:    Span = Span { .. },
    port:    Span = Span { .. },
    first:   i32  = -1,
    next:    i32  = -1,
    min_w:   f64  = 0.0,
    min_h:   f64  = 0.0,
    x:       f64  = 0.0,
    y:       f64  = 0.0,
    w:       f64  = 0.0,
    h:       f64  = 0.0,
}

fn parse_record_leaf(g: Graph&, s: const u8[:], boxes: RecBox[>..]&) -> i32 {
    var i: i64 = 0;
    let n = s.len;
    while i < n && (s[i] == ' ' || s[i] == '\t') { i += 1; }
    var port = Span { .. };
    if i < n && s[i] == '<' {
        i += 1;
        let ps = i;
        while i < n && s[i] != '>' { i += 1; }
        port = pool_put(g, trim_ws(s[ps..i]));
        if i < n && s[i] == '>' { i += 1; }
    }
    // Unescape `\|`, `\{`, `\}`, `\<`, `\>`, `\\`, `\ ` in leaf text
    var txt: u8[>..] = [];
    var k = i;
    while k < n {
        if s[k] == '\\' && k + 1 < n {
            let nx = s[k + 1];
            if nx == '|' || nx == '{' || nx == '}' || nx == '<' || nx == '>' || nx == '\\' || nx == ' ' {
                txt.push(nx);
                k += 2;
                continue;
            }
        }
        txt.push(s[k]);
        k += 1;
    }
    let trimmed = trim_ws(txt);
    let tsp = pool_put(g, trimmed);
    let id = boxes.len as! i32;
    boxes.push(RecBox { is_leaf: true, text: tsp, port: port, .. });
    return id;
}

recursive fn parse_record_seq(g: Graph&, s: const u8[:], pos: i64&, horiz: bool, boxes: RecBox[>..]&) -> i32 {
    let bid = boxes.len as! i32;
    boxes.push(RecBox { is_leaf: false, horiz: horiz, .. });
    var tail: i32 = -1;
    let n = s.len;
    loop {
        let start = pos;
        // Skip leading whitespace before checking `{`
        var ws = pos;
        while ws < n && (s[ws] == ' ' || s[ws] == '\t') { ws += 1; }
        var child: i32 = -1;
        if ws < n && s[ws] == '{' {
            pos = ws + 1;
            child = parse_record_seq(g, s, pos, !horiz, boxes);
            while pos < n && (s[pos] == ' ' || s[pos] == '\t') { pos += 1; }
            if pos < n && s[pos] == '}' { pos += 1; }
            while pos < n && (s[pos] == ' ' || s[pos] == '\t') { pos += 1; }
        } else {
            while pos < n {
                if s[pos] == '\\' && pos + 1 < n { pos += 2; continue; }
                if s[pos] == '|' || s[pos] == '}' { break; }
                pos += 1;
            }
            child = parse_record_leaf(g, s[start..pos], boxes);
        }
        if tail < 0 {
            boxes[bid].first = child;
        } else {
            boxes[tail].next = child;
        }
        tail = child;
        if pos < n && s[pos] == '|' {
            pos += 1;
            continue;
        }
        break;
    }
    return bid;
}

recursive fn measure_rec_box_with<M>(g: const Graph&, font: const u8[:], size_pt: f64, bold: bool, bid: i32, boxes: RecBox[>..]&) {
    if boxes[bid].is_leaf {
        let tw, th, _ = measure_multiline_with(font, size_pt, bold, pool_str(g, boxes[bid].text), M);
        boxes[bid].min_w = if tw + 16.0 > 24.0 { tw + 16.0 } else { 24.0 };
        boxes[bid].min_h = if th + 10.0 > 22.0 { th + 10.0 } else { 22.0 };
        return;
    }
    var sum_w: f64 = 0.0;
    var sum_h: f64 = 0.0;
    var max_w: f64 = 0.0;
    var max_h: f64 = 0.0;
    var ch = boxes[bid].first;
    while ch >= 0 {
        measure_rec_box_with(g, font, size_pt, bold, ch, boxes, M);
        sum_w += boxes[ch].min_w;
        sum_h += boxes[ch].min_h;
        if boxes[ch].min_w > max_w { max_w = boxes[ch].min_w; }
        if boxes[ch].min_h > max_h { max_h = boxes[ch].min_h; }
        ch = boxes[ch].next;
    }
    if boxes[bid].horiz {
        boxes[bid].min_w = sum_w;
        boxes[bid].min_h = max_h;
    } else {
        boxes[bid].min_w = max_w;
        boxes[bid].min_h = sum_h;
    }
}

recursive fn place_rec_box(
    g:     Graph&,
    bid:   i32,
    x:     f64,
    y:     f64,
    w:     f64,
    h:     f64,
    fsize: f64,
    bold:  bool,
    boxes: RecBox[>..]&,
) {
    boxes[bid].x = x;
    boxes[bid].y = y;
    boxes[bid].w = w;
    boxes[bid].h = h;
    if boxes[bid].is_leaf {
        g.cells.push(LabelCell {
            text:        boxes[bid].text,
            port:        boxes[bid].port,
            bold:        bold,
            fontsize:    fsize,
            draw_border: true,
            rel_x:       x,
            rel_y:       y,
            w:           w,
            h:           h,
            ..
        });
        return;
    }
    var cnt: i32 = 0;
    var sum_min: f64 = 0.0;
    var ch = boxes[bid].first;
    while ch >= 0 {
        cnt += 1;
        sum_min += if boxes[bid].horiz { boxes[ch].min_w } else { boxes[ch].min_h };
        ch = boxes[ch].next;
    }
    if cnt == 0 { return; }
    let extra = (if boxes[bid].horiz { w } else { h }) - sum_min;
    let pad_each = if extra > 0.0 { extra / cnt } else { 0.0 };
    var cur = if boxes[bid].horiz { x } else { y };
    ch = boxes[bid].first;
    while ch >= 0 {
        if boxes[bid].horiz {
            let cw = boxes[ch].min_w + pad_each;
            place_rec_box(g, ch, cur, y, cw, h, fsize, bold, boxes);
            cur += cw;
        } else {
            let chgt = boxes[ch].min_h + pad_each;
            place_rec_box(g, ch, x, cur, w, chgt, fsize, bold, boxes);
            cur += chgt;
        }
        ch = boxes[ch].next;
    }
}

fn layout_record_node_with<M>(g: Graph&, nid: i32) {
    let raw = pool_str(g, g.nodes[nid].label);
    let font = pool_str(g, g.nodes[nid].fontname);
    let fsize = g.nodes[nid].fontsize;
    let bold = g.nodes[nid].style == StrokeStyle.Bold;
    // Per Graphviz spec: top-level record splits horizontally for TB/BT, vertically for LR/RL.
    let horiz = g.rankdir == RankDir.TB || g.rankdir == RankDir.BT;
    var boxes: RecBox[>..] = [];
    var pos: i64 = 0;
    let root = parse_record_seq(g, raw, pos, horiz, boxes);
    measure_rec_box_with(g, font, fsize, bold, root, boxes, M);
    let tw = boxes[root].min_w;
    let th = boxes[root].min_h;
    let w = if g.nodes[nid].req_w > tw { g.nodes[nid].req_w } else { tw };
    let h = if g.nodes[nid].req_h > th { g.nodes[nid].req_h } else { th };
    let off = g.cells.len as! i32;
    place_rec_box(g, root, 0.0, 0.0, w, h, fsize, bold, boxes);
    g.nodes[nid].cells_off = off;
    g.nodes[nid].cells_len = (g.cells.len as! i32) - off;
    g.nodes[nid].w = w;
    g.nodes[nid].h = h;
}

// ============================================================================
// HTML-Like `<TABLE>` Label Parser & Grid Layout
// ============================================================================

fn decode_html_entities(s: const u8[:], out: u8[>..]&) {
    var i: i64 = 0;
    let n = s.len;
    while i < n {
        if s[i] == '&' {
            var k = i + 1;
            while k < n && k - i < 12 && s[k] != ';' { k += 1; }
            if k < n && s[k] == ';' {
                let ent = s[i + 1..k];
                if ent == "amp" { out.push('&'); i = k + 1; continue; }
                if ent == "lt" { out.push('<'); i = k + 1; continue; }
                if ent == "gt" { out.push('>'); i = k + 1; continue; }
                if ent == "quot" { out.push('"'); i = k + 1; continue; }
                if ent == "apos" { out.push('\''); i = k + 1; continue; }
                if ent == "nbsp" { out.push(' '); i = k + 1; continue; }
                if ent.len >= 2 && ent[0] == '#' {
                    let cp, ok = parse_int(ent[1..]);
                    if ok && cp >= 32 && cp < 127 {
                        out.push(cp as! u8);
                        i = k + 1;
                        continue;
                    }
                }
            }
        }
        out.push(s[i]);
        i += 1;
    }
}

fn find_html_attr(tag: const u8[:], name: const u8[:]) -> const u8[:] {
    var i: i64 = 0;
    let n = tag.len;
    // Skip tag name
    while i < n && tag[i] != ' ' && tag[i] != '\t' && tag[i] != '\n' && tag[i] != '\r' { i += 1; }
    while i < n {
        while i < n && (tag[i] == ' ' || tag[i] == '\t' || tag[i] == '\n' || tag[i] == '\r') { i += 1; }
        let ks = i;
        while i < n && tag[i] != '=' && tag[i] != ' ' && tag[i] != '\t' && tag[i] != '>' && tag[i] != '/' { i += 1; }
        let ke = i;
        while i < n && (tag[i] == ' ' || tag[i] == '\t') { i += 1; }
        if i >= n || tag[i] != '=' { i += 1; continue; }
        i += 1;
        while i < n && (tag[i] == ' ' || tag[i] == '\t') { i += 1; }
        var vs = i;
        var ve = i;
        if i < n && (tag[i] == '"' || tag[i] == '\'') {
            let q = tag[i];
            i += 1;
            vs = i;
            while i < n && tag[i] != q { i += 1; }
            ve = i;
            if i < n { i += 1; }
        } else {
            vs = i;
            while i < n && tag[i] != ' ' && tag[i] != '\t' && tag[i] != '>' { i += 1; }
            ve = i;
        }
        if eq_lower(tag[ks..ke], name) {
            return tag[vs..ve];
        }
    }
    return "";
}

struct HtmlTd {
    row:         i32   = 0,
    col:         i32   = 0,
    colspan:     i32   = 1,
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
    align:       i32   = 0,
    min_w:       f64   = 0.0,
    min_h:       f64   = 0.0,
}

fn layout_html_node_with<M>(g: Graph&, nid: i32) {
    let raw = pool_str(g, g.nodes[nid].label);
    let font = pool_str(g, g.nodes[nid].fontname);
    let base_fs = g.nodes[nid].fontsize;
    var tds: HtmlTd[>..] = [];
    var has_table = false;
    var cur_row: i32 = -1;
    var cur_col: i32 = 0;
    var in_td = false;
    var tbl_border = true;
    var tbl_bg = Color { .. };
    var has_tbl_bg = false;
    var cellpad: f64 = 6.0;

    var cur_td = HtmlTd { fontsize: base_fs, .. };
    var txt_buf: u8[>..] = [];
    var cur_bold = false;
    var cur_italic = false;

    var i: i64 = 0;
    let n = raw.len;
    while i < n {
        if raw[i] == '<' {
            // Skip HTML comment `<!-- ... -->`
            if i + 3 < n && raw[i + 1] == '!' && raw[i + 2] == '-' && raw[i + 3] == '-' {
                i += 4;
                while i + 2 < n && !(raw[i] == '-' && raw[i + 1] == '-' && raw[i + 2] == '>') { i += 1; }
                i += 3;
                continue;
            }
            let ts = i + 1;
            var te = ts;
            while te < n && raw[te] != '>' { te += 1; }
            let tag = trim_ws(raw[ts..te]);
            i = if te < n { te + 1 } else { n };

            var is_close = false;
            var tname_s: i64 = 0;
            if tag.len > 0 && tag[0] == '/' { is_close = true; tname_s = 1; }
            var tname_e = tname_s;
            while tname_e < tag.len && tag[tname_e] != ' ' && tag[tname_e] != '\t' && tag[tname_e] != '\n' && tag[tname_e] != '/' {
                tname_e += 1;
            }
            let tname = tag[tname_s..tname_e];

            if eq_lower(tname, "table") && !is_close {
                has_table = true;
                let b_attr = find_html_attr(tag, "border");
                if b_attr == "0" { tbl_border = false; }
                let bg_attr = find_html_attr(tag, "bgcolor");
                if bg_attr.len > 0 {
                    let c = parse_color(bg_attr);
                    if c.valid { tbl_bg = c; has_tbl_bg = true; }
                }
                let cp_attr = find_html_attr(tag, "cellpadding");
                if cp_attr.len > 0 {
                    let cp, ok = parse_float(cp_attr);
                    if ok && cp >= 0.0 { cellpad = cp + 2.0; }
                }
            } else if eq_lower(tname, "tr") && !is_close {
                cur_row += 1;
                cur_col = 0;
            } else if eq_lower(tname, "td") && !is_close {
                if cur_row < 0 { cur_row = 0; cur_col = 0; }
                in_td = true;
                txt_buf.clear();
                cur_bold = false;
                cur_italic = false;
                var cs: i32 = 1;
                let cs_attr = find_html_attr(tag, "colspan");
                if cs_attr.len > 0 {
                    let v, ok = parse_int(cs_attr);
                    if ok && v >= 1 { cs = v as! i32; }
                }
                let p_attr = find_html_attr(tag, "port");
                let bg_attr = find_html_attr(tag, "bgcolor");
                let b_attr = find_html_attr(tag, "border");
                let al_attr = find_html_attr(tag, "align");
                var td_bg = tbl_bg;
                var td_has_bg = has_tbl_bg;
                if bg_attr.len > 0 {
                    let c = parse_color(bg_attr);
                    if c.valid { td_bg = c; td_has_bg = true; }
                }
                var al: i32 = 0;
                if eq_lower(al_attr, "left") { al = 1; }
                else if eq_lower(al_attr, "right") { al = 2; }
                cur_td = HtmlTd {
                    row:         cur_row,
                    col:         cur_col,
                    colspan:     cs,
                    port:        pool_put(g, p_attr),
                    bg:          td_bg,
                    has_bg:      td_has_bg,
                    fontsize:    base_fs,
                    draw_border: if b_attr == "0" { false } else { tbl_border },
                    align:       al,
                    ..
                };
            } else if eq_lower(tname, "td") && is_close && in_td {
                cur_td.text = pool_put(g, trim_ws(txt_buf));
                tds.push(cur_td);
                cur_col += cur_td.colspan;
                in_td = false;
            } else if eq_lower(tname, "br") {
                txt_buf.push('\n');
            } else if eq_lower(tname, "b") {
                if !is_close {
                    cur_bold = true;
                    if in_td { cur_td.bold = true; }
                } else {
                    cur_bold = false;
                }
            } else if eq_lower(tname, "i") {
                if !is_close {
                    cur_italic = true;
                    if in_td { cur_td.italic = true; }
                } else {
                    cur_italic = false;
                }
            } else if eq_lower(tname, "font") && !is_close {
                let c_attr = find_html_attr(tag, "color");
                if c_attr.len > 0 && in_td {
                    let c = parse_color(c_attr);
                    if c.valid { cur_td.fg = c; cur_td.has_fg = true; }
                }
                let ps_attr = find_html_attr(tag, "point-size");
                if ps_attr.len > 0 && in_td {
                    let ps, ok = parse_float(ps_attr);
                    if ok && ps > 1.0 { cur_td.fontsize = ps; }
                }
            }
        } else {
            let st = i;
            while i < n && raw[i] != '<' { i += 1; }
            decode_html_entities(raw[st..i], txt_buf);
        }
    }

    if !has_table || tds.len == 0 {
        // Plain rich HTML text (e.g. `<B>hello</B><BR/>world`): strip tags and measure as multiline text!
        let clean = pool_put(g, trim_ws(txt_buf));
        g.nodes[nid].label = clean;
        g.nodes[nid].is_html = false;
        let tw, th, _ = measure_multiline_with(font, base_fs, cur_bold, pool_str(g, clean), M);
        g.nodes[nid].w = if tw + 24.0 > 54.0 { tw + 24.0 } else { 54.0 };
        g.nodes[nid].h = if th + 14.0 > 36.0 { th + 14.0 } else { 36.0 };
        return;
    }

    // Compute grid dimensions (rows × cols)
    var nrows: i32 = 0;
    var ncols: i32 = 0;
    for k in tds.len {
        let r1 = tds[k].row + 1;
        let c1 = tds[k].col + tds[k].colspan;
        if r1 > nrows { nrows = r1; }
        if c1 > ncols { ncols = c1; }
        let tw, th, _ = measure_multiline_with(font, tds[k].fontsize, tds[k].bold, pool_str(g, tds[k].text), M);
        tds[k].min_w = tw + cellpad * 2.0;
        tds[k].min_h = th + cellpad * 1.5;
        if tds[k].min_w < 18.0 { tds[k].min_w = 18.0; }
        if tds[k].min_h < 18.0 { tds[k].min_h = 18.0; }
    }

    var col_w: f64[>..] = [];
    var row_h: f64[>..] = [];
    col_w.resize(ncols, 18.0);
    row_h.resize(nrows, 18.0);

    // Pass 1: single-column cells determine base column widths & row heights
    for td in tds {
        if td.min_h > row_h[td.row] { row_h[td.row] = td.min_h; }
        if td.colspan == 1 && td.min_w > col_w[td.col] {
            col_w[td.col] = td.min_w;
        }
    }
    // Pass 2: colspan > 1 cells expand spanned columns proportionally
    for td in tds {
        if td.colspan > 1 {
            var span_w: f64 = 0.0;
            for c in td.col..td.col + td.colspan { span_w += col_w[c]; }
            if td.min_w > span_w {
                let extra = (td.min_w - span_w) / td.colspan;
                for c in td.col..td.col + td.colspan { col_w[c] += extra; }
            }
        }
    }

    var col_x: f64[>..] = [];
    var row_y: f64[>..] = [];
    col_x.resize(ncols + 1, 0.0);
    row_y.resize(nrows + 1, 0.0);
    for c in ncols { col_x[c + 1] = col_x[c] + col_w[c]; }
    for r in nrows { row_y[r + 1] = row_y[r] + row_h[r]; }

    let total_w = col_x[ncols];
    let total_h = row_y[nrows];
    let off = g.cells.len as! i32;
    for td in tds {
        let cx = col_x[td.col];
        let cy = row_y[td.row];
        let cw = col_x[td.col + td.colspan] - cx;
        let ch = row_h[td.row];
        g.cells.push(LabelCell {
            text:        td.text,
            port:        td.port,
            bg:          td.bg,
            fg:          td.fg,
            has_bg:      td.has_bg,
            has_fg:      td.has_fg,
            bold:        td.bold,
            italic:      td.italic,
            fontsize:    td.fontsize,
            draw_border: td.draw_border,
            align:       td.align,
            rel_x:       cx,
            rel_y:       cy,
            w:           cw,
            h:           ch,
        });
    }
    g.nodes[nid].cells_off = off;
    g.nodes[nid].cells_len = (g.cells.len as! i32) - off;
    g.nodes[nid].w = total_w;
    g.nodes[nid].h = total_h;
    // HTML `<TABLE>` labels render cleanly without an outer ellipse unless explicitly shaped
    if g.nodes[nid].shape == Shape.Ellipse {
        g.nodes[nid].shape = Shape.Plaintext;
    }
}

// Compute `(w, h)` for every node (and edge label) in `g` using compile-time measurer `M`.
fn measure_all_nodes_with<M>(g: Graph&) {
    for i in g.nodes.len {
        let nid = i as! i32;
        if g.nodes[nid].shape == Shape.Point {
            g.nodes[nid].w = if g.nodes[nid].req_w > 0.0 { g.nodes[nid].req_w } else { 7.2 };
            g.nodes[nid].h = if g.nodes[nid].req_h > 0.0 { g.nodes[nid].req_h } else { 7.2 };
            continue;
        }
        if g.nodes[nid].is_html {
            layout_html_node_with(g, nid, M);
            continue;
        }
        if g.nodes[nid].shape == Shape.Record || g.nodes[nid].shape == Shape.MRecord {
            layout_record_node_with(g, nid, M);
            continue;
        }
        let lbl = if g.nodes[nid].has_label { pool_str(g, g.nodes[nid].label) } else { pool_str(g, g.nodes[nid].name) };
        let font = pool_str(g, g.nodes[nid].fontname);
        let fsize = g.nodes[nid].fontsize;
        let bold = g.nodes[nid].style == StrokeStyle.Bold;
        let tw, th, _ = measure_multiline_with(font, fsize, bold, lbl, M);

        var pad_x = g.nodes[nid].margin_x * 2.0 + 8.0;
        var pad_y = g.nodes[nid].margin_y * 2.0 + 6.0;
        var w = tw + pad_x;
        var h = th + pad_y;

        match g.nodes[nid].shape {
            Ellipse, Oval => {
                // Inscribe text box inside ellipse (sqrt(2) factor)
                w = tw * 1.38 + pad_x;
                h = th * 1.42 + pad_y;
            },
            Diamond => {
                w = tw * 1.65 + pad_x * 1.5;
                h = th * 1.85 + pad_y * 1.5;
            },
            Circle, DoubleCircle => {
                let d = sqrt(w * w + h * h) * 1.05;
                w = d;
                h = d;
                if g.nodes[nid].shape == Shape.DoubleCircle { w += 10.0; h += 10.0; }
            },
            Square => {
                let s = if w > h { w } else { h };
                w = s;
                h = s;
            },
            Triangle, InvTriangle => {
                w = tw * 1.7 + pad_x;
                h = th * 1.7 + pad_y;
            },
            Hexagon, Octagon, Pentagon, Parallelogram, Trapezium, InvTrapezium => {
                w = tw * 1.28 + pad_x;
                h = th * 1.22 + pad_y;
            },
            Cylinder => {
                h += 14.0;
            },
            Plaintext => {
                w = tw + 8.0;
                h = th + 4.0;
            },
            _ => {},
        }

        if g.nodes[nid].shape != Shape.Plaintext {
            if w < 54.0 { w = 54.0; }
            if h < 36.0 { h = 36.0; }
        }
        if g.nodes[nid].req_w > 0.0 && (g.nodes[nid].fixedsize || g.nodes[nid].req_w > w) {
            w = g.nodes[nid].req_w;
        }
        if g.nodes[nid].req_h > 0.0 && (g.nodes[nid].fixedsize || g.nodes[nid].req_h > h) {
            h = g.nodes[nid].req_h;
        }
        g.nodes[nid].w = w;
        g.nodes[nid].h = h;
    }

    // Measure edge labels
    for i in g.edges.len {
        if g.edges[i].label.len > 0 {
            let lw, lh, _ = measure_multiline_with(
                pool_str(g, g.edges[i].fontname),
                g.edges[i].fontsize,
                false,
                pool_str(g, g.edges[i].label),
                M,
            );
            g.edges[i].label_w = lw + 6.0;
            g.edges[i].label_h = lh + 4.0;
        }
    }
}

// Compute `(w, h)` for every node (and edge label) in `g` using pure-Goose built-in font metrics.
fn measure_all_nodes(g: Graph&) {
    measure_all_nodes_with(g, measure_line_default);
}

// Find the `(cx, cy, w, h)` box of a named port cell inside node `nid`, or `(node.x, node.y, node.w, node.h), false`.
fn find_node_port(g: const Graph&, nid: i32, port: const u8[:]) -> f64, f64, f64, f64, bool {
    let nd = g.nodes[nid];
    if port.len == 0 || nd.cells_len <= 0 {
        return nd.x, nd.y, nd.w, nd.h, false;
    }
    let nx0 = nd.x - nd.w * 0.5;
    let ny0 = nd.y - nd.h * 0.5;
    for k in 0..nd.cells_len {
        let cell = g.cells[nd.cells_off + k];
        if cell.port.len > 0 && pool_str(g, cell.port) == port {
            return nx0 + cell.rel_x + cell.w * 0.5, ny0 + cell.rel_y + cell.h * 0.5, cell.w, cell.h, true;
        }
    }
    return nd.x, nd.y, nd.w, nd.h, false;
}
