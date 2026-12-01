#pragma once
// =============================================================================
// SmartView OS — Square 1:1 Touchscreen Home Hub Shell UI (ES/EN)
// ES: Interfaz táctil nativa para pantallas cuadradas (StandBy, Casa, Pizarra +
//     Ecosistema CS, Ambiente, Salud/Sistema, SmartView Link + Teclado Táctil)
// EN: Native square touchscreen Home Hub UI (StandBy, Home, Board + CS Cloud,
//     Soundscape, Health/System, SmartView Link + On-Screen Touch Keyboard)
// =============================================================================

#include "smartview_backend.hpp"
#include "smartview_gfx.hpp"
#include "smartview_touch.hpp"

#include <cmath>
#include <cstdio>
#include <ctime>
#include <functional>
#include <string>
#include <vector>

namespace smartview {

struct HitBox {
    Rect rect;
    std::string id;
};

class SmartViewUI {
public:
    Framebuffer fb;
    TouchEngine touch;
    SmartViewBackend backend;

    int active_page = 0;          // 0..4
    bool standby_mode = false;
    bool shade_open = false;      // Pull-down Quick Control Center
    bool keyboard_open = false;   // Built-in Virtual Touch Keyboard
    std::string kb_buffer;

    bool should_quit = false;
    int frame_count = 0;
    double anim_time = 0.0;
    double telem_timer = 0.0;
    std::string render_backend_label = "Native Square FB";

    int calib_hits = 0;
    int calib_target_idx = 0;

    std::function<void(double, int)> on_play_tone;
    std::vector<HitBox> hits;

    // Active drag sliders
    Rect active_slider_rect{};
    std::string active_slider_id;

    SmartViewUI() {
        touch.rotation_deg = backend.rotation_deg;
    }

    void beep(double hz, int ms = 45) {
        if (on_play_tone && backend.volume > 0) {
            on_play_tone(hz, ms);
        }
    }

    void select_page(int p) {
        int np = std::max(0, std::min(4, p));
        if (np != active_page) {
            active_page = np;
            beep(540.0 + np * 45.0, 35);
        }
    }

    void tick(double dt) {
        anim_time += dt;
        telem_timer += dt;
        if (telem_timer >= 4.0) {
            telem_timer = 0.0;
            backend.refresh_telemetry();
        }
        GestureEvent gev = touch.tick(dt);
        if (gev == GestureEvent::LongPress && !keyboard_open && !shade_open) {
            standby_mode = !standby_mode;
            beep(standby_mode ? 392.0 : 659.25, 65);
        }
    }

    // Touch / Mouse unified entry points
    void on_pointer_down(int raw_x, int raw_y) {
        touch.rotation_deg = backend.rotation_deg;
        touch.pointer_down(raw_x, raw_y, fb.w, fb.h);

        // Check if finger landed on a continuous slider or dial
        active_slider_id.clear();
        for (const auto& h : hits) {
            if (h.id.rfind("slider:", 0) == 0 && h.rect.contains(touch.cur_x, touch.cur_y)) {
                active_slider_id = h.id;
                active_slider_rect = h.rect;
                touch.dragging_control = true;
                apply_slider_drag(touch.cur_x, touch.cur_y);
                break;
            }
        }
    }

    void on_pointer_move(int raw_x, int raw_y) {
        touch.rotation_deg = backend.rotation_deg;
        touch.pointer_move(raw_x, raw_y, fb.w, fb.h);
        if (touch.finger_down && !active_slider_id.empty()) {
            apply_slider_drag(touch.cur_x, touch.cur_y);
        }
    }

    void on_pointer_up(int raw_x, int raw_y) {
        touch.rotation_deg = backend.rotation_deg;
        bool was_slider = !active_slider_id.empty();
        active_slider_id.clear();
        GestureEvent ev = touch.pointer_up(raw_x, raw_y, fb.w, fb.h);
        if (was_slider) {
            backend.save_state();
            return;
        }

        if (standby_mode) {
            if (ev != GestureEvent::None) {
                standby_mode = false;
                beep(587.33, 50);
            }
            return;
        }

        if (ev == GestureEvent::SwipeDownTop && !keyboard_open) {
            shade_open = true;
            beep(520.0, 40);
            return;
        }
        if (ev == GestureEvent::SwipeUpBottom) {
            if (keyboard_open) { keyboard_open = false; return; }
            if (shade_open) { shade_open = false; return; }
            select_page(0);
            return;
        }
        if (!shade_open && !keyboard_open) {
            if (ev == GestureEvent::SwipeLeft) {
                select_page(active_page + 1);
                return;
            }
            if (ev == GestureEvent::SwipeRight) {
                select_page(active_page - 1);
                return;
            }
        }
        if (ev == GestureEvent::Tap) {
            dispatch_tap(touch.cur_x, touch.cur_y);
        }
    }

    void on_key_char(char ch) {
        if (keyboard_open) {
            if (ch == '\r' || ch == '\n') {
                if (!kb_buffer.empty()) backend.add_hub_note(kb_buffer);
                kb_buffer.clear();
                keyboard_open = false;
                beep(660.0, 50);
            } else if (ch == 8 || ch == 127) {
                if (!kb_buffer.empty()) kb_buffer.pop_back();
            } else if (ch == 27) {
                keyboard_open = false;
            } else if (ch >= 32 && ch <= 126 && kb_buffer.size() < 42) {
                kb_buffer.push_back(ch);
            }
            return;
        }
        if (ch >= '1' && ch <= '5') select_page(ch - '1');
        else if (ch == 't' || ch == 'T') {
            std::lock_guard<std::mutex> lk(backend.mtx);
            backend.dark_mode = !backend.dark_mode;
            backend.save_state();
        } else if (ch == 's' || ch == 'S') {
            standby_mode = !standby_mode;
        } else if (ch == 27) {
            if (shade_open) shade_open = false;
            else should_quit = true;
        }
    }

