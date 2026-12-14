import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/app_config.dart';
import '../../core/formatters.dart';
import '../../data/models/report_assistant.dart';
import '../../data/models/verification.dart';
import '../shared/widgets.dart';
import 'report_assistant_viewmodel.dart';

/// "Reportar o denunciar": ObraCheck propone; el ciudadano revisa y presenta.
class ReportAssistantView extends StatelessWidget {
  const ReportAssistantView({super.key});

  static Route<void> route({required String workId, String? workName}) => MaterialPageRoute(
        builder: (_) => ChangeNotifierProvider(
          create: (c) =>
              ReportAssistantViewModel(c.read(), c.read(), workId: workId, workName: workName)..init(),
          child: const ReportAssistantView(),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<ReportAssistantViewModel>();
    final title = switch (vm.step) {
      AssistantStep.describe => '¿Qué está pasando?',
      AssistantStep.channels => 'Canales de atención',
      AssistantStep.proposal => 'Propuesta',
    };
    return PopScope(
      canPop: vm.step == AssistantStep.describe && !vm.loading,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || vm.loading) return;
        vm.backTo(vm.step == AssistantStep.proposal ? AssistantStep.channels : AssistantStep.describe);
      },
      child: Scaffold(
        appBar: AppBar(title: Text(title)),
        body: Stack(children: [
          switch (vm.step) {
            AssistantStep.describe => const _DescribeStep(),
            AssistantStep.channels => const _ChannelsStep(),
            AssistantStep.proposal => const _ProposalStep(),
          },
          if (vm.loading)
            const Positioned.fill(
              child: ColoredBox(
                color: Color(0xCCFFFFFF),
                child: LoadingView(message: 'Analizando tu caso…\nEsto puede tardar unos segundos.'),
              ),
            ),
        ]),
      ),
    );
  }
}

// =============================================================== paso 1

class _DescribeStep extends StatefulWidget {
  const _DescribeStep();

  @override
  State<_DescribeStep> createState() => _DescribeStepState();
}

class _DescribeStepState extends State<_DescribeStep> {
  late final _text = TextEditingController(text: context.read<ReportAssistantViewModel>().description);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<ReportAssistantViewModel>();
    final t = Theme.of(context).textTheme;
    final situations = vm.catalog?.situations ?? const <ReportSituation>[];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        if (vm.workName != null)
          Text(vm.workName!, maxLines: 3, overflow: TextOverflow.ellipsis, style: t.titleSmall),
        const SizedBox(height: 12),
        Text('Marca lo que observas', style: t.titleMedium),
        const SizedBox(height: 8),
        if (vm.loadingCatalog)
          const LinearProgressIndicator()
        else if (situations.isEmpty)
          const Text('No pudimos cargar las opciones. Puedes describir el caso abajo.')
        else
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final s in situations)
              FilterChip(
                label: Text(s.label),
                selected: vm.situations.contains(s.code),
                onSelected: (_) => vm.toggleSituation(s.code),
              ),
          ]),
        const SizedBox(height: 20),
        Text('Cuéntanos qué observaste (opcional)', style: t.titleMedium),
        const SizedBox(height: 8),
        const NoticeBanner('No escribas tu DNI ni datos personales aquí.', icon: Icons.privacy_tip_outlined),
        const SizedBox(height: 8),
        TextField(
          key: const Key('assistant_description'),
          controller: _text,
          minLines: 3,
          maxLines: 8,
          maxLength: ReportAssistantViewModel.maxDescription,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            hintText: 'Ej.: la obra está cerrada desde hace meses y no hay trabajadores.',
          ),
          onChanged: vm.setDescription,
        ),
        const SizedBox(height: 12),
        Text('Tus evidencias de esta obra', style: t.titleMedium),
        const SizedBox(height: 8),
        if (vm.evidences.isEmpty)
          Text('Aún no enviaste fotos de esta obra. Puedes adjuntarlas luego en el formulario oficial.',
              style: t.bodySmall)
        else
          SizedBox(
            height: 112,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: vm.evidences.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final e = vm.evidences[i];
                final sel = vm.selectedEvidenceIds.contains(e.id);
                return _EvidenceThumb(
                  evidence: e,
                  selected: sel,
                  onTap: () => vm.toggleEvidence(e.id),
                );
              },
            ),
          ),
        const SizedBox(height: 24),
        if (vm.error != null) ...[
          Text(vm.error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          const SizedBox(height: 8),
        ],
        FilledButton.icon(
          key: const Key('assistant_analyze'),
          onPressed: vm.loading ? null : vm.analyze,
          icon: const Icon(Icons.auto_awesome_outlined),
          label: const Text('Ver a dónde acudir'),
        ),
        const SizedBox(height: 12),
        Text('ObraCheck no presenta la denuncia por ti: te ayuda a prepararla.', style: t.bodySmall),
      ],
    );
  }
}

