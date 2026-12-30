// ============================================================================
// Archivo: lib/core/security/encryption_service.dart
// Propósito: Implementar el motor criptográfico local Zero-Knowledge de
// VigilKey utilizando derivación de clave fuerte (Argon2id o PBKDF2-HMAC-SHA256
// con >100,000 iteraciones) y cifrado autenticado AES-256-GCM.
//
// Garantía Zero-Knowledge:
//   - La Contraseña Maestra del usuario NUNCA se transmite a Supabase ni se
//     persiste en disco en texto plano.
//   - Cada cifrado genera un IV/nonce aleatorio único de 96 bits (12 bytes)
//     mediante CSPRNG (`Random.secure()`).
//   - La integridad y autenticidad de cada registro se verifican mediante la
//     etiqueta GCM de 128 bits (`auth_tag`) y datos asociados opcionales (AAD).
// ============================================================================

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:vigilkey/core/errors/security_exceptions.dart';

/// Algoritmos de derivación de clave (KDF) admitidos por VigilKey.
/// Se nombra [VaultKdfAlgorithm] para evitar colisiones con `KdfAlgorithm` de
/// `package:cryptography`.
enum VaultKdfAlgorithm {
  /// Algoritmo recomendado por OWASP resistente a ataques por GPU/ASIC.
  argon2id('argon2id'),

  /// Alternativa estándar FIPS con más de 100,000 iteraciones HMAC-SHA256.
  pbkdf2Sha256('pbkdf2-sha256');

  /// Constructor que asocia cada variante con su identificador persistible.
  const VaultKdfAlgorithm(this.storageId);

  /// Identificador de texto compatible con la columna `profiles.kdf_algorithm`.
  final String storageId;

  /// Convierte un identificador persistido a su enum [VaultKdfAlgorithm].
  /// Si el valor es desconocido, lanza [EncryptionException] para evitar
  /// degradaciones silenciosas de seguridad.
  static VaultKdfAlgorithm fromStorageId(String value) {
    for (final algorithm in VaultKdfAlgorithm.values) {
      if (algorithm.storageId == value) {
        return algorithm;
      }
    }
    throw EncryptionException('Algoritmo KDF no soportado: $value');
  }
}

/// Representa un bloque cifrado con AES-256-GCM listo para guardarse en
/// `vault_items` (`encrypted_blob`, `iv`, `auth_tag`) o en almacenamiento local.
class EncryptedPayload {
  /// Crea un payload cifrado inmutable codificado en Base64 estándar.
  const EncryptedPayload({
    required this.encryptedBlob,
    required this.iv,
    required this.authTag,
  });

  /// Texto cifrado (ciphertext) codificado en Base64.
  final String encryptedBlob;

  /// Vector de inicialización / nonce aleatorio de 96 bits en Base64.
  final String iv;

  /// Etiqueta de autenticación GCM (MAC de 128 bits) en Base64.
  final String authTag;

  /// Serializa el payload usando exactamente los nombres de columna de Supabase.
  Map<String, String> toMap() {
    return <String, String>{
      'encrypted_blob': encryptedBlob,
      'iv': iv,
      'auth_tag': authTag,
    };
  }

  /// Serializa el payload a una cadena JSON segura para almacenamiento local.
  String toJsonString() => jsonEncode(toMap());

  /// Reconstruye un [EncryptedPayload] desde un mapa procedente de Supabase o JSON.
  factory EncryptedPayload.fromMap(Map<String, dynamic> map) {
    final blob = map['encrypted_blob'];
    final iv = map['iv'];
    final tag = map['auth_tag'];

    // Verifica que los tres componentes obligatorios existan y no estén vacíos.
    if (blob is! String ||
        blob.isEmpty ||
        iv is! String ||
        iv.isEmpty ||
        tag is! String ||
        tag.isEmpty) {
      throw const DecryptionAuthenticationException(
        'El bloque cifrado está incompleto o tiene un formato inválido.',
      );
    }

    return EncryptedPayload(
      encryptedBlob: blob,
      iv: iv,
      authTag: tag,
    );
  }

  /// Reconstruye un [EncryptedPayload] desde una cadena JSON serializada.
  factory EncryptedPayload.fromJsonString(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic>) {
        throw const DecryptionAuthenticationException(
          'El JSON del bloque cifrado no corresponde a un objeto válido.',
        );
      }
      return EncryptedPayload.fromMap(decoded);
    } on DecryptionAuthenticationException {
      rethrow;
    } catch (error) {
      throw DecryptionAuthenticationException(
        'No se pudo interpretar el bloque cifrado almacenado.',
        cause: error,
      );
    }
  }
}

