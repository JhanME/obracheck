import 'package:latlong2/latlong.dart';

import '../../core/catalogs.dart';
import '../../core/json.dart';

enum Frequency {
  immediate('immediate', 'Al detectar cambio'),
  daily('daily', 'Resumen diario'),
  weekly('weekly', 'Resumen semanal');

  const Frequency(this.code, this.label);
  final String code;
  final String label;

  static Frequency fromCode(String? c) =>
      values.firstWhere((f) => f.code == c, orElse: () => immediate);
}

enum Channel {
  push('push', 'Notificación push'),
  email('email', 'Correo');

  const Channel(this.code, this.label);
  final String code;
  final String label;

  static Channel? fromCode(String? c) =>
      values.where((x) => x.code == c).firstOrNull;
}

/// `GET/PUT /me/subscription` — una suscripción por usuario (MVP).
class Subscription {
  const Subscription({
    this.id,
    this.enabled = true,
    this.followEnabled = true,
    this.workIds = const {},
    this.radiusEnabled = false,
    this.center,
    this.radiusKm = 2,
    this.districtsEnabled = false,
    this.districts = const {},
    this.categories = const {},
    this.channels = const {Channel.push},
    this.frequency = Frequency.immediate,
  });

  final String? id;
  final bool enabled;
  final bool followEnabled;
  final Set<String> workIds;
  final bool radiusEnabled;
  final LatLng? center;
  final int radiusKm;
  final bool districtsEnabled;
  final Set<String> districts;
  final Set<AlertCategory> categories;
  final Set<Channel> channels;
  final Frequency frequency;

  static final defaults = Subscription(
    categories: AlertCategory.values.toSet(),
  );

  bool get hasActiveScope =>
      (followEnabled && workIds.isNotEmpty) ||
      (radiusEnabled && center != null) ||
      (districtsEnabled && districts.isNotEmpty);

  Subscription copyWith({
    bool? enabled,
    bool? followEnabled,
    Set<String>? workIds,
    bool? radiusEnabled,
    LatLng? center,
    int? radiusKm,
    bool? districtsEnabled,
    Set<String>? districts,
    Set<AlertCategory>? categories,
    Set<Channel>? channels,
    Frequency? frequency,
  }) =>
      Subscription(
        id: id,
        enabled: enabled ?? this.enabled,
        followEnabled: followEnabled ?? this.followEnabled,
        workIds: workIds ?? this.workIds,
        radiusEnabled: radiusEnabled ?? this.radiusEnabled,
        center: center ?? this.center,
        radiusKm: radiusKm ?? this.radiusKm,
        districtsEnabled: districtsEnabled ?? this.districtsEnabled,
        districts: districts ?? this.districts,
        categories: categories ?? this.categories,
        channels: channels ?? this.channels,
        frequency: frequency ?? this.frequency,
      );

  factory Subscription.fromJson(Map<String, dynamic> j) {
    final c = j['center'];
    return Subscription(
      id: asString(j['id']),
      enabled: j['enabled'] != false,
      followEnabled: j['follow_enabled'] != false,
      workIds: asStringList(j['work_ids']).toSet(),
      radiusEnabled: j['radius_enabled'] == true,
      center: c is Map && asDouble(c['lat']) != null && asDouble(c['lon']) != null
          ? LatLng(asDouble(c['lat'])!, asDouble(c['lon'])!)
          : null,
      radiusKm: asInt(j['radius_km']) ?? 2,
      districtsEnabled: j['districts_enabled'] == true,
      districts: asStringList(j['districts']).toSet(),
      categories: asStringList(j['categories'])
          .map(AlertCategory.fromCode)
          .whereType<AlertCategory>()
          .toSet(),
      channels: asStringList(j['channels'])
          .map(Channel.fromCode)
          .whereType<Channel>()
          .toSet(),
      frequency: Frequency.fromCode(asString(j['frequency'])),
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'follow_enabled': followEnabled,
        'work_ids': workIds.toList(),
        'radius_enabled': radiusEnabled,
        'center': center == null
            ? null
            : {'lat': center!.latitude, 'lon': center!.longitude},
        'radius_km': radiusKm,
        'districts_enabled': districtsEnabled,
        'districts': districts.toList(),
        'categories': categories.map((c) => c.code).toList(),
        'priority_filter': null,
        'channels': channels.map((c) => c.code).toList(),
        'frequency': frequency.code,
      };
}
