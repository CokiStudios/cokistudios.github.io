#pragma once
// =============================================================================
// SmartView OS — Multi-Touch Gesture, Rotation & Ripple Physics Engine (ES/EN)
// ES: Gestos capacitivos (tap, drag, swipe horizontal/vertical, pull-down,
//     inercia, rotación 0/90/180/270 y ondas táctiles)
// EN: Capacitive gesture physics (tap, drag, horizontal/vertical swipe, top
//     shade pull-down, inertia, 0/90/180/270 rotation & touch ripples)
// =============================================================================

#include "smartview_gfx.hpp"

#include <algorithm>
#include <cmath>
#include <vector>

namespace smartview {

enum class GestureEvent {
    None = 0,
    Tap,
    SwipeLeft,
    SwipeRight,
    SwipeDownTop,
    SwipeUpBottom,
    LongPress
};

struct TouchRipple {
    int x = 0;
    int y = 0;
    float progress = 0.0f; // 0..1
};

struct TouchEngine {
    bool finger_down = false;
    int start_x = 0, start_y = 0;
    int cur_x = 0, cur_y = 0;
    int last_x = 0, last_y = 0;
    double hold_sec = 0.0;
    bool long_press_fired = false;
    bool dragging_control = false;

    // Rotation in degrees: 0, 90, 180, 270
    int rotation_deg = 0;

    // Smooth page transition offset (-1..+1 relative to width)
    float drag_offset_px = 0.0f;
    std::vector<TouchRipple> ripples;

    void map_rotated(int raw_x, int raw_y, int w, int h, int& out_x, int& out_y) const {
        switch (rotation_deg % 360) {
            case 90:
                out_x = w - 1 - raw_y;
                out_y = raw_x;
                break;
            case 180:
                out_x = w - 1 - raw_x;
                out_y = h - 1 - raw_y;
                break;
            case 270:
                out_x = raw_y;
                out_y = h - 1 - raw_x;
                break;
            default:
                out_x = raw_x;
                out_y = raw_y;
                break;
        }
        out_x = std::max(0, std::min(w - 1, out_x));
        out_y = std::max(0, std::min(h - 1, out_y));
    }

    void spawn_ripple(int x, int y) {
        if (ripples.size() >= 8) ripples.erase(ripples.begin());
        ripples.push_back({x, y, 0.0f});
    }

    void pointer_down(int raw_x, int raw_y, int w, int h) {
        map_rotated(raw_x, raw_y, w, h, cur_x, cur_y);
        start_x = last_x = cur_x;
        start_y = last_y = cur_y;
        finger_down = true;
        hold_sec = 0.0;
        long_press_fired = false;
        dragging_control = false;
        spawn_ripple(cur_x, cur_y);
    }

    void pointer_move(int raw_x, int raw_y, int w, int h) {
        last_x = cur_x;
        last_y = cur_y;
        map_rotated(raw_x, raw_y, w, h, cur_x, cur_y);
        if (finger_down && !dragging_control) {
            int dx = cur_x - start_x;
            int dy = cur_y - start_y;
            if (std::abs(dx) > std::abs(dy) && std::abs(dx) > 12) {
                drag_offset_px = static_cast<float>(dx) * 0.35f;
            }
        }
    }

    GestureEvent pointer_up(int raw_x, int raw_y, int w, int h) {
        map_rotated(raw_x, raw_y, w, h, cur_x, cur_y);
        if (!finger_down) return GestureEvent::None;
        finger_down = false;

        int dx = cur_x - start_x;
        int dy = cur_y - start_y;
        int swipe_thresh = std::max(44, w / 9);

        if (dragging_control) {
            dragging_control = false;
            return GestureEvent::None;
        }
        if (long_press_fired) {
            return GestureEvent::None;
        }
        // Top-edge pull-down for Control Center Shade
        if (start_y < std::max(44, h / 12) && dy > swipe_thresh && std::abs(dy) > std::abs(dx)) {
            return GestureEvent::SwipeDownTop;
        }
        // Bottom-edge swipe up (Home / close overlay)
        if (start_y > h - std::max(54, h / 10) && -dy > swipe_thresh && std::abs(dy) > std::abs(dx)) {
            return GestureEvent::SwipeUpBottom;
        }
        // Horizontal page swipes
        if (std::abs(dx) > swipe_thresh && std::abs(dx) > std::abs(dy) * 1.2) {
            return (dx < 0) ? GestureEvent::SwipeLeft : GestureEvent::SwipeRight;
        }
        // Clean tap
        if (std::abs(dx) < 22 && std::abs(dy) < 22) {
            return GestureEvent::Tap;
        }
        return GestureEvent::None;
    }

    GestureEvent tick(double dt) {
        // Decay spring drag offset smoothly
        if (!finger_down) {
            drag_offset_px *= static_cast<float>(std::max(0.0, 1.0 - dt * 14.0));
            if (std::fabs(drag_offset_px) < 0.5f) drag_offset_px = 0.0f;
        }
        // Advance ripples
        for (auto& r : ripples) {
            r.progress += static_cast<float>(dt * 2.6);
        }
        ripples.erase(
            std::remove_if(ripples.begin(), ripples.end(),
                           [](const TouchRipple& r) { return r.progress >= 1.0f; }),
            ripples.end()
        );
        // Long press detection (0.65s steady finger hold)
        if (finger_down && !dragging_control && !long_press_fired) {
            int dx = cur_x - start_x;
            int dy = cur_y - start_y;
            if (std::abs(dx) < 16 && std::abs(dy) < 16) {
                hold_sec += dt;
                if (hold_sec >= 0.65) {
                    long_press_fired = true;
                    spawn_ripple(cur_x, cur_y);
                    return GestureEvent::LongPress;
                }
            }
        }
        return GestureEvent::None;
    }

    void draw_ripples(Framebuffer& fb, uint32_t accent) const {
        for (const auto& r : ripples) {
            int rad = 10 + static_cast<int>(r.progress * 34.0f);
            uint8_t alpha = static_cast<uint8_t>((1.0f - r.progress) * 145.0f);
            fb.stroke_circle(r.x, r.y, rad, 2, (accent & 0x00FFFFFFu) | (static_cast<uint32_t>(alpha) << 24));
        }
    }
};

} // namespace smartview
