// ============================================================================
// Archivo: test/core/security/encryption_service_test.dart
// Propósito: Verificar mediante pruebas unitarias el motor criptográfico local
// Zero-Knowledge de VigilKey:
//   - Derivación de clave con Argon2id y PBKDF2-HMAC-SHA256 (>100k iteraciones).
//   - Cifrado y descifrado autenticado AES-256-GCM.
//   - Unicidad del IV/nonce de 96 bits en cada cifrado.
//   - Rechazo ante contraseña incorrecta, AAD inválido o manipulación de datos.
//   - Validación del verificador Zero-Knowledge para desbloqueo de bóveda.
// ============================================================================

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vigilkey/core/errors/security_exceptions.dart';
import 'package:vigilkey/core/security/encryption_service.dart';

void main() {
  group('EncryptionService — Motor Zero-Knowledge AES-256-GCM', () {
    late EncryptionService service;

    /// Contraseña Maestra sintética exclusiva para pruebas unitarias.
    const testMasterPassword = 'Boveda#Prueba-ZeroKnowledge!2026';
    const wrongMasterPassword = 'Otra#Contrasena-Incorrecta!2026';
    const testUserId = '11111111-2222-3333-4444-555555555555';

    /// Semilla TOTP ficticia de ejemplo basada en el estándar RFC 6238 (no es un secreto real).
    const sampleTotpSecret = 'JBSWY3DPEHPK3PXP';

    setUp(() {
      service = EncryptionService();
    });

    test(
      'cifra y descifra correctamente con Argon2id + AES-256-GCM preservando UTF-8',
      () async {
        final salt = service.generateSaltBase64();
        final key = await service.deriveKeyFromMasterPassword(
          masterPassword: testMasterPassword,
          saltBase64: salt,
          algorithm: VaultKdfAlgorithm.argon2id,
        );

        const plaintext = '{"secret":"$sampleTotpSecret","issuer":"GitHub España"}';
        final encrypted = await service.encryptString(
          plaintext: plaintext,
          secretKey: key,
          associatedData: testUserId,
        );

        // Verifica que el texto plano nunca aparece dentro del bloque cifrado.
        expect(encrypted.encryptedBlob, isNot(contains(sampleTotpSecret)));
        expect(base64Decode(encrypted.iv).length, equals(12));
        expect(base64Decode(encrypted.authTag).length, equals(16));

        final decrypted = await service.decryptString(
          payload: encrypted,
          secretKey: key,
          associatedData: testUserId,
        );
        expect(decrypted, equals(plaintext));
      },
    );

    test(
      'cifra y descifra correctamente con PBKDF2-HMAC-SHA256 (>100,000 iteraciones)',
      () async {
        final salt = service.generateSaltBase64();
        final key = await service.deriveKeyFromMasterPassword(
          masterPassword: testMasterPassword,
          saltBase64: salt,
          algorithm: VaultKdfAlgorithm.pbkdf2Sha256,
        );

        final encrypted = await service.encryptString(
          plaintext: sampleTotpSecret,
          secretKey: key,
        );

        final decrypted = await service.decryptString(
          payload: encrypted,
          secretKey: key,
        );
        expect(decrypted, equals(sampleTotpSecret));
      },
    );

    test(
      'genera IV/nonce y ciphertext distintos al cifrar dos veces el mismo secreto',
      () async {
        final salt = service.generateSaltBase64();
        final key = await service.deriveKeyFromMasterPassword(
          masterPassword: testMasterPassword,
          saltBase64: salt,
          algorithm: VaultKdfAlgorithm.argon2id,
        );

        final first = await service.encryptString(
          plaintext: sampleTotpSecret,
          secretKey: key,
        );
        final second = await service.encryptString(
          plaintext: sampleTotpSecret,
          secretKey: key,
        );

        // Garantiza que nunca se reutiliza el nonce con la misma llave AES-GCM.
        expect(first.iv, isNot(equals(second.iv)));
        expect(first.encryptedBlob, isNot(equals(second.encryptedBlob)));
        expect(first.authTag, isNot(equals(second.authTag)));
      },
    );

    test(
      'falla con DecryptionAuthenticationException al descifrar con otra Contraseña Maestra',
      () async {
        final salt = service.generateSaltBase64();
        final validKey = await service.deriveKeyFromMasterPassword(
          masterPassword: testMasterPassword,
          saltBase64: salt,
          algorithm: VaultKdfAlgorithm.argon2id,
        );
        final invalidKey = await service.deriveKeyFromMasterPassword(
          masterPassword: wrongMasterPassword,
          saltBase64: salt,
          algorithm: VaultKdfAlgorithm.argon2id,
        );

        final encrypted = await service.encryptString(
          plaintext: sampleTotpSecret,
          secretKey: validKey,
          associatedData: testUserId,
        );

        await expectLater(
          () => service.decryptString(
            payload: encrypted,
            secretKey: invalidKey,
            associatedData: testUserId,
          ),
          throwsA(isA<DecryptionAuthenticationException>()),
        );
      },
    );

    test(
      'detecta manipulación (tampering) en encryptedBlob, iv, authTag o AAD',
      () async {
        final salt = service.generateSaltBase64();
        final key = await service.deriveKeyFromMasterPassword(
          masterPassword: testMasterPassword,
          saltBase64: salt,
          algorithm: VaultKdfAlgorithm.argon2id,
        );

        final encrypted = await service.encryptString(
          plaintext: sampleTotpSecret,
          secretKey: key,
          associatedData: testUserId,
        );

        // Altera un bit del ciphertext para simular manipulación en tránsito o base de datos.
        final tamperedBlobBytes = Uint8List.fromList(
          base64Decode(encrypted.encryptedBlob),
        );
        tamperedBlobBytes[0] ^= 0x01;
        final tamperedBlobPayload = EncryptedPayload(
          encryptedBlob: base64Encode(tamperedBlobBytes),
          iv: encrypted.iv,
          authTag: encrypted.authTag,
        );

        // Altera un bit del auth_tag GCM.
        final tamperedTagBytes = Uint8List.fromList(
          base64Decode(encrypted.authTag),
        );
        tamperedTagBytes[0] ^= 0x80;
        final tamperedTagPayload = EncryptedPayload(
          encryptedBlob: encrypted.encryptedBlob,
          iv: encrypted.iv,
          authTag: base64Encode(tamperedTagBytes),
        );

        // Altera un bit del IV/nonce.
        final tamperedIvBytes = Uint8List.fromList(base64Decode(encrypted.iv));
        tamperedIvBytes[0] ^= 0x40;
        final tamperedIvPayload = EncryptedPayload(
          encryptedBlob: encrypted.encryptedBlob,
          iv: base64Encode(tamperedIvBytes),
          authTag: encrypted.authTag,
        );

        await expectLater(
          () => service.decryptString(
            payload: tamperedBlobPayload,
            secretKey: key,
            associatedData: testUserId,
          ),
          throwsA(isA<DecryptionAuthenticationException>()),
        );

        await expectLater(
          () => service.decryptString(
            payload: tamperedTagPayload,
            secretKey: key,
            associatedData: testUserId,
          ),
          throwsA(isA<DecryptionAuthenticationException>()),
        );

        await expectLater(
          () => service.decryptString(
            payload: tamperedIvPayload,
            secretKey: key,
            associatedData: testUserId,
          ),
          throwsA(isA<DecryptionAuthenticationException>()),
        );

        // También rechaza si cambia el propietario (AAD) vinculado al cifrado.
        await expectLater(
          () => service.decryptString(
            payload: encrypted,
            secretKey: key,
            associatedData: '99999999-8888-7777-6666-555555555555',
          ),
          throwsA(isA<DecryptionAuthenticationException>()),
        );
      },
    );

    test(
      'verifica correctamente el canario Zero-Knowledge al desbloquear la bóveda',
      () async {
        final salt = service.generateSaltBase64();
        final validKey = await service.deriveKeyFromMasterPassword(
          masterPassword: testMasterPassword,
          saltBase64: salt,
        );
        final invalidKey = await service.deriveKeyFromMasterPassword(
          masterPassword: wrongMasterPassword,
          saltBase64: salt,
        );

        final verifier = await service.createKeyVerifier(
          secretKey: validKey,
          userId: testUserId,
        );

        // Serializa y reconstruye el verificador como ocurre con flutter_secure_storage.
        final restoredVerifier =
            EncryptedPayload.fromJsonString(verifier.toJsonString());

        final validResult = await service.verifyKeyWithVerifier(
          candidateKey: validKey,
          verifierPayload: restoredVerifier,
          userId: testUserId,
        );
        final invalidResult = await service.verifyKeyWithVerifier(
          candidateKey: invalidKey,
          verifierPayload: restoredVerifier,
          userId: testUserId,
        );

        expect(validResult, isTrue);
        expect(invalidResult, isFalse);
      },
    );

    test(
      'rechaza parámetros KDF débiles y contraseñas maestras cortas',
      () {
        expect(
          () => KdfParameters(pbkdf2Iterations: 100000),
          throwsArgumentError,
        );
        expect(
          () => KdfParameters(argon2MemoryKiB: 4096),
          throwsArgumentError,
        );
        expect(
          () => service.validateMasterPassword('corta123'),
          throwsA(isA<WeakMasterPasswordException>()),
        );
      },
    );
  });
}
