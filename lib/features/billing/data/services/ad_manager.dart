// ============================================================================
// Archivo: lib/features/billing/data/services/ad_manager.dart
// Propósito: Gestionar el espacio preparado para un único anuncio ligero de
// apertura (App Open Ad) en el modelo freemium de VigilKey.
//
// Reglas estrictas de UX y monetización:
//   1. Respeta `EnvConfig.enableAds` (`ENABLE_ADS=false` por defecto para uso
//      personal completamente sin anuncios).
//   2. Nunca muestra anuncios a usuarios con `is_ad_free` vigente y verificado
//      en la tabla `public.subscriptions` de Supabase.
//   3. Como máximo muestra UN único anuncio ligero al abrir la app; jamás
//      interrumpe la lectura o el copiado de códigos 2FA.
// ============================================================================

import 'package:vigilkey/core/config/env_config.dart';
import 'package:vigilkey/features/billing/domain/entities/subscription_status.dart';

/// Adaptador abstracto para conectar en el futuro un proveedor real de anuncios
/// ligeros de apertura (por ejemplo, Google Mobile Ads App Open Ad).
abstract class AppOpenAdProvider {
  /// Intenta cargar y mostrar un único anuncio ligero de apertura.
  /// Devuelve `true` si el anuncio llegó a mostrarse; `false` en caso contrario.
  Future<bool> showAppOpenAd();
}

/// Implementación neutra segura usada por defecto mientras no se integre un SDK
/// publicitario externo o en builds personales (`ENABLE_ADS=false`).
class NoOpAppOpenAdProvider implements AppOpenAdProvider {
  /// Crea el proveedor sin operaciones.
  const NoOpAppOpenAdProvider();

  @override
  Future<bool> showAppOpenAd() async => false;
}

/// Gestor central de anuncios ligeros de apertura de VigilKey.
class AdManager {
  /// Inicializa el gestor respetando la bandera de entorno [enableAds].
  AdManager({
    bool enableAds = EnvConfig.enableAds,
    AppOpenAdProvider adProvider = const NoOpAppOpenAdProvider(),
  })  : _enableAds = enableAds,
        _adProvider = adProvider;

  final bool _enableAds;
  final AppOpenAdProvider _adProvider;

  bool _hasAttemptedAppOpenAd = false;

  /// Indica si los anuncios están habilitados en la compilación actual.
  bool get isAdsEnabled => _enableAds;

  /// Indica si ya se consumió el único intento de anuncio permitido al abrir la app.
  bool get hasAttemptedAppOpenAd => _hasAttemptedAppOpenAd;

  /// Evalúa las condiciones de seguridad y muestra como máximo **un único anuncio
  /// ligero al abrir la app**, sin interrumpir nunca el uso de los códigos TOTP.
  ///
  /// Devuelve `true` únicamente si el anuncio efectivamente se mostró.
  Future<bool> tryShowAppOpenAdOnce(
    SubscriptionStatus subscriptionStatus, {
    DateTime? now,
  }) async {
    // 1. Si la compilación tiene `ENABLE_ADS=false`, jamás intenta mostrar anuncios.
    if (!_enableAds) {
      return false;
    }

    // 2. Garantiza un único intento por arranque de la aplicación.
    if (_hasAttemptedAppOpenAd) {
      return false;
    }
    _hasAttemptedAppOpenAd = true;

    // 3. Respeta siempre la suscripción verificada en servidor (`public.subscriptions`).
    if (subscriptionStatus.isEffectivelyAdFree(now: now)) {
      return false;
    }

    try {
      return await _adProvider.showAppOpenAd();
    } catch (_) {
      // Un fallo de red o del SDK de anuncios nunca debe entorpecer la app 2FA.
      return false;
    }
  }
}
