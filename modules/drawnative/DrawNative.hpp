#pragma once
// =============================================================================
// DrawNative v1.0.0 — Flexible Native Custom UI Drawing Library (C++17)
// Coki Studios — Works directly on BGRA32 framebuffers (Linux /dev/fb0,
// Gamescope/Wayland, macOS Cocoa/CoreGraphics + Assembly) with ZERO templates.
// =============================================================================

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <functional>
#include <sstream>
#include <string>
#include <vector>

namespace drawnative {

struct Color {
    uint8_t r = 0, g = 0, b = 0, a = 255;

    static constexpr Color rgba(uint8_t r, uint8_t g, uint8_t b, uint8_t a = 255) {
        return {r, g, b, a};
    }

    static Color hex(const std::string& h, uint8_t alpha_override = 255) {
        std::string s = h;
        if (!s.empty() && s[0] == '#') s.erase(0, 1);
        unsigned int rv = 0, gv = 0, bv = 0, av = alpha_override;
        if (s.size() >= 6) {
            std::sscanf(s.substr(0, 2).c_str(), "%x", &rv);
            std::sscanf(s.substr(2, 2).c_str(), "%x", &gv);
            std::sscanf(s.substr(4, 2).c_str(), "%x", &bv);
            if (s.size() == 8) {
                std::sscanf(s.substr(6, 2).c_str(), "%x", &av);
            }
        }
        return {static_cast<uint8_t>(rv), static_cast<uint8_t>(gv),
                static_cast<uint8_t>(bv), static_cast<uint8_t>(av)};
    }

    constexpr uint32_t bgra32() const {
        return (static_cast<uint32_t>(a) << 24) |
               (static_cast<uint32_t>(r) << 16) |
               (static_cast<uint32_t>(g) << 8)  |
               static_cast<uint32_t>(b);
    }
};

struct Surface {
    int width = 0;
    int height = 0;
    uint32_t* pixels = nullptr; // BGRA32 (0xAARRGGBB)

    bool valid() const { return pixels != nullptr && width > 0 && height > 0; }

    inline void blend_px(int x, int y, Color c) {
        if (x < 0 || x >= width || y < 0 || y >= height || c.a == 0) return;
        size_t idx = static_cast<size_t>(y) * static_cast<size_t>(width) + static_cast<size_t>(x);
        if (c.a == 255) {
            pixels[idx] = c.bgra32();
            return;
        }
        uint32_t dst = pixels[idx];
        uint32_t inv = 255u - c.a;
        uint32_t r = (static_cast<uint32_t>(c.r) * c.a + ((dst >> 16) & 0xFFu) * inv) >> 8;
        uint32_t g = (static_cast<uint32_t>(c.g) * c.a + ((dst >> 8)  & 0xFFu) * inv) >> 8;
        uint32_t b = (static_cast<uint32_t>(c.b) * c.a + (dst         & 0xFFu) * inv) >> 8;
        pixels[idx] = 0xFF000000u | (r << 16) | (g << 8) | b;
    }
};

struct HitTarget {
    int x = 0, y = 0, w = 0, h = 0;
    std::string id;
    std::function<void()> on_click;

    bool hit(int px, int py) const {
        return px >= x && px < x + w && py >= y && py < y + h;
    }
};

class Canvas {
public:
    Surface surface;
    std::vector<HitTarget> targets;

    Canvas(uint32_t* buf, int w, int h) : surface{w, h, buf} {}

    Canvas& clear(Color c) {
        if (!surface.valid()) return *this;
        uint32_t p = c.bgra32();
        size_t n = static_cast<size_t>(surface.width) * static_cast<size_t>(surface.height);
        for (size_t i = 0; i < n; ++i) surface.pixels[i] = p;
        targets.clear();
        return *this;
    }

    Canvas& gradient(int x, int y, int w, int h, Color c1, Color c2, bool vertical = true) {
        if (!surface.valid() || w <= 0 || h <= 0) return *this;
        int x0 = std::max(0, x), y0 = std::max(0, y);
        int x1 = std::min(surface.width, x + w), y1 = std::min(surface.height, y + h);
        for (int py = y0; py < y1; ++py) {
            float ty = vertical ? static_cast<float>(py - y) / static_cast<float>(std::max(1, h - 1)) : 0.0f;
            for (int px = x0; px < x1; ++px) {
                float t = vertical ? ty : static_cast<float>(px - x) / static_cast<float>(std::max(1, w - 1));
                Color c{
                    static_cast<uint8_t>(c1.r + (c2.r - c1.r) * t),
                    static_cast<uint8_t>(c1.g + (c2.g - c1.g) * t),
                    static_cast<uint8_t>(c1.b + (c2.b - c1.b) * t),
                    255
                };
                surface.blend_px(px, py, c);
            }
        }
        return *this;
    }

