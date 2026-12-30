// ============================================================================
// Archivo: lib/main.dart
// Propósito: Punto de entrada principal de VigilKey. Inicializa Supabase desde
// variables de entorno `--dart-define`, configura el tema oficial Dark Mode y
// coordina autenticación, bóveda offline-first, guardián de seguridad
// (inactividad + advertencia root/jailbreak), `AdManager` y pantalla de
// suscripción verificada en servidor.
// ============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vigilkey/core/config/env_config.dart';
import 'package:vigilkey/core/security/encryption_service.dart';
import 'package:vigilkey/core/security/secure_storage_service.dart';
import 'package:vigilkey/core/security/security_guard.dart';
import 'package:vigilkey/core/theme/vigilkey_theme.dart';
import 'package:vigilkey/features/auth/data/repositories/supabase_auth_repository.dart';
import 'package:vigilkey/features/auth/domain/entities/vault_session_state.dart';
import 'package:vigilkey/features/auth/presentation/controllers/auth_controller.dart';
import 'package:vigilkey/features/auth/presentation/screens/auth_screen.dart';
import 'package:vigilkey/features/auth/presentation/screens/master_unlock_screen.dart';
import 'package:vigilkey/features/billing/data/repositories/supabase_subscription_repository.dart';
import 'package:vigilkey/features/billing/data/services/ad_manager.dart';
import 'package:vigilkey/features/billing/presentation/controllers/subscription_controller.dart';
import 'package:vigilkey/features/billing/presentation/screens/subscription_screen.dart';
import 'package:vigilkey/features/vault/data/repositories/offline_first_vault_repository.dart';
import 'package:vigilkey/features/vault/presentation/controllers/vault_controller.dart';
import 'package:vigilkey/features/vault/presentation/screens/vault_dashboard_screen.dart';

/// Función de arranque principal de VigilKey.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Inicializa Supabase únicamente si fueron provistas las variables `--dart-define`.
  if (EnvConfig.isSupabaseConfigured) {
    await Supabase.initialize(
      url: EnvConfig.supabaseUrl,
      publishableKey: EnvConfig.supabaseAnonKey,
    );
  }

  runApp(const VigilKeyApp());
}

/// Widget raíz de VigilKey que aplica el tema Dark Mode y resuelve la pantalla
/// activa según la configuración de entorno y el estado Zero-Knowledge.
class VigilKeyApp extends StatelessWidget {
  /// Crea la aplicación raíz de VigilKey.
  const VigilKeyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'VigilKey',
      debugShowCheckedModeBanner: false,
      theme: VigilKeyTheme.buildDarkTheme(),
      home: EnvConfig.isSupabaseConfigured
          ? const _VigilKeyRootShell()
          : const _MissingEnvScreen(),
    );
  }
}

/// Contenedor principal que conecta autenticación, bóveda, seguridad y facturación.
class _VigilKeyRootShell extends StatefulWidget {
  const _VigilKeyRootShell();

  @override
  State<_VigilKeyRootShell> createState() => _VigilKeyRootShellState();
}

/// Estado raíz que vigila inactividad del usuario y coordina los controladores.
class _VigilKeyRootShellState extends State<_VigilKeyRootShell> {
  late final EncryptionService _encryptionService;
  late final SecureStorageService _secureStorage;
  late final SupabaseAuthRepository _authRepository;
  late final AuthController _authController;
  late final VaultController _vaultController;
  late final SecurityGuard _securityGuard;
  late final SubscriptionController _subscriptionController;

  VaultSessionStatus _lastHandledStatus = VaultSessionStatus.unauthenticated;

  @override
  void initState() {
    super.initState();
    final supabaseClient = Supabase.instance.client;

    _encryptionService = EncryptionService();
    _secureStorage = SecureStorageService();
    _authRepository = SupabaseAuthRepository(
      supabaseClient: supabaseClient,
      encryptionService: _encryptionService,
      secureStorage: _secureStorage,
    );
    _authController = AuthController(authRepository: _authRepository);
    _vaultController = VaultController(
      vaultRepository: OfflineFirstVaultRepository(
        encryptionService: _encryptionService,
        secureStorage: _secureStorage,
        remoteDataSource: SupabaseVaultRemoteDataSource(supabaseClient),
      ),
    );
    _securityGuard = SecurityGuard(secureStorage: _secureStorage);
    _subscriptionController = SubscriptionController(
      subscriptionRepository: SupabaseSubscriptionRepository(supabaseClient),
      adManager: AdManager(),
    );

    _authController.addListener(_onAuthStateChanged);
    unawaited(_bootstrap());
  }

