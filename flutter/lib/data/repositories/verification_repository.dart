import 'dart:convert';

import '../models/verification.dart';
import '../services/api_client.dart';

abstract class VerificationRepository {
  Future<Evidence> submitEvidence(EvidenceDraft draft);

  /// Encola el análisis y devuelve `analysis_id`.
  Future<String> requestAnalysis(String evidenceId);
  Future<Analysis> getAnalysis(String analysisId);
  Future<List<Evidence>> myEvidence();
}

class ApiVerificationRepository implements VerificationRepository {
  ApiVerificationRepository(this._api);
  final ApiClient _api;

  @override
  Future<Evidence> submitEvidence(EvidenceDraft d) async {
    final res = await _api.postMultipart(
      '/evidence',
      fileField: 'photo',
      filePath: d.photoPath,
      fields: {
        'work_id': d.workId,
        'captured_at': d.capturedAt.toUtc().toIso8601String(),
        'observations': jsonEncode(d.observations),
        if (d.lat != null) 'lat': d.lat.toString(),
        if (d.lon != null) 'lon': d.lon.toString(),
        if (d.accuracyM != null) 'location_accuracy_m': d.accuracyM.toString(),
        if (d.notes != null && d.notes!.trim().isNotEmpty) 'notes': d.notes!.trim(),
      },
    );
    return Evidence.fromJson(Map<String, dynamic>.from(res));
  }

  @override
  Future<String> requestAnalysis(String evidenceId) async {
    final res = await _api.post('/evidence/$evidenceId/analyze');
    return (res as Map)['analysis_id'].toString();
  }

  @override
  Future<Analysis> getAnalysis(String id) async =>
      Analysis.fromJson(Map<String, dynamic>.from(await _api.get('/analyses/$id')));

  @override
  Future<List<Evidence>> myEvidence() async {
    final res = await _api.get('/evidence');
    final items = (res is Map ? res['items'] : res) as List;
    return items.map((e) => Evidence.fromJson(Map<String, dynamic>.from(e))).toList();
  }
}
