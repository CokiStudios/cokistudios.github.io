#pragma once
// =============================================================================
// UI SmartOS (CS SmartView Linux OS) — Square 1:1 2D Graphics Engine (ES/EN)
// ES: Motor gráfico dinámico con ondas Bézier Xtraps, Liquid Glass y Shine UI
// EN: Dynamic square 2D engine with Xtraps Bezier waves, Liquid Glass & Shine UI
// =============================================================================

#include "smartview_font.hpp"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <string>
#include <vector>

extern "C" {
void sv_asm_clear_bgra32(uint32_t* dst, size_t count, uint32_t bgra);
void sv_asm_fill_rect_bgra32(uint32_t* fb, int fb_w, int fb_h, int x, int y, int w, int h, uint32_t bgra);
uint64_t sv_asm_fnv1a64(const uint8_t* data, size_t len);
float sv_asm_lerp_f32(float a, float b, float t);
}

namespace smartview {

inline constexpr uint32_t rgb(uint8_t r, uint8_t g, uint8_t b, uint8_t a = 255) {
    return (static_cast<uint32_t>(a) << 24) |
           (static_cast<uint32_t>(r) << 16) |
           (static_cast<uint32_t>(g) << 8)  |
           static_cast<uint32_t>(b);
}

inline uint32_t lerp_color(uint32_t c1, uint32_t c2, float t) {
    t = std::max(0.0f, std::min(1.0f, t));
    uint8_t r1 = (c1 >> 16) & 0xFF, g1 = (c1 >> 8) & 0xFF, b1 = c1 & 0xFF;
    uint8_t r2 = (c2 >> 16) & 0xFF, g2 = (c2 >> 8) & 0xFF, b2 = c2 & 0xFF;
    return rgb(
        static_cast<uint8_t>(r1 + (r2 - r1) * t),
        static_cast<uint8_t>(g1 + (g2 - g1) * t),
        static_cast<uint8_t>(b1 + (b2 - b1) * t)
    );
}

enum class VisualStyle {
    LiquidGlass = 0,
    ShineUI = 1
};

struct Rect {
    int x = 0, y = 0, w = 0, h = 0;
    bool contains(int px, int py) const {
        return px >= x && px < x + w && py >= y && py < y + h;
    }
};

// Matches CokiTheme from SmartViewDesignSystem.swift
struct Palette {
    bool dark = true;
    uint32_t bg;
    uint32_t surface;
    uint32_t surface_alt;
    uint32_t surface_active;
    uint32_t border;
    uint32_t shine_border;
    uint32_t text_primary;
    uint32_t text_secondary;
    uint32_t accent;            // Indigo #6366F1 / #4F46E5
    uint32_t accent_secondary;  // Purple #8B5CF6 / #7C3AED
    uint32_t cs_cyan;           // CS Cyan #38BDF8 / #0284C7
    uint32_t eco_green;         // Eco Green #34D399 / #059669
    uint32_t accent_warm;       // Amber
    uint32_t danger;

    static Palette make(bool dark_mode) {
        Palette p;
        p.dark = dark_mode;
        if (dark_mode) {
            p.bg               = rgb(6, 9, 15);        // #06090F
            p.surface          = rgb(15, 23, 42, 214); // #0F172A translucent
            p.surface_alt      = rgb(26, 36, 60);
            p.surface_active   = rgb(40, 48, 86);
            p.border           = rgb(72, 88, 124);
            p.shine_border     = rgb(255, 255, 255);
            p.text_primary     = rgb(241, 245, 249);   // #F1F5F9
            p.text_secondary   = rgb(148, 163, 184);   // #94A3B8
            p.accent           = rgb(99, 102, 241);    // #6366F1
            p.accent_secondary = rgb(139, 92, 246);    // #8B5CF6
            p.cs_cyan          = rgb(56, 189, 248);    // #38BDF8
            p.eco_green        = rgb(52, 211, 153);    // #34D399
            p.accent_warm      = rgb(251, 191, 36);
            p.danger           = rgb(244, 63, 94);
        } else {
            p.bg               = rgb(248, 250, 252);   // #F8FAFC
            p.surface          = rgb(255, 255, 255, 232);
            p.surface_alt      = rgb(226, 232, 240);
            p.surface_active   = rgb(224, 231, 255);
            p.border           = rgb(203, 213, 225);
            p.shine_border     = rgb(15, 23, 42);
            p.text_primary     = rgb(15, 23, 42);      // #0F172A
            p.text_secondary   = rgb(71, 85, 105);     // #475569
            p.accent           = rgb(79, 70, 229);     // #4F46E5
            p.accent_secondary = rgb(124, 58, 237);    // #7C3AED
            p.cs_cyan          = rgb(2, 132, 199);     // #0284C7
            p.eco_green        = rgb(5, 150, 105);     // #059669
            p.accent_warm      = rgb(217, 119, 6);
            p.danger           = rgb(220, 38, 38);
        }
        return p;
    }
};

struct Framebuffer {
    int w = 720;
    int h = 720;
    std::vector<uint32_t> pixels;

