import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/models/alert.dart';
import '../shared/widgets.dart';
import 'alert_detail_view.dart';
import 'alerts_viewmodel.dart';

class AlertsView extends StatefulWidget {
  const AlertsView({super.key});

  @override
  State<AlertsView> createState() => _AlertsViewState();
}

class _AlertsViewState extends State<AlertsView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<AlertsViewModel>().load());
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AlertsViewModel>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Alertas'),
        actions: [
          if (vm.canSimulate)
            IconButton(
              tooltip: 'Simular un cambio (demo)',
              icon: const Icon(Icons.science_outlined),
              onPressed: vm.simulating ? null : vm.simulate,
            ),
        ],
      ),
      body: vm.loading
          ? const LoadingView()
          : vm.error != null
              ? ErrorView(message: vm.error!, onRetry: vm.load)
              : vm.items.isEmpty
                  ? const EmptyView(
                      icon: Icons.notifications_none,
                      message: 'Aún no tienes alertas.\nSigue obras o configura tu zona para recibirlas.')
                  : RefreshIndicator(
                      onRefresh: vm.load,
                      child: ListView.separated(
                        itemCount: vm.items.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, i) => _AlertTile(vm.items[i]),
                      ),
                    ),
    );
  }
}

/// Spec: en la vista inicial, únicamente ícono y nombre de categoría (T06).
class _AlertTile extends StatelessWidget {
  const _AlertTile(this.item);
  final AlertItem item;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      label: '${item.category.label}${item.isRead ? '' : ', no leída'}',
      button: true,
      excludeSemantics: true,
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: item.isRead ? cs.surfaceContainerHighest : cs.primaryContainer,
          child: Icon(item.category.icon, color: item.isRead ? cs.onSurfaceVariant : cs.onPrimaryContainer),
        ),
        title: Text(item.category.label,
            style: TextStyle(fontWeight: item.isRead ? FontWeight.normal : FontWeight.w700)),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (item.simulated) const SimulatedTag(),
          if (!item.isRead) ...[
            const SizedBox(width: 8),
            Container(width: 10, height: 10, decoration: BoxDecoration(color: cs.primary, shape: BoxShape.circle)),
          ],
        ]),
        onTap: () => Navigator.push(context, AlertDetailView.route(item.id)),
      ),
    );
  }
}