/// Parámetros de endurecimiento para la derivación de clave local (KDF).
class KdfParameters {
  /// Crea parámetros KDF validando umbrales mínimos de seguridad criptográfica.
  KdfParameters({
    this.argon2MemoryKiB = 65536,
    this.argon2Iterations = 3,
    this.argon2Parallelism = 1,
    this.pbkdf2Iterations = 210000,
  }) {
    // Exige memoria mínima razonable para Argon2id (64 MiB por defecto).
    if (argon2MemoryKiB < 16384) {
      throw ArgumentError.value(
        argon2MemoryKiB,
        'argon2MemoryKiB',
        'La memoria de Argon2id debe ser al menos 16384 KiB (16 MiB).',
      );
    }
    if (argon2Iterations < 2) {
      throw ArgumentError.value(
        argon2Iterations,
        'argon2Iterations',
        'Argon2id requiere al menos 2 iteraciones.',
      );
    }
    if (argon2Parallelism < 1) {
      throw ArgumentError.value(
        argon2Parallelism,
        'argon2Parallelism',
        'El paralelismo de Argon2id debe ser al menos 1.',
      );
    }
    // Regla estricta de VigilKey: PBKDF2 debe superar las 100,000 iteraciones.
    if (pbkdf2Iterations <= 100000) {
      throw ArgumentError.value(
        pbkdf2Iterations,
        'pbkdf2Iterations',
        'PBKDF2 debe configurar estrictamente más de 100,000 iteraciones.',
      );
    }
  }

  /// Memoria asignada a Argon2id en KiB (65536 KiB = 64 MiB).
  final int argon2MemoryKiB;

  /// Número de pasadas/iteraciones para Argon2id.
  final int argon2Iterations;

  /// Grado de paralelismo para Argon2id.
  final int argon2Parallelism;

  /// Iteraciones para PBKDF2-HMAC-SHA256 (estrictamente > 100,000).
  final int pbkdf2Iterations;
}

/// Servicio central de cifrado local Zero-Knowledge para VigilKey.
///
/// Responsabilidades principales:
///   1. Generar sales y nonces criptográficamente seguros (`Random.secure()`).
///   2. Derivar claves simétricas de 256 bits desde la Contraseña Maestra.
///   3. Cifrar y descifrar secretos locales con AES-256-GCM y AAD opcional.
///   4. Crear y comprobar verificadores Zero-Knowledge para desbloquear la bóveda.
class EncryptionService {
  /// Inicializa el servicio de cifrado con los parámetros KDF indicados.
  EncryptionService({
    KdfParameters? kdfParameters,
    Random? secureRandom,
  })  : _kdfParameters = kdfParameters ?? KdfParameters(),
        _secureRandom = secureRandom ?? Random.secure(),
        _aesGcm = AesGcm.with256bits();

  /// Longitud mínima exigida para la Contraseña Maestra (en caracteres).
  static const int minMasterPasswordLength = 10;

  /// Longitud en bytes de la clave derivada para AES-256 (256 bits = 32 bytes).
  static const int aesKeyByteLength = 32;

  /// Longitud estándar en bytes del IV/nonce para AES-GCM (96 bits = 12 bytes).
  static const int gcmNonceByteLength = 12;

  /// Longitud estándar en bytes de la etiqueta de autenticación GCM (128 bits = 16 bytes).
  static const int gcmAuthTagByteLength = 16;

  /// Longitud predeterminada de la sal aleatoria por usuario (128 bits = 16 bytes).
  static const int defaultSaltByteLength = 16;

  /// Prefijo canario interno utilizado para verificar la Contraseña Maestra sin guardarla.
  static const String _verifierCanaryPrefix = 'VIGILKEY_ZK_VERIFIER_V1:';

  final KdfParameters _kdfParameters;
  final Random _secureRandom;
  final AesGcm _aesGcm;

  /// Genera una secuencia aleatoria criptográficamente segura del tamaño indicado.
  Uint8List generateRandomBytes(int byteLength) {
    if (byteLength <= 0) {
      throw ArgumentError.value(
        byteLength,
        'byteLength',
        'La longitud aleatoria debe ser mayor que cero.',
      );
    }
    final bytes = Uint8List(byteLength);
    for (var i = 0; i < byteLength; i++) {
      bytes[i] = _secureRandom.nextInt(256);
    }
    return bytes;
  }

