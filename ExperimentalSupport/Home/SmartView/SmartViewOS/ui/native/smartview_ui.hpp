#pragma once
// =============================================================================
// UI SmartOS 1.0 («BirdSide» • 01S011226) — Square 1:1 Touchscreen Shell (ES/EN)
// ES: Interfaz nativa de CS SmartView alineada 1:1 con el piloto actualizado:
//     Liquid Glass + Shine UI + Ondas Xtraps, HomeKit/Matter 1.4/Thread,
//     Intercom CSMS E2EE, Forkar Eco, Canales OTA y Bonjour _smartview._tcp
// EN: CS SmartView 1:1 square touchscreen shell matching the updated pilot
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

    int active_page = 0;          // 0=Hogar, 1=HomeKit, 2=Intercom, 3=Eco, 4=SmartOS
    bool standby_mode = false;    // Modo Ambiental Xtraps (HH:MM:SS)
    bool shade_open = false;      // Pull-down Quick Control Center
    bool keyboard_open = false;   // Built-in Virtual Touch Keyboard
    std::string kb_buffer;

    bool should_quit = false;
    int frame_count = 0;
    double anim_time = 0.0;
    double telem_timer = 0.0;
    std::string render_backend_label = "UI SmartOS Square FB";

    std::function<void(double, int)> on_play_tone;
    std::vector<HitBox> hits;

    Rect active_slider_rect{};
    std::string active_slider_id;

    SmartViewUI() {
        touch.rotation_deg = backend.rotation_deg;
    }

    void beep(double hz, int ms = 42) {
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

    void on_pointer_down(int raw_x, int raw_y) {
        touch.rotation_deg = backend.rotation_deg;
        touch.pointer_down(raw_x, raw_y, fb.w, fb.h);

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
            if (ev == GestureEvent::SwipeLeft) { select_page(active_page + 1); return; }
            if (ev == GestureEvent::SwipeRight) { select_page(active_page - 1); return; }
        }
        if (ev == GestureEvent::Tap) {
            dispatch_tap(touch.cur_x, touch.cur_y);
        }
    }

    void on_key_char(char ch) {
        if (keyboard_open) {
            if (ch == '\r' || ch == '\n') {
                if (!kb_buffer.empty()) backend.add_hub_note(kb_buffer, true);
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
        } else if (ch == 'g' || ch == 'G') {
            std::lock_guard<std::mutex> lk(backend.mtx);
            backend.visual_style = (backend.visual_style == 0) ? 1 : 0;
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
        VisualStyle vstyle = VisualStyle::LiquidGlass;
        {
            std::lock_guard<std::mutex> lk(backend.mtx);
            dark = backend.dark_mode;
            vstyle = (backend.visual_style == 1) ? VisualStyle::ShineUI : VisualStyle::LiquidGlass;
        }
        Palette pal = Palette::make(dark);
        fb.clear(pal.bg);

        const int S = std::min(fb.w, fb.h);
        const int pad = std::max(14, S / 40);

        // Ambient glow + animated Xtraps Bezier Curves (matches SmartViewDesignSystem.swift!)
        fb.draw_ambient_glow(fb.w / 4, fb.h / 4, S / 2, pal.accent, dark ? 34 : 16);
        fb.draw_ambient_glow((fb.w * 3) / 4, (fb.h * 3) / 4, S / 2, pal.cs_cyan, dark ? 26 : 14);
        fb.draw_xtraps_waves(anim_time, pal);

        if (standby_mode) {
            render_standby_xtraps(pal, S, pad);
            touch.draw_ripples(fb, pal.cs_cyan);
            frame_count++;
            return;
        }

        const int top_h = std::max(46, S / 13);
        render_top_status_bar(pal, vstyle, pad, top_h);

        const int dock_h = std::max(64, S / 10);
        const int content_y = top_h + pad / 2;
        const int content_h = fb.h - content_y - dock_h - pad;

        int shift_x = static_cast<int>(touch.drag_offset_px);
        Rect area{pad + shift_x, content_y, fb.w - pad * 2, content_h};

        switch (active_page) {
            case 0: render_page_hub_overview(pal, vstyle, area); break;
            case 1: render_page_homekit_matter(pal, vstyle, area); break;
            case 2: render_page_intercom_cloud(pal, vstyle, area); break;
            case 3: render_page_eco_telemetry(pal, vstyle, area); break;
            case 4: render_page_smartos_link(pal, vstyle, area); break;
            default: render_page_hub_overview(pal, vstyle, area); break;
        }

        render_floating_dock(pal, vstyle, pad, dock_h);

        if (shade_open) render_control_shade(pal, vstyle, pad);
        if (keyboard_open) render_touch_keyboard(pal, vstyle, pad);

        int br = 82;
        {
            std::lock_guard<std::mutex> lk(backend.mtx);
            br = backend.brightness;
        }
        if (br < 95) {
            uint8_t dim_alpha = static_cast<uint8_t>(((100 - br) * 145) / 100);
            fb.fill_rect(0, 0, fb.w, fb.h, rgb(0, 0, 0, dim_alpha));
        }

        touch.draw_ripples(fb, pal.cs_cyan);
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

    static std::string current_hhmmss() {
        time_t now = std::time(nullptr);
        struct tm tmv{};
        localtime_r(&now, &tmv);
        char buf[16];
        std::snprintf(buf, sizeof(buf), "%02d:%02d:%02d", tmv.tm_hour, tmv.tm_min, tmv.tm_sec);
        return buf;
    }

    static std::string current_date_es() {
        static const char* kDays[] = {"Domingo", "Lunes", "Martes", "Miercoles", "Jueves", "Viernes", "Sabado"};
        static const char* kMonths[] = {"Ene", "Feb", "Mar", "Abr", "May", "Jun",
                                        "Jul", "Ago", "Sep", "Oct", "Nov", "Dic"};
        time_t now = std::time(nullptr);
        struct tm tmv{};
        localtime_r(&now, &tmv);
        char buf[64];
        std::snprintf(buf, sizeof(buf), "%s %d %s",
                      kDays[tmv.tm_wday % 7], tmv.tm_mday, kMonths[tmv.tm_mon % 12]);
        return buf;
    }

    void apply_slider_drag(int px, int py) {
        if (active_slider_rect.w <= 0) return;
        float norm = static_cast<float>(px - active_slider_rect.x) /
                     static_cast<float>(std::max(1, active_slider_rect.w));
        norm = std::max(0.0f, std::min(1.0f, norm));
        if (active_slider_id == "slider:climate_dial") {
            std::lock_guard<std::mutex> lk(backend.mtx);
            backend.climate_target = std::round((16.0 + norm * 14.0) * 2.0) / 2.0;
            return;
        }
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
        for (int i = static_cast<int>(hits.size()) - 1; i >= 0; --i) {
            if (!hits[i].rect.contains(px, py)) continue;
            const std::string id = hits[i].id;

            if (id == "noop") return;
            if (id == "shade:open") { shade_open = !shade_open; beep(520.0, 35); return; }
            if (id == "shade:close") { shade_open = false; beep(440.0, 35); return; }
            if (id == "standby:enter") { shade_open = false; standby_mode = true; beep(392.0, 60); return; }
            if (id == "style:toggle") {
                {
                    std::lock_guard<std::mutex> lk(backend.mtx);
                    backend.visual_style = (backend.visual_style == 0) ? 1 : 0;
                }
                backend.save_state();
                beep(660.0, 35);
                return;
            }
            if (id == "theme:toggle") {
                {
                    std::lock_guard<std::mutex> lk(backend.mtx);
                    backend.dark_mode = !backend.dark_mode;
                }
                backend.save_state();
                beep(620.0, 35);
                return;
            }
            if (id.rfind("dock:", 0) == 0) { select_page(std::atoi(id.c_str() + 5)); return; }
            if (id.rfind("scene:", 0) == 0) { backend.apply_scene(std::atoi(id.c_str() + 6)); beep(680.0, 45); return; }
            if (id == "climate:minus") {
                { std::lock_guard<std::mutex> lk(backend.mtx); backend.climate_target = std::max(16.0, backend.climate_target - 0.5); }
                backend.save_state(); beep(480.0, 30); return;
            }
            if (id == "climate:plus") {
                { std::lock_guard<std::mutex> lk(backend.mtx); backend.climate_target = std::min(30.0, backend.climate_target + 0.5); }
                backend.save_state(); beep(580.0, 30); return;
            }
            if (id.rfind("node:", 0) == 0) {
                size_t idx = static_cast<size_t>(std::atoi(id.c_str() + 5));
                {
                    std::lock_guard<std::mutex> lk(backend.mtx);
                    if (idx < backend.nodes.size()) backend.nodes[idx].active = !backend.nodes[idx].active;
                }
                backend.save_state(); beep(600.0, 35); return;
            }
            if (id == "radio:thread") {
                { std::lock_guard<std::mutex> lk(backend.mtx); backend.thread_border_router = !backend.thread_border_router; }
                backend.save_state(); beep(610.0, 35); return;
            }
            if (id == "radio:matter") {
                { std::lock_guard<std::mutex> lk(backend.mtx); backend.matter_controller = !backend.matter_controller; }
                backend.save_state(); beep(630.0, 35); return;
            }
            if (id == "eco:window") {
                { std::lock_guard<std::mutex> lk(backend.mtx); backend.eco_night_window = !backend.eco_night_window; }
                backend.save_state(); beep(570.0, 35); return;
            }
            if (id == "kb:open") { keyboard_open = true; beep(560.0, 35); return; }
            if (id == "kb:close") { keyboard_open = false; beep(430.0, 35); return; }
            if (id == "kb:back") { if (!kb_buffer.empty()) kb_buffer.pop_back(); beep(460.0, 25); return; }
            if (id == "kb:space") { if (kb_buffer.size() < 42) kb_buffer.push_back(' '); beep(500.0, 25); return; }
            if (id == "kb:send") {
                if (!kb_buffer.empty()) backend.add_hub_note(kb_buffer, true);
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
            if (id == "cloud:refresh") { backend.fetch_cloud_ecosystem_async(); beep(640.0, 40); return; }
            if (id.rfind("chan:", 0) == 0) {
                int ch = std::atoi(id.c_str() + 5);
                { std::lock_guard<std::mutex> lk(backend.mtx); backend.release_channel = std::max(0, std::min(2, ch)); }
                backend.save_state(); beep(720.0, 50); return;
            }
            if (id == "pin:regen") {
                { std::lock_guard<std::mutex> lk(backend.mtx); backend.regenerate_pair_code(); }
                beep(700.0, 45); return;
            }
            if (id.rfind("rot:", 0) == 0) {
                int rdeg = std::atoi(id.c_str() + 4);
                { std::lock_guard<std::mutex> lk(backend.mtx); backend.rotation_deg = rdeg; }
                touch.rotation_deg = rdeg;
                backend.save_state(); beep(590.0, 40); return;
            }
            return;
        }
    }

    // Matches standByClockStage in SmartViewHubDashboardView.swift
    void render_standby_xtraps(const Palette& pal, int S, int pad) {
        SmartOSBuildInfo os_info;
        bool thread_on = true;
        std::string hname, room;
        {
            std::lock_guard<std::mutex> lk(backend.mtx);
            os_info = backend.current_os_build();
            thread_on = backend.thread_border_router;
            hname = backend.hub_name;
            room = backend.assigned_room;
        }

        int clk_scale = std::max(4, S / 115);
        std::string hhmmss = current_hhmmss();
        int clk_y = fb.h / 2 - (8 * clk_scale) / 2 - S / 14;
        fb.draw_text_centered(fb.w / 2, clk_y, hhmmss, pal.text_primary, clk_scale);

        fb.draw_text_centered(fb.w / 2, clk_y + 8 * clk_scale + 18,
                              "Modo Ambiental Xtraps • " + hname, pal.cs_cyan, 2);
        fb.draw_text_centered(fb.w / 2, clk_y + 8 * clk_scale + 44,
                              std::string(thread_on ? "Border Router Activo" : "Modo Ahorro") +
                              "  •  UI SmartOS " + os_info.codename,
                              pal.text_secondary, 1);
        fb.draw_text_centered(fb.w / 2, fb.h - pad * 2,
                              room + "  •  Toca para abrir Centro del Hogar", pal.text_secondary, 1);
    }

    // Matches Top Status Bar of SmartViewHardwarePilotCanvas
    void render_top_status_bar(const Palette& pal, VisualStyle vstyle, int pad, int top_h) {
        std::string hname, room;
        SmartOSBuildInfo os_info;
        {
            std::lock_guard<std::mutex> lk(backend.mtx);
            hname = backend.hub_name;
            room = backend.assigned_room;
            os_info = backend.current_os_build();
        }

        int pill_w = std::max(54, fb.w / 9);
        fb.fill_rounded_rect(fb.w / 2 - pill_w / 2, 6, pill_w, 4, 2, pal.border);
        add_hit({fb.w / 2 - pill_w, 0, pill_w * 2, top_h}, "shade:open");

        fb.fill_circle(pad + 6, top_h / 2 + 2, 5, pal.eco_green);
        fb.draw_text(pad + 18, top_h / 2 - 6, hname + " • " + room, pal.text_primary, 2, fb.w / 2);

        // Style badge button (Liquid Glass <-> Shine UI) + Reposo
        int sb_w = 82, st_w = 128, bh = top_h - 14;
        Rect sb_r{fb.w - pad - sb_w, 9, sb_w, bh};
        fb.fill_rounded_rect(sb_r.x, sb_r.y, sb_r.w, sb_r.h, bh / 2, pal.surface_alt);
        fb.draw_text_centered(sb_r.x + sb_r.w / 2, sb_r.y + (bh - 16) / 2, "Reloj", pal.cs_cyan, 2);
        add_hit(sb_r, "standby:enter");

        Rect st_r{sb_r.x - 8 - st_w, 9, st_w, bh};
        fb.fill_rounded_rect(st_r.x, st_r.y, st_r.w, st_r.h, bh / 2, pal.surface_alt);
        fb.draw_text_centered(st_r.x + st_r.w / 2, st_r.y + (bh - 16) / 2,
                              vstyle == VisualStyle::LiquidGlass ? "Liquid Glass" : "Shine UI",
                              pal.accent, 1);
        add_hit(st_r, "style:toggle");
        (void)os_info;
    }

    void render_floating_dock(const Palette& pal, VisualStyle vstyle, int pad, int dock_h) {
        static const char* kTabs[5] = {"Hogar", "HomeKit", "CSMS", "Eco Hub", "SmartOS"};
        Rect bar{pad, fb.h - dock_h - pad / 2, fb.w - pad * 2, dock_h};
        fb.draw_smartview_card(bar, vstyle, pal, false);

        int gap = 8;
        int iw = (bar.w - gap * 6 - 4) / 5;
        for (int i = 0; i < 5; ++i) {
            Rect ir{bar.x + gap + i * (iw + gap), bar.y + 6, iw, bar.h - 14};
            bool sel = (i == active_page);
            if (sel) {
                fb.fill_rounded_rect(ir.x, ir.y, ir.w, ir.h, vstyle == VisualStyle::ShineUI ? 8 : 14, pal.surface_active);
                fb.stroke_rounded_rect(ir.x, ir.y, ir.w, ir.h, vstyle == VisualStyle::ShineUI ? 8 : 14, pal.accent, 2);
            }
            fb.draw_minimal_icon(ir.x + ir.w / 2, ir.y + ir.h / 2 - 8, 7, i, sel ? pal.cs_cyan : pal.text_secondary);
            fb.draw_text_centered(ir.x + ir.w / 2, ir.y + ir.h - 14, kTabs[i],
                                  sel ? pal.text_primary : pal.text_secondary, 1);
            add_hit(ir, "dock:" + std::to_string(i));
        }
    }

    // Page 0: Centro del Hogar (Matches hubOverviewStage + interactive dial & tiles)
    void render_page_hub_overview(const Palette& pal, VisualStyle vstyle, const Rect& a) {
        SmartOSBuildInfo os_info;
        double climate_c = 22.0;
        bool thread_on = true, matter_on = true;
        std::string csid_txt;
        std::vector<SmartNode> nodes_copy;
        {
            std::lock_guard<std::mutex> lk(backend.mtx);
            os_info = backend.current_os_build();
            climate_c = backend.climate_target;
            thread_on = backend.thread_border_router;
            matter_on = backend.matter_controller;
            csid_txt = backend.csid_label;
            nodes_copy = backend.nodes;
        }

        // Hero Stage Card (Clock + CS ID SEP + 3 Metric Pills)
        int hero_h = (a.h * 38) / 100;
        Rect hero{a.x, a.y, a.w, hero_h};
        fb.draw_smartview_card(hero, vstyle, pal, false);

        fb.draw_text(hero.x + 18, hero.y + 14, current_hhmm(), pal.text_primary, 4);
        fb.draw_text(hero.x + 18, hero.y + 52, current_date_es(), pal.text_secondary, 1);

        std::string os_tag = "UI SmartOS " + os_info.version + " (" + os_info.build_number + ")";
        int tw = fb.measure_text(os_tag, 1);
        fb.draw_text(hero.x + hero.w - 18 - tw, hero.y + 16, os_tag, pal.cs_cyan, 1);

        std::string sep_tag = csid_txt + " • SEP AES-256";
        int sw = fb.measure_text(sep_tag, 1);
        fb.draw_text(hero.x + hero.w - 18 - sw, hero.y + 34, sep_tag, pal.eco_green, 1);

        // 3 Metric Tiles: Accesorios, Thread, Matter 1.4
        int my = hero.y + 74;
        int mh = std::max(44, hero.h - 88);
        int mw = (hero.w - 36 - 16) / 3;
        int on_count = 0;
        for (const auto& n : nodes_copy) if (n.active) on_count++;

        auto draw_pill_metric = [&](int idx, const std::string& k, const std::string& v, uint32_t col) {
            Rect mr{hero.x + 18 + idx * (mw + 8), my, mw, mh};
            fb.fill_rounded_rect(mr.x, mr.y, mr.w, mr.h, 12, pal.surface_alt);
            fb.draw_text(mr.x + 10, mr.y + 7, k, pal.text_secondary, 1, mr.w - 16);
            fb.draw_text(mr.x + 10, mr.y + 22, v, col, 2, mr.w - 16);
        };
        draw_pill_metric(0, "Accesorios", std::to_string(on_count) + "/" + std::to_string(nodes_copy.size()), pal.accent_warm);
        draw_pill_metric(1, "Red Thread", thread_on ? "Activo" : "Pausa", pal.cs_cyan);
        draw_pill_metric(2, "Matter", matter_on ? "v1.4 CS" : "Off", pal.eco_green);

        // Middle Climate Dial + Master Light Slider Card
        int mid_y = hero.y + hero.h + 10;
        int mid_h = (a.h * 33) / 100;
        Rect dcard{a.x, mid_y, a.w, mid_h};
        fb.draw_smartview_card(dcard, vstyle, pal, false);

        int cx = dcard.x + dcard.w / 4 + 8;
        int cy = dcard.y + dcard.h / 2 + 4;
        int rad = std::max(38, std::min(dcard.w / 5, dcard.h / 2 - 14));
        fb.draw_arc_gauge(cx, cy, rad, 8, static_cast<float>((climate_c - 16.0) / 14.0), pal.surface_alt, pal.cs_cyan);
        add_hit({cx - rad, cy - rad, rad * 2, rad * 2}, "slider:climate_dial");

        char cbuf[24];
        std::snprintf(cbuf, sizeof(cbuf), "%.1f°", climate_c);
        fb.draw_text_centered(cx, cy - 10, cbuf, pal.text_primary, 2);
        fb.draw_text_centered(cx, cy + 12, "Clima", pal.text_secondary, 1);

        int rx = dcard.x + (dcard.w * 48) / 100;
        int rw = dcard.x + dcard.w - rx - 18;
        Rect m_btn{rx, dcard.y + 14, (rw - 10) / 2, 34};
        Rect p_btn{rx + (rw - 10) / 2 + 10, dcard.y + 14, (rw - 10) / 2, 34};
        fb.fill_rounded_rect(m_btn.x, m_btn.y, m_btn.w, m_btn.h, 12, pal.surface_alt);
        fb.fill_rounded_rect(p_btn.x, p_btn.y, p_btn.w, p_btn.h, 12, pal.surface_alt);
        fb.draw_text_centered(m_btn.x + m_btn.w / 2, m_btn.y + 9, "-", pal.text_primary, 2);
        fb.draw_text_centered(p_btn.x + p_btn.w / 2, p_btn.y + 9, "+", pal.cs_cyan, 2);
        add_hit(m_btn, "climate:minus");
        add_hit(p_btn, "climate:plus");

        int mlvl = (!nodes_copy.empty() && nodes_copy[0].active) ? nodes_copy[0].level : 0;
        fb.draw_text(rx, dcard.y + 58, "Luz Sala (" + std::to_string(mlvl) + "%)", pal.text_secondary, 1);
        Rect lsl{rx, dcard.y + 74, rw, 28};
        fb.draw_touch_slider(lsl, mlvl / 100.0f, pal.surface_alt, pal.accent);
        add_hit(lsl, "slider:main_light");

        // Quick 2x2 Node Row at Bottom
        int gy = dcard.y + dcard.h + 10;
        int gh = a.y + a.h - gy;
        int gw = (a.w - 10) / 2;
        int rh = (gh - 8) / 2;
        for (size_t i = 0; i < 4 && i < nodes_copy.size(); ++i) {
            Rect nr{a.x + static_cast<int>(i % 2) * (gw + 10), gy + static_cast<int>(i / 2) * (rh + 8), gw, rh};
            bool on = nodes_copy[i].active;
            fb.draw_smartview_card(nr, vstyle, pal, on);
            fb.fill_circle(nr.x + 18, nr.y + nr.h / 2, 6, on ? pal.eco_green : pal.text_secondary);
            fb.draw_text(nr.x + 32, nr.y + nr.h / 2 - 8, nodes_copy[i].label, pal.text_primary, 2, nr.w - 42);
            add_hit(nr, "node:" + std::to_string(i));
        }
    }

    // Page 1: HomeKit, Matter 1.4 & Thread Border Router
    void render_page_homekit_matter(const Palette& pal, VisualStyle vstyle, const Rect& a) {
        static const char* kScenes[4] = {"Llegada Maps", "En Casa", "Noche Eco", "Enfoque"};
        int active_sc = 0;
        bool thread_on = true, matter_on = true;
        std::vector<SmartNode> nodes_copy;
        {
            std::lock_guard<std::mutex> lk(backend.mtx);
            active_sc = backend.active_scene;
            thread_on = backend.thread_border_router;
            matter_on = backend.matter_controller;
            nodes_copy = backend.nodes;
        }

        Rect topc{a.x, a.y, a.w, 108};
        fb.draw_smartview_card(topc, vstyle, pal, false);
        fb.draw_text(topc.x + 18, topc.y + 14, "Puente HomeKit + Matter 1.4", pal.text_primary, 2);
        fb.draw_text(topc.x + 18, topc.y + 36, "Control local sin accesorios ficticios • Cero latencia", pal.text_secondary, 1);

        int half = (topc.w - 46) / 2;
        Rect tb{topc.x + 18, topc.y + 56, half, 38};
        Rect mb{topc.x + 28 + half, topc.y + 56, half, 38};
        fb.fill_rounded_rect(tb.x, tb.y, tb.w, tb.h, 12, thread_on ? pal.cs_cyan : pal.surface_alt);
        fb.fill_rounded_rect(mb.x, mb.y, mb.w, mb.h, 12, matter_on ? pal.accent : pal.surface_alt);
        fb.draw_text_centered(tb.x + tb.w / 2, tb.y + 11, thread_on ? "Thread: Activo" : "Thread: Pausa",
                              thread_on ? rgb(6, 9, 15) : pal.text_primary, 2);
        fb.draw_text_centered(mb.x + mb.w / 2, mb.y + 11, matter_on ? "Matter 1.4: On" : "Matter 1.4: Off",
                              matter_on ? rgb(255, 255, 255) : pal.text_primary, 2);
        add_hit(tb, "radio:thread");
        add_hit(mb, "radio:matter");

        // Scenes strip
        int sy = topc.y + topc.h + 10;
        int sw = (a.w - 30) / 4;
        for (int i = 0; i < 4; ++i) {
            Rect sr{a.x + i * (sw + 10), sy, sw, 44};
            bool on = (i == active_sc);
            fb.fill_rounded_rect(sr.x, sr.y, sr.w, sr.h, 14, on ? pal.accent : pal.surface_alt);
            fb.draw_text_centered(sr.x + sr.w / 2, sr.y + 14, kScenes[i],
                                  on ? rgb(255, 255, 255) : pal.text_primary, 1);
            add_hit(sr, "scene:" + std::to_string(i));
        }

        // Room Accessories Grid
        int gy = sy + 54;
        int gh = a.y + a.h - gy;
        int tw = (a.w - 10) / 2;
        int th = (gh - 10) / 2;
        for (size_t i = 0; i < 4 && i < nodes_copy.size(); ++i) {
            Rect r{a.x + static_cast<int>(i % 2) * (tw + 10), gy + static_cast<int>(i / 2) * (th + 10), tw, th};
            bool on = nodes_copy[i].active;
            fb.draw_smartview_card(r, vstyle, pal, on);
            fb.draw_text(r.x + 18, r.y + 18, nodes_copy[i].label, pal.text_primary, 2, r.w - 36);
            fb.draw_text(r.x + 18, r.y + 42, nodes_copy[i].room, pal.text_secondary, 1, r.w - 36);
            fb.draw_text(r.x + 18, r.y + r.h - 28, on ? "ENCENDIDO" : "APAGADO",
                         on ? pal.eco_green : pal.text_secondary, 2);
            add_hit(r, "node:" + std::to_string(i));
        }
    }

    // Page 2: Intercomunicador CSMS E2EE + Coki Cloud
    void render_page_intercom_cloud(const Palette& pal, VisualStyle vstyle, const Rect& a) {
        std::vector<std::string> notes;
        std::vector<CloudFeedItem> feed;
        std::string cstatus;
        {
            std::lock_guard<std::mutex> lk(backend.mtx);
            notes = backend.hub_notes;
            feed = backend.cloud_feed;
            cstatus = backend.cloud_status;
        }

        int top_h = (a.h * 46) / 100;
        Rect icard{a.x, a.y, a.w, top_h};
        fb.draw_smartview_card(icard, vstyle, pal, false);

        fb.draw_text(icard.x + 18, icard.y + 14, "Intercomunicador CSMS E2EE", pal.text_primary, 2);
        fb.draw_text(icard.x + 18, icard.y + 36, "AES-256-GCM (enc:v1:) • Altavoz y Pizarra del Hub", pal.cs_cyan, 1);

        Rect kbtn{icard.x + icard.w - 172, icard.y + 12, 154, 34};
        fb.fill_rounded_rect(kbtn.x, kbtn.y, kbtn.w, kbtn.h, 17, pal.accent);
        fb.draw_text_centered(kbtn.x + kbtn.w / 2, kbtn.y + 9, "+ Nota Tactil", rgb(255, 255, 255), 2);
        add_hit(kbtn, "kb:open");

        if (notes.empty()) {
            fb.draw_text(icard.x + 18, icard.y + 68,
                         "Sin avisos en cola. Toca '+ Nota Tactil' o envia\ndesde CSMS / UI SmartView App.",
                         pal.text_secondary, 2, icard.w - 36);
        } else {
            int ny = icard.y + 58;
            for (size_t i = 0; i < notes.size() && ny + 28 < icard.y + icard.h - 6; ++i) {
                fb.fill_rounded_rect(icard.x + 14, ny, icard.w - 28, 28, 10, pal.surface_alt);
                fb.draw_text(icard.x + 22, ny + 6, notes[i], pal.text_primary, 2, icard.w - 44);
                ny += 33;
            }
        }

        int by = icard.y + icard.h + 10;
        Rect ccard{a.x, by, a.w, a.y + a.h - by};
        fb.draw_smartview_card(ccard, vstyle, pal, false);
        fb.draw_text(ccard.x + 18, ccard.y + 14, "Widgets Looping (.loop) & Pulso CS", pal.text_primary, 2);
        fb.draw_text(ccard.x + 18, ccard.y + 36, cstatus, pal.eco_green, 1, ccard.w - 150);

        Rect rbtn{ccard.x + ccard.w - 128, ccard.y + 12, 110, 32};
        fb.fill_rounded_rect(rbtn.x, rbtn.y, rbtn.w, rbtn.h, 16, pal.surface_alt);
        fb.draw_text_centered(rbtn.x + rbtn.w / 2, rbtn.y + 8, "Sincronizar", pal.cs_cyan, 1);
        add_hit(rbtn, "cloud:refresh");

        int fy = ccard.y + 56;
        for (size_t i = 0; i < feed.size() && fy + 40 < ccard.y + ccard.h - 6; ++i) {
            fb.fill_rounded_rect(ccard.x + 14, fy, ccard.w - 28, 38, 10, pal.surface_alt);
            fb.draw_text(ccard.x + 22, fy + 5, feed[i].title, pal.cs_cyan, 2, ccard.w - 44);
            fb.draw_text(ccard.x + 22, fy + 23, feed[i].subtitle, pal.text_secondary, 1, ccard.w - 44);
            fy += 44;
        }
    }

    // Page 3: Monitor Eco (Forkar Eco Hub + Hardware Telemetry)
    void render_page_eco_telemetry(const Palette& pal, VisualStyle vstyle, const Rect& a) {
        SystemTelemetry t;
        int active_nodes = 0;
        bool eco_win = true;
        {
            std::lock_guard<std::mutex> lk(backend.mtx);
            t = backend.telemetry;
            eco_win = backend.eco_night_window;
            for (const auto& n : backend.nodes) if (n.active) active_nodes++;
        }

        Rect card{a.x, a.y, a.w, a.h};
        fb.draw_smartview_card(card, vstyle, pal, false);

        fb.draw_text(card.x + 20, card.y + 16, "Telemetria Sostenible • Forkar Eco Hub", pal.eco_green, 2);
        fb.draw_text(card.x + 20, card.y + 40,
                     render_backend_label + "  •  Lienzo " + std::to_string(fb.w) + "x" + std::to_string(fb.h),
                     pal.text_secondary, 1);

        int gy = card.y + 128;
        int gr = std::max(42, std::min(a.w / 5, a.h / 6));
        float eco_eff = 1.0f - (active_nodes * 0.15f);
        float ram_norm = (t.ram_total_mb > 0)
            ? static_cast<float>(t.ram_used_mb) / static_cast<float>(t.ram_total_mb) : 0.24f;

        int c1 = card.x + card.w / 4 + 12;
        int c2 = card.x + (card.w * 3) / 4 - 12;
        fb.draw_arc_gauge(c1, gy, gr, 9, eco_eff, pal.surface_alt, pal.eco_green);
        fb.draw_text_centered(c1, gy - 8, std::to_string(static_cast<int>(eco_eff * 100)) + "%", pal.text_primary, 2);
        fb.draw_text_centered(c1, gy + 14, "Eficiencia", pal.text_secondary, 1);

        fb.draw_arc_gauge(c2, gy, gr, 9, ram_norm, pal.surface_alt, pal.cs_cyan);
        fb.draw_text_centered(c2, gy - 8, std::to_string(static_cast<int>(ram_norm * 100)) + "%", pal.text_primary, 2);
        fb.draw_text_centered(c2, gy + 14, "RAM Hub", pal.text_secondary, 1);

        Rect ebtn{card.x + 20, gy + gr + 22, card.w - 40, 40};
        fb.fill_rounded_rect(ebtn.x, ebtn.y, ebtn.w, ebtn.h, 14, eco_win ? pal.surface_active : pal.surface_alt);
        fb.stroke_rounded_rect(ebtn.x, ebtn.y, ebtn.w, ebtn.h, 14, eco_win ? pal.eco_green : pal.border, 1);
        fb.draw_text_centered(ebtn.x + ebtn.w / 2, ebtn.y + 12,
                              eco_win ? "Ventana Nocturna Sostenible: ACTIVA" : "Ventana Nocturna Sostenible: PAUSA",
                              eco_win ? pal.eco_green : pal.text_secondary, 2);
        add_hit(ebtn, "eco:window");

        int ry = ebtn.y + 52;
        auto row = [&](const std::string& k, const std::string& v) {
            if (ry + 30 > card.y + card.h - 10) return;
            fb.fill_rounded_rect(card.x + 20, ry, card.w - 40, 28, 8, pal.surface_alt);
            fb.draw_text(card.x + 28, ry + 6, k, pal.text_secondary, 2);
            int vw = fb.measure_text(v, 2);
            fb.draw_text(card.x + card.w - 28 - vw, ry + 6, v, pal.text_primary, 2);
            ry += 34;
        };
        row("Host", t.hostname);
        row("Arquitectura", t.arch + " (" + std::to_string(t.cpu_cores) + " cores)");
        row("Kernel", t.kernel.substr(0, 24));
        row("IP Bonjour", t.lan_ip);
    }

    // Page 4: UI SmartOS Channels (BirdSide / BrightSmile / HorizonHill) & Bonjour Link
    void render_page_smartos_link(const Palette& pal, VisualStyle vstyle, const Rect& a) {
        SmartOSBuildInfo os_info;
        int ch_idx = 0, port = 8765, paired = 0, rot = 0;
        std::string ip, pin, last_ev;
        {
            std::lock_guard<std::mutex> lk(backend.mtx);
            os_info = backend.current_os_build();
            ch_idx = backend.release_channel;
            ip = backend.telemetry.lan_ip;
            pin = backend.pair_code;
            port = backend.companion_port;
            paired = backend.paired_clients;
            last_ev = backend.last_companion_event;
            rot = backend.rotation_deg;
        }

        int top_h = (a.h * 52) / 100;
        Rect ocard{a.x, a.y, a.w, top_h};
        fb.draw_smartview_card(ocard, vstyle, pal, true);

        fb.draw_text(ocard.x + 18, ocard.y + 14,
                     "UI SmartOS " + os_info.version + " «" + os_info.codename + "»",
                     pal.text_primary, 2);
        fb.draw_text(ocard.x + 18, ocard.y + 38,
                     "Compilacion " + os_info.build_number + " • Particion A/B + Firma TSS/SEP",
                     pal.eco_green, 1);

        // 3 Channel Selector Buttons (BirdSide 01S011226 / BrightSmile 01E011226 / HorizonHill 01A011226)
        static const char* kChNames[3] = {"BirdSide (S)", "BrightSmile (E)", "HorizonHill (A)"};
        int cw = (ocard.w - 36 - 16) / 3;
        for (int i = 0; i < 3; ++i) {
            Rect cr{ocard.x + 18 + i * (cw + 8), ocard.y + 62, cw, 38};
            bool on = (i == ch_idx);
            fb.fill_rounded_rect(cr.x, cr.y, cr.w, cr.h, 12, on ? pal.accent : pal.surface_alt);
            fb.draw_text_centered(cr.x + cr.w / 2, cr.y + 13, kChNames[i],
                                  on ? rgb(255, 255, 255) : pal.text_primary, 1);
            add_hit(cr, "chan:" + std::to_string(i));
        }

        fb.draw_text(ocard.x + 18, ocard.y + 114,
                     "Compositor: " + std::string(vstyle == VisualStyle::LiquidGlass ? "Liquid Glass + Xtraps" : "Shine UI Alto Contraste"),
                     pal.cs_cyan, 1);
        Rect st_btn{ocard.x + 18, ocard.y + 134, 210, 34};
        fb.fill_rounded_rect(st_btn.x, st_btn.y, st_btn.w, st_btn.h, 12, pal.surface_alt);
        fb.draw_text_centered(st_btn.x + st_btn.w / 2, st_btn.y + 9, "Cambiar Estilo UI", pal.text_primary, 2);
        add_hit(st_btn, "style:toggle");

        Rect th_btn{st_btn.x + 220, ocard.y + 134, 180, 34};
        fb.fill_rounded_rect(th_btn.x, th_btn.y, th_btn.w, th_btn.h, 12, pal.surface_alt);
        fb.draw_text_centered(th_btn.x + th_btn.w / 2, th_btn.y + 9, pal.dark ? "Modo Claro" : "Modo Oscuro", pal.cs_cyan, 2);
        add_hit(th_btn, "theme:toggle");

        // Bottom Card: Bonjour _smartview._tcp + PIN + Touch Rotation
        int by = ocard.y + ocard.h + 10;
        Rect lcard{a.x, by, a.w, a.y + a.h - by};
        fb.draw_smartview_card(lcard, vstyle, pal, false);

        fb.draw_text(lcard.x + 18, lcard.y + 14, "Enlace Local Bonjour (_smartview._tcp)", pal.text_primary, 2);
        fb.draw_text(lcard.x + 18, lcard.y + 38,
                     "http://" + ip + ":" + std::to_string(port) + "  •  " + last_ev,
                     pal.text_secondary, 1, lcard.w - 36);

        fb.draw_text(lcard.x + 18, lcard.y + 62, "PIN Companion:", pal.text_secondary, 2);
        fb.draw_text(lcard.x + 18, lcard.y + 84, pin, pal.accent_warm, 3);

        Rect rpin{lcard.x + 190, lcard.y + 78, 128, 34};
        fb.fill_rounded_rect(rpin.x, rpin.y, rpin.w, rpin.h, 12, pal.surface_alt);
        fb.draw_text_centered(rpin.x + rpin.w / 2, rpin.y + 9, "Nuevo PIN", pal.text_primary, 2);
        add_hit(rpin, "pin:regen");

        static const int kRots[4] = {0, 90, 180, 270};
        int rw = (lcard.w - 36 - 24) / 4;
        int ry = lcard.y + lcard.h - 46;
        for (int i = 0; i < 4; ++i) {
            Rect rr{lcard.x + 18 + i * (rw + 8), ry, rw, 32};
            bool on = (rot == kRots[i]);
            fb.fill_rounded_rect(rr.x, rr.y, rr.w, rr.h, 10, on ? pal.cs_cyan : pal.surface_alt);
            fb.draw_text_centered(rr.x + rr.w / 2, rr.y + 8, std::to_string(kRots[i]) + "°",
                                  on ? rgb(6, 9, 15) : pal.text_primary, 2);
            add_hit(rr, "rot:" + std::to_string(kRots[i]));
        }
        (void)paired;
    }

    void render_control_shade(const Palette& pal, VisualStyle vstyle, int pad) {
        fb.fill_rect(0, 0, fb.w, fb.h, rgb(0, 0, 0, 155));
        add_hit({0, 0, fb.w, fb.h}, "shade:close");

        int sh = std::min(fb.h - pad * 2, 340);
        Rect card{pad, pad, fb.w - pad * 2, sh};
        fb.draw_smartview_card(card, vstyle, pal, true);
        add_hit(card, "noop");

        fb.draw_text(card.x + 20, card.y + 18, "Centro Rapido • UI SmartOS", pal.text_primary, 2);

        Rect cbtn{card.x + card.w - 110, card.y + 12, 92, 34};
        fb.fill_rounded_rect(cbtn.x, cbtn.y, cbtn.w, cbtn.h, 17, pal.surface_alt);
        fb.draw_text_centered(cbtn.x + cbtn.w / 2, cbtn.y + 9, "Cerrar", pal.cs_cyan, 2);
        add_hit(cbtn, "shade:close");

        int br = 82, vol = 68;
        {
            std::lock_guard<std::mutex> lk(backend.mtx);
            br = backend.brightness;
            vol = backend.volume;
        }

        fb.draw_text(card.x + 20, card.y + 62, "Brillo del Panel (" + std::to_string(br) + "%)", pal.text_secondary, 2);
        Rect bsl{card.x + 20, card.y + 88, card.w - 40, 36};
        fb.draw_touch_slider(bsl, br / 100.0f, pal.surface_alt, pal.accent_warm);
        add_hit(bsl, "slider:brightness");

        fb.draw_text(card.x + 20, card.y + 142, "Volumen del Altavoz Hub (" + std::to_string(vol) + "%)", pal.text_secondary, 2);
        Rect vsl{card.x + 20, card.y + 168, card.w - 40, 36};
        fb.draw_touch_slider(vsl, vol / 100.0f, pal.surface_alt, pal.accent);
        add_hit(vsl, "slider:volume");

        int bw = (card.w - 50) / 2;
        Rect b1{card.x + 20, card.y + 228, bw, 44};
        Rect b2{card.x + 30 + bw, card.y + 228, bw, 44};
        fb.fill_rounded_rect(b1.x, b1.y, b1.w, b1.h, 14, pal.surface_alt);
        fb.fill_rounded_rect(b2.x, b2.y, b2.w, b2.h, 14, pal.surface_alt);
        fb.draw_text_centered(b1.x + b1.w / 2, b1.y + 14,
                              vstyle == VisualStyle::LiquidGlass ? "Pasar a Shine UI" : "Pasar a Liquid Glass",
                              pal.text_primary, 2);
        fb.draw_text_centered(b2.x + b2.w / 2, b2.y + 14, "Modo Ambiental", pal.cs_cyan, 2);
        add_hit(b1, "style:toggle");
        add_hit(b2, "standby:enter");
    }

    void render_touch_keyboard(const Palette& pal, VisualStyle vstyle, int pad) {
        fb.fill_rect(0, 0, fb.w, fb.h, rgb(0, 0, 0, 165));
        add_hit({0, 0, fb.w, fb.h}, "kb:close");

        int kh = std::min(fb.h - pad * 2, std::max(300, (fb.h * 58) / 100));
        Rect card{pad, fb.h - kh - pad, fb.w - pad * 2, kh};
        fb.draw_smartview_card(card, vstyle, pal, true);
        add_hit(card, "noop");

        Rect field{card.x + 14, card.y + 14, card.w - 28, 44};
        fb.fill_rounded_rect(field.x, field.y, field.w, field.h, 12, pal.surface_alt);
        std::string shown = kb_buffer.empty() ? "Mensaje Intercom CSMS E2EE..." : (kb_buffer + "|");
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
        fb.fill_rounded_rect(send_r.x, send_r.y, send_r.w, send_r.h, 12, pal.eco_green);

        fb.draw_text_centered(cancel_r.x + cancel_r.w / 2, cancel_r.y + (row_h - 16) / 2, "Cerrar", pal.text_secondary, 2);
        fb.draw_text_centered(space_r.x + space_r.w / 2, space_r.y + (row_h - 16) / 2, "Espacio", pal.text_primary, 2);
        fb.draw_text_centered(back_r.x + back_r.w / 2, back_r.y + (row_h - 16) / 2, "Borrar", pal.danger, 2);
        fb.draw_text_centered(send_r.x + send_r.w / 2, send_r.y + (row_h - 16) / 2, "Enviar", rgb(6, 9, 15), 2);

        add_hit(cancel_r, "kb:close");
        add_hit(space_r, "kb:space");
        add_hit(back_r, "kb:back");
        add_hit(send_r, "kb:send");
    }
};

} // namespace smartview