    void resize(int nw, int nh) {
        nw = std::max(240, nw);
        nh = std::max(240, nh);
        if (nw != w || nh != h || pixels.empty()) {
            w = nw;
            h = nh;
            pixels.assign(static_cast<size_t>(w) * static_cast<size_t>(h), 0xFF06090Fu);
        }
    }

    uint64_t digest() const {
        if (pixels.empty()) return 0;
        return sv_asm_fnv1a64(reinterpret_cast<const uint8_t*>(pixels.data()),
                              pixels.size() * sizeof(uint32_t));
    }

    void clear(uint32_t col) {
        if (!pixels.empty()) {
            sv_asm_clear_bgra32(pixels.data(), pixels.size(), col);
        }
    }

    inline void blend_pixel(int x, int y, uint32_t src, uint8_t alpha) {
        if (x < 0 || x >= w || y < 0 || y >= h || alpha == 0) return;
        if (alpha == 255) {
            pixels[static_cast<size_t>(y) * w + x] = src | 0xFF000000u;
            return;
        }
        uint32_t dst = pixels[static_cast<size_t>(y) * w + x];
        uint32_t inv = 255u - alpha;
        uint32_t r = (((src >> 16) & 0xFFu) * alpha + ((dst >> 16) & 0xFFu) * inv) >> 8;
        uint32_t g = (((src >> 8)  & 0xFFu) * alpha + ((dst >> 8)  & 0xFFu) * inv) >> 8;
        uint32_t b = ((src         & 0xFFu) * alpha + (dst         & 0xFFu) * inv) >> 8;
        pixels[static_cast<size_t>(y) * w + x] = 0xFF000000u | (r << 16) | (g << 8) | b;
    }

    void fill_rect(int x, int y, int rw, int rh, uint32_t col) {
        if (rw <= 0 || rh <= 0) return;
        uint8_t a = static_cast<uint8_t>((col >> 24) & 0xFFu);
        if (a == 255) {
            sv_asm_fill_rect_bgra32(pixels.data(), w, h, x, y, rw, rh, col);
            return;
        }
        int x0 = std::max(0, x);
        int y0 = std::max(0, y);
        int x1 = std::min(w, x + rw);
        int y1 = std::min(h, y + rh);
        for (int py = y0; py < y1; ++py) {
            for (int px = x0; px < x1; ++px) {
                blend_pixel(px, py, col, a);
            }
        }
    }

    void fill_rounded_rect(int x, int y, int rw, int rh, int radius, uint32_t col) {
        if (rw <= 0 || rh <= 0) return;
        int r = std::min(radius, std::min(rw / 2, rh / 2));
        if (r <= 1) {
            fill_rect(x, y, rw, rh, col);
            return;
        }
        fill_rect(x, y + r, rw, rh - 2 * r, col);
        for (int dy = 0; dy < r; ++dy) {
            double dist = static_cast<double>(r - dy) - 0.5;
            int dx = static_cast<int>(std::floor(r - std::sqrt(std::max(0.0, r * r - dist * dist))));
            fill_rect(x + dx, y + dy, rw - 2 * dx, 1, col);
            fill_rect(x + dx, y + rh - 1 - dy, rw - 2 * dx, 1, col);
        }
    }

    void stroke_rounded_rect(int x, int y, int rw, int rh, int radius, uint32_t col, int thickness = 1) {
        if (rw <= 0 || rh <= 0) return;
        int r = std::min(radius, std::min(rw / 2, rh / 2));
        fill_rect(x + r, y, rw - 2 * r, thickness, col);
        fill_rect(x + r, y + rh - thickness, rw - 2 * r, thickness, col);
        fill_rect(x, y + r, thickness, rh - 2 * r, col);
        fill_rect(x + rw - thickness, y + r, thickness, rh - 2 * r, col);
        for (int dy = 0; dy < r; ++dy) {
            double dist = static_cast<double>(r - dy) - 0.5;
            int dx = static_cast<int>(std::floor(r - std::sqrt(std::max(0.0, r * r - dist * dist))));
            fill_rect(x + dx, y + dy, thickness, 1, col);
            fill_rect(x + rw - 1 - dx - (thickness - 1), y + dy, thickness, 1, col);
            fill_rect(x + dx, y + rh - 1 - dy, thickness, 1, col);
            fill_rect(x + rw - 1 - dx - (thickness - 1), y + rh - 1 - dy, thickness, 1, col);
        }
    }