    void render(int width, int height) {
        fb.resize(width, height);
        hits.clear();

        bool dark = true;
        {
            std::lock_guard<std::mutex> lk(backend.mtx);
            dark = backend.dark_mode;
        }
        Palette pal = Palette::make(dark);
        fb.clear(pal.bg);

        const int S = std::min(fb.w, fb.h);
        const int pad = std::max(14, S / 38);

        if (standby_mode) {
            render_standby(pal, S, pad);
            touch.draw_ripples(fb, pal.accent);
            frame_count++;
            return;
        }

        // Subtle ambient glow tuned to active Home Hub state
        fb.draw_ambient_glow(fb.w / 4, fb.h / 5, S / 2, pal.accent, dark ? 28 : 16);
        fb.draw_ambient_glow((fb.w * 3) / 4, (fb.h * 3) / 4, S / 2, pal.accent_warm, dark ? 22 : 12);

        // Top Glance Bar (Clock, Host/IP, Shade pull handle, StandBy & Theme pills)
        const int top_h = std::max(46, S / 13);
        render_top_bar(pal, pad, top_h);

        // Bottom Touch Dock (5 fat-finger squircle page tabs)
        const int dock_h = std::max(64, S / 10);
        const int content_y = top_h + pad / 2;
        const int content_h = fb.h - content_y - dock_h - pad;

        // Horizontal swipe visual micro-shift
        int shift_x = static_cast<int>(touch.drag_offset_px);
        Rect area{pad + shift_x, content_y, fb.w - pad * 2, content_h};

        switch (active_page) {
            case 0: render_page_home(pal, area); break;
            case 1: render_page_board_cloud(pal, area); break;
            case 2: render_page_soundscape(pal, area); break;
            case 3: render_page_system_eco(pal, area); break;
            case 4: render_page_companion_link(pal, area); break;
            default: render_page_home(pal, area); break;
        }

        render_bottom_dock(pal, pad, dock_h);

        if (shade_open) {
            render_control_shade(pal, pad);
        }
        if (keyboard_open) {
            render_touch_keyboard(pal, pad);
        }

        // Software dimming overlay when brightness < 95 (great on HDMI/macOS panels without PWM)
        int br = 85;
        {
            std::lock_guard<std::mutex> lk(backend.mtx);
            br = backend.brightness;
        }
        if (br < 95) {
            uint8_t dim_alpha = static_cast<uint8_t>(((100 - br) * 150) / 100);
            fb.fill_rect(0, 0, fb.w, fb.h, rgb(0, 0, 0, dim_alpha));
        }

        touch.draw_ripples(fb, pal.accent);
        frame_count++;
    }

private:
    void add_hit(const Rect& r, const std::string& id) {
        hits.push_back({r, id});
    }

    static std::string current_hhmm() {
        time_t now = std::time(nullptr);
        struct tm tmv{};
        localtime_r(&now, &tmv);
        char buf[16];
        std::snprintf(buf, sizeof(buf), "%02d:%02d", tmv.tm_hour, tmv.tm_min);
        return buf;
    }

    static std::string current_date_es() {
        static const char* kDays[] = {"Dom", "Lun", "Mar", "Mie", "Jue", "Vie", "Sab"};
        static const char* kMonths[] = {"Ene", "Feb", "Mar", "Abr", "May", "Jun",
                                        "Jul", "Ago", "Sep", "Oct", "Nov", "Dic"};
        time_t now = std::time(nullptr);
        struct tm tmv{};
        localtime_r(&now, &tmv);
        char buf[48];
        std::snprintf(buf, sizeof(buf), "%s %d %s",
                      kDays[tmv.tm_wday % 7], tmv.tm_mday, kMonths[tmv.tm_mon % 12]);
        return buf;
    }

    void apply_slider_drag(int px, int py) {
        if (active_slider_rect.w <= 0) return;
        if (active_slider_id == "slider:climate_dial") {
            // Map horizontal/vertical drag across dial to 16.0 .. 30.0 C
            float norm = static_cast<float>(px - active_slider_rect.x) /
                         static_cast<float>(std::max(1, active_slider_rect.w));
            norm = std::max(0.0f, std::min(1.0f, norm));
            std::lock_guard<std::mutex> lk(backend.mtx);
            backend.climate_target = std::round((16.0 + norm * 14.0) * 2.0) / 2.0;
            return;
        }
        float norm = static_cast<float>(px - active_slider_rect.x) /
                     static_cast<float>(std::max(1, active_slider_rect.w));
        norm = std::max(0.0f, std::min(1.0f, norm));
        int pct = static_cast<int>(std::round(norm * 100.0f));
        if (active_slider_id == "slider:brightness") {
            backend.set_brightness(std::max(15, pct));
        } else if (active_slider_id == "slider:volume") {
            std::lock_guard<std::mutex> lk(backend.mtx);
            backend.volume = pct;
        } else if (active_slider_id == "slider:main_light") {
            std::lock_guard<std::mutex> lk(backend.mtx);
            if (!backend.nodes.empty()) {
                backend.nodes[0].level = pct;
                backend.nodes[0].active = (pct > 3);
            }
        }
        (void)py;
    }

