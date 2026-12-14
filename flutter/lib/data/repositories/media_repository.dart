import '../models/media.dart';
import '../services/api_client.dart';

/// Menciones de la obra en medios (y, en casos extremos, redes sociales).
/// Asíncrono en el servidor: la primera respuesta puede venir `pending`.
abstract class MediaRepository {
  Future<WorkMedia> getWorkMedia(String workId);
}

class ApiMediaRepository implements MediaRepository {
  ApiMediaRepository(this._api);
  final ApiClient _api;

  @override
  Future<WorkMedia> getWorkMedia(String workId) async =>
      WorkMedia.fromJson(Map<String, dynamic>.from(await _api.get('/works/$workId/media') as Map));
}
