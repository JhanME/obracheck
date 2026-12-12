import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/catalogs.dart';
import '../../core/formatters.dart';
import '../explore/explore_view.dart';
import '../shared/widgets.dart';
import '../work_detail/work_detail_view.dart';
import 'profile_viewmodel.dart';

class ProfileView extends StatefulWidget {
  const ProfileView({super.key, required this.onOpenZone});

  /// Cambia a la pestaña "Mi zona" (configuración de alertas).
  final VoidCallback onOpenZone;

  @override
  State<ProfileView> createState() => _ProfileViewState();
}

class _ProfileViewState extends State<ProfileView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<ProfileViewModel>().load());
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<ProfileViewModel>();
    return Scaffold(
      appBar: AppBar(title: const Text('Perfil')),
      body: vm.loading
          ? const LoadingView()
          : vm.error != null
              ? ErrorView(message: vm.error!, onRetry: vm.load)
              : RefreshIndicator(
                  onRefresh: vm.load,
                  child: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
                    ListTile(
                      leading: const CircleAvatar(child: Icon(Icons.person)),
                      title: Text(vm.displayName),
                      subtitle: Text(vm.dataMode),
                    ),
                    SectionCard(title: 'Obras que sigues', icon: Icons.bookmark, children: [
                      if (vm.followed.isEmpty)
                        const Text('Aún no sigues obras. Ábrelas desde Explorar y toca "Seguir".')
                      else
                        for (final w in vm.followed)
                          WorkTile(
                            work: w,
                            onTap: () => Navigator.push(context, WorkDetailView.route(w.id)),
                          ),
                    ]),
                    SectionCard(title: 'Mis verificaciones', icon: Icons.photo_library_outlined, children: [
                      if (vm.myEvidence.isEmpty)
                        const Text('Todavía no has enviado verificaciones.')
                      else
                        for (final e in vm.myEvidence)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.photo),
                            title: Text(vm.workName(e.workId)),
                            subtitle: Text('${Fmt.instant(e.capturedAt)} · '
                                '${e.observations.map(Observations.label).take(2).join(', ')}'),
                            onTap: () => Navigator.push(context, WorkDetailView.route(e.workId)),
                          ),
                    ]),
                    SectionCard(title: 'Configuración', icon: Icons.settings_outlined, children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.notifications_active_outlined),
                        title: const Text('Alertas y zona de vigilancia'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: widget.onOpenZone,
                      ),
                      const ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.privacy_tip_outlined),
                        title: Text('Tus fotos son privadas por defecto'),
                        subtitle: Text('Solo tú puedes verlas. No publicamos rostros ni placas.'),
                      ),
                    ]),
                  ]),
                ),
    );
  }
}