    void dispatch_tap(int px, int py) {
        // Iterate reverse so top overlays (keyboard / shade) capture taps first
        for (int i = static_cast<int>(hits.size()) - 1; i >= 0; --i) {
            if (!hits[i].rect.contains(px, py)) continue;
            const std::string id = hits[i].id;

            if (id == "noop") return;
            if (id == "shade:open") { shade_open = !shade_open; beep(520.0, 35); return; }
            if (id == "shade:close") { shade_open = false; beep(440.0, 35); return; }
            if (id == "standby:enter") { shade_open = false; standby_mode = true; beep(392.0, 60); return; }
            if (id == "theme:toggle") {
                {
                    std::lock_guard<std::mutex> lk(backend.mtx);
                    backend.dark_mode = !backend.dark_mode;
                }
                backend.save_state();
                beep(620.0, 35);
                return;
            }
            if (id.rfind("dock:", 0) == 0) {
                select_page(std::atoi(id.c_str() + 5));
                return;
            }
            if (id.rfind("scene:", 0) == 0) {
                backend.apply_scene(std::atoi(id.c_str() + 6));
                beep(680.0, 45);
                return;
            }
            if (id == "climate:minus") {
                {
                    std::lock_guard<std::mutex> lk(backend.mtx);
                    backend.climate_target = std::max(16.0, backend.climate_target - 0.5);
                }
                backend.save_state();
                beep(480.0, 30);
                return;
            }
            if (id == "climate:plus") {
                {
                    std::lock_guard<std::mutex> lk(backend.mtx);
                    backend.climate_target = std::min(30.0, backend.climate_target + 0.5);
                }
                backend.save_state();
                beep(580.0, 30);
                return;
            }
            if (id.rfind("node:", 0) == 0) {
                size_t idx = static_cast<size_t>(std::atoi(id.c_str() + 5));
                {
                    std::lock_guard<std::mutex> lk(backend.mtx);
                    if (idx < backend.nodes.size()) {
                        backend.nodes[idx].active = !backend.nodes[idx].active;
                    }
                }
                backend.save_state();
                beep(600.0, 35);
                return;
            }
            if (id == "kb:open") {
                keyboard_open = true;
                beep(560.0, 35);
                return;
            }
            if (id == "kb:close") {
                keyboard_open = false;
                beep(430.0, 35);
                return;
            }
            if (id == "kb:back") {
                if (!kb_buffer.empty()) kb_buffer.pop_back();
                beep(460.0, 25);
                return;
            }
            if (id == "kb:space") {
                if (kb_buffer.size() < 42) kb_buffer.push_back(' ');
                beep(500.0, 25);
                return;
            }
            if (id == "kb:send") {
                if (!kb_buffer.empty()) backend.add_hub_note(kb_buffer);
                kb_buffer.clear();
                keyboard_open = false;
                beep(740.0, 55);
                return;
            }
            if (id.rfind("kb:key:", 0) == 0 && id.size() >= 8) {
                if (kb_buffer.size() < 42) kb_buffer.push_back(id[7]);
                beep(520.0, 20);
                return;
            }
            if (id == "cloud:refresh") {
                backend.fetch_cloud_ecosystem_async();
                beep(640.0, 40);
                return;
            }
            if (id.rfind("sound:", 0) == 0) {
                int sc = std::atoi(id.c_str() + 6);
                {
                    std::lock_guard<std::mutex> lk(backend.mtx);
                    backend.soundscape = sc;
                }
                backend.save_state();
                const double freqs[4] = {330.0, 440.0, 523.25, 659.25};
                beep(freqs[sc % 4], 80);
                return;
            }
            if (id == "pin:regen") {
                {
                    std::lock_guard<std::mutex> lk(backend.mtx);
                    backend.regenerate_pair_code();
                }
                beep(700.0, 45);
                return;
            }
            if (id.rfind("rot:", 0) == 0) {
                int rdeg = std::atoi(id.c_str() + 4);
                {
                    std::lock_guard<std::mutex> lk(backend.mtx);
                    backend.rotation_deg = rdeg;
                }
                touch.rotation_deg = rdeg;
                backend.save_state();
                beep(590.0, 40);
                return;
            }
            if (id == "calib:hit") {
                calib_hits++;
                calib_target_idx = (calib_target_idx + 1) % 4;
                beep(780.0, 35);
                return;
            }
            return;
        }
    }

    void render_standby(const Palette& pal, int S, int pad) {
        double pulse = 0.5 + 0.5 * std::sin(anim_time * 1.8);
        fb.draw_ambient_glow(fb.w / 2, fb.h / 2, S / 2, pal.accent,
                             static_cast<uint8_t>(18 + pulse * 26));

        int clk_scale = std::max(5, S / 95);
        std::string hhmm = current_hhmm();
        int clk_y = fb.h / 2 - (8 * clk_scale) / 2 - S / 14;
        fb.draw_text_centered(fb.w / 2, clk_y, hhmm, pal.text_primary, clk_scale);

        fb.draw_text_centered(fb.w / 2, clk_y + 8 * clk_scale + pad,
                              current_date_es(), pal.accent, std::max(2, S / 260));

        double ct = 22.0;
        std::string host;
        {
            std::lock_guard<std::mutex> lk(backend.mtx);
            ct = backend.climate_target;
            host = backend.telemetry.hostname;
        }
        char info[96];
        std::snprintf(info, sizeof(info), "Clima %.1f°C  •  %s", ct, host.c_str());
        fb.draw_text_centered(fb.w / 2, fb.h - pad * 4, info, pal.text_secondary, 2);
        fb.draw_text_centered(fb.w / 2, fb.h - pad * 2, "Toca la pantalla para activar SmartView",
                              pal.text_secondary, 1);
    }

    void render_top_bar(const Palette& pal, int pad, int top_h) {
        // Center pull-down pill indicator
        int pill_w = std::max(56, fb.w / 9);
        Rect pull_hit{fb.w / 2 - pill_w, 0, pill_w * 2, top_h};
        fb.fill_rounded_rect(fb.w / 2 - pill_w / 2, 8, pill_w, 5, 2, pal.border);
        add_hit(pull_hit, "shade:open");

        std::string clock_txt = current_hhmm() + "  •  " + current_date_es();
        fb.draw_text(pad, 15, clock_txt, pal.text_primary, 2);

        // Right quick pills: Theme & StandBy
        int btn_w = 88, btn_h = top_h - 14;
        Rect sb_rect{fb.w - pad - btn_w, 9, btn_w, btn_h};
        fb.fill_rounded_rect(sb_rect.x, sb_rect.y, sb_rect.w, sb_rect.h, btn_h / 2, pal.surface_alt);
        fb.draw_text_centered(sb_rect.x + sb_rect.w / 2, sb_rect.y + (btn_h - 16) / 2, "Reposo", pal.text_primary, 2);
        add_hit(sb_rect, "standby:enter");

        Rect th_rect{sb_rect.x - 8 - btn_w, 9, btn_w, btn_h};
        fb.fill_rounded_rect(th_rect.x, th_rect.y, th_rect.w, th_rect.h, btn_h / 2, pal.surface_alt);
        fb.draw_text_centered(th_rect.x + th_rect.w / 2, th_rect.y + (btn_h - 16) / 2,
                              pal.dark ? "Claro" : "Oscuro", pal.accent, 2);
        add_hit(th_rect, "theme:toggle");
    }

