# Guía de Compilación Segura y Ofuscada — VigilKey (`BUILD_SECURE.md`)

Este documento describe el procedimiento oficial para compilar **VigilKey** en modo **Release endurecido** para **Windows**, **Android** y **macOS**, aplicando ofuscación de símbolos Dart, separación de información de depuración, inyección segura de variables `--dart-define` y protección visual en Android (`FLAG_SECURE`).

---

## 1. Principios de Compilación Segura

1. **Nunca hardcodear credenciales:** `SUPABASE_URL`, `SUPABASE_ANON_KEY` y `ENABLE_ADS` se inyectan exclusivamente en tiempo de compilación mediante `--dart-define` (o `--dart-define-from-file=.env`).
2. **Jamás incluir `service_role`:** El binario cliente solo debe recibir la clave pública `anon`/publishable de Supabase.
3. **Ofuscación obligatoria en producción:** Toda compilación pública debe incluir `--obfuscate` y `--split-debug-info=<ruta>` para dificultar la ingeniería inversa de nombres de clases, métodos y flujos internos.
4. **Resguardo privado de símbolos:** La carpeta `build/symbols/` está excluida en `.gitignore`. Conserva esos archivos de forma cifrada fuera del repositorio para desofuscar futuros reportes de fallos (`flutter symbolize`).
5. **Compuerta QA previa:** Antes de compilar un release, verifica siempre:
   ```bash
   flutter analyze
   flutter test
   ```

---

## 2. Variables de Entorno de Compilación

| Variable (`--dart-define`) | Obligatoria | Valor por defecto | Descripción |
| :--- | :---: | :---: | :--- |
| `SUPABASE_URL` | Sí | *(vacío)* | URL del proyecto Supabase (`https://<ref>.supabase.co`) |
| `SUPABASE_ANON_KEY` | Sí | *(vacío)* | Clave pública `anon` o publishable key de Supabase |
| `ENABLE_ADS` | No | `false` | `false` para uso personal sin anuncios; `true` para builds freemium |

---

## 3. Android (App Bundle AAB y APK ofuscado + `FLAG_SECURE`)

### Verificación de `FLAG_SECURE`
La actividad principal `android/app/src/main/kotlin/com/vigilkey/vigilkey/MainActivity.kt` activa `WindowManager.LayoutParams.FLAG_SECURE` en `onCreate` y `onResume`, impidiendo capturas de pantalla, grabación y miniaturas en el selector de aplicaciones recientes.

### Compilar Android App Bundle (`.aab` para Google Play)
```bash
flutter build appbundle --release \
  --obfuscate \
  --split-debug-info=build/symbols/android \
  --dart-define=SUPABASE_URL=https://TU-PROYECTO.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=TU_SUPABASE_ANON_KEY \
  --dart-define=ENABLE_ADS=false
```

### Compilar APK dividido por ABI (distribución directa)
```bash
flutter build apk --release --split-per-abi \
  --obfuscate \
  --split-debug-info=build/symbols/android-apk \
  --dart-define=SUPABASE_URL=https://TU-PROYECTO.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=TU_SUPABASE_ANON_KEY \
  --dart-define=ENABLE_ADS=false
```

> **Nota de firma Android:** Configura `android/key.properties` (ignorado en `.gitignore`) con tu keystore de lanzamiento antes de subir a Google Play. Nunca subas archivos `.jks`, `.keystore` ni `key.properties` al repositorio.

---

## 4. Windows (Ejecutable Desktop ofuscado)

### Requisito previo en Windows
Para compilar plugins nativos en Windows, habilita **Modo de desarrollador** (soporte de enlaces simbólicos) ejecutando en PowerShell:
```powershell
start ms-settings:developers
```
Además, asegúrate de contar con Visual Studio con la carga de trabajo **Desktop development with C++**.

### Compilar release Windows ofuscado (PowerShell)
```powershell
flutter build windows --release `
  --obfuscate `
  --split-debug-info=build/symbols/windows `
  --dart-define=SUPABASE_URL=https://TU-PROYECTO.supabase.co `
  --dart-define=SUPABASE_ANON_KEY=TU_SUPABASE_ANON_KEY `
  --dart-define=ENABLE_ADS=false
```

> **Recomendación de distribución Windows:** Firma el binario `build\windows\x64\runner\Release\vigilkey.exe` y el instalador (MSIX / Inno Setup) con un certificado Authenticode para evitar advertencias de SmartScreen y validar integridad ante manipulación.

---

## 5. macOS (Bundle `.app` ofuscado y firmado)

### Requisitos previos en macOS
- Xcode actualizado y herramientas de línea de comandos (`xcode-select --install`).
- CocoaPods instalado (`pod --version`).
- Certificado **Developer ID Application** (distribución directa) o **Apple Distribution** (Mac App Store) y *notarization* con `notarytool`.

### Compilar release macOS ofuscado
```bash
flutter build macos --release \
  --obfuscate \
  --split-debug-info=build/symbols/macos \
  --dart-define=SUPABASE_URL=https://TU-PROYECTO.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=TU_SUPABASE_ANON_KEY \
  --dart-define=ENABLE_ADS=false
```

---

## 6. Desofuscación de trazas de error (Stack Traces)

Cuando recibas un stack trace ofuscado en producción, usa el archivo de símbolos correspondiente almacenado de forma privada:

```bash
flutter symbolize \
  -i crash_report.txt \
  -d build/symbols/android/app.android-arm64.symbols
```

---

## 7. Checklist Rápido Pre-Release
- [ ] `flutter analyze` finaliza con 0 errores y 0 warnings críticos.
- [ ] `flutter test` aprueba al 100% (cifrado Zero-Knowledge, TOTP RFC 6238, bóveda offline-first, `SecurityGuard` y `AdManager`).
- [ ] `ENABLE_ADS` tiene el valor deseado (`false` para uso personal / `true` para distribución freemium).
- [ ] El binario fue compilado con `--obfuscate --split-debug-info=...`.
- [ ] `build/symbols/` y `.env` NO están incluidos en Git (`git status` limpio).
- [ ] En Android físico se comprobó que las capturas de pantalla quedan bloqueadas (`FLAG_SECURE`).
