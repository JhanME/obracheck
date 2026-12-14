import 'package:latlong2/latlong.dart';

import '../models/work.dart';
import '../models/work_detail.dart';
import '../models/work_results.dart';
import '../services/api_client.dart';

class WorkQuery {
  const WorkQuery({
    this.q,
    this.districts = const {},
    this.statuses = const {},
    this.near,
    this.radiusKm,
    this.sortByDistance = false,
  });
  final String? q;
  final Set<String> districts;
  final Set<WorkStatus> statuses;
  final LatLng? near;
  final double? radiusKm;
  final bool sortByDistance;

  Map<String, dynamic> toParams() => {
        'q': (q == null || q!.trim().isEmpty) ? null : q!.trim(),
        'district': districts.isEmpty ? null : districts,
        'status': statuses.isEmpty ? null : statuses.map((s) => s.code),
        'lat': near?.latitude,
        'lon': near?.longitude,
        'radius_km': near == null ? null : radiusKm,
        'sort': sortByDistance && near != null ? 'distance' : null,
      };
}

/// El dataset de Lima tiene ~6 000 obras: nunca se descargan todas.
/// Mapa → por área visible; lista y buscadores → paginado en el servidor.
abstract class WorkRepository {
  Future<MapWorks> getMapWorks({GeoBounds? bbox, WorkQuery query = const WorkQuery()});
  Future<WorkPage> searchWorks(WorkQuery query, {int limit = 30, String? cursor});
  Future<WorkDetail> getWorkDetail(String id);
  Future<List<District>> getDistricts();
  Future<List<Work>> getFollowedWorks();
}

class ApiWorkRepository implements WorkRepository {
  ApiWorkRepository(this._api);
  final ApiClient _api;

  @override
  Future<MapWorks> getMapWorks({GeoBounds? bbox, WorkQuery query = const WorkQuery()}) async {
    final res = await _api.get('/works/map', query: {
      ...query.toParams(),
      'bbox': bbox?.toQuery(),
    });
    return MapWorks.fromJson(Map<String, dynamic>.from(res as Map));
  }

  @override
  Future<WorkPage> searchWorks(WorkQuery query, {int limit = 30, String? cursor}) async =>
      WorkPage.fromJson(await _api.get('/works', query: {
        ...query.toParams(),
        'limit': limit,
        'cursor': cursor,
      }));

  @override
  Future<WorkDetail> getWorkDetail(String id) async =>
      WorkDetail.fromJson(Map<String, dynamic>.from(await _api.get('/works/$id')));

  @override
  Future<List<District>> getDistricts() async {
    final res = await _api.get('/catalogs/districts');
    final items = (res is Map ? res['items'] : res) as List;
    return items
        .map((e) => e is Map
            ? District.fromJson(Map<String, dynamic>.from(e))
            : District(name: e.toString()))
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));
  }

  @override
  Future<List<Work>> getFollowedWorks() async =>
      WorkPage.fromJson(await _api.get('/me/followed-works')).items;
}
