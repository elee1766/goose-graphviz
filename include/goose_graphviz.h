/*
 * goose_graphviz.h — C FFI for goose-graphviz
 *
 * Link against:
 *   - libgoose_graphviz.so       (pure Goose: DOT/neato/sfdp/twopi/circo + SVG/plain/JSON; libc + libm only)
 *   - libgoose_graphviz_cairo.so (adds native Pango text shaping + Cairo PNG/PDF rendering)
 *
 * Lifecycle:
 *   Call `goose_init(argc, argv)` once before any `ggv_*` call, and `goose_exit()` on shutdown.
 *   All calls must be made from the thread that called `goose_init`.
 *   Returned byte pointers (`const uint8_t *`) are borrowed views (not NUL-terminated) valid
 *   until the next `ggv_*` call that writes to the same output/error/name buffer.
 */
#pragma once

#include <stdint.h>
#include <stddef.h>
#include <string.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    const uint8_t *data;
    int64_t        len;
} ggv_slice_t;

typedef enum {
    GGV_ENGINE_DOT   = 0,
    GGV_ENGINE_NEATO = 1,
    GGV_ENGINE_SFDP  = 2,
    GGV_ENGINE_TWOPI = 3,
    GGV_ENGINE_CIRCO = 4
} ggv_engine_t;

static inline ggv_slice_t ggv_slice(const char *s, size_t n) {
    ggv_slice_t sl;
    sl.data = (const uint8_t *)s;
    sl.len  = (int64_t)n;
    return sl;
}

static inline ggv_slice_t ggv_cstr(const char *s) {
    return ggv_slice(s, s ? strlen(s) : 0);
}

/* Runtime initialization & teardown */
void goose_init(int argc, char **argv);
void goose_exit(void);

/* Handle-based Graphviz API (returns handle 1..8 on success, 0 on error) */
int32_t        ggv_parse(ggv_slice_t dot_src);
void           ggv_free(int32_t handle);
const uint8_t *ggv_last_error(int64_t *out_len);

/* Layout engines */
uint8_t ggv_layout(int32_t handle, int32_t engine);
uint8_t ggv_layout_name(int32_t handle, ggv_slice_t engine_name);

/* Pure-Goose renderers (borrowed bytes, length written to *out_len) */
const uint8_t *ggv_render_svg(int32_t handle, int64_t *out_len);
const uint8_t *ggv_render_plain(int32_t handle, int64_t *out_len);
const uint8_t *ggv_render_json(int32_t handle, int64_t *out_len);
uint8_t        ggv_render_file(int32_t handle, ggv_slice_t fmt, ggv_slice_t path);

/* One-shot parse + layout + render helpers */
const uint8_t *ggv_dot_to_svg(ggv_slice_t dot_src, int32_t engine, int64_t *out_len);
const uint8_t *ggv_dot_to_json(ggv_slice_t dot_src, int32_t engine, int64_t *out_len);
const uint8_t *ggv_dot_to_plain(ggv_slice_t dot_src, int32_t engine, int64_t *out_len);

/* Graph & element introspection (coordinates in points, origin top-left) */
double         ggv_graph_width(int32_t handle);
double         ggv_graph_height(int32_t handle);
int32_t        ggv_node_count(int32_t handle);
int32_t        ggv_edge_count(int32_t handle);
int32_t        ggv_cluster_count(int32_t handle);
int32_t        ggv_find_node(int32_t handle, ggv_slice_t name);
const uint8_t *ggv_node_name(int32_t handle, int32_t idx, int64_t *out_len);
double         ggv_node_x(int32_t handle, int32_t idx);
double         ggv_node_y(int32_t handle, int32_t idx);
double         ggv_node_w(int32_t handle, int32_t idx);
double         ggv_node_h(int32_t handle, int32_t idx);
int32_t        ggv_node_rank(int32_t handle, int32_t idx);
int32_t        ggv_edge_src(int32_t handle, int32_t idx);
int32_t        ggv_edge_dst(int32_t handle, int32_t idx);

/* Optional Pango + Cairo symbols (exported by libgoose_graphviz_cairo.so) */
uint8_t ggv_layout_pango(int32_t handle, int32_t engine);
uint8_t ggv_render_png(int32_t handle, ggv_slice_t path, double scale);
uint8_t ggv_render_pdf(int32_t handle, ggv_slice_t path);
uint8_t ggv_dot_to_png(ggv_slice_t dot_src, int32_t engine, ggv_slice_t path, double scale);
uint8_t ggv_dot_to_pdf(ggv_slice_t dot_src, int32_t engine, ggv_slice_t path);

#ifdef __cplusplus
}
#endif
