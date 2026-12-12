import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../../core/catalogs.dart';
import '../../data/models/subscription.dart';
import '../../data/models/work.dart';
import '../../data/repositories/subscription_repository.dart';
import '../../data/repositories/work_repository.dart';
import '../../data/services/api_client.dart';
import '../../data/services/location_service.dart';

class ZoneViewModel extends ChangeNotifier {
  ZoneViewModel(this._subs, this._works, this._location) {
    _sub = _subs.changes.listen((s) {
      // Solo sincroniza si no hay cambios locales sin guardar.
      if (!dirty) {
        _saved = s;
        draft = s;
        notifyListeners();
      }
    });
  }

  final SubscriptionRepository _subs;
  final WorkRepository _works;
  final LocationService _location;
  late final StreamSubscription<void> _sub;

  Subscription _saved = Subscription.defaults;
  Subscription draft = Subscription.defaults;
  List<Work> works = [];
  List<String> districts = [];

  bool loading = false;
  bool saving = false;
  bool locating = false;
  String? error;
  String? locationMessage;

  bool get dirty => !identical(draft, _saved);

  /// Obras con ubicación válida dentro del radio (las dudosas no entran por radio).
  List<Work> get worksInRadius {
    final c = draft.center;
    if (c == null) return const [];
    return works
        .where((w) => w.point != null && LocationService.distanceKm(c, w.point!) <= draft.radiusKm)
        .toList();
  }

  List<Work> get mapWorks => works.where((w) => w.hasValidLocation).toList();

  int get worksInDistricts => works.where((w) => draft.districts.contains(w.district)).length;

  Future<void> load() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      final r = await Future.wait([_subs.fetch(), _works.getWorks(), _works.getDistricts()]);
      _saved = draft = r[0] as Subscription;
      works = r[1] as List<Work>;
      districts = r[2] as List<String>;
    } on ApiException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'No pudimos cargar tu configuración.';
    }
    loading = false;
    notifyListeners();
  }

  void _edit(Subscription s) {
    draft = s;
    notifyListeners();
  }

  void setEnabled(bool v) => _edit(draft.copyWith(enabled: v));
  void setRadiusEnabled(bool v) => _edit(draft.copyWith(radiusEnabled: v));
  void setRadius(int km) => _edit(draft.copyWith(radiusKm: km));
  void setCenter(LatLng p) {
    locationMessage = null;
    _edit(draft.copyWith(center: p, radiusEnabled: true));
  }

  void setDistrictsEnabled(bool v) => _edit(draft.copyWith(districtsEnabled: v));
  void toggleDistrict(String d) {
    final s = {...draft.districts};
    s.contains(d) ? s.remove(d) : s.add(d);
    _edit(draft.copyWith(districts: s, districtsEnabled: s.isNotEmpty ? true : null));
  }

  void setFollowEnabled(bool v) => _edit(draft.copyWith(followEnabled: v));

  void toggleCategory(AlertCategory c) {
    final s = {...draft.categories};
    s.contains(c) ? s.remove(c) : s.add(c);
    _edit(draft.copyWith(categories: s));
  }

  void setAllCategories(bool all) =>
      _edit(draft.copyWith(categories: all ? AlertCategory.values.toSet() : {}));

  void toggleChannel(Channel c) {
    final s = {...draft.channels};
    s.contains(c) ? s.remove(c) : s.add(c);
    _edit(draft.copyWith(channels: s));
  }

  void setFrequency(Frequency f) => _edit(draft.copyWith(frequency: f));

  /// Ubicación autorizada como centro; si se niega, el usuario toca el mapa (T01).
  Future<LatLng?> useMyLocation() async {
    locating = true;
    notifyListeners();
    final r = await _location.current();
    locating = false;
    if (r.point != null) {
      setCenter(r.point!);
    } else {
      locationMessage = r.message;
      notifyListeners();
    }
    return r.point;
  }

  void discard() => _edit(_saved);

  /// Valida reglas de la spec y guarda. Devuelve mensaje para el usuario.
  Future<String> save() async {
    if (draft.radiusEnabled && draft.center == null) {
      return 'Elige el centro de tu zona tocando el mapa o usando tu ubicación.';
    }
    if (draft.districtsEnabled && draft.districts.isEmpty) {
      return 'Selecciona al menos un distrito o desactiva esa opción.';
    }
    if (draft.categories.isEmpty) return 'Elige al menos una categoría de alerta.';
    if (draft.channels.isEmpty) return 'Elige al menos un canal (push o correo).';
    saving = true;
    notifyListeners();
    try {
      _saved = draft = await _subs.save(draft);
      return draft.hasActiveScope
          ? 'Preferencias guardadas.'
          : 'Guardado. Ojo: no tienes ninguna modalidad activa, así que no recibirás alertas.';
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'No pudimos guardar. Inténtalo de nuevo.';
    } finally {
      saving = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}
