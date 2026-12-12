import '../models/alert.dart';
import '../services/api_client.dart';

abstract class AlertRepository {
  Future<List<AlertItem>> getInbox();
  Future<AlertDetail> getDetail(String id);
  Future<DateTime> markRead(String id);

  /// Solo para la demo: inyecta un cambio simulado (etiquetado como tal).
  Future<void> simulateEvent();
}

class ApiAlertRepository implements AlertRepository {
  ApiAlertRepository(this._api);
  final ApiClient _api;

  @override
  Future<List<AlertItem>> getInbox() async {
    final res = await _api.get('/notifications', query: {'limit': 100});
    final items = (res is Map ? res['items'] : res) as List;
    return items.map((e) => AlertItem.fromJson(Map<String, dynamic>.from(e))).toList();
  }

  @override
  Future<AlertDetail> getDetail(String id) async => AlertDetail.fromJson(
      Map<String, dynamic>.from(await _api.get('/notifications/$id')));

  @override
  Future<DateTime> markRead(String id) async {
    final res = await _api.patch('/notifications/$id', {'read': true});
    return DateTime.tryParse((res as Map?)?['read_at']?.toString() ?? '') ??
        DateTime.now().toUtc();
  }

  /// El endpoint de simulación es administrativo (`X-Admin-Key`): no se llama
  /// desde la app real. Usar `POST /admin/simulate-event` desde la consola.
  @override
  Future<void> simulateEvent() => throw UnsupportedError(
      'La simulación se dispara desde el backend (/admin/simulate-event).');
}
