import 'package:latlong2/latlong.dart';

/// Configuración global. Por defecto usa el backend real desplegado.
/// Datos de ejemplo sin red:  flutter run --dart-define=USE_MOCK=true
/// Otro servidor:             flutter run --dart-define=API_BASE_URL=`http://IP:PUERTO/api/v1`
class AppConfig {
  AppConfig._();

  static const bool useMock =
      bool.fromEnvironment('USE_MOCK', defaultValue: false);

  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://3.143.228.46:3001/api/v1',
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

  /// "Explícame esta obra": tiempo máximo para la respuesta del servidor.
  static const Duration explainServerTimeout = Duration(seconds: 15);
}
