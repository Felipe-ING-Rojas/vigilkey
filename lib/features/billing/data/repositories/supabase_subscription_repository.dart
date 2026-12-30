// ============================================================================
// Archivo: lib/features/billing/data/repositories/supabase_subscription_repository.dart
// Propósito: Implementar [SubscriptionRepository] leyendo directamente la tabla
// `public.subscriptions` de Supabase protegida con Row Level Security (`SELECT`
// propio), sin confiar en almacenamiento local modificable por el usuario.
// ============================================================================

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vigilkey/features/billing/domain/entities/subscription_status.dart';
import 'package:vigilkey/features/billing/domain/repositories/subscription_repository.dart';

/// Implementación de solo lectura que consulta `public.subscriptions` en Supabase.
class SupabaseSubscriptionRepository implements SubscriptionRepository {
  /// Crea el repositorio inyectando el cliente oficial de Supabase.
  const SupabaseSubscriptionRepository(this._supabaseClient);

  final SupabaseClient _supabaseClient;

  @override
  Future<SubscriptionStatus> fetchServerSubscriptionStatus(
    String userId,
  ) async {
    try {
      // Consulta únicamente columnas permitidas por la política RLS `subscriptions_select_own`.
      final row = await _supabaseClient
          .from('subscriptions')
          .select(
            'user_id, is_ad_free, expires_at, provider_receipt_id, updated_at',
          )
          .eq('user_id', userId)
          .maybeSingle();

      if (row == null) {
        return SubscriptionStatus(
          userId: userId,
          isAdFree: false,
          isVerifiedFromServer: true,
        );
      }

      return SubscriptionStatus(
        userId: row['user_id'] as String? ?? userId,
        isAdFree: row['is_ad_free'] as bool? ?? false,
        isVerifiedFromServer: true,
        expiresAt:
            DateTime.tryParse(row['expires_at'] as String? ?? '')?.toUtc(),
        providerReceiptId: row['provider_receipt_id'] as String?,
        updatedAt:
            DateTime.tryParse(row['updated_at'] as String? ?? '')?.toUtc(),
      );
    } catch (_) {
      // Ante fallo de red, no asume estado premium ni bloquea el acceso a la bóveda.
      return SubscriptionStatus.unverifiedFree(userId);
    }
  }
}
