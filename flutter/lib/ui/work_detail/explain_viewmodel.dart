import 'package:flutter/foundation.dart';

import '../../data/services/connectivity_service.dart';
import '../../data/services/explain_service.dart';
import '../../data/services/local_llm_service.dart';

/// "Explícame esta obra" en la ficha.
class ExplainViewModel extends ChangeNotifier {
  ExplainViewModel(this._service, this._net, this.workId) {
    _service.localLlm.state.addListener(notifyListeners);
  }

  final ExplainService _service;
  final ConnectivityService _net;
  final String workId;

  bool loading = false;
  ExplainResult? result;
  String? error;
  bool _disposed = false;

  LocalLlmState get localState => _service.localLlm.state.value;
  int get downloadBytes => _service.localLlm.downloadBytes;

  /// Guarda el contexto al abrir la ficha (para poder explicarla sin conexión).
  Future<void> prefetch() async {
    await _service.prefetch([workId]);
    await _service.localLlm.refresh();
  }

  Future<void> explain() async {
    loading = true;
    error = null;
    _notify();
    try {
      result = await _service.explain(workId);
    } on ExplainUnavailable {
      result = null;
      error = ExplainUnavailable.message;
    } catch (_) {
      result = null;
      error = 'No se pudo generar la explicación. Inténtalo de nuevo.';
    }
    loading = false;
    _notify();
  }

  /// La descarga del modelo (varios GB) solo con wifi.
  Future<bool> canDownloadModel() => _net.isWifi();

  Future<void> downloadModel() => _service.localLlm.download();

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _service.localLlm.state.removeListener(notifyListeners);
    super.dispose();
  }
}
