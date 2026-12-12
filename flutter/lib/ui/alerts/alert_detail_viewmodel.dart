import 'package:flutter/foundation.dart';

import '../../data/models/alert.dart';
import '../../data/repositories/alert_repository.dart';
import '../../data/repositories/subscription_repository.dart';
import '../../data/services/api_client.dart';
import 'alerts_viewmodel.dart';

class AlertDetailViewModel extends ChangeNotifier {
  AlertDetailViewModel(this._alerts, this._subs, this._inbox, this.alertId);

  final AlertRepository _alerts;
  final SubscriptionRepository _subs;
  final AlertsViewModel _inbox;
  final String alertId;

  AlertDetail? detail;
  bool loading = false;
  String? error;

  Future<void> load() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      detail = await _alerts.getDetail(alertId);
      if (!detail!.item.isRead) {
        final at = await _alerts.markRead(alertId);
        _inbox.markReadLocally(alertId, at);
      }
    } on ApiException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'No pudimos abrir esta alerta.';
    }
    loading = false;
    notifyListeners();
  }

  Future<String> follow() async {
    final d = detail;
    if (d == null) return '';
    try {
      await _subs.setFollowing(d.workId, true);
      return 'Ahora sigues esta obra.';
    } catch (_) {
      return 'No pudimos seguir la obra.';
    }
  }
}
