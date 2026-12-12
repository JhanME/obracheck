import 'package:flutter/material.dart';

import '../../core/catalogs.dart';
import '../../data/models/verification.dart';
import '../../data/models/work.dart';
import '../report/report_view.dart';
import '../shared/widgets.dart';
import '../work_detail/work_detail_view.dart';

class AnalysisResultPanel extends StatelessWidget {
  const AnalysisResultPanel({
    super.key,
    required this.analysis,
    required this.work,
    required this.onMoreEvidence,
    required this.onNewVerification,
  });

  final Analysis analysis;
  final Work work;
  final VoidCallback onMoreEvidence;
  final VoidCallback onNewVerification;

  @override
  Widget build(BuildContext context) {
    final a = analysis;
    final (icon, color) = switch (a.result) {
      AnalysisResult.compatible => (Icons.verified, const Color(0xFF2E7D32)),
      AnalysisResult.possibleInconsistency => (Icons.report_problem, const Color(0xFFE65100)),
      _ => (Icons.help_outline, const Color(0xFF616161)),
    };
    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        if (a.simulated)
          NoticeBanner(
            'Resultado SIMULADO para la demo: no proviene de Gemma.',
            icon: Icons.science_outlined,
            color: Colors.amber.shade800,
          ),
        Container(
          margin: const EdgeInsets.all(16),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(children: [
            Icon(icon, size: 56, color: color),
            const SizedBox(height: 8),
            Text(a.result?.label ?? 'Resultado',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(color: color)),
            const SizedBox(height: 8),
            Text(work.name, textAlign: TextAlign.center),
          ]),
        ),
        if (a.summary != null)
          SectionCard(title: 'Explicación', icon: Icons.lightbulb_outline, children: [Text(a.summary!)]),
        if (a.findings.isNotEmpty)
          SectionCard(title: 'Evidencias consideradas', icon: Icons.fact_check_outlined, children: [
            for (final f in a.findings)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.check, size: 20),
                title: Text(f.claim),
                subtitle: Text('Fuente: ${f.sourceIds.join(', ')}'),
              ),
          ]),
        if (a.limitations.isNotEmpty)
          SectionCard(title: 'Limitaciones', icon: Icons.info_outline, children: [BulletList(a.limitations)]),
        if (a.documentedCauses.isNotEmpty)
          SectionCard(title: 'Causas documentadas', icon: Icons.description_outlined,
              children: [BulletList(a.documentedCauses)]),
        if (a.possibleImpacts.isNotEmpty)
          SectionCard(title: 'Posibles consecuencias', icon: Icons.people_outline,
              children: [BulletList(a.possibleImpacts)]),
        if (a.suggestedActions.isNotEmpty)
          SectionCard(title: '¿Qué puedes hacer?', icon: Icons.directions_walk,
              children: [BulletList(a.suggestedActions)]),
        if (a.observationsUsed.isNotEmpty)
          SectionCard(title: 'Tus observaciones', icon: Icons.visibility, children: [
            BulletList(a.observationsUsed.map(Observations.label).toList()),
          ]),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            'Este resultado no afirma irregularidades ni evalúa la calidad estructural. '
            'Es un contraste entre tu evidencia y la información oficial disponible.',
            style: TextStyle(fontSize: 12),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (a.result == AnalysisResult.possibleInconsistency)
              FilledButton.icon(
                icon: const Icon(Icons.edit_document),
                label: const Text('Preparar reporte'),
                onPressed: () => Navigator.push(
                    context,
                    ReportView.route(
                        workId: work.id,
                        analysisId: a.id,
                        evidenceIds: [if (a.evidenceId != null) a.evidenceId!])),
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.add_a_photo),
              label: const Text('Aportar más evidencia'),
              onPressed: onMoreEvidence,
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.article_outlined),
              label: const Text('Ver ficha de la obra'),
              onPressed: () => Navigator.push(context, WorkDetailView.route(work.id)),
            ),
            TextButton(onPressed: onNewVerification, child: const Text('Verificar otra obra')),
          ]),
        ),
      ],
    );
  }
}
