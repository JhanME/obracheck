import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/catalogs.dart';
import '../../core/formatters.dart';
import '../../data/models/work.dart';
import '../shared/widgets.dart';
import 'analysis_result_panel.dart';
import '../../data/services/evidence_queue.dart';
import 'verify_viewmodel.dart';

class VerifyView extends StatelessWidget {
  const VerifyView({super.key});

  /// Abierta desde la ficha: la obra ya viene asociada.
  static Route<void> route({required Work work}) => MaterialPageRoute(
        builder: (_) => ChangeNotifierProvider(
          create: (c) => VerifyViewModel(c.read(), c.read(), c.read(), c.read(), initialWork: work),
          child: const VerifyView(),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<VerifyViewModel>();
    return Scaffold(
      appBar: AppBar(title: const Text('Verificar obra')),
      body: switch (vm.phase) {
        VerifyPhase.uploading => const LoadingView(message: 'Enviando tu foto y observaciones…'),
        VerifyPhase.analyzing => const LoadingView(
            message: 'Analizando la evidencia frente a los datos oficiales…\nEsto puede tardar unos segundos.'),
        VerifyPhase.done => AnalysisResultPanel(
            analysis: vm.analysis!,
            work: vm.selectedWork!,
            onMoreEvidence: () => vm.reset(),
            onNewVerification: () => vm.reset(keepWork: false),
          ),
        VerifyPhase.failed => ErrorView(message: vm.error ?? 'Ocurrió un error.', onRetry: vm.retry),
        VerifyPhase.queued => _QueuedView(onNew: () => vm.reset(keepWork: false)),
        VerifyPhase.editing => const _VerifyForm(),
      },
    );
  }
}

class _VerifyForm extends StatelessWidget {
  const _VerifyForm();

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<VerifyViewModel>();
    final t = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        const _PendingQueueBanner(),
        const NoticeBanner(
            'Toma la foto desde un lugar público. No ingreses a la obra ni fotografíes rostros o placas.',
            icon: Icons.shield_outlined),

        // 1. Obra
        SectionCard(title: '1. Obra', icon: Icons.apartment, children: [
          if (vm.selectedWork == null)
            OutlinedButton.icon(
              icon: const Icon(Icons.search),
              label: const Text('Elegir obra'),
              onPressed: () => _pickWork(context),
            )
          else
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(vm.selectedWork!.name),
              subtitle: Text('${vm.selectedWork!.district ?? Fmt.noData} · ${vm.selectedWork!.status.label}'),
              trailing: TextButton(onPressed: () => _pickWork(context), child: const Text('Cambiar')),
            ),
        ]),

