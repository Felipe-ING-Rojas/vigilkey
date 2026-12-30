// ============================================================================
// Archivo: lib/core/errors/auth_exceptions.dart
// Propósito: Definir excepciones tipadas para el flujo de autenticación con
// Supabase y gestión de sesiones de VigilKey.
// ============================================================================

/// Excepción de dominio para errores de registro, inicio de sesión o cierre de sesión.
class AuthFailureException implements Exception {
  /// Crea una excepción de autenticación con un mensaje claro para la interfaz.
  const AuthFailureException(this.message, {this.code, this.cause});

  /// Mensaje descriptivo en español seguro para presentar al usuario.
  final String message;

  /// Código técnico opcional devuelto por Supabase o por la validación local.
  final String? code;

  /// Excepción original opcional para diagnóstico controlado.
  final Object? cause;

  @override
  String toString() => 'AuthFailureException($code): $message';
}
