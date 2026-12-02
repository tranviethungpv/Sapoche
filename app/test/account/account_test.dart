import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sapoche/data/account/account_client.dart';
import 'package:sapoche/data/account/account_controller.dart';
import 'package:sapoche/data/account/pairing.dart';
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/sync/sync_client.dart';
import 'package:sapoche/data/sync/sync_crypto.dart';

import '../sync/sync_harness.dart';

/// The routes of `/account` as the server keeps them (server/src/account.ts), for one or more people.
class FakeAccounts {
  /// What each user holds: the key (or null) and whether they asked the server not to hold one.
  final keys = <String, String?>{};
  final optOut = <String>{};
  final generation = <String, int>{};
  final deleted = <String>[];

  /// What the server does with the library of a key that was replaced (the test hooks it to the fake library server); [failRotate] makes
  /// it refuse a rotation as if it could not be reached.
  Future<void> Function(String oldKey)? onRotate;
  var failRotate = false;

  /// The codes of pairings that are waiting: the secret of the one that asked, and what was left for it.
  final pairs = <String, Map<String, Object?>>{};
  var down = false;

  /// A "Google token" is `token:<user>`; a session is `session:<user>:<generation>`.
  http.Client get client => MockClient((request) async {
    if (down) throw http.ClientException('offline');
    final path = request.url.path.replaceFirst('/account', '');
    Map<String, Object?> body() => request.body.isEmpty ? {} : jsonDecode(request.body) as Map<String, Object?>;
    http.Response reply(int status, [Object? data]) => http.Response(data == null ? '' : jsonEncode(data), status, headers: {'content-type': 'application/json'});

    String? userOf(String? session) {
      final parts = (session ?? '').split(':');
      if (parts.length != 3 || parts[0] != 'session') return null;
      return (generation[parts[1]] ?? 0).toString() == parts[2] ? parts[1] : null;
    }

    Map<String, Object?> granted(String user) => {
      'session': 'session:$user:${generation[user] ?? 0}',
      'expires': DateTime.now().millisecondsSinceEpoch + 180 * 86400000,
      'hasKey': keys[user] != null,
      'keyOptOut': optOut.contains(user),
    };

    // Pairing: a code and a secret for the device that asks; what a signed-in one leaves under the code, taken once with the secret
    if (path == '/pair' && request.method == 'POST') {
      final code = 'PAIR${pairs.length + 1000}'.substring(0, 8);
      pairs[code] = {'secret': 'secret-$code'};
      return reply(200, {'code': code, 'secret': 'secret-$code', 'ttl': 600});
    }
    if (path.startsWith('/pair/')) {
      final code = path.substring(6);
      final pair = pairs[code];
      if (pair == null) return reply(404, {'error': 'unknown_code'});
      if (request.method == 'PUT') {
        final user = userOf(request.headers['X-Sapoche-Session']);
        if (user == null) return reply(401, {'error': 'bad_session'});
        if (pair['payload'] != null) return reply(409, {'error': 'taken'});
        pair['payload'] = {'session': request.headers['X-Sapoche-Session'], ...body()};
        return reply(204);
      }
      if (request.method == 'GET') {
        if (request.headers['X-Sapoche-Pair'] != pair['secret']) return reply(403, {'error': 'wrong_secret'});
        final payload = pair['payload'];
        if (payload == null) return reply(204);
        pairs.remove(code);
        return reply(200, payload);
      }
    }
    if (path == '/session') {
      final data = body();
      final user = data['idToken'] is String
          ? (data['idToken']! as String).startsWith('token:') ? (data['idToken']! as String).substring(6) : null
          : userOf(data['session'] as String?);
      return user == null ? reply(401, {'error': 'bad_token'}) : reply(200, granted(user));
    }
    final user = userOf(request.headers['X-Sapoche-Session']);
    if (user == null) return reply(401, {'error': 'bad_session'});
    switch ((request.method, path)) {
      case ('GET', '/key'):
        return keys[user] == null ? reply(404, {'error': 'no_key'}) : reply(200, {'key': keys[user]});
      case ('PUT', '/key'):
        final data = body();
        if (keys[user] != null && keys[user] != data['key'] && data['replace'] != true) return reply(409, {'error': 'other_key'});
        if (data['rotate'] == true && failRotate) return reply(503);
        final before = keys[user];
        keys[user] = data['key'] as String;
        optOut.remove(user);
        if (data['rotate'] == true && before != null && before != data['key']) await onRotate?.call(before);
        return reply(204);
      case ('DELETE', '/key'):
        keys[user] = null;
        optOut.add(user);
        return reply(204);
      case ('POST', '/revoke'):
        generation[user] = (generation[user] ?? 0) + 1;
        return reply(200, {'session': 'session:$user:${generation[user]}'});
      case ('DELETE', ''):
        keys.remove(user);
        generation[user] = (generation[user] ?? 0) + 1;
        deleted.add(user);
        return reply(204);
    }
    return reply(404);
  });
}

