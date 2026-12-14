import '../../core/json.dart';

/// Situación que el ciudadano puede marcar ("¿Qué está pasando?").
class ReportSituation {
  const ReportSituation(this.code, this.label);
  final String code;
  final String label;

  factory ReportSituation.fromJson(Map<String, dynamic> j) =>
      ReportSituation(j['code'].toString(), asString(j['label']) ?? j['code'].toString());
}

class WhatsappContact {
  const WhatsappContact(this.name, this.number);
  final String name;
  final String number;

  /// `https://wa.me/51NUMERO?text=TEXTO` (texto recortado a 1500 caracteres).
  Uri link(String text) {
    final digits = number.replaceAll(RegExp(r'\D'), '');
    final t = text.length > 1500 ? text.substring(0, 1500) : text;
    return Uri.parse('https://wa.me/51$digits?text=${Uri.encodeComponent(t)}');
  }

  factory WhatsappContact.fromJson(Map<String, dynamic> j) =>
      WhatsappContact(asString(j['name']) ?? '', j['number']?.toString() ?? '');
}

/// Canal de atención ciudadana (Contraloría, Defensoría, PCM, Libro de Reclamaciones, medios).
class ReportChannel {
  const ReportChannel({
    required this.id,
    required this.name,
    required this.shortName,
    required this.icon,
    this.purpose,
    this.url,
    this.officialUrl,
    this.contact,
    this.identity,
    this.files = const {},
    this.whatsapp = const [],
  });

  final String id;
  final String name;
  final String shortName;

  /// shield | people | bank | book | megaphone
  final String icon;
  final String? purpose;
  final String? url;

  /// Enlace del botón final (solo en la respuesta del asistente).
  final String? officialUrl;
  final String? contact;
  final String? identity;

  /// Reglas de archivos: types, max_total_mb, max_file_mb, min_files, max_files, video.
  final Map<String, dynamic> files;
  final List<WhatsappContact> whatsapp;

  String? get finalUrl => officialUrl ?? url;

  /// Reglas de archivos en una línea legible.
  String? get filesRule {
    if (files.isEmpty) return null;
    final parts = <String>[];
    final types = asStringList(files['types']);
    if (types.isNotEmpty) parts.add(types.join(', '));
    if (files['max_total_mb'] != null) parts.add('máx. ${files['max_total_mb']} MB en total');
    if (files['max_file_mb'] != null) parts.add('hasta ${files['max_file_mb']} MB por archivo');
    final min = asInt(files['min_files']), max = asInt(files['max_files']);
    if (min != null && max != null) {
      parts.add('entre $min y $max archivos');
    } else if (max != null) {
      parts.add('máx. $max archivos');
    }
    if (files['video'] != null) parts.add('video: ${files['video']}');
    return parts.isEmpty ? null : parts.join(' · ');
  }

  factory ReportChannel.fromJson(Map<String, dynamic> j) => ReportChannel(
        id: j['id'].toString(),
        name: asString(j['name']) ?? j['id'].toString(),
        shortName: asString(j['short_name']) ?? asString(j['name']) ?? j['id'].toString(),
        icon: asString(j['icon']) ?? 'shield',
        purpose: asString(j['purpose']),
        url: asString(j['url']),
        officialUrl: asString(j['official_url']),
        contact: asString(j['contact']),
        identity: asString(j['identity']),
        files: j['files'] is Map ? Map<String, dynamic>.from(j['files'] as Map) : const {},
        whatsapp: asList(j['whatsapp'], WhatsappContact.fromJson),
      );
}

/// `GET /catalogs/report-channels`
class ReportChannelsCatalog {
  const ReportChannelsCatalog({required this.channels, required this.situations});
  final List<ReportChannel> channels;
  final List<ReportSituation> situations;

  factory ReportChannelsCatalog.fromJson(Map<String, dynamic> j) => ReportChannelsCatalog(
        channels: asList(j['channels'], ReportChannel.fromJson),
        situations: asList(j['situations'], ReportSituation.fromJson),
      );
}

class ChannelRecommendation {
  const ChannelRecommendation({
    required this.channelId,
    required this.shortName,
    this.score = 0,
    this.recommended = false,
    this.reasons = const [],
  });

  final String channelId;
  final String shortName;
  final double score;
  final bool recommended;
  final List<String> reasons;

  factory ChannelRecommendation.fromJson(Map<String, dynamic> j) => ChannelRecommendation(
        channelId: j['channel_id'].toString(),
        shortName: asString(j['short_name']) ?? j['channel_id'].toString(),
        score: asDouble(j['score']) ?? 0,
        recommended: j['recommended'] == true,
        reasons: asStringList(j['reasons']),
      );
}

enum FieldRequirement {
  obligatorio('Obligatorio'),
  recomendado('Recomendado'),
  condicional('Condicional'),
  opcional('Opcional');

  const FieldRequirement(this.label);
  final String label;

  static FieldRequirement fromCode(String? c) =>
      values.firstWhere((v) => v.name == c, orElse: () => opcional);
}

/// Quién llena el campo. `ciudadano` = datos personales: SOLO en el teléfono.
enum FilledBy {
  obra('De datos oficiales'),
  ia('Redactado por IA: revísalo'),
  ciudadano('Complétalo tú'),
  evidencia('Tus archivos');

  const FilledBy(this.label);
  final String label;

