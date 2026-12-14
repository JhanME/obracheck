import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../alerts/alerts_view.dart';
import '../alerts/alerts_viewmodel.dart';
import '../explore/explore_view.dart';
import '../profile/profile_view.dart';
import '../verify/verify_view.dart';
import '../zone/zone_view.dart';

/// Navegación propuesta: Explorar | Mi zona | Verificar | Alertas | Perfil.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    // Carga temprana para el contador de no leídas.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => context.read<AlertsViewModel>().load(),
    );
  }

  void _go(int i) => setState(() => _index = i);

  DateTime? _lastBack;

  /// "Atrás": vuelve a Explorar; en Explorar pide un segundo toque para salir.
  void _onBack() {
    if (_index != 0) return _go(0);
    final now = DateTime.now();
    if (_lastBack != null &&
        now.difference(_lastBack!) < const Duration(seconds: 2)) {
      SystemNavigator.pop();
      return;
    }
    _lastBack = now;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Presiona atrás otra vez para salir'),
          duration: Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final unread = context.select<AlertsViewModel, int>((vm) => vm.unreadCount);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: Scaffold(
        body: IndexedStack(
          index: _index,
          children: [
            const ExploreView(),
            const ZoneView(),
            const VerifyView(),
            const AlertsView(),
            ProfileView(onOpenZone: () => _go(1)),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: _go,
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.map_outlined),
              selectedIcon: Icon(Icons.map),
              label: 'Explorar',
            ),
            const NavigationDestination(
              icon: Icon(Icons.radar_outlined),
              selectedIcon: Icon(Icons.radar),
              label: 'Mi zona',
            ),
            const NavigationDestination(
              icon: Icon(Icons.photo_camera_outlined),
              selectedIcon: Icon(Icons.photo_camera),
              label: 'Verificar',
            ),
            NavigationDestination(
              icon: Badge(
                isLabelVisible: unread > 0,
                label: Text('$unread'),
                child: const Icon(Icons.notifications_outlined),
              ),
              selectedIcon: Badge(
                isLabelVisible: unread > 0,
                label: Text('$unread'),
                child: const Icon(Icons.notifications),
              ),
              label: 'Alertas',
              tooltip: unread > 0 ? 'Alertas, $unread sin leer' : 'Alertas',
            ),
            const NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person),
              label: 'Perfil',
            ),
          ],
        ),
      ),
    );
  }
}
