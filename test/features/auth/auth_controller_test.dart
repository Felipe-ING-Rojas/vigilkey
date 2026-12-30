// ============================================================================
// Archivo: test/features/auth/auth_controller_test.dart
// Propósito: Validar el flujo de estados de [AuthController] (Login, Registro,
// configuración inicial de Contraseña Maestra, desbloqueo, bloqueo y cierre de
// sesión) utilizando un repositorio en memoria sin llamadas de red reales.
// ============================================================================

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vigilkey/core/errors/security_exceptions.dart';
import 'package:vigilkey/core/security/encryption_service.dart';
import 'package:vigilkey/core/security/secure_storage_service.dart';
import 'package:vigilkey/features/auth/domain/entities/auth_user.dart';
import 'package:vigilkey/features/auth/domain/entities/vault_session_state.dart';
import 'package:vigilkey/features/auth/domain/repositories/auth_repository.dart';
import 'package:vigilkey/features/auth/presentation/controllers/auth_controller.dart';

/// Implementación en memoria de [SecureStorageRepository] solo para pruebas.
class _InMemorySecureStorage implements SecureStorageRepository {
  final Map<String, VaultSecurityMetadata> _metadataByUser =
      <String, VaultSecurityMetadata>{};
  final Map<String, String> _values = <String, String>{};

  @override
  Future<void> saveVaultSecurityMetadata(VaultSecurityMetadata metadata) async {
    _metadataByUser[metadata.userId] = metadata;
  }

  @override
  Future<VaultSecurityMetadata?> readVaultSecurityMetadata(
    String userId,
  ) async {
    return _metadataByUser[userId];
  }

  @override
  Future<bool> hasVaultSecurityMetadata(String userId) async {
    return _metadataByUser.containsKey(userId);
  }

  @override
  Future<void> deleteVaultSecurityMetadata(String userId) async {
    _metadataByUser.remove(userId);
  }

  @override
  Future<void> writeValue({required String key, required String value}) async {
    _values[key] = value;
  }

  @override
  Future<String?> readValue(String key) async => _values[key];

  @override
  Future<void> deleteValue(String key) async {
    _values.remove(key);
  }
}

/// Repositorio falso de autenticación que usa el [EncryptionService] real para
/// probar el desbloqueo Zero-Knowledge de punta a punta en memoria.
class _FakeAuthRepository implements AuthRepository {
  _FakeAuthRepository({
    required EncryptionService encryptionService,
    required SecureStorageRepository secureStorage,
    this.requireEmailConfirmationOnSignUp = false,
  })  : _encryptionService = encryptionService,
        _secureStorage = secureStorage;

  final EncryptionService _encryptionService;
  final SecureStorageRepository _secureStorage;

  /// Simula el escenario en que Supabase exige confirmación de correo antes de emitir sesión.
  final bool requireEmailConfirmationOnSignUp;

  AuthUser? _currentUser;
  SecretKey? _activeKey;

  @override
  SecretKey? get activeVaultKey => _activeKey;

  @override
  bool get isVaultUnlocked => _activeKey != null;

  @override
  Future<AuthUser?> getCurrentUser() async => _currentUser;

  @override
  Future<AuthUser> signIn({
    required String email,
    required String password,
  }) async {
    _activeKey = null;
    _currentUser = AuthUser(
      id: 'user-test-001',
      email: email,
      fullName: 'Usuario de Prueba',
      createdAt: DateTime.utc(2026, 1, 1),
    );
    return _currentUser!;
  }

  @override
  Future<AuthUser> signUp({
    required String email,
    required String fullName,
    required String password,
  }) async {
    _activeKey = null;
    final createdUser = AuthUser(
      id: 'user-test-001',
      email: email,
      fullName: fullName,
      createdAt: DateTime.utc(2026, 1, 1),
    );
    // Si hay confirmación diferida de correo, no existe sesión activa todavía.
    _currentUser = requireEmailConfirmationOnSignUp ? null : createdUser;
    return createdUser;
  }

  @override
  Future<void> signOut() async {
    lockVault();
    _currentUser = null;
  }

  @override
  Future<bool> hasMasterPasswordConfigured(String userId) {
    return _secureStorage.hasVaultSecurityMetadata(userId);
  }

  @override
  Future<void> setupMasterPassword({
    required String userId,
    required String masterPassword,
    VaultKdfAlgorithm algorithm = VaultKdfAlgorithm.argon2id,
  }) async {
    final salt = _encryptionService.generateSaltBase64();
    final key = await _encryptionService.deriveKeyFromMasterPassword(
      masterPassword: masterPassword,
      saltBase64: salt,
      algorithm: algorithm,
    );
    final verifier = await _encryptionService.createKeyVerifier(
      secretKey: key,
      userId: userId,
    );
    await _secureStorage.saveVaultSecurityMetadata(
      VaultSecurityMetadata(
        userId: userId,
        saltBase64: salt,
        kdfAlgorithmId: algorithm.storageId,
        encryptedVerifierJson: verifier.toJsonString(),
      ),
    );
    _activeKey = key;
  }

