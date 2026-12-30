// ============================================================================
// Archivo: lib/features/auth/domain/repositories/auth_repository.dart
// Propósito: Definir el contrato de dominio para la autenticación remota
// (Login, Registro, Cierre de sesión) y el desbloqueo local Zero-Knowledge
// con Contraseña Maestra.
// ============================================================================

import 'package:cryptography/cryptography.dart';
import 'package:vigilkey/core/security/encryption_service.dart';
import 'package:vigilkey/features/auth/domain/entities/auth_user.dart';

/// Contrato abstracto del repositorio de autenticación y bóveda Zero-Knowledge.
abstract class AuthRepository {
  /// Devuelve el usuario actualmente autenticado, o `null` si no hay sesión activa.
  Future<AuthUser?> getCurrentUser();

  /// Inicia sesión con correo electrónico y contraseña de cuenta.
  /// La bóveda permanece bloqueada hasta validar la Contraseña Maestra local.
  Future<AuthUser> signIn({
    required String email,
    required String password,
  });

  /// Registra una nueva cuenta con correo, nombre completo y contraseña.
  /// La Contraseña Maestra se configura en un paso local posterior y nunca se
  /// envía en esta operación.
  Future<AuthUser> signUp({
    required String email,
    required String fullName,
    required String password,
  });

  /// Cierra la sesión remota y limpia inmediatamente la clave derivada en RAM.
  Future<void> signOut();

  /// Comprueba si el usuario ya tiene metadatos de Contraseña Maestra en este dispositivo.
  Future<bool> hasMasterPasswordConfigured(String userId);

  /// Configura por primera vez la Contraseña Maestra localmente, derivando la
  /// clave AES-256 y guardando únicamente la sal y el verificador cifrado.
  Future<void> setupMasterPassword({
    required String userId,
    required String masterPassword,
    VaultKdfAlgorithm algorithm = VaultKdfAlgorithm.argon2id,
  });

  /// Deriva la clave AES-256 desde [masterPassword] y verifica localmente el
  /// acceso a la bóveda sin consultar ni enviar la contraseña a Supabase.
  Future<void> unlockVault({
    required String userId,
    required String masterPassword,
  });

  /// Bloquea la bóveda eliminando de RAM la referencia a la clave derivada activa.
  void lockVault();

  /// Clave simétrica AES-256 activa únicamente mientras la bóveda está desbloqueada.
  SecretKey? get activeVaultKey;

  /// Indica si la bóveda se encuentra desbloqueada en la sesión actual.
  bool get isVaultUnlocked;
}