    void render_bottom_dock(const Palette& pal, int pad, int dock_h) {
        static const char* kLabels[5] = {"Casa", "Pizarra", "Ambiente", "Sistema", "Enlace"};
        int dock_y = fb.h - dock_h - pad / 2;
        Rect bar{pad, dock_y, fb.w - pad * 2, dock_h};
        fb.fill_rounded_rect(bar.x, bar.y, bar.w, bar.h, 22, pal.surface);
        fb.stroke_rounded_rect(bar.x, bar.y, bar.w, bar.h, 22, pal.border, 1);

        int gap = 8;
        int item_w = (bar.w - gap * 6) / 5;
        for (int i = 0; i < 5; ++i) {
            Rect ir{bar.x + gap + i * (item_w + gap), bar.y + 6, item_w, bar.h - 12};
            bool sel = (i == active_page);
            if (sel) {
                fb.fill_rounded_rect(ir.x, ir.y, ir.w, ir.h, 16, pal.surface_active);
                fb.stroke_rounded_rect(ir.x, ir.y, ir.w, ir.h, 16, pal.accent, 2);
            }
            uint32_t ic_col = sel ? pal.accent : pal.text_secondary;
            fb.draw_minimal_icon(ir.x + ir.w / 2, ir.y + ir.h / 2 - 9, 8, i, ic_col);
            fb.draw_text_centered(ir.x + ir.w / 2, ir.y + ir.h - 16, kLabels[i],
                                  sel ? pal.text_primary : pal.text_secondary, 1);
            add_hit(ir, "dock:" + std::to_string(i));
        }
    }

    void render_page_home(const Palette& pal, const Rect& a) {
        // Scene selector strip
        static const char* kScenes[4] = {"En Casa", "Noche", "Enfoque", "Eco"};
        int sc_h = std::max(40, a.h / 12);
        int gap = 10;
        int sc_w = (a.w - gap * 3) / 4;

        int active_sc = 0;
        double climate_c = 22.0;
        std::vector<SmartNode> nodes_copy;
        {
            std::lock_guard<std::mutex> lk(backend.mtx);
            active_sc = backend.active_scene;
            climate_c = backend.climate_target;
            nodes_copy = backend.nodes;
        }

        for (int i = 0; i < 4; ++i) {
            Rect sr{a.x + i * (sc_w + gap), a.y, sc_w, sc_h};
            bool on = (i == active_sc);
            fb.fill_rounded_rect(sr.x, sr.y, sr.w, sr.h, sc_h / 2, on ? pal.accent : pal.surface);
            if (!on) fb.stroke_rounded_rect(sr.x, sr.y, sr.w, sr.h, sc_h / 2, pal.border, 1);
            fb.draw_text_centered(sr.x + sr.w / 2, sr.y + (sr.h - 16) / 2, kScenes[i],
                                  on ? rgb(8, 12, 20) : pal.text_primary, 2);
            add_hit(sr, "scene:" + std::to_string(i));
        }

        // Main Square Split: Left = Circular Thermostat Touch Dial, Right = 2x2 Smart Nodes
        int body_y = a.y + sc_h + gap + 2;
        int body_h = a.h - sc_h - gap - 2;
        int dial_h = (body_h * 54) / 100;

        Rect dial_card{a.x, body_y, a.w, dial_h};
        fb.fill_rounded_rect(dial_card.x, dial_card.y, dial_card.w, dial_card.h, 24, pal.surface);
        fb.stroke_rounded_rect(dial_card.x, dial_card.y, dial_card.w, dial_card.h, 24, pal.border, 1);

        // Left side inside card: Circular Climate Dial
        int cx = dial_card.x + dial_card.w / 3;
        int cy = dial_card.y + dial_card.h / 2 + 6;
        int rad = std::max(46, std::min(dial_card.w / 4, dial_card.h / 2 - 20));
        float c_norm = static_cast<float>((climate_c - 16.0) / 14.0);
        fb.draw_arc_gauge(cx, cy, rad, 10, c_norm, pal.surface_alt, pal.accent_warm);
        add_hit({cx - rad, cy - rad, rad * 2, rad * 2}, "slider:climate_dial");

        char cbuf[24];
        std::snprintf(cbuf, sizeof(cbuf), "%.1f°", climate_c);
        fb.draw_text_centered(cx, cy - 14, cbuf, pal.text_primary, 3);
        fb.draw_text_centered(cx, cy + 16, "Clima Hub", pal.text_secondary, 1);

        // Large +/- touch buttons beside dial + Master Light Slider on right half
        int rx = dial_card.x + (dial_card.w * 56) / 100;
        int rw = dial_card.x + dial_card.w - rx - 18;
        int btn_h = std::max(42, dial_card.h / 4);
        int half_b = (rw - 10) / 2;

        Rect minus_r{rx, dial_card.y + 18, half_b, btn_h};
        Rect plus_r{rx + half_b + 10, dial_card.y + 18, half_b, btn_h};
        fb.fill_rounded_rect(minus_r.x, minus_r.y, minus_r.w, minus_r.h, 14, pal.surface_alt);
        fb.fill_rounded_rect(plus_r.x, plus_r.y, plus_r.w, plus_r.h, 14, pal.surface_alt);
        fb.draw_text_centered(minus_r.x + minus_r.w / 2, minus_r.y + (btn_h - 24) / 2, "-", pal.text_primary, 3);
        fb.draw_text_centered(plus_r.x + plus_r.w / 2, plus_r.y + (btn_h - 24) / 2, "+", pal.accent_warm, 3);
        add_hit(minus_r, "climate:minus");
        add_hit(plus_r, "climate:plus");

        // Dimmer touch slider for main light
        int main_lvl = (!nodes_copy.empty() && nodes_copy[0].active) ? nodes_copy[0].level : 0;
        fb.draw_text(rx, minus_r.y + btn_h + 18,
                     "Intensidad Luz (" + std::to_string(main_lvl) + "%)", pal.text_secondary, 1);
        Rect lslider{rx, minus_r.y + btn_h + 36, rw, std::max(30, dial_card.h / 6)};
        fb.draw_touch_slider(lslider, main_lvl / 100.0f, pal.surface_alt, pal.accent);
        add_hit(lslider, "slider:main_light");

        // Bottom 2x2 fat-finger Smart Node tiles
        int grid_y = dial_card.y + dial_card.h + gap;
        int grid_h = body_y + body_h - grid_y;
        int tile_w = (a.w - gap) / 2;
        int tile_h = (grid_h - gap) / 2;

        for (size_t i = 0; i < 4 && i < nodes_copy.size(); ++i) {
            int col = static_cast<int>(i % 2);
            int row = static_cast<int>(i / 2);
            Rect tr{a.x + col * (tile_w + gap), grid_y + row * (tile_h + gap), tile_w, tile_h};
            bool on = nodes_copy[i].active;
            fb.fill_rounded_rect(tr.x, tr.y, tr.w, tr.h, 20, on ? pal.surface_active : pal.surface);
            fb.stroke_rounded_rect(tr.x, tr.y, tr.w, tr.h, 20, on ? pal.accent : pal.border, on ? 2 : 1);

            uint32_t dot_c = on ? (i == 3 ? pal.accent_eco : pal.accent) : pal.text_secondary;
            fb.fill_circle(tr.x + 22, tr.y + tr.h / 2, 8, dot_c);
            fb.draw_text(tr.x + 40, tr.y + tr.h / 2 - 15, nodes_copy[i].label, pal.text_primary, 2, tr.w - 50);
            fb.draw_text(tr.x + 40, tr.y + tr.h / 2 + 8, on ? "Activo • Toca" : "Apagado • Toca",
                         on ? dot_c : pal.text_secondary, 1);
            add_hit(tr, "node:" + std::to_string(i));
        }
    }