  @override
  Future<void> unlockVault({
    required String userId,
    required String masterPassword,
  }) async {
    final metadata = await _secureStorage.readVaultSecurityMetadata(userId);
    if (metadata == null) {
      throw const SecurityException('Faltan metadatos locales.');
    }
    final key = await _encryptionService.deriveKeyFromMasterPassword(
      masterPassword: masterPassword,
      saltBase64: metadata.saltBase64,
      algorithm: VaultKdfAlgorithm.fromStorageId(metadata.kdfAlgorithmId),
      enforcePasswordStrength: false,
    );
    final valid = await _encryptionService.verifyKeyWithVerifier(
      candidateKey: key,
      verifierPayload:
          EncryptedPayload.fromJsonString(metadata.encryptedVerifierJson),
      userId: userId,
    );
    if (!valid) {
      throw const InvalidMasterPasswordException();
    }
    _activeKey = key;
  }

  @override
  void lockVault() {
    _activeKey = null;
  }
}

void main() {
  group('AuthController — Flujo de Registro, Contraseña Maestra y Desbloqueo', () {
    test(
      'registra usuario, configura Contraseña Maestra, bloquea y rechaza clave incorrecta',
      () async {
        final encryptionService = EncryptionService();
        final storage = _InMemorySecureStorage();
        final repository = _FakeAuthRepository(
          encryptionService: encryptionService,
          secureStorage: storage,
        );
        final controller = AuthController(authRepository: repository);

        // 1. Registro exitoso dirige a configuración de Contraseña Maestra.
        final signedUp = await controller.signUp(
          email: 'prueba@vigilkey.local',
          fullName: 'Ada Lovelace',
          password: 'CuentaPassword123!',
        );
        expect(signedUp, isTrue);
        expect(
          controller.status,
          equals(VaultSessionStatus.needsMasterPasswordSetup),
        );

        // 2. Configura Contraseña Maestra y desbloquea la bóveda en RAM.
        const masterPassword = 'Maestra#ZeroKnowledge!2026';
        final configured = await controller.setupMasterPassword(
          masterPassword: masterPassword,
        );
        expect(configured, isTrue);
        expect(controller.status, equals(VaultSessionStatus.unlocked));
        expect(repository.isVaultUnlocked, isTrue);

        // 3. Al bloquear la bóveda, la clave desaparece de RAM.
        controller.lockVault();
        expect(controller.status, equals(VaultSessionStatus.locked));
        expect(repository.isVaultUnlocked, isFalse);

        // 4. Contraseña Maestra incorrecta mantiene la bóveda bloqueada con error claro.
        final failedUnlock = await controller.unlockVault(
          masterPassword: 'ContrasenaIncorrecta123',
        );
        expect(failedUnlock, isFalse);
        expect(controller.status, equals(VaultSessionStatus.locked));
        expect(controller.errorMessage, isNotNull);

        // 5. Contraseña Maestra correcta vuelve a desbloquear la bóveda.
        final unlockedAgain = await controller.unlockVault(
          masterPassword: masterPassword,
        );
        expect(unlockedAgain, isTrue);
        expect(controller.status, equals(VaultSessionStatus.unlocked));

        // 6. Cierre de sesión limpia la llave en RAM y vuelve a unauthenticated.
        await controller.signOut();
        expect(controller.status, equals(VaultSessionStatus.unauthenticated));
        expect(repository.isVaultUnlocked, isFalse);
      },
    );

    test(
      'limpia currentUser cuando el registro requiere confirmación previa por correo',
      () async {
        final encryptionService = EncryptionService();
        final storage = _InMemorySecureStorage();
        final repository = _FakeAuthRepository(
          encryptionService: encryptionService,
          secureStorage: storage,
          requireEmailConfirmationOnSignUp: true,
        );
        final controller = AuthController(authRepository: repository);

        final signedUp = await controller.signUp(
          email: 'confirmacion@vigilkey.local',
          fullName: 'Grace Hopper',
          password: 'CuentaPassword123!',
        );

        expect(signedUp, isTrue);
        expect(controller.status, equals(VaultSessionStatus.unauthenticated));
        expect(controller.currentUser, isNull);
        expect(controller.infoMessage, isNotNull);
      },
    );
  });
}
