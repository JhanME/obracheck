import '../../core/json.dart';

/// Datos que el ciudadano captura antes de subir (`POST /evidence`).
class EvidenceDraft {
  const EvidenceDraft({
    required this.workId,
    required this.photoPath,
    required this.capturedAt,
    required this.observations,
    this.lat,
    this.lon,
    this.accuracyM,
    this.notes,
  });

  final String workId;
  final String photoPath;
  final DateTime capturedAt;
  final List<String> observations;
  final double? lat;
  final double? lon;
  final double? accuracyM;
  final String? notes;
}

class Evidence {
  const Evidence({
    required this.id,
    required this.workId,
    this.capturedAt,
    this.lat,
    this.lon,
    this.observations = const [],
    this.notes,
    this.photoUrl,
    this.distanceToWorkM,
  });

  final String id;
  final String workId;
  final DateTime? capturedAt;
  final double? lat;
  final double? lon;
  final List<String> observations;
  final String? notes;
  final String? photoUrl;
  final double? distanceToWorkM;

  factory Evidence.fromJson(Map<String, dynamic> j) => Evidence(
        id: j['id'].toString(),
        workId: j['work_id'].toString(),
        capturedAt: asDate(j['captured_at']),
        lat: asDouble(j['lat']),
        lon: asDouble(j['lon']),
        observations: asStringList(j['observations']),
        notes: asString(j['notes']),
        photoUrl: asString(j['photo_url']),
        distanceToWorkM: asDouble(j['distance_to_work_m']),
      );
}

enum AnalysisStatus {
  pending,
  running,
  done,
  failed;

  static AnalysisStatus fromCode(String? c) =>
      values.firstWhere((s) => s.name == c, orElse: () => pending);
}

enum AnalysisResult {
  compatible('compatible', 'Sin inconsistencias detectadas'),
  possibleInconsistency('possible_inconsistency', 'Posible inconsistencia'),
  insufficient('insufficient', 'Evidencia insuficiente');

  const AnalysisResult(this.code, this.label);
  final String code;
  final String label;

  static AnalysisResult? fromCode(String? c) =>
      values.where((r) => r.code == c).firstOrNull;
}

class Finding {
  const Finding(this.claim, this.sourceIds);
  final String claim;
  final List<String> sourceIds;

  factory Finding.fromJson(Map<String, dynamic> j) =>
      Finding(asString(j['claim']) ?? '', asStringList(j['source_ids']));
}

/// `GET /analyses/{id}`
class Analysis {
  const Analysis({
    required this.id,
    required this.status,
    this.evidenceId,
    this.workId,
    this.result,
    this.summary,
    this.findings = const [],
    this.limitations = const [],
    this.documentedCauses = const [],
    this.possibleImpacts = const [],
    this.suggestedActions = const [],
    this.observationsUsed = const [],
    this.modelVersion,
    this.simulated = false,
    this.errorMessage,
  });

  final String id;
  final AnalysisStatus status;
  final String? evidenceId;
  final String? workId;
  final AnalysisResult? result;
  final String? summary;
  final List<Finding> findings;
  final List<String> limitations;
  final List<String> documentedCauses;
  final List<String> possibleImpacts;
  final List<String> suggestedActions;
  final List<String> observationsUsed;
  final String? modelVersion;
  final bool simulated;
  final String? errorMessage;

  bool get isFinished =>
      status == AnalysisStatus.done || status == AnalysisStatus.failed;

  factory Analysis.fromJson(Map<String, dynamic> j) {
    final err = j['error'];
    return Analysis(
      id: j['id'].toString(),
      status: AnalysisStatus.fromCode(asString(j['status'])),
      evidenceId: asString(j['evidence_id']),
      workId: asString(j['work_id']),
      result: AnalysisResult.fromCode(asString(j['result'])),
      summary: asString(j['summary']),
      findings: asList(j['findings'], Finding.fromJson),
      limitations: asStringList(j['limitations']),
      documentedCauses: asStringList(j['documented_causes']),
      possibleImpacts: asStringList(j['possible_impacts']),
      suggestedActions: asStringList(j['suggested_actions']),
      observationsUsed: asStringList(j['observations_used']),
      modelVersion: asString(j['model_version']),
      simulated: j['simulated'] == true,
      errorMessage: err is Map ? asString(err['message']) : asString(err),
    );
  }
}