    Canvas& rect(int x, int y, int w, int h, Color fill, int radius = 0, Color border = Color::rgba(0,0,0,0)) {
        if (!surface.valid() || w <= 0 || h <= 0) return *this;
        int r = std::min(radius, std::min(w / 2, h / 2));
        auto fill_span = [&](int sx, int sy, int sw, Color col) {
            int cx0 = std::max(0, sx), cx1 = std::min(surface.width, sx + sw);
            if (sy < 0 || sy >= surface.height) return;
            for (int px = cx0; px < cx1; ++px) surface.blend_px(px, sy, col);
        };
        for (int dy = 0; dy < h; ++dy) {
            int inset = 0;
            if (r > 1 && dy < r) {
                double d = (r - dy) - 0.5;
                inset = static_cast<int>(std::floor(r - std::sqrt(std::max(0.0, r * r - d * d))));
            } else if (r > 1 && dy >= h - r) {
                double d = (dy - (h - r)) + 0.5;
                inset = static_cast<int>(std::floor(r - std::sqrt(std::max(0.0, r * r - d * d))));
            }
            fill_span(x + inset, y + dy, w - inset * 2, fill);
            if (border.a > 0) {
                if (dy == 0 || dy == h - 1) {
                    fill_span(x + inset, y + dy, w - inset * 2, border);
                } else {
                    surface.blend_px(x + inset, y + dy, border);
                    surface.blend_px(x + w - 1 - inset, y + dy, border);
                }
            }
        }
        return *this;
    }

    Canvas& glass(int x, int y, int w, int h, Color tint, uint8_t alpha = 28, int radius = 14,
                  Color border = Color::rgba(255, 255, 255, 55)) {
        tint.a = alpha;
        return rect(x, y, w, h, tint, radius, border);
    }

    Canvas& circle(int cx, int cy, int r, Color fill) {
        if (!surface.valid() || r <= 0) return *this;
        for (int dy = -r; dy <= r; ++dy) {
            int span = static_cast<int>(std::sqrt(std::max(0, r * r - dy * dy)));
            for (int px = cx - span; px <= cx + span; ++px) surface.blend_px(px, cy + dy, fill);
        }
        return *this;
    }

    Canvas& glow(int cx, int cy, int r, Color col, uint8_t max_alpha = 40) {
        if (!surface.valid() || r <= 0) return *this;
        int x0 = std::max(0, cx - r), y0 = std::max(0, cy - r);
        int x1 = std::min(surface.width, cx + r), y1 = std::min(surface.height, cy + r);
        float inv_r2 = 1.0f / static_cast<float>(r * r);
        for (int py = y0; py < y1; py += 2) {
            int dy = py - cy;
            for (int px = x0; px < x1; px += 2) {
                int dx = px - cx;
                float d2 = static_cast<float>(dx * dx + dy * dy) * inv_r2;
                if (d2 < 1.0f) {
                    float f = 1.0f - d2;
                    Color gcol{col.r, col.g, col.b, static_cast<uint8_t>(f * f * max_alpha)};
                    surface.blend_px(px, py, gcol);
                    surface.blend_px(px + 1, py, gcol);
                    surface.blend_px(px, py + 1, gcol);
                    surface.blend_px(px + 1, py + 1, gcol);
                }
            }
        }
        return *this;
    }

    Canvas& progress(int x, int y, int w, int h, float ratio, Color fill, Color track, int radius = 5) {
        rect(x, y, w, h, track, radius);
        float r = std::max(0.0f, std::min(1.0f, ratio));
        int fw = static_cast<int>(w * r);
        if (fw > 1) rect(x, y, fw, h, fill, radius);
        return *this;
    }

    Canvas& chart_bars(int x, int y, int w, int h, const std::vector<float>& values, Color bar_col, Color bg_col, int radius = 10) {
        rect(x, y, w, h, bg_col, radius);
        if (values.empty()) return *this;
        float maxv = 1.0f;
        for (float v : values) if (v > maxv) maxv = v;
        int pad = 12, gap = 6;
        int usable_w = std::max(10, w - pad * 2 - gap * static_cast<int>(values.size() - 1));
        int bw = std::max(4, usable_w / static_cast<int>(values.size()));
        int max_bh = std::max(8, h - pad * 2);
        for (size_t i = 0; i < values.size(); ++i) {
            int bh = std::max(3, static_cast<int>((values[i] / maxv) * max_bh));
            int bx = x + pad + static_cast<int>(i) * (bw + gap);
            int by = y + h - pad - bh;
            rect(bx, by, bw, bh, bar_col, 3);
        }
        return *this;
    }

    Canvas& hit_region(int x, int y, int w, int h, const std::string& id, std::function<void()> cb) {
        targets.push_back({x, y, w, h, id, std::move(cb)});
        return *this;
    }

    bool dispatch_click(int px, int py) const {
        for (auto it = targets.rbegin(); it != targets.rend(); ++it) {
            if (it->hit(px, py) && it->on_click) {
                it->on_click();
                return true;
            }
        }
        return false;
    }
};

} // namespace drawnative
