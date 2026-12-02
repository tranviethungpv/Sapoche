import 'dart:async';

import 'package:flutter/foundation.dart';

import '../app_log.dart';
import '../sync/sync_client.dart';
import '../sync/sync_controller.dart';
import '../sync/sync_crypto.dart';
import 'account_client.dart';
import 'pairing.dart';

/// What Google tells the app about the person who signed in. The name and the photo are for the screen; the server only sees
/// [idToken], and keeps nothing of it but who it is (an opaque id).
class GoogleProfile {
  const GoogleProfile({
    required this.idToken,
    this.name,
    this.email,
    this.photoUrl,
  });

  final String idToken;
  final String? name;
  final String? email;
  final String? photoUrl;
}

/// The Google window. A phone has it in `google_sign_in` (see `google_auth.dart`); the tests have their own.
abstract interface class GoogleAuth {
  /// Asks the person which account to use; null when they cancel. Throws [AccountException] (`cancelled`) when Google cannot be reached.
  Future<GoogleProfile?> signIn();

  /// Forgets the account on this phone, so that the next sign-in asks again.
  Future<void> signOut();
}

/// A Google window that is a button Google draws, as on the web: there is no call to make, the profile arrives when the person has
/// used the button. [ready] completes when the button can be drawn.
abstract interface class GoogleButtonAuth implements GoogleAuth {
  Stream<GoogleProfile> get profiles;

  Future<void> get ready;
}

/// Where the session and what the screen shows of the person are kept between runs. The session is also read by the native side,
/// which sends it when it joins a room.
abstract interface class AccountStore {
  Future<String?> readSession();
  Future<void> writeSession(String? session);

  /// The text for the screen (name, email, photo address, when the session runs out), as the controller wrote it.
  Future<String?> readProfile();
  Future<void> writeProfile(String? text);
}

enum AccountPhase { signedOut, signingIn, signedIn }

/// How a sign-in ended, besides failing.
enum AccountOutcome {
  /// Signed in, and the library is the one of the account (or none yet).
  done,

  /// Signed in, but this phone syncs another library than the account's: the person decides ([SignInResult.accountKey]).
  otherLibrary,
}

class SignInResult {
  const SignInResult(this.outcome, {this.accountKey});

  final AccountOutcome outcome;

  /// The key the account holds, when [outcome] is `otherLibrary`.
  final SyncKey? accountKey;
}

/// The person's account: signing in with Google, the session of the server, and what comes with it, the sync key (the server holds
/// it for the person, so that a new phone needs no recovery code). Not signed in, the app works as before.
class AccountController extends ChangeNotifier {
  AccountController({
    required this._client,
    required this._store,
    required this._google,
    required this._sync,
    this.onSignedOut,
    this.onProfile,
  }) {
    final google = _google;
    if (google is GoogleButtonAuth) _fromButton = google.profiles.listen(_signedInByButton);
  }

  StreamSubscription<GoogleProfile>? _fromButton;

  @override
  void dispose() {
    unawaited(_fromButton?.cancel());
    super.dispose();
  }

  /// Called with the name and the photo address Google gave, when someone signs in: this phone puts them to use as its own
  /// (see `AccountProfile`). Not waited for, a photo is slow to come.
  final Future<void> Function(String? name, String? photoUrl)? onProfile;

  /// Called when this phone stops being signed in (it signed out, deleted its data, or the server no longer knows its session): the
  /// room it is in is left, since a room is only for those who are signed in.
  final Future<void> Function()? onSignedOut;

  final AccountClient _client;
  final AccountStore _store;
  final GoogleAuth _google;
  final SyncController _sync;

  String? _session;
  var _expires = 0;
  String? _name;
  String? _email;
  String? _photoUrl;
  var _holdsKey = false;
  var _phase = AccountPhase.signedOut;
  AccountFailure? _failure;
  var _busy = false;

  AccountPhase get phase => _phase;
  bool get signedIn => _phase == AccountPhase.signedIn;

  /// What went wrong the last time, until the next try.
  AccountFailure? get failure => _failure;
  String? get name => _name;
  String? get email => _email;
  String? get photoUrl => _photoUrl;

