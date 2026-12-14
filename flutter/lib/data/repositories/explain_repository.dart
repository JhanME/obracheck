import '../models/explain.dart';
import '../services/api_client.dart';

abstract class ExplainRepository {
  Future<HealthInfo> health();
  Future<ExplainContext> getContext(String workId);
  Future<ServerExplain> explain(String workId, {Duration? timeout});
}

class ApiExplainRepository implements ExplainRepository {
  ApiExplainRepository(this._api);
  final ApiClient _api;

  @override
  Future<HealthInfo> health() async => HealthInfo.fromJson(
      Map<String, dynamic>.from(await _api.get('/health', timeout: const Duration(seconds: 6)) as Map));

  @override
  Future<ExplainContext> getContext(String workId) async => ExplainContext.fromJson(
      Map<String, dynamic>.from(await _api.get('/works/$workId/explain-context') as Map));

  @override
  Future<ServerExplain> explain(String workId, {Duration? timeout}) async => ServerExplain.fromJson(
      Map<String, dynamic>.from(await _api.post('/works/$workId/explain', null, timeout) as Map));
}
