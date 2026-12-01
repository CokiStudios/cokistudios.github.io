# ==============================================================================
# SmartView OS 1.0 — Multi-Platform Native Makefile (ES/EN)
# macOS : Universal Mach-O (arm64 + x86_64) Cocoa/Obj-C++ + Assembly Square Demo
# Linux : Native ARM64 (aarch64) & x86_64 (/dev/fb0 MultiTouch + Wayland/SDL2)
# ==============================================================================

UNAME_S := $(shell uname -s)
TARGET := ../smartview-os
LOCAL_BIN := smartview-os-native

HEADERS := smartview_font.hpp smartview_gfx.hpp smartview_touch.hpp smartview_backend.hpp smartview_ui.hpp

ifeq ($(UNAME_S),Darwin)
    CXX := clang++
    ARCH_FLAGS ?= -arch arm64 -arch x86_64
    CXXFLAGS := -std=c++17 -O3 -Wall -Wextra -pthread $(ARCH_FLAGS)
    OBJCFLAGS := -std=c++17 -O3 -fobjc-arc -Wall -Wextra $(ARCH_FLAGS)
    LDFLAGS := -framework Cocoa -framework CoreGraphics -framework Foundation
    BACKEND_OBJ := backend_macos_cocoa.o
else
    CXX ?= g++
    ARCH_FLAGS ?=
    SDL2_CFLAGS := $(shell pkg-config --cflags sdl2 2>/dev/null)
    SDL2_LIBS   := $(shell pkg-config --libs sdl2 2>/dev/null)
    ifneq ($(strip $(SDL2_LIBS)),)
        SDL2_DEFINE := -DSMARTVIEW_HAS_SDL2 $(SDL2_CFLAGS)
    else
        SDL2_DEFINE :=
    endif
    CXXFLAGS := -std=c++17 -O3 -Wall -Wextra -pthread $(ARCH_FLAGS) $(SDL2_DEFINE)
    LDFLAGS := $(SDL2_LIBS) -pthread
    BACKEND_OBJ := backend_linux_touch.o
endif

all: $(TARGET)

smartview_asm.o: smartview_asm.S
	$(CXX) $(ARCH_FLAGS) -c smartview_asm.S -o smartview_asm.o

backend_macos_cocoa.o: backend_macos_cocoa.mm $(HEADERS)
	$(CXX) $(OBJCFLAGS) -I. -c backend_macos_cocoa.mm -o backend_macos_cocoa.o

backend_linux_touch.o: backend_linux_touch.cpp $(HEADERS)
	$(CXX) $(CXXFLAGS) -I. -c backend_linux_touch.cpp -o backend_linux_touch.o

main.o: main.cpp $(HEADERS)
	$(CXX) $(CXXFLAGS) -I. -c main.cpp -o main.o

$(LOCAL_BIN): main.o $(BACKEND_OBJ) smartview_asm.o
	@rm -f $(LOCAL_BIN)
	$(CXX) $(CXXFLAGS) main.o $(BACKEND_OBJ) smartview_asm.o $(LDFLAGS) -o $(LOCAL_BIN)
	@if command -v codesign >/dev/null 2>&1; then codesign -s - --force $(LOCAL_BIN) >/dev/null 2>&1 || true; fi
	@echo "[OK] Built SmartView OS native binary: $(LOCAL_BIN)"

$(TARGET): $(LOCAL_BIN)
	@rm -f $(TARGET)
	@cp $(LOCAL_BIN) $(TARGET)
	@chmod +x $(TARGET)
	@if command -v codesign >/dev/null 2>&1; then codesign -s - --force $(TARGET) >/dev/null 2>&1 || true; fi
	@echo "[OK] Installed SmartView OS -> $(TARGET)"

test: $(TARGET)
	$(TARGET) --test
	$(TARGET) --smoke --frames 5

clean:
	rm -f *.o $(LOCAL_BIN)

.PHONY: all test clean
