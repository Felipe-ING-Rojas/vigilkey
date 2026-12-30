// ============================================================================
// Archivo: lib/features/auth/presentation/screens/master_unlock_screen.dart
// Propósito: Implementar la pantalla de configuración inicial y desbloqueo de
// la bóveda Zero-Knowledge mediante la Contraseña Maestra local del usuario.
// ============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:vigilkey/core/security/encryption_service.dart';
import 'package:vigilkey/core/theme/vigilkey_theme.dart';
import 'package:vigilkey/features/auth/domain/entities/vault_session_state.dart';
import 'package:vigilkey/features/auth/presentation/controllers/auth_controller.dart';

/// Pantalla dedicada a configurar o desbloquear la bóveda con Contraseña Maestra.
///
/// La Contraseña Maestra ingresada aquí se procesa únicamente en el dispositivo
/// para derivar la clave AES-256 en memoria y jamás se envía a Supabase.
class MasterUnlockScreen extends StatefulWidget {
  /// Crea la pantalla conectada al [AuthController].
  const MasterUnlockScreen({
    required this.controller,
    super.key,
  });

  /// Controlador que expone el estado de bloqueo y operaciones Zero-Knowledge.
  final AuthController controller;

  @override
  State<MasterUnlockScreen> createState() => _MasterUnlockScreenState();
}

/// Estado local del formulario de Contraseña Maestra.
class _MasterUnlockScreenState extends State<MasterUnlockScreen> {
  final _formKey = GlobalKey<FormState>();
  final _masterPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _obscurePassword = true;

  @override
  void dispose() {
    // Limpia los controladores de texto al destruir la pantalla.
    _masterPasswordController.clear();
    _confirmPasswordController.clear();
    _masterPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  /// Valida y ejecuta la configuración inicial o el desbloqueo de la bóveda.
  Future<void> _handleSubmit(bool isInitialSetup) async {
    final formState = _formKey.currentState;
    if (formState == null || !formState.validate()) {
      return;
    }

    final masterPassword = _masterPasswordController.text;
    final bool unlocked;
    if (isInitialSetup) {
      unlocked = await widget.controller.setupMasterPassword(
        masterPassword: masterPassword,
      );
    } else {
      unlocked = await widget.controller.unlockVault(
        masterPassword: masterPassword,
      );
    }

    // Borra la Contraseña Maestra del campo inmediatamente al desbloquear.
    if (unlocked && mounted) {
      _masterPasswordController.clear();
      _confirmPasswordController.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: VigilKeyColors.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: AnimatedBuilder(
                animation: widget.controller,
                builder: (context, _) {
                  final isInitialSetup = widget.controller.status ==
                      VaultSessionStatus.needsMasterPasswordSetup;
                  final isLoading = widget.controller.isLoading;
                  final errorMessage = widget.controller.errorMessage;
                  final userEmail = widget.controller.currentUser?.email ?? '';

                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            const Icon(
                              Icons.vpn_key_outlined,
                              size: 44,
                              color: VigilKeyColors.primary,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              isInitialSetup
                                  ? 'Configura tu Contraseña Maestra'
                                  : 'Desbloquear bóveda',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w700,
                                color: VigilKeyColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              userEmail.isNotEmpty
                                  ? 'Sesión activa: $userEmail'
                                  : 'Protección local Zero-Knowledge',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 13,
                                color: VigilKeyColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: VigilKeyColors.background,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: VigilKeyColors.borderSubtle,
                                ),
                              ),
                              child: const Text(
                                'Arquitectura Zero-Knowledge: tu Contraseña Maestra '
                                'nunca se envía a Supabase. Si la pierdes, nadie podrá '
                                'descifrar tus códigos 2FA.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: VigilKeyColors.textSecondary,
                                  height: 1.4,
                                ),
                              ),
                            ),
                            const SizedBox(height: 20),
                            if (errorMessage != null) ...<Widget>[
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: VigilKeyColors.danger
                                      .withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: VigilKeyColors.danger
                                        .withValues(alpha: 0.5),
                                  ),
                                ),
                                child: Text(
                                  errorMessage,
                                  style: const TextStyle(
                                    color: VigilKeyColors.textPrimary,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                            ],
                            TextFormField(
                              controller: _masterPasswordController,
                              enabled: !isLoading,
                              obscureText: _obscurePassword,
                              textInputAction: isInitialSetup
                                  ? TextInputAction.next
                                  : TextInputAction.done,
                              onFieldSubmitted: (_) {
                                if (!isInitialSetup && !isLoading) {
                                  unawaited(_handleSubmit(false));
                                }
                              },
                              decoration: InputDecoration(
                                labelText: 'Contraseña Maestra',
                                prefixIcon: const Icon(Icons.key_outlined),
                                suffixIcon: IconButton(
                                  tooltip: _obscurePassword
                                      ? 'Mostrar contraseña'
                                      : 'Ocultar contraseña',
                                  onPressed: () {
                                    setState(() {
                                      _obscurePassword = !_obscurePassword;
                                    });
                                  },
                                  icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                  ),
                                ),
                              ),
                              validator: (value) {
                                if (value == null || value.isEmpty) {
                                  return 'Ingresa tu Contraseña Maestra.';
                                }
                                if (isInitialSetup &&
                                    value.length <
                                        EncryptionService
                                            .minMasterPasswordLength) {
                                  return 'Debe tener al menos '
                                      '${EncryptionService.minMasterPasswordLength} caracteres.';
                                }
                                return null;
                              },
                            ),
                            if (isInitialSetup) ...<Widget>[
                              const SizedBox(height: 16),
                              TextFormField(
                                controller: _confirmPasswordController,
                                enabled: !isLoading,
                                obscureText: _obscurePassword,
                                textInputAction: TextInputAction.done,
                                onFieldSubmitted: (_) {
                                  if (!isLoading) {
                                    unawaited(_handleSubmit(true));
                                  }
                                },
                                decoration: const InputDecoration(
                                  labelText: 'Confirmar Contraseña Maestra',
                                  prefixIcon: Icon(Icons.verified_user_outlined),
                                ),
                                validator: (value) {
                                  if (value != _masterPasswordController.text) {
                                    return 'Las contraseñas maestras no coinciden.';
                                  }
                                  return null;
                                },
                              ),
                            ],
                            const SizedBox(height: 24),
                            FilledButton(
                              onPressed: isLoading
                                  ? null
                                  : () => _handleSubmit(isInitialSetup),
                              child: isLoading
                                  ? const SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: VigilKeyColors.background,
                                      ),
                                    )
                                  : Text(
                                      isInitialSetup
                                          ? 'Guardar y desbloquear bóveda'
                                          : 'Desbloquear bóveda',
                                    ),
                            ),
                            const SizedBox(height: 12),
                            TextButton(
                              onPressed:
                                  isLoading ? null : widget.controller.signOut,
                              child: const Text(
                                'Cerrar sesión y cambiar de cuenta',
                                style: TextStyle(
                                  color: VigilKeyColors.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
