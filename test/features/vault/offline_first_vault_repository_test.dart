// ============================================================================
// Archivo: test/features/vault/offline_first_vault_repository_test.dart
// Propósito: Verificar el funcionamiento offline-first y Zero-Knowledge del
// repositorio [OfflineFirstVaultRepository]:
//   - Cifrado AES-256-GCM antes de guardar en caché local y antes de subir.
//   - Disponibilidad total sin internet (lectura, alta y borrado local).
//   - Sincronización automática de altas y borrados pendientes al reconectar.
// ============================================================================

import 'package:flutter_test/flutter_test.dart';
import 'package:vigilkey/core/security/encryption_service.dart';
import 'package:vigilkey/core/security/secure_storage_service.dart';
import 'package:vigilkey/core/totp/totp_service.dart';
import 'package:vigilkey/features/vault/data/models/encrypted_vault_record.dart';
import 'package:vigilkey/features/vault/data/repositories/offline_first_vault_repository.dart';
import 'package:vigilkey/features/vault/domain/entities/vault_item.dart';

/// Almacén seguro en memoria para verificar que la caché local nunca guarda secretos planos.
class _FakeSecureStorage implements SecureStorageRepository {
  final Map<String, String> rawEntries = <String, String>{};
  final Map<String, VaultSecurityMetadata> _meta =
      <String, VaultSecurityMetadata>{};

  @override
  Future<void> saveVaultSecurityMetadata(VaultSecurityMetadata metadata) async {
    _meta[metadata.userId] = metadata;
  }

  @override
  Future<VaultSecurityMetadata?> readVaultSecurityMetadata(
    String userId,
  ) async =>
      _meta[userId];

  @override
  Future<bool> hasVaultSecurityMetadata(String userId) async =>
      _meta.containsKey(userId);

  @override
  Future<void> deleteVaultSecurityMetadata(String userId) async {
    _meta.remove(userId);
  }

  @override
  Future<void> writeValue({required String key, required String value}) async {
    rawEntries[key] = value;
  }

  @override
  Future<String?> readValue(String key) async => rawEntries[key];

  @override
  Future<void> deleteValue(String key) async {
    rawEntries.remove(key);
  }
}

/// Simulador de fuente remota Supabase con interruptor de conectividad (`isOnline`).
class _FakeRemoteDataSource implements VaultRemoteDataSource {
  bool isOnline = false;
  final Map<String, EncryptedVaultRecord> remoteTable =
      <String, EncryptedVaultRecord>{};

  void _ensureOnline() {
    if (!isOnline) {
      throw Exception('Sin conexión a internet simulada');
    }
  }

  @override
  Future<List<EncryptedVaultRecord>> fetchEncryptedItems(String userId) async {
    _ensureOnline();
    return remoteTable.values
        .where((record) => record.userId == userId)
        .toList();
  }

  @override
  Future<void> upsertEncryptedItem(EncryptedVaultRecord record) async {
    _ensureOnline();
    remoteTable[record.id] = record;
  }

  @override
  Future<void> deleteEncryptedItem({
    required String userId,
    required String itemId,
  }) async {
    _ensureOnline();
    remoteTable.remove(itemId);
  }
}

void main() {
  group('OfflineFirstVaultRepository — Cifrado local y sincronización offline-first', () {
    test(
      'guarda y descifra ítems sin internet sin exponer secretos planos y sincroniza al reconectar',
      () async {
        final encryptionService = EncryptionService();
        final storage = _FakeSecureStorage();
        final remote = _FakeRemoteDataSource()..isOnline = false;
        final repository = OfflineFirstVaultRepository(
          encryptionService: encryptionService,
          secureStorage: storage,
          remoteDataSource: remote,
        );

        const userId = 'user-offline-001';
        const sampleSecret = 'JBSWY3DPEHPK3PXP';
        final salt = encryptionService.generateSaltBase64();
        final vaultKey = await encryptionService.deriveKeyFromMasterPassword(
          masterPassword: 'ClaveMaestra#Offline2026',
          saltBase64: salt,
        );

        final now = DateTime.utc(2026, 6, 1, 12, 0, 0);
        final item = VaultItem(
          id: 'item-001',
          userId: userId,
          serviceName: 'GitHub',
          accountLabel: 'dev@vigilkey.local',
          secretBase32: sampleSecret,
          algorithm: TotpAlgorithm.sha256,
          digits: 6,
          periodSeconds: 30,
          createdAt: now,
          updatedAt: now,
        );

        // 1. Alta sin internet: se guarda cifrado localmente como pendiente.
        final addedOffline = await repository.addItem(
          item: item,
          vaultKey: vaultKey,
        );
        expect(addedOffline.isPendingSync, isTrue);
        expect(remote.remoteTable, isEmpty);

        // Verifica que la caché local cifrada JAMÁS contiene la semilla en texto plano.
        final rawLocalCache = storage.rawEntries.values.join('\n');
        expect(rawLocalCache, isNot(contains(sampleSecret)));

        // 2. Carga offline: los ítems se descifran en RAM y se muestran sin internet.
        final loadedOffline = await repository.loadLocalItems(
          userId: userId,
          vaultKey: vaultKey,
        );
        expect(loadedOffline, hasLength(1));
        expect(loadedOffline.first.secretBase32, equals(sampleSecret));
        expect(loadedOffline.first.algorithm, equals(TotpAlgorithm.sha256));

        // 3. Reconexión: sincroniza subiendo el bloque cifrado a Supabase.
        remote.isOnline = true;
        final syncResult = await repository.syncWithRemote(
          userId: userId,
          vaultKey: vaultKey,
        );
        expect(syncResult.syncedWithCloud, isTrue);
        expect(syncResult.pendingCount, equals(0));
        expect(remote.remoteTable.containsKey('item-001'), isTrue);
        expect(
          remote.remoteTable['item-001']!.encryptedBlob,
          isNot(contains(sampleSecret)),
        );

        // 4. Borrado sin internet y propagación al reconectar.
        remote.isOnline = false;
        await repository.deleteItem(
          userId: userId,
          itemId: 'item-001',
          vaultKey: vaultKey,
        );
        final afterOfflineDelete = await repository.loadLocalItems(
          userId: userId,
          vaultKey: vaultKey,
        );
        expect(afterOfflineDelete, isEmpty);

        remote.isOnline = true;
        final afterReconnectSync = await repository.syncWithRemote(
          userId: userId,
          vaultKey: vaultKey,
        );
        expect(afterReconnectSync.syncedWithCloud, isTrue);
        expect(remote.remoteTable, isEmpty);
      },
    );
  });
}