    // Dual Visual Engine Card: Liquid Glass (translucent + soft border) vs Shine UI (3px contrast + 5px offset shadow)
    void draw_smartview_card(const Rect& r, VisualStyle style, const Palette& pal, bool highlighted = false) {
        if (style == VisualStyle::LiquidGlass) {
            uint32_t fill = highlighted
                ? ((pal.surface_active & 0x00FFFFFFu) | (218u << 24))
                : pal.surface;
            fill_rounded_rect(r.x, r.y, r.w, r.h, 20, fill);
            // Subtle top specular highlight line for Liquid Glass feel
            fill_rect(r.x + 20, r.y + 1, std::max(0, r.w - 40), 1,
                      pal.dark ? rgb(255, 255, 255, 48) : rgb(255, 255, 255, 190));
            stroke_rounded_rect(r.x, r.y, r.w, r.h, 20,
                                highlighted ? pal.cs_cyan : pal.border,
                                highlighted ? 2 : 1);
        } else {
            // Shine UI: bold 3px border + 5px offset solid block shadow
            uint32_t shadow_col = pal.dark ? rgb(255, 255, 255, 88) : rgb(15, 23, 42, 225);
            fill_rounded_rect(r.x + 5, r.y + 5, r.w - 4, r.h - 4, 10, shadow_col);
            uint32_t fill = highlighted ? pal.surface_active
                : (pal.dark ? rgb(20, 26, 42) : rgb(255, 255, 255));
            fill_rounded_rect(r.x, r.y, r.w - 4, r.h - 4, 10, fill);
            stroke_rounded_rect(r.x, r.y, r.w - 4, r.h - 4, 10,
                                highlighted ? pal.accent : pal.shine_border, 3);
        }
    }

    void fill_circle(int cx, int cy, int r, uint32_t col) {
        if (r <= 0) return;
        for (int dy = -r; dy <= r; ++dy) {
            int span = static_cast<int>(std::sqrt(std::max(0, r * r - dy * dy)));
            fill_rect(cx - span, cy + dy, span * 2 + 1, 1, col);
        }
    }

    void stroke_circle(int cx, int cy, int r, int thickness, uint32_t col) {
        if (r <= 0 || thickness <= 0) return;
        int r_in = std::max(0, r - thickness);
        uint8_t a = static_cast<uint8_t>((col >> 24) & 0xFFu);
        for (int dy = -r; dy <= r; ++dy) {
            int py = cy + dy;
            if (py < 0 || py >= h) continue;
            for (int dx = -r; dx <= r; ++dx) {
                int d2 = dx * dx + dy * dy;
                if (d2 <= r * r && d2 >= r_in * r_in) {
                    blend_pixel(cx + dx, py, col, a);
                }
            }
        }
    }

    // Xtraps Precision Cubic Bezier Curves (matches XtrapsWavePrimary & XtrapsWaveSecondary)
    void draw_cubic_bezier(float x0, float y0, float x1, float y1,
                           float x2, float y2, float x3, float y3,
                           uint32_t col_a, uint32_t col_b, uint8_t alpha, int radius = 2) {
        const int steps = std::max(120, w / 3);
        for (int i = 0; i <= steps; ++i) {
            float t = static_cast<float>(i) / static_cast<float>(steps);
            float u = 1.0f - t;
            float b0 = u * u * u;
            float b1 = 3.0f * u * u * t;
            float b2 = 3.0f * u * t * t;
            float b3 = t * t * t;
            int px = static_cast<int>(b0 * x0 + b1 * x1 + b2 * x2 + b3 * x3);
            int py = static_cast<int>(b0 * y0 + b1 * y1 + b2 * y2 + b3 * y3);
            uint32_t c = (lerp_color(col_a, col_b, t) & 0x00FFFFFFu) | (static_cast<uint32_t>(alpha) << 24);
            fill_circle(px, py, radius, c);
        }
    }

