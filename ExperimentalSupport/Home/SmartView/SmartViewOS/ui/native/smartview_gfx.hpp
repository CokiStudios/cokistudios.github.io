#pragma once
// =============================================================================
// SmartView OS — Square 1:1 Framebuffer 2D Graphics Engine (BGRA32 + Assembly)
// ES: Motor gráfico dinámico sin dimensiones fijas para paneles cuadrados 1:1
// EN: Dynamic resolution-independent 2D engine for 1:1 square touch displays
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

struct Rect {
    int x = 0, y = 0, w = 0, h = 0;
    bool contains(int px, int py) const {
        return px >= x && px < x + w && py >= y && py < y + h;
    }
};

struct Palette {
    bool dark = true;
    uint32_t bg;
    uint32_t surface;
    uint32_t surface_alt;
    uint32_t surface_active;
    uint32_t border;
    uint32_t text_primary;
    uint32_t text_secondary;
    uint32_t accent;        // Coki Cyan / Teal
    uint32_t accent_warm;   // Warm Home Amber
    uint32_t accent_eco;    // Forkar Emerald
    uint32_t danger;

    static Palette make(bool dark_mode) {
        Palette p;
        p.dark = dark_mode;
        if (dark_mode) {
            p.bg             = rgb(8, 11, 18);
            p.surface        = rgb(19, 25, 38);
            p.surface_alt    = rgb(28, 36, 54);
            p.surface_active = rgb(34, 48, 72);
            p.border         = rgb(46, 60, 86);
            p.text_primary   = rgb(244, 247, 252);
            p.text_secondary = rgb(148, 163, 184);
            p.accent         = rgb(0, 212, 255);
            p.accent_warm    = rgb(255, 174, 66);
            p.accent_eco     = rgb(16, 214, 142);
            p.danger         = rgb(244, 78, 98);
        } else {
            p.bg             = rgb(242, 245, 250);
            p.surface        = rgb(255, 255, 255);
            p.surface_alt    = rgb(228, 234, 244);
            p.surface_active = rgb(212, 226, 248);
            p.border         = rgb(196, 206, 222);
            p.text_primary   = rgb(15, 23, 42);
            p.text_secondary = rgb(71, 85, 105);
            p.accent         = rgb(0, 122, 204);
            p.accent_warm    = rgb(217, 119, 6);
            p.accent_eco     = rgb(5, 150, 105);
            p.danger         = rgb(220, 38, 38);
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
            pixels.assign(static_cast<size_t>(w) * static_cast<size_t>(h), 0xFF080B12u);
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

    // Circular progress / thermostat arc (225 deg sweep from bottom-left to bottom-right)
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
        // Thumb knob
        double krad = (start_deg + sweep_deg * norm01) * 3.141592653589793 / 180.0;
        int kx = cx + static_cast<int>(std::round(std::cos(krad) * r));
        int ky = cy + static_cast<int>(std::round(std::sin(krad) * r));
        fill_circle(kx, ky, dot_r + 3, rgb(255, 255, 255));
    }

    // Fat-finger touch pill slider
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

    // Minimalist procedural icons (icon_rule.md: minimalista y ya)
    void draw_minimal_icon(int cx, int cy, int r, int kind, uint32_t col) {
        switch (kind) {
            case 0: // Home (roof + base)
                for (int i = 0; i <= r; ++i) {
                    fill_rect(cx - i, cy - r + i, i * 2 + 1, 2, col);
                }
                fill_rounded_rect(cx - (r * 2) / 3, cy, (r * 4) / 3 + 1, r, 2, col);
                break;
            case 1: // Light / Sun
                fill_circle(cx, cy, std::max(3, r / 2), col);
                fill_rect(cx - 1, cy - r, 3, 3, col);
                fill_rect(cx - 1, cy + r - 2, 3, 3, col);
                fill_rect(cx - r, cy - 1, 3, 3, col);
                fill_rect(cx + r - 2, cy - 1, 3, 3, col);
                break;
            case 2: // Lock / Security
                stroke_circle(cx, cy - r / 3, std::max(3, r / 2), 2, col);
                fill_rounded_rect(cx - (r * 2) / 3, cy - 1, (r * 4) / 3 + 1, r, 3, col);
                break;
            case 3: // Sound / Wave
                fill_rounded_rect(cx - r, cy - r / 3, 3, (r * 2) / 3, 1, col);
                fill_rounded_rect(cx - r / 2, cy - (r * 2) / 3, 3, (r * 4) / 3, 1, col);
                fill_rounded_rect(cx, cy - r, 3, r * 2, 1, col);
                fill_rounded_rect(cx + r / 2, cy - r / 2, 3, r, 1, col);
                break;
            case 4: // Eco / Leaf
                fill_circle(cx, cy + 1, std::max(4, (r * 2) / 3), col);
                fill_rect(cx - 1, cy + r / 2, 2, r / 2 + 2, col);
                break;
            default: // Link / Hub dot
                stroke_circle(cx, cy, r, 2, col);
                fill_circle(cx, cy, std::max(2, r / 3), col);
                break;
        }
    }
};

} // namespace smartview
