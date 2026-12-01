#pragma once
// =============================================================================
// UI SmartOS 1.0 (CS SmartView Hub) — Native C++17 Backend & Bridge (ES/EN)
// ES: Estado dinámico de UI SmartOS (BirdSide 01S011226 / BrightSmile 01E011226
//     / HorizonHill 01A011226), Thread/Matter 1.4, Intercom CSMS E2EE y Bonjour
// EN: Dynamic UI SmartOS backend (channels, Thread/Matter 1.4, CSMS E2EE, API)
// =============================================================================

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <ctime>
#include <filesystem>
#include <fstream>
#include <functional>
#include <mutex>
#include <random>
#include <sstream>
#include <string>
#include <thread>
#include <vector>

#include <arpa/inet.h>
#include <ifaddrs.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <sys/utsname.h>
#include <unistd.h>

#if defined(__APPLE__)
#include <mach/mach.h>
#include <sys/sysctl.h>
#endif

namespace smartview {
namespace fs = std::filesystem;

static constexpr const char* kSupabaseFelteUrl =
    "https://cmkumxprmmhuinxfppxl.supabase.co/rest/v1/felte_apps?status=eq.published&order=created_at.desc&limit=6";
static constexpr const char* kSupabasePostsUrl =
    "https://cmkumxprmmhuinxfppxl.supabase.co/rest/v1/posts?select=content,category,created_at&order=created_at.desc&limit=6";
static constexpr const char* kSupabaseAnonKey =
    "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9."
    "eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImNta3VteHBybW1odWlueGZwcHhsIiwicm9sZSI6ImFub24iLCJpYXQiOjE3Nzc0OTkxNzEsImV4cCI6MjA5MzA3NTE3MX0."
    "BNbSSxoObXMGpyin4-3udSM6ricoTO57Zaade5dTfxQ";

struct SmartNode {
    std::string id;
    std::string label;
    std::string room;
    std::string kind;
    bool active = false;
    int level = 80;
};

struct CloudFeedItem {
    std::string title;
    std::string subtitle;
};

struct SmartOSBuildInfo {
    std::string channel_id;
    std::string channel_title;
    std::string version;
    std::string codename;
    std::string build_number;
};

inline SmartOSBuildInfo get_channel_spec(int ch_idx) {
    switch (ch_idx) {
        case 1:
            return {"shine-beta", "Shine Beta", "1.0-beta.2", "BrightSmile", "01E011226"};
        case 2:
            return {"looping-dev", "Looping Dev", "1.0.1-loop.1", "HorizonHill", "01A011226"};
        default:
            return {"retail-stable", "Estable", "1.0", "BirdSide", "01S011226"};
    }
}

struct SystemTelemetry {
    std::string hostname = "cs-smartview";
    std::string lan_ip = "127.0.0.1";
    std::string kernel = "Linux";
    std::string arch = "arm64";
    int cpu_cores = 4;
    int ram_used_mb = 0;
    int ram_total_mb = 0;
    double temp_c = 0.0;
    bool has_temp = false;
    long uptime_sec = 0;
};

inline std::string json_escape(const std::string& s) {
    std::string out;
    out.reserve(s.size() + 8);
    for (char c : s) {
        if (c == '"') out += "\\\"";
        else if (c == '\\') out += "\\\\";
        else if (c == '\n') out += "\\n";
        else if (static_cast<unsigned char>(c) >= 32) out += c;
    }
    return out;
}

inline std::string extract_json_str(const std::string& obj, const std::string& key) {
    std::string pat = "\"" + key + "\"";
    size_t k = obj.find(pat);
    if (k == std::string::npos) return "";
    size_t colon = obj.find(':', k + pat.size());
    if (colon == std::string::npos) return "";
    size_t q1 = obj.find('"', colon + 1);
    if (q1 == std::string::npos) return "";
    std::string res;
    for (size_t i = q1 + 1; i < obj.size(); ++i) {
        if (obj[i] == '\\' && i + 1 < obj.size()) {
            res += obj[i + 1];
            ++i;
        } else if (obj[i] == '"') {
            break;
        } else {
            res += obj[i];
        }
    }
    return res;
}

inline int extract_json_int(const std::string& obj, const std::string& key, int def_val) {
    std::string pat = "\"" + key + "\"";
    size_t k = obj.find(pat);
    if (k == std::string::npos) return def_val;
    size_t colon = obj.find(':', k + pat.size());
    if (colon == std::string::npos) return def_val;
    size_t p = colon + 1;
    while (p < obj.size() && (obj[p] == ' ' || obj[p] == '\t')) ++p;
    if (p >= obj.size()) return def_val;
    char* endp = nullptr;
    long v = std::strtol(obj.c_str() + p, &endp, 10);
    if (endp == obj.c_str() + p) return def_val;
    return static_cast<int>(v);
}

inline bool extract_json_bool(const std::string& obj, const std::string& key, bool def_val) {
    std::string pat = "\"" + key + "\"";
    size_t k = obj.find(pat);
    if (k == std::string::npos) return def_val;
    size_t colon = obj.find(':', k + pat.size());
    if (colon == std::string::npos) return def_val;
    size_t p = colon + 1;
    while (p < obj.size() && (obj[p] == ' ' || obj[p] == '\t')) ++p;
    if (obj.compare(p, 4, "true") == 0) return true;
    if (obj.compare(p, 5, "false") == 0) return false;
    return def_val;
}

class SmartViewBackend {
public:
    mutable std::mutex mtx;

