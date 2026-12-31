#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <pthread.h>
#include <cairo/cairo.h>
#include <cairo/cairo-pdf.h>
#include <pango/pangocairo.h>

typedef struct {
    const uint8_t *data;
    int64_t len;
} gv_bytes_t;

typedef struct {
    const double *data;
    int64_t len;
} gv_f64s_t;

static pthread_mutex_t g_pango_mu = PTHREAD_MUTEX_INITIALIZER;
static cairo_surface_t *g_meas_surf = NULL;
static cairo_t *g_meas_cr = NULL;
static PangoLayout *g_meas_layout = NULL;

static PangoFontDescription *make_font_desc(gv_bytes_t family, double size_pt, uint8_t bold, uint8_t italic) {
    char fam_buf[128];
    int64_t n = family.len;
    if (n <= 0) {
        strcpy(fam_buf, "Sans");
    } else {
        if (n > 127) n = 127;
        memcpy(fam_buf, family.data, (size_t)n);
        fam_buf[n] = '\0';
    }
    PangoFontDescription *desc = pango_font_description_new();
    pango_font_description_set_family(desc, fam_buf);
    if (size_pt <= 1.0) size_pt = 14.0;
    pango_font_description_set_absolute_size(desc, size_pt * PANGO_SCALE);
    if (bold) pango_font_description_set_weight(desc, PANGO_WEIGHT_BOLD);
    if (italic) pango_font_description_set_style(desc, PANGO_STYLE_ITALIC);
    return desc;
}

void gv_pango_measure(
    gv_bytes_t family,
    double size_pt,
    uint8_t bold,
    uint8_t italic,
    gv_bytes_t text,
    double *out_w,
    double *out_h
) {
    if (text.len <= 0) {
        *out_w = 0.0;
        *out_h = size_pt * 1.2;
        return;
    }
    pthread_mutex_lock(&g_pango_mu);
    if (!g_meas_surf) {
        g_meas_surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 1, 1);
        g_meas_cr = cairo_create(g_meas_surf);
        g_meas_layout = pango_cairo_create_layout(g_meas_cr);
    }
    PangoFontDescription *desc = make_font_desc(family, size_pt, bold, italic);
    pango_layout_set_font_description(g_meas_layout, desc);
    pango_layout_set_text(g_meas_layout, (const char *)text.data, (int)text.len);
    int w = 0, h = 0;
    pango_layout_get_pixel_size(g_meas_layout, &w, &h);
    pango_font_description_free(desc);
    pthread_mutex_unlock(&g_pango_mu);
    *out_w = (double)w;
    *out_h = (double)h;
}

typedef struct {
    cairo_surface_t *surf;
    cairo_t *cr;
    PangoLayout *layout;
    int is_pdf;
    double stroke_w;
    int stroke_style;
} gv_cairo_ctx_t;

static void fill_bg(cairo_t *cr, double w, double h, double r, double g, double b, double a) {
    if (a > 0.0) {
        cairo_set_source_rgba(cr, r, g, b, a);
        cairo_rectangle(cr, 0.0, 0.0, w, h);
        cairo_fill(cr);
    }
}

uint64_t gv_cairo_begin_png(double w, double h, double scale, double r, double g, double b, double a) {
    if (scale <= 0.0) scale = 1.0;
    int pw = (int)ceil(w * scale);
    int ph = (int)ceil(h * scale);
    if (pw < 1) pw = 1;
    if (ph < 1) ph = 1;
    gv_cairo_ctx_t *ctx = (gv_cairo_ctx_t *)calloc(1, sizeof(gv_cairo_ctx_t));
    if (!ctx) return 0;
    ctx->surf = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, pw, ph);
    ctx->cr = cairo_create(ctx->surf);
    cairo_scale(ctx->cr, scale, scale);
    ctx->layout = pango_cairo_create_layout(ctx->cr);
    ctx->is_pdf = 0;
    ctx->stroke_w = 1.0;
    fill_bg(ctx->cr, w, h, r, g, b, a);
    return (uint64_t)(uintptr_t)ctx;
}

uint64_t gv_cairo_begin_pdf(gv_bytes_t path, double w, double h, double r, double g, double b, double a) {
    char pbuf[1024];
    int64_t n = path.len < 1023 ? path.len : 1023;
    memcpy(pbuf, path.data, (size_t)n);
    pbuf[n] = '\0';
    gv_cairo_ctx_t *ctx = (gv_cairo_ctx_t *)calloc(1, sizeof(gv_cairo_ctx_t));
    if (!ctx) return 0;
    ctx->surf = cairo_pdf_surface_create(pbuf, w > 1.0 ? w : 1.0, h > 1.0 ? h : 1.0);
    ctx->cr = cairo_create(ctx->surf);
    ctx->layout = pango_cairo_create_layout(ctx->cr);
    ctx->is_pdf = 1;
    ctx->stroke_w = 1.0;
    fill_bg(ctx->cr, w, h, r, g, b, a);
    return (uint64_t)(uintptr_t)ctx;
}

