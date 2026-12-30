// ============================================================================
// Archivo: test/core/security/security_guard_test.dart
// Propósito: Verificar mediante pruebas unitarias el guardián [SecurityGuard]:
//   - Detección no bloqueante de root/jailbreak en móvil y descarte de aviso.
//   - Configuración y persistencia de tiempos de inactividad (1, 5 y 15 min).
//   - Bloqueo automático al superar el límite de inactividad o al regresar
//     desde segundo plano, y reinicio del contador tras actividad del usuario.
// ============================================================================

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vigilkey/core/security/secure_storage_service.dart';
import 'package:vigilkey/core/security/security_guard.dart';

/// Sondeador falso de integridad móvil para pruebas deterministas.
class _FakeIntegrityProbe implements DeviceIntegrityProbe {
  _FakeIntegrityProbe(this.report);

  final DeviceIntegrityReport report;

  @override
  Future<DeviceIntegrityReport> inspect() async => report;
}

/// Almacén seguro en memoria para comprobar la persistencia del timeout elegido.
class _InMemoryStorage implements SecureStorageRepository {
  final Map<String, String> values = <String, String>{};

  @override
  Future<void> saveVaultSecurityMetadata(VaultSecurityMetadata metadata) async {}

  @override
  Future<VaultSecurityMetadata?> readVaultSecurityMetadata(
    String userId,
  ) async =>
      null;

  @override
  Future<bool> hasVaultSecurityMetadata(String userId) async => false;

  @override
  Future<void> deleteVaultSecurityMetadata(String userId) async {}

  @override
  Future<void> writeValue({required String key, required String value}) async {
    values[key] = value;
  }

  @override
  Future<String?> readValue(String key) async => values[key];

  @override
  Future<void> deleteValue(String key) async {
    values.remove(key);
  }
}

void main() {
  group('SecurityGuard — Advertencia root/jailbreak y bloqueo por inactividad', () {
    test('emite advertencia no bloqueante en móvil con root y permite descartarla', () async {
      final probe = _FakeIntegrityProbe(
        const DeviceIntegrityReport(
          isCompromised: true,
          wasMobileChecked: true,
          detectedIndicators: <String>['android_root_path:/sbin/magisk'],
          warningMessage: 'Dispositivo con root detectado.',
        ),
      );
      final guard = SecurityGuard(
        integrityProbe: probe,
        observeLifecycle: false,
      );

      final report = await guard.evaluateDeviceIntegrity();
      expect(report.isCompromised, isTrue);
      expect(guard.shouldShowIntegrityWarning, isTrue);

      guard.dismissIntegrityWarning();
      expect(guard.shouldShowIntegrityWarning, isFalse);
      guard.dispose();
    });

    test('persiste y restaura los intervalos de inactividad 1, 5 y 15 minutos', () async {
      final storage = _InMemoryStorage();
      final guard = SecurityGuard(
        integrityProbe: _FakeIntegrityProbe(
          const DeviceIntegrityReport(
            isCompromised: false,
            wasMobileChecked: false,
          ),
        ),
        secureStorage: storage,
        observeLifecycle: false,
      );

      await guard.updateTimeout(InactivityLockTimeout.fifteenMinutes);
      expect(guard.timeout, equals(InactivityLockTimeout.fifteenMinutes));

      final restoredGuard = SecurityGuard(
        integrityProbe: _FakeIntegrityProbe(
          const DeviceIntegrityReport(
            isCompromised: false,
            wasMobileChecked: false,
          ),
        ),
        secureStorage: storage,
        observeLifecycle: false,
      );
      await restoredGuard.initialize();
      expect(restoredGuard.timeout, equals(InactivityLockTimeout.fifteenMinutes));

      expect(InactivityLockTimeout.fromMinutes(1), equals(InactivityLockTimeout.oneMinute));
      expect(InactivityLockTimeout.fromMinutes(5), equals(InactivityLockTimeout.fiveMinutes));
      expect(InactivityLockTimeout.fromMinutes(15), equals(InactivityLockTimeout.fifteenMinutes));
      expect(InactivityLockTimeout.fromMinutes(999), equals(InactivityLockTimeout.fiveMinutes));

      guard.dispose();
      restoredGuard.dispose();
    });

    test(
      'bloquea la bóveda al exceder el tiempo de inactividad al volver de segundo plano y reinicia con actividad',
      () {
        var now = DateTime.utc(2026, 12, 30, 12, 0, 0);
        var lockCount = 0;

        final guard = SecurityGuard(
          integrityProbe: _FakeIntegrityProbe(
            const DeviceIntegrityReport(
              isCompromised: false,
              wasMobileChecked: false,
            ),
          ),
          initialTimeout: InactivityLockTimeout.oneMinute,
          clock: () => now,
          observeLifecycle: false,
        );

        guard.startMonitoring(onAutoLock: () => lockCount++);

        // A los 45 s todavía no debe bloquear, y la actividad reinicia el reloj.
        now = now.add(const Duration(seconds: 45));
        expect(guard.checkInactivityNow(), isFalse);
        expect(lockCount, equals(0));
        guard.recordUserActivity();

        // 45 s después de la actividad sigue dentro del minuto.
        now = now.add(const Duration(seconds: 45));
        guard.didChangeAppLifecycleState(AppLifecycleState.resumed);
        expect(lockCount, equals(0));

        // Al superar 1 minuto completo desde la última actividad, dispara bloqueo inmediato.
        now = now.add(const Duration(seconds: 20));
        guard.didChangeAppLifecycleState(AppLifecycleState.resumed);
        expect(lockCount, equals(1));
        expect(guard.isMonitoring, isFalse);

        guard.dispose();
      },
    );
  });
}
