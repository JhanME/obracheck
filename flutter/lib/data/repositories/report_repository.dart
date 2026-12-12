import '../models/report.dart';
import '../services/api_client.dart';

abstract class ReportRepository {
  Future<Report> createDraft({
    required String workId,
    String? eventId,
    String? analysisId,
    List<String> evidenceIds = const [],
  });
  Future<Report> update(Report report);
  Future<Report> confirm(String id);

  /// URL para descargar el PDF (solo reportes confirmados). Null si no hay.
  Uri? pdfUri(String id);
}

class ApiReportRepository implements ReportRepository {
  ApiReportRepository(this._api);
  final ApiClient _api;

  @override
  Future<Report> createDraft({
    required String workId,
    String? eventId,
    String? analysisId,
    List<String> evidenceIds = const [],
  }) async =>
      Report.fromJson(Map<String, dynamic>.from(await _api.post('/reports', {
        'work_id': workId,
        'event_id': eventId,
        'analysis_id': analysisId,
        'evidence_ids': evidenceIds,
      })));

  @override
  Future<Report> update(Report r) async => Report.fromJson(Map<String, dynamic>.from(
      await _api.patch('/reports/${r.id}', {'fields': r.fields, 'evidence_ids': r.evidenceIds})));

  @override
  Future<Report> confirm(String id) async =>
      Report.fromJson(Map<String, dynamic>.from(await _api.post('/reports/$id/confirm')));

  @override
  Uri? pdfUri(String id) => Uri.parse('${_api.baseUrl}/reports/$id/pdf');
}