static void apply_stroke_style(cairo_t *cr, double w, int style) {
    cairo_set_line_width(cr, w > 0.0 ? w : 1.0);
    if (style == 1) {
        double dashes[2] = { 6.0, 4.0 };
        cairo_set_dash(cr, dashes, 2, 0.0);
    } else if (style == 2) {
        double dashes[2] = { 1.5, 3.0 };
        cairo_set_dash(cr, dashes, 2, 0.0);
    } else {
        cairo_set_dash(cr, NULL, 0, 0.0);
    }
}

void gv_cairo_set_stroke(uint64_t h, double w, int32_t style) {
    gv_cairo_ctx_t *ctx = (gv_cairo_ctx_t *)(uintptr_t)h;
    if (!ctx) return;
    ctx->stroke_w = w;
    ctx->stroke_style = (int)style;
    apply_stroke_style(ctx->cr, w, (int)style);
}

void gv_cairo_rect(
    uint64_t h, double x, double y, double w, double hgt, double rad,
    uint8_t do_fill, double fr, double fg, double fb, double fa,
    uint8_t do_stroke, double sr, double sg, double sb, double sa
) {
    gv_cairo_ctx_t *ctx = (gv_cairo_ctx_t *)(uintptr_t)h;
    if (!ctx) return;
    cairo_t *cr = ctx->cr;
    cairo_new_path(cr);
    if (rad > 0.1) {
        double r = rad;
        if (r > w * 0.5) r = w * 0.5;
        if (r > hgt * 0.5) r = hgt * 0.5;
        const double pi = 3.14159265358979323846;
        cairo_arc(cr, x + w - r, y + r, r, -pi * 0.5, 0.0);
        cairo_arc(cr, x + w - r, y + hgt - r, r, 0.0, pi * 0.5);
        cairo_arc(cr, x + r, y + hgt - r, r, pi * 0.5, pi);
        cairo_arc(cr, x + r, y + r, r, pi, pi * 1.5);
        cairo_close_path(cr);
    } else {
        cairo_rectangle(cr, x, y, w, hgt);
    }
    if (do_fill) {
        cairo_set_source_rgba(cr, fr, fg, fb, fa);
        if (do_stroke) cairo_fill_preserve(cr); else cairo_fill(cr);
    }
    if (do_stroke) {
        cairo_set_source_rgba(cr, sr, sg, sb, sa);
        cairo_stroke(cr);
    }
}

void gv_cairo_ellipse(
    uint64_t h, double cx, double cy, double rx, double ry,
    uint8_t do_fill, double fr, double fg, double fb, double fa,
    uint8_t do_stroke, double sr, double sg, double sb, double sa
) {
    gv_cairo_ctx_t *ctx = (gv_cairo_ctx_t *)(uintptr_t)h;
    if (!ctx || rx <= 0.0 || ry <= 0.0) return;
    cairo_t *cr = ctx->cr;
    cairo_save(cr);
    cairo_translate(cr, cx, cy);
    cairo_scale(cr, rx, ry);
    cairo_new_path(cr);
    cairo_arc(cr, 0.0, 0.0, 1.0, 0.0, 2.0 * 3.14159265358979323846);
    cairo_restore(cr);
    if (do_fill) {
        cairo_set_source_rgba(cr, fr, fg, fb, fa);
        if (do_stroke) cairo_fill_preserve(cr); else cairo_fill(cr);
    }
    if (do_stroke) {
        cairo_set_source_rgba(cr, sr, sg, sb, sa);
        cairo_stroke(cr);
    }
}

void gv_cairo_polygon(
    uint64_t h, gv_f64s_t xs, gv_f64s_t ys,
    uint8_t do_fill, double fr, double fg, double fb, double fa,
    uint8_t do_stroke, double sr, double sg, double sb, double sa
) {
    gv_cairo_ctx_t *ctx = (gv_cairo_ctx_t *)(uintptr_t)h;
    int64_t n = xs.len < ys.len ? xs.len : ys.len;
    if (!ctx || n < 2) return;
    cairo_t *cr = ctx->cr;
    cairo_new_path(cr);
    cairo_move_to(cr, xs.data[0], ys.data[0]);
    for (int64_t i = 1; i < n; i++) {
        cairo_line_to(cr, xs.data[i], ys.data[i]);
    }
    cairo_close_path(cr);
    if (do_fill) {
        cairo_set_source_rgba(cr, fr, fg, fb, fa);
        if (do_stroke) cairo_fill_preserve(cr); else cairo_fill(cr);
    }
    if (do_stroke) {
        cairo_set_source_rgba(cr, sr, sg, sb, sa);
        cairo_stroke(cr);
    }
}

