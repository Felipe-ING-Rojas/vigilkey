// ============================================================================
// Archivo: test/core/totp/totp_service_test.dart
// Propósito: Verificar exhaustivamente el motor TOTP RFC 6238 de VigilKey:
//   - Vectores oficiales del Apéndice B de RFC 6238 (SHA-1, SHA-256, SHA-512).
//   - Generación de códigos de 6 y 8 dígitos y formateo visual.
//   - Decodificación estricta Base32 (RFC 4648) con limpieza de espacios/guiones.
//   - Cálculo exacto de segundos restantes y progreso en ciclos de 30 s.
//   - Parseo y validación de URIs estándar `otpauth://totp/...`.
// ============================================================================

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vigilkey/core/totp/totp_service.dart';

void main() {
  group('TotpService — Estándar RFC 6238 y parser otpauth://', () {
    const service = TotpService();

    /// Semillas oficiales públicas del Apéndice B del RFC 6238 (no son secretos reales).
    final sha1Seed = Uint8List.fromList(utf8.encode('12345678901234567890'));
    final sha256Seed = Uint8List.fromList(
      utf8.encode('12345678901234567890123456789012'),
    );
    final sha512Seed = Uint8List.fromList(
      utf8.encode(
        '1234567890123456789012345678901234567890123456789012345678901234',
      ),
    );

    /// Convierte segundos Unix a DateTime UTC exacto.
    DateTime utcFromSeconds(int unixSeconds) =>
        DateTime.fromMillisecondsSinceEpoch(unixSeconds * 1000, isUtc: true);

    test('cumple todos los vectores oficiales RFC 6238 para HMAC-SHA1 (8 dígitos)', () {
      const expected = <int, String>{
        59: '94287082',
        1111111109: '07081804',
        1111111111: '14050471',
        1234567890: '89005924',
        2000000000: '69279037',
        20000000000: '65353130',
      };

      for (final entry in expected.entries) {
        final code = service.generateCodeFromBytes(
          secretBytes: sha1Seed,
          now: utcFromSeconds(entry.key),
          digits: 8,
          algorithm: TotpAlgorithm.sha1,
        );
        expect(code, equals(entry.value), reason: 'Vector SHA1 t=${entry.key}');
      }
    });

    test('cumple todos los vectores oficiales RFC 6238 para HMAC-SHA256 (8 dígitos)', () {
      const expected = <int, String>{
        59: '46119246',
        1111111109: '68084774',
        1111111111: '67062674',
        1234567890: '91819424',
        2000000000: '90698825',
        20000000000: '77737706',
      };

      for (final entry in expected.entries) {
        final code = service.generateCodeFromBytes(
          secretBytes: sha256Seed,
          now: utcFromSeconds(entry.key),
          digits: 8,
          algorithm: TotpAlgorithm.sha256,
        );
        expect(code, equals(entry.value), reason: 'Vector SHA256 t=${entry.key}');
      }
    });

    test('cumple todos los vectores oficiales RFC 6238 para HMAC-SHA512 (8 dígitos)', () {
      const expected = <int, String>{
        59: '90693936',
        1111111109: '25091201',
        1111111111: '99943326',
        1234567890: '93441116',
        2000000000: '38618901',
        20000000000: '47863826',
      };

      for (final entry in expected.entries) {
        final code = service.generateCodeFromBytes(
          secretBytes: sha512Seed,
          now: utcFromSeconds(entry.key),
          digits: 8,
          algorithm: TotpAlgorithm.sha512,
        );
        expect(code, equals(entry.value), reason: 'Vector SHA512 t=${entry.key}');
      }
    });

    test('genera código de 6 dígitos desde Base32 con espacios y minúsculas', () {
      // Base32 de "12345678901234567890" con formato amigable de ingreso manual.
      const base32Secret = 'gezd gnbv-gy3t qojq gezd gnbv gy3t qojq====';
      final snapshot = service.buildSnapshot(
        secretBase32: base32Secret,
        now: utcFromSeconds(59),
        digits: 6,
      );

      // Últimos 6 dígitos del vector oficial 94287082 -> 287082.
      expect(snapshot.code, equals('287082'));
      expect(snapshot.formattedCode, equals('287 082'));
      expect(snapshot.secondsRemaining, equals(1));
    });

    test('calcula correctamente los segundos restantes y progreso en bordes del ciclo 30s', () {
      // Inicio exacto de ventana (t=0 -> quedan 30 s, progreso 1.0).
      expect(service.secondsRemaining(now: utcFromSeconds(0)), equals(30));
      expect(service.progressRemaining(now: utcFromSeconds(0)), closeTo(1.0, 0.001));

      // Mitad del ciclo (t=15 -> quedan 15 s, progreso 0.5).
      expect(service.secondsRemaining(now: utcFromSeconds(15)), equals(15));
      expect(service.progressRemaining(now: utcFromSeconds(15)), closeTo(0.5, 0.001));

      // Umbral de alerta (<7s: t=24 -> quedan 6 s) y crítico (<3s: t=28 -> quedan 2 s).
      expect(service.secondsRemaining(now: utcFromSeconds(24)), equals(6));
      expect(service.secondsRemaining(now: utcFromSeconds(28)), equals(2));

      // Último segundo del ciclo (t=29 -> queda 1 s) y reinicio (t=30 -> 30 s).
      expect(service.secondsRemaining(now: utcFromSeconds(29)), equals(1));
      expect(service.secondsRemaining(now: utcFromSeconds(30)), equals(30));
    });

    test('parsea URIs otpauth://totp estándar con emisor, cuenta y parámetros completos', () {
      const uri =
          'otpauth://totp/GitHub%20Corp:adolfo%40vigilkey.dev'
          '?secret=JBSWY3DPEHPK3PXP&issuer=GitHub%20Corp'
          '&algorithm=SHA256&digits=8&period=60';

      final parsed = service.parseOtpAuthUri(uri);

      expect(parsed.serviceName, equals('GitHub Corp'));
      expect(parsed.accountLabel, equals('adolfo@vigilkey.dev'));
      expect(parsed.secretBase32, equals('JBSWY3DPEHPK3PXP'));
      expect(parsed.algorithm, equals(TotpAlgorithm.sha256));
      expect(parsed.digits, equals(8));
      expect(parsed.periodSeconds, equals(60));
    });

    test('parsea URI otpauth:// sin prefijo en path usando query issuer y defaults', () {
      const uri =
          'otpauth://totp/usuario%40ejemplo.com?secret=jbsw-y3dp-ehpk-3pxp&issuer=Supabase';

      final parsed = service.parseOtpAuthUri(uri);

      expect(parsed.serviceName, equals('Supabase'));
      expect(parsed.accountLabel, equals('usuario@ejemplo.com'));
      expect(parsed.secretBase32, equals('JBSWY3DPEHPK3PXP'));
      expect(parsed.algorithm, equals(TotpAlgorithm.sha1));
      expect(parsed.digits, equals(6));
      expect(parsed.periodSeconds, equals(30));
    });

    test('rechaza URIs inválidas, HOTP, semillas Base32 corruptas y dígitos no admitidos', () {
      expect(
        () => service.parseOtpAuthUri('https://example.com'),
        throwsFormatException,
      );
      expect(
        () => service.parseOtpAuthUri('otpauth://hotp/Test:a@b.com?secret=JBSWY3DPEHPK3PXP'),
        throwsFormatException,
      );
      expect(
        () => service.parseOtpAuthUri('otpauth://totp/Test:a@b.com'),
        throwsFormatException,
      );
      expect(
        () => service.parseOtpAuthUri('otpauth://totp/Test:a@b.com?secret=INVALIDO!0189'),
        throwsFormatException,
      );
      expect(
        () => service.parseOtpAuthUri(
          'otpauth://totp/Test:a@b.com?secret=JBSWY3DPEHPK3PXP&digits=7',
        ),
        throwsFormatException,
      );
      expect(
        () => service.parseOtpAuthUri(
          'otpauth://totp/Test:a@b.com?secret=JBSWY3DPEHPK3PXP&algorithm=MD5',
        ),
        throwsFormatException,
      );
    });
  });
}
