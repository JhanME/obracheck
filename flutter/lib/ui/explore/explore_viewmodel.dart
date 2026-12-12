import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../../config/app_config.dart';
import '../../core/formatters.dart';
import '../../data/models/work.dart';
import '../../data/repositories/work_repository.dart';
import '../../data/services/api_client.dart';
import '../../data/services/location_service.dart';

/// Pantalla principal: mapa centrado en el usuario con las obras cercanas.
class ExploreViewModel extends ChangeNotifier {
  ExploreViewModel(this._works, this._location);

  final WorkRepository _works;
  final LocationService _location;

  /// Radio para "obras cercanas" del carrusel.
  static const nearbyRadiusKm = 5.0;
  static const nearbyMax = 10;

  /// Si no hay ninguna obra a esta distancia, se centra en Lima.
  static const _farKm = 30.0;

  List<Work> _all = [];
  List<String> districts = [];
  bool loading = false;
  String? error;

  String query = '';
  final Set<String> selectedDistricts = {};
  final Set<WorkStatus> selectedStatuses = {};
  bool showMap = true;

  LatLng? userLocation;
  String? locationMessage;
  bool locating = false;

  // ---------------------------------------------------------------- derivados

  double? distanceTo(Work w) {
    final here = userLocation;
    if (here == null || w.point == null) return null;
    return LocationService.distanceKm(here, w.point!);
  }

  List<Work> get filtered {
    final q = query.trim().toLowerCase();
    final list = _all.where((w) {
      if (q.isNotEmpty &&
          !'${w.name} ${w.cui ?? ''} ${w.entity ?? ''}'.toLowerCase().contains(q)) {
        return false;
      }
      if (selectedDistricts.isNotEmpty && !selectedDistricts.contains(w.district)) {
        return false;
      }
      if (selectedStatuses.isNotEmpty && !selectedStatuses.contains(w.status)) {
        return false;
      }
      return true;
    }).toList();
    if (userLocation != null) {
      list.sort((a, b) =>
          (distanceTo(a) ?? double.infinity).compareTo(distanceTo(b) ?? double.infinity));
    }
    return list;
  }

  /// Solo ubicaciones válidas van al mapa (T02).
  List<Work> get mapWorks => filtered.where((w) => w.hasValidLocation).toList();
  int get hiddenFromMap => filtered.length - mapWorks.length;
  bool get hasFilters => selectedDistricts.isNotEmpty || selectedStatuses.isNotEmpty;

  /// Obras más cercanas al usuario (ordenadas), para el carrusel.
  List<Work> get nearby => userLocation == null
      ? const []
      : mapWorks.where((w) => distanceTo(w)! <= nearbyRadiusKm).take(nearbyMax).toList();

  /// El usuario está lejos de todas las obras del dataset (p. ej. fuera de Lima).
  bool get farFromWorks {
    if (userLocation == null || _all.isEmpty) return false;
    return !_all.any((w) => (distanceTo(w) ?? double.infinity) <= _farKm);
  }

  LatLng get mapCenter =>
      (userLocation != null && !farFromWorks) ? userLocation! : AppConfig.limaCenter;

  double get mapZoom => (userLocation != null && !farFromWorks) ? 14 : 12;

  String distanceLabel(Work w) => Fmt.distance(distanceTo(w));

  // ---------------------------------------------------------------- acciones

  /// Carga obras y ubicación en paralelo (los permisos ya se pidieron al abrir).
  Future<void> init() async {
    loading = true;
    error = null;
    notifyListeners();
    await Future.wait([_loadWorks(), _locate(askPermission: false)]);
    loading = false;
    notifyListeners();
  }

  Future<void> load() async {
    loading = _all.isEmpty;
    error = null;
    notifyListeners();
    await _loadWorks();
    loading = false;
    notifyListeners();
  }

  Future<void> _loadWorks() async {
    try {
      final results = await Future.wait([_works.getWorks(), _works.getDistricts()]);
      _all = results[0] as List<Work>;
      districts = results[1] as List<String>;
    } on ApiException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'No pudimos cargar las obras.';
    }
  }

  Future<void> _locate({required bool askPermission}) async {
    final r = await _location.current(askPermission: askPermission);
    userLocation = r.point ?? userLocation;
    locationMessage = r.message;
  }

  /// Botón "Cerca de mí": devuelve el punto al que mover el mapa.
  Future<LatLng?> locate() async {
    locating = true;
    notifyListeners();
    await _locate(askPermission: true);
    locating = false;
    notifyListeners();
    return userLocation == null ? null : mapCenter;
  }

  void setQuery(String q) {
    query = q;
    notifyListeners();
  }

  void toggleDistrict(String d) {
    selectedDistricts.contains(d) ? selectedDistricts.remove(d) : selectedDistricts.add(d);
    notifyListeners();
  }

  void toggleStatus(WorkStatus s) {
    selectedStatuses.contains(s) ? selectedStatuses.remove(s) : selectedStatuses.add(s);
    notifyListeners();
  }

  void clearFilters() {
    selectedDistricts.clear();
    selectedStatuses.clear();
    notifyListeners();
  }

  void toggleView() {
    showMap = !showMap;
    notifyListeners();
  }
}
