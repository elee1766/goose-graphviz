// Drop-in Graphviz CLI (`goose_dot`):
//   goose_dot [-Kdot|neato|sfdp|twopi|circo] [-Tsvg|png|pdf|plain|json] [-o out] [--pango] [--scale 2] [file.gv]
import std;
import os;
import goose_graphviz from "..";
import graphviz_cairo from "../cairo";

fn usage() {
    print("Usage: goose_dot [options] [input.gv]\n");
    print("  -K<engine>    Layout engine: dot (default), neato, sfdp, twopi, circo\n");
    print("  -T<format>    Output format: svg (default), png, pdf, plain, json\n");
    print("  -o <file>     Output file path (required for png/pdf; stdout otherwise)\n");
    print("  --pango       Use native Pango font measurement (auto-on for png/pdf)\n");
    print("  --no-pango    Force pure-Goose built-in font metrics\n");
    print("  --scale <N>   PNG HiDPI scale factor (default 2.0)\n");
    print("  --bench <N>   Run N in-process parse+layout+render iterations and report timing\n");
}

fn str_eq(a: const u8[:], b: const u8[:]) -> bool {
    return a == b;
}

fn main() {
    let argv = args();
    var engine_s: u8[>..] = [];
    engine_s.append("dot");
    var fmt_s: u8[>..] = [];
    fmt_s.append("svg");
    var out_path: u8[>..] = [];
    var in_path: u8[>..] = [];
    var pango_flag: i32 = -1; // -1=auto, 0=off, 1=on
    var scale: f64 = 2.0;
    var bench_n: i32 = 0;

    var i: i64 = 1;
    while i < argv.len {
        let a = argv[i];
        if str_eq(a, "-h") || str_eq(a, "--help") {
            usage();
            return;
        } else if str_eq(a, "--pango") {
            pango_flag = 1;
        } else if str_eq(a, "--no-pango") {
            pango_flag = 0;
        } else if str_eq(a, "--scale") && i + 1 < argv.len {
            i += 1;
            let v, ok = graphviz::parse_float(argv[i]);
            if ok && v > 0.1 { scale = v; }
        } else if str_eq(a, "--bench") && i + 1 < argv.len {
            i += 1;
            let v, ok = graphviz::parse_float(argv[i]);
            if ok && v >= 1.0 { bench_n = v as! i32; }
        } else if str_eq(a, "-K") && i + 1 < argv.len {
            i += 1;
            engine_s.clear(); engine_s.append(argv[i]);
        } else if a.len > 2 && a[0] == '-' && a[1] == 'K' {
            engine_s.clear(); engine_s.append(a[2..]);
        } else if str_eq(a, "-T") && i + 1 < argv.len {
            i += 1;
            fmt_s.clear(); fmt_s.append(argv[i]);
        } else if a.len > 2 && a[0] == '-' && a[1] == 'T' {
            fmt_s.clear(); fmt_s.append(a[2..]);
        } else if str_eq(a, "-o") && i + 1 < argv.len {
            i += 1;
            out_path.clear(); out_path.append(argv[i]);
        } else if a.len > 2 && a[0] == '-' && a[1] == 'o' {
            out_path.clear(); out_path.append(a[2..]);
        } else if a.len > 0 && a[0] != '-' {
            in_path.clear(); in_path.append(a);
        }
        i += 1;
    }

    var src: u8[>..] = [];
    if in_path.len > 0 {
        if !read_file(in_path, src) {
            write_stderr("goose_dot: failed to read input file\n");
            abort("read_file failed");
        }
    } else {
        read_stdin(src);
    }

    let eng = graphviz::parse_engine(engine_s);
    let is_png = graphviz::eq_lower(fmt_s, "png");
    let is_pdf = graphviz::eq_lower(fmt_s, "pdf");
    let is_plain = graphviz::eq_lower(fmt_s, "plain");
    let is_json = graphviz::eq_lower(fmt_s, "json");
    let use_pango = if pango_flag == 1 { true } else if pango_flag == 0 { false } else { is_png || is_pdf };

    if bench_n > 0 {
        var gw = graphviz::Graph { .. };
        if !graphviz::parse_graph(src, gw, use_pango) {
            write_stderr("goose_dot: parse failed\n");
            abort("parse failed");
        }
        if use_pango {
            graphviz_cairo::layout_graph_pango(gw, eng);
        } else {
            graphviz::layout_graph(gw, eng);
        }
        var buf: u8[>..] = [];
        if is_plain { graphviz::render_plain(gw, buf); }
        else if is_json { graphviz::render_json(gw, buf); }
        else { graphviz::render_svg(gw, buf); }

        let t0 = clock_ns();
        var total_bytes: i64 = 0;
        for _ in bench_n {
            var g = graphviz::Graph { .. };
            let _ = graphviz::parse_graph(src, g, use_pango);
            if use_pango {
                graphviz_cairo::layout_graph_pango(g, eng);
            } else {
                graphviz::layout_graph(g, eng);
            }
            buf.clear();
            if is_plain { graphviz::render_plain(g, buf); }
            else if is_json { graphviz::render_json(g, buf); }
            else { graphviz::render_svg(g, buf); }
            total_bytes += buf.len;
        }
        let dt_ms = (clock_ns() - t0) / 1000000.0;
        let per_ms = dt_ms / bench_n;
        print("bench: ", bench_n, " iters in ", dt_ms, " ms (", per_ms, " ms/iter, ",
            gw.nodes.len, " nodes, ", gw.edges.len, " edges, out=", total_bytes / bench_n, " B)\n");
        return;
    }

    var g = graphviz::Graph { .. };
    if !graphviz::parse_graph(src, g, use_pango) {
        write_stderr("goose_dot: syntax error while parsing DOT input\n");
        abort("parse failed");
    }
    if use_pango {
        graphviz_cairo::layout_graph_pango(g, eng);
    } else {
        graphviz::layout_graph(g, eng);
    }

    if is_png {
        if out_path.len == 0 {
            write_stderr("goose_dot: -o <file.png> is required for -Tpng\n");
            abort("missing -o");
        }
        if !graphviz_cairo::render_png(g, out_path, scale) {
            write_stderr("goose_dot: failed to write PNG\n");
            abort("render_png failed");
        }
        return;
    }
    if is_pdf {
        if out_path.len == 0 {
            write_stderr("goose_dot: -o <file.pdf> is required for -Tpdf\n");
            abort("missing -o");
        }
        if !graphviz_cairo::render_pdf(g, out_path) {
            write_stderr("goose_dot: failed to write PDF\n");
            abort("render_pdf failed");
        }
        return;
    }

    var out: u8[>..] = [];
    if is_plain {
        graphviz::render_plain(g, out);
    } else if is_json {
        graphviz::render_json(g, out);
    } else {
        graphviz::render_svg(g, out);
    }

    if out_path.len > 0 {
        if !write_file(out_path, out) {
            write_stderr("goose_dot: failed to write output file\n");
            abort("write_file failed");
        }
    } else {
        write_stdout(out);
    }
}
