import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/models/report.dart';
import '../shared/widgets.dart';
import 'report_viewmodel.dart';

class ReportView extends StatelessWidget {
  const ReportView({super.key});

  static Route<void> route({
    required String workId,
    String? eventId,
    String? analysisId,
    List<String> evidenceIds = const [],
  }) =>
      MaterialPageRoute(
        builder: (_) => ChangeNotifierProvider(
          create: (c) => ReportViewModel(c.read(),
              workId: workId, eventId: eventId, analysisId: analysisId, evidenceIds: evidenceIds)
            ..create(),
          child: const ReportView(),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<ReportViewModel>();
    final r = vm.report;
    return Scaffold(
      appBar: AppBar(title: Text(vm.confirmed ? 'Reporte confirmado' : 'Borrador de reporte')),
      body: vm.loading
          ? const LoadingView(message: 'Preparando el borrador…')
          : vm.error != null
              ? ErrorView(message: vm.error!, onRetry: vm.create)
              : r == null
                  ? const SizedBox.shrink()
                  : ListView(padding: const EdgeInsets.only(bottom: 32), children: [
                      NoticeBanner(
                        vm.confirmed
                            ? 'Tu reporte NO se envía automáticamente. Descárgalo y preséntalo tú en el canal oficial.'
                            : 'Revisa y edita el texto. Es una solicitud de verificación, no una acusación. '
                                'Nada se enviará sin tu confirmación.',
                        icon: Icons.privacy_tip_outlined,
                      ),
                      if (r.simulated || r.generatedBy == 'template')
                        const NoticeBanner('Borrador generado con plantilla (sin Gemma).',
                            icon: Icons.science_outlined),
                      for (final f in ReportField.all)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                          child: TextFormField(
                            initialValue: r.fields[f.key] ?? '',
                            readOnly: vm.confirmed,
                            minLines: 2,
                            maxLines: 8,
                            onChanged: (v) => vm.editField(f.key, v),
                            decoration: InputDecoration(
                              labelText: f.label,
                              helperText: f.hint,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          if (!vm.confirmed)
                            FilledButton.icon(
                              icon: vm.saving
                                  ? const SizedBox(
                                      width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                                  : const Icon(Icons.check),
                              label: const Text('Confirmar reporte'),
                              onPressed: vm.saving ? null : () => _confirm(context, vm),
                            )
                          else ...[
                            FilledButton.icon(
                              icon: const Icon(Icons.picture_as_pdf),
                              label: const Text('Descargar PDF'),
                              onPressed: vm.pdfUri == null
                                  ? () => showSnack(context, 'El PDF estará disponible cuando el backend lo genere.')
                                  : () => openUrl(vm.pdfUri.toString()),
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.open_in_new),
                              label: const Text('Ir al canal oficial'),
                              onPressed: () => openUrl(vm.officialChannelUrl),
                            ),
                          ],
                        ]),
                      ),
                    ]),
    );
  }

  Future<void> _confirm(BuildContext context, ReportViewModel vm) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Confirmar el reporte?'),
        content: const Text('Después de confirmar ya no podrás editarlo. No se enviará a ninguna entidad: '
            'tú decides si lo presentas.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Seguir editando')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Confirmar')),
        ],
      ),
    );
    if (ok != true) return;
    final msg = await vm.confirm();
    if (context.mounted) showSnack(context, msg);
  }
}
