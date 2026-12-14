import '../../core/json.dart';
import 'source.dart';
import 'work.dart';

class Snapshot {
  const Snapshot({
    required this.id,
    this.status = WorkStatus.desconocido,
    this.budgetInitial,
    this.budgetCurrent,
    this.startDate,
    this.endDate,
    this.originalEndDate,
    this.physicalPlanned,
    this.physicalActual,
    this.financialProgress,
    this.sourceId,
    this.observedAt,
  });

  final String id;
  final WorkStatus status;
  final double? budgetInitial;
  final double? budgetCurrent;
  final DateTime? startDate;
  final DateTime? endDate;
  final DateTime? originalEndDate;
  final double? physicalPlanned;
  final double? physicalActual;
  final double? financialProgress;
  final String? sourceId;
  final DateTime? observedAt;

  factory Snapshot.fromJson(Map<String, dynamic> j) => Snapshot(
        id: j['id'].toString(),
        status: WorkStatus.fromCode(asString(j['status'])),
        budgetInitial: asDouble(j['budget_initial']),
        budgetCurrent: asDouble(j['budget_current']),
        startDate: asDate(j['start_date']),
        endDate: asDate(j['end_date']),
        originalEndDate: asDate(j['original_end_date']),
        physicalPlanned: asDouble(j['physical_planned']),
        physicalActual: asDouble(j['physical_actual']),
        financialProgress: asDouble(j['financial_progress']),
        sourceId: asString(j['source_id']),
        observedAt: asDate(j['observed_at']),
      );
}

class Extension {
  const Extension({this.days, this.approvedAt, this.reason, this.sourceId});
  final int? days;
  final DateTime? approvedAt;
  final String? reason;
  final String? sourceId;

  factory Extension.fromJson(Map<String, dynamic> j) => Extension(
        days: asInt(j['days']),
        approvedAt: asDate(j['approved_at']),
        reason: asString(j['reason']),
        sourceId: asString(j['source_id']),
      );
}

class Incident {
  const Incident({this.date, this.type, this.description, this.sourceId});
  final DateTime? date;
  final String? type;
  final String? description;
  final String? sourceId;

  factory Incident.fromJson(Map<String, dynamic> j) => Incident(
        date: asDate(j['date']),
        type: asString(j['type']),
        description: asString(j['description']),
        sourceId: asString(j['source_id']),
      );
}

/// Documento, adenda o informe de control vinculado a la obra.
class WorkDocument {
  const WorkDocument(
      {required this.title, this.type, this.url, this.publishedAt, this.sourceId, this.situation});
  final String title;
  final String? type;
  final String? url;
  final DateTime? publishedAt;
  final String? sourceId;
  final String? situation;

  factory WorkDocument.fromJson(Map<String, dynamic> j) => WorkDocument(
        title: asString(j['title']) ?? 'Documento',
        type: asString(j['type']),
        url: asString(j['url']),
        publishedAt: asDate(j['published_at']),
        sourceId: asString(j['source_id']),
        situation: asString(j['situation']),
      );
}

/// `details` de la ficha (v0.3): solo trae las claves con dato.
class WorkExtraDetails {
  const WorkExtraDetails({
    this.codigoInfobras,
    this.workType,
    this.modality,
    this.contractor,
    this.sourceUrl,
    this.districts = const [],
  });
  final String? codigoInfobras;
  final String? workType;
  final String? modality;
  final String? contractor;
  final String? sourceUrl;
  final List<String> districts;

  bool get isEmpty =>
      codigoInfobras == null &&
      workType == null &&
      modality == null &&
      contractor == null &&
      sourceUrl == null &&
      districts.isEmpty;

  factory WorkExtraDetails.fromJson(Map<String, dynamic> j) => WorkExtraDetails(
        codigoInfobras: asString(j['codigo_infobras']),
        workType: asString(j['work_type']),
        modality: asString(j['modality']),
        contractor: asString(j['contractor']),
        sourceUrl: asString(j['source_url']),
        districts: asStringList(j['districts']),
      );
}

/// Respuesta de `GET /works/{id}` (ficha de obra).
class WorkDetail {
  const WorkDetail({
    required this.work,
    this.address,
    this.current,
    this.timeElapsedPct,
    this.extensions = const [],
    this.incidents = const [],
    this.documents = const [],
    this.controlReports = const [],
    this.sources = const [],
    this.dataNotes = const [],
    this.lastUpdatedAt,
    this.isFollowing,
    this.locationNote,
    this.reportedAmount,
    this.details = const WorkExtraDetails(),
  });

  final Work work;
  final String? address;
  final Snapshot? current;
  final double? timeElapsedPct;
  final List<Extension> extensions;
  final List<Incident> incidents;
  final List<WorkDocument> documents;
  final List<WorkDocument> controlReports;
  final List<Source> sources;
  final List<String> dataNotes;
  final DateTime? lastUpdatedAt;
  final bool? isFollowing;

  /// Aviso cuando la ubicación es aproximada (v0.3); null si es exacta.
  final String? locationNote;

  /// "Monto de obra" de INFOBRAS: NO es presupuesto (mostrar "Monto reportado").
  final double? reportedAmount;
  final WorkExtraDetails details;

  Source? source(String? id) =>
      id == null ? null : sources.where((s) => s.id == id).firstOrNull;

  factory WorkDetail.fromJson(Map<String, dynamic> j) {
    final snap = j['current_snapshot'];
    final current =
        snap is Map ? Snapshot.fromJson(Map<String, dynamic>.from(snap)) : null;
    // El item de obra se arma con los campos raíz + snapshot vigente.
    final work = Work.fromJson({
      ...j,
      'physical_planned': current?.physicalPlanned,
      'physical_actual': current?.physicalActual,
      'end_date': dateOnly(current?.endDate),
    });
    return WorkDetail(
      work: work,
      address: asString(j['address']),
      current: current,
      timeElapsedPct: asDouble(j['time_elapsed_pct']),
      extensions: asList(j['extensions'], Extension.fromJson),
      incidents: asList(j['incidents'], Incident.fromJson),
      documents: asList(j['documents'], WorkDocument.fromJson),
      controlReports: asList(j['control_reports'], WorkDocument.fromJson),
      sources: asList(j['sources'], Source.fromJson),
      dataNotes: asStringList(j['data_notes']),
      lastUpdatedAt: asDate(j['last_updated_at']),
      isFollowing: j['is_following'] is bool ? j['is_following'] as bool : null,
      locationNote: asString(j['location_note']),
      reportedAmount: asDouble(j['reported_amount']),
      details: j['details'] is Map
          ? WorkExtraDetails.fromJson(Map<String, dynamic>.from(j['details'] as Map))
          : const WorkExtraDetails(),
    );
  }
}