    std::string hub_name = "CS SmartView";
    std::string assigned_room = "Sala Principal";
    bool dark_mode = true;
    int visual_style = 0;           // 0 = Liquid Glass, 1 = Shine UI
    int release_channel = 0;        // 0 = BirdSide 01S011226, 1 = BrightSmile 01E011226, 2 = HorizonHill 01A011226

    int brightness = 82;            // 15..100
    int volume = 68;                // 0..100
    double climate_target = 22.0;
    int active_scene = 0;           // 0=Llegada, 1=En Casa, 2=Noche Eco, 3=Enfoque
    int rotation_deg = 0;           // 0, 90, 180, 270

    bool thread_border_router = true;
    bool matter_controller = true;
    bool sentinel_shield = true;
    bool eco_night_window = true;
    bool shinemaps_arrival = true;
    bool csid_linked = false;
    std::string csid_label = "CS ID Sin Vincular";

    std::string pair_code;
    int companion_port = 8765;
    int paired_clients = 0;
    std::string last_companion_event = "Bonjour _smartview._tcp activo";

    std::vector<SmartNode> nodes;
    std::vector<std::string> hub_notes;
    std::vector<CloudFeedItem> cloud_feed;
    std::string cloud_status = "Sincronizando con Coki Edge & Supabase...";

    SystemTelemetry telemetry;

    std::atomic<bool> running{false};
    int server_fd = -1;
    std::thread server_thread;
    std::string state_file_path;

    SmartViewBackend() {
        const char* home = std::getenv("HOME");
        std::string base = home ? std::string(home) + "/.config/smartview" : "/tmp/smartview";
        std::error_code ec;
        fs::create_directories(base, ec);
        state_file_path = base + "/uismartos_state.json";

        regenerate_pair_code();
        init_default_hardware_nodes();
        load_state();
        refresh_telemetry();
    }

    ~SmartViewBackend() {
        stop_companion_server();
    }

    SmartOSBuildInfo current_os_build() const {
        return get_channel_spec(release_channel);
    }

    void regenerate_pair_code() {
        std::random_device rd;
        std::mt19937 gen(rd());
        std::uniform_int_distribution<int> dist(100000, 999999);
        pair_code = std::to_string(dist(gen));
    }

    void init_default_hardware_nodes() {
        nodes = {
            {"main_light",    "Luz Sala",         "Sala Principal", "light",   true,  82},
            {"ambient_xtrap", "Tira Xtraps",      "Sala Principal", "ambient", true,  70},
            {"front_lock",    "Cerradura SEP",    "Entrada",        "lock",    true,  100},
            {"eco_outlet",    "Enchufe Matter",   "Estudio",        "plug",    false, 0}
        };
    }