    void draw_xtraps_waves(double anim_time, const Palette& pal) {
        float wf = static_cast<float>(std::sin(anim_time * 0.9));
        float fw = static_cast<float>(w);
        float fh = static_cast<float>(h);
        uint8_t a1 = pal.dark ? 115 : 75;
        uint8_t a2 = pal.dark ? 90  : 60;

        // Primary Xtraps Wave (3 cubic segments matching SmartViewDesignSystem.swift)
        float ox1 = wf * 5.0f, oy1 = wf * 9.0f;
        draw_cubic_bezier(0 + ox1, fh * 0.18f + oy1,
                          fw * 0.15f + ox1, fh * 0.16f + oy1,
                          fw * 0.30f + ox1, fh * 0.35f + oy1,
                          fw * 0.45f + ox1, fh * 0.58f + oy1,
                          pal.accent, pal.cs_cyan, a1, 2);
        draw_cubic_bezier(fw * 0.45f + ox1, fh * 0.58f + oy1,
                          fw * 0.58f + ox1, fh * 0.76f + oy1,
                          fw * 0.70f + ox1, fh * 0.78f + oy1,
                          fw * 0.82f + ox1, fh * 0.62f + oy1,
                          pal.cs_cyan, pal.accent, a1, 2);
        draw_cubic_bezier(fw * 0.82f + ox1, fh * 0.62f + oy1,
                          fw * 0.90f + ox1, fh * 0.50f + oy1,
                          fw * 0.96f + ox1, fh * 0.28f + oy1,
                          fw + ox1, fh * 0.14f + oy1,
                          pal.accent, pal.cs_cyan, a1, 2);

        // Secondary Xtraps Wave
        float ox2 = -wf * 6.0f, oy2 = -wf * 7.0f;
        draw_cubic_bezier(0 + ox2, fh * 0.44f + oy2,
                          fw * 0.15f + ox2, fh * 0.37f + oy2,
                          fw * 0.35f + ox2, fh * 0.32f + oy2,
                          fw * 0.55f + ox2, fh * 0.32f + oy2,
                          pal.accent_secondary, pal.accent, a2, 2);
        draw_cubic_bezier(fw * 0.55f + ox2, fh * 0.32f + oy2,
                          fw * 0.72f + ox2, fh * 0.32f + oy2,
                          fw * 0.83f + ox2, fh * 0.42f + oy2,
                          fw * 0.88f + ox2, fh * 0.35f + oy2,
                          pal.accent, pal.cs_cyan, a2, 2);
        draw_cubic_bezier(fw * 0.88f + ox2, fh * 0.35f + oy2,
                          fw * 0.93f + ox2, fh * 0.22f + oy2,
                          fw * 0.97f + ox2, fh * 0.08f + oy2,
                          fw + ox2, 0.0f + oy2,
                          pal.cs_cyan, pal.accent_secondary, a2, 2);
    }

    void draw_arc_gauge(int cx, int cy, int r, int thickness, float norm01, uint32_t track_col, uint32_t active_col) {
        norm01 = std::max(0.0f, std::min(1.0f, norm01));
        const int steps = std::max(90, r * 3);
        const double start_deg = 135.0;
        const double sweep_deg = 270.0;
        const int dot_r = std::max(2, thickness / 2);
        for (int i = 0; i <= steps; ++i) {
            float t = static_cast<float>(i) / static_cast<float>(steps);
            double rad = (start_deg + sweep_deg * t) * 3.141592653589793 / 180.0;
            int px = cx + static_cast<int>(std::round(std::cos(rad) * r));
            int py = cy + static_cast<int>(std::round(std::sin(rad) * r));
            fill_circle(px, py, dot_r, (t <= norm01) ? active_col : track_col);
        }
        double krad = (start_deg + sweep_deg * norm01) * 3.141592653589793 / 180.0;
        int kx = cx + static_cast<int>(std::round(std::cos(krad) * r));
        int ky = cy + static_cast<int>(std::round(std::sin(krad) * r));
        fill_circle(kx, ky, dot_r + 3, rgb(255, 255, 255));
    }

    void draw_touch_slider(const Rect& rect, float norm01, uint32_t track_col, uint32_t fill_col) {
        norm01 = std::max(0.0f, std::min(1.0f, norm01));
        int rad = rect.h / 2;
        fill_rounded_rect(rect.x, rect.y, rect.w, rect.h, rad, track_col);
        int fw = std::max(rect.h, static_cast<int>(std::round(rect.w * norm01)));
        if (norm01 > 0.01f) {
            fill_rounded_rect(rect.x, rect.y, std::min(rect.w, fw), rect.h, rad, fill_col);
        }
        int kx = rect.x + std::max(rad, std::min(rect.w - rad, static_cast<int>(std::round(rect.w * norm01))));
        fill_circle(kx, rect.y + rad, std::max(4, rad - 3), rgb(255, 255, 255));
    }

