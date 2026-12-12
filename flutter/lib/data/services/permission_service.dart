import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

class StartupPermissions {
  const StartupPermissions({required this.location, required this.camera});
  final bool location;
  final bool camera;
}

/// Pide GPS y cámara al abrir la app (demo sin login).
/// Si se niegan, la app sigue funcionando: mapa en Lima y foto desde galería.
class PermissionService {
  Future<StartupPermissions> requestStartup() async {
    if (kIsWeb) return const StartupPermissions(location: true, camera: true);
    try {
      final r = await [Permission.locationWhenInUse, Permission.camera].request();
      return StartupPermissions(
        location: r[Permission.locationWhenInUse]?.isGranted ?? false,
        camera: r[Permission.camera]?.isGranted ?? false,
      );
    } catch (_) {
      // Plataforma sin soporte (p. ej. escritorio): se continúa sin bloquear.
      return const StartupPermissions(location: false, camera: false);
    }
  }

  Future<bool> openSettings() => openAppSettings();
}
