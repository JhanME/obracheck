import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

class LocationResult {
  const LocationResult({this.point, this.accuracyM, this.message});
  final LatLng? point;
  final double? accuracyM;

  /// Motivo en español cuando no hay ubicación (permiso denegado, GPS apagado).
  final String? message;

  bool get ok => point != null;
}

/// GPS opcional: si se niega, la app permite elegir punto o distrito a mano.
class LocationService {
  /// [askPermission] = false si los permisos ya se pidieron al arrancar
  /// (evita volver a mostrar el diálogo).
  Future<LocationResult> current({bool askPermission = true}) async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return const LocationResult(
            message: 'La ubicación está desactivada. Puedes elegir el punto en el mapa.');
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied && askPermission) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return const LocationResult(
            message: 'No diste permiso de ubicación. Puedes elegir el punto en el mapa.');
      }
      Position? pos;
      try {
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 10),
          ),
        );
      } catch (_) {
        // Sin señal a tiempo (interiores): última ubicación conocida.
        pos = await Geolocator.getLastKnownPosition();
      }
      if (pos == null) {
        return const LocationResult(
            message: 'No pudimos obtener tu ubicación. Puedes elegirla manualmente.');
      }
      return LocationResult(
          point: LatLng(pos.latitude, pos.longitude), accuracyM: pos.accuracy);
    } catch (_) {
      return const LocationResult(
          message: 'No pudimos obtener tu ubicación. Puedes elegirla manualmente.');
    }
  }

  static double distanceKm(LatLng a, LatLng b) =>
      const Distance().as(LengthUnit.Meter, a, b) / 1000;
}
