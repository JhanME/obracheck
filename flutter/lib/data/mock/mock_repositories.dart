import 'dart:math';

import '../../core/catalogs.dart';
import '../../core/formatters.dart';
import '../../core/json.dart';
import '../models/alert.dart';
import '../models/report.dart';
import '../models/subscription.dart';
import '../models/verification.dart';
import '../models/work.dart';
import '../models/work_detail.dart';
import '../repositories/alert_repository.dart';
import '../repositories/report_repository.dart';
import '../repositories/subscription_repository.dart';
import '../repositories/verification_repository.dart';
import '../repositories/work_repository.dart';
import 'sample_data.dart';

/// Implementaciones en memoria para avanzar sin backend.
/// Todo lo que "analiza" aquí está marcado como simulado: NO es Gemma.

Future<void> _latency([int ms = 350]) =>
    Future.delayed(Duration(milliseconds: ms));

String _norm(String s) => s
    .toLowerCase()
    .replaceAll(RegExp('[áà]'), 'a')
    .replaceAll(RegExp('[éè]'), 'e')
    .replaceAll(RegExp('[íì]'), 'i')
    .replaceAll(RegExp('[óò]'), 'o')
    .replaceAll(RegExp('[úùü]'), 'u');

Map<String, dynamic> _rawWork(String id) =>
    sampleWorks.firstWhere((w) => w['id'] == id, orElse: () => throw StateError('Obra $id no existe'));

// ---------------------------------------------------------------------------

class MockWorkRepository implements WorkRepository {
  MockWorkRepository(this._subs);
  final MockSubscriptionRepository _subs;

  @override
  Future<List<Work>> getWorks([WorkQuery query = const WorkQuery()]) async {
    await _latency();
    final q = _norm(query.q?.trim() ?? '');
    return sampleWorks.map(Work.fromJson).where((w) {
      if (q.isNotEmpty &&
          !_norm('${w.name} ${w.cui ?? ''} ${w.entity ?? ''} ${w.district ?? ''}')
              .contains(q)) {
        return false;
      }
      if (query.districts.isNotEmpty && !query.districts.contains(w.district)) {
        return false;
      }
      if (query.statuses.isNotEmpty && !query.statuses.contains(w.status)) {
        return false;
      }
      return true;
    }).toList();
  }

  @override
  Future<WorkDetail> getWorkDetail(String id) async {
    await _latency();
    final w = _rawWork(id);
    final extras = sampleDetailExtras[id] ?? const {};
    final start = asDate(w['start_date']);
    final end = asDate(w['end_date']);
    double? elapsed;
    if (start != null && end != null && end.isAfter(start)) {
      final pct = DateTime.now().difference(start).inHours /
          end.difference(start).inHours *
          100;
      elapsed = pct.clamp(0, 100).toDouble();
    }
    final sub = await _subs.fetch();
    return WorkDetail.fromJson({
      ...w,
      ...extras,
      'current_snapshot': {
        'id': 's_$id',
        'status': w['status'],
        'budget_initial': w['budget_initial'],
        'budget_current': w['budget_current'],
        'start_date': w['start_date'],
        'end_date': w['end_date'],
        'original_end_date': w['original_end_date'],
        'physical_planned': w['physical_planned'],
        'physical_actual': w['physical_actual'],
        'financial_progress': w['financial_progress'],
        'source_id': 'src_mef_12b',
        'observed_at': '2026-12-10T05:00:00Z',
      },
      'time_elapsed_pct': elapsed,
      'sources': sampleSources,
      'is_following': sub.workIds.contains(id),
    });
  }

  @override
  Future<List<String>> getDistricts() async {
    await _latency(100);
    return sampleWorks.map((w) => w['district'] as String).toSet().toList()..sort();
  }
}

// ---------------------------------------------------------------------------

class MockSubscriptionRepository extends SubscriptionRepository {
  Subscription _current = Subscription.defaults.copyWith(
    workIds: {'w_001'},
    categories: AlertCategory.values.toSet(),
  );

