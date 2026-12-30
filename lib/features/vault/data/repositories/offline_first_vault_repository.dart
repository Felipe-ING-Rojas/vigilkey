// ============================================================================
// Archivo: lib/features/vault/data/repositories/offline_first_vault_repository.dart
// Propósito: Implementar la bóveda offline-first Zero-Knowledge de VigilKey:
//   - Cifra localmente cada secreto TOTP con AES-256-GCM antes de guardarlo
//     en caché local o enviarlo a `public.vault_items` en Supabase.
//   - Permite consultar, generar códigos, agregar y eliminar cuentas sin internet.
//   - Sincroniza automáticamente cambios pendientes cuando vuelve la conexión.
// ============================================================================

import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vigilkey/core/security/encryption_service.dart';
import 'package:vigilkey/core/security/secure_storage_service.dart';
import 'package:vigilkey/core/totp/totp_service.dart';
import 'package:vigilkey/features/vault/data/models/encrypted_vault_record.dart';
import 'package:vigilkey/features/vault/domain/entities/vault_item.dart';
import 'package:vigilkey/features/vault/domain/repositories/vault_repository.dart';

/// Contrato remoto para desacoplar las llamadas a Supabase y facilitar pruebas
/// unitarias del comportamiento offline-first y de reconexión.
abstract class VaultRemoteDataSource {
  /// Descarga todos los registros cifrados del usuario autenticado (protegidos por RLS).
  Future<List<EncryptedVaultRecord>> fetchEncryptedItems(String userId);

  /// Inserta o actualiza un registro ya cifrado en `public.vault_items`.
  Future<void> upsertEncryptedItem(EncryptedVaultRecord record);

  /// Elimina un registro remoto por su identificador respetando RLS.
  Future<void> deleteEncryptedItem({
    required String userId,
    required String itemId,
  });
}

/// Implementación concreta de [VaultRemoteDataSource] usando [SupabaseClient].
class SupabaseVaultRemoteDataSource implements VaultRemoteDataSource {
  /// Crea la fuente de datos remota inyectando el cliente oficial de Supabase.
  const SupabaseVaultRemoteDataSource(this._supabaseClient);

  final SupabaseClient _supabaseClient;

  @override
  Future<List<EncryptedVaultRecord>> fetchEncryptedItems(String userId) async {
    final rows = await _supabaseClient
        .from('vault_items')
        .select(
          'id, user_id, service_name, account_label, encrypted_blob, iv, auth_tag, created_at, updated_at',
        )
        .eq('user_id', userId)
        .order('updated_at', ascending: false);

    return rows
        .map<EncryptedVaultRecord>(
          (dynamic row) =>
              EncryptedVaultRecord.fromMap(Map<String, dynamic>.from(row as Map)),
        )
        .toList();
  }

  @override
  Future<void> upsertEncryptedItem(EncryptedVaultRecord record) async {
    await _supabaseClient.from('vault_items').upsert(record.toSupabaseMap());
  }

  @override
  Future<void> deleteEncryptedItem({
    required String userId,
    required String itemId,
  }) async {
    await _supabaseClient
        .from('vault_items')
        .delete()
        .eq('id', itemId)
        .eq('user_id', userId);
  }
}

/// Repositorio offline-first Zero-Knowledge para la bóveda 2FA de VigilKey.
class OfflineFirstVaultRepository implements VaultRepository {
  /// Inicializa el repositorio con cifrado local, almacén seguro y remoto opcional.
  OfflineFirstVaultRepository({
    required EncryptionService encryptionService,
    required SecureStorageRepository secureStorage,
    VaultRemoteDataSource? remoteDataSource,
  })  : _encryptionService = encryptionService,
        _secureStorage = secureStorage,
        _remoteDataSource = remoteDataSource;

  /// Prefijo de clave en el almacén seguro para la caché cifrada de la bóveda.
  static const String _cacheKeyPrefix = 'vigilkey.vault_cache';

  final EncryptionService _encryptionService;
  final SecureStorageRepository _secureStorage;
  final VaultRemoteDataSource? _remoteDataSource;

  /// Construye la clave aislada por usuario para la caché cifrada local.
  String _cacheKey(String userId) => '$_cacheKeyPrefix.$userId';

  @override
  Future<List<VaultItem>> loadLocalItems({
    required String userId,
    required SecretKey vaultKey,
  }) async {
    final encryptedRecords = await _readLocalEncryptedRecords(userId);
    return _decryptActiveRecords(
      records: encryptedRecords,
      vaultKey: vaultKey,
    );
  }

