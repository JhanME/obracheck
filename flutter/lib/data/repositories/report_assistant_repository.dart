import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models/report_assistant.dart';
import '../services/api_client.dart';

abstract class ReportAssistantRepository {
  /// `GET /catalogs/report-channels` (en caché).
  Future<ReportChannelsCatalog> channels();

  /// `POST /works/{id}/report-assistant`. Tarda 8–15 s.
  /// PRIVACIDAD: nunca recibe datos personales; solo canal, situaciones,
  /// relato (sin datos personales) y evidencias.
  Future<AssistantResult> assist(
    String workId, {
    String? channelId,
    List<String> situations = const [],
    String? description,
    List<String> evidenceIds = const [],
  });
}

class ApiReportAssistantRepository implements ReportAssistantRepository {
  ApiReportAssistantRepository(this._api);
  final ApiClient _api;
  ReportChannelsCatalog? _catalog;

  static const _timeout = Duration(seconds: 45);

  Future<File> _cacheFile() async =>
      File('${(await getApplicationSupportDirectory()).path}/report_channels.json');

  @override
  Future<ReportChannelsCatalog> channels() async {
    final cached = _catalog;
    if (cached != null) return cached;
    try {
      final raw = Map<String, dynamic>.from(await _api.get('/catalogs/report-channels') as Map);
      _catalog = ReportChannelsCatalog.fromJson(raw);
      try {
        await (await _cacheFile()).writeAsString(jsonEncode(raw));
      } catch (_) {}
      return _catalog!;
    } catch (e) {
      // Sin red: catálogo guardado de una visita anterior.
      try {
        final f = await _cacheFile();
        if (await f.exists()) {
          return _catalog = ReportChannelsCatalog.fromJson(
              Map<String, dynamic>.from(jsonDecode(await f.readAsString()) as Map));
        }
      } catch (_) {}
      rethrow;
    }
  }

  @override
  Future<AssistantResult> assist(
    String workId, {
    String? channelId,
    List<String> situations = const [],
    String? description,
    List<String> evidenceIds = const [],
  }) async {
    final d = description?.trim();
    final res = await _api.post(
      '/works/$workId/report-assistant',
      {
        'channel_id': channelId,
        'situations': situations,
        if (d != null && d.isNotEmpty) 'description': d,
        'evidence_ids': evidenceIds,
      },
      _timeout,
    );
    return AssistantResult.fromJson(Map<String, dynamic>.from(res as Map));
  }
}
