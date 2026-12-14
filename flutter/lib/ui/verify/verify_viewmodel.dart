import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../config/app_config.dart';
import '../../core/catalogs.dart';
import '../../data/models/verification.dart';
import '../../data/models/work.dart';
import '../../data/repositories/verification_repository.dart';
import '../../data/repositories/work_repository.dart';
import '../../data/services/api_client.dart';
import '../../data/services/connectivity_service.dart';
import '../../data/services/evidence_queue.dart';
import '../../data/services/location_service.dart';
import '../../data/services/photo_service.dart';

/// queued = guardada sin conexión («Pendiente de envío»).
enum VerifyPhase { editing, uploading, analyzing, done, failed, queued }

class VerifyViewModel extends ChangeNotifier {
  VerifyViewModel(this._works, this._verification, this._photos, this._location,
      {Work? initialWork, this.queue, ConnectivityService? connectivity})
      : selectedWork = initialWork,
        _net = connectivity;

  final WorkRepository _works;
  final VerificationRepository _verification;
  final PhotoService _photos;
  final LocationService _location;

  /// Cola sin conexión (opcional: sin ella, un fallo de red se muestra como error).
  final EvidenceQueue? queue;
  final ConnectivityService? _net;

  // --- selección de obra
  List<Work> works = [];
  bool loadingWorks = false;
  Work? selectedWork;

  // --- captura
  String? photoPath;
  DateTime? capturedAt;
  double? lat, lon, accuracyM;
  String? locationMessage;
  final Set<String> observations = {};
  String notes = '';

  // --- envío / análisis
  VerifyPhase phase = VerifyPhase.editing;
  String? error;
  Evidence? evidence;
  Analysis? analysis;
  bool _disposed = false;

  bool get hasLocation => lat != null && lon != null;
  bool get busy => phase == VerifyPhase.uploading || phase == VerifyPhase.analyzing;
  bool get canSubmit => selectedWork != null && photoPath != null && !busy;

  /// Pares de observaciones contradictorias seleccionadas: se pide aclaración,
  /// no se bloquea el envío ni se asume falsedad.
  List<(Observation, Observation)> get contradictions => [
        for (final (a, b) in Observations.contradictions)
          if (observations.contains(a) && observations.contains(b))
            (
              Observations.all.firstWhere((o) => o.code == a),
              Observations.all.firstWhere((o) => o.code == b)
            ),
      ];

  String? get missingRequirement {
    if (selectedWork == null) return 'Primero elige la obra que vas a verificar.';
    if (photoPath == null) return 'Toma una foto de la obra o de su cartel.';
    return null;
  }

  Timer? _searchTimer;

  /// Búsqueda en el servidor (el dataset es grande para filtrarlo en el teléfono).
  Future<void> loadWorks([String q = '']) async {
    loadingWorks = true;
    _notify();
    try {
      works = (await _works.searchWorks(WorkQuery(q: q), limit: 40)).items;
    } catch (_) {
      works = [];
    }
    loadingWorks = false;
    _notify();
  }

  void searchWorks(String q) {
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 350), () => loadWorks(q));
  }

  void selectWork(Work w) {
    selectedWork = w;
    _notify();
  }

  Future<void> takePhoto({required bool fromCamera}) async {
    final path = await _photos.pick(fromCamera: fromCamera);
    if (path == null) return;
    photoPath = path;
    capturedAt = DateTime.now().toUtc();
    _notify();
    // GPS opcional: se registra si hay permiso.
    final r = await _location.current();
    lat = r.point?.latitude;
    lon = r.point?.longitude;
    accuracyM = r.accuracyM;
    locationMessage = r.ok ? null : r.message;
    _notify();
  }

  void toggleObservation(String code) {
    observations.contains(code) ? observations.remove(code) : observations.add(code);
    _notify();
  }

  void setNotes(String v) => notes = v;

  Future<void> submit() async {
    if (!canSubmit) return;
    error = null;
    analysis = null;
    phase = VerifyPhase.uploading;
    _notify();
    final draft = _draft();
    final net = _net;
    if (evidence == null && queue != null && net != null && !await net.isOnline()) {
      return _enqueue(draft);
    }
    try {
      evidence ??= await _verification.submitEvidence(draft);
      await _analyze();
    } on ApiException catch (e) {
      if (evidence == null && queue != null && e.statusCode == 0) return _enqueue(draft);
      _fail(e.message);
    } catch (_) {
      _fail('No pudimos enviar tu verificación. Tu información no se perdió: puedes reintentar.');
    }
  }

  EvidenceDraft _draft() => EvidenceDraft(
        workId: selectedWork!.id,
        photoPath: photoPath!,
        capturedAt: capturedAt ?? DateTime.now().toUtc(),
        observations: observations.toList()..sort(),
        lat: lat,
        lon: lon,
        accuracyM: accuracyM,
        notes: notes.trim().isEmpty ? null : notes.trim(),
      );

  /// Sin red: se guarda (foto, observaciones, notas, GPS, captured_at) y se
  /// envía sola al recuperar la conexión. No se analiza en el teléfono.
  Future<void> _enqueue(EvidenceDraft d) async {
    await queue!.enqueue(d, workName: selectedWork?.name);
    phase = VerifyPhase.queued;
    _notify();
  }

  /// Reintenta solo el análisis, sin volver a subir la foto.
  Future<void> retry() => evidence == null ? submit() : _guardedAnalyze();

  Future<void> _guardedAnalyze() async {
    error = null;
    try {
      await _analyze();
    } on ApiException catch (e) {
      _fail(e.message);
    } catch (_) {
      _fail('El análisis no está disponible en este momento.');
    }
  }

  Future<void> _analyze() async {
    phase = VerifyPhase.analyzing;
    _notify();
    final id = await _verification.requestAnalysis(evidence!.id);
    final deadline = DateTime.now().add(AppConfig.analysisTimeout);
    while (!_disposed) {
      final a = await _verification.getAnalysis(id);
      if (a.isFinished) {
        if (a.status == AnalysisStatus.failed) {
          // T10: no se inventa explicación; se ofrece reintento.
          _fail(a.errorMessage ?? 'No pudimos analizar ahora. Puedes reintentar.');
        } else {
          analysis = a;
          phase = VerifyPhase.done;
          _notify();
        }
        return;
      }
      if (DateTime.now().isAfter(deadline)) {
        _fail('El análisis está tardando más de lo normal. Puedes reintentar en unos minutos.');
        return;
      }
      await Future.delayed(AppConfig.analysisPollInterval);
    }
  }

  void _fail(String msg) {
    error = msg;
    phase = VerifyPhase.failed;
    _notify();
  }

  /// "Aportar más evidencia" — misma obra, captura nueva.
  void reset({bool keepWork = true}) {
    if (!keepWork) selectedWork = null;
    photoPath = null;
    capturedAt = null;
    lat = lon = accuracyM = null;
    locationMessage = null;
    observations.clear();
    notes = '';
    evidence = null;
    analysis = null;
    error = null;
    phase = VerifyPhase.editing;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _searchTimer?.cancel();
    super.dispose();
  }
}
