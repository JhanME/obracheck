import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../home/home_shell.dart';
import 'startup_viewmodel.dart';

/// Splash mientras el sistema muestra los diálogos de permisos; luego la app.
class StartupView extends StatefulWidget {
  const StartupView({super.key});

  @override
  State<StartupView> createState() => _StartupViewState();
}

class _StartupViewState extends State<StartupView> {
  @override
  void initState() {
    super.initState();
    // Pedir permisos cuando la Activity ya está visible; antes, Android
    // no puede mostrar los diálogos.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (mounted) context.read<StartupViewModel>().start();
    });
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<StartupViewModel>();
    if (vm.ready) return const HomeShell();
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: cs.primary,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.location_city, size: 80, color: cs.onPrimary),
            const SizedBox(height: 16),
            Text('ObraCheck',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(color: cs.onPrimary)),
            const SizedBox(height: 12),
            Text(
              'Usamos tu ubicación para mostrarte las obras cercanas y la cámara para que puedas verificarlas.',
              textAlign: TextAlign.center,
              style: TextStyle(color: cs.onPrimary),
            ),
            const SizedBox(height: 24),
            CircularProgressIndicator(color: cs.onPrimary),
          ]),
        ),
      ),
    );
  }
}
