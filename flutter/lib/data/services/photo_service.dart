import 'package:image_picker/image_picker.dart';

class PhotoService {
  final _picker = ImagePicker();

  /// Devuelve la ruta local de la foto o null si el usuario canceló.
  Future<String?> pick({required bool fromCamera}) async {
    try {
      final file = await _picker.pickImage(
        source: fromCamera ? ImageSource.camera : ImageSource.gallery,
        maxWidth: 2048,
        imageQuality: 85,
      );
      return file?.path;
    } catch (_) {
      // Permiso de cámara denegado o sin cámara: el usuario puede usar la galería.
      return null;
    }
  }
}
