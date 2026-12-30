// ============================================================================
// Archivo: lib/features/billing/presentation/screens/subscription_screen.dart
// Propósito: Implementar la pantalla oficial de suscripción anual de VigilKey
// conectada al botón discreto `"Sin anuncios · $1.50/año"` del Dashboard.
//
// Seguridad anti-piratería:
//   - Lee exclusivamente el estado real `is_ad_free` desde `public.subscriptions`
//     en Supabase (nunca desde preferencias locales editables).
//   - Explica con transparencia que la activación se valida por Webhook firmado
//     en servidor (Google Play Billing / Stripe / RevenueCat).
// ============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:vigilkey/core/theme/vigilkey_theme.dart';
import 'package:vigilkey/features/billing/presentation/controllers/subscription_controller.dart';

/// Pantalla de gestión y verificación del plan anual `"Sin anuncios · $1.50/año"`.
class SubscriptionScreen extends StatefulWidget {
  /// Crea la pantalla recibiendo el [SubscriptionController] y el [userId] actual.
  const SubscriptionScreen({
    required this.controller,
    required this.userId,
    this.onStartCheckout,
    super.key,
  });

  /// Controlador que consulta `public.subscriptions` en Supabase.
  final SubscriptionController controller;

  /// Identificador UUID del usuario autenticado.
  final String userId;

  /// Callback opcional para lanzar el checkout real (Google Play / Stripe / RevenueCat).
  final VoidCallback? onStartCheckout;

  @override
  State<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

/// Estado interno que refresca el estado real en servidor al abrir la pantalla.
class _SubscriptionScreenState extends State<SubscriptionScreen> {
  @override
  void initState() {
    super.initState();
    unawaited(widget.controller.refreshFromServer(widget.userId));
  }

  /// Formatea una fecha UTC en un formato legible `DD/MM/AAAA`.
  String _formatDate(DateTime date) {
    final local = date.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');
    return '$day/$month/${local.year}';
  }

  /// Maneja la acción del botón de suscripción anual ($1.50 USD/año).
  void _handleSubscribePressed() {
    if (widget.onStartCheckout != null) {
      widget.onStartCheckout!();
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Pasarela lista para conectar Google Play Billing / Stripe / RevenueCat '
          '(ver docs/MONETIZATION.md).',
          style: TextStyle(color: VigilKeyColors.textPrimary),
        ),
        behavior: SnackBarBehavior.floating,
        backgroundColor: VigilKeyColors.surface,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: VigilKeyColors.background,
      appBar: AppBar(
        backgroundColor: VigilKeyColors.background,
        foregroundColor: VigilKeyColors.textPrimary,
        surfaceTintColor: Colors.transparent,
        title: const Text('Suscripción VigilKey'),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: AnimatedBuilder(
                animation: widget.controller,
                builder: (context, _) {
                  final status = widget.controller.status;
                  final isAdFree = widget.controller.isAdFree;
                  final isLoading = widget.controller.isLoading;
                  final infoMessage = widget.controller.infoMessage;

                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: VigilKeyColors.premiumAccent
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: const Icon(
                                  Icons.shield,
                                  color: VigilKeyColors.premiumAccent,
                                  size: 28,
                                ),
                              ),
                              const SizedBox(width: 14),
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      'VigilKey Sin anuncios',
                                      style: TextStyle(
                                        color: VigilKeyColors.textPrimary,
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    SizedBox(height: 2),
                                    Text(
                                      '\$1.50 USD / año · Todas tus plataformas',
                                      style: TextStyle(
                                        color: VigilKeyColors.premiumAccent,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 20),
                          // Tarjeta de estado real verificado directamente desde Supabase.
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: VigilKeyColors.background,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isAdFree
                                    ? VigilKeyColors.primary
                                        .withValues(alpha: 0.6)
                                    : VigilKeyColors.borderSubtle,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Row(
                                  children: <Widget>[
                                    Icon(
                                      isAdFree
                                          ? Icons.verified_outlined
                                          : Icons.info_outline,
                                      size: 18,
                                      color: isAdFree
                                          ? VigilKeyColors.primary
                                          : VigilKeyColors.textSecondary,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      isAdFree
                                          ? 'Estado verificado: Plan Sin anuncios activo'
                                          : 'Estado verificado: Plan Gratuito',
                                      style: const TextStyle(
                                        color: VigilKeyColors.textPrimary,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  isAdFree
                                      ? (status.expiresAt != null
                                          ? 'Vigente hasta el ${_formatDate(status.expiresAt!)}.'
                                          : 'Suscripción activa verificada en Supabase.')
                                      : 'El cifrado Zero-Knowledge, tus códigos 2FA y la sincronización '
                                          'multiplataforma siempre son gratuitos.',
                                  style: const TextStyle(
                                    color: VigilKeyColors.textSecondary,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (infoMessage != null) ...<Widget>[
                            const SizedBox(height: 12),
                            Text(
                              infoMessage,
                              style: const TextStyle(
                                color: VigilKeyColors.warning,
                                fontSize: 12,
                              ),
                            ),
                          ],
                          const SizedBox(height: 20),
                          const _BenefitRow(
                            text:
                                'Elimina el anuncio ligero de apertura en Android, Windows y macOS.',
                          ),
                          const SizedBox(height: 10),
                          const _BenefitRow(
                            text:
                                'Validación segura en servidor vía Webhook (Google Play / Stripe / RevenueCat).',
                          ),
                          const SizedBox(height: 10),
                          const _BenefitRow(
                            text:
                                'Financia de forma transparente el desarrollo independiente de VigilKey.',
                          ),
                          const SizedBox(height: 24),
                          if (!isAdFree) ...<Widget>[
                            FilledButton.icon(
                              onPressed:
                                  isLoading ? null : _handleSubscribePressed,
                              style: FilledButton.styleFrom(
                                backgroundColor: VigilKeyColors.premiumAccent,
                                foregroundColor: VigilKeyColors.background,
                              ),
                              icon: const Icon(Icons.workspace_premium),
                              label: const Text(
                                'Activar Sin anuncios · \$1.50/año',
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],
                          OutlinedButton.icon(
                            onPressed: isLoading
                                ? null
                                : () => unawaited(
                                      widget.controller
                                          .refreshFromServer(widget.userId),
                                    ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: VigilKeyColors.textPrimary,
                              side: const BorderSide(
                                color: VigilKeyColors.borderSubtle,
                              ),
                              minimumSize: const Size.fromHeight(44),
                            ),
                            icon: isLoading
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: VigilKeyColors.primary,
                                    ),
                                  )
                                : const Icon(Icons.sync, size: 18),
                            label: const Text('Verificar estado en Supabase'),
                          ),
                        ],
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

/// Fila reutilizable de beneficio dentro de la pantalla de suscripción.
class _BenefitRow extends StatelessWidget {
  const _BenefitRow({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Icon(
          Icons.check_circle_outline,
          size: 18,
          color: VigilKeyColors.primary,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              color: VigilKeyColors.textPrimary,
              fontSize: 13,
            ),
          ),
        ),
      ],
    );
  }
}
