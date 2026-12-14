import 'package:latlong2/latlong.dart';

import '../../core/json.dart';
import 'work.dart';

/// Área visible del mapa: `bbox=minLon,minLat,maxLon,maxLat`.
class GeoBounds {
  const GeoBounds(this.minLat, this.minLon, this.maxLat, this.maxLon);
  final double minLat, minLon, maxLat, maxLon;

  /// Cuadrado de [radiusKm] alrededor de [c] (aprox., suficiente para Lima).
  factory GeoBounds.around(LatLng c, double radiusKm) {
    final dLat = radiusKm / 111.0;
    final dLon = radiusKm / 109.0;
    return GeoBounds(c.latitude - dLat, c.longitude - dLon, c.latitude + dLat, c.longitude + dLon);
  }

  bool contains(double lat, double lon) =>
      lat >= minLat && lat <= maxLat && lon >= minLon && lon <= maxLon;

  String toQuery() => [minLon, minLat, maxLon, maxLat].map((v) => v.toStringAsFixed(5)).join(',');
}

/// `GET /works/map`
class MapWorks {
  const MapWorks({this.items = const [], this.truncated = false, this.excludedUnlocated = 0});
  final List<Work> items;

  /// Hay más de 5 000 marcadores en el área: hay que acercarse (v0.3).
  final bool truncated;
  final int excludedUnlocated;

  factory MapWorks.fromJson(Map<String, dynamic> j) => MapWorks(
        // /works/map solo devuelve obras con ubicación válida y no repite
        // geo_quality en cada ítem: se asume 'valid' si falta.
        items: asList(j['items'], (m) => Work.fromJson({'geo_quality': 'valid', ...m})),
        truncated: j['truncated'] == true,
        excludedUnlocated: asInt(j['excluded_unlocated']) ?? 0,
      );
}

/// Página de `GET /works`.
class WorkPage {
  const WorkPage({this.items = const [], this.total, this.nextCursor});
  final List<Work> items;
  final int? total;
  final String? nextCursor;

  factory WorkPage.fromJson(dynamic res) {
    if (res is List) return WorkPage(items: asList(res, Work.fromJson));
    final j = Map<String, dynamic>.from(res as Map);
    return WorkPage(
      items: asList(j['items'], Work.fromJson),
      total: asInt(j['total']),
      nextCursor: asString(j['next_cursor']),
    );
  }
}

/// `GET /catalogs/districts`
class District {
  const District({required this.name, this.worksCount, this.center});
  final String name;
  final int? worksCount;
  final LatLng? center;

  factory District.fromJson(Map<String, dynamic> j) {
    final c = j['center'];
    final lat = c is Map ? asDouble(c['lat']) : null;
    final lon = c is Map ? asDouble(c['lon']) : null;
    return District(
      name: asString(j['name']) ?? '',
      worksCount: asInt(j['works_count']),
      center: lat != null && lon != null ? LatLng(lat, lon) : null,
    );
  }
}