  static FilledBy fromCode(String? c) => values.firstWhere((v) => v.name == c, orElse: () => ciudadano);
}

enum FieldInputType {
  text,
  textarea,
  choice,
  date,
  email,
  phone,
  file;

  static FieldInputType fromCode(String? c) => values.firstWhere((v) => v.name == c, orElse: () => text);
}

class FieldOption {
  const FieldOption(this.value, this.label);
  final String value;
  final String label;

  factory FieldOption.fromJson(Map<String, dynamic> j) =>
      FieldOption(j['value']?.toString() ?? '', asString(j['label']) ?? j['value']?.toString() ?? '');
}

/// Campo de la PROPUESTA.
class AssistantField {
  const AssistantField({
    required this.key,
    required this.label,
    required this.requirement,
    required this.filledBy,
    required this.inputType,
    this.hint,
    this.options = const [],
    this.value,
    this.isProposal = false,
    this.minChars,
    this.maxChars,
  });

  final String key;
  final String label;
  final FieldRequirement requirement;
  final FilledBy filledBy;
  final FieldInputType inputType;
  final String? hint;
  final List<FieldOption> options;

  /// Valor propuesto. En `choice` llega el label de la opción sugerida
  /// (el contrato dice "opción sugerida"; se aceptan value o label).
  final String? value;

  /// status == "propuesta": hay que verificarlo.
  final bool isProposal;
  final int? minChars;
  final int? maxChars;

  /// Opción sugerida en un campo choice (por value o por label).
  FieldOption? get suggestedOption {
    final v = value;
    if (v == null) return null;
    for (final o in options) {
      if (o.value == v || o.label == v) return o;
    }
    return null;
  }

  factory AssistantField.fromJson(Map<String, dynamic> j) => AssistantField(
        key: j['key'].toString(),
        label: asString(j['label']) ?? j['key'].toString(),
        requirement: FieldRequirement.fromCode(asString(j['requirement'])),
        filledBy: FilledBy.fromCode(asString(j['filled_by'])),
        inputType: FieldInputType.fromCode(asString(j['input_type'])),
        hint: asString(j['hint']),
        options: asList(j['options'], FieldOption.fromJson),
        value: j['value']?.toString(),
        isProposal: asString(j['status']) == 'propuesta',
        minChars: asInt(j['min_chars']),
        maxChars: asInt(j['max_chars']),
      );
}

class ReportEntity {
  const ReportEntity({this.name, this.gobPeUrl, this.searchUrl, this.complaintBookSearchUrl});
  final String? name;
  final String? gobPeUrl;
  final String? searchUrl;
  final String? complaintBookSearchUrl;

  String? get pageUrl => gobPeUrl ?? searchUrl;

  factory ReportEntity.fromJson(Map<String, dynamic> j) => ReportEntity(
        name: asString(j['name']),
        gobPeUrl: asString(j['gob_pe_url']),
        searchUrl: asString(j['search_url']),
        complaintBookSearchUrl: asString(j['complaint_book_search_url']),
      );
}

class ReportProposal {
  const ReportProposal({required this.title, this.notice, this.copyText});
  final String title;
  final String? notice;
  final String? copyText;

  factory ReportProposal.fromJson(Map<String, dynamic> j) => ReportProposal(
        title: asString(j['title']) ?? 'PROPUESTA — verifica cada dato antes de presentarlo',
        notice: asString(j['notice']),
        copyText: asString(j['copy_text']),
      );
}

/// `POST /works/{id}/report-assistant`
class AssistantResult {
  const AssistantResult({
    required this.workId,
    required this.channel,
    required this.fields,
    this.detectedSituations = const [],
    this.recommendations = const [],
    this.entity = const ReportEntity(),
    this.proposal = const ReportProposal(title: 'PROPUESTA — verifica cada dato antes de presentarlo'),
    this.missingRequired = const [],
    this.draftEngine,
    this.fallbackReason,
    this.disclaimer,
  });

  final String workId;
  final ReportChannel channel;
  final List<AssistantField> fields;
  final List<String> detectedSituations;
  final List<ChannelRecommendation> recommendations;
  final ReportEntity entity;
  final ReportProposal proposal;
  final List<String> missingRequired;

  /// "server" | "template"
  final String? draftEngine;
  final String? fallbackReason;
  final String? disclaimer;

  bool get isTemplate => draftEngine == 'template';

  factory AssistantResult.fromJson(Map<String, dynamic> j) => AssistantResult(
        workId: j['work_id']?.toString() ?? '',
        channel: ReportChannel.fromJson(Map<String, dynamic>.from(j['channel'] as Map)),
        fields: asList(j['fields'], AssistantField.fromJson),
        detectedSituations: asStringList(j['detected_situations']),
        recommendations: asList(j['recommendations'], ChannelRecommendation.fromJson),
        entity: j['entity'] is Map
            ? ReportEntity.fromJson(Map<String, dynamic>.from(j['entity'] as Map))
            : const ReportEntity(),
        proposal: j['proposal'] is Map
            ? ReportProposal.fromJson(Map<String, dynamic>.from(j['proposal'] as Map))
            : const ReportProposal(title: 'PROPUESTA — verifica cada dato antes de presentarlo'),
        missingRequired: asStringList(j['missing_required']),
        draftEngine: asString(j['draft_engine']),
        fallbackReason: asString(j['fallback_reason']),
        disclaimer: asString(j['disclaimer']),
      );
}
