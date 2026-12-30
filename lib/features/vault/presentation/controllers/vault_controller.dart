// ============================================================================
// Archivo: lib/features/vault/presentation/controllers/vault_controller.dart
// Propósito: Coordinar el estado en memoria de la bóveda 2FA, el buscador en
// tiempo real, la actualización continua de los códigos TOTP y la
// sincronización offline-first con Supabase.
// ============================================================================

import 'dart:async';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import 'package:vigilkey/core/errors/security_exceptions.dart';
import 'package:vigilkey/core/totp/totp_service.dart';
import 'package:vigilkey/features/vault/domain/entities/vault_item.dart';
import 'package:vigilkey/features/vault/domain/repositories/vault_repository.dart';

/// Controlador reactivo del Dashboard principal de VigilKey.
class VaultController extends ChangeNotifier {
  /// Crea el controlador inyectando el repositorio offline-first y el motor TOTP.
  VaultController({
    required VaultRepository vaultRepository,
    TotpService totpService = const TotpService(),
    Uuid? uuid,
    bool startTicker = true,
  })  : _vaultRepository = vaultRepository,
        _totpService = totpService,
        _uuid = uuid ?? const Uuid() {
    if (startTicker) {
      _startClockTicker();
    }
  }

  final VaultRepository _vaultRepository;
  final TotpService _totpService;
  final Uuid _uuid;

  Timer? _ticker;
  DateTime _now = DateTime.now().toUtc();
  List<VaultItem> _items = <VaultItem>[];
  String _searchQuery = '';
  bool _isLoading = false;
  bool _isSyncing = false;
  bool _isOfflineMode = false;
  int _pendingSyncCount = 0;
  String? _statusMessage;
  String? _errorMessage;

  /// Todos los ítems descifrados actualmente en RAM (solo con bóveda abierta).
  List<VaultItem> get items => List<VaultItem>.unmodifiable(_items);

  /// Texto de búsqueda actual aplicado al dashboard.
  String get searchQuery => _searchQuery;

  /// Lista filtrada en tiempo real por nombre del servicio o etiqueta de cuenta.
  List<VaultItem> get filteredItems {
    final query = _searchQuery.trim().toLowerCase();
    if (query.isEmpty) {
      return items;
    }
    return _items.where((item) {
      return item.serviceName.toLowerCase().contains(query) ||
          item.accountLabel.toLowerCase().contains(query);
    }).toList(growable: false);
  }

  /// Instante UTC actual sincronizado con el temporizador de la interfaz.
  DateTime get currentUtcTime => _now;

  /// Indica carga inicial de la bóveda local.
  bool get isLoading => _isLoading;

  /// Indica si hay una sincronización en curso con Supabase.
  bool get isSyncing => _isSyncing;

  /// Indica si la última sincronización falló y se opera en modo sin conexión.
  bool get isOfflineMode => _isOfflineMode;

  /// Número de ítems pendientes de subir a la nube.
  int get pendingSyncCount => _pendingSyncCount;

  /// Mensaje discreto de estado (ej. modo offline o sincronización exitosa).
  String? get statusMessage => _statusMessage;

  /// Mensaje de error en español cuando falla una operación.
  String? get errorMessage => _errorMessage;

