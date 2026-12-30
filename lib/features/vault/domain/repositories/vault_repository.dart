// ============================================================================
// Archivo: lib/features/vault/domain/repositories/vault_repository.dart
// Propósito: Definir el contrato de dominio de la bóveda offline-first de
// VigilKey para cargar, agregar, eliminar y sincronizar ítems cifrados.
// ============================================================================

import 'package:cryptography/cryptography.dart';
import 'package:vigilkey/features/vault/domain/entities/vault_item.dart';

/// Resultado consolidado de una operación de sincronización offline-first.
class VaultSyncResult {
  /// Crea un resultado inmutable de sincronización.
  const VaultSyncResult({
    required this.items,
    required this.syncedWithCloud,
    required this.pendingCount,
    this.warningMessage,
  });

  /// Lista actualizada de ítems descifrados únicamente en memoria RAM.
  final List<VaultItem> items;

  /// `true` si la sincronización con Supabase se completó con éxito.
  final bool syncedWithCloud;

  /// Cantidad de ítems aún pendientes de sincronización remota.
  final int pendingCount;

  /// Mensaje informativo opcional si se operó en modo sin conexión.
  final String? warningMessage;
}

/// Contrato abstracto para la persistencia cifrada local y sincronización remota.
abstract class VaultRepository {
  /// Carga y descifra en RAM todos los ítems desde la caché cifrada local,
  /// permitiendo operar al 100% sin conexión a internet.
  Future<List<VaultItem>> loadLocalItems({
    required String userId,
    required SecretKey vaultKey,
  });

  /// Sincroniza la caché cifrada local con Supabase: sube cambios pendientes
  /// cifrados, descarga novedades remotas y devuelve los ítems descifrados en RAM.
  Future<VaultSyncResult> syncWithRemote({
    required String userId,
    required SecretKey vaultKey,
  });

  /// Cifra localmente un nuevo [VaultItem], lo guarda de inmediato en la caché
  /// segura local e intenta sincronizar su bloque cifrado con Supabase.
  Future<VaultItem> addItem({
    required VaultItem item,
    required SecretKey vaultKey,
  });

  /// Elimina un ítem localmente (o registra un marcador de borrado si no hay red)
  /// e intenta propagar el borrado a Supabase.
  Future<void> deleteItem({
    required String userId,
    required String itemId,
    required SecretKey vaultKey,
  });

  /// Borra la caché cifrada local del usuario indicado (útil al limpiar datos locales).
  Future<void> clearLocalCache(String userId);
}