        // 2. Foto
        SectionCard(title: '2. Foto de la obra o del cartel', icon: Icons.photo_camera, children: [
          if (vm.photoPath != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: kIsWeb
                  ? Image.network(vm.photoPath!, height: 200, width: double.infinity, fit: BoxFit.cover)
                  : Image.file(File(vm.photoPath!), height: 200, width: double.infinity, fit: BoxFit.cover),
            ),
            const SizedBox(height: 8),
            Text('Tomada: ${Fmt.instant(vm.capturedAt)}', style: t.bodySmall),
            Text(
                vm.hasLocation
                    ? 'Ubicación registrada (±${vm.accuracyM?.round() ?? '?'} m)'
                    : (vm.locationMessage ?? 'Obteniendo ubicación…'),
                style: t.bodySmall),
            const SizedBox(height: 8),
          ],
          Row(children: [
            Expanded(
              child: FilledButton.tonalIcon(
                icon: const Icon(Icons.photo_camera),
                label: Text(vm.photoPath == null ? 'Tomar foto' : 'Otra foto'),
                onPressed: () => vm.takePhoto(fromCamera: true),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.photo_library),
                label: const Text('Galería'),
                onPressed: () => vm.takePhoto(fromCamera: false),
              ),
            ),
          ]),
        ]),

        // 3. Observaciones guiadas
        SectionCard(title: '3. ¿Qué observas ahora?', icon: Icons.visibility, children: [
          Text('Marca todo lo que corresponda.', style: t.bodySmall),
          const SizedBox(height: 4),
          for (final o in Observations.all)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: vm.observations.contains(o.code),
              onChanged: (_) => vm.toggleObservation(o.code),
              title: Text(o.label),
            ),
          for (final (a, b) in vm.contradictions)
            NoticeBanner(
              'Marcaste "${a.label}" y "${b.label}". ¿Puedes aclararlo en el campo de abajo? '
              'Por ejemplo, si son zonas distintas de la obra.',
              icon: Icons.help_outline,
            ),
        ]),

        // 4. Texto libre
        SectionCard(title: '4. ¿Hay algo más que quieras contarnos?', icon: Icons.chat_bubble_outline, children: [
          TextFormField(
            initialValue: vm.notes,
            onChanged: vm.setNotes,
            maxLines: 4,
            maxLength: 1000,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              hintText: 'Ej.: paso por aquí desde hace dos semanas y no veo trabajadores.',
              helperText: 'Si hablas de días anteriores, indica las fechas si las recuerdas.',
              helperMaxLines: 2,
            ),
          ),
        ]),

        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Column(children: [
            if (vm.missingRequirement != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(vm.missingRequirement!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                icon: const Icon(Icons.send),
                label: const Text('Confirmar y analizar'),
                onPressed: vm.canSubmit ? vm.submit : null,
              ),
            ),
          ]),
        ),
      ],
    );
  }

  Future<void> _pickWork(BuildContext context) async {
    final vm = context.read<VerifyViewModel>();
    vm.loadWorks();
    final picked = await showModalBottomSheet<Work>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ChangeNotifierProvider.value(value: vm, child: const _WorkPicker()),
    );
    if (picked != null) vm.selectWork(picked);
  }
}

class _WorkPicker extends StatefulWidget {
  const _WorkPicker();

  @override
  State<_WorkPicker> createState() => _WorkPickerState();
}

class _WorkPickerState extends State<_WorkPicker> {
  @override
  Widget build(BuildContext context) {
    final vm = context.watch<VerifyViewModel>();
    final list = vm.works;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.75,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            autofocus: true,
            onChanged: vm.searchWorks,
            decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Buscar obra por nombre, CUI o distrito',
                border: OutlineInputBorder()),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: vm.loadingWorks
              ? const LoadingView()
              : ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (_, i) => ListTile(
                    leading: Icon(statusIcon(list[i].status), color: statusColor(list[i].status)),
                    title: Text(list[i].name),
                    subtitle: Text(list[i].district ?? Fmt.noData),
                    onTap: () => Navigator.pop(context, list[i]),
                  ),
                ),
        ),
      ]),
    );
  }
}

/// Verificación guardada sin conexión.
class _QueuedView extends StatelessWidget {
  const _QueuedView({required this.onNew});
  final VoidCallback onNew;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.cloud_upload_outlined, size: 56),
          const SizedBox(height: 12),
          Text('Pendiente de envío', key: const Key('queued_title'), style: t.titleLarge),
          const SizedBox(height: 8),
          const Text(
            'No hay conexión. Guardamos tu foto, observaciones y ubicación en el teléfono. '
            'Se enviarán y analizarán automáticamente cuando vuelvas a tener internet.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          FilledButton(onPressed: onNew, child: const Text('Nueva verificación')),
        ]),
      ),
    );
  }
}

/// Verificaciones en cola, visibles en el formulario.
class _PendingQueueBanner extends StatelessWidget {
  const _PendingQueueBanner();

  @override
  Widget build(BuildContext context) {
    final queue = context.watch<EvidenceQueue?>();
    if (queue == null || queue.pending.isEmpty) return const SizedBox.shrink();
    final n = queue.pending.length;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: ListTile(
        leading: queue.sending
            ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.schedule_send_outlined),
        title: Text(n == 1 ? '1 verificación pendiente de envío' : '$n verificaciones pendientes de envío'),
        subtitle: Text(queue.sending
            ? 'Enviando…'
            : 'Se enviarán solas al recuperar la conexión.'),
        trailing: queue.sending
            ? null
            : IconButton(
                tooltip: 'Enviar ahora',
                icon: const Icon(Icons.refresh),
                onPressed: queue.flush,
              ),
      ),
    );
  }
}
