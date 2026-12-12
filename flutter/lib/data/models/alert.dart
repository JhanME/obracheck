import '../../core/catalogs.dart';
import '../../core/json.dart';
import 'source.dart';
import 'work.dart';

/// Item de bandeja (`GET /notifications`): solo categoría + ícono (T06).
class AlertItem {
  const AlertItem({
    required this.id,
    required this.category,
    this.workId,
    this.createdAt,
    this.readAt,
    this.simulated = false,
  });

  final String id;
  final AlertCategory category;
  final String? workId;
  final DateTime? createdAt;
  final DateTime? readAt;
  final bool simulated;

  bool get isRead => readAt != null;

  AlertItem markedRead(DateTime at) => AlertItem(
        id: id,
        category: category,
        workId: workId,
        createdAt: createdAt,
        readAt: at,
        simulated: simulated,
      );

  factory AlertItem.fromJson(Map<String, dynamic> j) => AlertItem(
        id: j['id'].toString(),
        category: AlertCategory.fromCode(asString(j['category'])) ??
            AlertCategory.a11,
        workId: asString(j['work_id']),
        createdAt: asDate(j['created_at']),
        readAt: asDate(j['read_at']),
        simulated: j['simulated'] == true,
      );
}

class FieldChange {
  const FieldChange(this.label, this.oldValue, this.newValue);
  final String label;
  final dynamic oldValue;
  final dynamic newValue;

  factory FieldChange.fromJson(Map<String, dynamic> j) => FieldChange(
      asString(j['label']) ?? asString(j['field']) ?? '', j['old'], j['new']);
}

/// Acciones que el backend habilita en el detalle.
enum AlertAction { openWork, follow, verify, prepareReport, contactEntity }

AlertAction? _action(String s) => switch (s) {
      'open_work' => AlertAction.openWork,
      'follow' => AlertAction.follow,
      'verify' => AlertAction.verify,
      'prepare_report' => AlertAction.prepareReport,
      'contact_entity' => AlertAction.contactEntity,
      _ => null,
    };

/// `GET /notifications/{id}`
class AlertDetail {
  const AlertDetail({
    required this.item,
    required this.workId,
    required this.workName,
    this.district,
    this.workStatus = WorkStatus.desconocido,
    this.eventId,
    this.eventDate,
    this.whatChanged,
    this.changes = const [],
    this.documentedCauses = const [],
    this.possibleImpacts = const [],
    this.suggestedActions = const [],
    this.orientation = const {},
    this.disclaimer,
    this.analysisId,
    this.sources = const [],
    this.history = const [],
    this.actions = const [],
  });

  final AlertItem item;
  final String workId;
  final String workName;
  final String? district;
  final WorkStatus workStatus;
  final String? eventId;
  final DateTime? eventDate;
  final String? whatChanged;
  final List<FieldChange> changes;
  final List<String> documentedCauses;
  final List<String> possibleImpacts;
  final List<String> suggestedActions;

  /// what_happened, why, how_it_affects_me, what_can_i_do
  final Map<String, String> orientation;
  final String? disclaimer;
  final String? analysisId;
  final List<Source> sources;
  final List<(AlertCategory, DateTime?)> history;
  final List<AlertAction> actions;

  factory AlertDetail.fromJson(Map<String, dynamic> j) {
    final work = Map<String, dynamic>.from(j['work'] as Map? ?? {});
    final ev = Map<String, dynamic>.from(j['event'] as Map? ?? {});
    final ori = ev['orientation'];
    return AlertDetail(
      item: AlertItem.fromJson({...j, 'work_id': work['id']}),
      workId: work['id']?.toString() ?? '',
      workName: asString(work['name']) ?? 'Obra',
      district: asString(work['district']),
      workStatus: WorkStatus.fromCode(asString(work['status'])),
      eventId: asString(ev['id']),
      eventDate: asDate(ev['event_date']) ?? asDate(ev['detected_at']),
      whatChanged: asString(ev['what_changed']),
      changes: asList(ev['changes'], FieldChange.fromJson),
      documentedCauses: asStringList(ev['documented_causes']),
      possibleImpacts: asStringList(ev['possible_impacts']),
      suggestedActions: asStringList(ev['suggested_actions']),
      orientation: ori is Map
          ? ori.map((k, v) => MapEntry(k.toString(), v?.toString() ?? ''))
          : const {},
      disclaimer: asString(ev['disclaimer']),
      analysisId: asString(ev['analysis_id']),
      sources: asList(j['sources'], Source.fromJson),
      history: (j['history'] is List ? j['history'] as List : const [])
          .whereType<Map>()
          .map((h) => (
                AlertCategory.fromCode(asString(h['type'])) ??
                    AlertCategory.a11,
                asDate(h['detected_at'])
              ))
          .toList(),
      actions: asStringList(j['actions'])
          .map(_action)
          .whereType<AlertAction>()
          .toList(),
    );
  }
}
