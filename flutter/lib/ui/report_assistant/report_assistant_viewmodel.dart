import 'package:flutter/foundation.dart';

import '../../data/models/report_assistant.dart';
import '../../data/models/verification.dart';
import '../../data/repositories/report_assistant_repository.dart';
import '../../data/repositories/verification_repository.dart';
import '../../data/services/api_client.dart';

enum AssistantStep { describe, channels, proposal }

/// Asistente "Reportar o denunciar": situación → canal recomendado → PROPUESTA.
///
/// PRIVACIDAD: los campos `filled_by == ciudadano` (DNI, nombres, teléfono,
/// domicilio, correo) viven solo en memoria del teléfono para copiarlos.
/// Nunca se envían al backend: [ReportAssistantRepository.assist] no los recibe.
class ReportAssistantViewModel extends ChangeNotifier {
  ReportAssistantViewModel(this._repo, this._verification, {required this.workId, this.workName});

  final ReportAssistantRepository _repo;
  final VerificationRepository _verification;
  final String workId;
  final String? workName;

  static const maxDescription = 2000;

  AssistantStep step = AssistantStep.describe;

  // --- paso 1
  ReportChannelsCatalog? catalog;
  final Set<String> situations = {};
  String description = '';
  List<Evidence> evidences = [];
  final Set<String> selectedEvidenceIds = {};
  bool loadingCatalog = false;

  // --- consulta
  bool loading = false;
  String? error;
  AssistantResult? result;

  // --- PROPUESTA (estado local)
  final Map<String, String?> values = {};
  final Set<String> verified = {};
  bool edited = false;
  bool showValidation = false;

  /// Datos personales escritos por el usuario, por clave (se conservan al cambiar de canal).
  final Map<String, String> _citizen = {};
  bool _disposed = false;

  Future<void> init() async {
    loadingCatalog = true;
    _notify();
    try {
      catalog = await _repo.channels();
    } catch (_) {}
    try {
      evidences = (await _verification.myEvidence()).where((e) => e.workId == workId).toList();
    } catch (_) {}
    loadingCatalog = false;
    _notify();
  }

  void toggleSituation(String code) {
    situations.contains(code) ? situations.remove(code) : situations.add(code);
    _notify();
  }

  void setDescription(String v) =>
      description = v.length > maxDescription ? v.substring(0, maxDescription) : v;

  void toggleEvidence(String id) {
    selectedEvidenceIds.contains(id) ? selectedEvidenceIds.remove(id) : selectedEvidenceIds.add(id);
    _notify();
  }

  /// Paso 2: primera consulta (channel_id null) → recomendaciones.
  Future<void> analyze() async {
    if (await _fetch(null)) {
      step = AssistantStep.channels;
      _notify();
    }
  }

  /// Elegir canal. Si es otro, se vuelve a consultar (los campos cambian).
  Future<void> chooseChannel(String channelId) async {
    if (result?.channel.id == channelId || await _fetch(channelId)) {
      step = AssistantStep.proposal;
      _notify();
    }
  }

  void backTo(AssistantStep s) {
    step = s;
    error = null;
    _notify();
  }

  Future<bool> _fetch(String? channelId) async {
    loading = true;
    error = null;
    _notify();
    try {
      final r = await _repo.assist(
        workId,
        channelId: channelId,
        situations: situations.toList()..sort(),
        description: description,
        evidenceIds: selectedEvidenceIds.toList(),
      );
      _apply(r);
      return true;
    } on ApiException catch (e) {
      error = e.statusCode == 0
          ? 'No pudimos conectarnos. Revisa tu conexión e inténtalo de nuevo.'
          : e.message;
      return false;
    } catch (_) {
      error = 'No pudimos preparar la propuesta. Inténtalo de nuevo.';
      return false;
    } finally {
      loading = false;
      _notify();
    }
  }

  void _apply(AssistantResult r) {
    result = r;
    values.clear();
    verified.clear();
    edited = false;
    showValidation = false;
    for (final f in r.fields) {
      values[f.key] = switch (f.inputType) {
        FieldInputType.choice => f.suggestedOption?.value,
        _ when f.filledBy == FilledBy.ciudadano => _citizen[f.key],
        _ => f.value,
      };
      // Un dato personal ya escrito en otro canal cuenta como editado.
      if (f.filledBy == FilledBy.ciudadano && _citizen.containsKey(f.key)) edited = true;
    }
  }

  // ------------------------------------------------------------ recomendaciones

  List<ChannelRecommendation> get recommendations => result?.recommendations ?? const [];

