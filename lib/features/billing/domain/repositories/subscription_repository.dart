// ============================================================================
// Archivo: lib/features/billing/domain/repositories/subscription_repository.dart
// Propósito: Definir el contrato de SOLO LECTURA para consultar el estado real
// de suscripción desde `public.subscriptions` en Supabase.
//
// Diseño anti-piratería:
//   No expone ningún método de escritura porque el cliente tiene revocados
//   INSERT/UPDATE/DELETE en PostgreSQL; únicamente los Webhooks firmados y
//   Edge Functions con `service_role` pueden modificar el estado premium.
// ============================================================================

import 'package:vigilkey/features/billing/domain/entities/subscription_status.dart';

/// Contrato abstracto de lectura del estado de suscripción en el servidor.
abstract class SubscriptionRepository {
  /// Consulta el estado real `is_ad_free` en `public.subscriptions` para [userId].
  Future<SubscriptionStatus> fetchServerSubscriptionStatus(String userId);
}