class MemoryAccountStore implements AccountStore {
  String? session;
  String? profile;

  @override
  Future<String?> readSession() async => session;

  @override
  Future<void> writeSession(String? session) async => this.session = session;

  @override
  Future<String?> readProfile() async => profile;

  @override
  Future<void> writeProfile(String? text) async => profile = text;
}

class FakeGoogle implements GoogleAuth {
  /// The account the person picks next; null: they cancel.
  String? next;
  var signedOut = 0;

  @override
  Future<GoogleProfile?> signIn() async => next == null ? null : GoogleProfile(idToken: 'token:$next', name: 'Name of $next', email: '$next@example.com', photoUrl: 'https://lh3.example/$next=s96-c');

  @override
  Future<void> signOut() async => signedOut++;
}

/// Google's button on the web: nothing is called, the profile arrives when the person has used it.
class FakeGoogleButton implements GoogleButtonAuth {
  final events = StreamController<GoogleProfile>.broadcast();
  var signedOut = 0;

  @override
  Stream<GoogleProfile> get profiles => events.stream;

  @override
  Future<void> get ready => Future.value();

  @override
  Future<GoogleProfile?> signIn() => throw const AccountException(AccountFailure.cancelled, 'button only');

  @override
  Future<void> signOut() async => signedOut++;

  void used(String user) => events.add(GoogleProfile(idToken: 'token:$user', name: 'Name of $user', email: '$user@example.com'));
}

