// ============================================================================
// Archivo: lib/features/auth/domain/entities/auth_user.dart
// Propósito: Definir la entidad inmutable de dominio que representa al usuario
// autenticado en VigilKey, desacoplada del SDK de Supabase.
// ============================================================================

/// Entidad de dominio para el perfil autenticado de un usuario de VigilKey.
class AuthUser {
  /// Crea una instancia inmutable de [AuthUser].
  const AuthUser({
    required this.id,
    required this.email,
    required this.fullName,
    required this.createdAt,
  });

  /// Identificador único UUID del usuario (`auth.users.id` / `profiles.id`).
  final String id;

  /// Correo electrónico registrado del usuario.
  final String email;

  /// Nombre completo del usuario mostrado en su perfil.
  final String fullName;

  /// Fecha y hora UTC de creación de la cuenta.
  final DateTime createdAt;

  /// Devuelve una copia del usuario actualizando únicamente los campos indicados.
  AuthUser copyWith({
    String? id,
    String? email,
    String? fullName,
    DateTime? createdAt,
  }) {
    return AuthUser(
      id: id ?? this.id,
      email: email ?? this.email,
      fullName: fullName ?? this.fullName,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}