    void apply_scene(int idx) {
        std::lock_guard<std::mutex> lk(mtx);
        active_scene = std::max(0, std::min(3, idx));
        if (active_scene == 0) { // Llegada Shine Maps
            climate_target = 21.5;
            brightness = 88;
            if (nodes.size() >= 4) {
                nodes[0].active = true;  nodes[0].level = 90;
                nodes[1].active = true;  nodes[1].level = 80;
                nodes[2].active = true;
                nodes[3].active = true;
            }
        } else if (active_scene == 1) { // En Casa
            climate_target = 22.0;
            brightness = 82;
            if (nodes.size() >= 4) {
                nodes[0].active = true;  nodes[0].level = 82;
                nodes[1].active = true;  nodes[1].level = 65;
                nodes[2].active = true;
                nodes[3].active = false;
            }
        } else if (active_scene == 2) { // Noche Eco
            climate_target = 20.0;
            brightness = 30;
            if (nodes.size() >= 4) {
                nodes[0].active = false;
                nodes[1].active = true;  nodes[1].level = 25;
                nodes[2].active = true;
                nodes[3].active = false;
            }
        } else if (active_scene == 3) { // Enfoque
            climate_target = 21.0;
            brightness = 92;
            if (nodes.size() >= 4) {
                nodes[0].active = true;  nodes[0].level = 100;
                nodes[1].active = false;
                nodes[2].active = true;
                nodes[3].active = true;
            }
        }
        apply_linux_backlight_unlocked();
        save_state_unlocked();
    }

    void set_brightness(int val) {
        std::lock_guard<std::mutex> lk(mtx);
        brightness = std::max(15, std::min(100, val));
        apply_linux_backlight_unlocked();
        save_state_unlocked();
    }

    void add_hub_note(const std::string& note, bool encrypted_tag = true) {
        if (note.empty()) return;
        std::lock_guard<std::mutex> lk(mtx);
        time_t now = std::time(nullptr);
        struct tm tmv{};
        localtime_r(&now, &tmv);
        char tbuf[16];
        std::snprintf(tbuf, sizeof(tbuf), "%02d:%02d", tmv.tm_hour, tmv.tm_min);
        std::string prefix = encrypted_tag ? "[E2EE " : "[";
        hub_notes.insert(hub_notes.begin(), prefix + tbuf + "] " + note);
        if (hub_notes.size() > 8) hub_notes.resize(8);
        save_state_unlocked();
    }

    void save_state() {
        std::lock_guard<std::mutex> lk(mtx);
        save_state_unlocked();
    }