  /// Carga instantáneamente la bóveda desde caché cifrada local y luego sincroniza
  /// en segundo plano con Supabase (patrón offline-first).
  Future<void> loadAndSync({
    required String userId,
    required SecretKey vaultKey,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      // 1. Muestra de inmediato los códigos locales descifrados sin esperar red.
      _items = await _vaultRepository.loadLocalItems(
        userId: userId,
        vaultKey: vaultKey,
      );
      _pendingSyncCount = _items.where((item) => item.isPendingSync).length;
      _isLoading = false;
      notifyListeners();

      // 2. Sincroniza con Supabase si hay conectividad disponible.
      await syncNow(userId: userId, vaultKey: vaultKey);
    } on SecurityException catch (error) {
      _errorMessage = error.message;
      _isLoading = false;
      notifyListeners();
    } catch (_) {
      _errorMessage = 'No se pudo cargar la bóveda local cifrada.';
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Ejecuta una sincronización explícita de ítems cifrados con Supabase.
  Future<void> syncNow({
    required String userId,
    required SecretKey vaultKey,
  }) async {
    _isSyncing = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final result = await _vaultRepository.syncWithRemote(
        userId: userId,
        vaultKey: vaultKey,
      );
      _items = result.items;
      _isOfflineMode = !result.syncedWithCloud;
      _pendingSyncCount = result.pendingCount;
      _statusMessage = result.warningMessage;
    } on SecurityException catch (error) {
      _errorMessage = error.message;
    } catch (_) {
      _isOfflineMode = true;
      _statusMessage = 'Sin conexión: trabajando con la bóveda local cifrada.';
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  /// Agrega una nueva cuenta 2FA a partir de una URI `otpauth://totp/...` ya parseada.
  Future<bool> addAccountFromParsedUri({
    required String userId,
    required SecretKey vaultKey,
    required ParsedOtpAuthUri parsedUri,
  }) async {
    return addManualAccount(
      userId: userId,
      vaultKey: vaultKey,
      serviceName: parsedUri.serviceName,
      accountLabel: parsedUri.accountLabel,
      secretBase32: parsedUri.secretBase32,
      algorithm: parsedUri.algorithm,
      digits: parsedUri.digits,
      periodSeconds: parsedUri.periodSeconds,
    );
  }

  /// Valida la semilla Base32, cifra el secreto localmente y agrega la cuenta.
  Future<bool> addManualAccount({
    required String userId,
    required SecretKey vaultKey,
    required String serviceName,
    required String accountLabel,
    required String secretBase32,
    TotpAlgorithm algorithm = TotpAlgorithm.sha1,
    int digits = TotpService.defaultDigits,
    int periodSeconds = TotpService.defaultPeriodSeconds,
  }) async {
    _errorMessage = null;
    try {
      // Valida y normaliza la semilla Base32 antes de cifrarla o guardarla.
      final normalizedSecret = _totpService.normalizeBase32Secret(secretBase32);
      final trimmedService = serviceName.trim();
      if (trimmedService.isEmpty) {
        throw const FormatException('El nombre del servicio es obligatorio.');
      }

      final nowUtc = DateTime.now().toUtc();
      final newItem = VaultItem(
        id: _uuid.v4(),
        userId: userId,
        serviceName: trimmedService,
        accountLabel: accountLabel.trim(),
        secretBase32: normalizedSecret,
        algorithm: algorithm,
        digits: digits,
        periodSeconds: periodSeconds,
        createdAt: nowUtc,
        updatedAt: nowUtc,
      );

      final savedItem = await _vaultRepository.addItem(
        item: newItem,
        vaultKey: vaultKey,
      );

      _items = <VaultItem>[savedItem, ..._items];
      _pendingSyncCount = _items.where((item) => item.isPendingSync).length;
      _isOfflineMode = savedItem.isPendingSync;
      _statusMessage = savedItem.isPendingSync
          ? 'Guardado localmente (pendiente de sincronizar al recuperar conexión).'
          : 'Cuenta guardada y sincronizada cifrada con Supabase.';
      notifyListeners();
      return true;
    } on FormatException catch (error) {
      _errorMessage = error.message;
      notifyListeners();
      return false;
    } on SecurityException catch (error) {
      _errorMessage = error.message;
      notifyListeners();
      return false;
    } catch (_) {
      _errorMessage = 'No se pudo guardar la cuenta 2FA.';
      notifyListeners();
      return false;
    }
  }

  /// Elimina una cuenta de la bóveda local y propaga el borrado cuando hay red.
  Future<void> deleteAccount({
    required String userId,
    required String itemId,
    required SecretKey vaultKey,
  }) async {
    _errorMessage = null;
    try {
      await _vaultRepository.deleteItem(
        userId: userId,
        itemId: itemId,
        vaultKey: vaultKey,
      );
      _items = _items.where((item) => item.id != itemId).toList();
      notifyListeners();
    } catch (_) {
      _errorMessage = 'No se pudo eliminar la cuenta seleccionada.';
      notifyListeners();
    }
  }

  /// Genera la instantánea actual (código + barra de progreso) para una tarjeta.
  TotpCodeSnapshot snapshotFor(VaultItem item) {
    return _totpService.buildSnapshot(
      secretBase32: item.secretBase32,
      now: _now,
      digits: item.digits,
      periodSeconds: item.periodSeconds,
      algorithm: item.algorithm,
    );
  }

  /// Actualiza el filtro del buscador en tiempo real.
  void updateSearchQuery(String value) {
    if (_searchQuery == value) {
      return;
    }
    _searchQuery = value;
    notifyListeners();
  }

  /// Limpia todos los secretos descifrados de la memoria RAM al bloquear la bóveda.
  void clearInMemorySecrets() {
    _items = <VaultItem>[];
    _searchQuery = '';
    _statusMessage = null;
    _errorMessage = null;
    notifyListeners();
  }

  /// Inicia un temporizador ligero cada 250 ms para animar suavemente la cuenta regresiva.
  void _startClockTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      _now = DateTime.now().toUtc();
      if (_items.isNotEmpty) {
        notifyListeners();
      }
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _items = <VaultItem>[];
    super.dispose();
  }
}
