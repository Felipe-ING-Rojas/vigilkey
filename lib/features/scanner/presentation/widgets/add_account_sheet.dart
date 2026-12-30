// ============================================================================
// Archivo: lib/features/scanner/presentation/widgets/add_account_sheet.dart
// Propósito: Implementar el menú unificado "Agregar Cuenta (+)" de VigilKey
// con soporte multiplataforma:
//   1. Escanear QR con cámara (Android / macOS).
//   2. Subir imagen o captura de pantalla con QR (Windows / Android / macOS).
//   3. Pegar imagen o URI desde el portapapeles (atajo Ctrl+V / Cmd+V en escritorio).
//   4. Ingreso manual de clave secreta Base32.
// ============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vigilkey/core/theme/vigilkey_theme.dart';
import 'package:vigilkey/core/totp/totp_service.dart';
import 'package:vigilkey/features/scanner/data/services/qr_import_service.dart';
import 'package:vigilkey/features/scanner/presentation/screens/camera_qr_scanner_screen.dart';
import 'package:vigilkey/features/scanner/presentation/widgets/manual_account_dialog.dart';

/// Muestra el menú adaptable "Agregar Cuenta (+)" y devuelve una [ParsedOtpAuthUri]
/// validada si el usuario completó alguno de los flujos de importación.
Future<ParsedOtpAuthUri?> showAddAccountMenu({
  required BuildContext context,
  QrImportService importService = const QrImportService(),
}) {
  final isWide = MediaQuery.sizeOf(context).width >= 640;
  if (isWide) {
    return showDialog<ParsedOtpAuthUri>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: VigilKeyColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: VigilKeyColors.borderSubtle),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: _AddAccountMenuContent(importService: importService),
        ),
      ),
    );
  }

  return showModalBottomSheet<ParsedOtpAuthUri>(
    context: context,
    isScrollControlled: true,
    backgroundColor: VigilKeyColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (sheetContext) => _AddAccountMenuContent(
      importService: importService,
    ),
  );
}

/// Contenido interactivo del menú "Agregar Cuenta (+)" con atajos Ctrl+V / Cmd+V.
class _AddAccountMenuContent extends StatefulWidget {
  const _AddAccountMenuContent({required this.importService});

  final QrImportService importService;

  @override
  State<_AddAccountMenuContent> createState() => _AddAccountMenuContentState();
}

/// Estado local del menú para gestionar carga de imagen, errores y atajos de teclado.
class _AddAccountMenuContentState extends State<_AddAccountMenuContent> {
  bool _isBusy = false;
  String? _errorMessage;

  /// Abre la cámara nativa para escanear un QR en Android o macOS.
  Future<void> _scanWithCamera() async {
    if (!widget.importService.isCameraSupported) {
      setState(() {
        _errorMessage =
            'El escaneo por cámara está habilitado en Android y macOS. '
            'En Windows usa "Subir imagen / captura" o pega con Ctrl+V.';
      });
      return;
    }

    final parsed = await Navigator.of(context).push<ParsedOtpAuthUri>(
      MaterialPageRoute<ParsedOtpAuthUri>(
        builder: (_) => const CameraQrScannerScreen(),
      ),
    );

    if (parsed != null && mounted) {
      Navigator.of(context).pop<ParsedOtpAuthUri>(parsed);
    }
  }

  /// Permite elegir una imagen o captura de pantalla y decodificar el código QR.
  Future<void> _pickImageFile() async {
    await _runImportAction(() => widget.importService.pickImageFileAndDecode());
  }

  /// Lee una captura de imagen o URI desde el portapapeles (`Ctrl+V` / `Cmd+V`).
  Future<void> _pasteFromClipboard() async {
    await _runImportAction(
      () => widget.importService.pasteFromClipboardAndDecode(),
    );
  }

  /// Abre el formulario de ingreso manual de clave secreta Base32.
  Future<void> _enterManually() async {
    final parsed = await showDialog<ParsedOtpAuthUri>(
      context: context,
      builder: (_) => const ManualAccountDialog(),
    );

    if (parsed != null && mounted) {
      Navigator.of(context).pop<ParsedOtpAuthUri>(parsed);
    }
  }