    void draw_ambient_glow(int cx, int cy, int radius, uint32_t col, uint8_t max_alpha) {
        int x0 = std::max(0, cx - radius);
        int y0 = std::max(0, cy - radius);
        int x1 = std::min(w, cx + radius);
        int y1 = std::min(h, cy + radius);
        float inv_r2 = 1.0f / static_cast<float>(std::max(1, radius * radius));
        for (int py = y0; py < y1; py += 2) {
            int dy = py - cy;
            for (int px = x0; px < x1; px += 2) {
                int dx = px - cx;
                float d2 = static_cast<float>(dx * dx + dy * dy) * inv_r2;
                if (d2 < 1.0f) {
                    float f = 1.0f - d2;
                    uint8_t a = static_cast<uint8_t>(f * f * max_alpha);
                    if (a > 0) {
                        blend_pixel(px, py, col, a);
                        blend_pixel(px + 1, py, col, a);
                        blend_pixel(px, py + 1, col, a);
                        blend_pixel(px + 1, py + 1, col, a);
                    }
                }
            }
        }
    }

    void draw_text(int x, int y, const std::string& text, uint32_t col, int scale = 2, int max_w = 0) {
        int cx = x;
        int step = 8 * scale;
        size_t i = 0;
        while (i < text.size()) {
            if (text[i] == '\n') {
                cx = x;
                y += 10 * scale;
                ++i;
                continue;
            }
            if (max_w > 0 && (cx - x + step) > max_w) {
                fill_rect(cx, y + 6 * scale, scale, scale, col);
                fill_rect(cx + 2 * scale, y + 6 * scale, scale, scale, col);
                break;
            }
            const uint8_t* glyph = font::lookup_utf8(text, i);
            for (int row = 0; row < 8; ++row) {
                uint8_t bits = glyph[row];
                if (!bits) continue;
                for (int col_bit = 0; col_bit < 8; ++col_bit) {
                    if (bits & (0x80u >> col_bit)) {
                        fill_rect(cx + col_bit * scale, y + row * scale, scale, scale, col);
                    }
                }
            }
            cx += step;
        }
    }

    int measure_text(const std::string& text, int scale = 2) const {
        int count = 0;
        size_t i = 0;
        while (i < text.size()) {
            font::lookup_utf8(text, i);
            count++;
        }
        return count * 8 * scale;
    }

    void draw_text_centered(int cx, int y, const std::string& text, uint32_t col, int scale = 2) {
        int tw = measure_text(text, scale);
        draw_text(cx - tw / 2, y, text, col, scale);
    }

    void draw_minimal_icon(int cx, int cy, int r, int kind, uint32_t col) {
        switch (kind) {
            case 0: // Centro del Hogar
                for (int i = 0; i <= r; ++i) fill_rect(cx - i, cy - r + i, i * 2 + 1, 2, col);
                fill_rounded_rect(cx - (r * 2) / 3, cy, (r * 4) / 3 + 1, r, 2, col);
                break;
            case 1: // HomeKit / Accesorios
                fill_circle(cx, cy, std::max(3, r / 2), col);
                fill_rect(cx - 1, cy - r, 3, 3, col);
                fill_rect(cx - 1, cy + r - 2, 3, 3, col);
                fill_rect(cx - r, cy - 1, 3, 3, col);
                fill_rect(cx + r - 2, cy - 1, 3, 3, col);
                break;
            case 2: // Intercom CSMS / Pizarra
                fill_rounded_rect(cx - r, cy - (r * 2) / 3, r * 2, (r * 4) / 3, 4, col);
                fill_rect(cx - 3, cy + (r * 2) / 3, 5, 3, col);
                break;
            case 3: // Monitor Eco
                fill_circle(cx, cy + 1, std::max(4, (r * 2) / 3), col);
                fill_rect(cx - 1, cy + r / 2, 2, r / 2 + 2, col);
                break;
            default: // UI SmartOS / Enlace
                stroke_circle(cx, cy, r, 2, col);
                fill_circle(cx, cy, std::max(2, r / 3), col);
                break;
        }
    }
};

} // namespace smartview