/// Foto de una evidencia (la URL del backend es relativa: /api/v1/evidence/{id}/photo).
Uri? evidencePhotoUri(Evidence e) {
  final p = e.photoUrl;
  if (p == null || p.isEmpty) return null;
  if (p.startsWith('http')) return Uri.tryParse(p);
  if (p.startsWith('/')) return Uri.parse(AppConfig.apiBaseUrl).resolve(p);
  return null;
}

class _EvidenceThumb extends StatelessWidget {
  const _EvidenceThumb({required this.evidence, this.selected = false, this.onTap});
  final Evidence evidence;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final uri = evidencePhotoUri(evidence);
    final fallback = ColoredBox(
      color: cs.surfaceContainerHighest,
      child: const Center(child: Icon(Icons.photo_outlined)),
    );
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 96,
        child: Column(children: [
          Stack(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 96,
                height: 80,
                child: uri == null
                    ? fallback
                    : CachedNetworkImage(
                        imageUrl: uri.toString(),
                        fit: BoxFit.cover,
                        placeholder: (_, _) => fallback,
                        errorWidget: (_, _, _) => fallback,
                      ),
              ),
            ),
            if (onTap != null)
              Positioned(
                top: 4,
                right: 4,
                child: Icon(selected ? Icons.check_circle : Icons.radio_button_unchecked,
                    color: selected ? cs.primary : Colors.white, size: 22),
              ),
          ]),
          const SizedBox(height: 4),
          Text(Fmt.date(evidence.capturedAt), style: Theme.of(context).textTheme.bodySmall),
        ]),
      ),
    );
  }
}

// =============================================================== paso 2

IconData channelIcon(String icon) => switch (icon) {
      'shield' => Icons.verified_user_outlined,
      'people' => Icons.people_outline,
      'bank' => Icons.account_balance_outlined,
      'book' => Icons.menu_book_outlined,
      'megaphone' => Icons.campaign_outlined,
      _ => Icons.account_balance_outlined,
    };

class _ChannelsStep extends StatelessWidget {
  const _ChannelsStep();

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<ReportAssistantViewModel>();
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        Row(children: [
          Icon(Icons.account_balance, color: cs.primary),
          const SizedBox(width: 8),
          Text('Canales de atención ciudadana', style: t.titleMedium),
        ]),
        const SizedBox(height: 4),
        Text('¿A dónde deseas acudir?', style: t.bodyMedium?.copyWith(color: cs.outline)),
        const SizedBox(height: 12),
        if (vm.error != null) ...[
          Text(vm.error!, style: TextStyle(color: cs.error)),
          const SizedBox(height: 8),
        ],
        for (final c in vm.orderedChannels) _ChannelCard(channel: c, recommendation: vm.recommendationFor(c.id)),
        const SizedBox(height: 8),
        Text('ObraCheck no presenta la denuncia por ti.', style: t.bodySmall),
      ],
    );
  }
}

class _ChannelCard extends StatelessWidget {
  const _ChannelCard({required this.channel, this.recommendation});
  final ReportChannel channel;
  final ChannelRecommendation? recommendation;