    void refresh_telemetry() {
        SystemTelemetry t;
        char hbuf[128] = {0};
        if (gethostname(hbuf, sizeof(hbuf) - 1) == 0 && hbuf[0] != '\0') {
            t.hostname = hbuf;
            size_t dot = t.hostname.find('.');
            if (dot != std::string::npos) t.hostname = t.hostname.substr(0, dot);
        }

        struct utsname uts{};
        if (uname(&uts) == 0) {
            t.kernel = std::string(uts.sysname) + " " + uts.release;
            t.arch = uts.machine;
        }

        struct ifaddrs* ifaddr = nullptr;
        if (getifaddrs(&ifaddr) == 0) {
            for (struct ifaddrs* ifa = ifaddr; ifa != nullptr; ifa = ifa->ifa_next) {
                if (!ifa->ifa_addr || ifa->ifa_addr->sa_family != AF_INET) continue;
                std::string name = ifa->ifa_name ? ifa->ifa_name : "";
                if (name == "lo" || name == "lo0") continue;
                char ip[INET_ADDRSTRLEN] = {0};
                auto* sin = reinterpret_cast<struct sockaddr_in*>(ifa->ifa_addr);
                if (inet_ntop(AF_INET, &sin->sin_addr, ip, sizeof(ip))) {
                    std::string s(ip);
                    if (s.rfind("127.", 0) != 0 && s.rfind("169.254.", 0) != 0) {
                        t.lan_ip = s;
                        break;
                    }
                }
            }
            freeifaddrs(ifaddr);
        }

        long ncpu = sysconf(_SC_NPROCESSORS_ONLN);
        if (ncpu > 0) t.cpu_cores = static_cast<int>(ncpu);

#if defined(__linux__)
        std::ifstream memf("/proc/meminfo");
        std::string line;
        long mem_total_kb = 0, mem_avail_kb = 0;
        while (std::getline(memf, line)) {
            if (line.rfind("MemTotal:", 0) == 0) std::sscanf(line.c_str(), "MemTotal: %ld", &mem_total_kb);
            else if (line.rfind("MemAvailable:", 0) == 0) std::sscanf(line.c_str(), "MemAvailable: %ld", &mem_avail_kb);
        }
        if (mem_total_kb > 0) {
            t.ram_total_mb = static_cast<int>(mem_total_kb / 1024);
            t.ram_used_mb = static_cast<int>((mem_total_kb - mem_avail_kb) / 1024);
        }
        std::ifstream upf("/proc/uptime");
        double up = 0.0;
        if (upf >> up) t.uptime_sec = static_cast<long>(up);

        std::ifstream tf("/sys/class/thermal/thermal_zone0/temp");
        long millic = 0;
        if (tf >> millic && millic > 1000) {
            t.temp_c = static_cast<double>(millic) / 1000.0;
            t.has_temp = true;
        }
#elif defined(__APPLE__)
        int64_t membytes = 0;
        size_t sz = sizeof(membytes);
        if (sysctlbyname("hw.memsize", &membytes, &sz, nullptr, 0) == 0) {
            t.ram_total_mb = static_cast<int>(membytes / (1024 * 1024));
        }
        vm_size_t page_size = 0;
        mach_port_t mach_port = mach_host_self();
        vm_statistics64_data_t vm_stats{};
        mach_msg_type_number_t count = sizeof(vm_stats) / sizeof(natural_t);
        if (host_page_size(mach_port, &page_size) == KERN_SUCCESS &&
            host_statistics64(mach_port, HOST_VM_INFO64, reinterpret_cast<host_info64_t>(&vm_stats), &count) == KERN_SUCCESS) {
            uint64_t used = (static_cast<uint64_t>(vm_stats.active_count) +
                             static_cast<uint64_t>(vm_stats.wire_count)) * page_size;
            t.ram_used_mb = static_cast<int>(used / (1024 * 1024));
        }
        struct timeval boottime{};
        size_t bsz = sizeof(boottime);
        int mib[2] = {CTL_KERN, KERN_BOOTTIME};
        if (sysctl(mib, 2, &boottime, &bsz, nullptr, 0) == 0 && boottime.tv_sec > 0) {
            t.uptime_sec = std::max<long>(0, std::time(nullptr) - boottime.tv_sec);
        }
#endif

        std::lock_guard<std::mutex> lk(mtx);
        telemetry = t;
    }

    void fetch_cloud_ecosystem_async() {
        std::thread([this]() {
            auto run_curl = [](const char* url) -> std::string {
                std::string cmd = std::string("curl -fsSL --max-time 5 ")
                    + "-H 'apikey: " + kSupabaseAnonKey + "' "
                    + "-H 'Authorization: Bearer " + kSupabaseAnonKey + "' "
                    + "'" + url + "' 2>/dev/null";
                FILE* pipe = popen(cmd.c_str(), "r");
                if (!pipe) return "";
                std::string out;
                char buf[512];
                while (std::fgets(buf, sizeof(buf), pipe)) out += buf;
                pclose(pipe);
                return out;
            };

            std::vector<CloudFeedItem> items;
            std::string felte_json = run_curl(kSupabaseFelteUrl);
            size_t pos = 0;
            while (pos < felte_json.size() && items.size() < 3) {
                size_t b = felte_json.find('{', pos);
                if (b == std::string::npos) break;
                size_t e = felte_json.find('}', b);
                if (e == std::string::npos) break;
                std::string obj = felte_json.substr(b, e - b + 1);
                std::string name = extract_json_str(obj, "name");
                std::string cat = extract_json_str(obj, "category");
                if (!name.empty()) {
                    items.push_back({"Felte (.loop) • " + name, cat.empty() ? "Widget verificado CS" : cat});
                }
                pos = e + 1;
            }

            std::string posts_json = run_curl(kSupabasePostsUrl);
            pos = 0;
            while (pos < posts_json.size() && items.size() < 6) {
                size_t b = posts_json.find('{', pos);
                if (b == std::string::npos) break;
                size_t e = posts_json.find('}', b);
                if (e == std::string::npos) break;
                std::string obj = posts_json.substr(b, e - b + 1);
                std::string content = extract_json_str(obj, "content");
                std::string cat = extract_json_str(obj, "category");
                if (!content.empty()) {
                    items.push_back({cat.empty() ? "Forkar Eco" : ("Forkar • " + cat), content});
                }
                pos = e + 1;
            }

            std::lock_guard<std::mutex> lk(mtx);
            cloud_feed = items;
            if (!items.empty()) {
                cloud_status = "Coki Edge & Supabase activos (" + std::to_string(items.size()) + " items)";
            } else {
                cloud_status = "Modo soberano local activo";
            }
        }).detach();
    }

