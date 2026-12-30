// ============================================================================
// Archivo: lib/core/totp/totp_service.dart
// Propósito: Implementar el motor TOTP estándar RFC 6238 (y HOTP RFC 4226)
// en Dart puro para VigilKey:
//   - Decodificación estricta Base32 (RFC 4648).
//   - Generación de códigos de 6 u 8 dígitos con HMAC-SHA1, SHA-256 y SHA-512.
//   - Cálculo de segundos restantes y progreso continuo dentro del ciclo (30 s).
//   - Parseo y validación de URIs estándar `otpauth://totp/...`.
// ============================================================================

import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Algoritmos HMAC soportados por el estándar TOTP (RFC 6238).
enum TotpAlgorithm {
  /// Algoritmo clásico compatible con la gran mayoría de servicios 2FA.
  sha1('SHA1'),

  /// Variante moderna de mayor fortaleza criptográfica (HMAC-SHA256).
  sha256('SHA256'),

  /// Variante de máxima longitud de resumen (HMAC-SHA512).
  sha512('SHA512');

  /// Asocia cada variante con su identificador estándar `otpauth://`.
  const TotpAlgorithm(this.uriValue);

  /// Nombre canónico en parámetros `otpauth://` y serialización JSON.
  final String uriValue;

  /// Convierte un texto recibido desde `otpauth://` o JSON al enum [TotpAlgorithm].
  /// Acepta variantes comunes como `SHA-1`, `sha256`, `SHA-512`.
  static TotpAlgorithm fromString(String? rawValue) {
    if (rawValue == null || rawValue.trim().isEmpty) {
      return TotpAlgorithm.sha1;
    }
    final normalized = rawValue.trim().toUpperCase().replaceAll('-', '');
    switch (normalized) {
      case 'SHA1':
        return TotpAlgorithm.sha1;
      case 'SHA256':
        return TotpAlgorithm.sha256;
      case 'SHA512':
        return TotpAlgorithm.sha512;
      default:
        throw FormatException(
          'Algoritmo TOTP no soportado: "$rawValue". Usa SHA1, SHA256 o SHA512.',
        );
    }
  }
}

/// Representa los datos estructurados extraídos de una URI `otpauth://totp/...`.
class ParsedOtpAuthUri {
  /// Crea una instancia inmutable con los parámetros validados de una cuenta 2FA.
  const ParsedOtpAuthUri({
    required this.serviceName,
    required this.accountLabel,
    required this.secretBase32,
    this.algorithm = TotpAlgorithm.sha1,
    this.digits = TotpService.defaultDigits,
    this.periodSeconds = TotpService.defaultPeriodSeconds,
  });

  /// Nombre del proveedor o servicio (por ejemplo, `GitHub`, `Google`).
  final String serviceName;

  /// Etiqueta o correo de la cuenta del usuario (por ejemplo, `ada@vigilkey.app`).
  final String accountLabel;

  /// Semilla secreta normalizada en Base32 (mayúsculas, sin espacios ni guiones).
  final String secretBase32;

  /// Algoritmo HMAC definido por la cuenta.
  final TotpAlgorithm algorithm;

  /// Cantidad de dígitos del código TOTP (`6` u `8`).
  final int digits;

  /// Duración de la ventana temporal en segundos (por defecto `30`).
  final int periodSeconds;
}

/// Instantánea completa del estado actual de un código TOTP para la interfaz.
class TotpCodeSnapshot {
  /// Construye una instantánea con código crudo, formateado y temporización.
  const TotpCodeSnapshot({
    required this.code,
    required this.formattedCode,
    required this.secondsRemaining,
    required this.progressRemaining,
    required this.periodSeconds,
  });

  /// Código numérico puro listo para copiar al portapapeles (ej. `482910`).
  final String code;

  /// Código agrupado para lectura rápida en pantalla (ej. `482 910` o `1234 5678`).
  final String formattedCode;

  /// Segundos enteros restantes antes de que expire el código actual (`1..period`).
  final int secondsRemaining;

  /// Fracción restante entre `0.0` y `1.0` para animar la barra de progreso.
  final double progressRemaining;

  /// Duración total del ciclo de rotación en segundos.
  final int periodSeconds;
}

/// Servicio central de generación TOTP RFC 6238 y parseo de URIs `otpauth://`.
class TotpService {
  /// Crea una instancia sin estado del motor TOTP.
  const TotpService();

