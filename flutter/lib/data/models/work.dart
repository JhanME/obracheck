import 'package:latlong2/latlong.dart';

import '../../core/json.dart';

enum WorkStatus {
  porIniciar('por_iniciar', 'Por iniciar'),
  enEjecucion('en_ejecucion', 'En ejecución'),
  paralizada('paralizada', 'Paralizada'),
  culminada('culminada', 'Culminada'),
  desconocido('desconocido', 'No disponible');

  const WorkStatus(this.code, this.label);
  final String code;
  final String label;

  static WorkStatus fromCode(String? c) =>
      values.firstWhere((s) => s.code == c, orElse: () => desconocido);
}

enum GeoQuality {
  valid,
  doubtful,
  invalid;

  static GeoQuality fromCode(String? c) =>
      values.firstWhere((g) => g.name == c, orElse: () => invalid);
}

/// Origen de la coordenada (v0.3). `investment` = punto de la inversión en
/// GeoInvierte: aproximado y compartido por varias obras.
enum LocationSource {
  work,
  investment,
  unknown;

  static LocationSource fromCode(String? c) => switch (c) {
        'work' => work,
        'investment' => investment,
        _ => unknown,
      };
}

/// Item de `GET /works` (resumen para lista y mapa).
class Work {
  const Work({
    required this.id,
    required this.name,
    this.cui,
    this.contractId,
    this.entity,
    this.district,
    this.lat,
    this.lon,
    this.geoQuality = GeoQuality.invalid,
    this.status = WorkStatus.desconocido,
    this.physicalPlanned,
    this.physicalActual,
    this.endDate,
    this.lastUpdatedAt,
    this.distanceKm,
    this.locationSource = LocationSource.unknown,
  });

  final String id;
  final String name;
  final String? cui;
  final String? contractId;
  final String? entity;
  final String? district;
  final double? lat;
  final double? lon;
  final GeoQuality geoQuality;
  final WorkStatus status;
  final double? physicalPlanned;
  final double? physicalActual;
  final DateTime? endDate;
  final DateTime? lastUpdatedAt;
  final double? distanceKm;
  final LocationSource locationSource;

  bool get isApproximate => locationSource == LocationSource.investment;

  /// Solo obras con ubicación válida dentro de Perú van al mapa (T02).
  bool get hasValidLocation {
    final la = lat, lo = lon;
    if (la == null || lo == null || geoQuality != GeoQuality.valid) {
      return false;
    }
    return la > -18.4 && la < -0.03 && lo > -81.4 && lo < -68.6;
  }

  LatLng? get point => hasValidLocation ? LatLng(lat!, lon!) : null;

  factory Work.fromJson(Map<String, dynamic> j) => Work(
        id: j['id'].toString(),
        name: asString(j['name']) ?? 'Obra sin nombre',
        cui: asString(j['cui']),
        contractId: asString(j['contract_id']),
        entity: asString(j['entity']),
        district: asString(j['district']),
        lat: asDouble(j['lat']),
        lon: asDouble(j['lon']),
        geoQuality: GeoQuality.fromCode(asString(j['geo_quality'])),
        status: WorkStatus.fromCode(asString(j['status'])),
        physicalPlanned: asDouble(j['physical_planned']),
        physicalActual: asDouble(j['physical_actual']),
        endDate: asDate(j['end_date']),
        lastUpdatedAt: asDate(j['last_updated_at']),
        distanceKm: asDouble(j['distance_km']),
        locationSource: LocationSource.fromCode(asString(j['location_source'])),
      );
}