    void render_page_board_cloud(const Palette& pal, const Rect& a) {
        std::vector<std::string> notes;
        std::vector<CloudFeedItem> feed;
        std::string cstatus;
        {
            std::lock_guard<std::mutex> lk(backend.mtx);
            notes = backend.hub_notes;
            feed = backend.cloud_feed;
            cstatus = backend.cloud_status;
        }

        int top_card_h = (a.h * 44) / 100;
        Rect ncard{a.x, a.y, a.w, top_card_h};
        fb.fill_rounded_rect(ncard.x, ncard.y, ncard.w, ncard.h, 22, pal.surface);
        fb.stroke_rounded_rect(ncard.x, ncard.y, ncard.w, ncard.h, 22, pal.border, 1);

        fb.draw_text(ncard.x + 18, ncard.y + 16, "Pizarra de Casa", pal.text_primary, 2);

        Rect kbtn{ncard.x + ncard.w - 178, ncard.y + 10, 162, 34};
        fb.fill_rounded_rect(kbtn.x, kbtn.y, kbtn.w, kbtn.h, 17, pal.accent);
        fb.draw_text_centered(kbtn.x + kbtn.w / 2, kbtn.y + 9, "+ Nota tactil", rgb(8, 12, 20), 2);
        add_hit(kbtn, "kb:open");

        if (notes.empty()) {
            fb.draw_text(ncard.x + 18, ncard.y + 62,
                         "Sin notas locales aun. Toca '+ Nota tactil' o envia\ndesde tu Companion App.",
                         pal.text_secondary, 2, ncard.w - 36);
        } else {
            int ny = ncard.y + 54;
            for (size_t i = 0; i < notes.size() && ny + 26 < ncard.y + ncard.h; ++i) {
                fb.fill_rounded_rect(ncard.x + 14, ny, ncard.w - 28, 28, 10, pal.surface_alt);
                fb.draw_text(ncard.x + 24, ny + 6, notes[i], pal.text_primary, 2, ncard.w - 48);
                ny += 34;
            }
        }

        // Bottom card: Live Coki Studios Cloud Pulse (Supabase)
        int b_y = ncard.y + ncard.h + 10;
        Rect ccard{a.x, b_y, a.w, a.y + a.h - b_y};
        fb.fill_rounded_rect(ccard.x, ccard.y, ccard.w, ccard.h, 22, pal.surface);
        fb.stroke_rounded_rect(ccard.x, ccard.y, ccard.w, ccard.h, 22, pal.border, 1);

        fb.draw_text(ccard.x + 18, ccard.y + 14, "Pulso Ecosistema CS", pal.text_primary, 2);
        fb.draw_text(ccard.x + 18, ccard.y + 36, cstatus, pal.accent_eco, 1, ccard.w - 150);

        Rect rbtn{ccard.x + ccard.w - 128, ccard.y + 10, 112, 32};
        fb.fill_rounded_rect(rbtn.x, rbtn.y, rbtn.w, rbtn.h, 16, pal.surface_alt);
        fb.draw_text_centered(rbtn.x + rbtn.w / 2, rbtn.y + 8, "Refrescar", pal.accent, 2);
        add_hit(rbtn, "cloud:refresh");

        int fy = ccard.y + 56;
        if (feed.empty()) {
            fb.draw_text(ccard.x + 18, fy + 10, "Toca 'Refrescar' para consultar Supabase en vivo.",
                         pal.text_secondary, 2, ccard.w - 36);
        } else {
            for (size_t i = 0; i < feed.size() && fy + 42 < ccard.y + ccard.h; ++i) {
                fb.fill_rounded_rect(ccard.x + 14, fy, ccard.w - 28, 42, 12, pal.surface_alt);
                fb.draw_text(ccard.x + 24, fy + 6, feed[i].title, pal.accent, 2, ccard.w - 48);
                fb.draw_text(ccard.x + 24, fy + 25, feed[i].subtitle, pal.text_secondary, 1, ccard.w - 48);
                fy += 48;
            }
        }
    }

