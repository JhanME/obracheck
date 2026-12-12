import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/subscription.dart';
import '../services/api_client.dart';

/// Suscripción del usuario. Emite cambios para que Ficha, Mi zona y Perfil
/// se mantengan sincronizados sin recargar.
abstract class SubscriptionRepository {
  final _changes = StreamController<Subscription>.broadcast();
  Stream<Subscription> get changes => _changes.stream;

  @protected
  Subscription emit(Subscription s) {
    _changes.add(s);
    return s;
  }

  Future<Subscription> fetch();
  Future<Subscription> save(Subscription s);
  Future<Subscription> setFollowing(String workId, bool follow);
}

class ApiSubscriptionRepository extends SubscriptionRepository {
  ApiSubscriptionRepository(this._api);
  final ApiClient _api;

  @override
  Future<Subscription> fetch() async => Subscription.fromJson(
      Map<String, dynamic>.from(await _api.get('/me/subscription')));

  @override
  Future<Subscription> save(Subscription s) async => emit(Subscription.fromJson(
      Map<String, dynamic>.from(await _api.put('/me/subscription', s.toJson()))));

  @override
  Future<Subscription> setFollowing(String workId, bool follow) async {
    if (follow) {
      await _api.post('/works/$workId/follow');
    } else {
      await _api.delete('/works/$workId/follow');
    }
    return emit(await fetch());
  }
}
