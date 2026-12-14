import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models/explain.dart';

/// Caché local de `explain-context` por obra, para explicar sin conexión.
abstract class ExplainCache {
  Future<ExplainContext?> get(String workId);
  Future<void> put(ExplainContext ctx);
  Future<void> remove(String workId);
}

/// Un archivo JSON por obra en el directorio de soporte de la app.
class FileExplainCache implements ExplainCache {
  FileExplainCache({Directory? dir}) : _dir = dir; // ignore: prefer_initializing_formals
  Directory? _dir;

  Future<Directory> _root() async {
    final d = _dir ??= Directory('${(await getApplicationSupportDirectory()).path}/explain_cache');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<File> _file(String workId) async {
    final safe = workId.replaceAll(RegExp(r'[^A-Za-z0-9_\-]'), '_');
    return File('${(await _root()).path}/$safe.json');
  }

  @override
  Future<ExplainContext?> get(String workId) async {
    try {
      final f = await _file(workId);
      if (!await f.exists()) return null;
      return ExplainContext.fromJson(Map<String, dynamic>.from(jsonDecode(await f.readAsString()) as Map));
    } catch (_) {
      return null; // caché corrupta = sin caché
    }
  }

  @override
  Future<void> put(ExplainContext ctx) async {
    try {
      await (await _file(ctx.workId)).writeAsString(jsonEncode(ctx.raw));
    } catch (_) {}
  }

  @override
  Future<void> remove(String workId) async {
    try {
      final f = await _file(workId);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}

class MemoryExplainCache implements ExplainCache {
  final items = <String, ExplainContext>{};

  @override
  Future<ExplainContext?> get(String workId) async => items[workId];

  @override
  Future<void> put(ExplainContext ctx) async => items[ctx.workId] = ctx;

  @override
  Future<void> remove(String workId) async => items.remove(workId);
}
