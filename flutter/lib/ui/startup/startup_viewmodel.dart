import 'package:flutter/foundation.dart';

import '../../data/services/permission_service.dart';

/// Arranque de la demo: solo pide permisos (no hay login).
class StartupViewModel extends ChangeNotifier {
  StartupViewModel(this._permissions);
  final PermissionService _permissions;

  bool ready = false;
  StartupPermissions? granted;

  Future<void> start() async {
    granted = await _permissions.requestStartup();
    ready = true;
    notifyListeners();
  }
}
