import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:obracheck/config/app_config.dart';
import 'package:obracheck/data/models/media.dart';
import 'package:obracheck/data/repositories/media_repository.dart';
import 'package:obracheck/data/services/api_client.dart';
import 'package:obracheck/ui/work_detail/work_media_section.dart';
import 'package:obracheck/ui/work_detail/work_media_viewmodel.dart';
import 'package:obracheck/core/catalogs.dart';
import 'package:obracheck/core/formatters.dart';
import 'package:obracheck/data/mock/mock_repositories.dart';
import 'package:obracheck/data/models/subscription.dart';
import 'package:obracheck/data/models/verification.dart';
import 'package:obracheck/data/models/work.dart';
import 'package:obracheck/data/models/work_detail.dart';
import 'package:obracheck/data/models/work_results.dart';
import 'package:obracheck/data/services/location_service.dart';
import 'package:obracheck/data/services/photo_service.dart';
import 'package:obracheck/ui/alerts/alerts_view.dart';
import 'package:obracheck/ui/alerts/alerts_viewmodel.dart';
import 'package:obracheck/ui/explore/explore_viewmodel.dart';
import 'package:obracheck/ui/verify/verify_viewmodel.dart';
import 'package:obracheck/ui/zone/zone_viewmodel.dart';
import 'package:provider/provider.dart';

class _FakeLocation extends LocationService {
  _FakeLocation(this.point);
  final LatLng? point;

  @override
  Future<LocationResult> current({bool askPermission = true}) async => point == null
      ? const LocationResult(message: 'No diste permiso de ubicación.')
      : LocationResult(point: point, accuracyM: 10);
}

class _NoMediaEndpoint implements MediaRepository {
  @override
  Future<WorkMedia> getWorkMedia(String workId) async => throw ApiException(404, 'not_found', 'Not Found');
}

