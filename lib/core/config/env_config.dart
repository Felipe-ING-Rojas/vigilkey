// ============================================================================
// Archivo: lib/core/config/env_config.dart
// Propósito: Centralizar la lectura segura de variables de entorno inyectadas
// en tiempo de compilación (`--dart-define`) para conectar con Supabase.
// Seguridad: Nunca almacena credenciales reales ni claves `service_role`.
// ============================================================================

/// Configuración inmutable del entorno de ejecución de VigilKey.
class EnvConfig {
  /// Constructor privado para evitar instanciación accidental.
  const EnvConfig._();

  /// URL del proyecto Supabase inyectada mediante `--dart-define=SUPABASE_URL=...`.
  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: '',
  );

  /// Clave pública `anon` (o publishable key) de Supabase inyectada por entorno.
  /// Nunca debe contener la clave privilegiada `service_role`.
  static const String supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: '',
  );

  /// Bandera de entorno para habilitar o deshabilitar el anuncio ligero de
  /// apertura (`--dart-define=ENABLE_ADS=true`). Por defecto es `false` para
  /// uso personal completamente libre de anuncios.
  static const bool enableAds = bool.fromEnvironment(
    'ENABLE_ADS',
    defaultValue: false,
  );

  /// Indica si las variables obligatorias de Supabase fueron provistas.
  static bool get isSupabaseConfigured =>
      supabaseUrl.trim().isNotEmpty && supabaseAnonKey.trim().isNotEmpty;

  /// Valida que la configuración mínima de Supabase esté disponible antes de
  /// inicializar el cliente remoto. Lanza [StateError] si falta alguna variable.
  static void validateOrThrow() {
    if (!isSupabaseConfigured) {
      throw StateError(
        'Faltan variables de entorno de Supabase. '
        'Ejecuta Flutter con --dart-define=SUPABASE_URL=... '
        'y --dart-define=SUPABASE_ANON_KEY=... (revisa .env.example).',
      );
    }
  }
}
