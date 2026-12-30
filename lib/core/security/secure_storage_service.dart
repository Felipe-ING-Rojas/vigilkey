// ============================================================================
// Archivo: lib/core/security/secure_storage_service.dart
// Propósito: Encapsular el almacenamiento local cifrado por el sistema
// operativo mediante `flutter_secure_storage`:
//   - Windows : Windows Credential Manager / DPAPI
//   - Android : Android Keystore
//   - macOS   : macOS Keychain
//
// Política Zero-Knowledge:
//   Este servicio NUNCA persiste la Contraseña Maestra en texto plano ni la
//   clave simétrica sin protección. Solo guarda metadatos necesarios para
//   derivar y validar la llave localmente (`kdf_salt`, `kdf_algorithm` y el
//   verificador cifrado con AES-256-GCM).
// ============================================================================

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:vigilkey/core/errors/security_exceptions.dart';

/// Metadatos de seguridad locales asociados a la bóveda de un usuario concreto.
class VaultSecurityMetadata {
  /// Construye un conjunto inmutable de metadatos de derivación y verificación.
  const VaultSecurityMetadata({
    required this.userId,
    required this.saltBase64,
    required this.kdfAlgorithmId,
    required this.encryptedVerifierJson,
  });

  /// Identificador único del usuario propietario (`auth.users.id`).
  final String userId;

  /// Sal criptográfica aleatoria en Base64 usada por Argon2id/PBKDF2.
  final String saltBase64;

  /// Identificador del algoritmo KDF utilizado (`argon2id` o `pbkdf2-sha256`).
  final String kdfAlgorithmId;

  /// Verificador cifrado con AES-256-GCM en formato JSON (`encrypted_blob`, `iv`, `auth_tag`).
  final String encryptedVerifierJson;
}

/// Contrato abstracto de almacenamiento local seguro para desacoplar las capas
/// de dominio/datos y facilitar pruebas unitarias sin canales nativos.
abstract class SecureStorageRepository {
  /// Persiste los metadatos Zero-Knowledge de la bóveda para un usuario.
  Future<void> saveVaultSecurityMetadata(VaultSecurityMetadata metadata);

  /// Recupera los metadatos Zero-Knowledge del usuario, o `null` si aún no configuró
  /// su Contraseña Maestra en este dispositivo.
  Future<VaultSecurityMetadata?> readVaultSecurityMetadata(String userId);

  /// Indica si el usuario ya dispone de metadatos de desbloqueo local configurados.
  Future<bool> hasVaultSecurityMetadata(String userId);

  /// Elimina todos los metadatos de seguridad locales asociados a [userId].
  Future<void> deleteVaultSecurityMetadata(String userId);

  /// Escribe un par clave-valor protegido en el almacén seguro del sistema operativo.
  Future<void> writeValue({required String key, required String value});

  /// Lee un valor protegido del almacén seguro del sistema operativo.
  Future<String?> readValue(String key);

  /// Elimina una clave específica del almacén seguro del sistema operativo.
  Future<void> deleteValue(String key);
}

/// Implementación multiplataforma de [SecureStorageRepository] respaldada por
/// `flutter_secure_storage`.
class SecureStorageService implements SecureStorageRepository {
  /// Crea el servicio con opciones endurecidas por defecto para Windows, Android y macOS.
  SecureStorageService({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(
                resetOnError: false,
              ),
              wOptions: WindowsOptions(),
              mOptions: MacOsOptions(
                accessibility: KeychainAccessibility.first_unlock,
              ),
            );

  /// Prefijo de espacio de nombres para aislar las llaves de VigilKey.
  static const String _keyPrefix = 'vigilkey.zk';

  final FlutterSecureStorage _storage;

  /// Construye la clave de almacenamiento para la sal KDF del usuario.
  String _saltKey(String userId) => '$_keyPrefix.kdf_salt.$userId';

  /// Construye la clave de almacenamiento para el algoritmo KDF del usuario.
  String _algorithmKey(String userId) => '$_keyPrefix.kdf_algorithm.$userId';

  /// Construye la clave de almacenamiento para el verificador cifrado AES-GCM.
  String _verifierKey(String userId) => '$_keyPrefix.vault_verifier.$userId';

  @override
  Future<void> saveVaultSecurityMetadata(VaultSecurityMetadata metadata) async {
    try {
      // Guarda cada componente de forma aislada bajo el identificador del usuario.
      await _storage.write(
        key: _saltKey(metadata.userId),
        value: metadata.saltBase64,
      );
      await _storage.write(
        key: _algorithmKey(metadata.userId),
        value: metadata.kdfAlgorithmId,
      );
      await _storage.write(
        key: _verifierKey(metadata.userId),
        value: metadata.encryptedVerifierJson,
      );
    } catch (error) {
      throw SecureStorageException(
        'No se pudieron guardar los metadatos de seguridad en el almacén seguro.',
        cause: error,
      );
    }
  }

  @override
  Future<VaultSecurityMetadata?> readVaultSecurityMetadata(
    String userId,
  ) async {
    try {
      final salt = await _storage.read(key: _saltKey(userId));
      final algorithm = await _storage.read(key: _algorithmKey(userId));
      final verifier = await _storage.read(key: _verifierKey(userId));

      // Si falta cualquiera de los metadatos esenciales, la bóveda no está inicializada localmente.
      if (salt == null ||
          salt.isEmpty ||
          algorithm == null ||
          algorithm.isEmpty ||
          verifier == null ||
          verifier.isEmpty) {
        return null;
      }

      return VaultSecurityMetadata(
        userId: userId,
        saltBase64: salt,
        kdfAlgorithmId: algorithm,
        encryptedVerifierJson: verifier,
      );
    } catch (error) {
      throw SecureStorageException(
        'Error al leer los metadatos de seguridad del almacenamiento seguro.',
        cause: error,
      );
    }
  }

  @override
  Future<bool> hasVaultSecurityMetadata(String userId) async {
    final metadata = await readVaultSecurityMetadata(userId);
    return metadata != null;
  }

  @override
  Future<void> deleteVaultSecurityMetadata(String userId) async {
    try {
      await _storage.delete(key: _saltKey(userId));
      await _storage.delete(key: _algorithmKey(userId));
      await _storage.delete(key: _verifierKey(userId));
    } catch (error) {
      throw SecureStorageException(
        'No se pudieron limpiar los metadatos de seguridad locales.',
        cause: error,
      );
    }
  }

  @override
  Future<void> writeValue({required String key, required String value}) async {
    try {
      await _storage.write(key: key, value: value);
    } catch (error) {
      throw SecureStorageException(
        'No se pudo escribir el valor seguro para la clave "$key".',
        cause: error,
      );
    }
  }

  @override
  Future<String?> readValue(String key) async {
    try {
      return await _storage.read(key: key);
    } catch (error) {
      throw SecureStorageException(
        'No se pudo leer el valor seguro para la clave "$key".',
        cause: error,
      );
    }
  }

  @override
  Future<void> deleteValue(String key) async {
    try {
      await _storage.delete(key: key);
    } catch (error) {
      throw SecureStorageException(
        'No se pudo eliminar el valor seguro para la clave "$key".',
        cause: error,
      );
    }
  }
}