  /// Duración estándar de cada ventana TOTP según RFC 6238 (30 segundos).
  static const int defaultPeriodSeconds = 30;

  /// Longitud estándar de códigos TOTP (6 dígitos).
  static const int defaultDigits = 6;

  /// Alfabeto oficial Base32 definido en RFC 4648.
  static const String _base32Alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

  /// Normaliza una semilla Base32 ingresada manualmente o desde QR eliminando
  /// espacios, guiones y relleno `=`, convirtiendo a mayúsculas.
  String normalizeBase32Secret(String rawSecret) {
    final cleaned = rawSecret
        .trim()
        .toUpperCase()
        .replaceAll(RegExp(r'[\s\-]'), '')
        .replaceAll('=', '');

    if (cleaned.isEmpty) {
      throw const FormatException('La clave secreta Base32 no puede estar vacía.');
    }

    // Valida carácter por carácter contra el alfabeto RFC 4648.
    for (var i = 0; i < cleaned.length; i++) {
      if (!_base32Alphabet.contains(cleaned[i])) {
        throw FormatException(
          'La clave secreta contiene un carácter inválido para Base32: "${cleaned[i]}".',
        );
      }
    }

    // Una semilla Base32 válida no puede tener restos de 1, 3 o 6 caracteres.
    final remainder = cleaned.length % 8;
    if (remainder == 1 || remainder == 3 || remainder == 6) {
      throw const FormatException(
        'La longitud de la clave secreta Base32 es inválida.',
      );
    }

    return cleaned;
  }

  /// Decodifica una cadena Base32 (RFC 4648) a su arreglo crudo de bytes.
  Uint8List decodeBase32(String rawSecret) {
    final normalized = normalizeBase32Secret(rawSecret);
    final output = <int>[];

    var bitBuffer = 0;
    var bitsInBuffer = 0;

    // Acumula bloques de 5 bits y extrae cada octeto completo de 8 bits.
    for (var i = 0; i < normalized.length; i++) {
      final value = _base32Alphabet.indexOf(normalized[i]);
      bitBuffer = (bitBuffer << 5) | value;
      bitsInBuffer += 5;

      if (bitsInBuffer >= 8) {
        bitsInBuffer -= 8;
        output.add((bitBuffer >> bitsInBuffer) & 0xFF);
      }
    }

    if (output.isEmpty) {
      throw const FormatException(
        'La clave secreta Base32 no produce bytes suficientes para TOTP.',
      );
    }

    return Uint8List.fromList(output);
  }

  /// Genera el código TOTP (RFC 6238) a partir de una semilla codificada en Base32.
  ///
  /// - [secretBase32]: Semilla secreta en Base32 (RFC 4648).
  /// - [now]: Marca temporal UTC (por defecto `DateTime.now().toUtc()`).
  /// - [digits]: Cantidad de dígitos (`6` u `8`).
  /// - [periodSeconds]: Ventana temporal en segundos (por defecto `30`).
  /// - [algorithm]: Algoritmo HMAC (`SHA1`, `SHA256` o `SHA512`).
  String generateCode({
    required String secretBase32,
    DateTime? now,
    int digits = defaultDigits,
    int periodSeconds = defaultPeriodSeconds,
    TotpAlgorithm algorithm = TotpAlgorithm.sha1,
  }) {
    final keyBytes = decodeBase32(secretBase32);
    return generateCodeFromBytes(
      secretBytes: keyBytes,
      now: now,
      digits: digits,
      periodSeconds: periodSeconds,
      algorithm: algorithm,
    );
  }

