import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../data/models/alert.dart';
import '../../data/models/work.dart';
import '../report/report_view.dart';
import '../shared/widgets.dart';
import '../verify/verify_view.dart';
import '../work_detail/work_detail_view.dart';
import 'alert_detail_viewmodel.dart';
import 'alerts_viewmodel.dart';

class AlertDetailView extends StatelessWidget {
  const AlertDetailView({super.key});

  static Route<void> route(String alertId) => MaterialPageRoute(
        builder: (_) => ChangeNotifierProvider(
          create: (c) =>
              AlertDetailViewModel(c.read(), c.read(), c.read<AlertsViewModel>(), alertId)..load(),
          child: const AlertDetailView(),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AlertDetailViewModel>();
    final d = vm.detail;
    return Scaffold(
      appBar: AppBar(title: Text(d?.item.category.label ?? 'Alerta')),
      body: vm.loading
          ? const LoadingView()
          : vm.error != null
              ? ErrorView(message: vm.error!, onRetry: vm.load)
              : d == null
                  ? const SizedBox.shrink()
                  : _content(context, vm, d),
    );
  }

  Widget _content(BuildContext context, AlertDetailViewModel vm, AlertDetail d) {
    final t = Theme.of(context).textTheme;
    final o = d.orientation;
    return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Row(children: [
          CircleAvatar(radius: 26, child: Icon(d.item.category.icon, size: 28)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(d.workName, style: t.titleMedium),
              Text('${Fmt.text(d.district)} · ${Fmt.date(d.eventDate)}', style: t.bodySmall),
            ]),
          ),
          if (d.item.simulated) const SimulatedTag(),
        ]),
      ),
      if (d.item.simulated)
        const NoticeBanner('Este cambio fue simulado para la demostración; no proviene de una fuente oficial.',
            icon: Icons.science_outlined),
      SectionCard(title: '¿Qué cambió?', icon: Icons.change_circle_outlined, children: [
        Text(Fmt.text(d.whatChanged)),
        for (final c in d.changes)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: InfoRow(c.label, '${_fmtValue(c.oldValue)} → ${_fmtValue(c.newValue)}'),
          ),
      ]),
      if (o.isNotEmpty)
        SectionCard(title: 'Para entenderlo', icon: Icons.lightbulb_outline, children: [
          _qa(context, '¿Qué pasó?', o['what_happened']),
          _qa(context, '¿Por qué?', o['why']),
          _qa(context, '¿Cómo podría afectarme?', o['how_it_affects_me']),
          _qa(context, '¿Qué puedo hacer?', o['what_can_i_do']),
        ]),
      SectionCard(title: 'Causas documentadas', icon: Icons.description_outlined, children: [
        d.documentedCauses.isEmpty
            ? const Text('No hay causas documentadas en las fuentes revisadas.')
            : BulletList(d.documentedCauses),
      ]),
      if (d.possibleImpacts.isNotEmpty)
        SectionCard(title: 'Posibles consecuencias', icon: Icons.people_outline,
            children: [BulletList(d.possibleImpacts)]),
      if (d.suggestedActions.isNotEmpty)
        SectionCard(title: 'Acciones sugeridas', icon: Icons.directions_walk,
            children: [BulletList(d.suggestedActions)]),
      SectionCard(title: 'Fuentes', icon: Icons.fact_check_outlined, children: [SourcesList(d.sources)]),
      if (d.history.isNotEmpty)
        SectionCard(title: 'Historial de la obra', icon: Icons.history, children: [
          for (final (cat, at) in d.history)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(cat.icon),
              title: Text(cat.label),
              trailing: Text(Fmt.date(at)),
            ),
        ]),
      if (d.disclaimer != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(d.disclaimer!, style: t.bodySmall),
        ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (d.actions.contains(AlertAction.openWork))
            FilledButton.icon(
              icon: const Icon(Icons.article_outlined),
              label: const Text('Ver ficha de la obra'),
              onPressed: () => Navigator.push(context, WorkDetailView.route(d.workId)),
            ),
          if (d.actions.contains(AlertAction.verify)) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.photo_camera),
              label: const Text('Verificar en el lugar'),
              onPressed: () => Navigator.push(
                  context,
                  VerifyView.route(
                      work: Work(id: d.workId, name: d.workName, district: d.district, status: d.workStatus))),
            ),
          ],
          if (d.actions.contains(AlertAction.follow)) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.bookmark_add_outlined),
              label: const Text('Seguir obra'),
              onPressed: () async {
                final msg = await vm.follow();
                if (context.mounted) showSnack(context, msg);
              },
            ),
          ],
          if (d.actions.contains(AlertAction.prepareReport)) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.edit_document),
              label: const Text('Preparar reporte'),
              onPressed: () => Navigator.push(
                  context, ReportView.route(workId: d.workId, eventId: d.eventId, analysisId: d.analysisId)),
            ),
          ],
        ]),
      ),
    ]);
  }

  Widget _qa(BuildContext context, String q, String? a) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(q, style: const TextStyle(fontWeight: FontWeight.w700)),
          Text(Fmt.text(a)),
        ]),
      );

  String _fmtValue(dynamic v) {
    if (v == null) return Fmt.noData;
    if (v is num && v >= 1000) return Fmt.money(v);
    if (v is num) return Fmt.percent(v);
    return v.toString();
  }
}
