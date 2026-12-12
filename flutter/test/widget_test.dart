import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:obracheck/config/app_config.dart';
import 'package:obracheck/core/catalogs.dart';
import 'package:obracheck/core/formatters.dart';
import 'package:obracheck/data/mock/mock_repositories.dart';
import 'package:obracheck/data/models/subscription.dart';
import 'package:obracheck/data/models/verification.dart';
import 'package:obracheck/data/models/work.dart';
import 'package:obracheck/data/models/work_detail.dart';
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

/// Pruebas mapeadas a los criterios T01–T12 de la especificación
/// (los que dependen del frontend).
void main() {
  group('Modelos', () {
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

    test('T02: Explorar excluye del mapa las obras sin ubicación válida', () async {
      final vm = ExploreViewModel(works, LocationService());
      await vm.load();
      expect(vm.filtered.map((w) => w.id), containsAll(['w_011', 'w_012']),
          reason: 'siguen accesibles por búsqueda');
      expect(vm.mapWorks.map((w) => w.id), isNot(contains('w_011')));
      expect(vm.mapWorks.map((w) => w.id), isNot(contains('w_012')));
      expect(vm.hiddenFromMap, 2);
    });

    test('Inicio: mapa centrado en el usuario con obras cercanas ordenadas', () async {
      const here = LatLng(-11.9850, -77.0030); // junto a w_001 (SJL)
      final vm = ExploreViewModel(works, _FakeLocation(here));
      await vm.init();
      expect(vm.mapCenter, here);
      expect(vm.nearby.first.id, 'w_001');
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
      final in1 = vm.worksInRadius.length;
      vm.setRadius(10);
      final in10 = vm.worksInRadius.length;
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
      final all = await works.getWorks();
      final vm = VerifyViewModel(works, MockVerificationRepository(), PhotoService(), LocationService(),
          initialWork: all.firstWhere((w) => w.id == workId));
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
}
