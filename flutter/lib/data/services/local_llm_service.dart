import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_edge_ai_litertlm/flutter_edge_ai_litertlm.dart';

enum LocalLlmPhase { unsupported, notInstalled, downloading, ready, failed }

class LocalLlmState {
  const LocalLlmState(this.phase, {this.progress = 0, this.message});
  final LocalLlmPhase phase;
  final int progress;
  final String? message;
}

/// Modelo de IA en el teléfono (para explicar sin conexión).
/// Si el equipo no lo soporta o falla, la app usa la plantilla.
abstract class LocalLlmService {
  ValueListenable<LocalLlmState> get state;

  /// Tamaño aproximado de la descarga, para pedir confirmación.
  int get downloadBytes;

  Future<void> refresh();
  Future<void> download();

  /// Genera una respuesta con temperatura baja. Lanza si falla.
  Future<String> generate(String prompt);
}

/// Gemma 4 E2B (.litertlm) con flutter_edge_ai (sucesor de flutter_gemma).
class EdgeAiLocalLlm implements LocalLlmService {
  final _state = ValueNotifier(const LocalLlmState(LocalLlmPhase.notInstalled));
  bool _initialized = false;

  static final _variant = LiteRtLmModels.gemma4E2bIt.generic;

  @override
  ValueListenable<LocalLlmState> get state => _state;

  @override
  int get downloadBytes => _variant.file.sizeBytes;

  /// LiteRT-LM: Android arm64 con API 30+ (minSdk de la app) e iOS.
  bool get _platformSupported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  Future<bool> _init() async {
    if (_initialized) return true;
    if (!_platformSupported) {
      _state.value = const LocalLlmState(LocalLlmPhase.unsupported,
          message: 'Este dispositivo no puede ejecutar la IA localmente.');
      return false;
    }
    try {
      await FlutterEdgeAi.initialize(inferenceEngines: const [LiteRtLmEngine()]);
      _initialized = true;
      return true;
    } catch (e) {
      _state.value = LocalLlmState(LocalLlmPhase.unsupported, message: 'IA local no disponible ($e).');
      return false;
    }
  }

  String get _fileName => _variant.file.installFilename;

  @override
  Future<void> refresh() async {
    if (_state.value.phase == LocalLlmPhase.downloading) return;
    if (!await _init()) return;
    try {
      final installed = await FlutterEdgeAi.isModelInstalled(_fileName);
      _state.value = LocalLlmState(installed ? LocalLlmPhase.ready : LocalLlmPhase.notInstalled);
    } catch (_) {
      _state.value = const LocalLlmState(LocalLlmPhase.notInstalled);
    }
  }

  @override
  Future<void> download() async {
    if (!await _init()) return;
    _state.value = const LocalLlmState(LocalLlmPhase.downloading);
    try {
      await FlutterEdgeAi.installModelFromCatalog(_variant)
          .withProgress((p) => _state.value = LocalLlmState(LocalLlmPhase.downloading, progress: p))
          .install();
      _state.value = const LocalLlmState(LocalLlmPhase.ready);
    } catch (e) {
      _state.value = LocalLlmState(LocalLlmPhase.failed, message: 'No se pudo descargar el modelo: $e');
    }
  }

  @override
  Future<String> generate(String prompt) async {
    if (_state.value.phase != LocalLlmPhase.ready) throw StateError('modelo no listo');
    // Idempotente: si el archivo ya está instalado no descarga; asegura que
    // sea el modelo activo tras reiniciar la app.
    if (!FlutterEdgeAi.hasActiveModel()) {
      await FlutterEdgeAi.installModelFromCatalog(_variant).install();
    }
    final model = await FlutterEdgeAi.getActiveModel(
      maxTokens: 4096,
      supportImage: false,
      supportAudio: false,
    );
    final chat = await model.openChat(temperature: 0.2, topK: 1, maxOutputTokens: 900);
    try {
      await chat.addQueryChunk(Message.text(text: prompt, isUser: true));
      final reply = StringBuffer();
      await for (final r in chat.generateChatResponseAsync()) {
        if (r is TextResponse) reply.write(r.token);
      }
      return reply.toString();
    } finally {
      await chat.close();
    }
  }
}

/// Sin IA local (modo de ejemplo y pruebas). Se puede programar su salida.
class FakeLocalLlm implements LocalLlmService {
  FakeLocalLlm({LocalLlmPhase phase = LocalLlmPhase.unsupported, this.outputs = const []})
      : _state = ValueNotifier(LocalLlmState(phase));

  final ValueNotifier<LocalLlmState> _state;
  List<String> outputs;
  int calls = 0;

  @override
  ValueListenable<LocalLlmState> get state => _state;

  @override
  int get downloadBytes => 2588147712;

  @override
  Future<void> refresh() async {}

  @override
  Future<void> download() async => _state.value = const LocalLlmState(LocalLlmPhase.ready);

  @override
  Future<String> generate(String prompt) async {
    if (_state.value.phase != LocalLlmPhase.ready) throw StateError('modelo no listo');
    final out = outputs[calls.clamp(0, outputs.length - 1)];
    calls++;
    return out;
  }
}