  @override
  Widget build(BuildContext context) {
    final vm = context.read<ReportAssistantViewModel>();
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final rec = recommendation?.recommended == true;
    return Card(
      key: Key('channel_${channel.id}'),
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: rec ? cs.primary : cs.outlineVariant, width: rec ? 1.5 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: vm.loading ? null : () => vm.chooseChannel(channel.id),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(channelIcon(channel.icon), color: cs.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (rec)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 4, children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: cs.primaryContainer,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text('Recomendado para tu caso',
                            style: TextStyle(
                                color: cs.onPrimaryContainer, fontSize: 11, fontWeight: FontWeight.w700)),
                      ),
                      if (recommendation!.reasons.isNotEmpty)
                        TextButton(
                          style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 6)),
                          onPressed: () => _whyDialog(context, recommendation!),
                          child: const Text('¿Por qué?'),
                        ),
                    ]),
                  ),
                Text(channel.shortName, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                if (channel.purpose != null) ...[
                  const SizedBox(height: 2),
                  Text(channel.purpose!, style: t.bodySmall),
                ],
              ]),
            ),
            const Icon(Icons.chevron_right),
          ]),
        ),
      ),
    );
  }

  void _whyDialog(BuildContext context, ChannelRecommendation r) => showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('¿Por qué ${r.shortName}?'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final reason in r.reasons)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('•  '),
                  Expanded(child: Text(reason)),
                ]),
              ),
          ]),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Entendido'))],
        ),
      );
}

// =============================================================== paso 3

class _ProposalStep extends StatelessWidget {
  const _ProposalStep();

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<ReportAssistantViewModel>();
    final r = vm.result!;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        // Banner PROPUESTA: hay que verificar cada dato.
        Container(
          key: const Key('proposal_banner'),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.amber.shade50,
            border: Border.all(color: Colors.amber.shade700),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.fact_check_outlined, color: Colors.amber.shade900),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r.proposal.title,
                    style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700, color: Colors.amber.shade900)),
                if (r.proposal.notice != null) ...[
                  const SizedBox(height: 4),
                  Text(r.proposal.notice!, style: const TextStyle(color: Colors.black87)),
                ],
              ]),
            ),
          ]),
        ),
        if (r.isTemplate) ...[
          const SizedBox(height: 8),
          const NoticeBanner('Texto automático: complétalo con tus palabras.', icon: Icons.edit_note),
        ],
        const SizedBox(height: 12),
        _LinksCard(result: r),
        const SizedBox(height: 12),
        Row(children: [
          Icon(channelIcon(r.channel.icon), color: cs.primary),
          const SizedBox(width: 8),
          Expanded(child: Text(r.channel.name, style: t.titleMedium)),
          TextButton(
            onPressed: () => vm.backTo(AssistantStep.channels),
            child: const Text('Cambiar'),
          ),
        ]),
        if (r.channel.identity != null) Text('Identidad: ${r.channel.identity}', style: t.bodySmall),
        if (r.channel.contact != null) Text('Contacto: ${r.channel.contact}', style: t.bodySmall),
        const SizedBox(height: 8),
        for (final f in r.fields)
          _FieldCard(key: ValueKey('${r.channel.id}_${f.key}'), field: f),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const Key('copy_all'),
          icon: const Icon(Icons.copy_all),
          label: const Text('Copiar PROPUESTA completa'),
          onPressed: () => _copy(context, vm.fullCopyText(), 'Propuesta copiada'),
        ),
        const SizedBox(height: 16),
        _FinalAction(result: r),
        const SizedBox(height: 16),
        Text(
          r.disclaimer ??
              'ObraCheck no presenta la denuncia por ti. Revisa los datos, complétalos y preséntalos en la plataforma oficial.',
          key: const Key('assistant_disclaimer'),
          style: t.bodySmall,
        ),
      ],
    );
  }
}

Future<void> _copy(BuildContext context, String text, String message) async {
  final messenger = ScaffoldMessenger.of(context);
  await Clipboard.setData(ClipboardData(text: text));
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 2)));
}

class _LinksCard extends StatelessWidget {
  const _LinksCard({required this.result});
  final AssistantResult result;

  @override
  Widget build(BuildContext context) {
    final r = result;
    return Card(
      margin: EdgeInsets.zero,
      child: Column(children: [
        if (r.entity.name != null)
          ListTile(
            leading: const Icon(Icons.apartment_outlined),
            title: Text(r.entity.name!),
            subtitle: const Text('Entidad responsable'),
          ),
        if (r.channel.finalUrl != null)
          ListTile(
            leading: const Icon(Icons.open_in_new),
            title: const Text('Ir al formulario oficial'),
            subtitle: Text(r.channel.finalUrl!, maxLines: 1, overflow: TextOverflow.ellipsis),
            onTap: () => openUrl(r.channel.finalUrl!),
          ),
        if (r.entity.pageUrl != null)
          ListTile(
            leading: const Icon(Icons.public),
            title: const Text('Página de la entidad'),
            subtitle: Text(r.entity.pageUrl!, maxLines: 1, overflow: TextOverflow.ellipsis),
            onTap: () => openUrl(r.entity.pageUrl!),
          ),
      ]),
    );
  }
}