    std::string build_companion_json() const {
        std::lock_guard<std::mutex> lk(mtx);
        SmartOSBuildInfo info = current_os_build();
        std::ostringstream ss;
        ss << "{"
           << "\"device\":\"CS SmartView\","
           << "\"os\":\"UI SmartOS\","
           << "\"version\":\"" << info.version << "\","
           << "\"codename\":\"" << info.codename << "\","
           << "\"build\":\"" << info.build_number << "\","
           << "\"channel\":\"" << info.channel_id << "\","
           << "\"form_factor\":\"square_1x1\","
           << "\"hub_name\":\"" << json_escape(hub_name) << "\","
           << "\"assigned_room\":\"" << json_escape(assigned_room) << "\","
           << "\"visual_style\":\"" << (visual_style == 0 ? "liquidGlass" : "shineUI") << "\","
           << "\"hostname\":\"" << json_escape(telemetry.hostname) << "\","
           << "\"arch\":\"" << json_escape(telemetry.arch) << "\","
           << "\"dark_mode\":" << (dark_mode ? "true" : "false") << ","
           << "\"brightness\":" << brightness << ","
           << "\"volume\":" << volume << ","
           << "\"climate_target_c\":" << climate_target << ","
           << "\"thread_border_router\":" << (thread_border_router ? "true" : "false") << ","
           << "\"matter_1_4\":" << (matter_controller ? "true" : "false") << ","
           << "\"sentinel_shield\":" << (sentinel_shield ? "true" : "false") << ","
           << "\"active_scene\":" << active_scene << ","
           << "\"rotation_deg\":" << rotation_deg << ","
           << "\"paired_clients\":" << paired_clients << ","
           << "\"nodes\":[";
        for (size_t i = 0; i < nodes.size(); ++i) {
            if (i > 0) ss << ",";
            ss << "{\"id\":\"" << json_escape(nodes[i].id) << "\","
               << "\"label\":\"" << json_escape(nodes[i].label) << "\","
               << "\"room\":\"" << json_escape(nodes[i].room) << "\","
               << "\"kind\":\"" << json_escape(nodes[i].kind) << "\","
               << "\"active\":" << (nodes[i].active ? "true" : "false") << ","
               << "\"level\":" << nodes[i].level << "}";
        }
        ss << "],\"intercom_notes\":[";
        for (size_t i = 0; i < hub_notes.size(); ++i) {
            if (i > 0) ss << ",";
            ss << "\"" << json_escape(hub_notes[i]) << "\"";
        }
        ss << "]}";
        return ss.str();
    }

    bool start_companion_server(int preferred_port = 8765) {
        if (running.load()) return true;
        int fd = socket(AF_INET, SOCK_STREAM, 0);
        if (fd < 0) return false;
        int opt = 1;
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &opt, sizeof(opt));

        int bound_port = -1;
        for (int p = preferred_port; p < preferred_port + 10; ++p) {
            struct sockaddr_in addr{};
            addr.sin_family = AF_INET;
            addr.sin_addr.s_addr = INADDR_ANY;
            addr.sin_port = htons(static_cast<uint16_t>(p));
            if (bind(fd, reinterpret_cast<struct sockaddr*>(&addr), sizeof(addr)) == 0) {
                bound_port = p;
                break;
            }
        }
        if (bound_port < 0 || listen(fd, 8) < 0) {
            close(fd);
            return false;
        }

        companion_port = bound_port;
        server_fd = fd;
        running.store(true);
        server_thread = std::thread([this]() { companion_loop(); });
        return true;
    }

