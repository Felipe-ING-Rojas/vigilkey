// ============================================================================
// Archivo: test/features/billing/ad_manager_and_subscription_test.dart
// Propósito: Verificar el sistema freemium anti-piratería de VigilKey:
//   - `AdManager` respeta `ENABLE_ADS=false` por defecto.
//   - Muestra como máximo UN único anuncio ligero al abrir la app.
//   - Respeta siempre el estado real verificado en servidor `is_ad_free`.
//   - Rechaza suscripciones expiradas o no verificadas desde servidor.
// ============================================================================

import 'package:flutter_test/flutter_test.dart';
import 'package:vigilkey/features/billing/data/services/ad_manager.dart';
import 'package:vigilkey/features/billing/domain/entities/subscription_status.dart';
import 'package:vigilkey/features/billing/domain/repositories/subscription_repository.dart';
import 'package:vigilkey/features/billing/presentation/controllers/subscription_controller.dart';

/// Proveedor de anuncios simulado que contabiliza cuántas veces se intentó mostrar.
class _CountingAdProvider implements AppOpenAdProvider {
  int showCalls = 0;

  @override
  Future<bool> showAppOpenAd() async {
    showCalls++;
    return true;
  }
}

/// Repositorio falso de solo lectura para simular respuestas de `public.subscriptions`.
class _FakeSubscriptionRepository implements SubscriptionRepository {
  _FakeSubscriptionRepository(this.statusToReturn);

  SubscriptionStatus statusToReturn;

  @override
  Future<SubscriptionStatus> fetchServerSubscriptionStatus(String userId) async {
    return statusToReturn;
  }
}

void main() {
  group('AdManager y SubscriptionController — Modelo Freemium Anti-Piratería', () {
    const userId = 'user-billing-001';
    final referenceNow = DateTime.utc(2026, 12, 30, 15, 0, 0);

    test('no muestra anuncios cuando ENABLE_ADS es false (uso personal por defecto)', () async {
      final adProvider = _CountingAdProvider();
      final adManager = AdManager(
        enableAds: false,
        adProvider: adProvider,
      );

      const freeStatus = SubscriptionStatus(
        userId: userId,
        isAdFree: false,
        isVerifiedFromServer: true,
      );

      final shown = await adManager.tryShowAppOpenAdOnce(
        freeStatus,
        now: referenceNow,
      );

      expect(shown, isFalse);
      expect(adProvider.showCalls, equals(0));
    });

    test('muestra exactamente UN único anuncio de apertura en plan gratuito con ENABLE_ADS=true', () async {
      final adProvider = _CountingAdProvider();
      final adManager = AdManager(
        enableAds: true,
        adProvider: adProvider,
      );

      const freeStatus = SubscriptionStatus(
        userId: userId,
        isAdFree: false,
        isVerifiedFromServer: true,
      );

      final firstAttempt = await adManager.tryShowAppOpenAdOnce(
        freeStatus,
        now: referenceNow,
      );
      final secondAttempt = await adManager.tryShowAppOpenAdOnce(
        freeStatus,
        now: referenceNow,
      );

      expect(firstAttempt, isTrue);
      expect(secondAttempt, isFalse);
      expect(adProvider.showCalls, equals(1));
    });

    test('suprime el anuncio cuando Supabase confirma suscripción is_ad_free vigente', () async {
      final adProvider = _CountingAdProvider();
      final adManager = AdManager(
        enableAds: true,
        adProvider: adProvider,
      );

      final activeAdFreeStatus = SubscriptionStatus(
        userId: userId,
        isAdFree: true,
        isVerifiedFromServer: true,
        expiresAt: referenceNow.add(const Duration(days: 365)),
        providerReceiptId: 'rcpt_test_001',
      );

      expect(activeAdFreeStatus.isEffectivelyAdFree(now: referenceNow), isTrue);

      final shown = await adManager.tryShowAppOpenAdOnce(
        activeAdFreeStatus,
        now: referenceNow,
      );
      expect(shown, isFalse);
      expect(adProvider.showCalls, equals(0));
    });

    test('rechaza estado is_ad_free expirado o no verificado contra servidor', () async {
      final expiredStatus = SubscriptionStatus(
        userId: userId,
        isAdFree: true,
        isVerifiedFromServer: true,
        expiresAt: referenceNow.subtract(const Duration(days: 1)),
      );
      expect(expiredStatus.isEffectivelyAdFree(now: referenceNow), isFalse);
      expect(expiredStatus.isExpired(now: referenceNow), isTrue);

      final unverifiedSpoofedStatus = SubscriptionStatus(
        userId: userId,
        isAdFree: true,
        isVerifiedFromServer: false,
        expiresAt: referenceNow.add(const Duration(days: 365)),
      );
      expect(
        unverifiedSpoofedStatus.isEffectivelyAdFree(now: referenceNow),
        isFalse,
      );

      final adProvider = _CountingAdProvider();
      final adManager = AdManager(enableAds: true, adProvider: adProvider);
      final shown = await adManager.tryShowAppOpenAdOnce(
        expiredStatus,
        now: referenceNow,
      );
      expect(shown, isTrue);
      expect(adProvider.showCalls, equals(1));
    });

    test('SubscriptionController refresca el estado real desde Supabase y coordina AdManager', () async {
      final adProvider = _CountingAdProvider();
      final repo = _FakeSubscriptionRepository(
        SubscriptionStatus(
          userId: userId,
          isAdFree: true,
          isVerifiedFromServer: true,
          expiresAt: DateTime.now().toUtc().add(const Duration(days: 300)),
        ),
      );
      final controller = SubscriptionController(
        subscriptionRepository: repo,
        adManager: AdManager(enableAds: true, adProvider: adProvider),
      );

      await controller.refreshFromServer(userId, evaluateAppOpenAd: true);

      expect(controller.isAdFree, isTrue);
      expect(adProvider.showCalls, equals(0));
    });
  });
}