    void render_page_soundscape(const Palette& pal, const Rect& a) {
        int sc = 0, vol = 60;
        {
            std::lock_guard<std::mutex> lk(backend.mtx);
            sc = backend.soundscape;
            vol = backend.volume;
        }
        static const char* kSoundNames[4] = {"Silencio", "Lluvia Suave", "Hogar Calido", "Pulso Zen"};

        int vis_h = (a.h * 46) / 100;
        Rect vcard{a.x, a.y, a.w, vis_h};
        fb.fill_rounded_rect(vcard.x, vcard.y, vcard.w, vcard.h, 24, pal.surface);
        fb.stroke_rounded_rect(vcard.x, vcard.y, vcard.w, vcard.h, 24, pal.border, 1);

        fb.draw_text(vcard.x + 20, vcard.y + 16, "Sonido Ambiente", pal.text_primary, 2);
        fb.draw_text(vcard.x + 20, vcard.y + 40, kSoundNames[sc % 4], pal.accent, 2);

        // Live animated waveform bars across square card
        int bars = 24;
        int bw = std::max(8, (vcard.w - 60) / (bars * 2));
        int base_y = vcard.y + vcard.h - 24;
        for (int i = 0; i < bars; ++i) {
            double amp = (sc == 0) ? 0.12 :
                (0.28 + 0.65 * std::fabs(std::sin(anim_time * (2.2 + sc * 0.6) + i * 0.45)));
            int bh = std::max(6, static_cast<int>(amp * (vcard.h - 86) * (vol / 100.0)));
            int bx = vcard.x + 30 + i * ((vcard.w - 60) / bars);
            fb.fill_rounded_rect(bx, base_y - bh, bw, bh, bw / 2,
                                 (i % 2 == 0) ? pal.accent : pal.accent_eco);
        }

        // 2x2 Soundscape selector pads
        int pad_y = vcard.y + vcard.h + 10;
        int slider_block_h = 74;
        int grid_h = a.y + a.h - pad_y - slider_block_h - 10;
        int tw = (a.w - 10) / 2;
        int th = (grid_h - 10) / 2;
        for (int i = 0; i < 4; ++i) {
            Rect r{a.x + (i % 2) * (tw + 10), pad_y + (i / 2) * (th + 10), tw, th};
            bool sel = (i == sc);
            fb.fill_rounded_rect(r.x, r.y, r.w, r.h, 18, sel ? pal.surface_active : pal.surface);
            fb.stroke_rounded_rect(r.x, r.y, r.w, r.h, 18, sel ? pal.accent : pal.border, sel ? 2 : 1);
            fb.draw_text_centered(r.x + r.w / 2, r.y + (r.h - 16) / 2, kSoundNames[i],
                                  sel ? pal.accent : pal.text_primary, 2);
            add_hit(r, "sound:" + std::to_string(i));
        }

        // Volume fat-finger touch slider
        Rect scard{a.x, a.y + a.h - slider_block_h, a.w, slider_block_h};
        fb.fill_rounded_rect(scard.x, scard.y, scard.w, scard.h, 20, pal.surface);
        fb.draw_text(scard.x + 18, scard.y + 10, "Volumen Maestro (" + std::to_string(vol) + "%)",
                     pal.text_secondary, 1);
        Rect vsl{scard.x + 18, scard.y + 30, scard.w - 36, 32};
        fb.draw_touch_slider(vsl, vol / 100.0f, pal.surface_alt, pal.accent);
        add_hit(vsl, "slider:volume");
    }

    void render_page_system_eco(const Palette& pal, const Rect& a) {
        SystemTelemetry t;
        int active_nodes = 0;
        {
            std::lock_guard<std::mutex> lk(backend.mtx);
            t = backend.telemetry;
            for (const auto& nd : backend.nodes) if (nd.active) active_nodes++;
        }

        Rect card{a.x, a.y, a.w, a.h};
        fb.fill_rounded_rect(card.x, card.y, card.w, card.h, 24, pal.surface);
        fb.stroke_rounded_rect(card.x, card.y, card.w, card.h, 24, pal.border, 1);

        fb.draw_text(card.x + 20, card.y + 18, "Salud del Hub & Energia", pal.text_primary, 2);
        fb.draw_text(card.x + 20, card.y + 44,
                     "Render: " + render_backend_label + "  •  " + std::to_string(fb.w) + "x" + std::to_string(fb.h),
                     pal.accent, 1);

        // Two circular gauges: RAM & Eco Efficiency
        int gy = card.y + 140;
        int gr = std::max(44, std::min(a.w / 5, a.h / 6));
        float ram_norm = (t.ram_total_mb > 0)
            ? static_cast<float>(t.ram_used_mb) / static_cast<float>(t.ram_total_mb) : 0.25f;
        float eco_norm = 1.0f - (active_nodes * 0.16f);

        int c1 = card.x + card.w / 4 + 12;
        int c2 = card.x + (card.w * 3) / 4 - 12;
        fb.draw_arc_gauge(c1, gy, gr, 9, ram_norm, pal.surface_alt, pal.accent);
        fb.draw_text_centered(c1, gy - 8, std::to_string(static_cast<int>(ram_norm * 100)) + "%", pal.text_primary, 2);
        fb.draw_text_centered(c1, gy + 14, "Memoria", pal.text_secondary, 1);

        fb.draw_arc_gauge(c2, gy, gr, 9, eco_norm, pal.surface_alt, pal.accent_eco);
        fb.draw_text_centered(c2, gy - 8, std::to_string(static_cast<int>(eco_norm * 100)) + "%", pal.text_primary, 2);
        fb.draw_text_centered(c2, gy + 14, "Indice Eco", pal.text_secondary, 1);

        // Real Hardware / Kernel specs table
        int ry = gy + gr + 28;
        auto draw_row = [&](const std::string& k, const std::string& v) {
            if (ry + 32 > card.y + card.h - 10) return;
            fb.fill_rounded_rect(card.x + 18, ry, card.w - 36, 30, 10, pal.surface_alt);
            fb.draw_text(card.x + 28, ry + 7, k, pal.text_secondary, 2);
            int vw = fb.measure_text(v, 2);
            fb.draw_text(card.x + card.w - 28 - vw, ry + 7, v, pal.text_primary, 2);
            ry += 36;
        };

        draw_row("Host", t.hostname);
        draw_row("Arquitectura", t.arch + " (" + std::to_string(t.cpu_cores) + " nucleos)");
        draw_row("Kernel", t.kernel.substr(0, 24));
        draw_row("IP Local", t.lan_ip);
        if (t.has_temp) {
            char tbuf[24];
            std::snprintf(tbuf, sizeof(tbuf), "%.1f °C", t.temp_c);
            draw_row("Temperatura SoC", tbuf);
        } else {
            draw_row("Uptime", std::to_string(t.uptime_sec / 60) + " min");
        }
    }

