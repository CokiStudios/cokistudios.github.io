# DrawNative v1.0.0 — Coki Studios

> **ES:** Librería 100% nativa para diseñar y dibujar interfaces totalmente personalizadas en **Looping** y **Loop OS** sin plantillas fijas ni barras forzadas. Renderiza directo con **Cocoa/CoreGraphics + Assembly** en macOS y sobre **Linux Framebuffer (`/dev/fb0`) / Gamescope** en Loop OS.
>
> **EN:** 100% native freeform UI drawing library for **Looping** and **Loop OS** with zero forced templates. Renders natively via **Cocoa/CoreGraphics + Assembly** on macOS and **Linux Framebuffer (`/dev/fb0`) / Gamescope** on Loop OS.

## Uso rápido en `.loop`

```loop
import DrawNative as dn

dn.window("Mi App Custom", 960, 620, "#0b0912")
dn.gradient(0, 0, 960, 620, "#140e24", "#08060d", true)
dn.glow(780, 120, 220, "#f59e0b", 0.20)
dn.navbar(56, "Mi App", "Custom UI • DrawNative", "#110d1b", "#f59e0b")
dn.glass(32, 84, 420, 180, "#ffffff", 0.08, 16, "#ffffff22")
dn.text(56, 108, "Libertad total de diseño", 22, "#ffffff", "bold")
dn.button(56, 204, 160, 38, "Explorar", "#f59e0b", "#09060d", 10, "explore")
dn.chart_bars(480, 84, 440, 180, "30,55,42,88,76,94,65", "#f59e0b", "#141022", 14)
dn.present()
```

## Primitivas incluidas

- **Ventana y fondo:** `window`, `canvas`, `clear`, `gradient`, `glow`, `present`, `reset`
- **Formas y glass:** `rect`, `glass`, `circle`, `line`, `divider`
- **Componentes UI:** `navbar`, `sidebar`, `card`, `button`, `chip`, `badge`, `avatar`, `progress`, `chart_bars`, `text`
- **C++17 nativo:** `#include "DrawNative.hpp"` para dibujar directo en cualquier buffer `BGRA32` de Loop OS.