void gv_cairo_polyline(
    uint64_t h, gv_f64s_t xs, gv_f64s_t ys,
    double sr, double sg, double sb, double sa
) {
    gv_cairo_ctx_t *ctx = (gv_cairo_ctx_t *)(uintptr_t)h;
    int64_t n = xs.len < ys.len ? xs.len : ys.len;
    if (!ctx || n < 2) return;
    cairo_t *cr = ctx->cr;
    cairo_new_path(cr);
    cairo_move_to(cr, xs.data[0], ys.data[0]);
    for (int64_t i = 1; i < n; i++) {
        cairo_line_to(cr, xs.data[i], ys.data[i]);
    }
    cairo_set_source_rgba(cr, sr, sg, sb, sa);
    cairo_stroke(cr);
}

void gv_cairo_cubics(
    uint64_t h, gv_f64s_t xs, gv_f64s_t ys,
    double sr, double sg, double sb, double sa
) {
    gv_cairo_ctx_t *ctx = (gv_cairo_ctx_t *)(uintptr_t)h;
    int64_t n = xs.len < ys.len ? xs.len : ys.len;
    if (!ctx || n < 2) return;
    cairo_t *cr = ctx->cr;
    cairo_new_path(cr);
    cairo_move_to(cr, xs.data[0], ys.data[0]);
    if (n >= 4 && (n - 1) % 3 == 0) {
        for (int64_t i = 1; i + 2 < n; i += 3) {
            cairo_curve_to(cr, xs.data[i], ys.data[i], xs.data[i + 1], ys.data[i + 1], xs.data[i + 2], ys.data[i + 2]);
        }
    } else {
        for (int64_t i = 1; i < n; i++) {
            cairo_line_to(cr, xs.data[i], ys.data[i]);
        }
    }
    cairo_set_source_rgba(cr, sr, sg, sb, sa);
    cairo_stroke(cr);
}

void gv_cairo_text(
    uint64_t h, double x, double y,
    gv_bytes_t family, double size_pt, uint8_t bold, uint8_t italic, int32_t align,
    double r, double g, double b, double a,
    gv_bytes_t text
) {
    gv_cairo_ctx_t *ctx = (gv_cairo_ctx_t *)(uintptr_t)h;
    if (!ctx || text.len <= 0) return;
    cairo_t *cr = ctx->cr;
    PangoFontDescription *desc = make_font_desc(family, size_pt, bold, italic);
    pango_layout_set_font_description(ctx->layout, desc);
    pango_layout_set_text(ctx->layout, (const char *)text.data, (int)text.len);
    int pw = 0, ph = 0;
    pango_layout_get_pixel_size(ctx->layout, &pw, &ph);
    double dx = x;
    if (align == 0) dx = x - (double)pw * 0.5;
    else if (align == 2) dx = x - (double)pw;
    double dy = y - (double)ph * 0.5;
    cairo_set_source_rgba(cr, r, g, b, a);
    cairo_move_to(cr, dx, dy);
    pango_cairo_show_layout(cr, ctx->layout);
    pango_font_description_free(desc);
}

uint8_t gv_cairo_finish_png(uint64_t h, gv_bytes_t path) {
    gv_cairo_ctx_t *ctx = (gv_cairo_ctx_t *)(uintptr_t)h;
    if (!ctx) return 0;
    char pbuf[1024];
    int64_t n = path.len < 1023 ? path.len : 1023;
    memcpy(pbuf, path.data, (size_t)n);
    pbuf[n] = '\0';
    cairo_status_t st = cairo_surface_write_to_png(ctx->surf, pbuf);
    g_object_unref(ctx->layout);
    cairo_destroy(ctx->cr);
    cairo_surface_destroy(ctx->surf);
    free(ctx);
    return st == CAIRO_STATUS_SUCCESS ? 1 : 0;
}

uint8_t gv_cairo_finish_pdf(uint64_t h) {
    gv_cairo_ctx_t *ctx = (gv_cairo_ctx_t *)(uintptr_t)h;
    if (!ctx) return 0;
    cairo_show_page(ctx->cr);
    cairo_surface_finish(ctx->surf);
    cairo_status_t st = cairo_surface_status(ctx->surf);
    g_object_unref(ctx->layout);
    cairo_destroy(ctx->cr);
    cairo_surface_destroy(ctx->surf);
    free(ctx);
    return st == CAIRO_STATUS_SUCCESS ? 1 : 0;
}
