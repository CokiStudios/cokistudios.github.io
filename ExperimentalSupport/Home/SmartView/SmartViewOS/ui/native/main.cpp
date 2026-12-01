// =============================================================================
// SmartView OS 1.0 — Entry Point & Self-Verification Suite (ES/EN)
// ES: Punto de entrada y pruebas unitarias nativas (Assembly, Gestos, API Hub)
// EN: Main entry point & native self-test suite (Assembly, Touch, Hub API)
// =============================================================================

#include "smartview_ui.hpp"

#include <cstdio>
#include <cstring>
#include <string>

namespace smartview {
int run_platform_ui(int smoke_frames, bool force_fb);
}

namespace {

int run_self_tests() {
    using namespace smartview;
    int passed = 0, total = 0;

    auto check = [&](bool cond, const char* name) {
        total++;
        if (cond) {
            passed++;
            std::printf("  [PASS] %s\n", name);
        } else {
            std::printf("  [FAIL] %s\n", name);
        }
    };

    std::printf("=== SmartView OS 1.0 Native Self-Tests (ES/EN) ===\n");

    // 1. Square Assembly BGRA32 & FNV-1a64
    {
        Framebuffer fb;
        fb.resize(720, 720);
        fb.clear(rgb(8, 11, 18));
        uint64_t h1 = fb.digest();
        fb.fill_rounded_rect(40, 40, 200, 200, 24, rgb(0, 212, 255));
        uint64_t h2 = fb.digest();
        float mid = sv_asm_lerp_f32(10.0f, 30.0f, 0.5f);
        check(h1 != 0 && h1 != h2 && std::fabs(mid - 20.0f) < 0.001f,
              "Universal Assembly BGRA32 square clear/rect + FNV-1a64 + lerp");
    }

    // 2. Capacitive Touch Gesture Engine (Tap, SwipeLeft, Top Pull-Down, Rotation)
    {
        TouchEngine te;
        te.pointer_down(600, 360, 720, 720);
        te.pointer_move(250, 362, 720, 720);
        GestureEvent sw = te.pointer_up(240, 362, 720, 720);

        te.pointer_down(360, 12, 720, 720);
        te.pointer_move(360, 180, 720, 720);
        GestureEvent pd = te.pointer_up(360, 190, 720, 720);

        te.rotation_deg = 90;
        int rx = 0, ry = 0;
        te.map_rotated(100, 200, 720, 720, rx, ry);
        check(sw == GestureEvent::SwipeLeft && pd == GestureEvent::SwipeDownTop && rx == 519 && ry == 100,
              "Multi-touch swipe, top shade pull-down & 90-deg square rotation");
    }

    // 3. Dual Visual Engine (Liquid Glass vs Shine UI + Xtraps Bezier + Channels)
    {
        SmartViewUI ui;
        ui.render(480, 480);
        uint64_t lg = ui.fb.digest();
        ui.backend.visual_style = 1; // Shine UI
        ui.render(480, 480);
        uint64_t sh = ui.fb.digest();
        ui.backend.dark_mode = false;
        ui.render(720, 720);
        uint64_t l720 = ui.fb.digest();
        auto b0 = get_channel_spec(0);
        auto b1 = get_channel_spec(1);
        auto b2 = get_channel_spec(2);
        check(lg != 0 && sh != 0 && lg != sh && l720 != sh &&
              b0.build_number == "01S011226" && b0.codename == "BirdSide" &&
              b1.build_number == "01E011226" && b1.codename == "BrightSmile" &&
              b2.build_number == "01A011226" && b2.codename == "HorizonHill",
              "Liquid Glass vs Shine UI + Xtraps + BirdSide/BrightSmile/HorizonHill builds");
    }

    // 4. Built-in Virtual Touch Keyboard Note Flow
    {
        SmartViewUI ui;
        ui.render(720, 720);
        ui.keyboard_open = true;
        ui.on_key_char('H');
        ui.on_key_char('O');
        ui.on_key_char('L');
        ui.on_key_char('A');
        ui.on_key_char('\n');
        check(!ui.keyboard_open && !ui.backend.hub_notes.empty() &&
              ui.backend.hub_notes[0].find("HOLA") != std::string::npos,
              "On-screen touch keyboard note composition & persistence");
    }

    // 5. Companion App Local HTTP/JSON Bridge (/api/v1/status & /api/v1/pair)
    {
        SmartViewBackend b;
        bool up = b.start_companion_server(18765);
        std::string cmd = "curl -fsSL http://127.0.0.1:" + std::to_string(b.companion_port) + "/api/v1/status 2>/dev/null";
        FILE* p = popen(cmd.c_str(), "r");
        std::string out;
        if (p) {
            char buf[512];
            while (std::fgets(buf, sizeof(buf), p)) out += buf;
            pclose(p);
        }
        std::string pair_cmd = "curl -fsSL -X POST -H 'Content-Type: application/json' -d '{\"pin\":\"" +
            b.pair_code + "\"}' http://127.0.0.1:" + std::to_string(b.companion_port) + "/api/v1/pair 2>/dev/null";
        FILE* p2 = popen(pair_cmd.c_str(), "r");
        std::string out2;
        if (p2) {
            char buf[256];
            while (std::fgets(buf, sizeof(buf), p2)) out2 += buf;
            pclose(p2);
        }
        b.stop_companion_server();
        check(up && out.find("\"square_1x1\"") != std::string::npos &&
              out2.find("\"paired\":true") != std::string::npos,
              "Companion App HTTP/JSON local bridge (/api/v1/status + PIN pairing)");
    }

    std::printf("=== Result: %d/%d tests passed ===\n", passed, total);
    return (passed == total) ? 0 : 1;
}

} // namespace

int main(int argc, char** argv) {
    int smoke_frames = 0;
    bool force_fb = false;

    for (int i = 1; i < argc; ++i) {
        if (std::strcmp(argv[i], "--test") == 0) {
            return run_self_tests();
        } else if (std::strcmp(argv[i], "--smoke") == 0) {
            smoke_frames = 5;
            if (i + 2 < argc && std::strcmp(argv[i + 1], "--frames") == 0) {
                smoke_frames = std::max(1, std::atoi(argv[i + 2]));
                i += 2;
            }
        } else if (std::strcmp(argv[i], "--fb") == 0) {
            force_fb = true;
        } else if (std::strcmp(argv[i], "--help") == 0 || std::strcmp(argv[i], "-h") == 0) {
            std::printf("SmartView OS 1.0 — Coki Studios Square Touchscreen Home Hub\n"
                        "Usage: smartview-os [--fb] [--test] [--smoke [--frames N]]\n");
            return 0;
        }
    }

    return smartview::run_platform_ui(smoke_frames, force_fb);
}
