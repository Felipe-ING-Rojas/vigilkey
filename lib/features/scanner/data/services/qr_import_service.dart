// ============================================================================
// Archivo: lib/features/scanner/data/services/qr_import_service.dart
// Propósito: Coordinar la importación multiplataforma de cuentas 2FA desde:
//   1. Archivo de imagen / captura de pantalla (Windows, Android, macOS).
//   2. Portapapeles del sistema (imagen PNG/BMP o URI `otpauth://` con Ctrl+V/Cmd+V).
//   3. Detección de capacidades nativas por plataforma (cámara en Android/macOS).
// ============================================================================

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:vigilkey/core/totp/totp_service.dart';
import 'package:vigilkey/features/scanner/data/services/qr_image_decoder_service.dart';

/// Servicio de importación de códigos QR desde archivos locales y portapapeles.
class QrImportService {
  /// Inicializa el servicio con el decodificador de imágenes y el motor TOTP.
  const QrImportService({
    QrImageDecoderService imageDecoder = const QrImageDecoderService(),
    TotpService totpService = const TotpService(),
  })  : _imageDecoder = imageDecoder,
        _totpService = totpService;

  final QrImageDecoderService _imageDecoder;
  final TotpService _totpService;

  /// Indica si la plataforma actual dispone de escaneo QR nativo con cámara.
  /// VigilKey habilita la cámara en Android y macOS; en Windows prioriza imagen/captura.
  bool get isCameraSupported {
    if (kIsWeb) {
      return false;
    }
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.macOS;
  }

  /// Indica si la plataforma es de escritorio (Windows o macOS) para atajos Ctrl+V / Cmd+V.
  bool get isDesktopPlatform {
    if (kIsWeb) {
      return false;
    }
    return defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS;
  }

  /// Abre el selector de imágenes del sistema operativo y decodifica el código QR.
  /// Devuelve `null` si el usuario cancela la selección sin elegir archivo.
  Future<ParsedOtpAuthUri?> pickImageFileAndDecode() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: true,
      dialogTitle: 'Seleccionar imagen o captura con código QR 2FA',
    );

    if (result == null || result.files.isEmpty) {
      return null;
    }

    final file = result.files.first;
    Uint8List? imageBytes = file.bytes;

    // En escritorio algunos archivos grandes entregan `path` en lugar de `bytes` en RAM.
    if (imageBytes == null && file.path != null && file.path!.isNotEmpty) {
      imageBytes = await File(file.path!).readAsBytes();
    }

    if (imageBytes == null || imageBytes.isEmpty) {
      throw const FormatException(
        'No se pudieron leer los bytes de la imagen seleccionada.',
      );
    }

    return _imageDecoder.decodeOtpAuthFromImageBytes(imageBytes);
  }

  /// Intenta leer una captura de imagen desde el portapapeles del sistema y decodificar
  /// su QR; si el portapapeles contiene texto `otpauth://totp/...`, también lo acepta.
  Future<ParsedOtpAuthUri> pasteFromClipboardAndDecode() async {
    // 1. Intenta primero obtener una imagen/captura del portapapeles (Windows/macOS).
    final clipboardImage = await Pasteboard.image;
    if (clipboardImage != null && clipboardImage.isNotEmpty) {
      return _imageDecoder.decodeOtpAuthFromImageBytes(clipboardImage);
    }

    // 2. Como respaldo práctico, comprueba si el usuario copió una URI `otpauth://`.
    final clipboardText = await Clipboard.getData(Clipboard.kTextPlain);
    final rawText = clipboardText?.text?.trim() ?? '';
    if (rawText.toLowerCase().startsWith('otpauth://')) {
      return _totpService.parseOtpAuthUri(rawText);
    }

    throw const FormatException(
      'No hay ninguna captura con QR ni una URI otpauth:// en el portapapeles.',
    );
  }
}
