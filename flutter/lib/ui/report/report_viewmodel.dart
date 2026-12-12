import 'package:flutter/foundation.dart';

import '../../config/app_config.dart';
import '../../data/models/report.dart';
import '../../data/repositories/report_repository.dart';
import '../../data/services/api_client.dart';

class ReportViewModel extends ChangeNotifier {
  ReportViewModel(this._reports,
      {required this.workId, this.eventId, this.analysisId, this.evidenceIds = const []});

  final ReportRepository _reports;
  final String workId;
  final String? eventId;
  final String? analysisId;
  final List<String> evidenceIds;

  Report? report;
  bool loading = false;
  bool saving = false;
  String? error;

  bool get confirmed => report?.isConfirmed ?? false;
  String get officialChannelUrl => report?.officialChannelUrl ?? AppConfig.officialReportUrl;
  Uri? get pdfUri => report == null || !confirmed ? null : _reports.pdfUri(report!.id);

  Future<void> create() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      report = await _reports.createDraft(
          workId: workId, eventId: eventId, analysisId: analysisId, evidenceIds: evidenceIds);
    } on ApiException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'No pudimos preparar el borrador.';
    }
    loading = false;
    notifyListeners();
  }

  void editField(String key, String value) {
    final r = report;
    if (r == null || r.isConfirmed) return;
    report = r.copyWith(fields: {...r.fields, key: value});
    // Sin notifyListeners: el TextField ya muestra el texto; evita reconstruir.
  }

  /// Guarda los cambios y confirma. Nada se envía a ninguna entidad.
  Future<String> confirm() async {
    final r = report;
    if (r == null) return '';
    saving = true;
    notifyListeners();
    try {
      await _reports.update(r);
      report = await _reports.confirm(r.id);
      return 'Reporte confirmado. Ahora puedes descargarlo y presentarlo en el canal oficial.';
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'No pudimos confirmar el reporte.';
    } finally {
      saving = false;
      notifyListeners();
    }
  }
}
