// ============================================================================
// Archivo: lib/features/vault/presentation/screens/vault_dashboard_screen.dart
// Propósito: Implementar el Dashboard principal adaptable de VigilKey para
// Android (1 columna) y Windows/macOS (grilla 2–3 columnas) con buscador en
// tiempo real, copiado en un toque/clic ("Copiado"), menú "Agregar Cuenta (+)",
// estado offline-first y botón discreto "Sin anuncios · $1.50/año" en #FBBF24.
// ============================================================================

import 'dart:async';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vigilkey/core/security/security_guard.dart';
import 'package:vigilkey/core/theme/vigilkey_theme.dart';
import 'package:vigilkey/features/scanner/data/services/qr_import_service.dart';
import 'package:vigilkey/features/scanner/presentation/widgets/add_account_sheet.dart';
import 'package:vigilkey/features/vault/domain/entities/vault_item.dart';
import 'package:vigilkey/features/vault/presentation/controllers/vault_controller.dart';
import 'package:vigilkey/features/vault/presentation/widgets/vault_token_card.dart';

/// Dashboard principal de la bóveda 2FA de VigilKey.
class VaultDashboardScreen extends StatefulWidget {
  /// Crea el dashboard conectado al [VaultController] y a la sesión desbloqueada.
  const VaultDashboardScreen({
    required this.controller,
    required this.userId,
    required this.vaultKey,
    required this.onLockVault,
    this.securityGuard,
    this.isAdFree = false,
    this.onUpgradeAdFree,
    this.importService = const QrImportService(),
    super.key,
  });

  /// Controlador que gestiona los ítems descifrados, búsqueda y temporizador TOTP.
  final VaultController controller;

  /// Identificador UUID del usuario propietario de la bóveda abierta.
  final String userId;

  /// Clave simétrica AES-256 derivada localmente y activa únicamente en RAM.
  final SecretKey vaultKey;

  /// Acción para bloquear la bóveda y limpiar la llave derivada de memoria.
  final VoidCallback onLockVault;

  /// Guardián opcional de seguridad (advertencia root/jailbreak y bloqueo por inactividad).
  final SecurityGuard? securityGuard;

  /// Indica si el usuario ya cuenta con la suscripción anual sin anuncios.
  final bool isAdFree;

  /// Callback opcional para abrir el flujo de suscripción sin anuncios.
  final VoidCallback? onUpgradeAdFree;

  /// Servicio de importación QR utilizado por el menú "Agregar Cuenta (+)".
  final QrImportService importService;

  @override
  State<VaultDashboardScreen> createState() => _VaultDashboardScreenState();
}

