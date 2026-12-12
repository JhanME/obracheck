import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../config/app_config.dart';
import '../../data/models/work.dart';
import 'widgets.dart';

/// Mapa reutilizable (Explorar y Mi zona). Solo pinta obras con ubicación
/// válida; quien lo usa ya debe haber filtrado (T02).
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
    this.onMapTap,
  });

  final List<Work> works;
  final MapController? controller;
  final LatLng? center;
  final double zoom;
  final LatLng? userLocation;
  final LatLng? circleCenter;
  final double? circleRadiusKm;
  final ValueChanged<Work>? onWorkTap;
  final ValueChanged<LatLng>? onMapTap;

  @override
  Widget build(BuildContext context) {
    return FlutterMap(
      mapController: controller,
      options: MapOptions(
        initialCenter: center ?? AppConfig.limaCenter,
        initialZoom: zoom,
        onTap: onMapTap == null ? null : (_, p) => onMapTap!(p),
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
              color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.12),
              borderColor: Theme.of(context).colorScheme.primary,
              borderStrokeWidth: 2,
            ),
          ]),
        MarkerLayer(markers: [
          for (final w in works)
            if (w.point != null)
              Marker(
                point: w.point!,
                width: 44,
                height: 44,
                child: Semantics(
                  button: true,
                  label: '${w.name}. ${w.status.label}',
                  child: GestureDetector(
                    onTap: onWorkTap == null ? null : () => onWorkTap!(w),
                    child: Icon(Icons.location_on,
                        size: 40, color: statusColor(w.status)),
                  ),
                ),
              ),
          if (circleCenter != null)
            Marker(
              point: circleCenter!,
              width: 28,
              height: 28,
              child: const Icon(Icons.my_location, color: Colors.black87),
            ),
          if (userLocation != null && userLocation != circleCenter)
            Marker(
              point: userLocation!,
              width: 22,
              height: 22,
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.blue,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 3),
                ),
              ),
            ),
        ]),
        SimpleAttributionLayer.singleLink(text: '© OpenStreetMap contributors'),
      ],
    );
  }
}
