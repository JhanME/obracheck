import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obracheck/core/formatters.dart';
import 'package:obracheck/data/mock/mock_repositories.dart';
import 'package:obracheck/data/models/media.dart';
import 'package:obracheck/data/models/report_assistant.dart';
import 'package:obracheck/data/repositories/media_repository.dart';
import 'package:obracheck/data/repositories/report_assistant_repository.dart';
import 'package:obracheck/data/repositories/verification_repository.dart';
import 'package:obracheck/ui/report_assistant/report_assistant_view.dart';
import 'package:obracheck/ui/report_assistant/report_assistant_viewmodel.dart';
import 'package:obracheck/ui/work_detail/work_media_section.dart';
import 'package:obracheck/ui/work_detail/work_media_viewmodel.dart';
import 'package:provider/provider.dart';

Map<String, dynamic> _news(int i, {String? image, String relevance = 'alta'}) => {
      'id': 'md_$i',
      'source_type': 'medio',
      'source_name': 'Medio $i',
      'title': 'Titular número $i sobre la obra',
      'url': 'https://diario$i.pe/nota',
      'image_url': image,
      'published_at': '2025-09-0${i % 9 + 1}T07:00:00Z',
      'relevance': relevance,
    };

class _FixedMedia implements MediaRepository {
  _FixedMedia(this.news);
  final List<Map<String, dynamic>> news;

  @override
  Future<WorkMedia> getWorkMedia(String workId) async => WorkMedia.fromJson({
        'work_id': workId,
        'status': 'done',
        'news': news,
        'news_disclaimer': 'Notas encontradas automáticamente.',
        'social': [],
        'social_checked': false,
      });
}

