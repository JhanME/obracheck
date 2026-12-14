import '../../config/app_config.dart';
import '../../core/explain_validator.dart';
import '../models/explain.dart';
import '../repositories/explain_repository.dart';
import 'connectivity_service.dart';
import 'explain_cache.dart';
import 'local_llm_service.dart';

class ExplainResult {
  const ExplainResult({
    required this.origin,
    required this.explanation,
    this.sources = const [],
    this.note,
  });

  final ExplainOrigin origin;
  final Explanation explanation;
  final List<ExplainSource> sources;

  /// Detalle para quien desarrolla (p. ej. por qué no se usó la IA).
  final String? note;
}

/// No hay explicación posible: sin red y sin caché de esa obra.
class ExplainUnavailable implements Exception {
  const ExplainUnavailable();
  static const message = 'Abre esta obra una vez con internet para poder explicarla sin conexión.';
}

/// Cadena "Explícame esta obra": servidor → IA en el teléfono → plantilla.
/// Cada paso se intenta solo si el anterior no dio resultado, y la decisión
/// se toma en cada consulta (según /health y la respuesta), nada fijo.
class ExplainService {
  ExplainService(this._repo, this._cache, this._llm, this._net,
      {this.validator = const ExplainValidator(), Duration? serverTimeout})
      : serverTimeout = serverTimeout ?? AppConfig.explainServerTimeout;

  final ExplainRepository _repo;
  final ExplainCache _cache;
  final LocalLlmService _llm;
  final ConnectivityService _net;
  final ExplainValidator validator;
  final Duration serverTimeout;

  LocalLlmService get localLlm => _llm;

  Future<ExplainResult> explain(String workId) async {
    var ctx = await _cache.get(workId);
    ServerExplain? serverTemplate;

    if (await _net.isOnline()) {
      HealthInfo? health;
      try {
        health = await _repo.health();
      } catch (_) {}

      // Contexto fresco: reemplaza la caché (cambio de context_hash).
      try {
        ctx = await _repo.getContext(workId);
        await _cache.put(ctx);
      } catch (_) {
        // Sin contexto nuevo: invalida el de caché si cambió la versión del prompt.
        final pv = health?.explainPromptVersion;
        if (ctx != null && pv != null && ctx.promptVersion != pv) {
          await _cache.remove(workId);
          ctx = null;
        }
      }

      // 1. Servidor.
      if (health?.serverExplains ?? false) {
        try {
          final r = await _repo.explain(workId, timeout: serverTimeout);
          if (r.fromServerAi && r.explanation.summary.trim().isNotEmpty) {
            return ExplainResult(
                origin: ExplainOrigin.server, explanation: r.explanation, sources: ctx?.sources ?? const []);
          }
          serverTemplate = r;
        } catch (_) {}
      }
    }

    // 2. IA en el teléfono (máximo 1 reintento), con validación local.
    String? note;
    if (ctx != null && ctx.prompt.isNotEmpty) {
      await _llm.refresh();
      if (_llm.state.value.phase == LocalLlmPhase.ready) {
        for (var attempt = 0; attempt < 2; attempt++) {
          try {
            final out = await _llm.generate(ctx.prompt);
            final v = validator.validate(out, ctx.validation);
            if (v.isValid) {
              return ExplainResult(origin: ExplainOrigin.device, explanation: v.explanation!, sources: ctx.sources);
            }
            note = 'Salida local rechazada: ${v.reason}';
          } catch (e) {
            note = 'IA local falló: $e';
          }
        }
      }
    }

    // 3. Plantilla.
    if (ctx != null && ctx.template.summary.trim().isNotEmpty) {
      return ExplainResult(
          origin: ExplainOrigin.template, explanation: ctx.template, sources: ctx.sources, note: note);
    }
    if (serverTemplate != null && serverTemplate.explanation.summary.trim().isNotEmpty) {
      return ExplainResult(origin: ExplainOrigin.template, explanation: serverTemplate.explanation, note: note);
    }
    throw const ExplainUnavailable();
  }

  /// Guarda explain-context para usarlo sin conexión. [wifiOnly] para lotes
  /// grandes (obras cercanas).
  Future<void> prefetch(Iterable<String> workIds, {bool wifiOnly = false}) async {
    if (!await _net.isOnline()) return;
    if (wifiOnly && !await _net.isWifi()) return;
    for (final id in workIds) {
      try {
        final cached = await _cache.get(id);
        final fresh = await _repo.getContext(id);
        if (cached?.contextHash != fresh.contextHash || cached?.promptVersion != fresh.promptVersion) {
          await _cache.put(fresh);
        }
      } catch (_) {}
    }
  }
}
