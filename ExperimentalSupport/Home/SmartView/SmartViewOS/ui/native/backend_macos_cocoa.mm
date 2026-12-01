// =============================================================================
// SmartView OS — macOS Native Cocoa / Objective-C++ Square Touch Demo (ES/EN)
// ES: Ventana cuadrada 1:1 nativa en macOS con simulación táctil capacitiva
//     (arrastre para swipes, pull-down, sliders, ondas táctiles y audio WAV)
// EN: Native 1:1 square macOS Cocoa window with full capacitive touch gesture
//     simulation, WAV tone synthesis & live local Companion HTTP server
// =============================================================================

#if defined(__APPLE__)

#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CoreGraphics.h>

#include "smartview_ui.hpp"

#include <cmath>
#include <cstdint>
#include <cstring>
#include <vector>

namespace smartview {
namespace mac_cocoa {

static void play_wav_tone(double freq_hz, int duration_ms) {
    if (freq_hz < 40.0 || duration_ms <= 0) return;
    const uint32_t sr = 22050;
    const uint32_t samples = static_cast<uint32_t>((sr * static_cast<uint64_t>(duration_ms)) / 1000ULL);
    const uint32_t data_sz = samples * 2;
    const uint32_t riff_sz = 36 + data_sz;

    std::vector<uint8_t> wav(44 + data_sz, 0);
    std::memcpy(&wav[0], "RIFF", 4);
    std::memcpy(&wav[4], &riff_sz, 4);
    std::memcpy(&wav[8], "WAVEfmt ", 8);
    uint32_t fmt_sz = 16, byte_rate = sr * 2;
    uint16_t fmt = 1, ch = 1, align = 2, bits = 16;
    std::memcpy(&wav[16], &fmt_sz, 4);
    std::memcpy(&wav[20], &fmt, 2);
    std::memcpy(&wav[22], &ch, 2);
    std::memcpy(&wav[24], &sr, 4);
    std::memcpy(&wav[28], &byte_rate, 4);
    std::memcpy(&wav[32], &align, 2);
    std::memcpy(&wav[34], &bits, 2);
    std::memcpy(&wav[36], "data", 4);
    std::memcpy(&wav[40], &data_sz, 4);

    int16_t* pcm = reinterpret_cast<int16_t*>(&wav[44]);
    for (uint32_t i = 0; i < samples; ++i) {
        double t = static_cast<double>(i) / static_cast<double>(sr);
        double env = 1.0 - (static_cast<double>(i) / std::max<uint32_t>(1, samples));
        pcm[i] = static_cast<int16_t>(std::sin(2.0 * 3.141592653589793 * freq_hz * t) * env * 5800.0);
    }

    NSData* data = [NSData dataWithBytes:wav.data() length:wav.size()];
    NSSound* snd = [[NSSound alloc] initWithData:data];
    if (snd) [snd play];
}

} // namespace mac_cocoa
} // namespace smartview

@interface SmartViewCocoaCanvas : NSView
@property (nonatomic, assign) smartview::SmartViewUI* ui;
@end

@implementation SmartViewCocoaCanvas

- (BOOL)acceptsFirstResponder {
    return YES;
}

- (NSPoint)toTopLeft:(NSEvent*)event {
    NSPoint p = [self convertPoint:[event locationInWindow] fromView:nil];
    return NSMakePoint(p.x, self.bounds.size.height - p.y);
}

- (void)drawRect:(NSRect)dirtyRect {
    [super drawRect:dirtyRect];
    if (!_ui) return;

    int bw = std::max(240, static_cast<int>(self.bounds.size.width));
    int bh = std::max(240, static_cast<int>(self.bounds.size.height));
    int sq = std::min(bw, bh);
    _ui->render(sq, sq);

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
    CGDataProviderRef provider = CGDataProviderCreateWithData(
        nullptr,
        _ui->fb.pixels.data(),
        _ui->fb.pixels.size() * sizeof(uint32_t),
        nullptr
    );
    CGImageRef img = CGImageCreate(
        static_cast<size_t>(_ui->fb.w),
        static_cast<size_t>(_ui->fb.h),
        8, 32,
        static_cast<size_t>(_ui->fb.w) * 4,
        cs,
        kCGBitmapByteOrder32Little | kCGImageAlphaNoneSkipFirst,
        provider,
        nullptr,
        false,
        kCGRenderingIntentDefault
    );
    if (img) {
        CGFloat ox = (self.bounds.size.width - sq) * 0.5;
        CGFloat oy = (self.bounds.size.height - sq) * 0.5;
        CGContextDrawImage(ctx, NSMakeRect(ox, oy, sq, sq), img);
        CGImageRelease(img);
    }
    CGDataProviderRelease(provider);
    CGColorSpaceRelease(cs);
}

- (void)mouseDown:(NSEvent*)event {
    if (!_ui) return;
    [[self window] makeFirstResponder:self];
    NSPoint p = [self toTopLeft:event];
    _ui->on_pointer_down(static_cast<int>(p.x), static_cast<int>(p.y));
    [self setNeedsDisplay:YES];
}

- (void)mouseDragged:(NSEvent*)event {
    if (!_ui) return;
    NSPoint p = [self toTopLeft:event];
    _ui->on_pointer_move(static_cast<int>(p.x), static_cast<int>(p.y));
    [self setNeedsDisplay:YES];
}

