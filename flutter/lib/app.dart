import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'config/app_config.dart';
import 'data/mock/mock_repositories.dart';
import 'data/repositories/alert_repository.dart';
import 'data/repositories/media_repository.dart';
import 'data/repositories/report_repository.dart';
import 'data/repositories/subscription_repository.dart';
import 'data/repositories/verification_repository.dart';
import 'data/repositories/work_repository.dart';
import 'data/repositories/explain_repository.dart';
import 'data/repositories/report_assistant_repository.dart';
import 'data/services/api_client.dart';
import 'data/services/connectivity_service.dart';
import 'data/services/evidence_queue.dart';
import 'data/services/explain_cache.dart';
import 'data/services/explain_prefetcher.dart';
import 'data/services/explain_service.dart';
import 'data/services/local_llm_service.dart';
import 'data/services/location_service.dart';
import 'data/services/permission_service.dart';
import 'data/services/photo_service.dart';
import 'ui/alerts/alerts_viewmodel.dart';
import 'ui/explore/explore_viewmodel.dart';
import 'ui/profile/profile_viewmodel.dart';
import 'ui/verify/verify_viewmodel.dart';
import 'ui/startup/startup_view.dart';
import 'ui/startup/startup_viewmodel.dart';
import 'ui/zone/zone_viewmodel.dart';

/// Composición de dependencias (MVVM):
///   Services → Repositories (Mock | Api) → ViewModels → Views
List<Provider> _repositories() {
  if (AppConfig.useMock) {
    final subs = MockSubscriptionRepository();
    return [
      Provider<SubscriptionRepository>.value(value: subs),
      Provider<WorkRepository>.value(value: MockWorkRepository(subs)),
      Provider<VerificationRepository>.value(value: MockVerificationRepository()),
      Provider<AlertRepository>.value(value: MockAlertRepository()),
      Provider<ReportRepository>.value(value: MockReportRepository()),
      Provider<MediaRepository>.value(value: MockMediaRepository()),
      Provider<ExplainRepository>.value(value: MockExplainRepository()),
      Provider<ReportAssistantRepository>.value(value: MockReportAssistantRepository()),
    ];
  }
  final api = ApiClient(baseUrl: AppConfig.apiBaseUrl);
  return [
    Provider<ApiClient>.value(value: api),
    Provider<SubscriptionRepository>.value(value: ApiSubscriptionRepository(api)),
    Provider<WorkRepository>.value(value: ApiWorkRepository(api)),
    Provider<VerificationRepository>.value(value: ApiVerificationRepository(api)),
    Provider<AlertRepository>.value(value: ApiAlertRepository(api)),
    Provider<ReportRepository>.value(value: ApiReportRepository(api)),
    Provider<MediaRepository>.value(value: ApiMediaRepository(api)),
    Provider<ExplainRepository>.value(value: ApiExplainRepository(api)),
    Provider<ReportAssistantRepository>.value(value: ApiReportAssistantRepository(api)),
  ];
}

class ObraCheckApp extends StatelessWidget {
  const ObraCheckApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider(create: (_) => LocationService()),
        Provider(create: (_) => PhotoService()),
        Provider(create: (_) => PermissionService()),
        Provider<ConnectivityService>(create: (_) => PlusConnectivityService()),
        ..._repositories(),
        // Explícame: servidor → IA en el teléfono → plantilla.
        Provider<ExplainService>(
          create: (c) => ExplainService(
            c.read(),
            FileExplainCache(),
            AppConfig.useMock ? FakeLocalLlm() : EdgeAiLocalLlm(),
            c.read(),
          ),
        ),
        Provider<ExplainPrefetcher>(
          lazy: false,
          create: (c) => ExplainPrefetcher(c.read(), c.read(), c.read())..start(),
          dispose: (_, p) => p.dispose(),
        ),
        // Verificaciones sin conexión («Pendiente de envío»).
        ChangeNotifierProvider<EvidenceQueue>(
          lazy: false,
          create: (c) => EvidenceQueue(c.read(), FileEvidenceQueueStore(), c.read()),
        ),
        // ViewModels de las pestañas (viven mientras viva la app).
        ChangeNotifierProvider(
            create: (c) => ExploreViewModel(c.read(), c.read(),
                onNearbyLoaded: c.read<ExplainPrefetcher>().nearbyLoaded)),
        ChangeNotifierProvider(create: (c) => ZoneViewModel(c.read(), c.read(), c.read())),
        ChangeNotifierProvider(
            create: (c) => VerifyViewModel(c.read(), c.read(), c.read(), c.read(),
                queue: c.read(), connectivity: c.read())),
        ChangeNotifierProvider(create: (c) => AlertsViewModel(c.read())),
        ChangeNotifierProvider(create: (c) => ProfileViewModel(c.read(), c.read(), c.read())),
      ],
      child: MaterialApp(
        title: 'ObraCheck',
        debugShowCheckedModeBanner: false,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        // Aviso discreto cuando se corre con datos de ejemplo (USE_MOCK=true).
        builder: (context, child) => AppConfig.useMock
            ? Stack(children: [
                child!,
                const Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: IgnorePointer(child: SafeArea(child: Center(child: _MockBadge()))),
                ),
              ])
            : child!,
        // Demo sin login: permisos (GPS, cámara) → mapa con obras cercanas.
        home: ChangeNotifierProvider(
          create: (c) => StartupViewModel(c.read()),
          child: const StartupView(),
        ),
      ),
    );
  }

  ThemeData _theme(Brightness b) => ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0B6E4F), brightness: b),
        cardTheme: const CardThemeData(elevation: 0.5),
      );
}

class _MockBadge extends StatelessWidget {
  const _MockBadge();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.amber.withValues(alpha: 0.85),
          borderRadius: const BorderRadius.vertical(bottom: Radius.circular(6)),
        ),
        child: const Text('Datos de ejemplo',
            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.black87)),
      );
}
