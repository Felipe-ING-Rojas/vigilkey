// ============================================================================
// Archivo: lib/features/auth/data/repositories/supabase_auth_repository.dart
// Propósito: Implementar [AuthRepository] integrando Supabase Auth (para
// identidad y sincronización con RLS) con [EncryptionService] y
// [SecureStorageRepository] para el desbloqueo local Zero-Knowledge.
//
// Regla Zero-Knowledge aplicada:
//   - La contraseña de inicio de sesión autentica la cuenta en Supabase.
//   - La Contraseña Maestra de la bóveda es independiente, NUNCA sale del
//     dispositivo y solo deriva en RAM la llave AES-256 usada para descifrar
//     los secretos TOTP.
// ============================================================================

import 'package:cryptography/cryptography.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthUser;
import 'package:vigilkey/core/errors/auth_exceptions.dart';
import 'package:vigilkey/core/errors/security_exceptions.dart';
import 'package:vigilkey/core/security/encryption_service.dart';
import 'package:vigilkey/core/security/secure_storage_service.dart';
import 'package:vigilkey/features/auth/domain/entities/auth_user.dart';
import 'package:vigilkey/features/auth/domain/repositories/auth_repository.dart';

/// Implementación concreta de [AuthRepository] respaldada por Supabase y cifrado local.
class SupabaseAuthRepository implements AuthRepository {
  /// Crea el repositorio inyectando cliente Supabase, servicio de cifrado y almacén seguro.
  SupabaseAuthRepository({
    required SupabaseClient supabaseClient,
    required EncryptionService encryptionService,
    required SecureStorageRepository secureStorage,
  })  : _supabaseClient = supabaseClient,
        _encryptionService = encryptionService,
        _secureStorage = secureStorage;

  final SupabaseClient _supabaseClient;
  final EncryptionService _encryptionService;
  final SecureStorageRepository _secureStorage;

  /// Clave derivada AES-256 mantenida exclusivamente en memoria volátil (RAM).
  SecretKey? _activeVaultKey;

  @override
  SecretKey? get activeVaultKey => _activeVaultKey;

  @override
  bool get isVaultUnlocked => _activeVaultKey != null;

  @override
  Future<AuthUser?> getCurrentUser() async {
    final user = _supabaseClient.auth.currentUser;
    if (user == null) {
      return null;
    }
    return _loadUserProfile(user);
  }

