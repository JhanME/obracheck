import 'dart:math';

import 'package:latlong2/latlong.dart';

import '../../core/catalogs.dart';
import '../../core/formatters.dart';
import '../../core/json.dart';
import '../models/alert.dart';
import '../models/explain.dart';
import '../models/media.dart';
import '../models/report_assistant.dart';
import '../models/report.dart';
import '../models/subscription.dart';
import '../models/verification.dart';
import '../models/work.dart';
import '../models/work_detail.dart';
import '../models/work_results.dart';
import '../services/location_service.dart';
import '../repositories/alert_repository.dart';
import '../repositories/explain_repository.dart';
import '../repositories/media_repository.dart';
import '../repositories/report_assistant_repository.dart';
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

  List<Work> _filter(WorkQuery query) {
    final q = _norm(query.q?.trim() ?? '');
    final near = query.near;
    final list = <Work>[];
    for (final raw in sampleWorks) {
      var w = Work.fromJson(raw);
      if (q.isNotEmpty &&
          !_norm('${w.name} ${w.cui ?? ''} ${w.entity ?? ''} ${w.district ?? ''}').contains(q)) {
        continue;
      }
      if (query.districts.isNotEmpty && !query.districts.contains(w.district)) continue;
      if (query.statuses.isNotEmpty && !query.statuses.contains(w.status)) continue;
      if (near != null) {
        final d = w.point == null ? null : LocationService.distanceKm(near, w.point!);
        if (query.radiusKm != null && (d == null || d > query.radiusKm!)) continue;
        w = Work.fromJson({...raw, 'distance_km': d});
      }
      list.add(w);
    }
    if (near != null && query.sortByDistance) {
      list.sort((a, b) => (a.distanceKm ?? double.infinity).compareTo(b.distanceKm ?? double.infinity));
    }
    return list;
  }

  @override
  Future<MapWorks> getMapWorks({GeoBounds? bbox, WorkQuery query = const WorkQuery()}) async {
    await _latency(250);
    final all = _filter(query);
    final located = all.where((w) => w.hasValidLocation).toList();
    return MapWorks(
      items: bbox == null ? located : located.where((w) => bbox.contains(w.lat!, w.lon!)).toList(),
      excludedUnlocated: all.length - located.length,
    );
  }

  @override
  Future<WorkPage> searchWorks(WorkQuery query, {int limit = 30, String? cursor}) async {
    await _latency();
    final all = _filter(query);
    final start = int.tryParse(cursor ?? '') ?? 0;
    final end = (start + limit).clamp(0, all.length);
    return WorkPage(
      items: all.sublist(start.clamp(0, all.length), end),
      total: all.length,
      nextCursor: end < all.length ? '$end' : null,
    );
  }

  @override
  Future<List<Work>> getFollowedWorks() async {
    final ids = (await _subs.fetch()).workIds;
    return sampleWorks.where((w) => ids.contains(w['id'])).map(Work.fromJson).toList();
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
  Future<List<District>> getDistricts() async {
    await _latency(100);
    final byName = <String, List<Work>>{};
    for (final w in sampleWorks.map(Work.fromJson)) {
      byName.putIfAbsent(w.district ?? '', () => []).add(w);
    }
    return byName.entries.map((e) {
      final pts = e.value.map((w) => w.point).whereType<LatLng>().toList();
      return District(
        name: e.key,
        worksCount: e.value.length,
        center: pts.isEmpty
            ? null
            : LatLng(pts.map((p) => p.latitude).reduce((a, b) => a + b) / pts.length,
                pts.map((p) => p.longitude).reduce((a, b) => a + b) / pts.length),
      );
    }).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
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

// ---------------------------------------------------------------------------

/// Menciones de EJEMPLO (medios ficticios). Imita la búsqueda asíncrona:
/// la primera consulta responde `pending` y luego `done`.
class MockMediaRepository implements MediaRepository {
  final _readyAt = <String, DateTime>{};

  @override
  Future<WorkMedia> getWorkMedia(String workId) async {
    await _latency(250);
    final ready = _readyAt.putIfAbsent(workId, () => DateTime.now().add(const Duration(seconds: 2)));
    if (DateTime.now().isBefore(ready)) {
      return WorkMedia.fromJson({'work_id': workId, 'status': 'running'});
    }
    final w = Work.fromJson(_rawWork(workId));
    final place = w.district ?? 'Lima';
    final extreme = w.status == WorkStatus.paralizada;
    return WorkMedia.fromJson({
      'work_id': workId,
      'status': 'done',
      'searched_at': DateTime.now().toUtc().toIso8601String(),
      'ai_checked': false,
      'news': workId == 'w_006'
          ? <Map<String, dynamic>>[]
          : [
              {
                'id': 'md_${workId}_1',
                'source_type': 'medio',
                'source_name': 'Diario de ejemplo',
                'source_domain': 'example.com',
                'title': '$place: vecinos piden información sobre el avance de la obra (nota de ejemplo)',
                'url': 'https://example.com/nota-1',
                'published_at': '2026-11-28T14:00:00Z',
                'relevance': 'alta',
                'contains_allegations': false,
              },
              {
                'id': 'md_${workId}_2',
                'source_type': 'medio',
                'source_name': 'Canal de TV de ejemplo',
                'source_domain': 'example.org',
                'title': 'Obras en $place: reportaje sobre los trabajos en la zona (nota de ejemplo)',
                'url': 'https://example.org/reportaje',
                'published_at': '2026-10-03T23:00:00Z',
                'relevance': 'media',
                'contains_allegations': false,
              },
              {
                'id': 'md_${workId}_3',
                'source_type': 'oficial',
                'source_name': 'gob.pe',
                'source_domain': 'gob.pe',
                'title': '${w.entity ?? 'La entidad'} informa sobre la ejecución de la obra (nota de ejemplo)',
                'url': 'https://www.gob.pe',
                'published_at': '2026-09-15T15:00:00Z',
                'relevance': 'alta',
                'contains_allegations': false,
              },
            ],
      'news_disclaimer':
          'Notas de medios encontradas automáticamente por coincidencia de nombre y ubicación. '
              'Pueden no referirse exactamente a esta obra.',
      'social': extreme
          ? [
              {
                'id': 'md_${workId}_s1',
                'source_type': 'red_social',
                'source_name': 'Red social de ejemplo',
                'source_domain': 'example.net',
                'title': 'Publicación de un vecino sobre la obra paralizada (ejemplo)',
                'snippet': 'Denuncian que la obra lleva meses sin trabajos y que hubo irregularidades…',
                'url': 'https://example.net/post/123',
                'published_at': null,
                'relevance': 'alta',
                'contains_allegations': true,
                'verified': false,
              },
            ]
          : <Map<String, dynamic>>[],
      'social_checked': extreme,
      'social_reason': extreme ? 'La obra figura como paralizada.' : null,
      'social_disclaimer':
          'Publicaciones en redes sociales NO verificadas. Pueden contener información falsa o '
              'imprecisa; no las tomes como hechos.',
    });
  }
}

// ---------------------------------------------------------------------------

/// Explicación de EJEMPLO: el servidor responde siempre con plantilla.
class MockExplainRepository implements ExplainRepository {
  @override
  Future<HealthInfo> health() async =>
      const HealthInfo(explainEngine: 'template', explainPromptVersion: 'explain-v1');

  @override
  Future<ExplainContext> getContext(String workId) async {
    await _latency(200);
    final w = Work.fromJson(_rawWork(workId));
    final start = asDate(_rawWork(workId)['start_date']);
    final end = w.endDate;
    final template = {
      'summary': 'Obra a cargo de ${w.entity ?? 'la entidad'} en ${w.district ?? 'Lima'}. '
          'Según las fuentes oficiales, figura como ${w.status.label.toLowerCase()}. '
          'Su plazo vigente registrado es el ${Fmt.date(end)}.',
      'key_points': [
        'Estado: ${w.status.label.toLowerCase()}.',
        'Inicio: ${Fmt.date(start)}. Plazo vigente: ${Fmt.date(end)}.',
        'Avance físico: ${Fmt.percent(w.physicalActual)} de ${Fmt.percent(w.physicalPlanned)} programado.',
      ],
      'missing_data': [if (w.physicalActual == null) 'Avance físico real', 'Motivo oficial de los cambios'],
      'what_you_can_do': ['Sigue la obra para recibir alertas.', 'Verifícala con una foto desde un lugar público.'],
    };
    return ExplainContext.fromJson({
      'work_id': workId,
      'prompt_version': 'explain-v1',
      'context_hash': 'mock-$workId',
      'prompt': 'Explica esta obra en JSON (ejemplo).',
      'context': {
        'fuentes': [
          {'id': 'src_mef_12b', 'institucion': 'MEF – Formato 12-B (ejemplo)'},
          {'id': 'src_infobras', 'institucion': 'INFOBRAS (ejemplo)'},
        ],
      },
      'validation': {
        'forbidden_terms': ['corrupcion', 'robo', 'delito', 'coima', 'fraude'],
        'allowed_years': [if (start != null) start.year, if (end != null) end.year, DateTime.now().year],
        'allowed_percentages': [
          0.0,
          100.0,
          if (w.physicalActual != null) w.physicalActual!,
          if (w.physicalPlanned != null) w.physicalPlanned!,
        ],
        'percentage_tolerance': 1.0,
        'max_summary_chars': 600,
        'max_key_points': 5,
        'max_actions': 3,
      },
      'template': template,
    });
  }

  @override
  Future<ServerExplain> explain(String workId, {Duration? timeout}) async {
    final ctx = await getContext(workId);
    return ServerExplain(engine: 'template', explanation: ctx.template, fallbackReason: 'mock');
  }
}

// ---------------------------------------------------------------------------

/// Asistente de denuncias de EJEMPLO (reglas simplificadas del servidor).
class MockReportAssistantRepository implements ReportAssistantRepository {
  int calls = 0;

  /// Lo último que se envió (para comprobar que no viajan datos personales).
  Map<String, dynamic>? lastRequest;

  static const _situations = [
    {'code': 'paralizada', 'label': 'La obra está paralizada o abandonada'},
    {'code': 'retraso', 'label': 'La obra está retrasada'},
    {'code': 'corrupcion', 'label': 'Sospecho de corrupción o inconducta de funcionarios'},
    {'code': 'afecta_servicio', 'label': 'Afecta el acceso a agua, salud o educación'},
    {'code': 'sin_respuesta', 'label': 'Ya reclamé y nadie hace nada'},
  ];

  static List<Map<String, dynamic>> _opts(List<String> labels) => [
        for (final l in labels) {'value': l.toLowerCase().replaceAll(' ', '_'), 'label': l},
      ];

  static final _channels = <String, Map<String, dynamic>>{
    'contraloria': {
      'id': 'contraloria',
      'name': 'Contraloría General de la República (SINAD)',
      'short_name': 'Contraloría',
      'icon': 'shield',
      'purpose': 'Reportar presuntas irregularidades en obras públicas.',
      'url': 'https://denunciaweb2.contraloria.gob.pe/FormularioVirtual/',
      'identity': 'Reserva de identidad.',
      'files': {'types': ['PDF', 'JPG', 'DOCX', 'ZIP'], 'max_total_mb': 20},
    },
    'defensoria': {
      'id': 'defensoria',
      'name': 'Defensoría del Pueblo',
      'short_name': 'Defensoría del Pueblo',
      'icon': 'people',
      'purpose': 'Proteger tus derechos y el acceso a servicios públicos.',
      'url': 'https://apps2.defensoria.gob.pe/sidPublic/',
    },
    'pcm': {
      'id': 'pcm',
      'name': 'Plataforma Digital Única de Denuncias del Ciudadano (PCM)',
      'short_name': 'PCM',
      'icon': 'bank',
      'purpose': 'Denunciar presuntos actos de corrupción o inconducta funcional.',
      'url': 'https://denuncias.servicios.gob.pe/',
      'files': {'types': ['PDF', 'JPG', 'PNG', 'MP4'], 'max_file_mb': 10, 'min_files': 3, 'max_files': 5},
    },
    'libro_reclamaciones': {
      'id': 'libro_reclamaciones',
      'name': 'Libro de Reclamaciones',
      'short_name': 'Libro de Reclamaciones',
      'icon': 'book',
      'purpose': 'Presentar un reclamo directamente ante la entidad.',
      'url': 'https://www.gob.pe/23060-presentar-un-reclamo-ante-una-entidad-publica',
    },
    'medios': {
      'id': 'medios',
      'name': 'Medios de comunicación',
      'short_name': 'Medios de comunicación',
      'icon': 'megaphone',
      'purpose': 'Dar visibilidad pública a un problema de tu comunidad.',
      'url': null,
      'whatsapp': [
        {'name': 'RPP – Rotafono', 'number': '999001800'},
        {'name': 'América Noticias', 'number': '998131696'},
      ],
    },
  };

  @override
  Future<ReportChannelsCatalog> channels() async => ReportChannelsCatalog.fromJson({
        'channels': _channels.values.toList(),
        'situations': _situations,
      });

  @override
  Future<AssistantResult> assist(
    String workId, {
    String? channelId,
    List<String> situations = const [],
    String? description,
    List<String> evidenceIds = const [],
  }) async {
    calls++;
    lastRequest = {
      'channel_id': channelId,
      'situations': situations,
      'description': description,
      'evidence_ids': evidenceIds,
    };
    await _latency(300);
    final w = Work.fromJson(_rawWork(workId));
    final text = (description ?? '').toLowerCase();
    final corruption = situations.contains('corrupcion') || RegExp(r'coima|soborno|corrup').hasMatch(text);
    final scores = <String, double>{
      'contraloria': (w.status == WorkStatus.paralizada ? 3 : 1) + (situations.contains('paralizada') ? 2 : 0),
      'defensoria': situations.contains('afecta_servicio') ? 3 : 0,
      'pcm': corruption ? 5 : 0,
      'libro_reclamaciones': situations.contains('sin_respuesta') ? 2 : 0,
      'medios': situations.contains('sin_respuesta') ? 1 : 0,
    };
    final ids = scores.keys.toList()..sort((a, b) => scores[b]!.compareTo(scores[a]!));
    final cid = channelId ?? ids.first;
    final ch = {..._channels[cid]!};
    final entity = w.entity ?? 'MUNICIPALIDAD (ejemplo)';
    ch['official_url'] = cid == 'libro_reclamaciones' ? 'https://www.gob.pe/municipalidad-ejemplo' : ch['url'];
    final presunto = cid == 'pcm' ? 'presuntos hechos' : 'hechos';
    final fields = <Map<String, dynamic>>[
      if (cid == 'pcm')
        {
          'key': 'tipo_denuncia',
          'label': 'Tipo de denuncia (anónima o con reserva de identidad)',
          'requirement': 'obligatorio',
          'filled_by': 'ciudadano',
          'input_type': 'choice',
          'options': _opts(['Con reserva de identidad', 'Anónima']),
          'value': 'Con reserva de identidad',
          'status': 'propuesta',
        }
      else
        {
          'key': 'tipo_denunciante',
          'label': 'Tipo de denunciante',
          'requirement': 'obligatorio',
          'filled_by': 'ciudadano',
          'input_type': 'choice',
          'options': _opts(['Persona natural', 'Persona jurídica']),
          'value': 'Persona natural',
          'status': 'propuesta',
        },
      {
        'key': 'dni',
        'label': 'DNI',
        'requirement': cid == 'pcm' ? 'condicional' : 'obligatorio',
        'filled_by': 'ciudadano',
        'input_type': 'text',
        'value': null,
        'status': 'pendiente',
      },
      {
        'key': 'correo',
        'label': 'Correo electrónico',
        'requirement': 'obligatorio',
        'filled_by': 'ciudadano',
        'input_type': 'email',
        'value': null,
        'status': 'pendiente',
      },
      {
        'key': 'entidad',
        'label': 'Entidad pública involucrada',
        'requirement': 'obligatorio',
        'filled_by': 'obra',
        'input_type': 'text',
        'value': entity,
        'status': 'propuesta',
      },
      {
        'key': 'fecha_hechos',
        'label': 'Fecha aproximada de los hechos',
        'requirement': 'obligatorio',
        'filled_by': 'obra',
        'input_type': 'date',
        'value': '2026-12-01',
        'status': 'propuesta',
      },
      {
        'key': 'descripcion',
        'label': 'Descripción de los $presunto',
        'requirement': 'obligatorio',
        'filled_by': 'ia',
        'input_type': 'textarea',
        'min_chars': 50,
        'max_chars': 3000,
        'value': 'Me dirijo a ustedes respecto de la obra "${w.name}", a cargo de $entity. '
            'Según las fuentes oficiales figura como ${w.status.label.toLowerCase()}. '
            'Solicito que se verifiquen los $presunto descritos (texto de ejemplo).',
        'status': 'propuesta',
      },
      {
        'key': 'evidencias',
        'label': 'Evidencias fotográficas o documentos',
        'requirement': 'recomendado',
        'filled_by': 'evidencia',
        'input_type': 'file',
        'value': evidenceIds.isEmpty ? null : '${evidenceIds.length} foto(s) de ObraCheck',
        'status': evidenceIds.isEmpty ? 'pendiente' : 'propuesta',
      },
    ];
    return AssistantResult.fromJson({
      'work_id': workId,
      'detected_situations': [...situations, if (corruption && !situations.contains('corrupcion')) 'corrupcion'],
      'recommendations': [
        for (final id in ids)
          {
            'channel_id': id,
            'short_name': _channels[id]!['short_name'],
            'score': scores[id],
            'recommended': id == ids.first,
            'reasons': id == ids.first
                ? [
                    if (id == 'pcm') 'Mencionas posibles actos de corrupción: la PCM recibe esas denuncias.',
                    if (id == 'contraloria') 'La Contraloría supervisa la ejecución de obras públicas.',
                    if (id != 'pcm' && id != 'contraloria') 'Coincide con lo que marcaste.',
                  ]
                : const [],
          },
      ],
      'channel': ch,
      'entity': {
        'name': entity,
        'gob_pe_url': 'https://www.gob.pe/municipalidad-ejemplo',
        'search_url': 'https://www.gob.pe/busquedas?term=ejemplo',
        'complaint_book_search_url': 'https://www.gob.pe/busquedas?term=libro%20de%20reclamaciones',
      },
      'proposal': {
        'title': 'PROPUESTA — verifica cada dato antes de presentarlo',
        'notice': 'Propuesta de EJEMPLO generada con datos ficticios. Corrobora cada campo.',
        'copy_text': null,
      },
      'fields': fields,
      'missing_required': ['dni', 'correo'],
      'draft_engine': 'template',
      'disclaimer': 'ObraCheck no presenta la denuncia por ti. Los datos personales no se envían ni se guardan.',
    });
  }
}