  @override
  Future<Subscription> fetch() async => _current;

  @override
  Future<Subscription> save(Subscription s) async {
    await _latency();
    _current = s;
    return emit(s);
  }

  @override
  Future<Subscription> setFollowing(String workId, bool follow) async {
    await _latency(200);
    final ids = {..._current.workIds};
    follow ? ids.add(workId) : ids.remove(workId);
    _current = _current.copyWith(workIds: ids);
    return emit(_current);
  }
}

// ---------------------------------------------------------------------------

class MockVerificationRepository implements VerificationRepository {
  final _evidence = <Evidence>[];
  final _analyses = <String, (DateTime readyAt, Map<String, dynamic> json)>{};
  int _seq = 0;

  @override
  Future<Evidence> submitEvidence(EvidenceDraft d) async {
    await _latency(800);
    final e = Evidence(
      id: 'ev_${++_seq}',
      workId: d.workId,
      capturedAt: d.capturedAt.toUtc(),
      lat: d.lat,
      lon: d.lon,
      observations: d.observations,
      notes: d.notes,
      photoUrl: d.photoPath,
    );
    _evidence.insert(0, e);
    return e;
  }

  @override
  Future<String> requestAnalysis(String evidenceId) async {
    await _latency(300);
    final ev = _evidence.firstWhere((e) => e.id == evidenceId);
    final id = 'an_${++_seq}';
    _analyses[id] = (
      DateTime.now().add(const Duration(seconds: 3)),
      _simulate(id, ev),
    );
    return id;
  }

  @override
  Future<Analysis> getAnalysis(String id) async {
    await _latency(150);
    final entry = _analyses[id];
    if (entry == null) throw StateError('Análisis $id no existe');
    if (DateTime.now().isBefore(entry.$1)) {
      return Analysis(id: id, status: AnalysisStatus.running);
    }
    return Analysis.fromJson(entry.$2);
  }

  @override
  Future<List<Evidence>> myEvidence() async => List.unmodifiable(_evidence);

