// Graphviz color parser: #RGB, #RGBA, #RRGGBB, #RRGGBBAA, HSV (h,s,v), X11 named colors, gray0..100.
namespace graphviz;

import std;

struct Color {
    r:     f64  = 0.0,
    g:     f64  = 0.0,
    b:     f64  = 0.0,
    a:     f64  = 1.0,
    valid: bool = false,
}

inline fn color_rgb(r: u8, g: u8, b: u8) -> Color {
    Color { r: r / 255.0, g: g / 255.0, b: b / 255.0, a: 1.0, valid: true }
}

inline fn color_rgba(r: u8, g: u8, b: u8, a: u8) -> Color {
    Color {
        r:     r / 255.0,
        g:     g / 255.0,
        b:     b / 255.0,
        a:     a / 255.0,
        valid: true,
    }
}

fn parse_float(raw: const u8[:]) -> f64, bool {
    let s = trim_ws(raw);
    if s.len == 0 { return 0.0, false; }
    var i: i64 = 0;
    var neg = false;
    if s[i] == '-' { neg = true; i += 1; }
    else if s[i] == '+' { i += 1; }
    var val: f64 = 0.0;
    var digits: i32 = 0;
    while i < s.len && s[i] >= '0' && s[i] <= '9' {
        val = val * 10.0 + (s[i] - '0');
        digits += 1;
        i += 1;
    }
    if i < s.len && s[i] == '.' {
        i += 1;
        var frac: f64 = 0.1;
        while i < s.len && s[i] >= '0' && s[i] <= '9' {
            val += (s[i] - '0') * frac;
            frac *= 0.1;
            digits += 1;
            i += 1;
        }
    }
    if digits == 0 { return 0.0, false; }
    if i < s.len && (s[i] == 'e' || s[i] == 'E') {
        i += 1;
        var eneg = false;
        if i < s.len && s[i] == '-' { eneg = true; i += 1; }
        else if i < s.len && s[i] == '+' { i += 1; }
        var exp: i32 = 0;
        var edig: i32 = 0;
        while i < s.len && s[i] >= '0' && s[i] <= '9' {
            exp = exp * 10 + (s[i] - '0');
            edig += 1;
            i += 1;
        }
        if edig == 0 { return 0.0, false; }
        if eneg { exp = -exp; }
        val *= pow(10.0, exp * 1.0);
    }
    if i != s.len { return 0.0, false; }
    if neg { val = -val; }
    return val, true;
}

inline fn color_black() -> Color { color_rgb(0, 0, 0) }
inline fn color_white() -> Color { color_rgb(255, 255, 255) }
inline fn color_none() -> Color { Color { r: 0.0, g: 0.0, b: 0.0, a: 0.0, valid: true } }

fn hex_nibble(c: u8) -> i32 {
    if c >= '0' && c <= '9' { return c - '0'; }
    if c >= 'a' && c <= 'f' { return ((c - 'a') as! i32) + 10; }
    if c >= 'A' && c <= 'F' { return ((c - 'A') as! i32) + 10; }
    return -1;
}

fn hex_byte(a: u8, b: u8) -> i32 {
    let hi = hex_nibble(a);
    let lo = hex_nibble(b);
    if hi < 0 || lo < 0 { return -1; }
    return (hi << 4) | lo;
}

fn trim_ws(s: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = s.len;
    while lo < hi && (s[lo] == ' ' || s[lo] == '\t' || s[lo] == '\n' || s[lo] == '\r') { lo += 1; }
    while hi > lo && (s[hi - 1] == ' ' || s[hi - 1] == '\t' || s[hi - 1] == '\n' || s[hi - 1] == '\r') { hi -= 1; }
    return s[lo..hi];
}

fn eq_lower(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        var c = a[i];
        if c >= 'A' && c <= 'Z' { c = c - 'A' + 'a'; }
        if c != b[i] { return false; }
    }
    return true;
}

