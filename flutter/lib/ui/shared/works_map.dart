import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../config/app_config.dart';
import '../../data/models/work.dart';
import '../../data/models/work_results.dart';
import 'widgets.dart';

/// Mapa reutilizable (Explorar y Mi zona). Solo pinta obras con ubicación
/// válida (T02). Agrupa marcadores cercanos: varias obras de una misma
/// inversión comparten el punto (v0.3).
class WorksMap extends StatelessWidget {
  const WorksMap({
    super.key,
    required this.works,
    this.controller,
    this.center,
    this.zoom = 12,
    this.userLocation,
    this.circleCenter,
    this.circleRadiusKm,
    this.onWorkTap,
    this.onGroupTap,
    this.onMapTap,
    this.onViewportChanged,
  });

  final List<Work> works;
  final MapController? controller;
  final LatLng? center;
  final double zoom;
  final LatLng? userLocation;
  final LatLng? circleCenter;
  final double? circleRadiusKm;
  final ValueChanged<Work>? onWorkTap;

  /// Grupo que ya no se separa al acercar (mismo punto): mostrar lista.
  final ValueChanged<List<Work>>? onGroupTap;
  final ValueChanged<LatLng>? onMapTap;

  /// Área visible tras mover el mapa (para pedir `/works/map?bbox=`).
  final ValueChanged<GeoBounds>? onViewportChanged;

  static GeoBounds _bounds(MapCamera c) {
    final b = c.visibleBounds;
    return GeoBounds(b.south, b.west, b.north, b.east);
  }

  @override
  Widget build(BuildContext context) {
    return FlutterMap(
      mapController: controller,
      options: MapOptions(
        initialCenter: center ?? AppConfig.limaCenter,
        initialZoom: zoom,
        maxZoom: 19,
        onTap: onMapTap == null ? null : (_, p) => onMapTap!(p),
        onMapReady: onViewportChanged == null || controller == null
            ? null
            : () => onViewportChanged!(_bounds(controller!.camera)),
        onPositionChanged:
            onViewportChanged == null ? null : (camera, _) => onViewportChanged!(_bounds(camera)),
      ),
      children: [
        TileLayer(
          urlTemplate: AppConfig.tileUrl,
          userAgentPackageName: AppConfig.userAgentPackage,
        ),
        if (circleCenter != null && circleRadiusKm != null)
          CircleLayer(circles: [
            CircleMarker(
              point: circleCenter!,
              radius: circleRadiusKm! * 1000,
              useRadiusInMeter: true,
              color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.10),
              borderColor: Theme.of(context).colorScheme.primary,
              borderStrokeWidth: 2,
            ),
          ]),
        _ClusterLayer(works: works, onWorkTap: onWorkTap, onGroupTap: onGroupTap),
        MarkerLayer(markers: [
          if (circleCenter != null && circleCenter != userLocation)
            Marker(
              point: circleCenter!,
              width: 28,
              height: 28,
              child: const Icon(Icons.my_location, color: Colors.black87),
            ),
          if (userLocation != null)
            Marker(
              point: userLocation!,
              width: 22,
              height: 22,
              child: Semantics(
                label: 'Tu ubicación',
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.blue,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 3),
                  ),
                ),
              ),
            ),
        ]),
        SimpleAttributionLayer.singleLink(text: '© OpenStreetMap contributors'),
      ],
    );
  }
}

/// Agrupación por celdas de pantalla según el zoom actual (sin dependencias).
class _ClusterLayer extends StatelessWidget {
  const _ClusterLayer({required this.works, this.onWorkTap, this.onGroupTap});

  final List<Work> works;
  final ValueChanged<Work>? onWorkTap;
  final ValueChanged<List<Work>>? onGroupTap;

  static const _cellPx = 64.0;
  static const _maxZoomForSplit = 17.0;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final zoom = camera.zoom.floorToDouble();
    final cells = <(int, int), List<Work>>{};
    for (final w in works) {
      final p = w.point;
      if (p == null) continue;
      final o = camera.projectAtZoom(p, zoom);
      cells.putIfAbsent(((o.dx / _cellPx).floor(), (o.dy / _cellPx).floor()), () => []).add(w);
    }

    final markers = <Marker>[];
    for (final group in cells.values) {
      if (group.length == 1) {
        final w = group.first;
        markers.add(Marker(
          point: w.point!,
          width: 44,
          height: 44,
          alignment: Alignment.topCenter,
          child: Semantics(
            button: true,
            label: '${w.name}. ${w.status.label}',
            child: GestureDetector(
              onTap: onWorkTap == null ? null : () => onWorkTap!(w),
              child: Icon(Icons.location_on, size: 40, color: statusColor(w.status)),
            ),
          ),
        ));
        continue;
      }
      final lat = group.map((w) => w.lat!).reduce((a, b) => a + b) / group.length;
      final lon = group.map((w) => w.lon!).reduce((a, b) => a + b) / group.length;
      final center = LatLng(lat, lon);
      final samePoint = group.every((w) => w.lat == group.first.lat && w.lon == group.first.lon);
      final size = 36.0 + math.min(24.0, math.log(group.length) * 6);
      markers.add(Marker(
        point: center,
        width: size,
        height: size,
        child: Semantics(
          button: true,
          label: '${group.length} obras en este punto',
          child: GestureDetector(
            onTap: () {
              if (samePoint || camera.zoom >= _maxZoomForSplit) {
                onGroupTap?.call(group);
              } else {
                MapController.of(context)
                    .move(center, math.min(camera.zoom + 2, _maxZoomForSplit + 1));
              }
            },
            child: Container(
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 3),
                boxShadow: const [BoxShadow(blurRadius: 4, color: Colors.black26)],
              ),
              child: Text(
                group.length > 999 ? '999+' : '${group.length}',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ));
    }
    return MarkerLayer(markers: markers);
  }
}
