# goose-graphviz

A fast, idiomatic [Goose](https://aardappel.github.io/goose/) Graphviz DOT layout and rendering engine with broad Graphviz parity:

- **Full DOT Parser**: Self-contained LALR(1) DOT grammar ([grammar/dot.y](grammar/dot.y), `0 S/R, 0 R/R` conflicts, `316/316` upstream `graphviz/graphviz` `.gv` corpus files), compiled in-repo via [gooseyacc](https://github.com/elee1766/gooseyacc) (`./scripts/gen_parser.sh` -> `src/dot_parser.goose`), supporting subgraphs, clusters, `strict` graphs, chained & cartesian subgraph edges, HTML `<TABLE>` labels, Record/Mrecord labels, ports & compass points, and scoped default attribute stacks.
- **5 Layout Engines**:
  - `dot` — Full Sugiyama hierarchical layout: DFS cycle breaking, `rank=same`/`min`/`max`/`source`/`sink` constraints, optimal rank tightening, dummy-node insertion, cluster-aware weighted-median + adjacent-transpose crossing minimization, Brandes–Köpf X-coordinate assignment, `rankdir` (`TB`/`BT`/`LR`/`RL`), cubic Bézier / polyline / ortho splines, `lhead`/`ltail` compound cluster clipping, self-loops, and parallel multi-edge fanout.
  - `neato` — Gansner–Koren–North Stress Majorization parallelized across CPU cores with Goose `par for` + overlap removal.
  - `sfdp` — Barnes–Hut quadtree spring-electrical layout with stackless `par for` parallel repulsion evaluation + Hu adaptive cooling.
  - `twopi` — Concentric BFS radial tree layout with subtree-proportional angular wedges.
  - `circo` — Crossing-reduced DFS circular ring layout.
- **Zero-C Pure-Goose Core + Optional `cairo/` Subpackage**:
  - **Core package (`goose_graphviz`)**: 100% pure Goose, zero `.build` sidecar, zero C dependencies — SVG, Graphviz `plain`, and structured JSON outputs with built-in proportional font metrics.
  - **Optional subpackage (`./cairo`, `graphviz_cairo`)**: Native Pango font shaping (`layout_graph_pango`) and Cairo HiDPI PNG / vector PDF rendering (`render_png`, `render_pdf`), only built and linked if imported.
- **28 Node Shapes & 13 Arrowheads**: `ellipse`, `circle`, `doublecircle`, `box`, `square`, `diamond`, `triangle`, `invtriangle`, `pentagon`, `hexagon`, `octagon`, `parallelogram`, `trapezium`, `invtrapezium`, `house`, `invhouse`, `cylinder`, `note`, `folder`, `component`, `tab`, `record`, `Mrecord`, `plaintext`, `point`, `cds`, `star`, plus exact ray-boundary clipping and `normal`/`onormal`/`vee`/`dot`/`odot`/`diamond`/`odiamond`/`box`/`obox`/`crow`/`tee`/`inv`/`none` arrowheads.

## Quick Start

```bash
# Run type checks, full test suite, and build CLI
./test.sh

# Drop-in Graphviz CLI usage
./cmd/goose_dot -Kdot   -Tsvg -o arch.svg examples/architecture.gv
./cmd/goose_dot -Kdot   -Tpng --scale 2 -o arch.png examples/architecture.gv
./cmd/goose_dot -Kdot   -Tpdf -o fsm.pdf examples/fsm.gv
./cmd/goose_dot -Kneato -Tsvg -o net.svg examples/network.gv
./cmd/goose_dot -Ksfdp  -Tplain examples/network.gv
./cmd/goose_dot -Ktwopi -Tjson examples/network.gv
```

## Library Usage

Pure-Goose core (zero C dependencies):

```goose
import goose_graphviz from "github.com/elee1766/goose-graphviz@master";

fn main() {
    var g = graphviz::Graph { .. };
    assert(graphviz::parse_graph("digraph { a -> b -> c; }", g));
    graphviz::layout_graph(g, graphviz::Engine.Dot);

    var svg: u8[>..] = [];
    graphviz::render_svg(g, svg);
}
```

With the optional Pango + Cairo subpackage (PNG/PDF + native system font shaping):

```goose
import goose_graphviz from "..";
import graphviz_cairo from "../cairo";

fn main() {
    var g = graphviz::Graph { .. };
    assert(graphviz::parse_graph("digraph { a -> b -> c; }", g, true));
    graphviz_cairo::layout_graph_pango(g, graphviz::Engine.Dot);
    assert(graphviz_cairo::render_png(g, "out.png", 2.0));
}
```

## C FFI Shared Library (C / C++ / Python / Rust / Go)

Build self-contained shared libraries using Goose's `export fn` + `--shared` mode:

```bash
# Pure-Goose shared library (~357 KB, links only libc + libm — zero Graphviz/Cairo/Pango deps)
goose build --shared -o ffi/libgoose_graphviz.so ffi/goose_graphviz_ffi.goose

# Optional Cairo + Pango shared library (adds ggv_layout_pango, ggv_render_png, ggv_render_pdf)
goose build --shared -o ffi/libgoose_graphviz_cairo.so ffi/goose_graphviz_cairo_ffi.goose
```

Use from C via [include/goose_graphviz.h](include/goose_graphviz.h):

```c
#include <stdio.h>
#include "goose_graphviz.h"

int main(int argc, char **argv) {
    goose_init(argc, argv);

    int32_t g = ggv_parse(ggv_cstr("digraph { rankdir=LR; a -> b -> c; }"));
    ggv_layout(g, GGV_ENGINE_DOT);

    int64_t len = 0;
    const uint8_t *svg = ggv_render_svg(g, &len);
    fwrite(svg, 1, (size_t)len, stdout);

    ggv_free(g);
    goose_exit();
    return 0;
}
```

```bash
cc -O2 -Iinclude ffi/example.c ffi/libgoose_graphviz.so -Wl,-rpath,'$ORIGIN' -o example_c
./example_c
python3 ffi/example.py
```

## Benchmark vs C Graphviz (`/usr/bin/dot`)

Measured on Linux (median of 5 CLI runs; `--bench` measures in-process parse + layout + SVG serialize excluding process startup and file I/O):

| Graph | Engine | Format | `goose_dot` CLI | C `/usr/bin/dot` | CLI Speedup | `goose_dot` in-process |
|---|---|---|---:|---:|---:|---:|
| `architecture.gv` (11n, HTML table, 3 clusters) | `dot` | SVG | 6.87 ms | 216.70 ms | **31.6×** | 0.021 ms/iter |
| `architecture.gv` (11n, Pango + Cairo 2× PNG) | `dot` | PNG | 306.65 ms | 324.11 ms | **1.06×** | — |
| `dag-100` (100 nodes, 180 edges) | `dot` | SVG | 7.50 ms | 267.49 ms | **35.7×** | 0.52 ms/iter |
| `dag-400` (400 nodes, 750 edges) | `dot` | SVG | 14.93 ms | 258.27 ms | **17.3×** | 4.83 ms/iter |
| `grid-150` (150 nodes, 275 edges) | `neato` | SVG | 11.76 ms | 227.67 ms | **19.4×** | 2.06 ms/iter |
| `grid-500` (500 nodes, 955 edges) | `sfdp` | SVG | 23.65 ms | 252.19 ms | **10.7×** | 14.60 ms/iter |

Pure-Goose SVG bypasses Pango/fontconfig cold initialization entirely (saving ~200 ms per CLI invocation), while `neato` and `sfdp` parallelize force evaluation across CPU cores via Goose `par for`.