  /// Whether Google is asked through a button it draws itself (the web) and not through a call the app makes.
  bool get signsInByButton => _google is GoogleButtonAuth;

  /// Completes when that button can be drawn.
  Future<void> get buttonReady => switch (_google) {
    final GoogleButtonAuth g => g.ready,
    _ => Future.value(),
  };

  /// The server holds this person's sync key, so that a new phone gets the library by signing in.
  bool get serverHoldsKey => _holdsKey;

  /// The session as the server wants it, for a call that needs one; null when not signed in.
  String? get session => _session;

  /// Reads what the last run left, and renews the session when it is going to run out. Offline is not a reason to sign out.
  Future<void> load() async {
    try {
      _session = await _store.readSession();
      _readProfile(await _store.readProfile());
    } on Object {
      _session = null;
    }
    if (_session == null) return;
    AppLog.i('account', 'signed in since an earlier run, server holds the key: $_holdsKey');
    _phase = AccountPhase.signedIn;
    notifyListeners();
    // The server is asked every time the app opens: whether it still holds the key may have changed from another phone, and a session
    // it no longer knows (signed out everywhere) is found out here. The session is also renewed, so it never runs out while used.
    unawaited(_renew());
  }

  Future<void> _renew() async {
    final session = _session;
    if (session == null) return;
    try {
      final renewed = await _client.signIn(session: session);
      _holdsKey = renewed.hasKey;
      await _keep(renewed);
      AppLog.i('account', 'session renewed, server holds the key: ${renewed.hasKey}, key opt-out: ${renewed.keyOptOut}');
      notifyListeners();
    } on AccountException catch (e) {
      AppLog.w('account', 'session not renewed: ${e.failure.name}');
      // Only the server saying that the session is no good ends it; a phone with no network keeps it
      if (e.failure == AccountFailure.badSession ||
          e.failure == AccountFailure.badToken) {
        await _forget();
      }
    }
  }

