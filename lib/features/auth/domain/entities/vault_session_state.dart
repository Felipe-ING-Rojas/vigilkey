// ============================================================================
// Archivo: lib/features/auth/domain/entities/vault_session_state.dart
// Propósito: Modelar los estados de sesión y bloqueo Zero-Knowledge de la
// bóveda dentro del flujo de autenticación de VigilKey.
// ============================================================================

/// Estados posibles del ciclo de vida de autenticación y desbloqueo local.
enum VaultSessionStatus {
  /// No existe una sesión activa de Supabase; debe mostrarse Login/Registro.
  unauthenticated,

  /// El usuario inició sesión en Supabase, pero aún no configura su Contraseña
  /// Maestra Zero-Knowledge en este dispositivo.
  needsMasterPasswordSetup,

  /// El usuario inició sesión y ya tiene Contraseña Maestra configurada, pero
  /// la bóveda está bloqueada (no hay clave AES-256 cargada en memoria).
  locked,

  /// La Contraseña Maestra fue validada localmente y la clave derivada AES-256
  /// está disponible temporalmente en RAM para descifrar la bóveda.
  unlocked,
}
