import 'dart:async';

import '../repositories/subscription_repository.dart';
import '../repositories/work_repository.dart';
import 'explain_service.dart';

/// Guarda en el teléfono el explain-context de:
/// - las obras que sigues (al iniciar y cuando cambian tus suscripciones);
/// - las obras cercanas a tu zona, solo con wifi.
/// Las obras que abres se guardan desde la ficha.
class ExplainPrefetcher {
  ExplainPrefetcher(this._explain, this._works, this._subs);

  final ExplainService _explain;
  final WorkRepository _works;
  final SubscriptionRepository _subs;
  StreamSubscription<Object?>? _sub;

  void start() {
    unawaited(_followed());
    _sub = _subs.changes.listen((_) => _followed());
  }

  Future<void> _followed() async {
    try {
      final followed = await _works.getFollowedWorks();
      await _explain.prefetch([for (final w in followed) w.id]);
    } catch (_) {}
  }

  void nearbyLoaded(List<String> workIds) =>
      unawaited(_explain.prefetch(workIds.take(20), wifiOnly: true));

  void dispose() => _sub?.cancel();
}
