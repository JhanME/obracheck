import 'package:latlong2/latlong.dart';

/// Configuración global. Se cambia en compilación:
/// flutter run --dart-define=USE_MOCK=false --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1
class AppConfig {
  AppConfig._();

  static const bool useMock =
      bool.fromEnvironment('USE_MOCK', defaultValue: true);

  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8000/api/v1',
  );

  static const String officialReportUrl =
      'https://www.gob.pe/9260-denunciar-presuntos-hechos-irregulares-ocurridos-en-entidades';

  static const String tileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  static const String userAgentPackage = 'com.example.obracheck';

  static const LatLng limaCenter = LatLng(-12.0464, -77.0428);
  static const List<int> zoneRadiiKm = [1, 2, 5, 10];

  /// Polling del análisis (spec: cada 2 s, máx. 90 s).
  static const Duration analysisPollInterval = Duration(seconds: 2);
  static const Duration analysisTimeout = Duration(seconds: 90);
}
