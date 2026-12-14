import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/models/explain.dart';
import '../../data/services/local_llm_service.dart';
import 'explain_viewmodel.dart';

/// Botón "Explícame esta obra" + resultado con etiqueta de origen y fuentes.
class ExplainSection extends StatelessWidget {
  const ExplainSection({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<ExplainViewModel>();
    final r = vm.result;
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          FilledButton.tonalIcon(
            key: const Key('explain_button'),
            onPressed: vm.loading ? null : vm.explain,
            icon: vm.loading
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.auto_awesome_outlined),
            label: Text(vm.loading
                ? 'Generando explicación…'
                : (r == null ? 'Explícame esta obra' : 'Volver a explicar')),
          ),
          if (vm.error != null) ...[
            const SizedBox(height: 10),
            Row(children: [
              const Icon(Icons.wifi_off, size: 18),
              const SizedBox(width: 8),
              Expanded(child: Text(vm.error!, key: const Key('explain_error'))),
            ]),
          ],
          if (r != null) ...[
            const SizedBox(height: 12),
            _OriginChip(r.origin),
            const SizedBox(height: 8),
            Text(r.explanation.summary, style: theme.textTheme.bodyLarge),
            _Bullets('Puntos clave', r.explanation.keyPoints, Icons.check_circle_outline),
            _Bullets('Datos que faltan', r.explanation.missingData, Icons.help_outline),
            _Bullets('Qué puedes hacer', r.explanation.whatYouCanDo, Icons.directions_walk),
            if (r.sources.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Fuentes', style: theme.textTheme.labelLarge),
              Wrap(
                spacing: 6,
                runSpacing: -6,
                children: [
                  for (final s in r.sources)
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(s.institution.isEmpty ? s.id : s.institution,
                          style: theme.textTheme.labelSmall),
                    ),
                ],
              ),
            ],
          ],
          const _LocalModelTile(),
        ]),
      ),
    );
  }
}

class _OriginChip extends StatelessWidget {
  const _OriginChip(this.origin);
  final ExplainOrigin origin;

  @override
  Widget build(BuildContext context) {
    final icon = switch (origin) {
      ExplainOrigin.server => Icons.cloud_outlined,
      ExplainOrigin.device => Icons.phone_android,
      ExplainOrigin.template => Icons.article_outlined,
    };
    return Align(
      alignment: Alignment.centerLeft,
      child: Chip(
        key: Key('explain_origin_${origin.name}'),
        avatar: Icon(icon, size: 16),
        visualDensity: VisualDensity.compact,
        label: Text(origin.label),
      ),
    );
  }
}

class _Bullets extends StatelessWidget {
  const _Bullets(this.title, this.items, this.icon);
  final String title;
  final List<String> items;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: theme.textTheme.labelLarge),
        for (final t in items)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icon, size: 16, color: theme.colorScheme.primary),
              const SizedBox(width: 6),
              Expanded(child: Text(t)),
            ]),
          ),
      ]),
    );
  }
}

/// Estado / descarga de la IA en el teléfono (opcional, varios GB, solo wifi).
class _LocalModelTile extends StatelessWidget {
  const _LocalModelTile();

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<ExplainViewModel>();
    final s = vm.localState;
    final small = Theme.of(context).textTheme.bodySmall;
    switch (s.phase) {
      case LocalLlmPhase.unsupported:
        return const SizedBox.shrink();
      case LocalLlmPhase.ready:
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('IA sin conexión lista en este teléfono.', style: small),
        );
      case LocalLlmPhase.downloading:
        return Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Descargando IA sin conexión… ${s.progress}%', style: small),
            const SizedBox(height: 4),
            LinearProgressIndicator(value: s.progress / 100),
          ]),
        );
      case LocalLlmPhase.notInstalled:
      case LocalLlmPhase.failed:
        return Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (s.message != null) Text(s.message!, style: small),
            TextButton.icon(
              onPressed: () => _confirmDownload(context, vm),
              icon: const Icon(Icons.download_outlined, size: 18),
              label: const Text('Explicar también sin conexión'),
            ),
          ]),
        );
    }
  }

  Future<void> _confirmDownload(BuildContext context, ExplainViewModel vm) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await vm.canDownloadModel()) {
      messenger.showSnackBar(const SnackBar(content: Text('Conéctate a una red wifi para descargar la IA.')));
      return;
    }
    if (!context.mounted) return;
    final gb = (vm.downloadBytes / (1024 * 1024 * 1024)).toStringAsFixed(1);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Descargar IA sin conexión'),
        content: Text('Se descargará un modelo de unos $gb GB (Gemma) para explicar obras sin internet. '
            'Usa solo wifi y necesita espacio libre en el teléfono.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Descargar')),
        ],
      ),
    );
    if (ok == true) await vm.downloadModel();
  }
}
