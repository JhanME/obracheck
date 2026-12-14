import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

/// Estado de red. "Conectado" aquí significa que hay una interfaz de red;
/// que el servidor responda se comprueba al llamarlo.
abstract class ConnectivityService {
  Future<bool> isOnline();
  Future<bool> isWifi();

  /// Emite `true` cuando se recupera la conexión.
  Stream<bool> get onlineChanges;
}

class PlusConnectivityService implements ConnectivityService {
  final _c = Connectivity();

  static bool _online(List<ConnectivityResult> r) =>
      r.any((x) => x != ConnectivityResult.none && x != ConnectivityResult.bluetooth);

  @override
  Future<bool> isOnline() async {
    try {
      return _online(await _c.checkConnectivity());
    } catch (_) {
      return true; // si no se puede saber, se intenta y se maneja el error
    }
  }

  @override
  Future<bool> isWifi() async {
    try {
      final r = await _c.checkConnectivity();
      return r.contains(ConnectivityResult.wifi) || r.contains(ConnectivityResult.ethernet);
    } catch (_) {
      return false;
    }
  }

  @override
  Stream<bool> get onlineChanges => _c.onConnectivityChanged.map(_online).distinct();
}

/// Para pruebas y modo de ejemplo.
class FakeConnectivityService implements ConnectivityService {
  FakeConnectivityService({this.online = true, this.wifi = true});
  bool online;
  bool wifi;
  final _ctrl = StreamController<bool>.broadcast();

  void set(bool value) {
    online = value;
    _ctrl.add(value);
  }

  @override
  Future<bool> isOnline() async => online;

  @override
  Future<bool> isWifi() async => online && wifi;

  @override
  Stream<bool> get onlineChanges => _ctrl.stream;
}