/// Estado del Dashboard gestionando buscador, atajos de teclado y notificaciones.
class _VaultDashboardScreenState extends State<VaultDashboardScreen> {
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    unawaited(
      widget.controller.loadAndSync(
        userId: widget.userId,
        vaultKey: widget.vaultKey,
      ),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  /// Copia el código TOTP al portapapeles y muestra una notificación discreta "Copiado".
  Future<void> _copyCode(String rawCode) async {
    await Clipboard.setData(ClipboardData(text: rawCode));
    if (!mounted) {
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: const Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.check_circle_outline,
              color: VigilKeyColors.primary,
              size: 18,
            ),
            SizedBox(width: 8),
            Text(
              'Copiado',
              style: TextStyle(
                color: VigilKeyColors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(milliseconds: 1400),
        backgroundColor: VigilKeyColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: VigilKeyColors.borderSubtle),
        ),
        width: 170,
      ),
    );
  }

  /// Abre el menú "Agregar Cuenta (+)" y guarda cifrada la cuenta resultante.
  Future<void> _openAddAccountMenu() async {
    final parsed = await showAddAccountMenu(
      context: context,
      importService: widget.importService,
    );
    if (parsed == null || !mounted) {
      return;
    }

    final saved = await widget.controller.addAccountFromParsedUri(
      userId: widget.userId,
      vaultKey: widget.vaultKey,
      parsedUri: parsed,
    );

    if (saved && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Cuenta "${parsed.serviceName}" agregada a tu bóveda.'),
          behavior: SnackBarBehavior.floating,
          backgroundColor: VigilKeyColors.surface,
        ),
      );
    }
  }

  /// Solicita confirmación antes de eliminar una cuenta 2FA de la bóveda.
  Future<void> _confirmDelete(VaultItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: VigilKeyColors.surface,
        title: const Text(
          'Eliminar cuenta 2FA',
          style: TextStyle(color: VigilKeyColors.textPrimary),
        ),
        content: Text(
          '¿Deseas eliminar "${item.serviceName}" de tu bóveda? '
          'Asegúrate de haber desactivado 2FA o guardado tus códigos de respaldo.',
          style: const TextStyle(color: VigilKeyColors.textSecondary),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text(
              'Cancelar',
              style: TextStyle(color: VigilKeyColors.textSecondary),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: VigilKeyColors.danger,
              foregroundColor: VigilKeyColors.textPrimary,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await widget.controller.deleteAccount(
        userId: widget.userId,
        itemId: item.id,
        vaultKey: widget.vaultKey,
      );
    }
  }

  /// Maneja la pulsación del botón discreto "Sin anuncios · $1.50/año".
  void _handleAdFreeTap() {
    if (widget.onUpgradeAdFree != null) {
      widget.onUpgradeAdFree!();
      return;
    }

    unawaited(
      showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: VigilKeyColors.surface,
          title: const Row(
            children: <Widget>[
              Icon(
                Icons.workspace_premium_outlined,
                color: VigilKeyColors.premiumAccent,
              ),
              SizedBox(width: 8),
              Text(
                'VigilKey Sin anuncios',
                style: TextStyle(color: VigilKeyColors.textPrimary),
              ),
            ],
          ),
          content: const Text(
            'Elimina los anuncios y apoya el desarrollo independiente de VigilKey '
            'por solo \$1.50/año. Tu arquitectura Zero-Knowledge y sincronización '
            'cifrada siempre estarán incluidas.',
            style: TextStyle(color: VigilKeyColors.textSecondary),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text(
                'Cerrar',
                style: TextStyle(color: VigilKeyColors.primary),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Calcula el número de columnas adaptables según el ancho disponible:
  ///   - `< 640 px` (Android)           : 1 columna
  ///   - `640 px – 1024 px` (escritorio): 2 columnas
  ///   - `> 1024 px` (escritorio amplio): 3 columnas
  static int resolveColumnCount(double maxWidth) {
    if (maxWidth > 1024) {
      return 3;
    }
    if (maxWidth >= 640) {
      return 2;
    }
    return 1;
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        // Atajo de escritorio Ctrl+F / Cmd+F para enfocar el buscador en tiempo real.
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
          _searchFocusNode.requestFocus();
        },
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true): () {
          _searchFocusNode.requestFocus();
        },
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final columns = resolveColumnCount(constraints.maxWidth);
          final isMobile = columns == 1;

          return Scaffold(
            backgroundColor: VigilKeyColors.background,
            appBar: AppBar(
              backgroundColor: VigilKeyColors.background,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              title: const Row(
                children: <Widget>[
                  Icon(
                    Icons.shield_outlined,
                    color: VigilKeyColors.primary,
                    size: 24,
                  ),
                  SizedBox(width: 10),
                  Text(
                    'VigilKey',
                    style: TextStyle(
                      color: VigilKeyColors.textPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: 20,
                    ),
                  ),
                ],
              ),
              actions: <Widget>[
                AnimatedBuilder(
                  animation: widget.controller,
                  builder: (context, _) => IconButton(
                    tooltip: 'Sincronizar bóveda cifrada',
                    onPressed: widget.controller.isSyncing
                        ? null
                        : () => unawaited(
                              widget.controller.syncNow(
                                userId: widget.userId,
                                vaultKey: widget.vaultKey,
                              ),
                            ),
                    icon: widget.controller.isSyncing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: VigilKeyColors.primary,
                            ),
                          )
                        : Icon(
                            widget.controller.isOfflineMode
                                ? Icons.cloud_off_outlined
                                : Icons.sync,
                            color: widget.controller.isOfflineMode
                                ? VigilKeyColors.warning
                                : VigilKeyColors.textSecondary,
                          ),
                  ),
                ),
                if (!isMobile) ...<Widget>[
                  const SizedBox(width: 4),
                  FilledButton.icon(
                    onPressed: _openAddAccountMenu,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Agregar Cuenta'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 38),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                if (widget.securityGuard != null)
                  AnimatedBuilder(
                    animation: widget.securityGuard!,
                    builder: (context, _) =>
                        PopupMenuButton<InactivityLockTimeout>(
                      tooltip:
                          'Bloqueo automático (${widget.securityGuard!.timeout.label})',
                      color: VigilKeyColors.surface,
                      icon: const Icon(
                        Icons.timer_outlined,
                        color: VigilKeyColors.textSecondary,
                      ),
                      onSelected: (selected) => unawaited(
                        widget.securityGuard!.updateTimeout(selected),
                      ),
                      itemBuilder: (context) => InactivityLockTimeout.values
                          .map(
                            (option) => PopupMenuItem<InactivityLockTimeout>(
                              value: option,
                              child: Row(
                                children: <Widget>[
                                  Icon(
                                    option == widget.securityGuard!.timeout
                                        ? Icons.radio_button_checked
                                        : Icons.radio_button_off,
                                    size: 16,
                                    color:
                                        option == widget.securityGuard!.timeout
                                            ? VigilKeyColors.primary
                                            : VigilKeyColors.textSecondary,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Bloquear en ${option.label}',
                                    style: const TextStyle(
                                      color: VigilKeyColors.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                IconButton(
                  tooltip: 'Bloquear bóveda',
                  onPressed: () {
                    widget.controller.clearInMemorySecrets();
                    widget.onLockVault();
                  },
                  icon: const Icon(
                    Icons.lock_outline,
                    color: VigilKeyColors.textSecondary,
                  ),
                ),
                const SizedBox(width: 8),
              ],
            ),
            floatingActionButton: isMobile
                ? FloatingActionButton.extended(
                    onPressed: _openAddAccountMenu,
                    backgroundColor: VigilKeyColors.primary,
                    foregroundColor: VigilKeyColors.background,
                    icon: const Icon(Icons.add),
                    label: const Text(
                      'Agregar Cuenta',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  )
                : null,
            body: SafeArea(
              child: Column(
                children: <Widget>[
                  // Banner no bloqueante de advertencia si el dispositivo móvil presenta root/jailbreak.
                  if (widget.securityGuard != null)
                    AnimatedBuilder(
                      animation: widget.securityGuard!,
                      builder: (context, _) {
                        if (!widget.securityGuard!.shouldShowIntegrityWarning) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: VigilKeyColors.warning
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: VigilKeyColors.warning
                                    .withValues(alpha: 0.55),
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                const Icon(
                                  Icons.warning_amber_rounded,
                                  color: VigilKeyColors.warning,
                                  size: 20,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    widget.securityGuard!.integrityReport
                                            .warningMessage ??
                                        'Dispositivo móvil con indicios de root/jailbreak.',
                                    style: const TextStyle(
                                      color: VigilKeyColors.textPrimary,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Ocultar aviso',
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(),
                                  onPressed: widget
                                      .securityGuard!.dismissIntegrityWarning,
                                  icon: const Icon(
                                    Icons.close,
                                    size: 16,
                                    color: VigilKeyColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  // Barra de búsqueda en tiempo real y avisos discretos de sincronización.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        TextField(
                          controller: _searchController,
                          focusNode: _searchFocusNode,
                          onChanged: widget.controller.updateSearchQuery,
                          style: const TextStyle(
                            color: VigilKeyColors.textPrimary,
                          ),
                          decoration: InputDecoration(
                            hintText: 'Buscar servicio o cuenta...',
                            prefixIcon: const Icon(
                              Icons.search,
                              color: VigilKeyColors.textSecondary,
                            ),
                            suffixIcon: AnimatedBuilder(
                              animation: widget.controller,
                              builder: (context, _) {
                                if (widget.controller.searchQuery.isEmpty) {
                                  return const SizedBox.shrink();
                                }
                                return IconButton(
                                  tooltip: 'Limpiar búsqueda',
                                  onPressed: () {
                                    _searchController.clear();
                                    widget.controller.updateSearchQuery('');
                                  },
                                  icon: const Icon(
                                    Icons.close,
                                    color: VigilKeyColors.textSecondary,
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        AnimatedBuilder(
                          animation: widget.controller,
                          builder: (context, _) {
                            final error = widget.controller.errorMessage;
                            final isOffline = widget.controller.isOfflineMode;
                            final pending = widget.controller.pendingSyncCount;

                            if (error == null && !isOffline && pending == 0) {
                              return const SizedBox.shrink();
                            }

                            final bannerColor = error != null
                                ? VigilKeyColors.danger
                                : VigilKeyColors.warning;
                            final bannerText = error ??
                                (pending > 0
                                    ? 'Modo local: $pending cuenta(s) pendiente(s) de sincronizar.'
                                    : 'Sin conexión: mostrando códigos descifrados localmente.');

                            return Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: bannerColor.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: bannerColor.withValues(alpha: 0.4),
                                  ),
                                ),
                                child: Text(
                                  bannerText,
                                  style: const TextStyle(
                                    color: VigilKeyColors.textPrimary,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  // Lista / grilla adaptable de tarjetas TOTP.
                  Expanded(
                    child: AnimatedBuilder(
                      animation: widget.controller,
                      builder: (context, _) {
                        if (widget.controller.isLoading) {
                          return const Center(
                            child: CircularProgressIndicator(
                              color: VigilKeyColors.primary,
                            ),
                          );
                        }

                        final items = widget.controller.filteredItems;
                        if (items.isEmpty) {
                          return _EmptyVaultState(
                            hasSearchQuery:
                                widget.controller.searchQuery.isNotEmpty,
                            onAddAccount: _openAddAccountMenu,
                          );
                        }

                        if (columns == 1) {
                          return ListView.separated(
                            padding: const EdgeInsets.fromLTRB(20, 4, 20, 92),
                            itemCount: items.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 12),
                            itemBuilder: (context, index) {
                              final item = items[index];
                              return VaultTokenCard(
                                item: item,
                                snapshot: widget.controller.snapshotFor(item),
                                onCopyCode: (code) =>
                                    unawaited(_copyCode(code)),
                                onDeleteRequested: () =>
                                    unawaited(_confirmDelete(item)),
                              );
                            },
                          );
                        }

                        return GridView.builder(
                          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: columns,
                            crossAxisSpacing: 14,
                            mainAxisSpacing: 14,
                            mainAxisExtent: 168,
                          ),
                          itemCount: items.length,
                          itemBuilder: (context, index) {
                            final item = items[index];
                            return VaultTokenCard(
                              item: item,
                              snapshot: widget.controller.snapshotFor(item),
                              onCopyCode: (code) => unawaited(_copyCode(code)),
                              onDeleteRequested: () =>
                                  unawaited(_confirmDelete(item)),
                            );
                          },
                        );
                      },
                    ),
                  ),
                  // Pie discreto con indicador Zero-Knowledge y botón "Sin anuncios · $1.50/año".
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 10,
                    ),
                    decoration: const BoxDecoration(
                      border: Border(
                        top: BorderSide(color: VigilKeyColors.borderSubtle),
                      ),
                    ),
                    child: Row(
                      children: <Widget>[
                        const Icon(
                          Icons.verified_user_outlined,
                          size: 15,
                          color: VigilKeyColors.textSecondary,
                        ),
                        const SizedBox(width: 6),
                        const Expanded(
                          child: Text(
                            'Bóveda cifrada localmente (AES-256-GCM)',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: VigilKeyColors.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        if (!widget.isAdFree)
                          _AdFreeDiscreetButton(onTap: _handleAdFreeTap),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Botón discreto oficial en el pie del Dashboard con el texto exacto
/// `"Sin anuncios · $1.50/año"` en color `#FBBF24` (Gold Shield).
class _AdFreeDiscreetButton extends StatelessWidget {
  const _AdFreeDiscreetButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: VigilKeyColors.surface,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: VigilKeyColors.premiumAccent.withValues(alpha: 0.45),
            ),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.shield,
                size: 14,
                color: VigilKeyColors.premiumAccent,
              ),
              SizedBox(width: 6),
              Text(
                'Sin anuncios · \$1.50/año',
                style: TextStyle(
                  color: VigilKeyColors.premiumAccent,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Estado vacío claro cuando no existen cuentas registradas o sin coincidencias.
class _EmptyVaultState extends StatelessWidget {
  const _EmptyVaultState({
    required this.hasSearchQuery,
    required this.onAddAccount,
  });

  final bool hasSearchQuery;
  final VoidCallback onAddAccount;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              hasSearchQuery ? Icons.search_off : Icons.enhanced_encryption_outlined,
              size: 48,
              color: VigilKeyColors.textSecondary,
            ),
            const SizedBox(height: 12),
            Text(
              hasSearchQuery
                  ? 'No se encontraron cuentas con ese filtro.'
                  : 'Tu bóveda 2FA está lista',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: VigilKeyColors.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              hasSearchQuery
                  ? 'Prueba con otro nombre de servicio o correo.'
                  : 'Agrega tu primera cuenta escaneando un QR, subiendo una captura o pegando con Ctrl+V.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: VigilKeyColors.textSecondary,
                fontSize: 13,
              ),
            ),
            if (!hasSearchQuery) ...<Widget>[
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: onAddAccount,
                icon: const Icon(Icons.add),
                label: const Text('Agregar Cuenta'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(180, 44),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
