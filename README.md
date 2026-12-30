# VigilKey — Autenticador 2FA Zero-Knowledge Multiplataforma

> **Tu bóveda 2FA (TOTP RFC 6238) en Windows, Android y macOS: cifrada localmente de extremo a extremo, lista sin conexión y sincronizada de forma opaca sobre Supabase.**

[![Flutter](https://img.shields.io/badge/Flutter-%3E%3D3.27-02569B?logo=flutter&logoColor=white)](https://flutter.dev/)
[![Dart](https://img.shields.io/badge/Dart-%3E%3D3.6-0175C2?logo=dart&logoColor=white)](https://dart.dev/)
[![RFC 6238](https://img.shields.io/badge/TOTP-RFC%206238-10B981)](https://datatracker.ietf.org/doc/html/rfc6238)
[![Zero-Knowledge](https://img.shields.io/badge/Cifrado-Argon2id%20%2B%20AES--256--GCM-10B981)](#arquitectura-zero-knowledge)
[![Supabase RLS](https://img.shields.io/badge/Backend-Supabase%20RLS-3ECF8E?logo=supabase&logoColor=white)](https://supabase.com/)

---

## ¿Qué es VigilKey y por qué existe?

**VigilKey** es un autenticador de doble factor (**2FA / TOTP RFC 6238**) híbrido y multiplataforma escrito en **Flutter (Dart)** para **Windows, Android y macOS**.

### Propuesta de valor
- **Privacidad Zero-Knowledge real:** Tu **Contraseña Maestra** nunca abandona tu dispositivo. Todas las semillas TOTP se cifran localmente con **AES-256-GCM** usando una clave de 256 bits derivada en RAM con **Argon2id** (o fallback controlado **PBKDF2-HMAC-SHA256 con 210,000 iteraciones**). Supabase jamás ve tus secretos en texto plano.
- **Offline-First por diseño:** Tus códigos 2FA se generan y muestran de forma instantánea aunque no tengas internet. Las altas y borrados se guardan cifrados en el almacén seguro del sistema operativo y se sincronizan automáticamente al recuperar conexión.
- **Experiencia nativa multiplataforma (sin depender de la cámara en escritorio):**
  - **Android:** 1 columna adaptable, cámara QR nativa y protección visual `FLAG_SECURE` contra capturas.
  - **Windows y macOS:** Grilla responsiva de 2 a 3 columnas, importación de códigos QR desde **archivo de imagen / captura de pantalla** y pegado directo con **`Ctrl+V` / `Cmd+V`** desde el portapapeles.
- **Modelo transparente y ético:**
  - **Uso personal (`ENABLE_ADS=false` por defecto):** Totalmente libre de anuncios.
  - **Distribución freemium (`ENABLE_ADS=true`):** Como máximo un único anuncio ligero al abrir la app (nunca interrumpe tus códigos), eliminable en todas tus plataformas por **`$1.50 USD/año`** con validación anti-piratería exclusiva en servidor.

---

## Arquitectura Zero-Knowledge

VigilKey separa estrictamente la **identidad de cuenta** (autenticada en Supabase Auth) de la **llave criptográfica de la bóveda** (derivada localmente desde la Contraseña Maestra). Ningún secreto TOTP toca el disco ni la red en texto plano.

```mermaid
flowchart LR
    U["Usuario (Windows / Android / macOS)"] -->|"1. Contraseña Maestra (solo en RAM)"| KDF["KDF Local: Argon2id 64 MiB / PBKDF2 210k"]
    KDF -->|"Clave AES-256 (32 bytes en RAM)"| AES["AES-256-GCM + Nonce 96 bits + AAD user_id"]
    QR["QR Cámara / Imagen / Ctrl+V / Manual"] -->|"otpauth://totp/... (secret Base32)"| AES
    AES -->|"encrypted_blob + iv + auth_tag"| CACHE["Almacén Seguro Local (Credential Manager / Keystore / Keychain)"]
    AES -->|"Solo bloques cifrados opacos (HTTPS)"| SB["Supabase PostgreSQL (public.vault_items + RLS estricto)"]
    SB -->|"SELECT propio auth.uid() = user_id"| AES
    AES -->|"Descifrado solo en RAM"| TOTP["Motor TOTP RFC 6238 (SHA-1 / SHA-256 / SHA-512)"]
    TOTP -->|"Código 6/8 dígitos + ciclo 30s"| UI["Dashboard Dark Mode Adaptable"]
```

### Capas de seguridad implementadas
1. **Cifrado autenticado (`lib/core/security/encryption_service.dart`):**
   - Derivación de clave con **Argon2id** (`64 MiB`, 3 iteraciones, paralelismo 1) o **PBKDF2-HMAC-SHA256** (`210,000` iteraciones; rechaza `<= 100,000`).
   - Cifrado **AES-256-GCM** con IV/nonce aleatorio único de 96 bits (`Random.secure()`), etiqueta de autenticación `auth_tag` de 128 bits y datos asociados autenticados (**AAD = `user_id`**).
   - Verificador Zero-Knowledge cifrado (`key_verifier_json`) para comprobar la Contraseña Maestra entre múltiples dispositivos sin almacenarla ni enviarla al servidor.
   - Limpieza activa de bytes en memoria (`SecretKeyData.destroy()`) al bloquear la bóveda o cerrar sesión.
2. **Almacenamiento nativo seguro (`lib/core/security/secure_storage_service.dart`):**
   - **Windows:** Windows Credential Manager / DPAPI.
   - **Android:** Android Keystore.
   - **macOS:** macOS Keychain (`KeychainAccessibility.first_unlock`).
3. **Endurecimiento del cliente:**
   - **Android `FLAG_SECURE`** en [MainActivity.kt](android/app/src/main/kotlin/com/vigilkey/vigilkey/MainActivity.kt) y `android:allowBackup="false"` en [AndroidManifest.xml](android/app/src/main/AndroidManifest.xml).
   - **`SecurityGuard`** en [security_guard.dart](lib/core/security/security_guard.dart): advertencia no bloqueante de root/jailbreak en móvil y bloqueo automático por inactividad configurable (**1, 5 o 15 minutos**).
   - **Anti-piratería freemium:** `public.subscriptions` es **solo lectura (`SELECT`)** para el cliente (`REVOKE INSERT, UPDATE, DELETE`); únicamente Webhooks firmados / Edge Functions con `service_role` pueden activar o renovar planes (ver [docs/MONETIZATION.md](docs/MONETIZATION.md)).

---

## Paleta Oficial (Dark Mode Nativo)

| Uso | Nombre Oficial | Color Hex |
| :--- | :--- | :--- |
| Fondo principal | **Deep Obsidian** | `#0B0F19` |
| Tarjetas / Superficies | **Slate Vault** | `#131B2E` |
| Primario / Código seguro (`>= 7s`) | **Cyber Emerald** | `#10B981` |
| Alerta (`< 7s` y `>= 3s`) | **Amber Pulse** | `#F59E0B` |
| Crítico (`< 3s`) / Errores | **Crimson Expire** | `#EF4444` |
| Texto principal / secundario | **Ice White / Muted Slate** | `#F8FAFC` / `#94A3B8` |
| Acento Premium (`Sin anuncios · $1.50/año`) | **Gold Shield** | `#FBBF24` |

---

## Estructura del Proyecto (Clean Architecture por Features)

```text
vigilkey/
├── .agents/                         # Roles especializados y compuerta QA obligatoria
│   ├── architect_agent.md
│   ├── security_supabase_agent.md
│   ├── flutter_ui_agent.md
│   └── qa_auditor_agent.md
├── android/                         # Runner Android con FLAG_SECURE y allowBackup=false
├── windows/                         # Runner Windows Desktop
├── macos/                           # Runner macOS Desktop
├── docs/
│   ├── BUILD_SECURE.md              # Guía detallada de compilación ofuscada multiplataforma
│   └── MONETIZATION.md              # Flujo anti-piratería por Webhooks (Play / Stripe / RevenueCat)
├── supabase/
│   └── schema.sql                   # Tablas profiles, vault_items y subscriptions + RLS estricto
├── lib/
│   ├── main.dart                    # Punto de entrada raíz (Supabase, tema, SecurityGuard, Billing)
│   ├── core/
│   │   ├── config/env_config.dart   # Variables --dart-define (SUPABASE_URL, SUPABASE_ANON_KEY, ENABLE_ADS)
│   │   ├── errors/                  # Excepciones tipadas de seguridad y autenticación
│   │   ├── security/                # encryption_service.dart, secure_storage_service.dart, security_guard.dart
│   │   ├── theme/vigilkey_theme.dart# Paleta oficial Dark Mode VigilKey
│   │   └── totp/totp_service.dart   # Motor TOTP RFC 6238, Base32 y parser otpauth://
│   └── features/
│       ├── auth/                    # Login, Registro y desbloqueo Zero-Knowledge con Contraseña Maestra
│       ├── vault/                   # Bóveda cifrada offline-first y Dashboard adaptable (1 / 2–3 columnas)
│       ├── scanner/                 # Menú "Agregar Cuenta (+)" (cámara, imagen, Ctrl+V/Cmd+V y manual)
│       ├── billing/                 # AdManager (ENABLE_ADS=false) y SubscriptionScreen conectada a Supabase
│       └── settings/                # Reservado para ajustes avanzados de seguridad y respaldos
├── test/                            # Suite de pruebas unitarias (Cifrado, TOTP RFC 6238, Vault, QR, Guard, Billing)
├── QA_FINAL_REPORT.md               # Reporte de auditoría global final de qa_auditor_agent
├── .env.example                     # Plantilla segura de variables de entorno
└── pubspec.yaml                     # Dependencias Flutter/Dart
```

---

## Guía Paso a Paso: Configurar Supabase

### Paso 1. Crear proyecto en Supabase
1. Inicia sesión en [Supabase Dashboard](https://supabase.com/dashboard) y crea un nuevo proyecto.
2. En **Project Settings → API**, localiza:
   - **Project URL** (`https://<tu-proyecto>.supabase.co`)
   - **Publishable / `anon` key** (clave pública del cliente)
   > **Importante:** Nunca copies ni incluyas la clave `service_role` en tu archivo `.env` local del cliente Flutter ni en el repositorio.

### Paso 2. Aplicar el esquema SQL (`supabase/schema.sql`)
1. Abre **SQL Editor** en tu proyecto Supabase.
2. Copia y ejecuta íntegramente el contenido de [supabase/schema.sql](supabase/schema.sql).
3. Este script crea automáticamente:
   - `public.profiles` (perfil mínimo + metadatos KDF públicos `kdf_salt`, `kdf_algorithm` y `key_verifier_json`).
   - `public.vault_items` (ítems cifrados `encrypted_blob`, `iv`, `auth_tag` con índice por `user_id` y trigger `updated_at`).
   - `public.subscriptions` (estado `is_ad_free` de **solo lectura** para clientes; escritura exclusiva vía Webhook/Edge Function).
   - Políticas **Row Level Security (RLS)** estrictas (`TO authenticated`, `(select auth.uid()) = user_id`), revocación total de `anon` y trigger automático `private.handle_new_auth_user()` en esquema privado.

### Paso 3. Verificar autenticación y políticas
1. En **Authentication → Providers**, confirma que **Email** esté habilitado.
2. En **Database → Tables**, comprueba que las tres tablas (`profiles`, `vault_items`, `subscriptions`) muestran el distintivo **RLS Enabled**.

### Paso 4. Configurar `.env` (ignorado por Git)
1. Copia la plantilla segura desde la raíz del proyecto:
   ```bash
   cp .env.example .env
   ```
   *(En PowerShell: `Copy-Item .env.example .env`)*
2. Completa `.env` con tus valores reales:
   ```dotenv
   SUPABASE_URL=https://TU-PROYECTO.supabase.co
   SUPABASE_ANON_KEY=TU_PUBLISHABLE_O_ANON_KEY
   ENABLE_ADS=false
   ```
3. Verifica que `.env` esté ignorado por Git (ya configurado en [.gitignore](.gitignore)).

---

## Instalación y Compilación (Windows, Android y macOS)

### Requisitos previos
- **Flutter SDK** `>= 3.27` y **Dart SDK** `>= 3.6`.
- Instala dependencias y verifica análisis/pruebas:
  ```bash
  flutter pub get
  flutter analyze
  flutter test
  ```

### Ejecución en desarrollo
Puedes inyectar las variables directamente con `--dart-define` o usando `--dart-define-from-file=.env`:
```bash
flutter run -d windows --dart-define-from-file=.env
flutter run -d android --dart-define-from-file=.env
flutter run -d macos --dart-define-from-file=.env
```

### Compilación de producción ofuscada (Release)
Consulta la guía completa de firmas, desofuscación y checklist en [docs/BUILD_SECURE.md](docs/BUILD_SECURE.md).

#### Windows
> Requisito: Visual Studio con *Desktop development with C++* y **Modo de desarrollador** activo (`start ms-settings:developers`).
```powershell
flutter build windows --release `
  --obfuscate `
  --split-debug-info=build/symbols/windows `
  --dart-define-from-file=.env
```

#### Android (App Bundle `.aab` con `FLAG_SECURE`)
> Requisito: Android Studio / Android SDK + JDK 17 y `android/key.properties` fuera de Git.
```bash
flutter build appbundle --release \
  --obfuscate \
  --split-debug-info=build/symbols/android \
  --dart-define-from-file=.env
```

#### macOS (Bundle `.app`)
> Requisito: Xcode, CocoaPods y certificado de firma / notarization de Apple.
```bash
flutter build macos --release \
  --obfuscate \
  --split-debug-info=build/symbols/macos \
  --dart-define-from-file=.env
```

---

## Calidad, Documentación y Flujo de Agentes

- **Regla Global:** Todo el código fuente de VigilKey (`.dart`, `.sql`, `.kt`) está estrictamente comentado en español explicando archivos, clases, métodos y bloques lógicos clave.
- **Compuerta QA Obligatoria:** Ninguna fase se aprueba sin la auditoría formal de [.agents/qa_auditor_agent.md](.agents/qa_auditor_agent.md). Consulta el reporte global en [QA_FINAL_REPORT.md](QA_FINAL_REPORT.md).

---

## Estado Actual y Hoja de Ruta

### Completado
- [x] **Fase 0:** Definición de los 4 agentes en `.agents/` y arquitectura limpia por features.
- [x] **Fase 1:** Esquema SQL en Supabase (`profiles`, `vault_items`, `subscriptions`) con RLS estricto, cifrado Zero-Knowledge (`Argon2id`/`PBKDF2 >100k` + `AES-256-GCM`), almacenamiento seguro multiplataforma y módulo `auth`.
- [x] **Fase 2:** Motor TOTP RFC 6238 (18 vectores oficiales verificados), bóveda offline-first, Dashboard adaptable (1 / 2–3 columnas) y escáner QR multiplataforma (cámara, imagen/captura, `Ctrl+V`/`Cmd+V` y manual).
- [x] **Fase 3:** Endurecimiento (`FLAG_SECURE`, `SecurityGuard` con bloqueo 1/5/15 min y advertencia root/jailbreak, `docs/BUILD_SECURE.md`), preparación freemium (`AdManager` con `ENABLE_ADS=false`, pantalla de suscripción verificada en Supabase, `docs/MONETIZATION.md`) y punto de entrada `lib/main.dart`.
- [x] **Fase 4:** Documentación profesional para GitHub, auditoría global QA y `QA_FINAL_REPORT.md`.

### Futuras mejoras (Hoja de Ruta)
- [ ] **Backup cifrado portable (`.enc`):** Exportación e importación de copias de seguridad locales cifradas con Argon2id + AES-256-GCM en archivos `.vigilkey.enc`.
- [ ] **Bandeja del sistema en escritorio (System Tray):** Minimizar VigilKey a la barra de sistema en Windows y macOS con acceso rápido a tus códigos favoritos.
- [ ] **Atajo global de teclado:** Invocar una ventana compacta flotante de búsqueda y copiado 2FA desde cualquier aplicación del escritorio (ej. `Ctrl+Shift+V` / `Cmd+Shift+V`).
- [ ] **Soporte para iOS:** Extender el runner Apple a iPhone/iPad con Face ID / Touch ID y Apple Keychain.
- [ ] **Lanzamiento público comercial:** Despliegue de la Edge Function `billing-webhook` (Google Play Billing / Stripe / RevenueCat), integración del SDK real de anuncio ligero de apertura para builds con `ENABLE_ADS=true`, firma de tiendas y auditoría en dispositivos físicos.
