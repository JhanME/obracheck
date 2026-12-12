import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'config/app_config.dart';
import 'data/mock/mock_repositories.dart';
import 'data/repositories/alert_repository.dart';
import 'data/repositories/report_repository.dart';
import 'data/repositories/subscription_repository.dart';
import 'data/repositories/verification_repository.dart';
import 'data/repositories/work_repository.dart';
import 'data/services/api_client.dart';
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
        ..._repositories(),
        // ViewModels de las pestañas (viven mientras viva la app).
        ChangeNotifierProvider(create: (c) => ExploreViewModel(c.read(), c.read())),
        ChangeNotifierProvider(create: (c) => ZoneViewModel(c.read(), c.read(), c.read())),
        ChangeNotifierProvider(create: (c) => VerifyViewModel(c.read(), c.read(), c.read(), c.read())),
        ChangeNotifierProvider(create: (c) => AlertsViewModel(c.read())),
        ChangeNotifierProvider(create: (c) => ProfileViewModel(c.read(), c.read(), c.read())),
      ],
      child: MaterialApp(
        title: 'ObraCheck',
        debugShowCheckedModeBanner: false,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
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