fn parse_hsv_color(s: const u8[:]) -> Color {
    // Parse "h,s,v" or "h s v" where each component is in [0, 1]
    var vals: f64[3] = [0.0; 3];
    var vi:   i64    = 0;
    var i:    i64    = 0;
    let n = s.len;
    while i < n && vi < 3 {
        while i < n && (s[i] == ' ' || s[i] == '\t' || s[i] == ',') { i += 1; }
        let st = i;
        while i < n && s[i] != ' ' && s[i] != '\t' && s[i] != ',' { i += 1; }
        if i <= st { break; }
        let v, ok = parse_float(s[st..i]);
        if !ok { return Color { .. }; }
        vals[vi] = v;
        vi += 1;
    }
    if vi != 3 { return Color { .. }; }
    var h = vals[0];
    while h < 0.0 { h += 1.0; }
    while h >= 1.0 { h -= 1.0; }
    let sat = if vals[1] < 0.0 { 0.0 } else if vals[1] > 1.0 { 1.0 } else { vals[1] };
    let val = if vals[2] < 0.0 { 0.0 } else if vals[2] > 1.0 { 1.0 } else { vals[2] };
    let hf = h * 6.0;
    let hi = (hf as! i64) % 6;
    let f = hf - hi;
    let p = val * (1.0 - sat);
    let q = val * (1.0 - f * sat);
    let t = val * (1.0 - (1.0 - f) * sat);
    if hi == 0 { return Color { r: val, g: t, b: p, a: 1.0, valid: true }; }
    if hi == 1 { return Color { r: q, g: val, b: p, a: 1.0, valid: true }; }
    if hi == 2 { return Color { r: p, g: val, b: t, a: 1.0, valid: true }; }
    if hi == 3 { return Color { r: p, g: q, b: val, a: 1.0, valid: true }; }
    if hi == 4 { return Color { r: t, g: p, b: val, a: 1.0, valid: true }; }
    return Color { r: val, g: p, b: q, a: 1.0, valid: true };
}

