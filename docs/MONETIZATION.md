# Arquitectura de Monetización Anti-Piratería — VigilKey (`MONETIZATION.md`)

Este documento define el diseño técnico del modelo freemium de **VigilKey**:
- **Plan Gratuito:** Todas las funciones 2FA, cifrado local Zero-Knowledge y sincronización multiplataforma incluidas, con **un único anuncio ligero solo al abrir la app** (desactivado por defecto mediante `ENABLE_ADS=false` para uso personal).
- **Plan Sin Anuncios (`$1.50 USD / año`):** Elimina el anuncio de apertura en **Windows, Android y macOS** con una sola cuenta de usuario.

---

## 1. Principio Anti-Piratería: Cero Confianza en el Cliente

Un atacante en Android/Windows/macOS puede modificar `SharedPreferences`, bases de datos locales o parchear binarios (Lucky Patcher, Frida, etc.) si el estado premium depende de un booleano local.

Por ello, VigilKey aplica tres defensas en capas:

1. **Fuente única de verdad en servidor (`public.subscriptions`):**
   - La app Flutter consulta `SELECT is_ad_free, expires_at, provider_receipt_id, updated_at FROM public.subscriptions WHERE user_id = auth.uid()`.
   - Nunca escribe ni confía en un booleano local editable para otorgar estado `is_ad_free`.
2. **Escritura bloqueada en PostgreSQL (RLS + `REVOKE`):**
   - En `supabase/schema.sql`, los roles `anon` y `authenticated` tienen revocados `INSERT`, `UPDATE` y `DELETE` sobre `public.subscriptions`.
   - Incluso si un atacante extrae su propio JWT y llama directamente a la REST API de Supabase intentando enviar `{"is_ad_free": true}`, PostgreSQL rechaza la operación con `42501 permission denied`.
3. **Validación por fecha de expiración (`expires_at`):**
   - En el cliente (`SubscriptionStatus.isEffectivelyAdFree`), la suscripción solo se acepta si `isVerifiedFromServer == true && isAdFree == true && expiresAt > nowUtc`.

---

## 2. Flujo End-to-End con Webhooks y Supabase Edge Functions

```text
[App VigilKey (Flutter)]
    │  1. Inicia compra ($1.50/año) enviando `app_user_id = auth.uid()`
    ▼
[Google Play Billing / Stripe Checkout / RevenueCat]
    │  2. Procesa pago y emite evento firmado (Webhook)
    ▼
[Supabase Edge Function: `billing-webhook`]
    │  3. Verifica firma criptográfica del proveedor (HMAC / JWT / Secret Header)
    │  4. Valida idempotencia por `provider_receipt_id` y fecha `expires_at`
    │  5. Ejecuta UPSERT usando `SUPABASE_SERVICE_ROLE_KEY` (solo en servidor)
    ▼
[PostgreSQL: `public.subscriptions`]
    │  6. Cliente refresca con `SELECT` protegido por RLS (`auth.uid() = user_id`)
    ▼
[SubscriptionController + AdManager]
       Desactiva el anuncio de apertura en Windows, Android y macOS
```

---

## 3. Integración Recomendada por Proveedor

### Opción A — RevenueCat (Recomendada para multiplataforma unificada)
Centraliza **Google Play Billing** (Android), **App Store / macOS IAP** y **Stripe** (Windows) en un solo flujo de suscripciones y entrega un único Webhook hacia Supabase:

1. **En la app:** Configurar el SDK con `appUserID = supabase.auth.currentUser.id` (UUID).
2. **En RevenueCat Dashboard → Webhooks:**
   - URL: `https://<PROJECT_REF>.supabase.co/functions/v1/billing-webhook`
   - Cabecera `Authorization: Bearer <REVENUECAT_WEBHOOK_SECRET>` (almacenada como secreto de Edge Function, nunca en el repositorio).
3. **Eventos a procesar en la Edge Function:**
   - `INITIAL_PURCHASE`, `RENEWAL`, `UNCANCELLATION` → `is_ad_free = true`, `expires_at = expiration_at_ms`, `provider_receipt_id = transaction_id`.
   - `EXPIRATION`, `REFUND`, `BILLING_ISSUE` (tras periodo de gracia) → `is_ad_free = false`, `expires_at = now()`.

### Opción B — Google Play Billing Directo (Android)
1. Activar **Real-Time Developer Notifications (RTDN)** mediante Google Cloud Pub/Sub apuntando a la Edge Function.
2. Verificar el token JWT OIDC de Google en la cabecera `Authorization`.
3. Consultar el estado real de la compra contra la **Google Play Developer API** (`purchases.subscriptionsv2.get`) usando una cuenta de servicio de solo lectura en el backend; jamás confiar únicamente en el JSON de compra enviado desde el teléfono.
4. Actualizar `public.subscriptions` con `expiryTime` y `linkedPurchaseToken` / `orderId`.

### Opción C — Stripe Checkout (Windows y Web)
1. Crear una Edge Function `create-checkout-session` autenticada que recibe el JWT del usuario, obtiene `user.id` en servidor y crea una sesión de Stripe con `client_reference_id = user.id` y `metadata.user_id = user.id`.
2. Configurar un Webhook de Stripe escuchando `checkout.session.completed`, `invoice.paid`, `customer.subscription.updated` y `customer.subscription.deleted`.
3. En la Edge Function `billing-webhook`, validar obligatoriamente la firma criptográfica con `stripe.webhooks.constructEventAsync(rawBody, signature, STRIPE_WEBHOOK_SECRET)`.
4. Mapear `status === 'active' || status === 'trialing'` a `is_ad_free = true` y guardar `current_period_end` en `expires_at` junto con `subscription.id` en `provider_receipt_id`.

---

## 4. Reglas de Seguridad para la Edge Function (`billing-webhook`)

- **Nunca desplegar `service_role` en el cliente:** Solo existe en el entorno aislado de la Edge Function (`Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')`).
- **Verificación de firma obligatoria en tiempo constante:** Rechazar inmediatamente con HTTP `401`/`400` cualquier petición sin firma válida.
- **Idempotencia:** Guardar el identificador de transacción (`provider_receipt_id`) para evitar procesar eventos repetidos o fuera de orden (`updated_at` / timestamp de evento).
- **Auditoría sin fugas:** Registrar logs mínimos (`event_type`, `user_id`, `status`) sin imprimir secretos, tokens de compra completos ni datos personales innecesarios.

---

## 5. Política Ética de Anuncios (`AdManager`)

- **Uso personal (`ENABLE_ADS=false`, valor por defecto):** El `AdManager` queda completamente inactivo y nunca solicita ni muestra anuncios.
- **Distribución freemium (`ENABLE_ADS=true`):**
  - Se muestra **únicamente un anuncio ligero al abrir la app** (`tryShowAppOpenAdOnce`), una sola vez por inicio.
  - Nunca se muestran banners invasivos ni intersticiales al copiar códigos 2FA ni al escanear un QR.
  - Si el anuncio falla por falta de conexión, VigilKey continúa de forma transparente e inmediata.
