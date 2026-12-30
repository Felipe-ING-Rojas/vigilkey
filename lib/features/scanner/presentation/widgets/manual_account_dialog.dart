// ============================================================================
// Archivo: lib/features/scanner/presentation/widgets/manual_account_dialog.dart
// Propósito: Mostrar el diálogo de ingreso manual de cuentas 2FA en VigilKey,
// admitiendo clave secreta Base32 o pegado directo de URI `otpauth://totp/...`
// junto con opciones de algoritmo (SHA1/SHA256/SHA512), dígitos (6/8) y periodo.
// ============================================================================

import 'package:flutter/material.dart';
import 'package:vigilkey/core/theme/vigilkey_theme.dart';
import 'package:vigilkey/core/totp/totp_service.dart';

/// Diálogo modal para registrar manualmente una cuenta TOTP validada.
class ManualAccountDialog extends StatefulWidget {
  /// Crea el diálogo inyectando opcionalmente [TotpService].
  const ManualAccountDialog({
    this.totpService = const TotpService(),
    super.key,
  });

  /// Servicio TOTP usado para validar la semilla Base32 o la URI ingresada.
  final TotpService totpService;

  @override
  State<ManualAccountDialog> createState() => _ManualAccountDialogState();
}

/// Estado interno del formulario manual de alta de cuenta 2FA.
class _ManualAccountDialogState extends State<ManualAccountDialog> {
  final _formKey = GlobalKey<FormState>();
  final _serviceController = TextEditingController();
  final _accountController = TextEditingController();
  final _secretController = TextEditingController();

  TotpAlgorithm _algorithm = TotpAlgorithm.sha1;
  int _digits = TotpService.defaultDigits;
  int _periodSeconds = TotpService.defaultPeriodSeconds;
  String? _validationError;

  @override
  void dispose() {
    _secretController.clear();
    _serviceController.dispose();
    _accountController.dispose();
    _secretController.dispose();
    super.dispose();
  }

  /// Valida el formulario y devuelve una [ParsedOtpAuthUri] lista para cifrar.
  void _submit() {
    setState(() => _validationError = null);

    final rawSecretOrUri = _secretController.text.trim();
    // Si el usuario pegó una URI completa `otpauth://totp/...`, la parsea directamente.
    if (rawSecretOrUri.toLowerCase().startsWith('otpauth://')) {
      try {
        final parsed = widget.totpService.parseOtpAuthUri(rawSecretOrUri);
        Navigator.of(context).pop<ParsedOtpAuthUri>(parsed);
        return;
      } on FormatException catch (error) {
        setState(() => _validationError = error.message);
        return;
      }
    }

    final formState = _formKey.currentState;
    if (formState == null || !formState.validate()) {
      return;
    }

    try {
      final normalizedSecret =
          widget.totpService.normalizeBase32Secret(rawSecretOrUri);
      final parsed = ParsedOtpAuthUri(
        serviceName: _serviceController.text.trim(),
        accountLabel: _accountController.text.trim(),
        secretBase32: normalizedSecret,
        algorithm: _algorithm,
        digits: _digits,
        periodSeconds: _periodSeconds,
      );
      Navigator.of(context).pop<ParsedOtpAuthUri>(parsed);
    } on FormatException catch (error) {
      setState(() => _validationError = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: VigilKeyColors.surface,
      title: const Text(
        'Ingreso manual de clave 2FA',
        style: TextStyle(
          color: VigilKeyColors.textPrimary,
          fontWeight: FontWeight.w700,
        ),
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (_validationError != null) ...<Widget>[
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: VigilKeyColors.danger.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: VigilKeyColors.danger.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Text(
                      _validationError!,
                      style: const TextStyle(
                        color: VigilKeyColors.textPrimary,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                TextFormField(
                  controller: _serviceController,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Servicio (ej. GitHub, Google, AWS)',
                    prefixIcon: Icon(Icons.apps_outlined),
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Ingresa el nombre del servicio.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _accountController,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Cuenta o correo (opcional)',
                    prefixIcon: Icon(Icons.alternate_email),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _secretController,
                  textInputAction: TextInputAction.done,
                  onFieldSubmitted: (_) => _submit(),
                  decoration: const InputDecoration(
                    labelText: 'Clave secreta Base32 o URI otpauth://',
                    hintText: 'Ej. JBSWY3DPEHPK3PXP',
                    prefixIcon: Icon(Icons.key_outlined),
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Ingresa la clave secreta Base32.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: DropdownButtonFormField<TotpAlgorithm>(
                        initialValue: _algorithm,
                        dropdownColor: VigilKeyColors.surface,
                        decoration: const InputDecoration(
                          labelText: 'Algoritmo',
                        ),
                        items: TotpAlgorithm.values
                            .map(
                              (algo) => DropdownMenuItem<TotpAlgorithm>(
                                value: algo,
                                child: Text(algo.uriValue),
                              ),
                            )
                            .toList(),
                        onChanged: (value) {
                          if (value != null) {
                            setState(() => _algorithm = value);
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: _digits,
                        dropdownColor: VigilKeyColors.surface,
                        decoration: const InputDecoration(
                          labelText: 'Dígitos',
                        ),
                        items: const <DropdownMenuItem<int>>[
                          DropdownMenuItem<int>(value: 6, child: Text('6 dígitos')),
                          DropdownMenuItem<int>(value: 8, child: Text('8 dígitos')),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setState(() => _digits = value);
                          }
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  initialValue: _periodSeconds,
                  dropdownColor: VigilKeyColors.surface,
                  decoration: const InputDecoration(
                    labelText: 'Periodo de rotación',
                  ),
                  items: const <DropdownMenuItem<int>>[
                    DropdownMenuItem<int>(value: 30, child: Text('30 segundos (estándar)')),
                    DropdownMenuItem<int>(value: 60, child: Text('60 segundos')),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setState(() => _periodSeconds = value);
                    }
                  },
                ),
              ],
            ),
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(
            'Cancelar',
            style: TextStyle(color: VigilKeyColors.textSecondary),
          ),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Guardar cuenta'),
        ),
      ],
    );
  }
}
