# Forkar for Android (React Native / Expo)

**ES:** Cliente oficial de **Forkar para Android** reescrito en **React Native + Expo (TypeScript)** para eliminar problemas de compilación con Gradle/Kotlin, manteniendo conexión directa a Supabase (`Zero Hardcoding`), soporte adaptable para teléfonos/plegables/tablets, modo claro/oscuro automático y enlace directo hacia la app independiente **CSMS** (`csms://`). *(Forkar para iOS/macOS permanece 100% nativo en SwiftUI en `Forkar.iOS/`)*.

**EN:** Official **Forkar for Android** client built with **React Native + Expo (TypeScript)** for zero-headache Android builds, real-time Supabase integration (`Zero Hardcoding`), adaptive phone/foldable/tablet layouts, automatic light/dark mode, and deep-link handoff to the standalone **CSMS** app (`csms://`). *(Forkar for iOS/macOS remains 100% native SwiftUI in `Forkar.iOS/`)*.

## Uso Rápido / Quick Start

```zsh
cd Forkar.Android
npm install
npx expo start --android
```

Para generar proyecto nativo o compilar localmente con tu `keystore/forkar-release.jks`:
```zsh
npx expo run:android
```
