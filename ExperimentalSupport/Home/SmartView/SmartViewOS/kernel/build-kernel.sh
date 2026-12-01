#!/usr/bin/env bash
# ==============================================================================
# SmartView OS — Multi-Arch Linux Kernel Builder (ARM64 + x86_64)
# ES: Extrae Linux 7.3.5, aplica parches SmartViewTouch y compila para arm64 o x86_64
# EN: Unpacks Linux 7.3.5, applies SmartViewTouch patches & builds arm64 or x86_64
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET_ARCH="${1:-$(uname -m)}"
SRC_TARBALL="${SCRIPT_DIR}/linux-7.3.5.tar.xz"
WORK_TREE="${SCRIPT_DIR}/linux-7.3.5-SmartViewTouch"

case "${TARGET_ARCH}" in
  arm64|aarch64)
    KARCH="arm64"
    FRAG="${SCRIPT_DIR}/config/smartview-arm64.fragment"
    CROSS_ARGS=()
    if [[ "$(uname -m)" != "aarch64" && "$(uname -m)" != "arm64" ]]; then
      CROSS_ARGS=("CROSS_COMPILE=aarch64-linux-gnu-")
    fi
    ;;
  x86_64|amd64)
    KARCH="x86_64"
    FRAG="${SCRIPT_DIR}/config/smartview-x86_64.fragment"
    CROSS_ARGS=()
    if [[ "$(uname -m)" != "x86_64" ]]; then
      CROSS_ARGS=("CROSS_COMPILE=x86_64-linux-gnu-")
    fi
    ;;
  *)
    echo "[ERROR] Unsupported arch: ${TARGET_ARCH} (use arm64 or x86_64)" >&2
    exit 1
    ;;
esac

if [[ ! -f "${SRC_TARBALL}" ]]; then
  echo "[ERROR] Missing kernel source tarball: ${SRC_TARBALL}" >&2
  exit 1
fi

if [[ ! -d "${WORK_TREE}" ]]; then
  echo "[SmartViewTouch] Extracting Linux 7.3.5..."
  tar -xf "${SRC_TARBALL}" -C "${SCRIPT_DIR}"
  mv "${SCRIPT_DIR}/linux-7.3.5" "${WORK_TREE}"
  for p in "${SCRIPT_DIR}"/patches/*.patch; do
    echo "[SmartViewTouch] Applying $(basename "${p}")..."
    patch -d "${WORK_TREE}" -Np1 < "${p}"
  done
fi

echo "[SmartViewTouch] Preparing Kconfig for ARCH=${KARCH}..."
cd "${WORK_TREE}"
make ARCH="${KARCH}" "${CROSS_ARGS[@]}" defconfig
./scripts/kconfig/merge_config.sh -m .config \
  "${SCRIPT_DIR}/config/smartview-touch-common.fragment" \
  "${FRAG}"
make ARCH="${KARCH}" "${CROSS_ARGS[@]}" olddefconfig

if [[ "${2:-}" == "--config-only" ]]; then
  echo "[OK] Kernel configured cleanly for ${KARCH}."
  exit 0
fi

JOBS="$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)"
make -j"${JOBS}" ARCH="${KARCH}" "${CROSS_ARGS[@]}"
echo "[OK] SmartViewTouch Linux Kernel built for ${KARCH}!"