- (void)mouseUp:(NSEvent*)event {
    if (!_ui) return;
    NSPoint p = [self toTopLeft:event];
    _ui->on_pointer_up(static_cast<int>(p.x), static_cast<int>(p.y));
    [self setNeedsDisplay:YES];
}

- (void)scrollWheel:(NSEvent*)event {
    if (!_ui) return;
    CGFloat dx = [event scrollingDeltaX];
    if (std::fabs(dx) > 18.0 && [event phase] == NSEventPhaseBegan) {
        _ui->select_page(_ui->active_page + (dx < 0 ? 1 : -1));
        [self setNeedsDisplay:YES];
    }
}

- (void)keyDown:(NSEvent*)event {
    if (!_ui) return;
    unsigned short kc = [event keyCode];
    if (kc == 53) { _ui->on_key_char(27); }
    else if (kc == 36) { _ui->on_key_char('\n'); }
    else if (kc == 51) { _ui->on_key_char(8); }
    else if (kc == 123) { _ui->select_page(_ui->active_page - 1); }
    else if (kc == 124) { _ui->select_page(_ui->active_page + 1); }
    else {
        NSString* s = [event charactersIgnoringModifiers];
        if ([s length] > 0) {
            unichar c = [s characterAtIndex:0];
            if (c >= 32 && c <= 126) _ui->on_key_char(static_cast<char>(c));
        }
    }
    [self setNeedsDisplay:YES];
}

@end

@interface SmartViewCocoaController : NSObject <NSWindowDelegate>
@property (nonatomic, strong) NSWindow* window;
@property (nonatomic, strong) SmartViewCocoaCanvas* canvas;
@property (nonatomic, strong) NSTimer* timer;
@property (nonatomic, assign) smartview::SmartViewUI* ui;
@end

@implementation SmartViewCocoaController

- (void)onTick:(NSTimer*)t {
    (void)t;
    if (!_ui) return;
    _ui->tick(1.0 / 60.0);
    if (_ui->should_quit) {
        _ui->backend.stop_companion_server();
        [self.timer invalidate];
        [NSApp terminate:nil];
        return;
    }
    [self.canvas setNeedsDisplay:YES];
}

- (void)windowWillClose:(NSNotification*)notification {
    (void)notification;
    if (_ui) _ui->backend.stop_companion_server();
    [self.timer invalidate];
    [NSApp terminate:nil];
}

@end

namespace smartview {

int run_platform_ui(int smoke_frames, bool force_fb) {
    (void)force_fb;
    SmartViewUI ui;
    ui.render_backend_label = "Cocoa/Asm Square Touch";

    if (smoke_frames > 0) {
        for (int i = 0; i < smoke_frames; ++i) {
            ui.tick(1.0 / 60.0);
            ui.render(720, 720);
        }
        uint64_t hash = ui.fb.digest();
        std::printf("[SmartView macOS Smoke] Rendered %d square frames (720x720), FNV-1a64=0x%016llx\n",
                    smoke_frames, static_cast<unsigned long long>(hash));
        return (hash != 0 && ui.frame_count == smoke_frames) ? 0 : 1;
    }

    @autoreleasepool {
        ui.on_play_tone = [](double hz, int ms) {
            dispatch_async(dispatch_get_main_queue(), ^{
                mac_cocoa::play_wav_tone(hz, ms);
            });
        };

        ui.backend.start_companion_server(8765);
        ui.backend.fetch_cloud_ecosystem_async();

        NSApplication* app = [NSApplication sharedApplication];
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];

        NSRect frame = NSMakeRect(0, 0, 720, 720);
        NSWindowStyleMask style = NSWindowStyleMaskTitled |
                                  NSWindowStyleMaskClosable |
                                  NSWindowStyleMaskMiniaturizable |
                                  NSWindowStyleMaskResizable;
        NSWindow* win = [[NSWindow alloc] initWithContentRect:frame
                                                    styleMask:style
                                                      backing:NSBackingStoreBuffered
                                                        defer:NO];
        [win setTitle:@"CS SmartView — UI SmartOS 1.0 «BirdSide» (01S011226)"];
        [win setContentAspectRatio:NSMakeSize(1.0, 1.0)];
        [win setMinSize:NSMakeSize(420, 420)];
        [win center];

        SmartViewCocoaCanvas* canvas = [[SmartViewCocoaCanvas alloc] initWithFrame:frame];
        canvas.ui = &ui;
        canvas.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [win setContentView:canvas];
        [win makeFirstResponder:canvas];

        SmartViewCocoaController* ctrl = [[SmartViewCocoaController alloc] init];
        ctrl.window = win;
        ctrl.canvas = canvas;
        ctrl.ui = &ui;
        [win setDelegate:ctrl];

        mac_cocoa::play_wav_tone(587.33, 65);

        ctrl.timer = [NSTimer scheduledTimerWithTimeInterval:(1.0 / 60.0)
                                                      target:ctrl
                                                    selector:@selector(onTick:)
                                                    userInfo:nil
                                                     repeats:YES];

        [win makeKeyAndOrderFront:nil];
        [app activateIgnoringOtherApps:YES];
        [app run];
    }
    return 0;
}

} // namespace smartview

#endif // __APPLE__