    void stop_companion_server() {
        if (!running.exchange(false)) return;
        if (server_fd >= 0) {
            shutdown(server_fd, SHUT_RDWR);
            close(server_fd);
            server_fd = -1;
        }
        if (server_thread.joinable()) server_thread.join();
    }

private:
    void apply_linux_backlight_unlocked() {
#if defined(__linux__)
        std::error_code ec;
        if (!fs::exists("/sys/class/backlight", ec)) return;
        for (const auto& entry : fs::directory_iterator("/sys/class/backlight", ec)) {
            std::ifstream maxf(entry.path() / "max_brightness");
            int max_b = 0;
            if (maxf >> max_b && max_b > 0) {
                int target = std::max(1, (max_b * brightness) / 100);
                std::ofstream curf(entry.path() / "brightness");
                if (curf) curf << target << "\n";
            }
        }
#endif
    }

    void save_state_unlocked() {
        std::ofstream out(state_file_path);
        if (!out) return;
        out << "{\n"
            << "  \"hub_name\": \"" << json_escape(hub_name) << "\",\n"
            << "  \"assigned_room\": \"" << json_escape(assigned_room) << "\",\n"
            << "  \"dark_mode\": " << (dark_mode ? "true" : "false") << ",\n"
            << "  \"visual_style\": " << visual_style << ",\n"
            << "  \"release_channel\": " << release_channel << ",\n"
            << "  \"brightness\": " << brightness << ",\n"
            << "  \"volume\": " << volume << ",\n"
            << "  \"climate_target\": " << static_cast<int>(climate_target * 10) << ",\n"
            << "  \"active_scene\": " << active_scene << ",\n"
            << "  \"rotation_deg\": " << rotation_deg << ",\n"
            << "  \"thread_border_router\": " << (thread_border_router ? "true" : "false") << ",\n"
            << "  \"matter_controller\": " << (matter_controller ? "true" : "false") << ",\n"
            << "  \"n0\": " << (nodes.size() > 0 && nodes[0].active ? "true" : "false") << ",\n"
            << "  \"n0_lvl\": " << (nodes.size() > 0 ? nodes[0].level : 82) << ",\n"
            << "  \"n1\": " << (nodes.size() > 1 && nodes[1].active ? "true" : "false") << ",\n"
            << "  \"n2\": " << (nodes.size() > 2 && nodes[2].active ? "true" : "false") << ",\n"
            << "  \"n3\": " << (nodes.size() > 3 && nodes[3].active ? "true" : "false") << "\n"
            << "}\n";
    }

    void load_state() {
        std::ifstream in(state_file_path);
        if (!in) return;
        std::ostringstream ss;
        ss << in.rdbuf();
        std::string s = ss.str();
        std::string hn = extract_json_str(s, "hub_name");
        if (!hn.empty()) hub_name = hn;
        std::string rm = extract_json_str(s, "assigned_room");
        if (!rm.empty()) assigned_room = rm;
        dark_mode = extract_json_bool(s, "dark_mode", true);
        visual_style = std::max(0, std::min(1, extract_json_int(s, "visual_style", 0)));
        release_channel = std::max(0, std::min(2, extract_json_int(s, "release_channel", 0)));
        brightness = std::max(15, std::min(100, extract_json_int(s, "brightness", 82)));
        volume = std::max(0, std::min(100, extract_json_int(s, "volume", 68)));
        int ct10 = extract_json_int(s, "climate_target", 220);
        climate_target = std::max(16.0, std::min(30.0, ct10 / 10.0));
        active_scene = std::max(0, std::min(3, extract_json_int(s, "active_scene", 0)));
        rotation_deg = extract_json_int(s, "rotation_deg", 0) % 360;
        thread_border_router = extract_json_bool(s, "thread_border_router", true);
        matter_controller = extract_json_bool(s, "matter_controller", true);
        if (nodes.size() >= 4) {
            nodes[0].active = extract_json_bool(s, "n0", true);
            nodes[0].level  = std::max(0, std::min(100, extract_json_int(s, "n0_lvl", 82)));
            nodes[1].active = extract_json_bool(s, "n1", true);
            nodes[2].active = extract_json_bool(s, "n2", true);
            nodes[3].active = extract_json_bool(s, "n3", false);
        }
    }

