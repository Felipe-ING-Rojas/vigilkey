// ============================================================================
// Archivo: lib/core/theme/vigilkey_theme.dart
// Propósito: Centralizar la paleta oficial Dark Mode de VigilKey y construir
// el `ThemeData` compartido por todas las pantallas y plataformas.
// ============================================================================

import 'package:flutter/material.dart';

/// Tokens oficiales de color de VigilKey (Dark Mode nativo).
class VigilKeyColors {
  /// Constructor privado para evitar instanciación.
  const VigilKeyColors._();

  /// Fondo principal de la aplicación (Deep Obsidian).
  static const Color background = Color(0xFF0B0F19);

  /// Superficie de tarjetas, formularios y contenedores (Slate Vault).
  static const Color surface = Color(0xFF131B2E);

  /// Color primario para acciones principales y estado TOTP activo >= 7s (Cyber Emerald).
  static const Color primary = Color(0xFF10B981);

  /// Color de advertencia para cuenta regresiva TOTP < 7s (Amber Pulse).
  static const Color warning = Color(0xFFF59E0B);

  /// Color crítico para cuenta regresiva TOTP < 3s y errores (Crimson Expire).
  static const Color danger = Color(0xFFEF4444);

  /// Color principal de textos y códigos TOTP (Ice White).
  static const Color textPrimary = Color(0xFFF8FAFC);

  /// Color secundario para subtítulos, correos y etiquetas (Muted Slate).
  static const Color textSecondary = Color(0xFF94A3B8);

  /// Color de acento para la suscripción sin anuncios (Gold Shield).
  static const Color premiumAccent = Color(0xFFFBBF24);

  /// Color sutil para bordes de tarjetas y campos de entrada.
  static const Color borderSubtle = Color(0xFF22304C);
}

/// Constructor del tema visual oficial en modo oscuro nativo de VigilKey.
class VigilKeyTheme {
  /// Constructor privado para evitar instanciación.
  const VigilKeyTheme._();

  /// Genera el [ThemeData] oficial basado en Material 3 con la paleta VigilKey.
  static ThemeData buildDarkTheme() {
    const colorScheme = ColorScheme.dark(
      primary: VigilKeyColors.primary,
      onPrimary: VigilKeyColors.background,
      secondary: VigilKeyColors.premiumAccent,
      onSecondary: VigilKeyColors.background,
      surface: VigilKeyColors.surface,
      onSurface: VigilKeyColors.textPrimary,
      error: VigilKeyColors.danger,
      onError: VigilKeyColors.textPrimary,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: VigilKeyColors.background,
      cardTheme: CardThemeData(
        color: VigilKeyColors.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: VigilKeyColors.borderSubtle),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: VigilKeyColors.background,
        labelStyle: const TextStyle(color: VigilKeyColors.textSecondary),
        hintStyle: const TextStyle(color: VigilKeyColors.textSecondary),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: VigilKeyColors.borderSubtle),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(
            color: VigilKeyColors.primary,
            width: 1.5,
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: VigilKeyColors.danger),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(
            color: VigilKeyColors.danger,
            width: 1.5,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: VigilKeyColors.primary,
          foregroundColor: VigilKeyColors.background,
          minimumSize: const Size.fromHeight(48),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }
}
