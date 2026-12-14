
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obracheck/core/explain_validator.dart';
import 'package:obracheck/data/mock/mock_repositories.dart';
import 'package:obracheck/data/models/explain.dart';
import 'package:obracheck/data/models/verification.dart';
import 'package:obracheck/data/models/work.dart';
import 'package:obracheck/ui/verify/analysis_result_panel.dart';
import 'package:obracheck/data/repositories/explain_repository.dart';
import 'package:obracheck/data/services/api_client.dart';
import 'package:obracheck/data/services/connectivity_service.dart';
import 'package:obracheck/data/services/evidence_queue.dart';
import 'package:obracheck/data/services/explain_cache.dart';
import 'package:obracheck/data/services/explain_service.dart';
import 'package:obracheck/data/services/local_llm_service.dart';
import 'package:obracheck/ui/work_detail/explain_section.dart';
import 'package:obracheck/ui/work_detail/explain_viewmodel.dart';
import 'package:provider/provider.dart';

/// Reglas tal como las devuelve hoy el servidor real (obra de Los Olivos).
const _rules = {
  'forbidden_terms': [
    'corrupcion', 'corrupto', 'robo', 'roba', 'delito', 'coima', 'fraude', 'estafa',
    'malversacion', 'colusion', 'soborno', 'ilegal', 'culpable', 'responsable de', 'negligencia',
  ],
  'allowed_years': [2021, 2026],
  'allowed_percentages': [0.0, 100.0, 11368059.4],
  'percentage_tolerance': 1.0,
  'max_summary_chars': 600,
  'max_key_points': 5,
  'max_actions': 3,
};

Map<String, dynamic> _ctxJson({String hash = 'h1', String pv = 'explain-v1'}) => {
      'work_id': 'w_1',
      'prompt_version': pv,
      'context_hash': hash,
      'prompt': 'PROMPT-DEL-SERVIDOR',
      'context': {
        'fuentes': [
          {'id': 'infobras', 'institucion': 'Contraloría – INFOBRAS'},
        ],
      },
      'validation': _rules,
      'template': {
        'summary': 'Resumen de plantilla.',
        'key_points': ['Estado: paralizada.'],
        'missing_data': ['Avance físico'],
        'what_you_can_do': ['Sigue la obra.'],
      },
    };

String _out({String summary = 'La obra figura como paralizada desde 2026.', List<String>? keyPoints}) =>
    jsonEncode({
      'summary': summary,
      'key_points': keyPoints ?? ['Inició en 2021.', 'Avance reportado: 100%.'],
      'missing_data': ['Avance físico real'],
      'what_you_can_do': ['Sigue la obra.'],
    });

class _FakeExplainRepo implements ExplainRepository {
  String engine = 'server';
  String serverEngine = 'server';
  bool explainFails = false;
  bool contextFails = false;
  Duration explainDelay = Duration.zero;
  String promptVersion = 'explain-v1';
  int explainCalls = 0;

  @override
  Future<HealthInfo> health() async =>
      HealthInfo(explainEngine: engine, explainPromptVersion: promptVersion);

  @override
  Future<ExplainContext> getContext(String workId) async {
    if (contextFails) throw ApiException(0, 'network_error', 'sin red');
    return ExplainContext.fromJson(_ctxJson());
  }

  @override
  Future<ServerExplain> explain(String workId, {Duration? timeout}) async {
    explainCalls++;
    if (explainFails) throw ApiException(500, 'error', 'falló');
    final f = Future.delayed(
        explainDelay,
        () => ServerExplain(
            engine: serverEngine,
            explanation: Explanation(summary: serverEngine == 'server' ? 'Del servidor.' : 'Plantilla servidor.')));
    return timeout == null ? f : f.timeout(timeout);
  }
}