/// Un campo de la PROPUESTA, dibujado según su input_type.
class _FieldCard extends StatefulWidget {
  const _FieldCard({super.key, required this.field});
  final AssistantField field;

  @override
  State<_FieldCard> createState() => _FieldCardState();
}

class _FieldCardState extends State<_FieldCard> {
  TextEditingController? _ctrl;

  AssistantField get f => widget.field;

  @override
  void initState() {
    super.initState();
    final vm = context.read<ReportAssistantViewModel>();
    if (f.inputType != FieldInputType.choice && f.inputType != FieldInputType.file) {
      _ctrl = TextEditingController(text: vm.values[f.key] ?? '');
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<ReportAssistantViewModel>();
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final check = vm.needsCheck(f);
    final err = vm.errorFor(f);
    final verified = f.isProposal && vm.verified.contains(f.key);
    final display = vm.displayValue(f);
    return Card(
      key: Key('field_${f.key}'),
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      color: check ? Colors.amber.shade50 : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: err != null ? cs.error : (check ? Colors.amber.shade600 : cs.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(f.label, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Wrap(spacing: 6, runSpacing: 4, children: [
                  _Pill(f.requirement.label,
                      color: f.requirement == FieldRequirement.obligatorio ? cs.error : cs.secondary),
                  _Pill(f.filledBy.label, color: _originColor(f.filledBy, cs)),
                  if (check) _Pill('Verificar', color: Colors.amber.shade900, icon: Icons.fact_check_outlined),
                  if (verified) _Pill('Verificado', color: Colors.green.shade700, icon: Icons.check),
                ]),
              ]),
            ),
            IconButton(
              tooltip: 'Copiar',
              icon: const Icon(Icons.copy, size: 20),
              onPressed: display == null ? null : () => _copy(context, display, '“${f.label}” copiado'),
            ),
          ]),
          if (f.hint != null)
            Padding(
              padding: const EdgeInsets.only(top: 4, right: 8),
              child: Text(f.hint!, style: t.bodySmall),
            ),
          const SizedBox(height: 8),
          Padding(padding: const EdgeInsets.only(right: 8), child: _input(context, vm, err)),
          if (check)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => vm.confirmField(f.key),
                icon: const Icon(Icons.check, size: 18),
                label: const Text('Está bien'),
              ),
            ),
        ]),
      ),
    );
  }

  Color _originColor(FilledBy b, ColorScheme cs) => switch (b) {
        FilledBy.obra => cs.primary,
        FilledBy.ia => Colors.deepPurple,
        FilledBy.ciudadano => cs.tertiary,
        FilledBy.evidencia => cs.secondary,
      };

  Widget _input(BuildContext context, ReportAssistantViewModel vm, String? err) {
    switch (f.inputType) {
      case FieldInputType.choice:
        final selected = vm.values[f.key];
        final suggested = f.suggestedOption?.value;
        return Wrap(spacing: 8, runSpacing: 4, children: [
          for (final o in f.options)
            ChoiceChip(
              label: Text(o.value == suggested ? '${o.label} · Sugerido' : o.label),
              selected: o.value == selected,
              onSelected: (_) => vm.setValue(f.key, o.value),
            ),
          if (err != null) Text(err, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ]);
      case FieldInputType.file:
        final r = vm.result!;
        final rule = r.channel.filesRule;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (vm.selectedEvidences.isEmpty)
            const Text('Adjunta tus fotos o documentos en el formulario oficial.')
          else
            SizedBox(
              height: 104,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: vm.selectedEvidences.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) => _EvidenceThumb(evidence: vm.selectedEvidences[i]),
              ),
            ),
          if (rule != null) ...[
            const SizedBox(height: 4),
            Text('Archivos: $rule', style: Theme.of(context).textTheme.bodySmall),
          ],
        ]);
      case FieldInputType.date:
        return TextField(
          controller: _ctrl,
          readOnly: true,
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            isDense: true,
            suffixIcon: const Icon(Icons.calendar_today, size: 18),
            errorText: err,
          ),
          onTap: () async {
            final now = DateTime.now();
            final current = DateTime.tryParse(_ctrl!.text) ?? now;
            final d = await showDatePicker(
              context: context,
              initialDate: current.isAfter(now) ? now : current,
              firstDate: DateTime(1990),
              lastDate: now,
            );
            if (d == null) return;
            final v = '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
            _ctrl!.text = v;
            vm.setValue(f.key, v);
          },
        );
      default:
        final multiline = f.inputType == FieldInputType.textarea;
        return TextField(
          controller: _ctrl,
          minLines: multiline ? 4 : 1,
          maxLines: multiline ? 12 : 1,
          keyboardType: switch (f.inputType) {
            FieldInputType.email => TextInputType.emailAddress,
            FieldInputType.phone => TextInputType.phone,
            FieldInputType.textarea => TextInputType.multiline,
            _ => TextInputType.text,
          },
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            isDense: true,
            errorText: err,
            hintText: f.filledBy == FilledBy.ciudadano ? 'Solo en tu teléfono: no se envía a ObraCheck' : null,
            // Contador que respeta min_chars / max_chars.
            counterText: (f.minChars != null || f.maxChars != null)
                ? '${_ctrl!.text.length}${f.maxChars != null ? ' / ${f.maxChars}' : ''}'
                    '${f.minChars != null ? ' (mín. ${f.minChars})' : ''}'
                : null,
          ),
          onChanged: (v) => vm.setValue(f.key, v),
        );
    }
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.text, {required this.color, this.icon});
  final String text;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 12, color: color), const SizedBox(width: 3)],
          Text(text, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700)),
        ]),
      );
}

