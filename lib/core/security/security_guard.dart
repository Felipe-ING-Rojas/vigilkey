// ============================================================================
// Archivo: lib/core/security/security_guard.dart
// Propósito: Implementar el guardián de seguridad en tiempo de ejecución de
// VigilKey:
//   1. Detección heurística de root/jailbreak en dispositivos móviles (solo
//      muestra una advertencia informativa sin bloquear el acceso legítimo).
//   2. Bloqueo automático de la bóveda por inactividad configurable (1, 5 o
//      15 minutos), vigilando tanto la actividad interactiva como el paso de
//      la aplicación a segundo plano.
// ============================================================================

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:vigilkey/core/security/secure_storage_service.dart';

/// Intervalos permitidos para el bloqueo automático de la bóveda por inactividad.
enum InactivityLockTimeout {
  /// Bloqueo estricto tras 1 minuto sin interacción.
  oneMinute(minutes: 1, label: '1 minuto'),

  /// Equilibrio recomendado entre seguridad y comodidad (5 minutos).
  fiveMinutes(minutes: 5, label: '5 minutos'),

  /// Intervalo extendido para sesiones largas en escritorio (15 minutos).
  fifteenMinutes(minutes: 15, label: '15 minutos');

  /// Crea una opción de tiempo de inactividad con su etiqueta en español.
  const InactivityLockTimeout({
    required this.minutes,
    required this.label,
  });

  /// Cantidad de minutos de inactividad antes de bloquear la bóveda.
  final int minutes;

  /// Etiqueta legible para mostrar en ajustes o menú del Dashboard.
  final String label;

  /// Duración equivalente lista para temporizadores y comparaciones temporales.
  Duration get duration => Duration(minutes: minutes);

  /// Reconstruye el valor desde minutos persistidos; usa 5 minutos como respaldo seguro.
  static InactivityLockTimeout fromMinutes(int? minutes) {
    for (final option in InactivityLockTimeout.values) {
      if (option.minutes == minutes) {
        return option;
      }
    }
    return InactivityLockTimeout.fiveMinutes;
  }
}

/// Resultado inmutable de la evaluación heurística de integridad del dispositivo.
class DeviceIntegrityReport {
  /// Crea un reporte de integridad indicando señales detectadas y mensaje de aviso.
  const DeviceIntegrityReport({
    required this.isCompromised,
    required this.wasMobileChecked,
    this.detectedIndicators = const <String>[],
    this.warningMessage,
  });

  /// `true` si se detectaron indicios de root (Android) o jailbreak (iOS).
  final bool isCompromised;

  /// `true` si la verificación aplicó a un dispositivo móvil; `false` en escritorio.
  final bool wasMobileChecked;

  /// Lista técnica resumida de señales detectadas (sin datos personales).
  final List<String> detectedIndicators;

  /// Advertencia clara en español para presentar al usuario en móvil (no bloqueante).
  final String? warningMessage;
}

/// Contrato abstracto para sondear indicios de root/jailbreak, facilitando
/// pruebas unitarias deterministas sin depender del sistema de archivos real.
abstract class DeviceIntegrityProbe {
  /// Ejecuta la inspección heurística y devuelve un [DeviceIntegrityReport].
  Future<DeviceIntegrityReport> inspect();
}

/// Implementación por defecto de [DeviceIntegrityProbe] basada en señales
/// estándar de Android (root / Magisk / `test-keys`) e iOS (jailbreak).
/// En Windows, macOS y Linux no emite falsos positivos.
class DefaultDeviceIntegrityProbe implements DeviceIntegrityProbe {
  /// Crea el sondeador nativo de integridad móvil.
  const DefaultDeviceIntegrityProbe();

  /// Rutas frecuentes de binarios o artefactos de root en Android.
  static const List<String> _androidRootPaths = <String>[
    '/system/app/Superuser.apk',
    '/sbin/su',
    '/system/bin/su',
    '/system/xbin/su',
    '/data/local/xbin/su',
    '/data/local/bin/su',
    '/su/bin/su',
    '/sbin/magisk',
    '/system/bin/.ext/.su',
  ];

  /// Rutas frecuentes de artefactos de jailbreak en iOS.
  static const List<String> _iosJailbreakPaths = <String>[
    '/Applications/Cydia.app',
    '/Applications/Sileo.app',
    '/Library/MobileSubstrate/MobileSubstrate.dylib',
    '/bin/bash',
    '/usr/sbin/sshd',
    '/private/var/lib/apt/',
  ];