void main() {
  group('Noticias con portada', () {
    test('image_url se lee y el orden del servidor se respeta', () {
      final m = WorkMedia.fromJson({
        'status': 'done',
        'news': [_news(1, image: 'https://img/1.jpg'), _news(2), _news(3, image: 'https://img/3.jpg')],
        'social': [],
      });
      expect(m.news.map((n) => n.id), ['md_1', 'md_2', 'md_3']);
      expect(m.news.first.imageUrl, 'https://img/1.jpg');
      expect(m.news[1].imageUrl, isNull);
    });

    test('portadas http no se cargan en iOS; https sí', () {
      expect(NewsCover.canLoad('https://a.pe/x.jpg', platform: TargetPlatform.iOS), isTrue);
      expect(NewsCover.canLoad('http://a.pe/x.jpg', platform: TargetPlatform.iOS), isFalse);
      expect(NewsCover.canLoad('http://a.pe/x.jpg', platform: TargetPlatform.android), isTrue);
      expect(NewsCover.canLoad(null), isFalse);
      expect(NewsCover.canLoad('ftp://x'), isFalse);
    });

    test('fecha relativa', () {
      final now = DateTime.utc(2026, 12, 12);
      expect(Fmt.relative(DateTime.utc(2026, 9, 10), now: now), 'hace 3 meses');
      expect(Fmt.relative(DateTime.utc(2026, 12, 10), now: now), 'hace 2 días');
      expect(Fmt.relative(DateTime.utc(2024, 12, 1), now: now), 'hace 2 años');
      expect(Fmt.relative(null), 'Sin fecha');
    });

    testWidgets('2 destacadas, "Ver más (N)" ↔ "Ver menos", placeholder con el nombre del medio', (t) async {
      final news = [
        _news(1, relevance: 'media'),
        _news(2),
        for (var i = 3; i <= 10; i++) _news(i),
      ];
      final vm = WorkMediaViewModel(_FixedMedia(news), 'w_1');
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ChangeNotifierProvider.value(value: vm, child: const WorkMediaSection()),
          ),
        ),
      ));
      await vm.load();
      await t.pumpAndSettle();
      // Bloque de color con el nombre del medio (sin imagen).
      expect(find.text('Medio 1'), findsOneWidget);
      expect(find.textContaining('Medio 1 · '), findsOneWidget);
      expect(find.text('Posible relación'), findsOneWidget);
      expect(find.text('Ver más (8)'), findsOneWidget);
      expect(find.text('Titular número 5 sobre la obra'), findsNothing);
      expect(find.text('Notas encontradas automáticamente.'), findsOneWidget);

      await t.ensureVisible(find.byKey(const Key('news_more')));
      await t.tap(find.byKey(const Key('news_more')));
      await t.pumpAndSettle();
      expect(find.text('Titular número 5 sobre la obra'), findsOneWidget);
      expect(find.text('Ver menos'), findsOneWidget);
    });
  });

  group('Asistente de denuncias', () {
    late MockReportAssistantRepository repo;
    late ReportAssistantViewModel vm;

    setUp(() async {
      repo = MockReportAssistantRepository();
      vm = ReportAssistantViewModel(repo, MockVerificationRepository(), workId: 'w_004');
      await vm.init();
    });

    test('catálogo: 5 canales y situaciones', () {
      expect(vm.catalog!.channels.map((c) => c.icon), ['shield', 'people', 'bank', 'book', 'megaphone']);
      expect(vm.catalog!.situations, isNotEmpty);
    });

    test('sin relato: recomendado arriba; elegir el mismo canal no vuelve a consultar', () async {
      await vm.analyze();
      expect(vm.step, AssistantStep.channels);
      expect(repo.lastRequest!['channel_id'], isNull);
      final first = vm.orderedChannels.first;
      expect(vm.recommendationFor(first.id)!.recommended, isTrue);
      await vm.chooseChannel(vm.result!.channel.id);
      expect(repo.calls, 1);
      expect(vm.step, AssistantStep.proposal);
    });

    test('"creo que hubo coimas" → PCM con reserva de identidad sugerida', () async {
      vm.setDescription('creo que hubo coimas');
      await vm.analyze();
      expect(vm.orderedChannels.first.id, 'pcm');
      final tipo = vm.fields.firstWhere((f) => f.key == 'tipo_denuncia');
      // El servidor manda el label; se resuelve a la opción.
      expect(tipo.suggestedOption!.label, 'Con reserva de identidad');
      expect(vm.displayValue(tipo), 'Con reserva de identidad');
      expect(vm.fields.firstWhere((f) => f.key == 'descripcion').value, contains('presuntos'));
    });

    test('otro canal → nueva consulta con channel_id', () async {
      await vm.analyze();
      await vm.chooseChannel('libro_reclamaciones');
      expect(repo.calls, 2);
      expect(repo.lastRequest!['channel_id'], 'libro_reclamaciones');
      expect(vm.result!.channel.finalUrl, 'https://www.gob.pe/municipalidad-ejemplo');
    });

    test('PRIVACIDAD: DNI y correo nunca se envían; se conservan al cambiar de canal', () async {
      await vm.analyze();
      await vm.chooseChannel('contraloria');
      vm.setValue('dni', '45678912');
      vm.setValue('correo', 'vecina@correo.pe');
      await vm.chooseChannel('pcm');
      final sent = jsonEncode(repo.lastRequest);
      expect(sent, isNot(contains('45678912')));
      expect(sent, isNot(contains('vecina@correo.pe')));
      expect(repo.lastRequest!.keys, unorderedEquals(['channel_id', 'situations', 'description', 'evidence_ids']));
      expect(vm.values['dni'], '45678912', reason: 'se conserva solo en el teléfono');
    });

    test('copiar propuesta usa los valores ACTUALES con el formato de copy_text', () async {
      await vm.analyze();
      await vm.chooseChannel('pcm');
      vm.setValue('dni', '45678912');
      final tipo = vm.fields.firstWhere((f) => f.key == 'tipo_denuncia');
      vm.setValue('tipo_denuncia', tipo.options.firstWhere((o) => o.label == 'Anónima').value);
      final text = vm.fullCopyText();
      expect(text, startsWith('PROPUESTA (verificar antes de presentar)\nCanal: '));
      expect(text, contains('Formulario oficial: https://denuncias.servicios.gob.pe/'));
      expect(text, contains('(obligatorio): Anónima   [opciones: Con reserva de identidad / Anónima]'));
      expect(text, contains('2. DNI (condicional): 45678912'));
      expect(text, contains('Correo electrónico (obligatorio): [completar]'));
      expect(text, contains('(recomendado): [adjuntar]'));
    });

    test('sin ediciones se usa proposal.copy_text tal cual', () {
      final r = AssistantResult.fromJson({
        'work_id': 'w',
        'channel': {'id': 'x', 'name': 'X', 'short_name': 'X', 'icon': 'shield'},
        'fields': [],
        'proposal': {'title': 'P', 'copy_text': 'TEXTO DEL SERVIDOR'},
      });
      final v = ReportAssistantViewModel(_OneShot(r), MockVerificationRepository(), workId: 'w');
      return v.analyze().then((_) => expect(v.fullCopyText(), 'TEXTO DEL SERVIDOR'));
    });

    test('validación: obligatorios, mínimo de caracteres y correo', () async {
      await vm.analyze();
      await vm.chooseChannel('pcm');
      final correo = vm.fields.firstWhere((f) => f.key == 'correo');
      expect(vm.errorFor(correo), 'Obligatorio', reason: 'missing_required se resalta');
      vm.setValue('correo', 'no-es-correo');
      expect(vm.errorFor(correo), 'Correo no válido');
      vm.setValue('descripcion', 'muy corto');
      final desc = vm.fields.firstWhere((f) => f.key == 'descripcion');
      expect(vm.errorFor(desc), startsWith('Mínimo 50 caracteres'));
      expect(vm.validate().map((f) => f.key), containsAll(['correo', 'descripcion']));
    });

    test('editar marca el campo como verificado', () async {
      await vm.analyze();
      final entidad = vm.fields.firstWhere((f) => f.key == 'entidad');
      expect(vm.needsCheck(entidad), isTrue);
      vm.confirmField('entidad');
      expect(vm.needsCheck(entidad), isFalse);
    });

    test('WhatsApp: wa.me/51 + texto codificado y recortado a 1500', () {
      const w = WhatsappContact('RPP', '999 001 800');
      final uri = w.link('a' * 2000 + ' & ñ');
      expect(uri.toString(), startsWith('https://wa.me/51999001800?text='));
      expect(Uri.decodeComponent(uri.query.substring(5)).length, 1500);
      expect(w.link('hola & chau').toString(), endsWith('text=hola%20%26%20chau'));
    });

    testWidgets('flujo completo en pantalla hasta la PROPUESTA', (t) async {
      await t.pumpWidget(MultiProvider(
        providers: [
          Provider<ReportAssistantRepository>.value(value: repo),
          Provider<VerificationRepository>.value(value: MockVerificationRepository()),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (c) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push(c, ReportAssistantView.route(workId: 'w_004', workName: 'Obra')),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      ));
      await t.tap(find.text('abrir'));
      await t.pumpAndSettle();
      expect(find.text('No escribas tu DNI ni datos personales aquí.'), findsOneWidget);

      await t.enterText(find.byKey(const Key('assistant_description')), 'creo que hubo coimas');
      await t.scrollUntilVisible(find.byKey(const Key('assistant_analyze')), 200,
          scrollable: find.byType(Scrollable).first);
      await t.tap(find.byKey(const Key('assistant_analyze')));
      await t.pump();
      expect(find.textContaining('Analizando tu caso…'), findsOneWidget);
      await t.pumpAndSettle();

      expect(find.text('Canales de atención ciudadana'), findsOneWidget);
      expect(find.text('Recomendado para tu caso'), findsOneWidget);
      await t.tap(find.text('¿Por qué?'));
      await t.pumpAndSettle();
      expect(find.textContaining('corrupción'), findsWidgets);
      await t.tap(find.text('Entendido'));
      await t.pumpAndSettle();

      await t.tap(find.byKey(const Key('channel_pcm')));
      await t.pumpAndSettle();
      expect(find.text('PROPUESTA — verifica cada dato antes de presentarlo'), findsOneWidget);
      expect(find.text('Texto automático: complétalo con tus palabras.'), findsOneWidget);
      expect(find.text('Con reserva de identidad · Sugerido'), findsOneWidget);
      expect(find.text('Obligatorio'), findsWidgets);
      await t.scrollUntilVisible(find.text('Redactado por IA: revísalo'), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('Redactado por IA: revísalo'), findsOneWidget);
      expect(find.text('Complétalo tú'), findsWidgets);
      await t.scrollUntilVisible(find.byKey(const Key('assistant_disclaimer')), 300,
          scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('ObraCheck no presenta la denuncia'), findsOneWidget);
    });
  });
}

class _OneShot implements ReportAssistantRepository {
  _OneShot(this.r);
  final AssistantResult r;

  @override
  Future<ReportChannelsCatalog> channels() async => const ReportChannelsCatalog(channels: [], situations: []);

  @override
  Future<AssistantResult> assist(String workId,
          {String? channelId, List<String> situations = const [], String? description, List<String> evidenceIds = const []}) async =>
      r;
}