  /// Genera el código TOTP (RFC 6238) directamente desde los bytes crudos de la llave.
  /// Resulta útil tanto internamente como para verificar vectores oficiales del RFC.
  String generateCodeFromBytes({
    required Uint8List secretBytes,
    DateTime? now,
    int digits = defaultDigits,
    int periodSeconds = defaultPeriodSeconds,
    TotpAlgorithm algorithm = TotpAlgorithm.sha1,
  }) {
    if (secretBytes.isEmpty) {
      throw const FormatException('Los bytes de la clave secreta están vacíos.');
    }
    if (digits != 6 && digits != 8) {
      throw ArgumentError.value(
        digits,
        'digits',
        'VigilKey solo admite códigos TOTP de 6 u 8 dígitos.',
      );
    }
    if (periodSeconds <= 0) {
      throw ArgumentError.value(
        periodSeconds,
        'periodSeconds',
        'El periodo TOTP debe ser mayor que cero.',
      );
    }

    // 1. Calcula el contador de ventana T = floor(unixSeconds / periodSeconds).
    final utcNow = (now ?? DateTime.now()).toUtc();
    final unixSeconds = utcNow.millisecondsSinceEpoch ~/ 1000;
    final timeCounter = unixSeconds ~/ periodSeconds;

    // 2. Codifica el contador de 64 bits en formato Big-Endian (8 bytes).
    final counterBytes = Uint8List(8);
    final counterData = ByteData.sublistView(counterBytes);
    counterData.setInt64(0, timeCounter, Endian.big);

    // 3. Calcula el HMAC con la función hash seleccionada (SHA1 / SHA256 / SHA512).
    final hmac = Hmac(_resolveHash(algorithm), secretBytes);
    final digestBytes = hmac.convert(counterBytes).bytes;

    // 4. Truncamiento dinámico según RFC 4226 sección 5.4:
    //    Usa los 4 bits menos significativos del último byte como desplazamiento.
    final offset = digestBytes.last & 0x0F;
    final binaryCode = ((digestBytes[offset] & 0x7F) << 24) |
        ((digestBytes[offset + 1] & 0xFF) << 16) |
        ((digestBytes[offset + 2] & 0xFF) << 8) |
        (digestBytes[offset + 3] & 0xFF);

    // 5. Reduce módulo 10^digits y rellena con ceros a la izquierda.
    final modulo = pow(10, digits).toInt();
    final otp = binaryCode % modulo;
    return otp.toString().padLeft(digits, '0');
  }

  /// Calcula los segundos enteros restantes en el ciclo actual (rango `1..periodSeconds`).
  int secondsRemaining({
    DateTime? now,
    int periodSeconds = defaultPeriodSeconds,
  }) {
    if (periodSeconds <= 0) {
      throw ArgumentError.value(
        periodSeconds,
        'periodSeconds',
        'El periodo debe ser mayor que cero.',
      );
    }
    final utcNow = (now ?? DateTime.now()).toUtc();
    final unixSeconds = utcNow.millisecondsSinceEpoch ~/ 1000;
    final elapsed = unixSeconds % periodSeconds;
    return periodSeconds - elapsed;
  }

  /// Calcula la fracción exacta restante del ciclo actual (`0.0..1.0`) usando
  /// milisegundos para animar la barra de progreso sin saltos bruscos.
  double progressRemaining({
    DateTime? now,
    int periodSeconds = defaultPeriodSeconds,
  }) {
    if (periodSeconds <= 0) {
      throw ArgumentError.value(
        periodSeconds,
        'periodSeconds',
        'El periodo debe ser mayor que cero.',
      );
    }
    final utcNow = (now ?? DateTime.now()).toUtc();
    final periodMs = periodSeconds * 1000;
    final elapsedMs = utcNow.millisecondsSinceEpoch % periodMs;
    final remainingMs = periodMs - elapsedMs;
    return (remainingMs / periodMs).clamp(0.0, 1.0);
  }

  /// Genera una instantánea [TotpCodeSnapshot] lista para renderizar una tarjeta.
  TotpCodeSnapshot buildSnapshot({
    required String secretBase32,
    DateTime? now,
    int digits = defaultDigits,
    int periodSeconds = defaultPeriodSeconds,
    TotpAlgorithm algorithm = TotpAlgorithm.sha1,
  }) {
    final effectiveNow = (now ?? DateTime.now()).toUtc();
    final code = generateCode(
      secretBase32: secretBase32,
      now: effectiveNow,
      digits: digits,
      periodSeconds: periodSeconds,
      algorithm: algorithm,
    );
    return TotpCodeSnapshot(
      code: code,
      formattedCode: formatCode(code),
      secondsRemaining: secondsRemaining(
        now: effectiveNow,
        periodSeconds: periodSeconds,
      ),
      progressRemaining: progressRemaining(
        now: effectiveNow,
        periodSeconds: periodSeconds,
      ),
      periodSeconds: periodSeconds,
    );
  }

