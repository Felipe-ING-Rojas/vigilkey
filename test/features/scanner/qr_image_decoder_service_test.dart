// ============================================================================
// Archivo: test/features/scanner/qr_image_decoder_service_test.dart
// Propósito: Verificar la decodificación en Dart puro de códigos QR desde
// imágenes PNG (incluyendo modo claro estándar y captura invertida en modo
// oscuro) y su conversión a [ParsedOtpAuthUri].
// ============================================================================

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:vigilkey/core/totp/totp_service.dart';
import 'package:vigilkey/features/scanner/data/services/qr_image_decoder_service.dart';
import 'package:zxing2/qrcode.dart';

/// Genera en memoria una imagen PNG con un código QR nítido para pruebas unitarias.
Uint8List _renderTestQrPng(String content, {bool invertedDarkMode = false}) {
  final qrCode = Encoder.encode(content, ErrorCorrectionLevel.m);
  final matrix = qrCode.matrix!;

  // Escala cada módulo a 6x6 px y agrega zona silenciosa de 4 módulos (estándar QR).
  const moduleScale = 6;
  const quietZone = 4;
  final totalWidth = (matrix.width + quietZone * 2) * moduleScale;
  final totalHeight = (matrix.height + quietZone * 2) * moduleScale;

  final canvas = img.Image(width: totalWidth, height: totalHeight);
  final fg = invertedDarkMode ? 255 : 0;
  final bg = invertedDarkMode ? 0 : 255;

  // Rellena el fondo (incluyendo la zona silenciosa).
  img.fill(canvas, color: img.ColorRgb8(bg, bg, bg));

  for (var y = 0; y < matrix.height; y++) {
    for (var x = 0; x < matrix.width; x++) {
      if (matrix.get(x, y) == 1) {
        final startX = (x + quietZone) * moduleScale;
        final startY = (y + quietZone) * moduleScale;
        for (var dy = 0; dy < moduleScale; dy++) {
          for (var dx = 0; dx < moduleScale; dx++) {
            canvas.setPixelRgb(startX + dx, startY + dy, fg, fg, fg);
          }
        }
      }
    }
  }

  return Uint8List.fromList(img.encodePng(canvas));
}

void main() {
  group('QrImageDecoderService — Decodificación QR desde imágenes y capturas', () {
    const decoder = QrImageDecoderService();
    const sampleUri =
        'otpauth://totp/VigilKeyDemo:ada%40vigilkey.dev'
        '?secret=JBSWY3DPEHPK3PXP&issuer=VigilKeyDemo&algorithm=SHA1&digits=6&period=30';

    test('decodifica una imagen PNG estándar y extrae los parámetros TOTP', () {
      final pngBytes = _renderTestQrPng(sampleUri);
      final parsed = decoder.decodeOtpAuthFromImageBytes(pngBytes);

      expect(parsed.serviceName, equals('VigilKeyDemo'));
      expect(parsed.accountLabel, equals('ada@vigilkey.dev'));
      expect(parsed.secretBase32, equals('JBSWY3DPEHPK3PXP'));
      expect(parsed.algorithm, equals(TotpAlgorithm.sha1));
      expect(parsed.digits, equals(6));
      expect(parsed.periodSeconds, equals(30));
    });

    test('decodifica una captura de QR invertida en modo oscuro (blanco sobre negro)', () {
      final darkPngBytes = _renderTestQrPng(sampleUri, invertedDarkMode: true);
      final parsed = decoder.decodeOtpAuthFromImageBytes(darkPngBytes);

      expect(parsed.serviceName, equals('VigilKeyDemo'));
      expect(parsed.secretBase32, equals('JBSWY3DPEHPK3PXP'));
    });

    test('rechaza imágenes corruptas o sin código QR con FormatException clara', () {
      expect(
        () => decoder.decodeOtpAuthFromImageBytes(Uint8List(0)),
        throwsFormatException,
      );

      final blankCanvas = img.Image(width: 80, height: 80);
      img.fill(blankCanvas, color: img.ColorRgb8(255, 255, 255));
      final blankPng = Uint8List.fromList(img.encodePng(blankCanvas));

      expect(
        () => decoder.decodeOtpAuthFromImageBytes(blankPng),
        throwsFormatException,
      );
    });
  });
}