  /// Reglas simples que imitan el contrato de salida (spec §7 y T07/T09).
  Map<String, dynamic> _simulate(String id, Evidence ev) {
    final w = Work.fromJson(_rawWork(ev.workId));
    final o = ev.observations.toSet();
    const activity = {'OBS01', 'OBS02', 'OBS04'};
    final sawActivity = o.any(activity.contains);
    final onlyBlocked = o.isNotEmpty &&
        o.every((c) => const {'OBS07', 'OBS12', 'OBS03', 'OBS08'}.contains(c)) &&
        (o.contains('OBS07') || o.contains('OBS12'));

    String result;
    String summary;
    final findings = <Map<String, dynamic>>[];
    final limitations = <String>[
      'La fotografía no permite estimar el porcentaje de avance físico.',
      'La fecha y la ubicación del dispositivo son indicios, no garantía de autenticidad.',
    ];
    final actions = <String>[];

    if (o.isEmpty || onlyBlocked) {
      result = 'insufficient';
      summary = 'Con la foto y las observaciones no es posible contrastar el estado de la obra: '
          'el interior no es visible o la obra está cercada.';
      limitations.add('No se observa el interior de la obra.');
      actions.add('Si puedes, aporta una foto del cartel de obra o desde otro ángulo público.');
    } else if (w.status == WorkStatus.paralizada && sawActivity) {
      result = 'possible_inconsistency';
      summary = 'El registro oficial indica que la obra está paralizada, pero reportas actividad '
          'en la obra. Es una diferencia que requiere verificación.';
      findings.add({'claim': 'El estado oficial es "Paralizada".', 'source_ids': ['src_infobras']});
      findings.add({'claim': 'La observación ciudadana reporta actividad.', 'source_ids': [ev.id]});
      actions.add('Solicitar a la entidad que actualice el estado de la obra.');
    } else if (w.status == WorkStatus.culminada &&
        (o.contains('OBS04') || o.contains('OBS09'))) {
      result = 'possible_inconsistency';
      summary = 'La obra figura como culminada, pero reportas trabajos en curso o elementos inconclusos.';
      findings.add({'claim': 'El estado oficial es "Culminada".', 'source_ids': ['src_infobras']});
      findings.add({'claim': 'Se observan elementos inconclusos o trabajos en curso.', 'source_ids': [ev.id]});
      actions.add('Solicitar aclaración a la entidad sobre la recepción de la obra.');
    } else if (w.status == WorkStatus.enEjecucion && o.contains('OBS05') && !sawActivity) {
      result = 'insufficient';
      summary = 'No observar actividad en una visita no permite concluir que la obra esté paralizada.';
      limitations.add('Una sola visita sin actividad no permite inferir paralización.');
      actions.add('Puedes volver en otro horario y aportar más evidencia.');
    } else if (w.status == WorkStatus.enEjecucion && sawActivity) {
      result = 'compatible';
      summary = 'Lo observado es compatible con una obra en ejecución, dentro del alcance de esta evidencia.';
      findings.add({'claim': 'El estado oficial es "En ejecución".', 'source_ids': ['src_mef_12b']});
      findings.add({'claim': 'Se observa actividad en la obra.', 'source_ids': [ev.id]});
    } else {
      result = 'insufficient';
      summary = 'La evidencia no permite contrastar con los datos oficiales disponibles.';
    }

    if ((ev.notes ?? '').trim().isNotEmpty) {
      limitations.add('Tu relato se considera como contexto; si conoces fechas, ayúdanos indicándolas.');
    }

    return {
      'id': id,
      'evidence_id': ev.id,
      'work_id': ev.workId,
      'status': 'done',
      'result': result,
      'summary': summary,
      'findings': findings,
      'limitations': limitations,
      'documented_causes': const [],
      'possible_impacts': const [],
      'suggested_actions': actions,
      'observations_used': ev.observations,
      'notes_used': (ev.notes ?? '').isNotEmpty,
      'model_version': 'mock',
      'simulated': true,
    };
  }
}

// ---------------------------------------------------------------------------

class MockAlertRepository implements AlertRepository {
  final _raw = sampleNotifications.map((n) => Map<String, dynamic>.from(n)).toList();
  int _sim = 0;

