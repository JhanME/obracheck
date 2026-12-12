import '../../core/json.dart';

enum ReportStatus { draft, confirmed }

/// Campos del reporte ciudadano (spec §8), en el orden en que se muestran.
class ReportField {
  const ReportField(this.key, this.label, this.hint);
  final String key;
  final String label;
  final String hint;

  static const all = <ReportField>[
    ReportField('identification', 'Identificación',
        'Nombre de obra, CUI/contrato, entidad, ubicación'),
    ReportField('facts', 'Hechos', 'Descripción objetiva, fecha y tipo de incidencia'),
    ReportField('official_information', 'Información oficial',
        'Estado, valores comparados y fuentes con fechas'),
    ReportField('evidence', 'Evidencias', 'Fotos, observaciones y documentos'),
    ReportField('analysis', 'Análisis', 'Posible diferencia, limitaciones y aspectos por verificar'),
    ReportField('request', 'Solicitud', 'Verificar situación o aclarar información'),
    ReportField('destination', 'Destino', 'Entidad responsable o Contraloría'),
  ];
}

class Report {
  const Report({
    required this.id,
    required this.workId,
    required this.status,
    required this.fields,
    this.eventId,
    this.evidenceIds = const [],
    this.officialChannelUrl,
    this.generatedBy,
    this.simulated = false,
  });

  final String id;
  final String workId;
  final String? eventId;
  final ReportStatus status;
  final Map<String, String> fields;
  final List<String> evidenceIds;
  final String? officialChannelUrl;
  final String? generatedBy;
  final bool simulated;

  bool get isConfirmed => status == ReportStatus.confirmed;

  Report copyWith({Map<String, String>? fields, ReportStatus? status}) => Report(
        id: id,
        workId: workId,
        eventId: eventId,
        status: status ?? this.status,
        fields: fields ?? this.fields,
        evidenceIds: evidenceIds,
        officialChannelUrl: officialChannelUrl,
        generatedBy: generatedBy,
        simulated: simulated,
      );

  factory Report.fromJson(Map<String, dynamic> j) {
    final f = j['fields'];
    return Report(
      id: j['id'].toString(),
      workId: j['work_id'].toString(),
      eventId: asString(j['event_id']),
      status: j['status'] == 'confirmed' ? ReportStatus.confirmed : ReportStatus.draft,
      fields: f is Map
          ? f.map((k, v) => MapEntry(k.toString(), v?.toString() ?? ''))
          : {},
      evidenceIds: asStringList(j['evidence_ids']),
      officialChannelUrl: asString(j['official_channel_url']),
      generatedBy: asString(j['generated_by']),
      simulated: j['simulated'] == true,
    );
  }
}
