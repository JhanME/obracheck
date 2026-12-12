import 'package:flutter/foundation.dart';

import '../../config/app_config.dart';
import '../../data/models/alert.dart';
import '../../data/repositories/alert_repository.dart';
import '../../data/services/api_client.dart';

/// Vive a nivel de la barra de navegación para mostrar el contador de no leídas.
class AlertsViewModel extends ChangeNotifier {
  AlertsViewModel(this._alerts);
  final AlertRepository _alerts;

  List<AlertItem> items = [];
  bool loading = false;
  String? error;
  bool simulating = false;

  int get unreadCount => items.where((i) => !i.isRead).length;

  /// El botón de simulación solo existe con datos de ejemplo.
  bool get canSimulate => AppConfig.useMock;

  Future<void> load() async {
    loading = items.isEmpty;
    error = null;
    notifyListeners();
    try {
      items = await _alerts.getInbox();
    } on ApiException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'No pudimos cargar tus alertas.';
    }
    loading = false;
    notifyListeners();
  }

  /// Llamado por el detalle al abrirse ("marcar como leída al abrir").
  void markReadLocally(String id, DateTime at) {
    items = [for (final i in items) i.id == id ? i.markedRead(at) : i];
    notifyListeners();
  }

  Future<void> simulate() async {
    simulating = true;
    notifyListeners();
    try {
      await _alerts.simulateEvent();
      await load();
    } finally {
      simulating = false;
      notifyListeners();
    }
  }
}
