// ============================================================================
// Archivo: lib/features/billing/domain/entities/subscription_status.dart
// Propósito: Modelar el estado de suscripción anual sin anuncios ($1.50/año)
// leído exclusivamente desde la tabla `public.subscriptions` de Supabase.
//
// Regla anti-piratería:
//   El cliente NUNCA debe confiar en un booleano editable localmente para
//   desactivar anuncios. Solo se considera libre de anuncios cuando
//   `isVerifiedFromServer == true`, `isAdFree == true` y `expiresAt` está vigente.
// ============================================================================

/// Estado inmutable de suscripción de un usuario de VigilKey.
class SubscriptionStatus {
  /// Crea una instancia inmutable con los campos provenientes de Supabase.
  const SubscriptionStatus({
    required this.userId,
    required this.isAdFree,
    required this.isVerifiedFromServer,
    this.expiresAt,
    this.providerReceiptId,
    this.updatedAt,
  });

  /// Estado inicial o de respaldo cuando todavía no hay respuesta del servidor.
  factory SubscriptionStatus.unverifiedFree(String userId) {
    return SubscriptionStatus(
      userId: userId,
      isAdFree: false,
      isVerifiedFromServer: false,
    );
  }

  /// Identificador UUID del usuario (`subscriptions.user_id`).
  final String userId;

  /// Bandera leída de `public.subscriptions.is_ad_free`.
  final bool isAdFree;

  /// Indica que el estado fue verificado directamente contra Supabase en esta sesión.
  final bool isVerifiedFromServer;

  /// Fecha UTC de expiración de la suscripción anual (`subscriptions.expires_at`).
  final DateTime? expiresAt;

  /// Referencia del recibo validado por Webhook (Google Play / Stripe / RevenueCat).
  final String? providerReceiptId;

  /// Última fecha UTC de actualización registrada por el Webhook en Supabase.
  final DateTime? updatedAt;

  /// Indica si el usuario goza legítimamente del plan sin anuncios en [now].
  ///
  /// Exige simultáneamente:
  ///   1. Verificación real desde servidor (`isVerifiedFromServer == true`).
  ///   2. Bandera `isAdFree == true` establecida por Webhook/Edge Function.
  ///   3. Vigencia temporal (`expiresAt` nulo o posterior a la hora UTC actual).
  bool isEffectivelyAdFree({DateTime? now}) {
    if (!isVerifiedFromServer || !isAdFree) {
      return false;
    }
    final expiry = expiresAt;
    if (expiry == null) {
      return true;
    }
    final utcNow = (now ?? DateTime.now()).toUtc();
    return expiry.toUtc().isAfter(utcNow);
  }

  /// Indica si existía una suscripción previa que ya venció en la fecha actual.
  bool isExpired({DateTime? now}) {
    final expiry = expiresAt;
    if (!isVerifiedFromServer || !isAdFree || expiry == null) {
      return false;
    }
    final utcNow = (now ?? DateTime.now()).toUtc();
    return !expiry.toUtc().isAfter(utcNow);
  }
}