  /// Ejecuta la inicialización de integridad móvil y restauración de sesión.
  Future<void> _bootstrap() async {
    await _securityGuard.initialize();
    await _authController.initializeSession();
  }

  /// Sincroniza el guardián de inactividad y el estado de suscripción cuando
  /// cambia el estado de sesión/desbloqueo de la bóveda.
  void _onAuthStateChanged() {
    final currentStatus = _authController.status;
    if (currentStatus == _lastHandledStatus) {
      return;
    }
    _lastHandledStatus = currentStatus;

    final user = _authController.currentUser;
    if (currentStatus == VaultSessionStatus.unlocked && user != null) {
      // Inicia vigilancia de inactividad y consulta estado real `is_ad_free` en Supabase.
      _securityGuard.startMonitoring(onAutoLock: _handleAutoLock);
      unawaited(
        _subscriptionController.refreshFromServer(
          user.id,
          evaluateAppOpenAd: true,
        ),
      );
      return;
    }

    // Ante bloqueo o cierre de sesión, detiene el temporizador y limpia secretos en RAM.
    _securityGuard.stopMonitoring();
    _vaultController.clearInMemorySecrets();
    if (currentStatus == VaultSessionStatus.unauthenticated) {
      _subscriptionController.reset();
    }
  }

  /// Bloquea automáticamente la bóveda al cumplirse el periodo de inactividad,
  /// cerrando primero cualquier diálogo o pantalla secundaria abierta.
  void _handleAutoLock() {
    if (mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
    _vaultController.clearInMemorySecrets();
    _authController.lockVault();
  }

  /// Abre la pantalla oficial de suscripción conectada al estado real en Supabase.
  void _openSubscriptionScreen(String userId) {
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => SubscriptionScreen(
            controller: _subscriptionController,
            userId: userId,
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _authController.removeListener(_onAuthStateChanged);
    _securityGuard.dispose();
    _vaultController.dispose();
    _subscriptionController.dispose();
    _authController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      onKeyEvent: (_, __) {
        _securityGuard.recordUserActivity();
        return KeyEventResult.ignored;
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _securityGuard.recordUserActivity(),
        onPointerMove: (_) => _securityGuard.recordUserActivity(),
        child: AnimatedBuilder(
          animation: Listenable.merge(<Listenable>[
            _authController,
            _subscriptionController,
          ]),
          builder: (context, _) {
            final user = _authController.currentUser;
            final vaultKey = _authRepository.activeVaultKey;

            switch (_authController.status) {
              case VaultSessionStatus.unauthenticated:
                return AuthScreen(controller: _authController);
              case VaultSessionStatus.needsMasterPasswordSetup:
              case VaultSessionStatus.locked:
                return MasterUnlockScreen(controller: _authController);
              case VaultSessionStatus.unlocked:
                if (user == null || vaultKey == null) {
                  return MasterUnlockScreen(controller: _authController);
                }
                return VaultDashboardScreen(
                  controller: _vaultController,
                  userId: user.id,
                  vaultKey: vaultKey,
                  securityGuard: _securityGuard,
                  isAdFree: _subscriptionController.isAdFree,
                  onLockVault: _handleAutoLock,
                  onUpgradeAdFree: () => _openSubscriptionScreen(user.id),
                );
            }
          },
        ),
      ),
    );
  }
}

/// Pantalla de aviso claro cuando la app se ejecutó sin variables `--dart-define`.
class _MissingEnvScreen extends StatelessWidget {
  const _MissingEnvScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: VigilKeyColors.background,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: const DecoratedBox(
              decoration: BoxDecoration(
                color: VigilKeyColors.surface,
                borderRadius: BorderRadius.all(Radius.circular(16)),
              ),
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      Icons.settings_suggest_outlined,
                      size: 44,
                      color: VigilKeyColors.warning,
                    ),
                    SizedBox(height: 12),
                    Text(
                      'Falta configuración de Supabase',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: VigilKeyColors.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 8),
                    Text(
                      'Ejecuta VigilKey pasando --dart-define=SUPABASE_URL=... '
                      'y --dart-define=SUPABASE_ANON_KEY=... (revisa .env.example '
                      'y docs/BUILD_SECURE.md).',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: VigilKeyColors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
