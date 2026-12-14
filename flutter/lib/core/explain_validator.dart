import 'dart:convert';

import '../data/models/explain.dart';

class ExplainValidationResult {
  const ExplainValidationResult.ok(Explanation this.explanation) : reason = null;
  const ExplainValidationResult.rejected(String this.reason) : explanation = null;

  final Explanation? explanation;
  final String? reason;

  bool get isValid => explanation != null;
}

/// Valida la salida del modelo local con las mismas reglas que el servidor
/// (`validation` de explain-context):
/// 1. JSON con summary no vacío; recorta summary/key_points/what_you_can_do.
/// 2. Texto normalizado (minúsculas, sin tildes): ningún forbidden_term al
///    inicio de una palabra.
/// 3. Todo año 1990–2099 debe estar en allowed_years.
/// 4. Todo número seguido de "%" debe estar a ±tolerancia de un allowed_percentage.
class ExplainValidator {
  const ExplainValidator();

  ExplainValidationResult validate(String raw, ExplainValidation rules) {
    // 1. JSON (el modelo puede envolverlo en ```json ... ```).
    final start = raw.indexOf('{');
    final end = raw.lastIndexOf('}');
    if (start < 0 || end <= start) return const ExplainValidationResult.rejected('sin JSON');
    Map<String, dynamic> j;
    try {
      final decoded = jsonDecode(raw.substring(start, end + 1));
      if (decoded is! Map) return const ExplainValidationResult.rejected('JSON no es un objeto');
      j = Map<String, dynamic>.from(decoded);
    } catch (_) {
      return const ExplainValidationResult.rejected('JSON inválido');
    }
    if (j['key_points'] is! List || j['missing_data'] is! List || j['what_you_can_do'] is! List) {
      return const ExplainValidationResult.rejected('faltan campos');
    }
    final parsed = Explanation.fromJson(j);
    final summary = parsed.summary.trim();
    if (summary.isEmpty) return const ExplainValidationResult.rejected('summary vacío');

    final e = Explanation(
      summary: summary.length > rules.maxSummaryChars
          ? summary.substring(0, rules.maxSummaryChars)
          : summary,
      keyPoints: parsed.keyPoints.take(rules.maxKeyPoints).toList(),
      missingData: parsed.missingData,
      whatYouCanDo: parsed.whatYouCanDo.take(rules.maxActions).toList(),
    );

    final text = normalize([e.summary, ...e.keyPoints, ...e.missingData, ...e.whatYouCanDo].join('\n'));

    // 2. Términos prohibidos al inicio de palabra.
    for (final term in rules.forbiddenTerms) {
      final t = normalize(term);
      if (t.isEmpty) continue;
      if (RegExp('(^|[^a-z0-9])${RegExp.escape(t)}').hasMatch(text)) {
        return ExplainValidationResult.rejected('término prohibido: $t');
      }
    }

    // 3. Años.
    for (final m in RegExp(r'(?<!\d)(\d{4})(?!\d)').allMatches(text)) {
      final y = int.parse(m.group(1)!);
      if (y >= 1990 && y <= 2099 && !rules.allowedYears.contains(y)) {
        return ExplainValidationResult.rejected('año no permitido: $y');
      }
    }

    // 4. Porcentajes.
    for (final m in RegExp(r'(\d+(?:[.,]\d+)?)\s*%').allMatches(text)) {
      final v = double.parse(m.group(1)!.replaceAll(',', '.'));
      final ok = rules.allowedPercentages.any((p) => (p - v).abs() <= rules.percentageTolerance);
      if (!ok) return ExplainValidationResult.rejected('porcentaje no permitido: $v');
    }

    return ExplainValidationResult.ok(e);
  }

  static String normalize(String s) {
    const from = 'áàäâãéèëêíìïîóòöôõúùüûñç';
    const to = 'aaaaaeeeeiiiiooooouuuunc';
    final lower = s.toLowerCase();
    final b = StringBuffer();
    for (final ch in lower.split('')) {
      final i = from.indexOf(ch);
      b.write(i >= 0 ? to[i] : ch);
    }
    return b.toString();
  }
}
