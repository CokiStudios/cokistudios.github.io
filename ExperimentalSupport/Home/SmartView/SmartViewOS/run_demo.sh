#!/usr/bin/env zsh
# ES: Ejecuta la demo nativa cuadrada 1:1 de SmartView OS en macOS
# EN: Launches the native 1:1 square SmartView OS demo on macOS
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
exec "$DIR/ui/smartview-os" "$@"
