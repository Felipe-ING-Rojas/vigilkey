// ============================================================================
// Archivo: lib/features/vault/presentation/widgets/vault_token_card.dart
// Propósito: Renderizar cada tarjeta TOTP del Dashboard de VigilKey aplicando
// la paleta oficial Dark Mode (`#131B2E`), tipografía tabular para el código,
// barra de progreso reactiva (`#10B981` -> `#F59E0B` <7s -> `#EF4444` <3s)
// y copiado con un solo toque/clic.
// ============================================================================

import 'package:flutter/material.dart';
import 'package:vigilkey/core/theme/vigilkey_theme.dart';
import 'package:vigilkey/core/totp/totp_service.dart';
import 'package:vigilkey/features/vault/domain/entities/vault_item.dart';

/// Tarjeta individual de un código 2FA dentro de la bóveda de VigilKey.
class VaultTokenCard extends StatelessWidget {
  /// Crea la tarjeta recibiendo el ítem descifrado y su instantánea TOTP actual.
  const VaultTokenCard({
    required this.item,
    required this.snapshot,
    required this.onCopyCode,
    required this.onDeleteRequested,
    super.key,
  });

  /// Cuenta 2FA mostrada en la tarjeta.
  final VaultItem item;

  /// Código TOTP vigente y estado del temporizador de 30 s.
  final TotpCodeSnapshot snapshot;

  /// Callback ejecutado al tocar o hacer clic en la tarjeta para copiar el código.
  final ValueChanged<String> onCopyCode;

  /// Callback invocado cuando el usuario solicita eliminar esta cuenta.
  final VoidCallback onDeleteRequested;

  /// Resuelve el color semántico de estado según los segundos restantes:
  ///   - `< 3s`  : `#EF4444` (Crimson Expire)
  ///   - `< 7s`  : `#F59E0B` (Amber Pulse)
  ///   - `>= 7s` : `#10B981` (Cyber Emerald)
  static Color resolveTimerColor(int secondsRemaining) {
    if (secondsRemaining < 3) {
      return VigilKeyColors.danger;
    }
    if (secondsRemaining < 7) {
      return VigilKeyColors.warning;
    }
    return VigilKeyColors.primary;
  }

  @override
  Widget build(BuildContext context) {
    final timerColor = resolveTimerColor(snapshot.secondsRemaining);

    return Material(
      color: VigilKeyColors.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: () => onCopyCode(snapshot.code),
        borderRadius: BorderRadius.circular(16),
        splashColor: timerColor.withValues(alpha: 0.14),
        highlightColor: timerColor.withValues(alpha: 0.06),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: snapshot.secondsRemaining < 3
                  ? VigilKeyColors.danger.withValues(alpha: 0.55)
                  : VigilKeyColors.borderSubtle,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              // Encabezado: servicio, etiqueta de cuenta, indicador offline y menú.
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Flexible(
                              child: Text(
                                item.serviceName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: VigilKeyColors.textPrimary,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (item.isPendingSync) ...<Widget>[
                              const SizedBox(width: 6),
                              const Tooltip(
                                message: 'Guardado localmente, pendiente de sincronizar',
                                child: Icon(
                                  Icons.cloud_upload_outlined,
                                  size: 15,
                                  color: VigilKeyColors.warning,
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (item.accountLabel.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 2),
                          Text(
                            item.accountLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: VigilKeyColors.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Opciones de la cuenta',
                    color: VigilKeyColors.surface,
                    icon: const Icon(
                      Icons.more_vert,
                      size: 18,
                      color: VigilKeyColors.textSecondary,
                    ),
                    onSelected: (value) {
                      if (value == 'copy') {
                        onCopyCode(snapshot.code);
                      } else if (value == 'delete') {
                        onDeleteRequested();
                      }
                    },
                    itemBuilder: (context) => const <PopupMenuEntry<String>>[
                      PopupMenuItem<String>(
                        value: 'copy',
                        child: Text(
                          'Copiar código',
                          style: TextStyle(color: VigilKeyColors.textPrimary),
                        ),
                      ),
                      PopupMenuItem<String>(
                        value: 'delete',
                        child: Text(
                          'Eliminar cuenta',
                          style: TextStyle(color: VigilKeyColors.danger),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              // Código TOTP grande con dígitos tabulares para evitar saltos visuales.
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Expanded(
                    child: Text(
                      snapshot.formattedCode,
                      style: TextStyle(
                        color: snapshot.secondsRemaining < 3
                            ? VigilKeyColors.danger
                            : VigilKeyColors.textPrimary,
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 2.0,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: timerColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${snapshot.secondsRemaining}s',
                      style: TextStyle(
                        color: timerColor,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              // Barra de progreso lineal que transiciona de Emerald -> Amber -> Crimson.
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: snapshot.progressRemaining,
                  minHeight: 5,
                  backgroundColor: VigilKeyColors.background,
                  valueColor: AlwaysStoppedAnimation<Color>(timerColor),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
