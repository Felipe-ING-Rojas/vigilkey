// ============================================================================
// Archivo: lib/features/vault/data/models/encrypted_vault_record.dart
// Propósito: Modelar la representación cifrada de un elemento de bóveda tanto
// para la tabla `public.vault_items` en Supabase como para la caché cifrada
// offline almacenada en `flutter_secure_storage`.
//
// Regla Zero-Knowledge:
//   Este modelo NUNCA contiene el secreto TOTP en texto plano; únicamente
//   transporta `encryptedBlob`, `iv` y `authTag` producidos por AES-256-GCM.
// ============================================================================

import 'package:vigilkey/core/security/encryption_service.dart';

/// Registro cifrado en reposo y en tránsito correspondiente a `public.vault_items`.
class EncryptedVaultRecord {
  /// Crea un registro cifrado inmutable listo para Supabase o caché local.
  const EncryptedVaultRecord({
    required this.id,
    required this.userId,
    required this.serviceName,
    required this.accountLabel,
    required this.encryptedBlob,
    required this.iv,
    required this.authTag,
    required this.createdAt,
    required this.updatedAt,
    this.isPendingSync = false,
    this.isDeletedLocal = false,
  });

  /// Identificador UUID del ítem (`vault_items.id`).
  final String id;

  /// Identificador UUID del usuario propietario (`vault_items.user_id`).
  final String userId;

  /// Nombre visible del servicio (`vault_items.service_name`).
  final String serviceName;

  /// Etiqueta visible de cuenta (`vault_items.account_label`).
  final String accountLabel;

  /// Ciphertext Base64 generado con AES-256-GCM (`vault_items.encrypted_blob`).
  final String encryptedBlob;

  /// Vector de inicialización / nonce aleatorio de 96 bits en Base64 (`vault_items.iv`).
  final String iv;

  /// Etiqueta de autenticación GCM de 128 bits en Base64 (`vault_items.auth_tag`).
  final String authTag;

  /// Fecha UTC de creación.
  final DateTime createdAt;

  /// Fecha UTC de última modificación.
  final DateTime updatedAt;

  /// Bandera exclusiva de caché local: indica que espera sincronizarse con Supabase.
  final bool isPendingSync;

  /// Bandera exclusiva de caché local (tombstone): indica borrado pendiente en Supabase.
  final bool isDeletedLocal;

  /// Convierte el bloque cifrado al objeto [EncryptedPayload] para descifrado local.
  EncryptedPayload toEncryptedPayload() {
    return EncryptedPayload(
      encryptedBlob: encryptedBlob,
      iv: iv,
      authTag: authTag,
    );
  }

  /// Serializa exclusivamente las columnas válidas de `public.vault_items` en Supabase.
  Map<String, dynamic> toSupabaseMap() {
    return <String, dynamic>{
      'id': id,
      'user_id': userId,
      'service_name': serviceName,
      'account_label': accountLabel,
      'encrypted_blob': encryptedBlob,
      'iv': iv,
      'auth_tag': authTag,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };
  }

  /// Serializa el registro completo incluyendo las banderas de sincronización offline.
  Map<String, dynamic> toLocalCacheMap() {
    return <String, dynamic>{
      ...toSupabaseMap(),
      'is_pending_sync': isPendingSync,
      'is_deleted_local': isDeletedLocal,
    };
  }

  /// Construye un [EncryptedVaultRecord] desde una fila de Supabase o de caché local.
  factory EncryptedVaultRecord.fromMap(Map<String, dynamic> map) {
    return EncryptedVaultRecord(
      id: map['id'] as String,
      userId: map['user_id'] as String,
      serviceName: map['service_name'] as String? ?? 'Cuenta 2FA',
      accountLabel: map['account_label'] as String? ?? '',
      encryptedBlob: map['encrypted_blob'] as String,
      iv: map['iv'] as String,
      authTag: map['auth_tag'] as String,
      createdAt: DateTime.tryParse(map['created_at'] as String? ?? '')?.toUtc() ??
          DateTime.now().toUtc(),
      updatedAt: DateTime.tryParse(map['updated_at'] as String? ?? '')?.toUtc() ??
          DateTime.now().toUtc(),
      isPendingSync: map['is_pending_sync'] as bool? ?? false,
      isDeletedLocal: map['is_deleted_local'] as bool? ?? false,
    );
  }

  /// Devuelve una copia con banderas de sincronización actualizadas.
  EncryptedVaultRecord copyWith({
    bool? isPendingSync,
    bool? isDeletedLocal,
    DateTime? updatedAt,
  }) {
    return EncryptedVaultRecord(
      id: id,
      userId: userId,
      serviceName: serviceName,
      accountLabel: accountLabel,
      encryptedBlob: encryptedBlob,
      iv: iv,
      authTag: authTag,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isPendingSync: isPendingSync ?? this.isPendingSync,
      isDeletedLocal: isDeletedLocal ?? this.isDeletedLocal,
    );
  }
}