  /// Genera una nueva sal aleatoria codificada en Base64 para derivación KDF.
  String generateSaltBase64({int byteLength = defaultSaltByteLength}) {
    if (byteLength < defaultSaltByteLength) {
      throw ArgumentError.value(
        byteLength,
        'byteLength',
        'La sal KDF debe tener al menos $defaultSaltByteLength bytes (128 bits).',
      );
    }
    return base64Encode(generateRandomBytes(byteLength));
  }

  /// Valida que la Contraseña Maestra cumpla los requisitos mínimos de seguridad.
  /// Lanza [WeakMasterPasswordException] si está vacía o es demasiado corta.
  void validateMasterPassword(String masterPassword) {
    if (masterPassword.trim().isEmpty) {
      throw const WeakMasterPasswordException(
        'La Contraseña Maestra no puede estar vacía.',
      );
    }
    if (masterPassword.length < minMasterPasswordLength) {
      throw const WeakMasterPasswordException(
        'La Contraseña Maestra debe tener al menos '
        '$minMasterPasswordLength caracteres.',
      );
    }
  }

  /// Deriva una clave simétrica AES de 256 bits directamente desde la Contraseña
  /// Maestra y la sal Base64 del usuario, ejecutándose 100% en el dispositivo.
  ///
  /// - [masterPassword]: Contraseña Maestra en texto plano (solo en RAM temporal).
  /// - [saltBase64]: Sal única del usuario codificada en Base64 (mínimo 16 bytes).
  /// - [algorithm]: Algoritmo KDF (`argon2id` por defecto o `pbkdf2Sha256`).
  /// - [enforcePasswordStrength]: Valida fortaleza mínima (útil desactivar solo si
  ///   se valida una contraseña heredada al desbloquear).
  Future<SecretKey> deriveKeyFromMasterPassword({
    required String masterPassword,
    required String saltBase64,
    VaultKdfAlgorithm algorithm = VaultKdfAlgorithm.argon2id,
    bool enforcePasswordStrength = true,
  }) async {
    if (enforcePasswordStrength) {
      validateMasterPassword(masterPassword);
    } else if (masterPassword.isEmpty) {
      throw const InvalidMasterPasswordException();
    }

    final Uint8List saltBytes;
    try {
      saltBytes = Uint8List.fromList(base64Decode(saltBase64));
    } catch (error) {
      throw EncryptionException(
        'La sal KDF almacenada no tiene una codificación Base64 válida.',
        cause: error,
      );
    }

    if (saltBytes.length < defaultSaltByteLength) {
      throw const EncryptionException(
        'La sal KDF es demasiado corta; se requieren al menos 16 bytes.',
      );
    }

    try {
      // Selecciona el algoritmo KDF configurado manteniendo 256 bits de salida.
      if (algorithm == VaultKdfAlgorithm.argon2id) {
        final argon2id = Argon2id(
          memory: _kdfParameters.argon2MemoryKiB,
          iterations: _kdfParameters.argon2Iterations,
          parallelism: _kdfParameters.argon2Parallelism,
          hashLength: aesKeyByteLength,
        );
        return await argon2id.deriveKeyFromPassword(
          password: masterPassword,
          nonce: saltBytes,
        );
      }

      final pbkdf2 = Pbkdf2(
        macAlgorithm: Hmac.sha256(),
        iterations: _kdfParameters.pbkdf2Iterations,
        bits: aesKeyByteLength * 8,
      );
      return await pbkdf2.deriveKeyFromPassword(
        password: masterPassword,
        nonce: saltBytes,
      );
    } catch (error) {
      throw EncryptionException(
        'Error al derivar la clave criptográfica local.',
        cause: error,
      );
    }
  }

  /// Cifra una cadena UTF-8 (por ejemplo, una semilla TOTP o payload JSON de
  /// cuenta) con **AES-256-GCM**, generando un IV/nonce único de 96 bits.
  ///
  /// - [plaintext]: Texto sensible a proteger.
  /// - [secretKey]: Clave simétrica de 256 bits derivada localmente.
  /// - [associatedData]: Datos autenticados adicionales (AAD) opcionales, como
  ///   el `userId`, que vinculan criptográficamente el registro a su dueño.
  Future<EncryptedPayload> encryptString({
    required String plaintext,
    required SecretKey secretKey,
    String? associatedData,
  }) async {
    try {
      // Genera siempre un nonce/IV único de 12 bytes (96 bits) por cada cifrado.
      final nonce = generateRandomBytes(gcmNonceByteLength);
      final clearBytes = utf8.encode(plaintext);
      final aadBytes = associatedData != null
          ? utf8.encode(associatedData)
          : const <int>[];

      final secretBox = await _aesGcm.encrypt(
        clearBytes,
        secretKey: secretKey,
        nonce: nonce,
        aad: aadBytes,
      );

      return EncryptedPayload(
        encryptedBlob: base64Encode(secretBox.cipherText),
        iv: base64Encode(secretBox.nonce),
        authTag: base64Encode(secretBox.mac.bytes),
      );
    } catch (error) {
      throw EncryptionException(
        'No se pudo cifrar el secreto localmente con AES-256-GCM.',
        cause: error,
      );
    }
  }