fn parse_color(raw: const u8[:]) -> Color {
    // Take first color if Graphviz color list `c1:c2`
    var s = trim_ws(raw);
    for i in s.len {
        if s[i] == ':' { s = trim_ws(s[..i]); break; }
    }
    if s.len == 0 { return Color { .. }; }
    // Strip leading `/scheme/` prefix if present
    if s[0] == '/' {
        var k: i64 = 1;
        while k < s.len && s[k] != '/' { k += 1; }
        if k + 1 < s.len { s = s[k + 1..]; }
    }

    if s[0] == '#' {
        if s.len == 4 || s.len == 5 {
            let r = hex_nibble(s[1]);
            let g = hex_nibble(s[2]);
            let b = hex_nibble(s[3]);
            let a = if s.len == 5 { hex_nibble(s[4]) } else { 15 };
            if r < 0 || g < 0 || b < 0 || a < 0 { return Color { .. }; }
            return color_rgba(((r << 4) | r) as! u8, ((g << 4) | g) as! u8, ((b << 4) | b) as! u8, ((a << 4) | a) as! u8);
        }
        if s.len == 7 || s.len == 9 {
            let r = hex_byte(s[1], s[2]);
            let g = hex_byte(s[3], s[4]);
            let b = hex_byte(s[5], s[6]);
            let a = if s.len == 9 { hex_byte(s[7], s[8]) } else { 255 };
            if r < 0 || g < 0 || b < 0 || a < 0 { return Color { .. }; }
            return color_rgba(r as! u8, g as! u8, b as! u8, a as! u8);
        }
        return Color { .. };
    }

    if (s[0] >= '0' && s[0] <= '9') || s[0] == '.' {
        return parse_hsv_color(s);
    }

    // Lowercase copy (up to 32 bytes) for fast named lookup
    var buf: u8[..32] = "";
    for c in s {
        if c == '_' || c == ' ' { continue; }
        if buf.len >= buf.cap { break; }
        buf.push(if c >= 'A' && c <= 'Z' { c - 'A' + 'a' } else { c });
    }
    let name: const u8[:] = buf;

    if name == "none" || name == "transparent" { return color_none(); }
    if name == "black" { return color_rgb(0, 0, 0); }
    if name == "white" { return color_rgb(255, 255, 255); }
    if name == "red" { return color_rgb(255, 0, 0); }
    if name == "green" { return color_rgb(0, 128, 0); }
    if name == "lime" { return color_rgb(0, 255, 0); }
    if name == "blue" { return color_rgb(0, 0, 255); }
    if name == "yellow" { return color_rgb(255, 255, 0); }
    if name == "cyan" || name == "aqua" { return color_rgb(0, 255, 255); }
    if name == "magenta" || name == "fuchsia" { return color_rgb(255, 0, 255); }
    if name == "gray" || name == "grey" { return color_rgb(190, 190, 190); }
    if name == "lightgray" || name == "lightgrey" { return color_rgb(211, 211, 211); }
    if name == "darkgray" || name == "darkgrey" { return color_rgb(169, 169, 169); }
    if name == "dimgray" || name == "dimgrey" { return color_rgb(105, 105, 105); }
    if name == "silver" { return color_rgb(192, 192, 192); }
    if name == "gainsboro" { return color_rgb(220, 220, 220); }
    if name == "whitesmoke" { return color_rgb(245, 245, 245); }
    if name == "snow" { return color_rgb(255, 250, 250); }
    if name == "orange" { return color_rgb(255, 165, 0); }
    if name == "darkorange" { return color_rgb(255, 140, 0); }
    if name == "gold" { return color_rgb(255, 215, 0); }
    if name == "purple" { return color_rgb(160, 32, 240); }
    if name == "violet" { return color_rgb(238, 130, 238); }
    if name == "indigo" { return color_rgb(75, 0, 130); }
    if name == "navy" || name == "navyblue" { return color_rgb(0, 0, 128); }
    if name == "darkblue" { return color_rgb(0, 0, 139); }
    if name == "royalblue" { return color_rgb(65, 105, 225); }
    if name == "steelblue" { return color_rgb(70, 130, 180); }
    if name == "lightsteelblue" { return color_rgb(176, 196, 222); }
    if name == "cornflowerblue" { return color_rgb(100, 149, 237); }
    if name == "dodgerblue" { return color_rgb(30, 144, 255); }
    if name == "deepskyblue" { return color_rgb(0, 191, 255); }
    if name == "skyblue" { return color_rgb(135, 206, 235); }
    if name == "lightblue" { return color_rgb(173, 216, 230); }
    if name == "aliceblue" { return color_rgb(240, 248, 255); }
    if name == "azure" { return color_rgb(240, 255, 255); }
    if name == "lightcyan" { return color_rgb(224, 255, 255); }
    if name == "teal" { return color_rgb(0, 128, 128); }
    if name == "turquoise" { return color_rgb(64, 224, 208); }
    if name == "aquamarine" { return color_rgb(127, 255, 212); }
    if name == "darkgreen" { return color_rgb(0, 100, 0); }
    if name == "forestgreen" { return color_rgb(34, 139, 34); }
    if name == "seagreen" { return color_rgb(46, 139, 87); }
    if name == "mediumseagreen" { return color_rgb(60, 179, 113); }
    if name == "limegreen" { return color_rgb(50, 205, 50); }
    if name == "lightgreen" || name == "palegreen" { return color_rgb(144, 238, 144); }
    if name == "honeydew" { return color_rgb(240, 255, 240); }
    if name == "mintcream" { return color_rgb(245, 255, 250); }
    if name == "olive" { return color_rgb(128, 128, 0); }
    if name == "lightyellow" { return color_rgb(255, 255, 224); }
    if name == "lightgoldenrodyellow" { return color_rgb(250, 250, 210); }
    if name == "lemonchiffon" { return color_rgb(255, 250, 205); }
    if name == "cornsilk" { return color_rgb(255, 248, 220); }
    if name == "ivory" { return color_rgb(255, 255, 240); }
    if name == "beige" { return color_rgb(245, 245, 220); }
    if name == "wheat" { return color_rgb(245, 222, 179); }
    if name == "khaki" { return color_rgb(240, 230, 140); }
    if name == "tan" { return color_rgb(210, 180, 140); }
    if name == "brown" { return color_rgb(165, 42, 42); }
    if name == "sienna" { return color_rgb(160, 82, 45); }
    if name == "chocolate" { return color_rgb(210, 105, 30); }
    if name == "peru" { return color_rgb(205, 133, 63); }
    if name == "crimson" { return color_rgb(220, 20, 60); }
    if name == "firebrick" { return color_rgb(178, 34, 34); }
    if name == "darkred" { return color_rgb(139, 0, 0); }
    if name == "maroon" { return color_rgb(176, 48, 96); }
    if name == "salmon" { return color_rgb(250, 128, 114); }
    if name == "lightsalmon" { return color_rgb(255, 160, 122); }
    if name == "tomato" { return color_rgb(255, 99, 71); }
    if name == "coral" { return color_rgb(255, 127, 80); }
    if name == "lightcoral" { return color_rgb(240, 128, 128); }
    if name == "pink" { return color_rgb(255, 192, 203); }
    if name == "lightpink" { return color_rgb(255, 182, 193); }
    if name == "hotpink" { return color_rgb(255, 105, 180); }
    if name == "deeppink" { return color_rgb(255, 20, 147); }
    if name == "lavender" { return color_rgb(230, 230, 250); }
    if name == "thistle" { return color_rgb(216, 191, 216); }
    if name == "plum" { return color_rgb(221, 160, 221); }
    if name == "orchid" { return color_rgb(218, 112, 214); }
    if name == "slateblue" { return color_rgb(106, 90, 205); }
    if name == "slategray" || name == "slategrey" { return color_rgb(112, 128, 144); }
    if name == "darkslategray" || name == "darkslategrey" { return color_rgb(47, 79, 79); }
    if name == "linen" { return color_rgb(250, 240, 230); }
    if name == "mistyrose" { return color_rgb(255, 228, 225); }
    if name == "seashell" { return color_rgb(255, 245, 238); }

    // Support X11 `gray0`..`gray100` / `grey0`..`grey100`
    if name.len >= 5 && (name[..4] == "gray" || name[..4] == "grey") {
        let pct, ok = parse_int(name[4..]);
        if ok && pct >= 0 && pct <= 100 {
            let v = ((pct * 255 + 50) / 100) as! u8;
            return color_rgb(v, v, v);
        }
    }
    return Color { .. };
}

fn format_hex_color(c: Color, out: u8[>..]&) {
    if !c.valid || c.a <= 0.0 {
        out.append("none");
        return;
    }
    let hex = "0123456789abcdef";
    var ri = (c.r * 255.0 + 0.5) as! i64;
    var gi = (c.g * 255.0 + 0.5) as! i64;
    var bi = (c.b * 255.0 + 0.5) as! i64;
    if ri < 0 { ri = 0; } else if ri > 255 { ri = 255; }
    if gi < 0 { gi = 0; } else if gi > 255 { gi = 255; }
    if bi < 0 { bi = 0; } else if bi > 255 { bi = 255; }
    out.push('#');
    out.push(hex[(ri >> 4) & 15]);
    out.push(hex[ri & 15]);
    out.push(hex[(gi >> 4) & 15]);
    out.push(hex[gi & 15]);
    out.push(hex[(bi >> 4) & 15]);
    out.push(hex[bi & 15]);
}