  /// Ejecuta una operación de importación mostrando estado de carga y errores legibles.
  Future<void> _runImportAction(
    Future<ParsedOtpAuthUri?> Function() action,
  ) async {
    if (_isBusy) {
      return;
    }
    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });

    try {
      final parsed = await action();
      if (parsed != null && mounted) {
        Navigator.of(context).pop<ParsedOtpAuthUri>(parsed);
      }
    } on FormatException catch (error) {
      if (mounted) {
        setState(() => _errorMessage = error.message);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _errorMessage =
              'No se pudo procesar el código QR. Verifica que la imagen sea nítida.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isCameraAvailable = widget.importService.isCameraSupported;
    final shortcutLabel = widget.importService.isDesktopPlatform
        ? 'Ctrl+V / Cmd+V'
        : 'Portapapeles';

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyV, control: true): () {
          unawaited(_pasteFromClipboard());
        },
        const SingleActivator(LogicalKeyboardKey.keyV, meta: true): () {
          unawaited(_pasteFromClipboard());
        },
      },
      child: Focus(
        autofocus: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Icon(
                    Icons.add_moderator_outlined,
                    color: VigilKeyColors.primary,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Agregar cuenta 2FA',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: VigilKeyColors.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cerrar',
                    onPressed: _isBusy ? null : () => Navigator.of(context).pop(),
                    icon: const Icon(
                      Icons.close,
                      color: VigilKeyColors.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'Tu clave secreta se cifra localmente con AES-256-GCM antes de guardarse.',
                style: TextStyle(
                  fontSize: 12,
                  color: VigilKeyColors.textSecondary,
                ),
              ),
              const SizedBox(height: 16),
              if (_errorMessage != null) ...<Widget>[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: VigilKeyColors.danger.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: VigilKeyColors.danger.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Text(
                    _errorMessage!,
                    style: const TextStyle(
                      color: VigilKeyColors.textPrimary,
                      fontSize: 12,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              if (_isBusy) ...<Widget>[
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: CircularProgressIndicator(
                      color: VigilKeyColors.primary,
                    ),
                  ),
                ),
              ] else ...<Widget>[
                _OptionTile(
                  icon: Icons.qr_code_scanner,
                  title: 'Escanear QR con cámara',
                  subtitle: isCameraAvailable
                      ? 'Usa la cámara del dispositivo (Android / macOS)'
                      : 'Disponible en Android y macOS; usa imagen o Ctrl+V en Windows',
                  enabled: isCameraAvailable,
                  onTap: _scanWithCamera,
                ),
                const SizedBox(height: 10),
                _OptionTile(
                  icon: Icons.image_search_outlined,
                  title: 'Subir imagen o captura de QR',
                  subtitle: 'Decodifica PNG, JPG o captura sin usar cámara',
                  onTap: _pickImageFile,
                ),
                const SizedBox(height: 10),
                _OptionTile(
                  icon: Icons.content_paste_go_outlined,
                  title: 'Pegar captura del portapapeles ($shortcutLabel)',
                  subtitle: 'Pega una captura de QR o una URI otpauth://',
                  onTap: _pasteFromClipboard,
                ),
                const SizedBox(height: 10),
                _OptionTile(
                  icon: Icons.keyboard_alt_outlined,
                  title: 'Ingresar clave secreta manualmente',
                  subtitle: 'Introduce el código Base32 y parámetros TOTP',
                  onTap: _enterManually,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Opción estilizada reutilizable dentro del menú "Agregar Cuenta (+)".
class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.enabled = true,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final foreground =
        enabled ? VigilKeyColors.textPrimary : VigilKeyColors.textSecondary;

    return Material(
      color: VigilKeyColors.background,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: VigilKeyColors.borderSubtle),
          ),
          child: Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: VigilKeyColors.primary.withValues(
                    alpha: enabled ? 0.14 : 0.05,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  icon,
                  color: enabled
                      ? VigilKeyColors.primary
                      : VigilKeyColors.textSecondary,
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: TextStyle(
                        color: foreground,
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: VigilKeyColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right,
                color: VigilKeyColors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