  /// Descifra y verifica la autenticidad de un [EncryptedPayload] mediante
  /// **AES-256-GCM**.
  ///
  /// Lanza [DecryptionAuthenticationException] si la clave derivada es incorrecta,
  /// si los datos asociados (AAD) no coinciden o si cualquiera de los campos
  /// (`encryptedBlob`, `iv`, `authTag`) fue manipulado.
  Future<String> decryptString({
    required EncryptedPayload payload,
    required SecretKey secretKey,
    String? associatedData,
  }) async {
    final Uint8List cipherBytes;
    final Uint8List nonceBytes;
    final Uint8List tagBytes;

    // Decodifica y valida la estructura Base64 antes de invocar AES-GCM.
    try {
      cipherBytes = Uint8List.fromList(base64Decode(payload.encryptedBlob));
      nonceBytes = Uint8List.fromList(base64Decode(payload.iv));
      tagBytes = Uint8List.fromList(base64Decode(payload.authTag));
    } catch (error) {
      throw DecryptionAuthenticationException(
        'El contenido cifrado no tiene un formato Base64 válido.',
        cause: error,
      );
    }

    if (nonceBytes.length != gcmNonceByteLength) {
      throw const DecryptionAuthenticationException(
        'Longitud de IV inválida para AES-256-GCM (se esperan 12 bytes).',
      );
    }
    if (tagBytes.length != gcmAuthTagByteLength) {
      throw const DecryptionAuthenticationException(
        'Longitud de auth_tag inválida para AES-256-GCM (se esperan 16 bytes).',
      );
    }

    final aadBytes = associatedData != null
        ? utf8.encode(associatedData)
        : const <int>[];
    final secretBox = SecretBox(
      cipherBytes,
      nonce: nonceBytes,
      mac: Mac(tagBytes),
    );

    try {
      final clearBytes = await _aesGcm.decrypt(
        secretBox,
        secretKey: secretKey,
        aad: aadBytes,
      );
      return utf8.decode(clearBytes);
    } on SecretBoxAuthenticationError catch (error) {
      throw DecryptionAuthenticationException(
        'Falló la verificación criptográfica: clave incorrecta o datos alterados.',
        cause: error,
      );
    } catch (error) {
      throw DecryptionAuthenticationException(
        'No fue posible descifrar el contenido de la bóveda.',
        cause: error,
      );
    }
  }

  /// Genera un bloque verificador Zero-Knowledge cifrado con la clave derivada.
  ///
  /// Permite validar localmente si la Contraseña Maestra ingresada al desbloquear
  /// es correcta sin almacenar jamás la contraseña ni su hash en texto plano.
  Future<EncryptedPayload> createKeyVerifier({
    required SecretKey secretKey,
    required String userId,
  }) async {
    final canary = '$_verifierCanaryPrefix$userId';
    return encryptString(
      plaintext: canary,
      secretKey: secretKey,
      associatedData: userId,
    );
  }

  /// Verifica en tiempo constante si [candidateKey] descifra válidamente el
  /// verificador Zero-Knowledge almacenado para [userId].
  Future<bool> verifyKeyWithVerifier({
    required SecretKey candidateKey,
    required EncryptedPayload verifierPayload,
    required String userId,
  }) async {
    try {
      final decryptedCanary = await decryptString(
        payload: verifierPayload,
        secretKey: candidateKey,
        associatedData: userId,
      );
      final expectedCanary = '$_verifierCanaryPrefix$userId';
      return _constantTimeEquals(
        utf8.encode(decryptedCanary),
        utf8.encode(expectedCanary),
      );
    } on DecryptionAuthenticationException {
      return false;
    }
  }

  /// Compara dos arreglos de bytes en tiempo constante para mitigar filtraciones
  /// por canales laterales de temporización (*timing attacks*).
  bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) {
      return false;
    }
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}
