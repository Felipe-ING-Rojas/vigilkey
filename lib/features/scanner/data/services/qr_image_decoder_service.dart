// ============================================================================
// Archivo: lib/features/scanner/data/services/qr_image_decoder_service.dart
// Propósito: Decodificar códigos QR desde bytes crudos de una imagen o captura
// de pantalla (PNG, JPEG, BMP, WebP) en Dart puro para Windows, Android y macOS
// sin depender de cámara ni librerías nativas externas.
// ============================================================================

import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:vigilkey/core/totp/totp_service.dart';
import 'package:zxing2/qrcode.dart';

/// Servicio puro de decodificación QR desde imágenes estáticas o capturas.
class QrImageDecoderService {
  /// Crea el decodificador inyectando opcionalmente el motor [TotpService].
  const QrImageDecoderService({
    TotpService totpService = const TotpService(),
  }) : _totpService = totpService;

  final TotpService _totpService;

  /// Extrae el texto contenido en un código QR a partir de los bytes de una imagen.
  ///
  /// Intenta decodificar con [HybridBinarizer], luego con [GlobalHistogramBinarizer]
  /// y finalmente con luminancia invertida para soportar capturas en modo oscuro.
  /// Lanza [FormatException] si la imagen no es válida o no contiene un QR legible.
  String decodeRawQrFromImageBytes(Uint8List imageBytes) {
    if (imageBytes.isEmpty) {
      throw const FormatException('La imagen seleccionada está vacía.');
    }

    final decodedImage = img.decodeImage(imageBytes);
    if (decodedImage == null) {
      throw const FormatException(
        'No se pudo leer la imagen. Usa un archivo PNG, JPG, BMP o WebP válido.',
      );
    }

    // Construye el arreglo ARGB de 32 bits independiente del endianness de la CPU.
    final width = decodedImage.width;
    final height = decodedImage.height;
    final argbPixels = Int32List(width * height);
    var index = 0;

    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final pixel = decodedImage.getPixel(x, y);
        final r = pixel.r.toInt() & 0xFF;
        final g = pixel.g.toInt() & 0xFF;
        final b = pixel.b.toInt() & 0xFF;
        argbPixels[index++] = (0xFF << 24) | (r << 16) | (g << 8) | b;
      }
    }

    final source = RGBLuminanceSource(width, height, argbPixels);
    final candidates = <BinaryBitmap>[
      BinaryBitmap(HybridBinarizer(source)),
      BinaryBitmap(GlobalHistogramBinarizer(source)),
      BinaryBitmap(HybridBinarizer(source.invert())),
    ];

    final reader = QRCodeReader();
    for (final bitmap in candidates) {
      try {
        final result = reader.decode(bitmap);
        if (result.text.trim().isNotEmpty) {
          return result.text.trim();
        }
      } catch (_) {
        // Continúa probando el siguiente binarizador/contraste si este no detectó el QR.
      }
    }

    throw const FormatException(
      'No se encontró ningún código QR legible en la imagen o captura.',
    );
  }

  /// Decodifica una imagen QR y valida que su contenido sea una URI `otpauth://totp/...`.
  ParsedOtpAuthUri decodeOtpAuthFromImageBytes(Uint8List imageBytes) {
    final rawText = decodeRawQrFromImageBytes(imageBytes);
    return _totpService.parseOtpAuthUri(rawText);
  }
}