  @override
  Future<DeviceIntegrityReport> inspect() async {
    // La detección de root/jailbreak aplica exclusivamente a dispositivos móviles.
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) {
      return const DeviceIntegrityReport(
        isCompromised: false,
        wasMobileChecked: false,
      );
    }

    final indicators = <String>[];

    if (Platform.isAndroid) {
      for (final path in _androidRootPaths) {
        if (_safePathExists(path)) {
          indicators.add('android_root_path:$path');
        }
      }
      if (_androidHasTestKeys()) {
        indicators.add('android_build_test_keys');
      }
    } else if (Platform.isIOS) {
      for (final path in _iosJailbreakPaths) {
        if (_safePathExists(path)) {
          indicators.add('ios_jailbreak_path:$path');
        }
      }
    }

    if (indicators.isEmpty) {
      return const DeviceIntegrityReport(
        isCompromised: false,
        wasMobileChecked: true,
      );
    }

    return DeviceIntegrityReport(
      isCompromised: true,
      wasMobileChecked: true,
      detectedIndicators: List<String>.unmodifiable(indicators),
      warningMessage:
          'Advertencia de seguridad: este dispositivo móvil presenta indicios de '
          'root o jailbreak. Tus códigos 2FA podrían quedar expuestos a otras apps '
          'con privilegios elevados.',
    );
  }

  /// Comprueba la existencia de un archivo o directorio tolerando restricciones SELinux.
  bool _safePathExists(String path) {
    try {
      return File(path).existsSync() || Directory(path).existsSync();
    } catch (_) {
      return false;
    }
  }

  /// Verifica si `/system/build.prop` reporta una compilación firmada con `test-keys`.
  bool _androidHasTestKeys() {
    try {
      final buildProp = File('/system/build.prop');
      if (!buildProp.existsSync()) {
        return false;
      }
      final content = buildProp.readAsStringSync();
      return content.contains('ro.build.tags=test-keys');
    } catch (_) {
      return false;
    }
  }
}

/// Guardián central de seguridad en tiempo de ejecución para VigilKey.
///
/// Gestiona:
///   - La advertencia no bloqueante de root/jailbreak en móvil.
///   - El temporizador de bloqueo automático por inactividad (1, 5 o 15 minutos).
///   - La verificación inmediata al regresar desde segundo plano.
class SecurityGuard extends ChangeNotifier with WidgetsBindingObserver {
  /// Inicializa el guardián con sondeador de integridad, almacenamiento y reloj inyectables.
  SecurityGuard({
    DeviceIntegrityProbe integrityProbe = const DefaultDeviceIntegrityProbe(),
    SecureStorageRepository? secureStorage,
    InactivityLockTimeout initialTimeout = InactivityLockTimeout.fiveMinutes,
    DateTime Function()? clock,
    bool observeLifecycle = true,
  })  : _integrityProbe = integrityProbe,
        _secureStorage = secureStorage,
        _timeout = initialTimeout,
        _clock = clock ?? (() => DateTime.now().toUtc()),
        _observeLifecycle = observeLifecycle {
    _lastActivityUtc = _clock();
    if (_observeLifecycle) {
      WidgetsBinding.instance.addObserver(this);
    }
  }

  /// Clave en almacenamiento seguro para recordar la preferencia de inactividad.
  static const String _timeoutStorageKey = 'vigilkey.security.inactivity_minutes';

  final DeviceIntegrityProbe _integrityProbe;
  final SecureStorageRepository? _secureStorage;
  final DateTime Function() _clock;
  final bool _observeLifecycle;

  InactivityLockTimeout _timeout;
  DeviceIntegrityReport _integrityReport = const DeviceIntegrityReport(
    isCompromised: false,
    wasMobileChecked: false,
  );
  bool _warningDismissed = false;
  bool _isMonitoring = false;
  late DateTime _lastActivityUtc;
  Timer? _inactivityTimer;
  VoidCallback? _onAutoLock;

  /// Tiempo de inactividad actualmente configurado (1, 5 o 15 minutos).
  InactivityLockTimeout get timeout => _timeout;

  /// Último reporte de integridad del dispositivo móvil.
  DeviceIntegrityReport get integrityReport => _integrityReport;

  /// Indica si debe mostrarse el banner de advertencia por root/jailbreak.
  bool get shouldShowIntegrityWarning =>
      _integrityReport.isCompromised && !_warningDismissed;

  /// Indica si el monitoreo de inactividad está activo (bóveda desbloqueada).
  bool get isMonitoring => _isMonitoring;