/// Pruebas mapeadas a los criterios T01–T12 de la especificación
/// (los que dependen del frontend).
void main() {
  group('Modelos', () {
    test('v0.3: location_source y truncated del mapa', () {
      final m = MapWorks.fromJson({
        'items': [
          {'id': '1', 'name': 'x', 'lat': -12.0, 'lon': -77.0, 'geo_quality': 'valid', 'location_source': 'investment'},
          {'id': '2', 'name': 'y', 'lat': -12.1, 'lon': -77.0, 'geo_quality': 'valid', 'location_source': 'work'},
        ],
        'excluded_unlocated': 3,
        'truncated': true,
      });
      expect(m.truncated, isTrue);
      expect(m.excludedUnlocated, 3);
      expect(m.items.first.isApproximate, isTrue);
      expect(m.items.last.isApproximate, isFalse);
      expect(GeoBounds(-12.1, -77.1, -12.0, -77.0).toQuery(), '-77.10000,-12.10000,-77.00000,-12.00000');
    });

    test('T02: coordenada inválida o dudosa no va al mapa', () {
      expect(Work.fromJson({'id': '1', 'name': 'x', 'lat': 0, 'lon': 0, 'geo_quality': 'valid'}).hasValidLocation,
          isFalse, reason: '(0,0) está fuera de Perú');
      expect(Work.fromJson({'id': '1', 'name': 'x', 'lat': -12.0, 'lon': -77.0, 'geo_quality': 'doubtful'})
          .hasValidLocation, isFalse);
      expect(Work.fromJson({'id': '1', 'name': 'x', 'lat': -12.0, 'lon': -77.0, 'geo_quality': 'valid'})
          .hasValidLocation, isTrue);
    });

    test('T03: avance faltante se mantiene null y se muestra "No disponible"', () {
      final d = WorkDetail.fromJson({
        'id': 'w',
        'name': 'Obra',
        'current_snapshot': {'id': 's', 'physical_actual': null, 'budget_current': ''},
      });
      expect(d.current!.physicalActual, isNull);
      expect(d.current!.budgetCurrent, isNull);
      expect(Fmt.percent(d.current!.physicalActual), Fmt.noData);
      expect(Fmt.money(d.current!.budgetCurrent), Fmt.noData);
    });

    test('Suscripción: ida y vuelta JSON', () {
      const s = Subscription(
        workIds: {'w_1'},
        radiusEnabled: true,
        center: LatLng(-12, -77),
        radiusKm: 5,
        districts: {'Comas'},
        categories: {AlertCategory.a02, AlertCategory.a06},
        channels: {Channel.email},
        frequency: Frequency.daily,
      );
      final back = Subscription.fromJson(s.toJson());
      expect(back.radiusKm, 5);
      expect(back.center, const LatLng(-12, -77));
      expect(back.categories, {AlertCategory.a02, AlertCategory.a06});
      expect(back.channels, {Channel.email});
      expect(back.frequency, Frequency.daily);
    });
  });

  group('ViewModels (con repositorios mock)', () {
    late MockSubscriptionRepository subs;
    late MockWorkRepository works;

    setUp(() {
      subs = MockSubscriptionRepository();
      works = MockWorkRepository(subs);
    });

    test('T02: el mapa excluye obras sin ubicación válida; la lista las conserva', () async {
      final vm = ExploreViewModel(works, _FakeLocation(null));
      await vm.init();
      vm.onViewportChanged(GeoBounds.around(AppConfig.limaCenter, 40));
      await vm.loadMap();
      expect(vm.mapWorks.map((w) => w.id), isNot(contains('w_011')));
      expect(vm.mapWorks.map((w) => w.id), isNot(contains('w_012')));
      expect(vm.hiddenFromMap, 2);
      await vm.loadList();
      expect(vm.listItems.map((w) => w.id), containsAll(['w_011', 'w_012']),
          reason: 'siguen accesibles por búsqueda');
    });

    test('v0.3: el mapa solo pide el área visible (bbox)', () async {
      final vm = ExploreViewModel(works, _FakeLocation(null));
      vm.onViewportChanged(GeoBounds.around(const LatLng(-12.21, -76.94), 2)); // Villa El Salvador
      await vm.loadMap();
      expect(vm.mapWorks.map((w) => w.id), ['w_006']);
    });

    test('v0.3: ficha con ubicación aproximada, monto reportado y detalles', () async {
      final d = await works.getWorkDetail('w_001');
      expect(d.work.isApproximate, isTrue);
      expect(d.locationNote, isNotNull);
      expect(d.reportedAmount, 5050000.0);
      expect(d.details.contractor, isNotNull);
      expect(d.details.sourceUrl, startsWith('https://'));
      final exact = await works.getWorkDetail('w_008');
      expect(exact.work.isApproximate, isFalse);
      expect(exact.details.isEmpty, isTrue);
    });

    test('Inicio: mapa centrado en el usuario con obras cercanas ordenadas', () async {
      const here = LatLng(-11.9850, -77.0030); // junto a w_001 (SJL)
      final vm = ExploreViewModel(works, _FakeLocation(here));
      await vm.init();
      expect(vm.mapCenter, here);
      expect(vm.nearby.take(2).map((w) => w.id), containsAll(['w_001', 'w_013']),
          reason: 'misma inversión: mismo punto');
      expect(vm.nearby.every((w) => vm.distanceTo(w)! <= ExploreViewModel.nearbyRadiusKm), isTrue);
      expect(vm.nearby.map((w) => w.id), isNot(contains('w_011')), reason: 'T02');
    });

    test('Inicio: sin permiso de GPS o lejos de las obras → centra en Lima', () async {
      final denied = ExploreViewModel(works, _FakeLocation(null));
      await denied.init();
      expect(denied.mapCenter, AppConfig.limaCenter);
      expect(denied.locationMessage, isNotNull);
      expect(denied.nearby, isEmpty);

      final cusco = ExploreViewModel(works, _FakeLocation(const LatLng(-13.53, -71.97)));
      await cusco.init();
      expect(cusco.farFromWorks, isTrue);
      expect(cusco.mapCenter, AppConfig.limaCenter);
    });

    test('T01: cambiar el radio cambia las obras incluidas; centro manual sin GPS', () async {
      final vm = ZoneViewModel(subs, works, LocationService());
      await vm.load();
      vm.setCenter(const LatLng(-11.9852, -77.0031)); // punto manual (SJL)
      vm.setRadius(1);
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      final in1 = vm.radiusCount!;
      vm.setRadius(10);
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      final in10 = vm.radiusCount!;
      expect(in1, greaterThanOrEqualTo(1));
      expect(in10, greaterThan(in1));
    });

    test('Mi zona: no guarda radio activo sin centro', () async {
      final vm = ZoneViewModel(subs, works, LocationService());
      await vm.load();
      vm.setRadiusEnabled(true);
      final msg = await vm.save();
      expect(msg, contains('centro'));
    });

    test('Observaciones contradictorias piden aclaración', () {
      final vm = VerifyViewModel(works, MockVerificationRepository(), PhotoService(), LocationService());
      vm.toggleObservation('OBS05');
      vm.toggleObservation('OBS01');
      expect(vm.contradictions, hasLength(1));
    });

    Future<VerifyViewModel> verify(String workId, Set<String> obs) async {
      final vm = VerifyViewModel(works, MockVerificationRepository(), PhotoService(), LocationService(),
          initialWork: (await works.getWorkDetail(workId)).work);
      vm.photoPath = '/tmp/foto.jpg';
      obs.forEach(vm.toggleObservation);
      await vm.submit();
      return vm;
    }

    test('T09 + T08: sin trabajadores no implica paralización; observaciones llegan al análisis', () async {
      final vm = await verify('w_001', {'OBS05'});
      expect(vm.phase, VerifyPhase.done);
      expect(vm.analysis!.result, AnalysisResult.insufficient);
      expect(vm.analysis!.summary!.toLowerCase(), isNot(contains('está paralizada')));
      expect(vm.analysis!.observationsUsed, ['OBS05']);
      expect(vm.analysis!.simulated, isTrue, reason: 'el mock nunca se presenta como Gemma');
    }, timeout: const Timeout(Duration(seconds: 20)));

    test('T07: obra cercada sin otra prueba → evidencia insuficiente', () async {
      final vm = await verify('w_001', {'OBS07', 'OBS12'});
      expect(vm.analysis!.result, AnalysisResult.insufficient);
    }, timeout: const Timeout(Duration(seconds: 20)));
  });

  testWidgets('T06: la bandeja muestra solo ícono y categoría', (tester) async {
    final vm = AlertsViewModel(MockAlertRepository());
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: vm,
      child: const MaterialApp(home: AlertsView()),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Aumento de presupuesto'), findsOneWidget);
    expect(find.text('Obra próxima a vencer'), findsOneWidget);
    // Nada de montos ni nombres de obra en la vista inicial.
    expect(find.textContaining('S/'), findsNothing);
    expect(find.textContaining('Av. Próceres'), findsNothing);
    expect(vm.unreadCount, 2);
  });

  group('En los medios', () {
    test('consulta mientras está pendiente y termina con noticias; sin redes en obra normal', () async {
      final vm = WorkMediaViewModel(MockMediaRepository(), 'w_001');
      await vm.load();
      expect(vm.phase, MediaPhase.done);
      expect(vm.news, isNotEmpty);
      expect(vm.showSocial, isFalse, reason: 'redes solo en casos extremos');
    }, timeout: const Timeout(Duration(seconds: 20)));

    test('backend sin el endpoint (404) → se oculta la sección', () async {
      final vm = WorkMediaViewModel(_NoMediaEndpoint(), 'w_001');
      await vm.load();
      expect(vm.phase, MediaPhase.unavailable);
    });

    testWidgets('obra paralizada: redes aparte, colapsadas, "No verificado" y aviso visible', (tester) async {
      final vm = WorkMediaViewModel(MockMediaRepository(), 'w_002');
      await tester.runAsync(vm.load);
      expect(vm.showSocial, isTrue);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ChangeNotifierProvider.value(
            value: vm,
            child: const SingleChildScrollView(child: WorkMediaSection()),
          ),
        ),
      ));
      expect(find.text('En los medios'), findsOneWidget);
      expect(find.text('Redes sociales'), findsOneWidget);
      expect(find.text('No verificado'), findsOneWidget);
      expect(find.textContaining('NO verificadas'), findsOneWidget);
      // Colapsada: la publicación no se ve hasta expandir.
      expect(find.textContaining('Contiene acusaciones'), findsNothing);
      await tester.ensureVisible(find.text('Redes sociales'));
      await tester.tap(find.text('Redes sociales'));
      await tester.pump();
      expect(find.textContaining('Contiene acusaciones sin verificar'), findsOneWidget);
    });
  });
}
