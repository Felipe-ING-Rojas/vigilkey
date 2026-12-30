// ============================================================================
// Archivo: lib/core/errors/security_exceptions.dart
// Propósito: Definir la jerarquía de excepciones tipadas para el motor de
// cifrado Zero-Knowledge y el almacenamiento local seguro de VigilKey.
// ============================================================================

/// Excepción base para cualquier fallo relacionado con la seguridad local.
class SecurityException implements Exception {
  /// Crea una excepción de seguridad con un mensaje descriptivo en español.
  const SecurityException(this.message, {this.cause});

  /// Descripción legible del problema ocurrido.
  final String message;

  /// Error técnico subyacente opcional (sin exponer contraseñas ni secretos).
  final Object? cause;

  @override
  String toString() => 'SecurityException: $message';
}

/// Se lanza cuando la Contraseña Maestra no cumple las reglas mínimas de robustez.
class WeakMasterPasswordException extends SecurityException {
  /// Crea la excepción indicando qué requisito de fortaleza no se cumplió.
  const WeakMasterPasswordException(super.message);
}

/// Se lanza cuando ocurre un error durante la derivación de clave o el cifrado.
class EncryptionException extends SecurityException {
  /// Crea la excepción encapsulando el motivo del fallo de cifrado.
  const EncryptionException(super.message, {super.cause});
}

/// Se lanza cuando falla la autenticación GCM al descifrar (contraseña maestra
/// incorrecta, datos alterados o etiqueta `auth_tag` inválida).
class DecryptionAuthenticationException extends SecurityException {
  /// Crea la excepción indicando fallo de autenticidad o clave incorrecta.
  const DecryptionAuthenticationException(super.message, {super.cause});
}

/// Se lanza cuando la Contraseña Maestra ingresada no desbloquea la bóveda.
class InvalidMasterPasswordException extends SecurityException {
  /// Crea la excepción con un mensaje seguro para mostrar al usuario.
  const InvalidMasterPasswordException([
    super.message = 'La Contraseña Maestra es incorrecta.',
  ]);
}

/// Se lanza cuando se intenta operar sobre la bóveda sin haberla desbloqueado.
class VaultLockedException extends SecurityException {
  /// Crea la excepción indicando que se requiere desbloqueo previo.
  const VaultLockedException([
    super.message =
        'La bóveda está bloqueada. Ingresa tu Contraseña Maestra para continuar.',
  ]);
}

/// Se lanza cuando falla la lectura, escritura o borrado en el almacén seguro del SO.
class SecureStorageException extends SecurityException {
  /// Crea la excepción describiendo la operación fallida en el almacenamiento seguro.
  const SecureStorageException(super.message, {super.cause});
}