/// Botón final según el canal.
class _FinalAction extends StatelessWidget {
  const _FinalAction({required this.result});
  final AssistantResult result;

  @override
  Widget build(BuildContext context) {
    final r = result;
    final vm = context.read<ReportAssistantViewModel>();
    final t = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (r.channel.whatsapp.isNotEmpty) ...[
        Text('Envía tu caso por WhatsApp', style: t.titleMedium),
        const SizedBox(height: 4),
        Text('Se abrirá WhatsApp con la propuesta (hasta 1500 caracteres). Adjunta tus fotos y video allí.',
            style: t.bodySmall),
        for (final w in r.channel.whatsapp)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.chat_outlined),
            title: Text(w.name),
            subtitle: Text(w.number),
            trailing: FilledButton.tonal(
              onPressed: () async {
                if (!await _confirmIfInvalid(context, vm)) return;
                await openUrl(w.link(vm.fullCopyText()).toString());
              },
              child: const Text('WhatsApp'),
            ),
          ),
      ] else if (r.channel.finalUrl != null)
        FilledButton.icon(
          key: const Key('final_button'),
          icon: const Icon(Icons.open_in_new),
          label: const Text('Copiar propuesta e ir al formulario oficial'),
          onPressed: () async {
            if (!await _confirmIfInvalid(context, vm)) return;
            if (!context.mounted) return;
            await _copy(context, vm.fullCopyText(), 'Propuesta copiada: pégala en el formulario oficial');
            await openUrl(r.channel.finalUrl!);
          },
        ),
      if (r.channel.id == 'libro_reclamaciones' && r.entity.complaintBookSearchUrl != null)
        TextButton.icon(
          icon: const Icon(Icons.search),
          label: const Text('Buscar el Libro de Reclamaciones'),
          onPressed: () => openUrl(r.entity.complaintBookSearchUrl!),
        ),
    ]);
  }

  /// Valida obligatorios y límites; si falta algo, deja revisar o continuar.
  Future<bool> _confirmIfInvalid(BuildContext context, ReportAssistantViewModel vm) async {
    final bad = vm.validate();
    if (bad.isEmpty) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Revisa la propuesta'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${bad.length} campo(s) necesitan atención:'),
          const SizedBox(height: 6),
          for (final f in bad.take(8)) Text('• ${f.label}: ${vm.errorFor(f)}'),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Revisar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Continuar igual')),
        ],
      ),
    );
    return ok == true;
  }
}
