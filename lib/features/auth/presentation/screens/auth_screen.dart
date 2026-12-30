// ============================================================================
// Archivo: lib/features/auth/presentation/screens/auth_screen.dart
// Propósito: Implementar la pantalla adaptable de Login y Registro (correo,
// nombre completo y contraseña) de VigilKey aplicando la paleta oficial Dark Mode.
// ============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:vigilkey/core/theme/vigilkey_theme.dart';
import 'package:vigilkey/features/auth/presentation/controllers/auth_controller.dart';

/// Pantalla unificada de inicio de sesión y creación de cuenta para VigilKey.
class AuthScreen extends StatefulWidget {
  /// Crea la pantalla recibiendo el [AuthController] encargado del flujo de sesión.
  const AuthScreen({
    required this.controller,
    super.key,
  });

  /// Controlador reactivo de autenticación y estado de bóveda.
  final AuthController controller;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

/// Estado interno del formulario de Login/Registro con validaciones locales.
class _AuthScreenState extends State<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _fullNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _isRegisterMode = false;
  bool _obscurePassword = true;

  @override
  void dispose() {
    _fullNameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  /// Alterna entre el modo de inicio de sesión y el modo de registro limpiando alertas.
  void _toggleAuthMode() {
    widget.controller.clearMessages();
    setState(() {
      _isRegisterMode = !_isRegisterMode;
    });
  }

  /// Valida el formulario y delega la operación de Login o Registro al controlador.
  Future<void> _submit() async {
    final formState = _formKey.currentState;
    if (formState == null || !formState.validate()) {
      return;
    }

    if (_isRegisterMode) {
      await widget.controller.signUp(
        email: _emailController.text,
        fullName: _fullNameController.text,
        password: _passwordController.text,
      );
      return;
    }

    await widget.controller.signIn(
      email: _emailController.text,
      password: _passwordController.text,
    );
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
              // Mantiene una proporción limpia tanto en Android como en Windows/macOS.
              constraints: const BoxConstraints(maxWidth: 440),
              child: AnimatedBuilder(
                animation: widget.controller,
                builder: (context, _) {
                  final isLoading = widget.controller.isLoading;
                  final errorMessage = widget.controller.errorMessage;
                  final infoMessage = widget.controller.infoMessage;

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
                              Icons.shield_outlined,
                              size: 44,
                              color: VigilKeyColors.primary,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _isRegisterMode
                                  ? 'Crear cuenta VigilKey'
                                  : 'Iniciar sesión en VigilKey',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w700,
                                color: VigilKeyColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Autenticador 2FA híbrido con cifrado Zero-Knowledge',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                color: VigilKeyColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 24),
                            if (errorMessage != null) ...<Widget>[
                              _StatusBanner(
                                message: errorMessage,
                                accentColor: VigilKeyColors.danger,
                                icon: Icons.error_outline,
                              ),
                              const SizedBox(height: 16),
                            ],
                            if (infoMessage != null) ...<Widget>[
                              _StatusBanner(
                                message: infoMessage,
                                accentColor: VigilKeyColors.primary,
                                icon: Icons.check_circle_outline,
                              ),
                              const SizedBox(height: 16),
                            ],
                            if (_isRegisterMode) ...<Widget>[
                              TextFormField(
                                controller: _fullNameController,
                                enabled: !isLoading,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'Nombre completo',
                                  prefixIcon: Icon(Icons.person_outline),
                                ),
                                validator: (value) {
                                  if (value == null || value.trim().length < 2) {
                                    return 'Ingresa tu nombre completo.';
                                  }
                                  return null;
                                },
                              ),
                              const SizedBox(height: 16),
                            ],
                            TextFormField(
                              controller: _emailController,
                              enabled: !isLoading,
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.next,
                              decoration: const InputDecoration(
                                labelText: 'Correo electrónico',
                                prefixIcon: Icon(Icons.email_outlined),
                              ),
                              validator: (value) {
                                final email = value?.trim() ?? '';
                                if (email.isEmpty || !email.contains('@')) {
                                  return 'Ingresa un correo electrónico válido.';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: _passwordController,
                              enabled: !isLoading,
                              obscureText: _obscurePassword,
                              textInputAction: _isRegisterMode
                                  ? TextInputAction.next
                                  : TextInputAction.done,
                              onFieldSubmitted: (_) {
                                if (!_isRegisterMode && !isLoading) {
                                  unawaited(_submit());
                                }
                              },
                              decoration: InputDecoration(
                                labelText: 'Contraseña de cuenta',
                                prefixIcon: const Icon(Icons.lock_outline),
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
                                if (value == null || value.length < 8) {
                                  return 'Mínimo 8 caracteres.';
                                }
                                return null;
                              },
                            ),
                            if (_isRegisterMode) ...<Widget>[
                              const SizedBox(height: 16),
                              TextFormField(
                                controller: _confirmPasswordController,
                                enabled: !isLoading,
                                obscureText: _obscurePassword,
                                textInputAction: TextInputAction.done,
                                onFieldSubmitted: (_) {
                                  if (!isLoading) {
                                    unawaited(_submit());
                                  }
                                },
                                decoration: const InputDecoration(
                                  labelText: 'Confirmar contraseña',
                                  prefixIcon: Icon(Icons.lock_reset_outlined),
                                ),
                                validator: (value) {
                                  if (value != _passwordController.text) {
                                    return 'Las contraseñas no coinciden.';
                                  }
                                  return null;
                                },
                              ),
                            ],
                            const SizedBox(height: 24),
                            FilledButton(
                              onPressed: isLoading ? null : _submit,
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
                                      _isRegisterMode
                                          ? 'Crear cuenta'
                                          : 'Iniciar sesión',
                                    ),
                            ),
                            const SizedBox(height: 12),
                            TextButton(
                              onPressed: isLoading ? null : _toggleAuthMode,
                              child: Text(
                                _isRegisterMode
                                    ? '¿Ya tienes cuenta? Inicia sesión'
                                    : '¿No tienes cuenta? Regístrate aquí',
                                style: const TextStyle(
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

/// Banner reutilizable para mostrar mensajes de estado o error en el formulario.
class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    required this.message,
    required this.accentColor,
    required this.icon,
  });

  final String message;
  final Color accentColor;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accentColor.withValues(alpha: 0.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, color: accentColor, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: VigilKeyColors.textPrimary,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
