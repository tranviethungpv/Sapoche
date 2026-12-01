import 'package:shared_preferences/shared_preferences.dart';

import '../backend.dart';
import 'account_controller.dart';

/// The session lives with the native side (it sends it when it joins a room): the keychain on an iPhone, the preferences of the app
/// elsewhere. What the screen shows of the person is in the preferences of the app.
class BackendAccountStore implements AccountStore {
  const BackendAccountStore(this._backend);

  final Backend _backend;

  static const _profile = 'account.profile';

  @override
  Future<String?> readSession() => _backend.accountSession();

  @override
  Future<void> writeSession(String? session) =>
      _backend.setAccountSession(session);

  @override
  Future<String?> readProfile() async =>
      (await SharedPreferences.getInstance()).getString(_profile);

  @override
  Future<void> writeProfile(String? text) async {
    final prefs = await SharedPreferences.getInstance();
    if (text == null) {
      await prefs.remove(_profile);
    } else {
      await prefs.setString(_profile, text);
    }
  }
}