void main() {
  const v = ExplainValidator();
  final rules = ExplainValidation.fromJson(_rules);

  group('Validación de la salida local', () {
    test('salida correcta se acepta y se recorta', () {
      final long = 'a' * 700;
      final r = v.validate('```json\n${_out(summary: long, keyPoints: List.filled(8, 'x'))}\n```', rules);
      expect(r.isValid, isTrue);
      expect(r.explanation!.summary.length, 600);
      expect(r.explanation!.keyPoints.length, 5);
    });

    test('"corrupción" (con tilde y mayúscula) se rechaza', () {
      final r = v.validate(_out(summary: 'Hay indicios de Corrupción en la obra.'), rules);
      expect(r.isValid, isFalse);
      expect(r.reason, contains('corrupcion'));
    });

    test('término prohibido solo al inicio de palabra', () {
      // "anticorrupción" no empieza con el término; "robot"/"robusto" sí empiezan con "robo".
      expect(v.validate(_out(summary: 'Oficina anticorrupción.'), rules).isValid, isTrue);
      expect(v.validate(_out(summary: 'Un robo en la obra.'), rules).isValid, isFalse);
    });

    test('año inventado se rechaza; años permitidos pasan', () {
      expect(v.validate(_out(summary: 'Inició en 2019.'), rules).isValid, isFalse);
      expect(v.validate(_out(summary: 'Inició en 2021 y vence en 2026.'), rules).isValid, isTrue);
    });

    test('porcentaje fuera de tolerancia se rechaza', () {
      expect(v.validate(_out(summary: 'Lleva 45% de avance.'), rules).isValid, isFalse);
      expect(v.validate(_out(summary: 'Lleva 99,5 % de avance.'), rules).isValid, isTrue);
    });

    test('JSON inválido o sin summary se rechaza', () {
      expect(v.validate('no es json', rules).isValid, isFalse);
      expect(v.validate(_out(summary: '  '), rules).isValid, isFalse);
    });
  });

  group('Cadena Explícame', () {
    late _FakeExplainRepo repo;
    late MemoryExplainCache cache;
    late FakeConnectivityService net;

    setUp(() {
      repo = _FakeExplainRepo();
      cache = MemoryExplainCache();
      net = FakeConnectivityService();
    });

    ExplainService svc(LocalLlmService llm, {Duration timeout = const Duration(seconds: 1)}) =>
        ExplainService(repo, cache, llm, net, serverTimeout: timeout);

    test('online con explain_engine=server usa el servidor', () async {
      final r = await svc(FakeLocalLlm()).explain('w_1');
      expect(r.origin, ExplainOrigin.server);
      expect(r.origin.label, 'Generado por IA en el servidor');
      expect(r.sources.single.institution, 'Contraloría – INFOBRAS');
      expect(await cache.get('w_1'), isNotNull, reason: 'el contexto queda guardado');
    });

    test('health=template no llama a POST /explain; usa IA local', () async {
      repo.engine = 'template';
      final llm = FakeLocalLlm(phase: LocalLlmPhase.ready, outputs: [_out()]);
      final r = await svc(llm).explain('w_1');
      expect(repo.explainCalls, 0);
      expect(r.origin, ExplainOrigin.device);
      expect(r.origin.label, 'Generado por IA en tu teléfono (sin conexión)');
    });

    test('servidor responde engine=template → IA local', () async {
      repo.serverEngine = 'template';
      final r = await svc(FakeLocalLlm(phase: LocalLlmPhase.ready, outputs: [_out()])).explain('w_1');
      expect(r.origin, ExplainOrigin.device);
    });

    test('timeout del servidor → plantilla si no hay IA local', () async {
      repo.explainDelay = const Duration(milliseconds: 300);
      final r = await svc(FakeLocalLlm(), timeout: const Duration(milliseconds: 50)).explain('w_1');
      expect(r.origin, ExplainOrigin.template);
      expect(r.origin.label, 'Resumen automático de datos oficiales');
      expect(r.explanation.summary, 'Resumen de plantilla.');
    });

    test('salida local con "corrupción" se rechaza (2 intentos) → plantilla', () async {
      repo.explainFails = true;
      final llm = FakeLocalLlm(
          phase: LocalLlmPhase.ready, outputs: [_out(summary: 'Hubo corrupción.'), _out(summary: 'Inició en 2015.')]);
      final r = await svc(llm).explain('w_1');
      expect(llm.calls, 2, reason: 'máximo 1 reintento');
      expect(r.origin, ExplainOrigin.template);
    });

    test('reintento local válido se acepta', () async {
      repo.explainFails = true;
      final llm = FakeLocalLlm(phase: LocalLlmPhase.ready, outputs: [_out(summary: 'Hubo corrupción.'), _out()]);
      expect((await svc(llm).explain('w_1')).origin, ExplainOrigin.device);
    });

    test('modo avión con obra abierta antes → plantilla de la caché', () async {
      await cache.put(ExplainContext.fromJson(_ctxJson()));
      net.online = false;
      final r = await svc(FakeLocalLlm()).explain('w_1');
      expect(r.origin, ExplainOrigin.template);
      expect(repo.explainCalls, 0);
    });

    test('modo avión con IA local lista → IA en el teléfono', () async {
      await cache.put(ExplainContext.fromJson(_ctxJson()));
      net.online = false;
      final r = await svc(FakeLocalLlm(phase: LocalLlmPhase.ready, outputs: [_out()])).explain('w_1');
      expect(r.origin, ExplainOrigin.device);
    });

    test('obra nunca abierta y sin conexión → mensaje del paso 3', () async {
      net.online = false;
      expect(() => svc(FakeLocalLlm()).explain('w_1'), throwsA(isA<ExplainUnavailable>()));
      expect(ExplainUnavailable.message,
          'Abre esta obra una vez con internet para poder explicarla sin conexión.');
    });

    test('caché se invalida si cambia prompt_version en /health', () async {
      await cache.put(ExplainContext.fromJson(_ctxJson(pv: 'explain-v0')));
      repo
        ..contextFails = true
        ..explainFails = true
        ..promptVersion = 'explain-v1';
      expect(() => svc(FakeLocalLlm()).explain('w_1'), throwsA(isA<ExplainUnavailable>()));
    });

    test('prefetch reemplaza la caché cuando cambia context_hash', () async {
      await cache.put(ExplainContext.fromJson(_ctxJson(hash: 'viejo')));
      await svc(FakeLocalLlm()).prefetch(['w_1']);
      expect((await cache.get('w_1'))!.contextHash, 'h1');
    });

    test('prefetch de cercanas solo con wifi', () async {
      net.wifi = false;
      await svc(FakeLocalLlm()).prefetch(['w_1'], wifiOnly: true);
      expect(await cache.get('w_1'), isNull);
    });

    testWidgets('UI: etiqueta de origen y fuentes', (tester) async {
      final service = svc(FakeLocalLlm());
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ChangeNotifierProvider(
              create: (_) => ExplainViewModel(service, net, 'w_1'),
              child: const ExplainSection(),
            ),
          ),
        ),
      ));
      expect(find.text('Explícame esta obra'), findsOneWidget);
      await tester.tap(find.byKey(const Key('explain_button')));
      await tester.pumpAndSettle();
      expect(find.text('Generado por IA en el servidor'), findsOneWidget);
      expect(find.text('Del servidor.'), findsOneWidget);
      expect(find.text('Contraloría – INFOBRAS'), findsOneWidget);
    });

    testWidgets('UI: sin conexión y sin caché muestra el mensaje', (tester) async {
      net.online = false;
      final service = svc(FakeLocalLlm());
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ChangeNotifierProvider(
            create: (_) => ExplainViewModel(service, net, 'w_1'),
            child: const ExplainSection(),
          ),
        ),
      ));
      await tester.tap(find.byKey(const Key('explain_button')));
      await tester.pumpAndSettle();
      expect(find.text(ExplainUnavailable.message), findsOneWidget);
    });
  });

  group('Análisis con Gemma real', () {
    Future<void> pump(WidgetTester t, Map<String, dynamic> j) => t.pumpWidget(MaterialApp(
          home: Scaffold(
            body: AnalysisResultPanel(
              analysis: Analysis.fromJson(j),
              work: Work.fromJson({'id': 'w_1', 'name': 'Obra', 'status': 'en_ejecucion'}),
              onMoreEvidence: () {},
              onNewVerification: () {},
            ),
          ),
        ));

    final base = {
      'id': 'an_1',
      'status': 'done',
      'result': 'compatible',
      'summary': 'La foto es compatible con los datos oficiales.',
      'model_version': 'gemma-4',
    };

    testWidgets('simulated:false → sin etiqueta SIMULADO', (t) async {
      await pump(t, {...base, 'simulated': false});
      expect(find.textContaining('SIMULADO'), findsNothing);
    });

    testWidgets('simulated:true → muestra SIMULADO', (t) async {
      await pump(t, {...base, 'simulated': true});
      expect(find.textContaining('SIMULADO'), findsOneWidget);
    });

    test('failed: se usa error.message, nunca error.detail', () {
      final a = Analysis.fromJson({
        'id': 'an_2',
        'status': 'failed',
        'error': {'message': 'No pudimos analizar la foto.', 'detail': 'TimeoutError'},
      });
      expect(a.errorMessage, 'No pudimos analizar la foto.');
    });
  });

  group('Verificación sin conexión', () {
    EvidenceDraft draft() => EvidenceDraft(
          workId: 'w_001',
          photoPath: '/tmp/foto.jpg',
          capturedAt: DateTime.utc(2026, 12, 12, 15),
          observations: const ['OBS01'],
          lat: -12.05,
          lon: -77.04,
          notes: 'nota',
        );

    test('sin red se encola y se envía sola al reconectar', () async {
      final net = FakeConnectivityService(online: false);
      final repo = _CountingVerification();
      final store = MemoryEvidenceQueueStore();
      final q = EvidenceQueue(repo, store, net);

      final item = await q.enqueue(draft(), workName: 'Obra');
      expect(q.pending, hasLength(1));
      expect(store.items.single.draft.notes, 'nota', reason: 'se guarda en disco con todo');
      expect(item.draft.capturedAt, DateTime.utc(2026, 12, 12, 15));
      await q.flush();
      expect(repo.submitted, 0, reason: 'sin red no se intenta');

      net.set(true); // vuelve la conexión
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(repo.submitted, 1);
      expect(repo.analyzed, 1, reason: 'POST /evidence/{id}/analyze');
      expect(q.pending, isEmpty);
      expect(store.items, isEmpty);
      q.dispose();
    });

    test('la cola se conserva si el envío falla', () async {
      final net = FakeConnectivityService();
      final repo = _CountingVerification()..fail = true;
      final q = EvidenceQueue(repo, MemoryEvidenceQueueStore(), net);
      await q.enqueue(draft());
      await q.flush();
      expect(q.pending, hasLength(1));
      expect(q.pending.single.lastError, isNotNull);
      q.dispose();
    });
  });
}

class _CountingVerification extends MockVerificationRepository {
  int submitted = 0;
  int analyzed = 0;
  bool fail = false;

  @override
  Future<Evidence> submitEvidence(EvidenceDraft d) async {
    if (fail) throw ApiException(0, 'network_error', 'sin red');
    submitted++;
    return Evidence(id: 'ev_$submitted', workId: d.workId);
  }

  @override
  Future<String> requestAnalysis(String evidenceId) async {
    analyzed++;
    return 'an_$analyzed';
  }
}