  @override
  Future<List<AlertItem>> getInbox() async {
    await _latency();
    final items = _raw.map(AlertItem.fromJson).toList()
      ..sort((a, b) => (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
    return items;
  }

  @override
  Future<AlertDetail> getDetail(String id) async {
    await _latency();
    final n = _raw.firstWhere((e) => e['id'] == id);
    final w = _rawWork(n['work_id'] as String);
    final srcIds = asStringList(n['sources']);
    return AlertDetail.fromJson({
      ...n,
      'work': {'id': w['id'], 'name': w['name'], 'district': w['district'], 'status': w['status']},
      'sources': sampleSources.where((s) => srcIds.contains(s['id'])).toList(),
      'history': [
        {'type': 'A01', 'detected_at': '2026-03-02T05:00:00Z'},
      ],
    });
  }

  @override
  Future<DateTime> markRead(String id) async {
    final now = DateTime.now().toUtc();
    _raw.firstWhere((e) => e['id'] == id)['read_at'] = now.toIso8601String();
    return now;
  }

  @override
  Future<void> simulateEvent() async {
    await _latency();
    _sim++;
    final paralizar = _sim.isOdd;
    _raw.add({
      'id': 'n_sim_$_sim',
      'category': paralizar ? 'A03' : 'A08',
      'work_id': 'w_007',
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'read_at': null,
      'simulated': true,
      'event': {
        'id': 'evt_sim_$_sim',
        'type': paralizar ? 'A03' : 'A08',
        'event_date': dateOnly(DateTime.now()),
        'what_changed': paralizar
            ? 'El estado de la obra cambió de "En ejecución" a "Paralizada" (cambio simulado para la demo).'
            : 'El estado de la obra cambió de "Paralizada" a "En ejecución" (cambio simulado para la demo).',
        'changes': [
          {
            'field': 'status',
            'label': 'Estado',
            'old': paralizar ? 'En ejecución' : 'Paralizada',
            'new': paralizar ? 'Paralizada' : 'En ejecución',
          }
        ],
        'documented_causes': const [],
        'possible_impacts': paralizar
            ? ['La atención en el centro de salud podría seguir limitada.']
            : const [],
        'suggested_actions': ['Seguir la obra para recibir novedades.'],
        'orientation': {
          'what_happened': paralizar ? 'La obra figura como paralizada.' : 'La obra se reactivó.',
          'why': 'No hay causa documentada (evento simulado).',
          'how_it_affects_me': 'Podría afectar los servicios de salud de la zona.',
          'what_can_i_do': 'Puedes verificar la obra o pedir información a la entidad.',
        },
      },
      'sources': ['src_infobras'],
      'actions': ['open_work', 'verify', if (paralizar) 'prepare_report'],
    });
  }
}

// ---------------------------------------------------------------------------

class MockReportRepository implements ReportRepository {
  final _reports = <String, Report>{};
  final _rnd = Random();

  @override
  Future<Report> createDraft({
    required String workId,
    String? eventId,
    String? analysisId,
    List<String> evidenceIds = const [],
  }) async {
    await _latency(900);
    final w = _rawWork(workId);
    final ev = sampleNotifications
        .map((n) => n['event'] as Map<String, dynamic>)
        .where((e) => e['id'] == eventId)
        .firstOrNull;
    final today = Fmt.date(DateTime.now());
    final r = Report(
      id: 'rep_${_rnd.nextInt(99999)}',
      workId: workId,
      eventId: eventId,
      status: ReportStatus.draft,
      evidenceIds: evidenceIds,
      officialChannelUrl: null,
      generatedBy: 'template',
      simulated: true,
      fields: {
        'identification':
            'Obra: ${w['name']}. CUI: ${w['cui'] ?? Fmt.noData}. Entidad: ${w['entity']}. Distrito: ${w['district']}.',
        'facts': ev?['what_changed']?.toString() ??
            'El $today, como ciudadano, revisé la información de esta obra y observé lo siguiente: …',
        'official_information':
            'Estado: ${WorkStatus.fromCode(w['status'] as String?).label}. '
            'Presupuesto vigente: ${Fmt.money(asDouble(w['budget_current']))}. '
            'Plazo vigente: ${Fmt.date(asDate(w['end_date']))}. '
            'Avance físico: ${Fmt.percent(asDouble(w['physical_actual']))} de ${Fmt.percent(asDouble(w['physical_planned']))} programado '
            '(MEF – Formato 12-B, 09/12/2026).',
        'evidence': evidenceIds.isEmpty
            ? 'Sin evidencias adjuntas.'
            : '${evidenceIds.length} fotografía(s) con observaciones, tomadas desde un lugar público.',
        'analysis':
            'Posible diferencia que requiere verificación. Limitaciones: la información proviene de fuentes públicas '
            'con fechas de corte distintas y de observación ciudadana.',
        'request': 'Solicito verificar la situación de la obra y aclarar la información publicada.',
        'destination': '${w['entity']}',
      },
    );
    _reports[r.id] = r;
    return r;
  }

  @override
  Future<Report> update(Report r) async {
    await _latency(200);
    return _reports[r.id] = r;
  }

  @override
  Future<Report> confirm(String id) async {
    await _latency(300);
    return _reports[id] = _reports[id]!.copyWith(status: ReportStatus.confirmed);
  }

  @override
  Uri? pdfUri(String id) => null;
}