    void render_page_companion_link(const Palette& pal, const Rect& a) {
        std::string ip, pin, last_ev;
        int port = 8765, paired = 0, rot = 0;
        {
            std::lock_guard<std::mutex> lk(backend.mtx);
            ip = backend.telemetry.lan_ip;
            pin = backend.pair_code;
            port = backend.companion_port;
            paired = backend.paired_clients;
            last_ev = backend.last_companion_event;
            rot = backend.rotation_deg;
        }

        int top_h = (a.h * 50) / 100;
        Rect lcard{a.x, a.y, a.w, top_h};
        fb.fill_rounded_rect(lcard.x, lcard.y, lcard.w, lcard.h, 24, pal.surface);
        fb.stroke_rounded_rect(lcard.x, lcard.y, lcard.w, lcard.h, 24, pal.accent, 2);

        fb.draw_text(lcard.x + 20, lcard.y + 16, "SmartView Companion Link", pal.text_primary, 2);
        fb.draw_text(lcard.x + 20, lcard.y + 40,
                     "Endpoint: http://" + ip + ":" + std::to_string(port) + "/api/v1/status",
                     pal.accent, 1, lcard.w - 40);

        // Big 6-digit PIN badge for UI SmartView App
        fb.draw_text(lcard.x + 20, lcard.y + 68, "PIN de enlace:", pal.text_secondary, 2);
        fb.draw_text(lcard.x + 20, lcard.y + 92, pin, pal.accent_warm, 4);

        Rect rpin{lcard.x + lcard.w - 166, lcard.y + 84, 146, 40};
        fb.fill_rounded_rect(rpin.x, rpin.y, rpin.w, rpin.h, 16, pal.surface_alt);
        fb.draw_text_centered(rpin.x + rpin.w / 2, rpin.y + 12, "Nuevo PIN", pal.text_primary, 2);
        add_hit(rpin, "pin:regen");

        fb.draw_text(lcard.x + 20, lcard.y + lcard.h - 28,
                     "Clientes: " + std::to_string(paired) + "  •  " + last_ev,
                     pal.accent_eco, 1, lcard.w - 40);

        // Bottom half: Touchscreen Rotation (0/90/180/270) + Live Touch Calibration Pad
        int by = lcard.y + lcard.h + 10;
        int bh = a.y + a.h - by;
        Rect tcard{a.x, by, a.w, bh};
        fb.fill_rounded_rect(tcard.x, tcard.y, tcard.w, tcard.h, 24, pal.surface);
        fb.stroke_rounded_rect(tcard.x, tcard.y, tcard.w, tcard.h, 24, pal.border, 1);

        fb.draw_text(tcard.x + 20, tcard.y + 14, "Rotacion & Calibracion Tactil", pal.text_primary, 2);

        static const int kRots[4] = {0, 90, 180, 270};
        int rw = (tcard.w - 40 - 30) / 4;
        for (int i = 0; i < 4; ++i) {
            Rect rr{tcard.x + 20 + i * (rw + 10), tcard.y + 42, rw, 36};
            bool on = (rot == kRots[i]);
            fb.fill_rounded_rect(rr.x, rr.y, rr.w, rr.h, 14, on ? pal.accent : pal.surface_alt);
            fb.draw_text_centered(rr.x + rr.w / 2, rr.y + 10, std::to_string(kRots[i]) + "°",
                                  on ? rgb(8, 12, 20) : pal.text_primary, 2);
            add_hit(rr, "rot:" + std::to_string(kRots[i]));
        }

        // Interactive calibration target box
        Rect cpad{tcard.x + 20, tcard.y + 88, tcard.w - 40, std::max(44, tcard.h - 102)};
        fb.fill_rounded_rect(cpad.x, cpad.y, cpad.w, cpad.h, 16, pal.surface_alt);
        int tx = (calib_target_idx % 2 == 0) ? (cpad.x + 36) : (cpad.x + cpad.w - 36);
        int ty = (calib_target_idx < 2) ? (cpad.y + cpad.h / 2) : (cpad.y + cpad.h / 2);
        fb.stroke_circle(tx, ty, 16, 2, pal.accent);
        fb.fill_circle(tx, ty, 6, pal.accent_eco);
        add_hit({tx - 24, ty - 24, 48, 48}, "calib:hit");

        fb.draw_text_centered(cpad.x + cpad.w / 2, cpad.y + cpad.h / 2 - 8,
                              "Toques precisos: " + std::to_string(calib_hits), pal.text_secondary, 2);
    }

