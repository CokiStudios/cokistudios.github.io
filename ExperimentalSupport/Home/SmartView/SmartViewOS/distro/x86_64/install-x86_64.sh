#!/usr/bin/env bash
# ==============================================================================
# SmartView OS — x86_64 Touchscreen Hub Installer (Arch/Debian/Ubuntu) (ES/EN)
# ES: Compila e instala SmartView OS en equipos x86_64 con pantalla táctil
# EN: Builds and installs SmartView OS on x86_64 systems with touchscreens
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OS_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"

if [[ "$(uname -s)" != "Linux" ]]; then
  echo "[INFO] Run this installer on your x86_64 Linux target."
  exit 0
fi

echo "[SmartView x86_64] Installing build & touch dependencies..."
if command -v pacman >/dev/null 2>&1; then
  sudo pacman -Sy --needed --noconfirm base-devel sdl2 cage avahi curl
elif command -v apt-get >/dev/null 2>&1; then
  sudo apt-get update
  sudo apt-get install -y build-essential pkg-config libsdl2-dev cage avahi-daemon curl
fi

echo "[SmartView x86_64] Compiling native C++17 + x86_64 Assembly shell..."
make -C "${OS_ROOT}/ui/native" clean all

sudo install -m 0755 "${OS_ROOT}/ui/smartview-os" /usr/local/bin/smartview-os
sudo install -m 0755 "${OS_ROOT}/distro/session/smartview-session" /usr/local/bin/smartview-session
sudo install -m 0644 "${OS_ROOT}/kernel/udev/99-smartview-touchscreen.rules" /etc/udev/rules.d/
sudo install -m 0644 "${OS_ROOT}/kernel/sysctl/99-smartview-hub.conf" /etc/sysctl.d/
sudo install -m 0644 "${OS_ROOT}/distro/systemd/smartview-shell.service" /etc/systemd/system/
sudo install -m 0644 "${OS_ROOT}/distro/systemd/smartview-hub.avahi.service" /etc/avahi/services/smartview-hub.service

if ! id -u smartview >/dev/null 2>&1; then
  sudo useradd -m -G video,input,render,audio,tty smartview || true
fi

sudo udevadm control --reload-rules && sudo udevadm trigger || true
sudo systemctl daemon-reload
sudo systemctl enable smartview-shell.service avahi-daemon.service || true

echo "[OK] SmartView OS x86_64 installed! Reboot or run: sudo systemctl start smartview-shell.service"
