import 'package:flutter/foundation.dart';

import 'auth_api.dart';

/// The signed-in artisan's session and profile, shared through provider.
class SessionProfileModel extends ChangeNotifier {
  SessionProfileModel(this.gateway);
  final AuthGateway gateway;
  Map<String, dynamic>? profile;
  bool get signedIn => AuthSessionStore.instance.token != null;

  Future<void> loadProfile() async {
    profile = await gateway.profile();
    notifyListeners();
  }

  void signedInNow() => notifyListeners();

  Future<void> signedOut() async {
    profile = null;
    notifyListeners();
  }
}