  @override
  Future<AuthUser> signIn({
    required String email,
    required String password,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    if (normalizedEmail.isEmpty || password.isEmpty) {
      throw const AuthFailureException(
        'Debes ingresar tu correo electrónico y contraseña.',
        code: 'invalid_input',
      );
    }

    try {
      // Autentica la identidad contra Supabase Auth sin enviar la Contraseña Maestra.
      final response = await _supabaseClient.auth.signInWithPassword(
        email: normalizedEmail,
        password: password,
      );

      final user = response.user;
      if (user == null) {
        throw const AuthFailureException(
          'No se pudo obtener la información de la cuenta tras iniciar sesión.',
          code: 'missing_user',
        );
      }

      // Al iniciar sesión, la bóveda siempre comienza bloqueada hasta verificar la Contraseña Maestra.
      lockVault();
      return await _loadUserProfile(user);
    } on AuthException catch (error) {
      throw AuthFailureException(
        _mapSupabaseAuthError(error.message),
        code: error.statusCode,
        cause: error,
      );
    } on AuthFailureException {
      rethrow;
    } catch (error) {
      throw AuthFailureException(
        'Ocurrió un error inesperado al iniciar sesión.',
        cause: error,
      );
    }
  }

  @override
  Future<AuthUser> signUp({
    required String email,
    required String fullName,
    required String password,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    final normalizedName = fullName.trim();

    // Valida los datos básicos antes de realizar la petición de registro.
    if (normalizedEmail.isEmpty || !normalizedEmail.contains('@')) {
      throw const AuthFailureException(
        'Ingresa un correo electrónico válido.',
        code: 'invalid_email',
      );
    }
    if (normalizedName.length < 2) {
      throw const AuthFailureException(
        'Ingresa tu nombre completo (al menos 2 caracteres).',
        code: 'invalid_full_name',
      );
    }
    if (password.length < 8) {
      throw const AuthFailureException(
        'La contraseña de cuenta debe tener al menos 8 caracteres.',
        code: 'weak_password',
      );
    }

    try {
      // Envía únicamente los datos de identidad (correo, nombre y contraseña de cuenta).
      final response = await _supabaseClient.auth.signUp(
        email: normalizedEmail,
        password: password,
        data: <String, dynamic>{
          'full_name': normalizedName,
        },
      );

      final user = response.user;
      if (user == null) {
        throw const AuthFailureException(
          'No se pudo completar el registro de la cuenta.',
          code: 'signup_failed',
        );
      }

      // Si el proyecto tiene sesión inmediata activa (sin confirmación diferida),
      // garantiza que la fila en `profiles` tenga el nombre completo actualizado.
      if (response.session != null) {
        await _supabaseClient.from('profiles').upsert(<String, dynamic>{
          'id': user.id,
          'email': normalizedEmail,
          'full_name': normalizedName,
        });
      }

      lockVault();
      return AuthUser(
        id: user.id,
        email: normalizedEmail,
        fullName: normalizedName,
        createdAt: DateTime.tryParse(user.createdAt) ?? DateTime.now().toUtc(),
      );
    } on AuthException catch (error) {
      throw AuthFailureException(
        _mapSupabaseAuthError(error.message),
        code: error.statusCode,
        cause: error,
      );
    } on AuthFailureException {
      rethrow;
    } catch (error) {
      throw AuthFailureException(
        'No fue posible registrar la cuenta en este momento.',
        cause: error,
      );
    }
  }

  @override
  Future<void> signOut() async {
    // Limpia primero cualquier llave derivada en RAM antes de cerrar la sesión remota.
    lockVault();
    try {
      await _supabaseClient.auth.signOut();
    } on AuthException catch (error) {
      throw AuthFailureException(
        'No se pudo cerrar sesión correctamente.',
        code: error.statusCode,
        cause: error,
      );
    }
  }

  @override
  Future<bool> hasMasterPasswordConfigured(String userId) async {
    // 1. Revisa primero el almacén seguro del dispositivo actual.
    final hasLocal = await _secureStorage.hasVaultSecurityMetadata(userId);
    if (hasLocal) {
      return true;
    }

    // 2. En un segundo dispositivo, hidrata la sal pública y el verificador
    //    cifrado opaco desde `profiles` para validar la misma Contraseña Maestra.
    final remoteInfo = await _tryReadRemoteKdfInfo(userId);
    if (remoteInfo != null && remoteInfo.keyVerifierJson != null) {
      await _secureStorage.saveVaultSecurityMetadata(
        VaultSecurityMetadata(
          userId: userId,
          saltBase64: remoteInfo.saltBase64,
          kdfAlgorithmId: remoteInfo.algorithm.storageId,
          encryptedVerifierJson: remoteInfo.keyVerifierJson!,
        ),
      );
      return true;
    }

    return false;
  }

  @override
  Future<void> setupMasterPassword({
    required String userId,
    required String masterPassword,
    VaultKdfAlgorithm algorithm = VaultKdfAlgorithm.argon2id,
  }) async {
    // 1. Valida fortaleza mínima de la Contraseña Maestra localmente.
    _encryptionService.validateMasterPassword(masterPassword);

    // 2. Impide sobreescribir silenciosamente una bóveda ya configurada en otro dispositivo.
    final remoteKdfInfo = await _tryReadRemoteKdfInfo(userId);
    if (remoteKdfInfo != null && remoteKdfInfo.keyVerifierJson != null) {
      await _secureStorage.saveVaultSecurityMetadata(
        VaultSecurityMetadata(
          userId: userId,
          saltBase64: remoteKdfInfo.saltBase64,
          kdfAlgorithmId: remoteKdfInfo.algorithm.storageId,
          encryptedVerifierJson: remoteKdfInfo.keyVerifierJson!,
        ),
      );
      // Valida directamente contra el verificador remoto existente en vez de crear otro.
      await unlockVault(userId: userId, masterPassword: masterPassword);
      return;
    }

    final saltBase64 =
        remoteKdfInfo?.saltBase64 ?? _encryptionService.generateSaltBase64();
    final effectiveAlgorithm = remoteKdfInfo?.algorithm ?? algorithm;

    // 3. Deriva la llave AES-256 localmente sin enviar jamás la Contraseña Maestra.
    final derivedKey = await _encryptionService.deriveKeyFromMasterPassword(
      masterPassword: masterPassword,
      saltBase64: saltBase64,
      algorithm: effectiveAlgorithm,
    );

    // 4. Crea el verificador cifrado con AES-256-GCM y guarda metadatos locales seguros.
    final verifier = await _encryptionService.createKeyVerifier(
      secretKey: derivedKey,
      userId: userId,
    );
    final verifierJson = verifier.toJsonString();

    await _secureStorage.saveVaultSecurityMetadata(
      VaultSecurityMetadata(
        userId: userId,
        saltBase64: saltBase64,
        kdfAlgorithmId: effectiveAlgorithm.storageId,
        encryptedVerifierJson: verifierJson,
      ),
    );

    // 5. Sincroniza solo sal pública, algoritmo y verificador cifrado opaco a `profiles`.
    await _trySyncPublicKdfMetadata(
      userId: userId,
      saltBase64: saltBase64,
      algorithm: effectiveAlgorithm,
      keyVerifierJson: verifierJson,
    );

    // 6. Deja la bóveda desbloqueada manteniendo la llave derivada solo en RAM.
    _activeVaultKey = derivedKey;
  }

  @override
  Future<void> unlockVault({
    required String userId,
    required String masterPassword,
  }) async {
    final metadata = await _secureStorage.readVaultSecurityMetadata(userId);
    if (metadata == null) {
      throw const SecurityException(
        'No se encontró configuración local de Contraseña Maestra para esta cuenta.',
      );
    }

    final algorithm = VaultKdfAlgorithm.fromStorageId(metadata.kdfAlgorithmId);
    final verifierPayload =
        EncryptedPayload.fromJsonString(metadata.encryptedVerifierJson);

    // Deriva la llave candidata 100% en local y comprueba el verificador AES-256-GCM.
    final candidateKey = await _encryptionService.deriveKeyFromMasterPassword(
      masterPassword: masterPassword,
      saltBase64: metadata.saltBase64,
      algorithm: algorithm,
      enforcePasswordStrength: false,
    );

    final isValid = await _encryptionService.verifyKeyWithVerifier(
      candidateKey: candidateKey,
      verifierPayload: verifierPayload,
      userId: userId,
    );

    if (!isValid) {
      // Limpia la llave candidata rechazada si reside en memoria administrada.
      if (candidateKey is SecretKeyData && !candidateKey.isDestroyed) {
        candidateKey.destroy();
      }
      throw const InvalidMasterPasswordException();
    }

    _activeVaultKey = candidateKey;
  }

  @override
  void lockVault() {
    // Sobreescribe los bytes en memoria cuando es `SecretKeyData` y limpia la referencia.
    final currentKey = _activeVaultKey;
    if (currentKey is SecretKeyData && !currentKey.isDestroyed) {
      currentKey.destroy();
    }
    _activeVaultKey = null;
  }

  /// Carga el perfil del usuario desde `public.profiles` con respaldo en los
  /// metadatos básicos del objeto [User] de Supabase Auth.
  Future<AuthUser> _loadUserProfile(User user) async {
    try {
      final row = await _supabaseClient
          .from('profiles')
          .select('id, email, full_name, created_at')
          .eq('id', user.id)
          .maybeSingle();

      if (row != null) {
        return AuthUser(
          id: row['id'] as String? ?? user.id,
          email: row['email'] as String? ?? user.email ?? '',
          fullName: row['full_name'] as String? ?? '',
          createdAt: DateTime.tryParse(row['created_at'] as String? ?? '') ??
              DateTime.tryParse(user.createdAt) ??
              DateTime.now().toUtc(),
        );
      }
    } catch (_) {
      // Si hay fallo de red temporal, usa los datos básicos ya presentes en sesión.
    }

    final metadataName = user.userMetadata?['full_name'];
    return AuthUser(
      id: user.id,
      email: user.email ?? '',
      fullName: metadataName is String ? metadataName : '',
      createdAt: DateTime.tryParse(user.createdAt) ?? DateTime.now().toUtc(),
    );
  }

  /// Consulta de forma segura si `public.profiles` ya posee metadatos KDF y verificador.
  Future<_RemoteKdfInfo?> _tryReadRemoteKdfInfo(String userId) async {
    try {
      final row = await _supabaseClient
          .from('profiles')
          .select('kdf_salt, kdf_algorithm, key_verifier_json')
          .eq('id', userId)
          .maybeSingle();

      final salt = row?['kdf_salt'];
      final algoRaw = row?['kdf_algorithm'];
      final verifierRaw = row?['key_verifier_json'];
      if (salt is String && salt.isNotEmpty) {
        final algorithm = algoRaw is String && algoRaw.isNotEmpty
            ? VaultKdfAlgorithm.fromStorageId(algoRaw)
            : VaultKdfAlgorithm.argon2id;
        return _RemoteKdfInfo(
          saltBase64: salt,
          algorithm: algorithm,
          keyVerifierJson:
              verifierRaw is String && verifierRaw.isNotEmpty ? verifierRaw : null,
        );
      }
      return null;
    } catch (_) {
      // Permite continuar offline-first si Supabase no responde momentáneamente.
      return null;
    }
  }

  /// Persiste la sal KDF pública y el verificador cifrado en `public.profiles`.
  Future<void> _trySyncPublicKdfMetadata({
    required String userId,
    required String saltBase64,
    required VaultKdfAlgorithm algorithm,
    required String keyVerifierJson,
  }) async {
    try {
      await _supabaseClient.from('profiles').update(<String, dynamic>{
        'kdf_salt': saltBase64,
        'kdf_algorithm': algorithm.storageId,
        'key_verifier_json': keyVerifierJson,
      }).eq('id', userId);
    } catch (_) {
      // El fallo de sincronización no impide operar localmente; se reintentará luego.
    }
  }

  /// Traduce mensajes comunes de Supabase Auth a respuestas claras en español.
  String _mapSupabaseAuthError(String rawMessage) {
    final normalized = rawMessage.toLowerCase();
    if (normalized.contains('invalid login credentials')) {
      return 'Correo electrónico o contraseña incorrectos.';
    }
    if (normalized.contains('email not confirmed')) {
      return 'Debes confirmar tu correo electrónico antes de iniciar sesión.';
    }
    if (normalized.contains('user already registered')) {
      return 'Ya existe una cuenta registrada con este correo electrónico.';
    }
    return rawMessage;
  }
}

/// Estructura interna para transportar metadatos KDF públicos y verificador cifrado.
class _RemoteKdfInfo {
  const _RemoteKdfInfo({
    required this.saltBase64,
    required this.algorithm,
    this.keyVerifierJson,
  });

  final String saltBase64;
  final VaultKdfAlgorithm algorithm;
  final String? keyVerifierJson;
}
