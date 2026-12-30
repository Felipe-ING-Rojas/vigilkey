// ============================================================================
// Archivo: lib/features/auth/presentation/controllers/auth_controller.dart
// Propósito: Gestionar el estado reactivo de la autenticación remota y el
// desbloqueo Zero-Knowledge de la bóveda para la capa de presentación.
// ============================================================================

import 'package:flutter/foundation.dart';
import 'package:vigilkey/core/errors/auth_exceptions.dart';
import 'package:vigilkey/core/errors/security_exceptions.dart';
import 'package:vigilkey/core/security/encryption_service.dart';
import 'package:vigilkey/features/auth/domain/entities/auth_user.dart';
import 'package:vigilkey/features/auth/domain/entities/vault_session_state.dart';
import 'package:vigilkey/features/auth/domain/repositories/auth_repository.dart';

/// Controlador de presentación que coordina Login, Registro y Desbloqueo de Bóveda.
class AuthController extends ChangeNotifier {
  /// Crea el controlador inyectando el contrato [AuthRepository].
  AuthController({required AuthRepository authRepository})
      : _authRepository = authRepository;

  final AuthRepository _authRepository;

  AuthUser? _currentUser;
  VaultSessionStatus _status = VaultSessionStatus.unauthenticated;
  bool _isLoading = false;
  String? _errorMessage;
  String? _infoMessage;

  /// Usuario actualmente autenticado, o `null` si no existe sesión activa.
  AuthUser? get currentUser => _currentUser;

  /// Estado actual de la sesión y del bloqueo local de la bóveda.
  VaultSessionStatus get status => _status;

  /// Indica si existe una operación asíncrona (auth o derivación KDF) en curso.
  bool get isLoading => _isLoading;

  /// Mensaje de error más reciente en español para mostrar en la interfaz.
  String? get errorMessage => _errorMessage;

  /// Mensaje informativo (por ejemplo, confirmación de registro) para la UI.
  String? get infoMessage => _infoMessage;

  /// Restaura la sesión existente al iniciar la app y determina si se requiere
  /// configurar o desbloquear la Contraseña Maestra.
  Future<void> initializeSession() async {
    await _runGuarded(() async {
      final user = await _authRepository.getCurrentUser();
      _currentUser = user;

      if (user == null) {
        _status = VaultSessionStatus.unauthenticated;
        return;
      }

      final hasMasterPassword =
          await _authRepository.hasMasterPasswordConfigured(user.id);
      _status = hasMasterPassword
          ? VaultSessionStatus.locked
          : VaultSessionStatus.needsMasterPasswordSetup;
    });
  }

  /// Inicia sesión con correo y contraseña y dirige al usuario al desbloqueo local.
  Future<bool> signIn({
    required String email,
    required String password,
  }) async {
    var succeeded = false;
    await _runGuarded(() async {
      final user = await _authRepository.signIn(
        email: email,
        password: password,
      );
      _currentUser = user;

      final hasMasterPassword =
          await _authRepository.hasMasterPasswordConfigured(user.id);
      _status = hasMasterPassword
          ? VaultSessionStatus.locked
          : VaultSessionStatus.needsMasterPasswordSetup;
      succeeded = true;
    });
    return succeeded;
  }

  /// Registra una nueva cuenta con correo, nombre completo y contraseña.
  Future<bool> signUp({
    required String email,
    required String fullName,
    required String password,
  }) async {
    var succeeded = false;
    await _runGuarded(() async {
      await _authRepository.signUp(
        email: email,
        fullName: fullName,
        password: password,
      );

      // Comprueba si Supabase dejó sesión activa o requiere confirmar correo primero.
      final activeUser = await _authRepository.getCurrentUser();
      if (activeUser == null) {
        _currentUser = null;
        _status = VaultSessionStatus.unauthenticated;
        _infoMessage =
            'Cuenta creada. Revisa tu correo electrónico para confirmarla y luego inicia sesión.';
      } else {
        _currentUser = activeUser;
        _status = VaultSessionStatus.needsMasterPasswordSetup;
        _infoMessage =
            'Cuenta creada correctamente. Ahora define tu Contraseña Maestra Zero-Knowledge.';
      }
      succeeded = true;
    });
    return succeeded;
  }

  /// Configura por primera vez la Contraseña Maestra local y desbloquea la bóveda.
  Future<bool> setupMasterPassword({
    required String masterPassword,
    VaultKdfAlgorithm algorithm = VaultKdfAlgorithm.argon2id,
  }) async {
    final user = _currentUser;
    if (user == null) {
      _errorMessage = 'Debes iniciar sesión antes de configurar la Contraseña Maestra.';
      notifyListeners();
      return false;
    }

    var succeeded = false;
    await _runGuarded(() async {
      await _authRepository.setupMasterPassword(
        userId: user.id,
        masterPassword: masterPassword,
        algorithm: algorithm,
      );
      _status = VaultSessionStatus.unlocked;
      succeeded = true;
    });
    return succeeded;
  }

  /// Desbloquea la bóveda validando la Contraseña Maestra localmente.
  Future<bool> unlockVault({required String masterPassword}) async {
    final user = _currentUser;
    if (user == null) {
      _errorMessage = 'No existe una sesión activa para desbloquear la bóveda.';
      notifyListeners();
      return false;
    }

    var succeeded = false;
    await _runGuarded(() async {
      await _authRepository.unlockVault(
        userId: user.id,
        masterPassword: masterPassword,
      );
      _status = VaultSessionStatus.unlocked;
      succeeded = true;
    });
    return succeeded;
  }

  /// Bloquea inmediatamente la bóveda limpiando la clave derivada de memoria.
  void lockVault() {
    _authRepository.lockVault();
    if (_currentUser != null) {
      _status = VaultSessionStatus.locked;
    }
    _errorMessage = null;
    notifyListeners();
  }

  /// Cierra la sesión actual de Supabase y limpia el estado local en memoria.
  Future<void> signOut() async {
    await _runGuarded(() async {
      await _authRepository.signOut();
      _currentUser = null;
      _status = VaultSessionStatus.unauthenticated;
    });
  }

  /// Limpia mensajes previos de error o información en la interfaz.
  void clearMessages() {
    _errorMessage = null;
    _infoMessage = null;
    notifyListeners();
  }

  /// Ejecuta una operación asíncrona controlando estado de carga y mapeo de errores.
  Future<void> _runGuarded(Future<void> Function() action) async {
    _isLoading = true;
    _errorMessage = null;
    _infoMessage = null;
    notifyListeners();

    try {
      await action();
    } on AuthFailureException catch (error) {
      _errorMessage = error.message;
    } on SecurityException catch (error) {
      _errorMessage = error.message;
    } catch (_) {
      _errorMessage = 'Ocurrió un error inesperado. Inténtalo de nuevo.';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }
}
