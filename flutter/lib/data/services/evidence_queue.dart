import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/json.dart';
import '../models/verification.dart';
import '../repositories/verification_repository.dart';
import 'connectivity_service.dart';

/// Verificación guardada sin conexión, "Pendiente de envío".
class QueuedEvidence {
  QueuedEvidence({required this.localId, required this.draft, required this.workName, this.lastError});

  final String localId;
  final EvidenceDraft draft;
  final String? workName;
  String? lastError;

  Map<String, dynamic> toJson() => {
        'local_id': localId,
        'work_id': draft.workId,
        'work_name': workName,
        'photo_path': draft.photoPath,
        'captured_at': draft.capturedAt.toUtc().toIso8601String(),
        'observations': draft.observations,
        'lat': draft.lat,
        'lon': draft.lon,
        'accuracy_m': draft.accuracyM,
        'notes': draft.notes,
      };

  factory QueuedEvidence.fromJson(Map<String, dynamic> j) => QueuedEvidence(
        localId: j['local_id'].toString(),
        workName: asString(j['work_name']),
        draft: EvidenceDraft(
          workId: j['work_id'].toString(),
          photoPath: j['photo_path'].toString(),
          capturedAt: DateTime.tryParse(j['captured_at']?.toString() ?? '') ?? DateTime.now().toUtc(),
          observations: asStringList(j['observations']),
          lat: asDouble(j['lat']),
          lon: asDouble(j['lon']),
          accuracyM: asDouble(j['accuracy_m']),
          notes: asString(j['notes']),
        ),
      );
}

/// Dónde se guarda la cola (archivo en el teléfono o memoria en pruebas).
abstract class EvidenceQueueStore {
  Future<List<QueuedEvidence>> load();
  Future<void> save(List<QueuedEvidence> items);

  /// Copia la foto a un lugar permanente; devuelve la nueva ruta.
  Future<String> keepPhoto(String path, String localId);
  Future<void> deletePhoto(String path);
}

class FileEvidenceQueueStore implements EvidenceQueueStore {
  Future<Directory> _dir() async {
    final d = Directory('${(await getApplicationSupportDirectory()).path}/evidence_queue');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  @override
  Future<List<QueuedEvidence>> load() async {
    try {
      final f = File('${(await _dir()).path}/queue.json');
      if (!await f.exists()) return [];
      return (jsonDecode(await f.readAsString()) as List)
          .whereType<Map>()
          .map((m) => QueuedEvidence.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  @override
  Future<void> save(List<QueuedEvidence> items) async {
    final f = File('${(await _dir()).path}/queue.json');
    await f.writeAsString(jsonEncode(items.map((e) => e.toJson()).toList()));
  }

  @override
  Future<String> keepPhoto(String path, String localId) async {
    try {
      final ext = path.contains('.') ? path.substring(path.lastIndexOf('.')) : '.jpg';
      final target = '${(await _dir()).path}/$localId$ext';
      await File(path).copy(target);
      return target;
    } catch (_) {
      return path;
    }
  }

  @override
  Future<void> deletePhoto(String path) async {
    try {
      if (path.contains('evidence_queue')) await File(path).delete();
    } catch (_) {}
  }
}

class MemoryEvidenceQueueStore implements EvidenceQueueStore {
  List<QueuedEvidence> items = [];

  @override
  Future<List<QueuedEvidence>> load() async => List.of(items);

  @override
  Future<void> save(List<QueuedEvidence> v) async => items = List.of(v);

  @override
  Future<String> keepPhoto(String path, String localId) async => path;

  @override
  Future<void> deletePhoto(String path) async {}
}

/// Cola de verificaciones sin conexión. La foto NO se analiza en el teléfono:
/// al volver la red se envía con POST /evidence y POST /evidence/{id}/analyze.
class EvidenceQueue extends ChangeNotifier {
  EvidenceQueue(this._repo, this._store, this._net) {
    _sub = _net.onlineChanges.listen((online) {
      if (online) flush();
    });
    _load();
  }

  final VerificationRepository _repo;
  final EvidenceQueueStore _store;
  final ConnectivityService _net;
  StreamSubscription<bool>? _sub;

  List<QueuedEvidence> _items = [];
  bool sending = false;
  Future<void>? _loading;

  /// Evidencias enviadas desde la cola (para avisar en pantalla).
  int sentCount = 0;

  List<QueuedEvidence> get pending => List.unmodifiable(_items);

  Future<void> _load() => _loading ??= () async {
        _items = await _store.load();
        notifyListeners();
        if (_items.isNotEmpty) unawaited(flush());
      }();

  Future<QueuedEvidence> enqueue(EvidenceDraft d, {String? workName}) async {
    await _load();
    final id = 'q_${DateTime.now().microsecondsSinceEpoch}';
    final photo = await _store.keepPhoto(d.photoPath, id);
    final item = QueuedEvidence(
      localId: id,
      workName: workName,
      draft: EvidenceDraft(
        workId: d.workId,
        photoPath: photo,
        capturedAt: d.capturedAt,
        observations: d.observations,
        lat: d.lat,
        lon: d.lon,
        accuracyM: d.accuracyM,
        notes: d.notes,
      ),
    );
    _items = [..._items, item];
    await _store.save(_items);
    notifyListeners();
    return item;
  }

  /// Envía en orden lo pendiente. Se detiene al primer error de red.
  Future<void> flush() async {
    await _load();
    if (sending || _items.isEmpty) return;
    if (!await _net.isOnline()) return;
    sending = true;
    notifyListeners();
    try {
      for (final item in List.of(_items)) {
        try {
          final ev = await _repo.submitEvidence(item.draft);
          try {
            await _repo.requestAnalysis(ev.id);
          } catch (_) {
            // La evidencia ya llegó; el análisis se puede pedir después.
          }
          _items = _items.where((e) => e.localId != item.localId).toList();
          sentCount++;
          await _store.save(_items);
          await _store.deletePhoto(item.draft.photoPath);
        } catch (e) {
          item.lastError = '$e';
          break;
        }
      }
    } finally {
      sending = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