  @override
  Future<VaultSyncResult> syncWithRemote({
    required String userId,
    required SecretKey vaultKey,
  }) async {
    final localRecords = await _readLocalEncryptedRecords(userId);
    final remote = _remoteDataSource;

    // Si no hay fuente remota configurada, devuelve inmediatamente los ítems locales.
    if (remote == null) {
      final localItems = await _decryptActiveRecords(
        records: localRecords,
        vaultKey: vaultKey,
      );
      return VaultSyncResult(
        items: localItems,
        syncedWithCloud: false,
        pendingCount: _countPending(localRecords),
        warningMessage: 'Modo sin conexión: mostrando bóveda cifrada local.',
      );
    }

    try {
      // 1. Sube primero las operaciones locales pendientes (altas, cambios y borrados).
      final syncedLocalById = <String, EncryptedVaultRecord>{};
      for (final record in localRecords) {
        if (record.isDeletedLocal) {
          await remote.deleteEncryptedItem(
            userId: userId,
            itemId: record.id,
          );
          continue;
        }
        if (record.isPendingSync) {
          await remote.upsertEncryptedItem(record);
          syncedLocalById[record.id] = record.copyWith(isPendingSync: false);
        } else {
          syncedLocalById[record.id] = record;
        }
      }

      // 2. Descarga la vista autorizada más reciente desde Supabase.
      final remoteRecords = await remote.fetchEncryptedItems(userId);
      final mergedById = <String, EncryptedVaultRecord>{};

      for (final remoteRecord in remoteRecords) {
        mergedById[remoteRecord.id] = remoteRecord.copyWith(
          isPendingSync: false,
          isDeletedLocal: false,
        );
      }

      // Conserva la versión más reciente en caso de conflicto por marca temporal.
      for (final localEntry in syncedLocalById.entries) {
        final existingRemote = mergedById[localEntry.key];
        if (existingRemote != null &&
            localEntry.value.updatedAt.isAfter(existingRemote.updatedAt)) {
          mergedById[localEntry.key] = localEntry.value;
        }
      }

      final mergedList = mergedById.values.toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

      // 3. Persiste la caché cifrada actualizada y descifra únicamente en RAM.
      await _writeLocalEncryptedRecords(userId, mergedList);
      final decryptedItems = await _decryptActiveRecords(
        records: mergedList,
        vaultKey: vaultKey,
      );

      return VaultSyncResult(
        items: decryptedItems,
        syncedWithCloud: true,
        pendingCount: 0,
      );
    } catch (_) {
      // Ante fallo de red o timeout, nunca bloquea el acceso local a los códigos 2FA.
      final fallbackItems = await _decryptActiveRecords(
        records: localRecords,
        vaultKey: vaultKey,
      );
      return VaultSyncResult(
        items: fallbackItems,
        syncedWithCloud: false,
        pendingCount: _countPending(localRecords),
        warningMessage:
            'Sin conexión con Supabase. Mostrando códigos locales cifrados.',
      );
    }
  }

  @override
  Future<VaultItem> addItem({
    required VaultItem item,
    required SecretKey vaultKey,
  }) async {
    // 1. Cifra localmente el secreto TOTP vinculándolo criptográficamente al `userId` (AAD).
    final encryptedPayload = await _encryptionService.encryptString(
      plaintext: item.toEncryptedSecretJson(),
      secretKey: vaultKey,
      associatedData: item.userId,
    );

    var encryptedRecord = EncryptedVaultRecord(
      id: item.id,
      userId: item.userId,
      serviceName: item.serviceName.trim(),
      accountLabel: item.accountLabel.trim(),
      encryptedBlob: encryptedPayload.encryptedBlob,
      iv: encryptedPayload.iv,
      authTag: encryptedPayload.authTag,
      createdAt: item.createdAt.toUtc(),
      updatedAt: item.updatedAt.toUtc(),
      isPendingSync: true,
    );

    // 2. Guarda inmediatamente en la caché local cifrada (offline-first).
    final records = await _readLocalEncryptedRecords(item.userId);
    final updatedRecords = <EncryptedVaultRecord>[
      encryptedRecord,
      ...records.where((existing) => existing.id != item.id),
    ];
    await _writeLocalEncryptedRecords(item.userId, updatedRecords);

    // 3. Intenta sincronizar el bloque ya cifrado con Supabase si existe conexión.
    final remote = _remoteDataSource;
    if (remote != null) {
      try {
        await remote.upsertEncryptedItem(encryptedRecord);
        encryptedRecord = encryptedRecord.copyWith(isPendingSync: false);
        final syncedRecords = <EncryptedVaultRecord>[
          encryptedRecord,
          ...records.where((existing) => existing.id != item.id),
        ];
        await _writeLocalEncryptedRecords(item.userId, syncedRecords);
      } catch (_) {
        // Conserva `isPendingSync = true` para subirlo al recuperar internet.
      }
    }

    return item.copyWith(isPendingSync: encryptedRecord.isPendingSync);
  }