void main() {
  late FakeAccounts accounts;
  late FakeServer library;
  late Clock clock;
  late FakeGoogle google;
  var leftRoom = 0;

  setUp(() {
    accounts = FakeAccounts();
    library = FakeServer();
    clock = Clock();
    google = FakeGoogle()..next = 'ann';
    leftRoom = 0;
    // A rotation takes the library of the old key off the server and closes its address, as `PUT /account/key` does
    accounts.onRotate = (oldKey) async {
      final secrets = await SyncKey.parse(oldKey)!.derive();
      library.blobs.remove(secrets.docId);
      library.retired.add(secrets.docId);
    };
  });

  /// A phone with an account controller over it.
  (Phone, AccountController, MemoryAccountStore) phone(String name) {
    final p = Phone(name, library, clock);
    final store = MemoryAccountStore();
    final account = AccountController(
      client: AccountClient(server: () => 'https://server.example', headers: () async => const {}, client: accounts.client),
      store: store,
      google: google,
      sync: p.sync,
      onSignedOut: () async => leftRoom++,
    );
    return (p, account, store);
  }

  test('a first phone signs in: a library is made and the account keeps its key, no recovery code to write down', () async {
    final (a, account, store) = phone('A');
    a.store.setLiked(song('s1'), true);
    final result = await account.signIn();
    expect(result?.outcome, AccountOutcome.done);
    expect(account.signedIn, isTrue);
    expect(account.name, 'Name of ann');
    expect(a.sync.enabled, isTrue);
    expect(a.sync.recoverySaved, isTrue);
    expect(accounts.keys['ann'], a.sync.key!.code);
    expect(account.serverHoldsKey, isTrue);
    expect(store.session, startsWith('session:ann'));
  });

  test('a second phone signs in with the same account and gets the library, with no code or QR', () async {
    final (a, accountA, _) = phone('A');
    a.store.setLiked(song('s1'), true);
    await accountA.signIn();
    await a.syncNow();

    final (b, accountB, _) = phone('B');
    final result = await accountB.signIn();
    expect(result?.outcome, AccountOutcome.done);
    expect(b.sync.key!.code, a.sync.key!.code);
    expect(b.likes, {'s1'});
  });

  test('a phone that already syncs gives its key to an account that has none', () async {
    final (a, account, _) = phone('A');
    await a.sync.enable();
    final mine = a.sync.key!.code;
    await account.signIn();
    expect(a.sync.key!.code, mine);
    expect(accounts.keys['ann'], mine);
  });

  test('a phone that syncs another library than the account is asked, and nothing changes until the person says', () async {
    final (a, accountA, _) = phone('A');
    await accountA.signIn();
    final (b, accountB, _) = phone('B');
    await b.sync.enable();
    final own = b.sync.key!.code;
    final result = await accountB.signIn();
    expect(result?.outcome, AccountOutcome.otherLibrary);
    expect(result?.accountKey?.code, a.sync.key!.code);
    expect(b.sync.key!.code, own);

    expect(await accountB.useAccountLibrary(result!.accountKey!), isNull);
    expect(b.sync.key!.code, a.sync.key!.code);
  });

  test('the person may make the library of this phone the account\'s instead', () async {
    final (a, accountA, _) = phone('A');
    await accountA.signIn();
    final (b, accountB, _) = phone('B');
    await b.sync.enable();
    await accountB.signIn();
    await accountB.makeThisLibraryTheAccounts();
    expect(accounts.keys['ann'], b.sync.key!.code);
  });

  test('an account whose key names a library that is gone is started again under the same key', () async {
    final (a, accountA, _) = phone('A');
    await accountA.signIn();
    library.blobs.clear();
    final (b, accountB, _) = phone('B');
    final result = await accountB.signIn();
    expect(result?.outcome, AccountOutcome.done);
    expect(b.sync.key!.code, a.sync.key!.code);
  });

  test('turning off "the server keeps the key" deletes it there, and a phone that signs in later does not put it back', () async {
    final (a, account, _) = phone('A');
    await account.signIn();
    await account.holdKey(false);
    expect(accounts.keys['ann'], isNull);
    expect(account.serverHoldsKey, isFalse);
    expect(a.sync.enabled, isTrue);
    expect(a.sync.recoverySaved, isFalse, reason: 'the recovery code is all that is left of the key, so it must be shown again');

    final (b, accountB, _) = phone('B');
    await accountB.signIn();
    expect(b.sync.enabled, isFalse);
    expect(accounts.keys['ann'], isNull);

    await account.holdKey(true);
    expect(accounts.keys['ann'], a.sync.key!.code);
    expect(a.sync.recoverySaved, isTrue);
  });

  test('turning the key back on on a phone that does not sync starts a library and gives its key', () async {
    final (_, account, _) = phone('A');
    await account.signIn();
    await account.holdKey(false);
    final (b, accountB, _) = phone('B');
    await accountB.signIn();
    expect(b.sync.enabled, isFalse);
    await accountB.holdKey(true);
    expect(b.sync.enabled, isTrue);
    expect(accounts.keys['ann'], b.sync.key!.code);
    expect(accountB.serverHoldsKey, isTrue);
    expect(accountB.failure, isNull);
  });

  test('two people do not see each other\'s keys', () async {
    final (a, accountA, _) = phone('A');
    await accountA.signIn();
    google.next = 'bob';
    final (b, accountB, _) = phone('B');
    await accountB.signIn();
    expect(b.sync.key!.code, isNot(a.sync.key!.code));
    expect(accounts.keys.length, 2);
  });

  test('cancelling the Google window changes nothing', () async {
    final (a, account, store) = phone('A');
    google.next = null;
    expect(await account.signIn(), isNull);
    expect(account.signedIn, isFalse);
    expect(account.failure, isNull);
    expect(a.sync.enabled, isFalse);
    expect(store.session, isNull);
  });

  test('a server that is not there is said so, and nobody is signed in', () async {
    final (_, account, store) = phone('A');
    accounts.down = true;
    expect(await account.signIn(), isNull);
    expect(account.failure, AccountFailure.offline);
    expect(account.signedIn, isFalse);
    expect(store.session, isNull);
  });

  test('a phone with no server address says what to do, writes it in the log and signs nobody in', () async {
    final lines = <String>[];
    AppLog.attach((line, {tag = 'ui', level}) async => lines.add('${level?.letter} [$tag] $line'));
    final account = AccountController(
      client: AccountClient(server: () => '', headers: () async => const {}, client: accounts.client),
      store: MemoryAccountStore(),
      google: google,
      sync: phone('B').$1.sync,
    );
    expect(await account.signIn(), isNull);
    expect(account.failure, AccountFailure.noServer);
    expect(account.signedIn, isFalse);
    expect(lines, contains(allOf(startsWith('W [account] no server address'), isNot(contains('http')))));
  });

  test('the log tells what the account did and what failed, and never names the person or holds a session or token', () async {
    final lines = <String>[];
    AppLog.attach((line, {tag = 'ui', level}) async => lines.add('${level?.letter} [$tag] $line'));
    final (_, account, _) = phone('A');
    await account.signIn();
    await account.signOut();
    accounts.down = true;
    await account.signIn();
    await Future<void>.delayed(Duration.zero);
    expect(lines, contains(startsWith('K [account] signed in with Google')));
    expect(lines, contains('K [account] signed out on this device'));
    expect(lines, contains(allOf(startsWith('W [account] sign-in failed'), contains('offline'))));
    for (final line in lines) {
      expect(line, isNot(contains('ann')), reason: line);
      expect(line, isNot(contains('session:')), reason: line);
      expect(line, isNot(contains('token:')), reason: line);
    }
  });

  test('signing out keeps the library on the phone, stops the sync and forgets the session', () async {
    final (a, account, store) = phone('A');
    a.store.setLiked(song('s1'), true);
    await account.signIn();
    await account.signOut();
    expect(account.signedIn, isFalse);
    expect(store.session, isNull);
    expect(a.sync.enabled, isFalse);
    expect(a.likes, {'s1'});
    expect(google.signedOut, 1);
    expect(leftRoom, 1, reason: 'a room is only for those who are signed in');
    expect(accounts.keys['ann'], isNotNull, reason: 'the server keeps everything');
  });

  test('the next run is still signed in; a session the server no longer knows ends it, being offline does not', () async {
    final (a, account, store) = phone('A');
    await account.signIn();
    final session = store.session;
    final again = AccountController(
      client: AccountClient(server: () => 'https://server.example', headers: () async => const {}, client: accounts.client),
      store: store,
      google: google,
      sync: a.sync,
    );
    accounts.down = true;
    await again.load();
    await Future<void>.delayed(Duration.zero);
    expect(again.signedIn, isTrue);
    expect(store.session, session);

    accounts.down = false;
    accounts.generation['ann'] = 5;
    final later = AccountController(
      client: AccountClient(server: () => 'https://server.example', headers: () async => const {}, client: accounts.client),
      store: store,
      google: google,
      sync: a.sync,
    );
    await later.load();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(later.signedIn, isFalse);
    expect(store.session, isNull);
  });

  test('after the app is opened again the switch shows whether the server holds the key: from what was kept, and from what the server says', () async {
    final (a, account, store) = phone('A');
    await account.signIn();
    expect(account.serverHoldsKey, isTrue);

    AccountController again() => AccountController(
      client: AccountClient(server: () => 'https://server.example', headers: () async => const {}, client: accounts.client),
      store: store,
      google: google,
      sync: a.sync,
    );
    // Offline: the last known
    accounts.down = true;
    final offline = again();
    await offline.load();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(offline.signedIn, isTrue);
    expect(offline.serverHoldsKey, isTrue);

    // Online: another phone made the server forget the key meanwhile
    accounts.down = false;
    accounts.keys['ann'] = null;
    final online = again();
    await online.load();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(online.serverHoldsKey, isFalse);
    await again().load();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    final text = await store.readProfile();
    expect(text!.split('\n').last, '0');
  });

  test('signing out everywhere gives this phone a new session and the old ones stop', () async {
    final (a, accountA, storeA) = phone('A');
    await accountA.signIn();
    final (_, accountB, storeB) = phone('B');
    await accountB.signIn();
    final oldB = storeB.session;
    expect(await accountA.signOutEverywhere(), isTrue);
    expect(storeA.session, isNot(oldB));
    expect(accountA.signedIn, isTrue);
    expect(a.sync.enabled, isTrue);
    // The other phone finds its session no good when it asks
    final renew = AccountClient(server: () => 'https://server.example', headers: () async => const {}, client: accounts.client);
    expect(() => renew.signIn(session: oldB), throwsA(isA<AccountException>().having((e) => e.failure, 'failure', AccountFailure.badToken)));
  });

  test('deleting what the server holds also signs out and stops the sync', () async {
    final (a, account, store) = phone('A');
    await account.signIn();
    expect(await account.deleteServerData(), isTrue);
    expect(accounts.deleted, ['ann']);
    expect(leftRoom, 1);
    expect(account.signedIn, isFalse);
    expect(store.session, isNull);
    expect(a.sync.enabled, isFalse);
    expect(SyncKey.parse(accounts.keys['ann'] ?? ''), isNull);
  });

  group('on the web, where Google draws the button', () {
    (Phone, AccountController, FakeGoogleButton) webPhone(String name) {
      final p = Phone(name, library, clock);
      final button = FakeGoogleButton();
      final account = AccountController(
        client: AccountClient(server: () => 'https://server.example', headers: () async => const {}, client: accounts.client),
        store: MemoryAccountStore(),
        google: button,
        sync: p.sync,
      );
      return (p, account, button);
    }

    /// Lets what the event started finish: the calls are all in memory, so a few turns of the event loop do it.
    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    test('the profile that the button gives signs the person in, as the window of a phone does', () async {
      final (a, account, button) = webPhone('A');
      expect(account.signsInByButton, isTrue);
      a.store.setLiked(song('s1'), true);
      button.used('ann');
      await settle();
      expect(account.signedIn, isTrue);
      expect(account.name, 'Name of ann');
      expect(accounts.keys['ann'], a.sync.key!.code);
      expect(account.serverHoldsKey, isTrue);
    });

    test('a browser that syncs another library takes the account\'s with its own songs added, and is not asked', () async {
      final (a, accountA, _) = phone('A');
      a.store.setLiked(song('s1'), true);
      await accountA.signIn();
      await a.syncNow();

      final (b, account, button) = webPhone('B');
      await b.sync.enable();
      b.store.setLiked(song('s2'), true);
      button.used('ann');
      await settle();
      expect(account.signedIn, isTrue);
      expect(b.sync.key!.code, a.sync.key!.code);
      expect(b.likes, containsAll(['s1', 's2']));
    });

    test('a profile that the server does not accept is told as a failure, and the person stays signed out', () async {
      final (_, account, button) = webPhone('A');
      accounts.down = true;
      button.used('ann');
      await settle();
      expect(account.signedIn, isFalse);
      expect(account.failure, AccountFailure.offline);
    });
  });

  group('signing out of every device replaces the key of the library', () {
    test('the library goes up under a new key, the old one is closed, and a device that is still the person\'s signs in and follows it', () async {
      final (a, accountA, _) = phone('A');
      a.store.setLiked(song('s1'), true);
      await accountA.signIn();
      await a.syncNow();
      final (b, accountB, storeB) = phone('B');
      await accountB.signIn();
      expect(b.likes, {'s1'});
      final oldKey = a.sync.key!.code;
      final oldSession = storeB.session;

      expect(await accountA.signOutEverywhere(), isTrue);
      final fresh = a.sync.key!.code;
      expect(fresh, isNot(oldKey));
      expect(accounts.keys['ann'], fresh, reason: 'the account holds the new key');
      expect(a.sync.recoverySaved, isTrue, reason: 'the server holds it, so there is no code to keep');
      expect(accountA.takeNewRecoveryCode(), isFalse);
      final oldDoc = (await SyncKey.parse(oldKey)!.derive()).docId;
      expect(library.blobs.containsKey(oldDoc), isFalse);
      expect(library.retired, contains(oldDoc));

      // B still has the old key and the old session: the library it syncs is gone for good, and its session is no good
      await b.syncNow();
      expect(b.sync.failure, SyncFailure.retired);
      await accountB.load();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(accountB.signedIn, isFalse);
      expect(storeB.session, isNull);
      expect(oldSession, isNotNull);

      // B signs in again: the account's library is the same one under its new key, so nothing is asked
      b.store.setLiked(song('s2'), true);
      final result = await accountB.signIn();
      expect(result?.outcome, AccountOutcome.done);
      expect(b.sync.key!.code, fresh);
      expect(b.likes, containsAll(['s1', 's2']));
      await a.syncNow();
      expect(a.likes, containsAll(['s1', 's2']));
    });

    test('a phone that still has the old key cannot bring the library back', () async {
      final (a, accountA, _) = phone('A');
      a.store.setLiked(song('s1'), true);
      await accountA.signIn();
      await a.syncNow();
      final (lost, accountLost, _) = phone('Lost');
      await accountLost.signIn();
      await accountA.signOutEverywhere();
      lost.store.setLiked(song('s9'), true);
      await lost.syncNow();
      expect(lost.sync.failure, SyncFailure.retired);
      final oldDoc = (await lost.sync.key!.derive()).docId;
      expect(library.blobs.containsKey(oldDoc), isFalse, reason: 'nothing was put up again');
    });

    test('when the server holds no key for the person this device closes the old library itself and the new code is theirs to keep', () async {
      final (a, accountA, _) = phone('A');
      a.store.setLiked(song('s1'), true);
      await accountA.signIn();
      await accountA.holdKey(false);
      final oldKey = a.sync.key!.code;
      expect(accounts.keys['ann'], isNull);

      expect(await accountA.signOutEverywhere(), isTrue);
      expect(a.sync.key!.code, isNot(oldKey));
      expect(accounts.keys['ann'], isNull, reason: 'the server still holds nothing');
      expect(accountA.takeNewRecoveryCode(), isTrue);
      expect(accountA.takeNewRecoveryCode(), isFalse, reason: 'said once');
      expect(a.sync.recoverySaved, isFalse);
      expect(library.retired, contains((await SyncKey.parse(oldKey)!.derive()).docId));
    });

    test('when the account cannot take the new key the library goes back to the old one, and the person is told', () async {
      final (a, accountA, _) = phone('A');
      a.store.setLiked(song('s1'), true);
      await accountA.signIn();
      await a.syncNow();
      final oldKey = a.sync.key!.code;
      accounts.failRotate = true;
      expect(await accountA.signOutEverywhere(), isFalse);
      expect(accountA.failure, AccountFailure.keyNotChanged);
      expect(a.sync.key!.code, oldKey);
      expect(accounts.keys['ann'], oldKey);
      expect(library.retired, isEmpty);
      final oldDoc = (await a.sync.key!.derive()).docId;
      expect(library.blobs.containsKey(oldDoc), isTrue, reason: 'the library is where it was');
      // Only the library of the old key is on the server: the new one that was put up was taken away
      expect(library.blobs.length, 1);
    });

    test('a device that does not sync has nothing to replace, and is signed out of the rest in any case', () async {
      final (a, accountA, _) = phone('A');
      await accountA.signIn();
      await a.sync.disable();
      expect(await accountA.signOutEverywhere(), isTrue);
      expect(a.sync.key, isNull);
    });
  });

  group('signing in a device from another (a TV, a phone with no Google)', () {
    test('a signed-in phone gives its session to the code a TV shows, and the TV is signed in with the library', () async {
      final (a, accountA, _) = phone('A');
      a.store.setLiked(song('s1'), true);
      await accountA.signIn();
      await a.syncNow();

      final (tv, accountTv, storeTv) = phone('TV');
      final pairing = await accountTv.startPairing(every: const Duration(milliseconds: 5));
      expect(pairing.code, matches(RegExp(r'^[A-Z0-9]{4}-[A-Z0-9]{4}$')));
      expect(accountTv.signedIn, isFalse);

      // The person types the code on the phone, in any case and with or without the dash
      expect(await accountA.pairOther(pairing.code.toLowerCase().replaceAll('-', ' ')), isTrue);
      for (var i = 0; i < 40 && pairing.phase == PairPhase.waiting; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(pairing.phase, PairPhase.signedIn);
      expect(accountTv.signedIn, isTrue);
      expect(accountTv.name, 'Name of ann');
      expect(storeTv.session, startsWith('session:ann'));
      expect(tv.sync.key!.code, a.sync.key!.code);
      expect(tv.likes, {'s1'});
      pairing.dispose();
    });

    test('a code that is not waiting is refused, and a device that is not signed in cannot give one', () async {
      final (_, accountA, _) = phone('A');
      expect(await accountA.pairOther('AAAA-AAAA'), isFalse, reason: 'not signed in');
      await accountA.signIn();
      expect(await accountA.pairOther('ZZZZ-2222'), isFalse);
      expect(accountA.failure, AccountFailure.noCode);
    });

    test('a code takes one signed-in device only', () async {
      final (_, accountA, _) = phone('A');
      await accountA.signIn();
      final (_, accountTv, _) = phone('TV');
      final pairing = await accountTv.startPairing(every: const Duration(hours: 1));
      expect(await accountA.pairOther(pairing.code), isTrue);
      expect(await accountA.pairOther(pairing.code), isFalse);
      expect(accountA.failure, AccountFailure.noCode);
      pairing.dispose();
    });

    test('a code that has run out is told to the screen, and the TV stays signed out', () async {
      final (_, accountTv, _) = phone('TV');
      final pairing = await accountTv.startPairing(every: const Duration(milliseconds: 5));
      accounts.pairs.clear();
      for (var i = 0; i < 40 && pairing.phase == PairPhase.waiting; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(pairing.phase, PairPhase.expired);
      expect(accountTv.signedIn, isFalse);
      pairing.dispose();
    });

    test('a server that cannot be reached for a moment is no reason to give the code up', () async {
      final (_, accountA, _) = phone('A');
      await accountA.signIn();
      final (_, accountTv, _) = phone('TV');
      final pairing = await accountTv.startPairing(every: const Duration(milliseconds: 5));
      accounts.down = true;
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(pairing.phase, PairPhase.waiting);
      accounts.down = false;
      expect(await accountA.pairOther(pairing.code), isTrue);
      for (var i = 0; i < 40 && pairing.phase == PairPhase.waiting; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(pairing.phase, PairPhase.signedIn);
      pairing.dispose();
    });
  });
}
