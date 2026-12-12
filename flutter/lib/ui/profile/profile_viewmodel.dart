import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../config/app_config.dart';
import '../../data/models/subscription.dart';
import '../../data/models/verification.dart';
import '../../data/models/work.dart';
import '../../data/repositories/subscription_repository.dart';
import '../../data/repositories/verification_repository.dart';
import '../../data/repositories/work_repository.dart';

class ProfileViewModel extends ChangeNotifier {
  ProfileViewModel(this._subs, this._works, this._verification) {
    _sub = _subs.changes.listen((_) => load());
  }

  final SubscriptionRepository _subs;
  final WorkRepository _works;
  final VerificationRepository _verification;
  late final StreamSubscription<void> _sub;

  List<Work> followed = [];
  List<Evidence> myEvidence = [];
  Map<String, String> _workNames = {};
  bool loading = false;
  String? error;

  String get displayName => 'Ciudadano (demo)';
  String get dataMode => AppConfig.useMock ? 'Datos de ejemplo (sin backend)' : 'API: ${AppConfig.apiBaseUrl}';

  String workName(String id) => _workNames[id] ?? 'Obra $id';

  Future<void> load() async {
    loading = followed.isEmpty && myEvidence.isEmpty;
    error = null;
    notifyListeners();
    try {
      final r = await Future.wait([_subs.fetch(), _works.getWorks(), _verification.myEvidence()]);
      final ids = (r[0] as Subscription).workIds;
      final all = r[1] as List<Work>;
      _workNames = {for (final w in all) w.id: w.name};
      followed = all.where((w) => ids.contains(w.id)).toList();
      myEvidence = r[2] as List<Evidence>;
    } catch (_) {
      error = 'No pudimos cargar tu perfil.';
    }
    loading = false;
    notifyListeners();
  }

  Future<void> unfollow(String workId) => _subs.setFollowing(workId, false);

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}
