import 'package:flutter/foundation.dart';

import '../../data/models/media.dart';
import '../../data/repositories/media_repository.dart';
import '../../data/services/api_client.dart';

enum MediaPhase { searching, done, failed, unavailable }

/// Sección "En los medios" de la ficha. El backend busca de forma asíncrona:
/// se consulta cada 3 s mientras esté `pending`/`running` (máx. ~30 s).
class WorkMediaViewModel extends ChangeNotifier {
  WorkMediaViewModel(this._media, this.workId);

  final MediaRepository _media;
  final String workId;

  static const pollInterval = Duration(seconds: 3);
  static const timeout = Duration(seconds: 30);

  MediaPhase phase = MediaPhase.searching;
  WorkMedia? media;
  String? message;
  bool socialExpanded = false;
  bool _disposed = false;

  /// En el orden del servidor (a igual relevancia, primero las que tienen portada).
  List<MediaMention> get news => media?.news ?? const [];

  /// Las 2 primeras van como tarjetas destacadas; el resto, tras "Ver más (N)".
  static const featuredCount = 2;
  List<MediaMention> get featuredNews => news.take(featuredCount).toList();
  List<MediaMention> get moreNews => news.skip(featuredCount).toList();
  bool showAllNews = false;

  void toggleMoreNews() {
    showAllNews = !showAllNews;
    notifyListeners();
  }
  bool get showSocial => media?.showSocial ?? false;

  Future<void> load() async {
    phase = MediaPhase.searching;
    message = null;
    _notify();
    final deadline = DateTime.now().add(timeout);
    try {
      while (!_disposed) {
        final m = await _media.getWorkMedia(workId);
        media = m;
        if (!m.status.inProgress) {
          phase = switch (m.status) {
            MediaSearchStatus.done => MediaPhase.done,
            MediaSearchStatus.disabled => MediaPhase.unavailable,
            // failed: listas vacías; no se inventa nada.
            _ => MediaPhase.failed,
          };
          break;
        }
        if (DateTime.now().isAfter(deadline)) {
          phase = MediaPhase.failed;
          message = 'La búsqueda en medios está tardando. Inténtalo en un momento.';
          break;
        }
        _notify();
        await Future.delayed(pollInterval);
      }
    } on ApiException catch (e) {
      // 404 = backend sin esta función todavía: se oculta la sección.
      phase = e.statusCode == 404 ? MediaPhase.unavailable : MediaPhase.failed;
      message = e.statusCode == 404 ? null : e.message;
    } catch (_) {
      phase = MediaPhase.failed;
    }
    _notify();
  }

  void toggleSocial() {
    socialExpanded = !socialExpanded;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
