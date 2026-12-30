// ============================================================================
// Archivo: lib/features/billing/presentation/controllers/subscription_controller.dart
// Propósito: Controlar el estado reactivo de la suscripción anual verificada
// en Supabase (`public.subscriptions`) y coordinar la evaluación única del
// anuncio ligero de apertura a través de [AdManager].
// ============================================================================

import 'package:flutter/foundation.dart';
import 'package:vigilkey/features/billing/data/services/ad_manager.dart';
import 'package:vigilkey/features/billing/domain/entities/subscription_status.dart';
import 'package:vigilkey/features/billing/domain/repositories/subscription_repository.dart';

/// Controlador de presentación para suscripciones y anuncios de VigilKey.
class SubscriptionController extends ChangeNotifier {
  /// Crea el controlador inyectando el repositorio de solo lectura y [AdManager].
  SubscriptionController({
    required SubscriptionRepository subscriptionRepository,
    required AdManager adManager,
  })  : _subscriptionRepository = subscriptionRepository,
        _adManager = adManager;

  final SubscriptionRepository _subscriptionRepository;
  final AdManager _adManager;

  SubscriptionStatus _status = SubscriptionStatus.unverifiedFree('');
  bool _isLoading = false;
  String? _infoMessage;

  /// Estado más reciente de suscripción consultado contra el servidor.
  SubscriptionStatus get status => _status;

  /// `true` únicamente si Supabase verificó que `is_ad_free` está activo y vigente.
  bool get isAdFree => _status.isEffectivelyAdFree();

  /// Indica si existe una consulta en curso contra `public.subscriptions`.
  bool get isLoading => _isLoading;

  /// Mensaje informativo reciente para mostrar en la pantalla de suscripción.
  String? get infoMessage => _infoMessage;

  /// Indica si la compilación actual tiene anuncios habilitados (`ENABLE_ADS`).
  bool get isAdsEnabled => _adManager.isAdsEnabled;

  /// Consulta el estado real en `public.subscriptions` de Supabase sin usar flags
  /// locales modificables. Si [evaluateAppOpenAd] es `true`, evalúa el anuncio
  /// ligero único de apertura tras obtener el veredicto del servidor.
  Future<void> refreshFromServer(
    String userId, {
    bool evaluateAppOpenAd = false,
  }) async {
    _isLoading = true;
    _infoMessage = null;
    notifyListeners();

    try {
      final serverStatus =
          await _subscriptionRepository.fetchServerSubscriptionStatus(userId);
      _status = serverStatus;

      if (!serverStatus.isVerifiedFromServer) {
        _infoMessage =
            'No se pudo contactar con Supabase para verificar tu suscripción. '
            'Reintenta cuando tengas conexión.';
      } else if (serverStatus.isExpired()) {
        _infoMessage =
            'Tu suscripción anual venció. Puedes renovarla por \$1.50 USD/año.';
      }

      if (evaluateAppOpenAd) {
        await _adManager.tryShowAppOpenAdOnce(serverStatus);
      }
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Restablece el estado en memoria al cerrar sesión.
  void reset() {
    _status = SubscriptionStatus.unverifiedFree('');
    _isLoading = false;
    _infoMessage = null;
    notifyListeners();
  }
}
