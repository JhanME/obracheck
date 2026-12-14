import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../data/models/work_detail.dart';
import '../report_assistant/report_assistant_view.dart';
import '../shared/widgets.dart';
import '../verify/verify_view.dart';
import 'work_detail_viewmodel.dart';
import 'work_media_section.dart';
import 'explain_section.dart';
import 'explain_viewmodel.dart';
import 'work_media_viewmodel.dart';

class WorkDetailView extends StatelessWidget {
  const WorkDetailView({super.key});

  static Route<void> route(String workId) => MaterialPageRoute(
        builder: (_) => MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (c) => WorkDetailViewModel(c.read(), c.read(), workId)..load()),
            // La búsqueda en medios corre en paralelo y no bloquea la ficha.
            ChangeNotifierProvider(create: (c) => WorkMediaViewModel(c.read(), workId)..load()),
            // Al abrir la ficha se guarda su contexto para explicarla sin conexión.
            ChangeNotifierProvider(create: (c) => ExplainViewModel(c.read(), c.read(), workId)..prefetch()),
          ],
          child: const WorkDetailView(),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<WorkDetailViewModel>();
    final d = vm.detail;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ficha de obra'),
        actions: [
          if (d != null)
            IconButton(
              tooltip: vm.following ? 'Dejar de seguir' : 'Seguir obra',
              icon: Icon(vm.following ? Icons.bookmark : Icons.bookmark_border),
              onPressed: vm.togglingFollow ? null : () => _toggle(context, vm),
            ),
        ],
      ),
      body: vm.loading
          ? const LoadingView()
          : vm.error != null
              ? ErrorView(message: vm.error!, onRetry: vm.load)
              : d == null
                  ? const SizedBox.shrink()
                  : RefreshIndicator(onRefresh: vm.load, child: _content(context, vm, d)),
      bottomNavigationBar: d == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Row(children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: Icon(vm.following ? Icons.bookmark : Icons.bookmark_add_outlined),
                      label: Text(vm.following ? 'Siguiendo' : 'Seguir'),
                      onPressed: vm.togglingFollow ? null : () => _toggle(context, vm),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      icon: const Icon(Icons.photo_camera),
                      label: const Text('Verificar'),
                      onPressed: () => Navigator.push(context, VerifyView.route(work: d.work)),
                    ),
                  ),
                ]),
              ),
            ),
    );
  }

  Future<void> _toggle(BuildContext context, WorkDetailViewModel vm) async {
    final msg = await vm.toggleFollow();
    if (context.mounted) showSnack(context, msg);
  }

  Widget _content(BuildContext context, WorkDetailViewModel vm, WorkDetail d) {
    final s = d.current;
    final w = d.work;
    final t = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(w.name, style: t.headlineSmall),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              StatusChip(w.status),
              Text('Actualizado: ${Fmt.instant(d.lastUpdatedAt)}', style: t.bodySmall),
            ]),
          ]),
        ),
        for (final n in d.dataNotes) NoticeBanner(n, icon: Icons.warning_amber),
        if (d.locationNote != null)
          NoticeBanner(d.locationNote!, icon: Icons.info_outline)
        else if (w.isApproximate)
          const NoticeBanner('Ubicación aproximada: corresponde al punto de la inversión.', icon: Icons.info_outline),
        if (!w.hasValidLocation)
          const NoticeBanner('La ubicación de esta obra está en verificación; por eso no aparece en el mapa.',
              icon: Icons.location_off),
        SectionCard(title: 'Identificación', icon: Icons.badge_outlined, children: [
          InfoRow('CUI', Fmt.text(w.cui)),
          InfoRow('Contrato', Fmt.text(w.contractId)),
          InfoRow('Entidad', Fmt.text(w.entity)),
          InfoRow('Distrito', Fmt.text(w.district)),
          InfoRow('Dirección', Fmt.text(d.address)),
        ]),
        SectionCard(title: 'Avance', icon: Icons.insights, children: [
          _ProgressBar(label: 'Avance físico reportado', value: s?.physicalActual),
          _ProgressBar(label: 'Avance físico programado', value: s?.physicalPlanned),
          _ProgressBar(label: 'Avance financiero', value: s?.financialProgress),
          const Divider(height: 24),
          // Spec: distinguir tiempo transcurrido de avance físico.
          _ProgressBar(label: 'Tiempo transcurrido del plazo', value: d.timeElapsedPct, muted: true),
          const SizedBox(height: 4),
          Text('El tiempo transcurrido no es avance de obra; se muestra solo como referencia.',
              style: t.bodySmall),
        ]),
        SectionCard(title: 'Presupuesto y plazos', icon: Icons.payments_outlined, children: [
          InfoRow('Presupuesto inicial', Fmt.money(s?.budgetInitial)),
          InfoRow('Presupuesto vigente', Fmt.money(s?.budgetCurrent)),
          // "Monto de obra" de INFOBRAS: no es presupuesto (spec v0.3).
          if (d.reportedAmount != null) InfoRow('Monto reportado (INFOBRAS)', Fmt.money(d.reportedAmount)),
          InfoRow('Fecha de inicio', Fmt.date(s?.startDate)),
          InfoRow('Fin vigente', Fmt.date(s?.endDate)),
          if (s?.originalEndDate != null) InfoRow('Fin original', Fmt.date(s?.originalEndDate)),
          InfoRow('Ampliaciones', d.extensions.isEmpty ? 'Ninguna registrada' : '${d.extensions.length}'),
          for (final e in d.extensions)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('• ${e.days ?? '?'} días, aprobada ${Fmt.date(e.approvedAt)}'
                  '${e.reason != null ? ' — ${e.reason}' : ''}'),
            ),
        ]),
        if (!d.details.isEmpty)
          SectionCard(title: 'Más información', icon: Icons.info_outline, children: [
            if (d.details.workType != null) InfoRow('Tipo de obra', d.details.workType!),
            if (d.details.modality != null) InfoRow('Modalidad', d.details.modality!),
            if (d.details.contractor != null) InfoRow('Contratista', d.details.contractor!),
            if (d.details.codigoInfobras != null) InfoRow('Código INFOBRAS', d.details.codigoInfobras!),
            if (d.details.districts.isNotEmpty) InfoRow('Distritos', d.details.districts.join(', ')),
            if (d.details.sourceUrl != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Ver ficha en INFOBRAS'),
                  onPressed: () => openUrl(d.details.sourceUrl!),
                ),
              ),
          ]),
        if (d.incidents.isNotEmpty)
          SectionCard(title: 'Incidencias', icon: Icons.event_note, children: [
            for (final i in d.incidents)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(Fmt.text(i.description)),
                subtitle: Text('${Fmt.date(i.date)} · ${Fmt.text(i.type)}'
                    '${d.source(i.sourceId) != null ? ' · ${d.source(i.sourceId)!.institution}' : ''}'),
              ),
          ]),
        if (d.controlReports.isNotEmpty)
          SectionCard(title: 'Informes de control', icon: Icons.policy_outlined, children: [
            for (final r in d.controlReports)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(r.title),
                subtitle: Text('${Fmt.text(r.situation)} · ${Fmt.date(r.publishedAt)}'),
                trailing: r.url == null ? null : const Icon(Icons.open_in_new),
                onTap: r.url == null ? null : () => openUrl(r.url!),
              ),
          ]),
        const Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: ExplainSection()),
        if (d.documents.isNotEmpty)
          SectionCard(title: 'Documentos', icon: Icons.description_outlined, children: [
            for (final doc in d.documents)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(doc.title),
                subtitle: Text(Fmt.date(doc.publishedAt)),
                trailing: doc.url == null ? null : const Icon(Icons.open_in_new),
                onTap: doc.url == null ? null : () => openUrl(doc.url!),
              ),
          ]),
        SectionCard(title: 'Fuentes', icon: Icons.fact_check_outlined, children: [SourcesList(d.sources)]),
        const WorkMediaSection(),
        // Asistente de denuncias: recomienda el canal y prepara una PROPUESTA.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: OutlinedButton.icon(
            key: const Key('report_assistant_button'),
            icon: const Icon(Icons.campaign_outlined),
            label: const Text('Reportar o denunciar'),
            onPressed: () =>
                Navigator.push(context, ReportAssistantView.route(workId: w.id, workName: w.name)),
          ),
        ),
      ],
    );
  }
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.label, required this.value, this.muted = false});
  final String label;
  final double? value;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(label)),
          Text(Fmt.percent(value),
              style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontStyle: value == null ? FontStyle.italic : null,
                  color: value == null ? cs.outline : null)),
        ]),
        const SizedBox(height: 4),
        Semantics(
          label: '$label: ${Fmt.percent(value)}',
          child: LinearProgressIndicator(
            value: value == null ? 0 : (value! / 100).clamp(0, 1),
            minHeight: 8,
            borderRadius: BorderRadius.circular(4),
            color: muted ? cs.outline : cs.primary,
            backgroundColor: cs.surfaceContainerHighest,
          ),
        ),
      ]),
    );
  }
}