  /// Carga la preferencia persistida de tiempo de inactividad y evalúa integridad móvil.
  Future<void> initialize() async {
    final storage = _secureStorage;
    if (storage != null) {
      try {
        final rawMinutes = await storage.readValue(_timeoutStorageKey);
        final parsed = int.tryParse(rawMinutes ?? '');
        if (parsed != null) {
          _timeout = InactivityLockTimeout.fromMinutes(parsed);
        }
      } catch (_) {
        // Si el almacén falla al leer la preferencia, mantiene el valor seguro por defecto.
      }
    }

    await evaluateDeviceIntegrity();
  }

  /// Ejecuta la verificación de root/jailbreak y notifica a la interfaz si aplica advertencia.
  Future<DeviceIntegrityReport> evaluateDeviceIntegrity() async {
    _integrityReport = await _integrityProbe.inspect();
    _warningDismissed = false;
    notifyListeners();
    return _integrityReport;
  }

  /// Permite ocultar temporalmente la advertencia no bloqueante de root/jailbreak.
  void dismissIntegrityWarning() {
    if (_warningDismissed) {
      return;
    }
    _warningDismissed = true;
    notifyListeners();
  }

  /// Actualiza el intervalo de bloqueo automático (1, 5 o 15 min) y reinicia el contador.
  Future<void> updateTimeout(InactivityLockTimeout newTimeout) async {
    _timeout = newTimeout;
    final storage = _secureStorage;
    if (storage != null) {
      try {
        await storage.writeValue(
          key: _timeoutStorageKey,
          value: newTimeout.minutes.toString(),
        );
      } catch (_) {
        // No impide aplicar el cambio en memoria durante la sesión actual.
      }
    }

    if (_isMonitoring) {
      _rescheduleInactivityTimer();
    }
    notifyListeners();
  }

  /// Activa la vigilancia de inactividad cuando la bóveda se desbloquea.
  void startMonitoring({required VoidCallback onAutoLock}) {
    _onAutoLock = onAutoLock;
    _isMonitoring = true;
    _lastActivityUtc = _clock();
    _rescheduleInactivityTimer();
    notifyListeners();
  }

  /// Detiene el temporizador de inactividad cuando la bóveda ya está bloqueada o cerrada.
  void stopMonitoring() {
    _isMonitoring = false;
    _inactivityTimer?.cancel();
    _inactivityTimer = null;
    _onAutoLock = null;
    notifyListeners();
  }

  /// Registra una interacción legítima del usuario (toque, clic o teclado) y
  /// reinicia la cuenta regresiva de bloqueo automático.
  void recordUserActivity() {
    if (!_isMonitoring) {
      return;
    }
    _lastActivityUtc = _clock();
    _rescheduleInactivityTimer();
  }

  /// Evalúa inmediatamente si ya transcurrió el tiempo configurado de inactividad
  /// (por ejemplo, tras regresar de segundo plano) y bloquea la bóveda si expiró.
  bool checkInactivityNow() {
    if (!_isMonitoring) {
      return false;
    }
    final elapsed = _clock().difference(_lastActivityUtc);
    if (elapsed >= _timeout.duration) {
      _triggerAutoLock();
      return true;
    }
    return false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_isMonitoring) {
      return;
    }

    if (state == AppLifecycleState.resumed) {
      // Al volver al primer plano, verifica si el tiempo en segundo plano superó el límite.
      if (!checkInactivityNow()) {
        _rescheduleRemainingTimer();
      }
    }
  }

  /// Programa el temporizador completo para el periodo configurado de inactividad.
  void _rescheduleInactivityTimer() {
    _inactivityTimer?.cancel();
    _inactivityTimer = Timer(_timeout.duration, _triggerAutoLock);
  }

  /// Reprograma el temporizador por el tiempo restante tras volver de segundo plano.
  void _rescheduleRemainingTimer() {
    final elapsed = _clock().difference(_lastActivityUtc);
    final remaining = _timeout.duration - elapsed;
    if (remaining <= Duration.zero) {
      _triggerAutoLock();
      return;
    }
    _inactivityTimer?.cancel();
    _inactivityTimer = Timer(remaining, _triggerAutoLock);
  }

  /// Ejecuta el callback de bloqueo y detiene la vigilancia hasta el próximo desbloqueo.
  void _triggerAutoLock() {
    final callback = _onAutoLock;
    stopMonitoring();
    callback?.call();
  }

  @override
  void dispose() {
    _inactivityTimer?.cancel();
    if (_observeLifecycle) {
      WidgetsBinding.instance.removeObserver(this);
    }
    super.dispose();
  }
}