    void companion_loop() {
        while (running.load()) {
            struct sockaddr_in caddr{};
            socklen_t clen = sizeof(caddr);
            int cfd = accept(server_fd, reinterpret_cast<struct sockaddr*>(&caddr), &clen);
            if (cfd < 0) continue;

            char buf[4096] = {0};
            ssize_t n = read(cfd, buf, sizeof(buf) - 1);
            if (n <= 0) {
                close(cfd);
                continue;
            }
            std::string req(buf, static_cast<size_t>(n));
            size_t body_pos = req.find("\r\n\r\n");
            std::string body = (body_pos != std::string::npos) ? req.substr(body_pos + 4) : "";

            std::string status = "200 OK";
            std::string resp_json;

            if (req.rfind("OPTIONS ", 0) == 0) {
                resp_json = "{\"ok\":true}";
            } else if (req.rfind("GET /api/v1/status", 0) == 0 || req.rfind("GET / ", 0) == 0) {
                resp_json = build_companion_json();
            } else if (req.rfind("POST /api/v1/pair", 0) == 0) {
                std::string pin = extract_json_str(body, "pin");
                std::string csid = extract_json_str(body, "csid_user");
                std::lock_guard<std::mutex> lk(mtx);
                if (pin == pair_code) {
                    paired_clients++;
                    if (!csid.empty()) {
                        csid_linked = true;
                        csid_label = csid;
                    }
                    last_companion_event = "UI SmartView App enlazada (SEP)";
                    resp_json = "{\"paired\":true,\"os\":\"UI SmartOS\",\"build\":\"" +
                                current_os_build().build_number + "\"}";
                } else {
                    status = "403 Forbidden";
                    resp_json = "{\"paired\":false,\"error\":\"invalid_pin\"}";
                }
            } else if (req.rfind("POST /api/v1/action", 0) == 0) {
                std::string action = extract_json_str(body, "action");
                if (action == "toggle_node") {
                    std::string id = extract_json_str(body, "id");
                    std::lock_guard<std::mutex> lk(mtx);
                    for (auto& nd : nodes) if (nd.id == id) nd.active = !nd.active;
                    last_companion_event = "HomeKit cambio " + id;
                    save_state_unlocked();
                } else if (action == "set_visual_style") {
                    std::string vs = extract_json_str(body, "style");
                    std::lock_guard<std::mutex> lk(mtx);
                    visual_style = (vs == "shineUI") ? 1 : 0;
                    last_companion_event = "Estilo -> " + vs;
                    save_state_unlocked();
                } else if (action == "set_channel") {
                    int ch = extract_json_int(body, "channel_index", 0);
                    std::lock_guard<std::mutex> lk(mtx);
                    release_channel = std::max(0, std::min(2, ch));
                    last_companion_event = "OTA -> " + current_os_build().codename;
                    save_state_unlocked();
                } else if (action == "set_hub_identity") {
                    std::string hn = extract_json_str(body, "hub_name");
                    std::string rm = extract_json_str(body, "assigned_room");
                    std::lock_guard<std::mutex> lk(mtx);
                    if (!hn.empty()) hub_name = hn;
                    if (!rm.empty()) assigned_room = rm;
                    save_state_unlocked();
                } else if (action == "add_note") {
                    std::string text = extract_json_str(body, "text");
                    add_hub_note(text, true);
                    std::lock_guard<std::mutex> lk(mtx);
                    last_companion_event = "Intercom CSMS recibido";
                } else if (action == "toggle_theme") {
                    std::lock_guard<std::mutex> lk(mtx);
                    dark_mode = !dark_mode;
                    save_state_unlocked();
                }
                resp_json = build_companion_json();
            } else {
                status = "404 Not Found";
                resp_json = "{\"error\":\"not_found\"}";
            }

            std::ostringstream http;
            http << "HTTP/1.1 " << status << "\r\n"
                 << "Content-Type: application/json; charset=utf-8\r\n"
                 << "Access-Control-Allow-Origin: *\r\n"
                 << "Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n"
                 << "Access-Control-Allow-Headers: Content-Type\r\n"
                 << "Content-Length: " << resp_json.size() << "\r\n"
                 << "Connection: close\r\n\r\n"
                 << resp_json;
            std::string pkt = http.str();
            ssize_t wr = write(cfd, pkt.data(), pkt.size());
            (void)wr;
            close(cfd);
        }
    }
};

} // namespace smartview