  /// Signs in with Google, then sees to the sync key (see [_reconcile]). Null when the person cancelled the Google window.
  Future<SignInResult?> signIn() async {
    if (_busy) return null;
    _busy = true;
    _failure = null;
    _phase = AccountPhase.signingIn;
    notifyListeners();
    try {
      final identity = await _google.signIn();
      if (identity == null) {
        AppLog.i('account', 'the Google window was closed');
        _phase = _session == null
            ? AccountPhase.signedOut
            : AccountPhase.signedIn;
        return null;
      }
      return await _complete(identity);
    } on AccountException catch (e) {
      AppLog.w('account', 'sign-in failed: $e');
      _failure = e.failure;
      _phase = _session == null
          ? AccountPhase.signedOut
          : AccountPhase.signedIn;
      return null;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// Asks for a code to sign this device in from another one that is signed in: for a TV, or a phone that has no Google. The
  /// screen shows [Pairing.code] and listens to it. [AccountException] when the server cannot be reached.
  Future<Pairing> startPairing({Duration every = const Duration(seconds: 2)}) async =>
      Pairing(this, _client, await _client.pairCreate(), every: every);

  /// This device is signed in from another: it takes the session that device left, and goes on as it would after a sign-in of its
  /// own. The session is looked at by the server first (it may be of a generation that was signed out since).
  Future<void> adoptPaired(PairedSession left) async {
    final granted = await _client.signIn(session: left.session);
    _name = left.name;
    _email = left.email;
    _photoUrl = left.photo;
    _holdsKey = granted.hasKey;
    await _keep(granted);
    _phase = AccountPhase.signedIn;
    notifyListeners();
    final adopt = onProfile;
    if (adopt != null) {
      unawaited(adopt(left.name, left.photo).catchError((Object _) {}));
    }
    AppLog.k('account', 'signed in by another device');
    final result = await _reconcile(granted);
    final held = result.accountKey;
    // A device that is signed in from another takes the library of the account, with its own songs added to it
    if (result.outcome == AccountOutcome.otherLibrary && held != null) {
      await useAccountLibrary(held);
    }
  }

  /// This device, which is signed in, signs in the one that shows [code]: its session goes there, for that device to take. False
  /// when the code is not one that is waiting (check [failure]).
  Future<bool> pairOther(String code) async {
    final session = _session;
    if (session == null) return false;
    _failure = null;
    final clean = code.toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
    try {
      await _client.pairLeave(session, clean, name: _name, email: _email, photo: _photoUrl);
      AppLog.k('account', 'signed another device in');
      return true;
    } on AccountException catch (e) {
      AppLog.w('account', 'signing another device in failed: ${e.failure.name}');
      _failure = e.failure;
      if (e.failure == AccountFailure.badSession) await _forget();
      notifyListeners();
      return false;
    }
  }

  /// What follows Google's answer: the server's session, what the screen shows of the person, and the sync key (see [_reconcile]).
  Future<SignInResult> _complete(GoogleProfile identity) async {
    final granted = await _client.signIn(idToken: identity.idToken);
    _name = identity.name;
    _email = identity.email;
    _photoUrl = identity.photoUrl;
    _holdsKey = granted.hasKey;
    await _keep(granted);
    _phase = AccountPhase.signedIn;
    AppLog.k('account', 'signed in with Google, server holds the key: ${granted.hasKey}, key opt-out: ${granted.keyOptOut}');
    notifyListeners();
    final adopt = onProfile;
    if (adopt != null) {
      unawaited(
        adopt(identity.name, identity.photoUrl).catchError((Object _) {}),
      );
    }
    return _reconcile(granted);
  }

  /// The person used the button Google draws (the web). A browser that syncs another library than the account's takes the
  /// account's: this browser's songs are added to it and nothing is removed, so there is no question to put to the person.
  Future<void> _signedInByButton(GoogleProfile identity) async {
    if (_busy) return;
    _busy = true;
    _failure = null;
    _phase = AccountPhase.signingIn;
    notifyListeners();
    try {
      final result = await _complete(identity);
      final held = result.accountKey;
      if (result.outcome == AccountOutcome.otherLibrary && held != null) {
        await useAccountLibrary(held);
      }
    } on AccountException catch (e) {
      AppLog.w('account', 'sign-in by the Google button failed: $e');
      _failure = e.failure;
      _phase = _session == null
          ? AccountPhase.signedOut
          : AccountPhase.signedIn;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// A phone that signs in meets one of these, and each leaves the person with a library that every phone of the account shares:
  /// the account holds a key and this phone has none (it joins), the account has none and this phone has one (it gives it), neither
  /// (a new library is made and given), or two different ones (the person decides). Not when the person asked the server not to hold
  /// a key: then nothing is given and nothing is taken.
  Future<SignInResult> _reconcile(AccountSession granted) async {
    final session = _session!;
    if (granted.keyOptOut && !granted.hasKey) {
      return const SignInResult(AccountOutcome.done);
    }
    final held = granted.hasKey
        ? SyncKey.parse(await _client.key(session) ?? '')
        : null;
    final mine = _sync.key;
    if (held != null) {
      if (mine == null) {
        AppLog.i('account', "this device takes the account's library");
        await _adopt(held);
      } else if (mine.code != held.code) {
        // The library this phone syncs was replaced when the person signed out of every device: the account's is the same library
        // under a new key, and there is nothing to ask
        if (await _sync.keyRetired()) {
          AppLog.i('account', "this device's library key was retired: it moves to the account's");
          await useAccountLibrary(held);
          return const SignInResult(AccountOutcome.done);
        }
        AppLog.i('account', "this device syncs another library than the account's: the person decides");
        return SignInResult(AccountOutcome.otherLibrary, accountKey: held);
      }
      return const SignInResult(AccountOutcome.done);
    }
    var key = mine;
    AppLog.i('account', key == null ? 'a new library is made for the account' : "this device's library becomes the account's");
    if (key == null) {
      await _sync.enable();
      key = _sync.key;
      // The server holds the key, so the recovery code need not be kept to be safe
      if (key != null) await _sync.markSaved();
    }
    if (key != null) {
      await _give(key);
    }
    return const SignInResult(AccountOutcome.done);
  }

  Future<void> _adopt(SyncKey key) async {
    // The account's key may name a library that is not there (it was deleted): then it is started again under the same key
    final failure = await _sync.join(key);
    if (failure != null) AppLog.w('account', "joining the account's library: ${failure.name}");
    if (failure == SyncFailure.missing) await _sync.start(key);
    await _sync.markSaved();
  }

  Future<void> _give(SyncKey key) async {
    final session = _session;
    if (session == null) return;
    try {
      await _client.putKey(session, key.code);
      _holdsKey = true;
      await _store.writeProfile(_writeProfile());
    } on AccountException catch (e) {
      AppLog.w('account', 'giving the key to the server failed: ${e.failure.name}');
      // Another phone gave a key while this one did: the next sign-in finds them out
      if (e.failure != AccountFailure.otherKey) _failure = e.failure;
    }
  }

  /// The person chose to move this phone over to the library of the account (after [AccountOutcome.otherLibrary]); this phone's
  /// own library is merged into it, nothing is removed.
  Future<SyncFailure?> useAccountLibrary(SyncKey key) async {
    final failure = await _sync.join(key);
    if (failure == null) {
      await _sync.markSaved();
      AppLog.k('account', "this device now syncs the account's library");
    } else {
      AppLog.w('account', "moving to the account's library failed: ${failure.name}");
    }
    return failure;
  }

  /// The person chose to keep this phone's library and make it the account's.
  Future<void> makeThisLibraryTheAccounts() async {
    final session = _session;
    final key = _sync.key;
    if (session == null || key == null) return;
    try {
      await _client.putKey(session, key.code, replace: true);
      _holdsKey = true;
      await _store.writeProfile(_writeProfile());
      AppLog.k('account', "this device's library is now the account's");
    } on AccountException catch (e) {
      AppLog.w('account', "making this library the account's failed: ${e.failure.name}");
      _failure = e.failure;
    }
    notifyListeners();
  }

  /// Tells the server to hold the key (or not): the person's choice between the ease of signing in and a library that the
  /// server cannot read. Off, the key is deleted from the server and this phone shows its recovery code again.
  Future<void> holdKey(bool hold) async {
    final session = _session;
    if (session == null) return;
    _failure = null;
    try {
      if (hold) {
        // Not syncing yet (the person turned the key off, or never had one): a library is started, for the server to hold the key of
        if (_sync.key == null) {
          final failure = await _sync.enable();
          if (failure != null) {
            AppLog.w('account', 'starting a library for the server to hold failed: ${failure.name}');
            _failure = AccountFailure.server;
            notifyListeners();
            return;
          }
        }
        await _client.putKey(session, _sync.key!.code, replace: true);
        await _sync.markSaved();
      } else {
        await _client.dropKey(session);
        // From now on the recovery code is the only way back to the library: it has to be shown and kept (the screen does)
        if (_sync.key != null) await _sync.markUnsaved();
      }
      _holdsKey = hold;
      await _store.writeProfile(_writeProfile());
      AppLog.k('account', 'the server holds the key: $hold');
    } on AccountException catch (e) {
      AppLog.w('account', '${hold ? 'giving' : 'taking'} the key ${hold ? 'to' : 'from'} the server failed: ${e.failure.name}');
      _failure = e.failure;
      if (e.failure == AccountFailure.badSession) await _forget();
    }
    notifyListeners();
  }

  /// Signs out of this phone: the library stays, the sync stops, and the server keeps everything. Rooms are left by the native side
  /// when it finds no session.
  Future<void> signOut() async {
    AppLog.k('account', 'the person signs out');
    await _sync.disable();
    await _forget();
    try {
      await _google.signOut();
    } on Object {
      // Google not being asked is no reason to stay signed in
    }
  }

  /// Every other device is signed out (their sessions stop at the server) and the library gets a new key: the library of this phone is
  /// put up under it, the account takes it, and the old copy is taken off the server for good, so that a device that is lost or sold
  /// can neither join rooms nor read or change the library any more. A device that is still the person's signs in again, and gets the
  /// new key. This device goes on with a new session and the new key. False when something failed (check [failure]): the other
  /// devices are signed out in any case, and [AccountFailure.keyNotChanged] says the library kept its key.
  Future<bool> signOutEverywhere() async {
    final session = _session;
    if (session == null) return false;
    _newRecoveryCode = false;
    try {
      await _keep(await _client.revoke(session));
      AppLog.k('account', 'every other device was signed out');
    } on AccountException catch (e) {
      AppLog.w('account', 'signing out everywhere failed: ${e.failure.name}');
      _failure = e.failure;
      notifyListeners();
      return false;
    }
    if (_sync.key == null) return true;
    final rotated = await _sync.rekey();
    if (rotated == null) {
      AppLog.w('account', 'the library got no new key');
      _failure = AccountFailure.keyNotChanged;
      notifyListeners();
      return false;
    }
    final (old, fresh) = rotated;
    if (_holdsKey) {
      try {
        // The server takes the library under the old key off itself, and closes its address
        await _client.putKey(_session!, fresh.code, replace: true, rotate: true);
        await _sync.markSaved();
      } on AccountException catch (e) {
        AppLog.w('account', 'the server did not take the new key: ${e.failure.name}; the old one is kept');
        await _sync.undoRekey(old, fresh);
        _failure = e.failure == AccountFailure.badSession ? e.failure : AccountFailure.keyNotChanged;
        notifyListeners();
        return false;
      }
    } else {
      // The server holds no key for this person: this device closes the old library itself, and the new recovery code is theirs to keep
      await _sync.retire(old);
      _newRecoveryCode = true;
    }
    AppLog.k('account', 'the library has a new key');
    notifyListeners();
    return true;
  }

  var _newRecoveryCode = false;

  /// Whether signing out of every device left a new recovery code to be kept (the server does not hold the key): said once.
  bool takeNewRecoveryCode() {
    final mine = _newRecoveryCode;
    _newRecoveryCode = false;
    return mine;
  }

  /// Deletes what the server holds of the person (the key, the library, the Connect cluster, the account) and signs out here.
  Future<bool> deleteServerData() async {
    final session = _session;
    if (session == null) return false;
    try {
      await _client.delete(session);
      AppLog.k('account', 'what the server held of the person was deleted');
    } on AccountException catch (e) {
      AppLog.w('account', 'deleting the data on the server failed: ${e.failure.name}');
      _failure = e.failure;
      notifyListeners();
      return false;
    }
    await _sync.disable();
    await _forget();
    try {
      await _google.signOut();
    } on Object {
      // as above
    }
    return true;
  }

  Future<void> _keep(AccountSession granted) async {
    _session = granted.session;
    _expires = granted.expires;
    await _store.writeSession(granted.session);
    await _store.writeProfile(_writeProfile());
  }

  Future<void> _forget() async {
    AppLog.k('account', 'signed out on this device');
    _session = null;
    _expires = 0;
    _name = _email = _photoUrl = null;
    _holdsKey = false;
    _phase = AccountPhase.signedOut;
    await _store.writeSession(null);
    await _store.writeProfile(null);
    notifyListeners();
    try {
      await onSignedOut?.call();
    } on Object {
      // Not being in a room is the point; a room that cannot be left is left by its own connection when it next joins
    }
  }

  String _writeProfile() =>
      '$_expires\n${_name ?? ''}\n${_email ?? ''}\n${_photoUrl ?? ''}\n${_holdsKey ? 1 : 0}';

  void _readProfile(String? text) {
    if (text == null) return;
    final lines = text.split('\n');
    if (lines.length < 4) return;
    _expires = int.tryParse(lines[0]) ?? 0;
    _name = lines[1].isEmpty ? null : lines[1];
    _email = lines[2].isEmpty ? null : lines[2];
    _photoUrl = lines[3].isEmpty ? null : lines[3];
    // Until the server answers, what it held when the app last knew
    _holdsKey = lines.length > 4 && lines[4] == '1';
  }
}
