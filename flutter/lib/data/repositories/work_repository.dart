import '../models/work.dart';
import '../models/work_detail.dart';
import '../services/api_client.dart';

class WorkQuery {
  const WorkQuery({this.q, this.districts = const {}, this.statuses = const {}});
  final String? q;
  final Set<String> districts;
  final Set<WorkStatus> statuses;
}

abstract class WorkRepository {
  /// Todas las obras que cumplen el filtro (incluye las sin ubicación válida;
  /// el ViewModel decide qué va al mapa).
  Future<List<Work>> getWorks([WorkQuery query = const WorkQuery()]);
  Future<WorkDetail> getWorkDetail(String id);
  Future<List<String>> getDistricts();
}

class ApiWorkRepository implements WorkRepository {
  ApiWorkRepository(this._api);
  final ApiClient _api;

  @override
  Future<List<Work>> getWorks([WorkQuery query = const WorkQuery()]) async {
    final out = <Work>[];
    String? cursor;
    do {
      final res = await _api.get('/works', query: {
        'q': (query.q?.isEmpty ?? true) ? null : query.q,
        'district': query.districts.isEmpty ? null : query.districts,
        'status': query.statuses.isEmpty
            ? null
            : query.statuses.map((s) => s.code),
        'limit': 200,
        'cursor': cursor,
      });
      final items = res is Map ? res['items'] : res;
      out.addAll((items as List)
          .map((e) => Work.fromJson(Map<String, dynamic>.from(e))));
      cursor = res is Map ? res['next_cursor']?.toString() : null;
    } while (cursor != null && out.length < 5000);
    return out;
  }

  @override
  Future<WorkDetail> getWorkDetail(String id) async =>
      WorkDetail.fromJson(Map<String, dynamic>.from(await _api.get('/works/$id')));

  @override
  Future<List<String>> getDistricts() async {
    final res = await _api.get('/catalogs/districts');
    final items = (res is Map ? res['items'] : res) as List;
    return items.map((e) => e is Map ? e['name'].toString() : e.toString()).toList()
      ..sort();
  }
}