  /// Canales en el orden a mostrar: recomendados arriba.
  List<ReportChannel> get orderedChannels {
    final all = catalog?.channels ?? const <ReportChannel>[];
    final rec = {for (final r in recommendations) r.channelId: r};
    final list = [...all];
    // Si el catálogo no cargó, se arman con las recomendaciones.
    if (list.isEmpty) {
      list.addAll(recommendations.map((r) => ReportChannel(id: r.channelId, name: r.shortName, shortName: r.shortName, icon: 'shield')));
    }
    int rank(ReportChannel c) => rec[c.id]?.recommended == true ? 0 : 1;
    final order = {for (var i = 0; i < recommendations.length; i++) recommendations[i].channelId: i};
    list.sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      return r != 0 ? r : (order[a.id] ?? 99).compareTo(order[b.id] ?? 99);
    });
    return list;
  }

  ChannelRecommendation? recommendationFor(String channelId) {
    for (final r in recommendations) {
      if (r.channelId == channelId) return r;
    }
    return null;
  }

  // ------------------------------------------------------------ PROPUESTA

  List<AssistantField> get fields => result?.fields ?? const [];

  void setValue(String key, String? v) {
    values[key] = v;
    verified.add(key);
    edited = true;
    final f = _field(key);
    if (f?.filledBy == FilledBy.ciudadano) {
      if (v == null || v.isEmpty) {
        _citizen.remove(key);
      } else {
        _citizen[key] = v;
      }
    }
    _notify();
  }

  void confirmField(String key) {
    verified.add(key);
    _notify();
  }

  AssistantField? _field(String key) {
    for (final f in fields) {
      if (f.key == key) return f;
    }
    return null;
  }

  /// Propuesta aún sin revisar (fondo ámbar).
  bool needsCheck(AssistantField f) => f.isProposal && !verified.contains(f.key);

  List<Evidence> get selectedEvidences =>
      evidences.where((e) => selectedEvidenceIds.contains(e.id)).toList();

  /// Texto mostrado / copiado de un campo.
  String? displayValue(AssistantField f) {
    final v = values[f.key];
    switch (f.inputType) {
      case FieldInputType.choice:
        for (final o in f.options) {
          if (o.value == v) return o.label;
        }
        return null;
      case FieldInputType.file:
        return f.value;
      default:
        return (v == null || v.trim().isEmpty) ? null : v;
    }
  }

  /// Error de validación del campo (o null).
  String? errorFor(AssistantField f) {
    final v = displayValue(f);
    final empty = v == null || v.trim().isEmpty;
    final missing = result?.missingRequired.contains(f.key) ?? false;
    if (empty) {
      if (f.inputType == FieldInputType.file) return null; // se adjuntan en el formulario oficial
      if (f.requirement == FieldRequirement.obligatorio && (showValidation || missing)) {
        return 'Obligatorio';
      }
      return null;
    }
    final len = v.trim().length;
    if (f.minChars != null && len < f.minChars!) return 'Mínimo ${f.minChars} caracteres ($len)';
    if (f.maxChars != null && len > f.maxChars!) return 'Máximo ${f.maxChars} caracteres ($len)';
    if (f.inputType == FieldInputType.email && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v.trim())) {
      return 'Correo no válido';
    }
    if (f.inputType == FieldInputType.phone && v.replaceAll(RegExp(r'\D'), '').length < 6) {
      return 'Teléfono no válido';
    }
    return null;
  }

  /// Valida todo; devuelve los campos con error.
  List<AssistantField> validate() {
    showValidation = true;
    _notify();
    return [for (final f in fields) if (errorFor(f) != null) f];
  }

  /// Bloque "PROPUESTA" con los valores ACTUALES (mismo formato que proposal.copy_text).
  String fullCopyText() {
    final r = result;
    if (r == null) return '';
    if (!edited && r.proposal.copyText != null) return r.proposal.copyText!;
    final lines = <String>[
      'PROPUESTA (verificar antes de presentar)',
      'Canal: ${r.channel.name}',
      if (r.channel.finalUrl != null) 'Formulario oficial: ${r.channel.finalUrl}',
      if (r.entity.gobPeUrl != null) 'Entidad en gob.pe: ${r.entity.gobPeUrl}',
      '',
    ];
    var i = 0;
    for (final f in r.fields) {
      i++;
      final tag = f.requirement.name;
      final v = displayValue(f);
      switch (f.inputType) {
        case FieldInputType.choice:
          final opts = f.options.map((o) => o.label).join(' / ');
          lines.add('$i. ${f.label} ($tag): ${v ?? '[elige]'}   [opciones: $opts]');
        case FieldInputType.file:
          lines.add('$i. ${f.label} ($tag): ${v ?? '[adjuntar]'}');
        default:
          lines.add('$i. ${f.label} ($tag): ${v ?? '[completar]'}');
      }
    }
    return lines.join('\n');
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