    void render_control_shade(const Palette& pal, int pad) {
        fb.fill_rect(0, 0, fb.w, fb.h, rgb(0, 0, 0, 155));
        add_hit({0, 0, fb.w, fb.h}, "shade:close");

        int sh = std::min(fb.h - pad * 2, 330);
        Rect card{pad, pad, fb.w - pad * 2, sh};
        fb.fill_rounded_rect(card.x, card.y, card.w, card.h, 26, pal.surface);
        fb.stroke_rounded_rect(card.x, card.y, card.w, card.h, 26, pal.accent, 2);
        add_hit(card, "noop");

        fb.draw_text(card.x + 22, card.y + 18, "Centro Rapido SmartView", pal.text_primary, 2);

        Rect cbtn{card.x + card.w - 110, card.y + 12, 92, 34};
        fb.fill_rounded_rect(cbtn.x, cbtn.y, cbtn.w, cbtn.h, 17, pal.surface_alt);
        fb.draw_text_centered(cbtn.x + cbtn.w / 2, cbtn.y + 9, "Cerrar", pal.accent, 2);
        add_hit(cbtn, "shade:close");

        int br = 85, vol = 60;
        {
            std::lock_guard<std::mutex> lk(backend.mtx);
            br = backend.brightness;
            vol = backend.volume;
        }

        fb.draw_text(card.x + 22, card.y + 62, "Brillo de Pantalla (" + std::to_string(br) + "%)", pal.text_secondary, 2);
        Rect bsl{card.x + 22, card.y + 88, card.w - 44, 38};
        fb.draw_touch_slider(bsl, br / 100.0f, pal.surface_alt, pal.accent_warm);
        add_hit(bsl, "slider:brightness");

        fb.draw_text(card.x + 22, card.y + 144, "Volumen (" + std::to_string(vol) + "%)", pal.text_secondary, 2);
        Rect vsl{card.x + 22, card.y + 170, card.w - 44, 38};
        fb.draw_touch_slider(vsl, vol / 100.0f, pal.surface_alt, pal.accent);
        add_hit(vsl, "slider:volume");

        int bw = (card.w - 54) / 2;
        Rect b1{card.x + 22, card.y + 230, bw, 46};
        Rect b2{card.x + 32 + bw, card.y + 230, bw, 46};
        fb.fill_rounded_rect(b1.x, b1.y, b1.w, b1.h, 16, pal.surface_alt);
        fb.fill_rounded_rect(b2.x, b2.y, b2.w, b2.h, 16, pal.surface_alt);
        fb.draw_text_centered(b1.x + b1.w / 2, b1.y + 15, pal.dark ? "Modo Claro" : "Modo Oscuro", pal.text_primary, 2);
        fb.draw_text_centered(b2.x + b2.w / 2, b2.y + 15, "Modo Reposo", pal.accent, 2);
        add_hit(b1, "theme:toggle");
        add_hit(b2, "standby:enter");
    }

    void render_touch_keyboard(const Palette& pal, int pad) {
        fb.fill_rect(0, 0, fb.w, fb.h, rgb(0, 0, 0, 165));
        add_hit({0, 0, fb.w, fb.h}, "kb:close");

        int kh = std::min(fb.h - pad * 2, std::max(300, (fb.h * 58) / 100));
        Rect card{pad, fb.h - kh - pad, fb.w - pad * 2, kh};
        fb.fill_rounded_rect(card.x, card.y, card.w, card.h, 24, pal.surface);
        fb.stroke_rounded_rect(card.x, card.y, card.w, card.h, 24, pal.accent, 2);
        add_hit(card, "noop");

        // Input preview field
        Rect field{card.x + 14, card.y + 14, card.w - 28, 44};
        fb.fill_rounded_rect(field.x, field.y, field.w, field.h, 12, pal.surface_alt);
        std::string shown = kb_buffer.empty() ? "Escribe tu nota con la pantalla tactil..." : (kb_buffer + "|");
        fb.draw_text(field.x + 14, field.y + 14, shown,
                     kb_buffer.empty() ? pal.text_secondary : pal.text_primary, 2, field.w - 28);

        static const char* kRows[3] = {"QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM"};
        int row_y = field.y + field.h + 12;
        int row_h = std::max(38, (card.h - 134) / 4);

        for (int r = 0; r < 3; ++r) {
            std::string keys = kRows[r];
            int n = static_cast<int>(keys.size());
            int kw = (card.w - 28 - (n - 1) * 6) / 10;
            int total_w = n * kw + (n - 1) * 6;
            int sx = card.x + (card.w - total_w) / 2;
            for (int k = 0; k < n; ++k) {
                Rect kr{sx + k * (kw + 6), row_y + r * (row_h + 6), kw, row_h};
                fb.fill_rounded_rect(kr.x, kr.y, kr.w, kr.h, 10, pal.surface_alt);
                std::string lbl(1, keys[static_cast<size_t>(k)]);
                fb.draw_text_centered(kr.x + kr.w / 2, kr.y + (kr.h - 16) / 2, lbl, pal.text_primary, 2);
                add_hit(kr, std::string("kb:key:") + keys[static_cast<size_t>(k)]);
            }
        }

        int bot_y = row_y + 3 * (row_h + 6);
        Rect cancel_r{card.x + 14, bot_y, 96, row_h};
        Rect space_r{cancel_r.x + 104, bot_y, card.w - 28 - 96 - 88 - 116 - 24, row_h};
        Rect back_r{space_r.x + space_r.w + 8, bot_y, 88, row_h};
        Rect send_r{back_r.x + 96, bot_y, 116, row_h};

        fb.fill_rounded_rect(cancel_r.x, cancel_r.y, cancel_r.w, cancel_r.h, 12, pal.surface_alt);
        fb.fill_rounded_rect(space_r.x, space_r.y, space_r.w, space_r.h, 12, pal.surface_alt);
        fb.fill_rounded_rect(back_r.x, back_r.y, back_r.w, back_r.h, 12, pal.surface_alt);
        fb.fill_rounded_rect(send_r.x, send_r.y, send_r.w, send_r.h, 12, pal.accent_eco);

        fb.draw_text_centered(cancel_r.x + cancel_r.w / 2, cancel_r.y + (row_h - 16) / 2, "Cerrar", pal.text_secondary, 2);
        fb.draw_text_centered(space_r.x + space_r.w / 2, space_r.y + (row_h - 16) / 2, "Espacio", pal.text_primary, 2);
        fb.draw_text_centered(back_r.x + back_r.w / 2, back_r.y + (row_h - 16) / 2, "Borrar", pal.danger, 2);
        fb.draw_text_centered(send_r.x + send_r.w / 2, send_r.y + (row_h - 16) / 2, "Guardar", rgb(8, 12, 20), 2);

        add_hit(cancel_r, "kb:close");
        add_hit(space_r, "kb:space");
        add_hit(back_r, "kb:back");
        add_hit(send_r, "kb:send");
    }
};

} // namespace smartview
