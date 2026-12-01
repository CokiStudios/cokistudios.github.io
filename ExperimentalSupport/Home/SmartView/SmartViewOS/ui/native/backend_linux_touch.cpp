// =============================================================================
// SmartView OS — Native Linux Multi-Touch Backend (ARM64 & x86_64) (ES/EN)
// ES: Renderizado directo a /dev/fb0 + protocolo Linux Multi-Touch evdev
//     (ABS_MT_TRACKING_ID, ABS_MT_POSITION_X/Y, BTN_TOUCH) y Wayland/SDL2 Touch
// EN: Direct Linux /dev/fb0 + raw Linux evdev Multi-Touch & Wayland/SDL2 Touch
// =============================================================================

#if defined(__linux__)

#include "smartview_ui.hpp"

#include <algorithm>
#include <atomic>
#include <chrono>
#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <dirent.h>
#include <fcntl.h>
#include <linux/fb.h>
#include <linux/input.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>
#include <vector>

#if defined(SMARTVIEW_HAS_SDL2)
#include <SDL2/SDL.h>
#endif

namespace smartview {
namespace {

std::atomic<bool> g_stop{false};
void on_signal(int) { g_stop.store(true); }

struct TouchEvNode {
    int fd = -1;
    int min_x = 0, max_x = 0;
    int min_y = 0, max_y = 0;
    bool has_abs = false;
    bool is_mt = false;
    int cur_x = 0, cur_y = 0;
    bool touching = false;
    bool pending_down = false;
    bool pending_up = false;
    bool pending_move = false;
};

int run_linux_fb_touch(SmartViewUI& ui) {
    int fb_fd = open("/dev/fb0", O_RDWR);
    if (fb_fd < 0) {
        std::perror("[SmartView FB] Cannot open /dev/fb0");
        return 1;
    }

    struct fb_fix_screeninfo finfo{};
    struct fb_var_screeninfo vinfo{};
    if (ioctl(fb_fd, FBIOGET_FSCREENINFO, &finfo) < 0 ||
        ioctl(fb_fd, FBIOGET_VSCREENINFO, &vinfo) < 0) {
        std::perror("[SmartView FB] ioctl failed on /dev/fb0");
        close(fb_fd);
        return 1;
    }

    const int phys_w = static_cast<int>(vinfo.xres);
    const int phys_h = static_cast<int>(vinfo.yres);
    // Square 1:1 viewport centered on physical panel (edge-to-edge on native 1:1 panels!)
    const int sq = std::min(phys_w, phys_h);
    const int off_x = (phys_w - sq) / 2;
    const int off_y = (phys_h - sq) / 2;

    const size_t map_sz = static_cast<size_t>(finfo.smem_len);
    uint8_t* fb_mem = static_cast<uint8_t*>(
        mmap(nullptr, map_sz, PROT_READ | PROT_WRITE, MAP_SHARED, fb_fd, 0)
    );
    if (fb_mem == MAP_FAILED) {
        std::perror("[SmartView FB] mmap failed");
        close(fb_fd);
        return 1;
    }
    std::memset(fb_mem, 0, map_sz);

    std::printf("\033[?25l");
    std::fflush(stdout);

    std::vector<TouchEvNode> nodes;
    if (DIR* dir = opendir("/dev/input")) {
        while (struct dirent* ent = readdir(dir)) {
            if (std::strncmp(ent->d_name, "event", 5) != 0) continue;
            std::string p = std::string("/dev/input/") + ent->d_name;
            int fd = open(p.c_str(), O_RDONLY | O_NONBLOCK);
            if (fd < 0) continue;

            TouchEvNode n;
            n.fd = fd;
            struct input_absinfo ax{}, ay{};
            if (ioctl(fd, EVIOCGABS(ABS_MT_POSITION_X), &ax) == 0 &&
                ioctl(fd, EVIOCGABS(ABS_MT_POSITION_Y), &ay) == 0 &&
                ax.maximum > ax.minimum && ay.maximum > ay.minimum) {
                n.min_x = ax.minimum; n.max_x = ax.maximum;
                n.min_y = ay.minimum; n.max_y = ay.maximum;
                n.has_abs = true;
                n.is_mt = true;
            } else if (ioctl(fd, EVIOCGABS(ABS_X), &ax) == 0 &&
                       ioctl(fd, EVIOCGABS(ABS_Y), &ay) == 0 &&
                       ax.maximum > ax.minimum && ay.maximum > ay.minimum) {
                n.min_x = ax.minimum; n.max_x = ax.maximum;
                n.min_y = ay.minimum; n.max_y = ay.maximum;
                n.has_abs = true;
            }
            nodes.push_back(n);
        }
        closedir(dir);
    }

    ui.render_backend_label = "Linux /dev/fb0 MultiTouch";
    ui.backend.start_companion_server(8765);
    ui.backend.fetch_cloud_ecosystem_async();

    std::signal(SIGINT, on_signal);
    std::signal(SIGTERM, on_signal);

    int mouse_x = sq / 2, mouse_y = sq / 2;
    auto last = std::chrono::steady_clock::now();

    while (!ui.should_quit && !g_stop.load()) {
        for (auto& n : nodes) {
            struct input_event ev{};
            while (read(n.fd, &ev, sizeof(ev)) == sizeof(ev)) {
                if (ev.type == EV_ABS && n.has_abs) {
                    if (ev.code == ABS_MT_TRACKING_ID) {
                        if (ev.value >= 0 && !n.touching) {
                            n.touching = true;
                            n.pending_down = true;
                        } else if (ev.value < 0 && n.touching) {
                            n.touching = false;
                            n.pending_up = true;
                        }
                    } else if (ev.code == ABS_MT_POSITION_X || (!n.is_mt && ev.code == ABS_X)) {
                        double norm = static_cast<double>(ev.value - n.min_x) /
                                      static_cast<double>(std::max(1, n.max_x - n.min_x));
                        int px = static_cast<int>(norm * phys_w) - off_x;
                        n.cur_x = std::max(0, std::min(sq - 1, px));
                        n.pending_move = true;
                    } else if (ev.code == ABS_MT_POSITION_Y || (!n.is_mt && ev.code == ABS_Y)) {
                        double norm = static_cast<double>(ev.value - n.min_y) /
                                      static_cast<double>(std::max(1, n.max_y - n.min_y));
                        int py = static_cast<int>(norm * phys_h) - off_y;
                        n.cur_y = std::max(0, std::min(sq - 1, py));
                        n.pending_move = true;
                    }
                } else if (ev.type == EV_REL) {
                    if (ev.code == REL_X) mouse_x = std::max(0, std::min(sq - 1, mouse_x + ev.value));
                    else if (ev.code == REL_Y) mouse_y = std::max(0, std::min(sq - 1, mouse_y + ev.value));
                    ui.on_pointer_move(mouse_x, mouse_y);
                } else if (ev.type == EV_KEY) {
                    if (ev.code == BTN_TOUCH && !n.is_mt) {
                        if (ev.value == 1) n.pending_down = true;
                        else if (ev.value == 0) n.pending_up = true;
                    } else if (ev.code == BTN_LEFT) {
                        if (ev.value == 1) ui.on_pointer_down(mouse_x, mouse_y);
                        else if (ev.value == 0) ui.on_pointer_up(mouse_x, mouse_y);
                    } else if (ev.value == 1) {
                        if (ev.code == KEY_ESC) ui.on_key_char(27);
                        else if (ev.code == KEY_1) ui.on_key_char('1');
                        else if (ev.code == KEY_2) ui.on_key_char('2');
                        else if (ev.code == KEY_3) ui.on_key_char('3');
                        else if (ev.code == KEY_4) ui.on_key_char('4');
                        else if (ev.code == KEY_5) ui.on_key_char('5');
                        else if (ev.code == KEY_T) ui.on_key_char('t');
                        else if (ev.code == KEY_S) ui.on_key_char('s');
                    }
                } else if (ev.type == EV_SYN && ev.code == SYN_REPORT) {
                    if (n.pending_down) {
                        ui.on_pointer_down(n.cur_x, n.cur_y);
                        n.pending_down = false;
                        n.pending_move = false;
                    } else if (n.pending_move && n.touching) {
                        ui.on_pointer_move(n.cur_x, n.cur_y);
                        n.pending_move = false;
                    }
                    if (n.pending_up) {
                        ui.on_pointer_up(n.cur_x, n.cur_y);
                        n.pending_up = false;
                    }
                }
            }
        }

        auto now = std::chrono::steady_clock::now();
        double dt = std::chrono::duration<double>(now - last).count();
        last = now;

        ui.tick(dt);
        ui.render(sq, sq);

        if (vinfo.bits_per_pixel == 32) {
            const size_t row_bytes = static_cast<size_t>(sq) * 4;
            for (int y = 0; y < sq; ++y) {
                uint8_t* dst = fb_mem +
                    static_cast<size_t>(y + off_y + vinfo.yoffset) * finfo.line_length +
                    static_cast<size_t>(off_x + vinfo.xoffset) * 4;
                std::memcpy(dst, &ui.fb.pixels[static_cast<size_t>(y) * sq], row_bytes);
            }
        } else if (vinfo.bits_per_pixel == 16) {
            for (int y = 0; y < sq; ++y) {
                uint16_t* dst = reinterpret_cast<uint16_t*>(
                    fb_mem + static_cast<size_t>(y + off_y + vinfo.yoffset) * finfo.line_length
                ) + off_x;
                for (int x = 0; x < sq; ++x) {
                    uint32_t px = ui.fb.pixels[static_cast<size_t>(y) * sq + x];
                    uint16_t r5 = static_cast<uint16_t>(((px >> 16) & 0xFF) >> 3);
                    uint16_t g6 = static_cast<uint16_t>(((px >> 8) & 0xFF) >> 2);
                    uint16_t b5 = static_cast<uint16_t>((px & 0xFF) >> 3);
                    dst[x] = static_cast<uint16_t>((r5 << 11) | (g6 << 5) | b5);
                }
            }
        }
        usleep(16000);
    }

    ui.backend.stop_companion_server();
    for (const auto& n : nodes) close(n.fd);
    munmap(fb_mem, map_sz);
    close(fb_fd);
    std::printf("\033[?25h");
    std::fflush(stdout);
    return 0;
}

#if defined(SMARTVIEW_HAS_SDL2)
int run_wayland_sdl2_touch(SmartViewUI& ui) {
    if (SDL_Init(SDL_INIT_VIDEO) != 0) {
        return run_linux_fb_touch(ui);
    }
    SDL_Window* win = SDL_CreateWindow(
        "SmartView OS — Square Home Hub",
        SDL_WINDOWPOS_CENTERED, SDL_WINDOWPOS_CENTERED,
        720, 720,
        SDL_WINDOW_SHOWN | SDL_WINDOW_RESIZABLE
    );
    if (!win) {
        SDL_Quit();
        return run_linux_fb_touch(ui);
    }
    SDL_Renderer* ren = SDL_CreateRenderer(win, -1, SDL_RENDERER_ACCELERATED | SDL_RENDERER_PRESENTVSYNC);
    if (!ren) ren = SDL_CreateRenderer(win, -1, SDL_RENDERER_SOFTWARE);

    ui.render_backend_label = "Wayland/DRM MultiTouch";
    ui.backend.start_companion_server(8765);
    ui.backend.fetch_cloud_ecosystem_async();

    int cur_s = 0;
    SDL_Texture* tex = nullptr;
    bool mouse_down = false;
    auto last = std::chrono::steady_clock::now();

    while (!ui.should_quit) {
        int ww = 720, wh = 720;
        SDL_GetWindowSize(win, &ww, &wh);
        int sq = std::max(240, std::min(ww, wh));
        int ox = (ww - sq) / 2;
        int oy = (wh - sq) / 2;

        SDL_Event ev;
        while (SDL_PollEvent(&ev)) {
            if (ev.type == SDL_QUIT) {
                ui.should_quit = true;
            } else if (ev.type == SDL_FINGERDOWN) {
                int tx = static_cast<int>(ev.tfinger.x * ww) - ox;
                int ty = static_cast<int>(ev.tfinger.y * wh) - oy;
                ui.on_pointer_down(tx, ty);
            } else if (ev.type == SDL_FINGERMOTION) {
                int tx = static_cast<int>(ev.tfinger.x * ww) - ox;
                int ty = static_cast<int>(ev.tfinger.y * wh) - oy;
                ui.on_pointer_move(tx, ty);
            } else if (ev.type == SDL_FINGERUP) {
                int tx = static_cast<int>(ev.tfinger.x * ww) - ox;
                int ty = static_cast<int>(ev.tfinger.y * wh) - oy;
                ui.on_pointer_up(tx, ty);
            } else if (ev.type == SDL_MOUSEBUTTONDOWN && ev.button.button == SDL_BUTTON_LEFT) {
                mouse_down = true;
                ui.on_pointer_down(ev.button.x - ox, ev.button.y - oy);
            } else if (ev.type == SDL_MOUSEMOTION && mouse_down) {
                ui.on_pointer_move(ev.motion.x - ox, ev.motion.y - oy);
            } else if (ev.type == SDL_MOUSEBUTTONUP && ev.button.button == SDL_BUTTON_LEFT) {
                mouse_down = false;
                ui.on_pointer_up(ev.button.x - ox, ev.button.y - oy);
            } else if (ev.type == SDL_KEYDOWN) {
                SDL_Keycode sym = ev.key.keysym.sym;
                if (sym == SDLK_ESCAPE) ui.on_key_char(27);
                else if (sym == SDLK_RETURN) ui.on_key_char('\n');
                else if (sym == SDLK_BACKSPACE) ui.on_key_char(8);
                else if (sym >= 32 && sym <= 126) ui.on_key_char(static_cast<char>(sym));
            }
        }

        if (!tex || sq != cur_s) {
            if (tex) SDL_DestroyTexture(tex);
            cur_s = sq;
            tex = SDL_CreateTexture(ren, SDL_PIXELFORMAT_ARGB8888, SDL_TEXTUREACCESS_STREAMING, cur_s, cur_s);
        }

        auto now = std::chrono::steady_clock::now();
        double dt = std::chrono::duration<double>(now - last).count();
        last = now;

        ui.tick(dt);
        ui.render(cur_s, cur_s);

        SDL_UpdateTexture(tex, nullptr, ui.fb.pixels.data(), cur_s * 4);
        SDL_SetRenderDrawColor(ren, 0, 0, 0, 255);
        SDL_RenderClear(ren);
        SDL_Rect dst{ox, oy, cur_s, cur_s};
        SDL_RenderCopy(ren, tex, nullptr, &dst);
        SDL_RenderPresent(ren);
    }

    ui.backend.stop_companion_server();
    if (tex) SDL_DestroyTexture(tex);
    SDL_DestroyRenderer(ren);
    SDL_DestroyWindow(win);
    SDL_Quit();
    return 0;
}
#endif

} // namespace

int run_platform_ui(int smoke_frames, bool force_fb) {
    SmartViewUI ui;
    if (smoke_frames > 0) {
        ui.render_backend_label = "Linux Square FB Smoke";
        for (int i = 0; i < smoke_frames; ++i) {
            ui.tick(1.0 / 60.0);
            ui.render(720, 720);
        }
        uint64_t hash = ui.fb.digest();
        std::printf("[SmartView Linux Smoke] Rendered %d square frames (720x720), FNV-1a64=0x%016llx\n",
                    smoke_frames, static_cast<unsigned long long>(hash));
        return (hash != 0 && ui.frame_count == smoke_frames) ? 0 : 1;
    }

#if defined(SMARTVIEW_HAS_SDL2)
    if (!force_fb && (std::getenv("WAYLAND_DISPLAY") || std::getenv("DISPLAY"))) {
        return run_wayland_sdl2_touch(ui);
    }
#else
    (void)force_fb;
#endif
    return run_linux_fb_touch(ui);
}

} // namespace smartview

#endif // __linux__
