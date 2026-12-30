// ============================================================================
// Archivo: lib/features/vault/domain/entities/vault_item.dart
// Propósito: Definir la entidad de dominio [VaultItem] que representa una
// cuenta 2FA (TOTP) descifrada únicamente en memoria RAM mientras la bóveda
// permanece desbloqueada.
// ============================================================================

import 'dart:convert';

import 'package:vigilkey/core/totp/totp_service.dart';

/// Entidad inmutable que representa una cuenta 2FA en la bóveda de VigilKey.
class VaultItem {
  /// Crea una instancia inmutable de [VaultItem].
  const VaultItem({
    required this.id,
    required this.userId,
    required this.serviceName,
    required this.accountLabel,
    required this.secretBase32,
    this.algorithm = TotpAlgorithm.sha1,
    this.digits = TotpService.defaultDigits,
    this.periodSeconds = TotpService.defaultPeriodSeconds,
    required this.createdAt,
    required this.updatedAt,
    this.isPendingSync = false,
  });

  /// Identificador UUID v4 único del registro (`vault_items.id`).
  final String id;

  /// Identificador UUID del propietario (`vault_items.user_id`).
  final String userId;

  /// Nombre visible del servicio (por ejemplo, `GitHub`, `AWS`).
  final String serviceName;

  /// Etiqueta o correo asociado a la cuenta (por ejemplo, `dev@vigilkey.app`).
  final String accountLabel;

  /// Semilla TOTP en Base32. Solo existe en texto plano en RAM y se cifra con
  /// AES-256-GCM antes de cualquier guardado local o sincronización a Supabase.
  final String secretBase32;

  /// Algoritmo HMAC del código TOTP (`SHA1`, `SHA256` o `SHA512`).
  final TotpAlgorithm algorithm;

  /// Número de dígitos del código TOTP (`6` u `8`).
  final int digits;

  /// Duración de la ventana de rotación en segundos (estándar `30`).
  final int periodSeconds;

  /// Fecha y hora UTC de creación.
  final DateTime createdAt;

  /// Fecha y hora UTC de la última actualización.
  final DateTime updatedAt;

  /// Indica si el registro tiene cambios pendientes de subir a Supabase.
  final bool isPendingSync;

  /// Serializa únicamente los campos secretos a JSON para cifrarlos dentro de
  /// `encrypted_blob` mediante AES-256-GCM.
  String toEncryptedSecretJson() {
    return jsonEncode(<String, dynamic>{
      'secret': secretBase32,
      'algorithm': algorithm.uriValue,
      'digits': digits,
      'period': periodSeconds,
    });
  }

  /// Devuelve una copia del registro actualizando únicamente los campos indicados.
  VaultItem copyWith({
    String? id,
    String? userId,
    String? serviceName,
    String? accountLabel,
    String? secretBase32,
    TotpAlgorithm? algorithm,
    int? digits,
    int? periodSeconds,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool? isPendingSync,
  }) {
    return VaultItem(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      serviceName: serviceName ?? this.serviceName,
      accountLabel: accountLabel ?? this.accountLabel,
      secretBase32: secretBase32 ?? this.secretBase32,
      algorithm: algorithm ?? this.algorithm,
      digits: digits ?? this.digits,
      periodSeconds: periodSeconds ?? this.periodSeconds,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isPendingSync: isPendingSync ?? this.isPendingSync,
    );
  }
}