  @override
  Future<void> deleteItem({
    required String userId,
    required String itemId,
    required SecretKey vaultKey,
  }) async {
    final records = await _readLocalEncryptedRecords(userId);
    final targetIndex = records.indexWhere((record) => record.id == itemId);
    if (targetIndex < 0) {
      return;
    }

    final remote = _remoteDataSource;
    var deletedRemotely = false;
    if (remote != null) {
      try {
        await remote.deleteEncryptedItem(userId: userId, itemId: itemId);
        deletedRemotely = true;
      } catch (_) {
        // Si no hay red, se registra un borrado lógico pendiente (tombstone).
      }
    }

    final updatedRecords = <EncryptedVaultRecord>[];
    for (final record in records) {
      if (record.id != itemId) {
        updatedRecords.add(record);
        continue;
      }
      if (!deletedRemotely && remote != null) {
        updatedRecords.add(
          record.copyWith(
            isDeletedLocal: true,
            isPendingSync: true,
            updatedAt: DateTime.now().toUtc(),
          ),
        );
      }
    }

    await _writeLocalEncryptedRecords(userId, updatedRecords);
  }

  @override
  Future<void> clearLocalCache(String userId) {
    return _secureStorage.deleteValue(_cacheKey(userId));
  }

  /// Lee y deserializa la lista de registros cifrados desde `SecureStorageRepository`.
  Future<List<EncryptedVaultRecord>> _readLocalEncryptedRecords(
    String userId,
  ) async {
    final raw = await _secureStorage.readValue(_cacheKey(userId));
    if (raw == null || raw.trim().isEmpty) {
      return <EncryptedVaultRecord>[];
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List<dynamic>) {
        return <EncryptedVaultRecord>[];
      }
      return decoded
          .whereType<Map<dynamic, dynamic>>()
          .map(
            (entry) => EncryptedVaultRecord.fromMap(
              Map<String, dynamic>.from(entry),
            ),
          )
          .toList();
    } catch (_) {
      return <EncryptedVaultRecord>[];
    }
  }

  /// Persiste la lista de registros cifrados (nunca secretos planos) en el almacén seguro.
  Future<void> _writeLocalEncryptedRecords(
    String userId,
    List<EncryptedVaultRecord> records,
  ) async {
    final serialized = jsonEncode(
      records.map((record) => record.toLocalCacheMap()).toList(),
    );
    await _secureStorage.writeValue(
      key: _cacheKey(userId),
      value: serialized,
    );
  }

  /// Descifra en memoria únicamente los registros activos (no eliminados).
  Future<List<VaultItem>> _decryptActiveRecords({
    required List<EncryptedVaultRecord> records,
    required SecretKey vaultKey,
  }) async {
    final decryptedItems = <VaultItem>[];

    for (final record in records) {
      if (record.isDeletedLocal) {
        continue;
      }

      // Descifra el payload JSON usando AES-256-GCM y valida el AAD del propietario.
      final secretJson = await _encryptionService.decryptString(
        payload: record.toEncryptedPayload(),
        secretKey: vaultKey,
        associatedData: record.userId,
      );

      final decoded = jsonDecode(secretJson);
      if (decoded is! Map<String, dynamic>) {
        continue;
      }

      decryptedItems.add(
        VaultItem(
          id: record.id,
          userId: record.userId,
          serviceName: record.serviceName,
          accountLabel: record.accountLabel,
          secretBase32: decoded['secret'] as String,
          algorithm: TotpAlgorithm.fromString(decoded['algorithm'] as String?),
          digits: decoded['digits'] as int? ?? TotpService.defaultDigits,
          periodSeconds:
              decoded['period'] as int? ?? TotpService.defaultPeriodSeconds,
          createdAt: record.createdAt,
          updatedAt: record.updatedAt,
          isPendingSync: record.isPendingSync,
        ),
      );
    }

    return decryptedItems;
  }

  /// Cuenta cuántos registros tienen cambios locales esperando conexión.
  int _countPending(List<EncryptedVaultRecord> records) {
    return records.where((record) => record.isPendingSync).length;
  }
}