  /// Formatea un código de 6 u 8 dígitos en dos bloques legibles (`123 456` / `1234 5678`).
  String formatCode(String code) {
    if (code.length == 6) {
      return '${code.substring(0, 3)} ${code.substring(3)}';
    }
    if (code.length == 8) {
      return '${code.substring(0, 4)} ${code.substring(4)}';
    }
    return code;
  }

  /// Parsea y valida una URI estándar `otpauth://totp/...` escaneada desde QR o pegada.
  ///
  /// Soporta formatos con o sin prefijo `Emisor:cuenta` en el path, decodifica
  /// porcentajes URL y valida estrictamente `secret`, `algorithm`, `digits` y `period`.
  ParsedOtpAuthUri parseOtpAuthUri(String rawUri) {
    final trimmed = rawUri.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('La URI otpauth:// está vacía.');
    }

    final Uri uri;
    try {
      uri = Uri.parse(trimmed);
    } catch (_) {
      throw const FormatException('La cadena no tiene un formato URI válido.');
    }

    if (uri.scheme.toLowerCase() != 'otpauth') {
      throw FormatException(
        'Esquema inválido "${uri.scheme}". Se esperaba "otpauth://".',
      );
    }

    if (uri.host.toLowerCase() != 'totp') {
      throw FormatException(
        'Tipo OTP no soportado "${uri.host}". VigilKey admite únicamente TOTP.',
      );
    }

    // Extrae y valida la semilla obligatoria en Base32.
    final rawSecret = uri.queryParameters['secret'];
    if (rawSecret == null || rawSecret.trim().isEmpty) {
      throw const FormatException(
        'La URI otpauth:// no contiene el parámetro obligatorio "secret".',
      );
    }
    final normalizedSecret = normalizeBase32Secret(rawSecret);

    // Extrae algoritmo, dígitos y periodo aplicando valores por defecto RFC 6238.
    final algorithm = TotpAlgorithm.fromString(uri.queryParameters['algorithm']);

    final rawDigits = uri.queryParameters['digits'];
    final digits = rawDigits == null || rawDigits.trim().isEmpty
        ? defaultDigits
        : int.tryParse(rawDigits.trim());
    if (digits == null || (digits != 6 && digits != 8)) {
      throw FormatException(
        'Valor de "digits" inválido ("$rawDigits"). Solo se permiten 6 u 8 dígitos.',
      );
    }

    final rawPeriod = uri.queryParameters['period'];
    final period = rawPeriod == null || rawPeriod.trim().isEmpty
        ? defaultPeriodSeconds
        : int.tryParse(rawPeriod.trim());
    if (period == null || period <= 0) {
      throw FormatException(
        'Valor de "period" inválido ("$rawPeriod"). Debe ser un entero positivo.',
      );
    }

    // Decodifica la etiqueta del path (`Emisor:cuenta` o solo `cuenta`).
    final rawPath = uri.path.startsWith('/') ? uri.path.substring(1) : uri.path;
    final decodedLabel = Uri.decodeComponent(rawPath).trim();
    final queryIssuer = uri.queryParameters['issuer']?.trim() ?? '';

    var serviceName = queryIssuer;
    var accountLabel = decodedLabel;

    final colonIndex = decodedLabel.indexOf(':');
    if (colonIndex >= 0) {
      final pathIssuer = decodedLabel.substring(0, colonIndex).trim();
      final pathAccount = decodedLabel.substring(colonIndex + 1).trim();
      if (serviceName.isEmpty) {
        serviceName = pathIssuer;
      }
      accountLabel = pathAccount;
    }

    // Garantiza que siempre exista un nombre de servicio visible en la tarjeta.
    if (serviceName.isEmpty) {
      serviceName = accountLabel.isNotEmpty ? accountLabel : 'Cuenta 2FA';
      if (accountLabel == serviceName) {
        accountLabel = '';
      }
    }

    return ParsedOtpAuthUri(
      serviceName: serviceName,
      accountLabel: accountLabel,
      secretBase32: normalizedSecret,
      algorithm: algorithm,
      digits: digits,
      periodSeconds: period,
    );
  }

  /// Mapea [TotpAlgorithm] a la implementación de hash correspondiente de `package:crypto`.
  Hash _resolveHash(TotpAlgorithm algorithm) {
    switch (algorithm) {
      case TotpAlgorithm.sha1:
        return sha1;
      case TotpAlgorithm.sha256:
        return sha256;
      case TotpAlgorithm.sha512:
        return sha512;
    }
  }
}
