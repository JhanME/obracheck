import '../../core/json.dart';

/// Explicación en lenguaje sencillo (mismo esquema en servidor, teléfono y plantilla).
class Explanation {
  const Explanation({
    required this.summary,
    this.keyPoints = const [],
    this.missingData = const [],
    this.whatYouCanDo = const [],
  });

  final String summary;
  final List<String> keyPoints;
  final List<String> missingData;
  final List<String> whatYouCanDo;

  factory Explanation.fromJson(Map<String, dynamic> j) => Explanation(
        summary: asString(j['summary']) ?? '',
        keyPoints: asStringList(j['key_points']),
        missingData: asStringList(j['missing_data']),
        whatYouCanDo: asStringList(j['what_you_can_do']),
      );

  Map<String, dynamic> toJson() => {
        'summary': summary,
        'key_points': keyPoints,
        'missing_data': missingData,
        'what_you_can_do': whatYouCanDo,
      };
}

/// Reglas para validar una salida generada en el teléfono (idénticas al servidor).
class ExplainValidation {
  const ExplainValidation({
    this.forbiddenTerms = const [],
    this.allowedYears = const [],
    this.allowedPercentages = const [],
    this.percentageTolerance = 1.0,
    this.maxSummaryChars = 600,
    this.maxKeyPoints = 5,
    this.maxActions = 3,
  });

  final List<String> forbiddenTerms;
  final List<int> allowedYears;
  final List<double> allowedPercentages;
  final double percentageTolerance;
  final int maxSummaryChars;
  final int maxKeyPoints;
  final int maxActions;

  factory ExplainValidation.fromJson(Map<String, dynamic> j) => ExplainValidation(
        forbiddenTerms: asStringList(j['forbidden_terms']),
        allowedYears: (j['allowed_years'] is List ? j['allowed_years'] as List : const [])
            .map(asInt)
            .whereType<int>()
            .toList(),
        allowedPercentages:
            (j['allowed_percentages'] is List ? j['allowed_percentages'] as List : const [])
                .map(asDouble)
                .whereType<double>()
                .toList(),
        percentageTolerance: asDouble(j['percentage_tolerance']) ?? 1.0,
        maxSummaryChars: asInt(j['max_summary_chars']) ?? 600,
        maxKeyPoints: asInt(j['max_key_points']) ?? 5,
        maxActions: asInt(j['max_actions']) ?? 3,
      );
}

class ExplainSource {
  const ExplainSource(this.id, this.institution);
  final String id;
  final String institution;
}

/// `GET /works/{id}/explain-context`. Se guarda tal cual en la caché local.
class ExplainContext {
  const ExplainContext({
    required this.workId,
    required this.promptVersion,
    required this.contextHash,
    required this.prompt,
    required this.validation,
    required this.template,
    this.sources = const [],
    required this.raw,
  });

  final String workId;
  final String promptVersion;
  final String contextHash;

  /// Se pasa TAL CUAL al modelo local.
  final String prompt;
  final ExplainValidation validation;
  final Explanation template;
  final List<ExplainSource> sources;

  /// JSON original (para la caché).
  final Map<String, dynamic> raw;

  factory ExplainContext.fromJson(Map<String, dynamic> j) {
    final ctx = j['context'];
    final fuentes = ctx is Map && ctx['fuentes'] is List ? ctx['fuentes'] as List : const [];
    return ExplainContext(
      workId: j['work_id']?.toString() ?? '',
      promptVersion: asString(j['prompt_version']) ?? '',
      contextHash: asString(j['context_hash']) ?? '',
      prompt: j['prompt']?.toString() ?? '',
      validation: j['validation'] is Map
          ? ExplainValidation.fromJson(Map<String, dynamic>.from(j['validation'] as Map))
          : const ExplainValidation(),
      template: j['template'] is Map
          ? Explanation.fromJson(Map<String, dynamic>.from(j['template'] as Map))
          : const Explanation(summary: ''),
      sources: fuentes
          .whereType<Map>()
          .map((f) => ExplainSource(
              f['id']?.toString() ?? '', asString(f['institucion']) ?? asString(f['institution']) ?? ''))
          .toList(),
      raw: j,
    );
  }
}

/// `POST /works/{id}/explain`
class ServerExplain {
  const ServerExplain({
    required this.engine,
    required this.explanation,
    this.fallbackReason,
    this.modelVersion,
    this.contextHash,
  });

  /// "server" | "template"
  final String engine;
  final Explanation explanation;
  final String? fallbackReason;
  final String? modelVersion;
  final String? contextHash;

  bool get fromServerAi => engine == 'server';

  factory ServerExplain.fromJson(Map<String, dynamic> j) => ServerExplain(
        engine: asString(j['engine']) ?? 'template',
        explanation: j['explanation'] is Map
            ? Explanation.fromJson(Map<String, dynamic>.from(j['explanation'] as Map))
            : const Explanation(summary: ''),
        fallbackReason: asString(j['fallback_reason']),
        modelVersion: asString(j['model_version']),
        contextHash: asString(j['context_hash']),
      );
}

/// Lo que importa de `GET /health` para la explicación.
class HealthInfo {
  const HealthInfo({this.explainEngine, this.explainPromptVersion, this.gemmaAvailable});
  final String? explainEngine;
  final String? explainPromptVersion;
  final bool? gemmaAvailable;

  bool get serverExplains => explainEngine == 'server';

  factory HealthInfo.fromJson(Map<String, dynamic> j) => HealthInfo(
        explainEngine: asString(j['explain_engine']),
        explainPromptVersion: asString(j['explain_prompt_version']),
        gemmaAvailable: j['gemma_available'] is bool ? j['gemma_available'] as bool : null,
      );
}

/// De dónde salió la explicación mostrada (etiqueta obligatoria).
enum ExplainOrigin {
  server('Generado por IA en el servidor'),
  device('Generado por IA en tu teléfono (sin conexión)'),
  template('Resumen automático de datos oficiales');

  const ExplainOrigin(this.label);
  final String label;
}
