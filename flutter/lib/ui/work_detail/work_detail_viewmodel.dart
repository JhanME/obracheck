import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/models/work.dart';
import '../../data/models/work_detail.dart';
import '../../data/repositories/subscription_repository.dart';
import '../../data/repositories/work_repository.dart';
import '../../data/services/api_client.dart';

class WorkDetailViewModel extends ChangeNotifier {
  WorkDetailViewModel(this._works, this._subs, this.workId) {
    _sub = _subs.changes.listen((s) {
      following = s.workIds.contains(workId);
      notifyListeners();
    });
  }

  final WorkRepository _works;
  final SubscriptionRepository _subs;
  final String workId;
  late final StreamSubscription<void> _sub;

  WorkDetail? detail;
  bool loading = false;
  String? error;
  bool following = false;
  bool togglingFollow = false;

  Snapshot? get snap => detail?.current;

  /// Spec: preparar reporte "cuando corresponda": atraso, paralización,
  /// plazo vencido o informes de control.
  bool get canReport {
    final d = detail;
    if (d == null) return false;
    final s = d.current;
    final late = s?.physicalActual != null &&
        s?.physicalPlanned != null &&
        s!.physicalActual! < s.physicalPlanned! - 10;
    final expired = s?.endDate != null &&
        DateTime.now().isAfter(s!.endDate!) &&
        d.work.status != WorkStatus.culminada;
    return late || expired || d.work.status == WorkStatus.paralizada || d.controlReports.isNotEmpty;
  }

  Future<void> load() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      detail = await _works.getWorkDetail(workId);
      following = detail!.isFollowing ?? (await _subs.fetch()).workIds.contains(workId);
    } on ApiException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'No pudimos cargar la ficha de la obra.';
    }
    loading = false;
    notifyListeners();
  }

  /// Devuelve un mensaje para mostrar al usuario.
  Future<String> toggleFollow() async {
    togglingFollow = true;
    notifyListeners();
    try {
      final s = await _subs.setFollowing(workId, !following);
      following = s.workIds.contains(workId);
      return following
          ? 'Ahora sigues esta obra. Te avisaremos de cambios.'
          : 'Dejaste de seguir esta obra.';
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'No pudimos actualizar el seguimiento.';
    } finally {
      togglingFollow = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}
