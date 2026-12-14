import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../../config/app_config.dart';
import '../../core/formatters.dart';
import '../../data/models/work.dart';
import '../../data/models/work_results.dart';
import '../../data/repositories/work_repository.dart';
import '../../data/services/api_client.dart';
import '../../data/services/location_service.dart';

/// Pantalla principal: mapa centrado en el usuario con las obras cercanas.
/// Con ~6 000 obras, el mapa se pide por área visible (`bbox`) y la lista
/// se pagina en el servidor.
class ExploreViewModel extends ChangeNotifier {
  ExploreViewModel(this._works, this._location, {this.onNearbyLoaded});

  /// Avisa qué obras cercanas se cargaron (para guardar su explicación con wifi).
  final void Function(List<String> workIds)? onNearbyLoaded;

  final WorkRepository _works;
  final LocationService _location;

  static const nearbyRadiusKm = 5.0;
  static const nearbyMax = 10;
  static const _farKm = 30.0;
  static const _debounce = Duration(milliseconds: 400);

  // --- estado general
  bool loading = false;
  String? error;
  bool _disposed = false;
  List<District> districts = [];

  // --- filtros
  String query = '';
  final Set<String> selectedDistricts = {};
  final Set<WorkStatus> selectedStatuses = {};
  bool showMap = true;

  // --- ubicación
  LatLng? userLocation;
  String? locationMessage;
  bool locating = false;
  bool farFromWorks = false;

  // --- mapa
  List<Work> mapWorks = [];
  bool truncated = false;
  int hiddenFromMap = 0;
  bool mapLoading = false;
  String? mapError;
  GeoBounds? _viewport;
  Timer? _mapTimer;
  int _mapSeq = 0;

  // --- lista
  List<Work> listItems = [];
  int? listTotal;
  String? _cursor;
  bool listLoading = false;
  bool get hasMore => _cursor != null;
  Timer? _queryTimer;

  // --- cercanas
  List<Work> nearby = [];

  WorkQuery _query({LatLng? near, double? radiusKm, bool sort = false}) => WorkQuery(
        q: query,
        districts: {...selectedDistricts},
        statuses: {...selectedStatuses},
        near: near,
        radiusKm: radiusKm,
        sortByDistance: sort,
      );

  bool get hasFilters => selectedDistricts.isNotEmpty || selectedStatuses.isNotEmpty;
  bool get anyApproximate => mapWorks.any((w) => w.isApproximate);

  LatLng get mapCenter =>
      (userLocation != null && !farFromWorks) ? userLocation! : AppConfig.limaCenter;
  double get mapZoom => (userLocation != null && !farFromWorks) ? 14 : 12;

  double? distanceTo(Work w) {
    if (w.distanceKm != null) return w.distanceKm;
    final here = userLocation;
    if (here == null || w.point == null) return null;
    return LocationService.distanceKm(here, w.point!);
  }

  String distanceLabel(Work w) => Fmt.distance(distanceTo(w));

  // ------------------------------------------------------------------ inicio

  /// Distritos + ubicación + cercanas. El mapa se carga cuando informa su área.
  Future<void> init() async {
    loading = true;
    error = null;
    _notify();
    try {
      await Future.wait([
        _works.getDistricts().then((d) => districts = d),
        _locate(askPermission: false),
      ]);
      await _refreshNearby();
    } on ApiException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'No pudimos cargar las obras.';
    }
    loading = false;
    _notify();
  }

  Future<void> _locate({required bool askPermission}) async {
    final r = await _location.current(askPermission: askPermission);
    userLocation = r.point ?? userLocation;
    locationMessage = r.message;
  }

  Future<void> _refreshNearby() async {
    final here = userLocation;
    if (here == null) {
      nearby = [];
      farFromWorks = false;
      return;
    }
    final page = await _works.searchWorks(
        _query(near: here, radiusKm: nearbyRadiusKm, sort: true),
        limit: nearbyMax * 2);
    // Se ordena también aquí por si el servidor no aplica sort=distance.
    nearby = page.items.where((w) => w.hasValidLocation).toList()
      ..sort((a, b) => (distanceTo(a) ?? double.infinity).compareTo(distanceTo(b) ?? double.infinity));
    if (nearby.length > nearbyMax) nearby = nearby.sublist(0, nearbyMax);
    if (nearby.isNotEmpty) onNearbyLoaded?.call([for (final w in nearby) w.id]);
    if (nearby.isEmpty) {
      final far = await _works.searchWorks(
          WorkQuery(near: here, radiusKm: _farKm), limit: 1);
      farFromWorks = far.items.isEmpty;
    } else {
      farFromWorks = false;
    }
  }

  // ------------------------------------------------------------------ mapa

  void onViewportChanged(GeoBounds b) {
    _viewport = b;
    _mapTimer?.cancel();
    _mapTimer = Timer(_debounce, loadMap);
  }

  Future<void> loadMap() async {
    final seq = ++_mapSeq;
    mapLoading = true;
    _notify();
    try {
      final r = await _works.getMapWorks(bbox: _viewport, query: _query());
      if (seq != _mapSeq) return; // llegó una respuesta más nueva
      mapWorks = r.items;
      truncated = r.truncated;
      hiddenFromMap = r.excludedUnlocated;
      mapError = null;
    } on ApiException catch (e) {
      if (seq == _mapSeq) mapError = e.message;
    } catch (_) {
      if (seq == _mapSeq) mapError = 'No pudimos cargar las obras del mapa.';
    }
    if (seq == _mapSeq) {
      mapLoading = false;
      _notify();
    }
  }

  // ------------------------------------------------------------------ lista

  Future<void> loadList({bool more = false}) async {
    if (listLoading || (more && !hasMore)) return;
    listLoading = true;
    if (!more) {
      _cursor = null;
      listItems = [];
    }
    _notify();
    try {
      final page = await _works.searchWorks(
        _query(near: userLocation, sort: userLocation != null),
        cursor: more ? _cursor : null,
      );
      listItems = [...listItems, ...page.items];
      listTotal = page.total;
      _cursor = page.nextCursor;
      error = null;
    } on ApiException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'No pudimos cargar las obras.';
    }
    listLoading = false;
    _notify();
  }

  // ------------------------------------------------------------------ acciones

  void _reload() {
    loadMap();
    if (!showMap) loadList();
  }

  void setQuery(String q) {
    query = q;
    _queryTimer?.cancel();
    _queryTimer = Timer(_debounce, _reload);
  }

  void toggleDistrict(String d) {
    selectedDistricts.contains(d) ? selectedDistricts.remove(d) : selectedDistricts.add(d);
    _notify();
    _reload();
  }

  void toggleStatus(WorkStatus s) {
    selectedStatuses.contains(s) ? selectedStatuses.remove(s) : selectedStatuses.add(s);
    _notify();
    _reload();
  }

  void clearFilters() {
    selectedDistricts.clear();
    selectedStatuses.clear();
    _notify();
    _reload();
  }

  void toggleView() {
    showMap = !showMap;
    _notify();
    if (!showMap && listItems.isEmpty) loadList();
  }

  /// Botón "Cerca de mí": devuelve el punto al que mover el mapa.
  Future<LatLng?> locate() async {
    locating = true;
    _notify();
    await _locate(askPermission: true);
    try {
      await _refreshNearby();
    } catch (_) {}
    locating = false;
    _notify();
    return userLocation == null ? null : mapCenter;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _mapTimer?.cancel();
    _queryTimer?.cancel();
    super.dispose();
  }
}
