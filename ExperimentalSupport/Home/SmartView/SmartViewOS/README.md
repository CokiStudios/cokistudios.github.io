# SmartView OS 1.0 — Coki Studios Square Touchscreen Home Hub (ES / EN)

> **ES:** Sistema operativo Linux diseñado desde cero para **pantallas táctiles cuadradas (1:1)** como el **Home Hub SmartView** de Coki Studios. Compatible con **ARM64** (Raspberry Pi / CM4 / CM5 / SBCs con paneles cuadrados DSI/DPI/HDMI) y **x86_64** (mini-PCs y monitores táctiles USB/HDMI), más **demo nativa universal en macOS** lista para probar al instante. Incluye puente local HTTP/JSON + mDNS listo para enlazar con tu **UI SmartView App** en iOS.
>
> **EN:** Purpose-built Linux OS for **1:1 square capacitive touchscreens** powering the Coki Studios **SmartView Home Hub**. Supports **ARM64** and **x86_64** Linux hardware plus an instant **native macOS Cocoa/Obj-C++ 1:1 square demo**, complete with a local HTTP/JSON + mDNS bridge for the iOS **UI SmartView App**.

---

## Probar la demo cuadrada ahora mismo en tu Mac / Run on macOS

```zsh
"/Volumes/Support HD/SmartViewOS/ui/smartview-os"
```

- **Gestos táctiles simulados con ratón/trackpad**:
  - **Arrastrar a izquierda / derecha**: cambiar entre las 5 pantallas del Hub (*Casa*, *Pizarra*, *Ambiente*, *Sistema*, *Enlace*).
  - **Arrastrar desde el borde superior hacia abajo**: abrir el *Centro Rápido* (Brillo, Volumen, Modo Claro/Oscuro, Modo Reposo).
  - **Arrastrar sobre el dial circular o barras**: ajustar clima, luz, brillo o volumen en vivo.
  - **Mantener pulsado (0.65s)** o tocar **Reposo**: pantalla ambiental **StandBy** a reloj completo.
  - **Pizarra → `+ Nota tactil`**: abre el **teclado táctil integrado** en pantalla.

---

## API Local para `UI SmartView App` (iOS Companion)

Cuando `smartview-os` está encendido, levanta automáticamente el puente en `http://<IP-LOCAL>:8765`:

- `GET /api/v1/status` — Estado en vivo del Hub (clima, escenas, nodos, notas, modo claro/oscuro).
- `POST /api/v1/pair` — `{"pin":"123456"}` (usa el PIN de 6 dígitos que muestra la pestaña **Enlace**).
- `POST /api/v1/action` — Controla el Hub desde iOS:
  - `{"action":"toggle_node","id":"main_light"}`
  - `{"action":"set_climate","target_x10":235}`
  - `{"action":"set_scene","scene":1}`
  - `{"action":"add_note","text":"Ya llego a casa"}`
  - `{"action":"toggle_theme"}`

---

## Estructura / Directory Layout

- `kernel/` — Kernel Linux `7.3.5-SmartViewTouch` (parches de baja latencia táctil + `/proc/smartview_touch`, fragmentos Kconfig `arm64` y `x86_64`, reglas `udev` multitouch y `build-kernel.sh`).
- `ui/` — Motor gráfico cuadrado 1:1 100% nativo en **C++17 + Assembly (`arm64` + `x86_64`)** sin contenedores web ni Node.js.
- `distro/arm64/` — `config.txt` (720x720 CVT / HyperPixel Square / Waveshare DSI) y `build-arm64-image.sh`.
- `distro/x86_64/` — Instalador directo `install-x86_64.sh` para equipos x86_64 con pantalla táctil.
- `distro/systemd/` — Servicio de arranque directo `smartview-shell.service` y anuncio Bonjour/Avahi `_smartview._tcp`.
