// ============================================================================
// Archivo: lib/features/scanner/presentation/screens/camera_qr_scanner_screen.dart
// Propósito: Implementar la pantalla de escaneo de códigos QR por cámara
// nativa (Android y macOS) mediante `mobile_scanner`, devolviendo una
// [ParsedOtpAuthUri] validada al detectar un código TOTP válido.
// ============================================================================

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:vigilkey/core/theme/vigilkey_theme.dart';
import 'package:vigilkey/core/totp/totp_service.dart';

/// Pantalla de cámara en vivo para escanear códigos QR `otpauth://totp/...`.
class CameraQrScannerScreen extends StatefulWidget {
  /// Crea la pantalla de cámara inyectando opcionalmente [TotpService].
  const CameraQrScannerScreen({
    this.totpService = const TotpService(),
    super.key,
  });

  /// Motor TOTP utilizado para validar la URI leída por la cámara.
  final TotpService totpService;

  @override
  State<CameraQrScannerScreen> createState() => _CameraQrScannerScreenState();
}

/// Estado del escáner de cámara con control de linterna y prevención de duplicados.
class _CameraQrScannerScreenState extends State<CameraQrScannerScreen> {
  final MobileScannerController _cameraController = MobileScannerController(
    formats: const <BarcodeFormat>[BarcodeFormat.qrCode],
  );

  bool _hasCompleted = false;
  bool _torchEnabled = false;
  String? _lastError;

  @override
  void dispose() {
    _cameraController.dispose();
    super.dispose();
  }

  /// Procesa los códigos QR detectados en cada fotograma evitando cierres duplicados.
  void _onBarcodeDetected(BarcodeCapture capture) {
    if (_hasCompleted) {
      return;
    }

    for (final barcode in capture.barcodes) {
      final rawValue = barcode.rawValue;
      if (rawValue == null || rawValue.trim().isEmpty) {
        continue;
      }

      try {
        final parsed = widget.totpService.parseOtpAuthUri(rawValue);
        _hasCompleted = true;
        if (mounted) {
          Navigator.of(context).pop<ParsedOtpAuthUri>(parsed);
        }
        return;
      } on FormatException catch (error) {
        if (mounted) {
          setState(() {
            _lastError = error.message;
          });
        }
      }
    }
  }

  /// Alterna la linterna en dispositivos móviles compatibles.
  Future<void> _toggleTorch() async {
    try {
      await _cameraController.toggleTorch();
      if (mounted) {
        setState(() {
          _torchEnabled = !_torchEnabled;
        });
      }
    } catch (_) {
      // Ignora en equipos de escritorio (macOS) sin flash integrado.
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: VigilKeyColors.background,
      appBar: AppBar(
        backgroundColor: VigilKeyColors.surface,
        foregroundColor: VigilKeyColors.textPrimary,
        title: const Text('Escanear QR 2FA'),
        actions: <Widget>[
          IconButton(
            tooltip: _torchEnabled ? 'Apagar linterna' : 'Encender linterna',
            onPressed: _toggleTorch,
            icon: Icon(
              _torchEnabled ? Icons.flash_on : Icons.flash_off_outlined,
              color: _torchEnabled
                  ? VigilKeyColors.premiumAccent
                  : VigilKeyColors.textSecondary,
            ),
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          MobileScanner(
            controller: _cameraController,
            onDetect: _onBarcodeDetected,
          ),
          // Marco guía central para facilitar el encuadre del QR.
          Center(
            child: Container(
              width: 240,
              height: 240,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: VigilKeyColors.primary,
                  width: 3,
                ),
              ),
            ),
          ),
          // Indicaciones y mensajes de error en la zona inferior.
          Positioned(
            left: 20,
            right: 20,
            bottom: 32,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: VigilKeyColors.surface.withValues(alpha: 0.92),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: _lastError != null
                      ? VigilKeyColors.danger
                      : VigilKeyColors.borderSubtle,
                ),
              ),
              child: Text(
                _lastError ??
                    'Apunta la cámara al código QR de tu servicio para agregarlo cifrado a VigilKey.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: VigilKeyColors.textPrimary,
                  fontSize: 13,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
