#!/usr/bin/env bash
# ==============================================================================
# SmartView OS — ARM64 (aarch64) Rootfs & SD/eMMC Provisioner (ES/EN)
# ES: Aprovisiona un rootfs Linux ARM64 (Arch Linux ARM / Debian arm64) con el
#     shell nativo cuadrado smartview-os, reglas udev multitouch y mDNS
# EN: Provisions an ARM64 Linux rootfs with native smartview-os square shell,
#     multitouch udev rules, systemd autologin & Avahi mDNS discovery
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OS_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
TARGET_ROOT="${1:-}"

if [[ -z "${TARGET_ROOT}" ]]; then
  echo "Usage: sudo $0 <mounted-arm64-rootfs-path>"
  echo "Example: sudo $0 /mnt/smartview-arm64"
  exit 1
fi

echo "[SmartView ARM64] Provisioning Square Touchscreen Home Hub into ${TARGET_ROOT}..."

install -d "${TARGET_ROOT}/usr/local/bin" \
           "${TARGET_ROOT}/usr/local/src/smartview-os" \
           "${TARGET_ROOT}/etc/udev/rules.d" \
           "${TARGET_ROOT}/etc/sysctl.d" \
           "${TARGET_ROOT}/etc/systemd/system" \
           "${TARGET_ROOT}/etc/avahi/services"

cp -R "${OS_ROOT}/ui/native/"* "${TARGET_ROOT}/usr/local/src/smartview-os/"
install -m 0755 "${OS_ROOT}/distro/session/smartview-session" "${TARGET_ROOT}/usr/local/bin/smartview-session"
install -m 0644 "${OS_ROOT}/kernel/udev/99-smartview-touchscreen.rules" "${TARGET_ROOT}/etc/udev/rules.d/"
install -m 0644 "${OS_ROOT}/kernel/sysctl/99-smartview-hub.conf" "${TARGET_ROOT}/etc/sysctl.d/"
install -m 0644 "${OS_ROOT}/distro/systemd/smartview-shell.service" "${TARGET_ROOT}/etc/systemd/system/"
install -m 0644 "${OS_ROOT}/distro/systemd/smartview-hub.avahi.service" "${TARGET_ROOT}/etc/avahi/services/smartview-hub.service"

if [[ -d "${TARGET_ROOT}/boot/firmware" ]]; then
  install -m 0644 "${SCRIPT_DIR}/config.txt" "${TARGET_ROOT}/boot/firmware/config.txt"
elif [[ -d "${TARGET_ROOT}/boot" ]]; then
  install -m 0644 "${SCRIPT_DIR}/config.txt" "${TARGET_ROOT}/boot/config.txt"
fi

echo "SmartViewOS-Hub" > "${TARGET_ROOT}/etc/hostname"
echo "[OK] SmartView OS ARM64 files installed. Inside target/chroot run:"
echo "     make -C /usr/local/src/smartview-os TARGET=/usr/local/bin/smartview-os"
echo "     useradd -m -G video,input,render,audio,tty smartview || true"
echo "     systemctl enable smartview-shell.service avahi-daemon.service"
