import 'dart:convert';

import 'package:http/http.dart' as http;

import '../app_log.dart';

/// Why the server could not be asked, or what it said that stops an account call.
enum AccountFailure {
  /// No network, or the server did not answer in time.
  offline,

  /// Google's token was refused (it ran out, or was not made for this app).
  badToken,

  /// The session is no longer good: it ran out, or the person signed out of every device.
  badSession,

  /// The account holds another key than the one offered.
  otherKey,

  /// This server has no accounts (an old server, or one not set up).
  unavailable,

  /// The phone has no address of the server yet (an iPhone has none built in), so there is nowhere to ask.
  noServer,
  tooOften,

  /// The person cancelled the Google window, or Google could not be reached.
  cancelled,

  /// The server said something that makes no sense.
  server,

  /// Every other device was signed out, but the library got no new key (the server could not be reached for it).
  keyNotChanged,

  /// The code of a pairing is not one the server knows (typed wrong, or it ran out), or another device took it already.
  noCode,
}

class AccountException implements Exception {
  const AccountException(this.failure, [this.detail]);

  final AccountFailure failure;
  final String? detail;

  @override
  String toString() =>
      'AccountException(${failure.name}${detail == null ? '' : ', $detail'})';
}

/// What the server answers to a sign-in: the session, when it runs out (ms), whether it holds the person's sync key, and whether the
/// person asked it not to.
class AccountSession {
  const AccountSession({
    required this.session,
    required this.expires,
    required this.hasKey,
    required this.keyOptOut,
  });

  final String session;
  final int expires;
  final bool hasKey;
  final bool keyOptOut;
}

/// A code the device that cannot sign in itself shows, and the secret that only it knows (`POST /account/pair`).
class PairOffer {
  const PairOffer({required this.code, required this.secret, required this.ttl});

  final String code;
  final String secret;

  /// How long the code lives, in seconds.
  final int ttl;
}

/// What a signed-in device left under the code: its session, and what the screen shows of the person.
class PairedSession {
  const PairedSession({required this.session, this.name, this.email, this.photo});

  final String session;
  final String? name;
  final String? email;
  final String? photo;
}

/// The routes of `/account` (docs/PROTOCOL.md 5p). Nothing is kept here: the session is the controller's.
class AccountClient {
  AccountClient({
    required this.server,
    required this.headers,
    http.Client? client,
  }) : _client = client ?? http.Client();

  final String Function() server;

  /// The group key, as every call of the app to the server carries it.
  final Future<Map<String, String>> Function() headers;
  final http.Client _client;

  static const _timeout = Duration(seconds: 25);

  Uri _uri(String path) {
    final base = server().trim().replaceAll(RegExp(r'/+$'), '');
    if (!base.startsWith('http://') && !base.startsWith('https://')) {
      // The address itself stays out of the log; whether there is one is all that matters
      AppLog.w('account', 'no server address set on this device, so $path was not sent');
      throw const AccountException(AccountFailure.noServer);
    }
    return Uri.parse('$base/account$path');
  }

  Future<http.Response> _send(
    String method,
    String path, {
    String? session,
    Map<String, Object?>? body,
    Map<String, String> extra = const {},
  }) async {
    final request = http.Request(method, _uri(path))
      ..headers.addAll({
        ...await headers(),
        ...extra,
        'X-Sapoche-Session': ?session,
        'Content-Type': ?(body == null ? null : 'application/json'),
      });
    if (body != null) request.body = jsonEncode(body);
    try {
      return await http.Response.fromStream(
        await _client.send(request).timeout(_timeout),
      );
    } on Object catch (e) {
      AppLog.w('account', '$method ${_logged(path)} failed: ${AppLog.describe(e)}');
      throw const AccountException(AccountFailure.offline);
    }
  }

  /// A path as the log shows it: the code of a pairing is left out.
  static String _logged(String path) => path.replaceFirst(RegExp(r'/pair/[^/]+'), '/pair/…');

  AccountException _failure(http.Response reply) {
    final error = _errorOf(reply);
    AppLog.w(
      'account',
      '${reply.request?.method} ${_logged(reply.request?.url.path ?? '')} answered ${reply.statusCode}${error == null ? '' : ' $error'}',
    );
    return switch (reply.statusCode) {
      401 when error == 'bad_token' => const AccountException(
        AccountFailure.badToken,
      ),
      401 when error == 'bad_session' => const AccountException(
        AccountFailure.badSession,
      ),
      // A wrong group key is a 401 too, and the page of an old server is a 404: neither is an account
      401 || 404 => const AccountException(AccountFailure.unavailable),
      409 => const AccountException(AccountFailure.otherKey),
      429 => const AccountException(AccountFailure.tooOften),
      503 => const AccountException(AccountFailure.unavailable),
      final code when code >= 500 => AccountException(
        AccountFailure.offline,
        '$code',
      ),
      final code => AccountException(AccountFailure.server, '$code'),
    };
  }

  static String? _errorOf(http.Response reply) {
    try {
      return (jsonDecode(reply.body) as Map<String, Object?>)['error']
          as String?;
    } on Object {
      return null;
    }
  }

  /// Signs in with the ID token Google gave the app, or renews [session] without Google.
  Future<AccountSession> signIn({String? idToken, String? session}) async {
    final reply = await _send(
      'POST',
      '/session',
      body: {'idToken': ?idToken, 'session': ?session},
    );
    if (reply.statusCode != 200) throw _failure(reply);
    try {
      final data = jsonDecode(reply.body) as Map<String, Object?>;
      return AccountSession(
        session: data['session']! as String,
        expires: (data['expires']! as num).toInt(),
        hasKey: data['hasKey'] == true,
        keyOptOut: data['keyOptOut'] == true,
      );
    } on Object {
      throw const AccountException(AccountFailure.server, 'session');
    }
  }

  /// The sync key the server holds for the account (52 characters), or null when it holds none.
  Future<String?> key(String session) async {
    final reply = await _send('GET', '/key', session: session);
    if (reply.statusCode == 404 && _errorOf(reply) == 'no_key') return null;
    if (reply.statusCode != 200) throw _failure(reply);
    try {
      return (jsonDecode(reply.body) as Map<String, Object?>)['key']! as String;
    } on Object {
      throw const AccountException(AccountFailure.server, 'key');
    }
  }

  /// Gives the server the key to hold. [AccountFailure.otherKey] when it holds a different one and [replace] is not set. With
  /// [rotate] the key that was there is given up for good: the library it names is taken off the server and its address closed
  /// (the caller put the library up under the new key first).
  Future<void> putKey(
    String session,
    String code, {
    bool replace = false,
    bool rotate = false,
  }) async {
    final reply = await _send(
      'PUT',
      '/key',
      session: session,
      body: {'key': code, 'replace': ?(replace ? true : null), 'rotate': ?(rotate ? true : null)},
    );
    if (reply.statusCode != 204) throw _failure(reply);
  }

  Future<void> dropKey(String session) async {
    final reply = await _send('DELETE', '/key', session: session);
    if (reply.statusCode != 204) throw _failure(reply);
  }

  /// Every older session stops; the answer is a session of the new generation.
  Future<AccountSession> revoke(String session) async {
    final reply = await _send('POST', '/revoke', session: session);
    if (reply.statusCode != 200) throw _failure(reply);
    try {
      final data = jsonDecode(reply.body) as Map<String, Object?>;
      return AccountSession(
        session: data['session']! as String,
        expires: DateTime.now().millisecondsSinceEpoch + 180 * 86400000,
        hasKey: false,
        keyOptOut: false,
      );
    } on Object {
      throw const AccountException(AccountFailure.server, 'revoke');
    }
  }

  /// Deletes the account with the library and the Connect cluster of its key.
  Future<void> delete(String session) async {
    final reply = await _send('DELETE', '', session: session);
    if (reply.statusCode != 204) throw _failure(reply);
  }

  /// Asks for a code to sign this device in from another, which is signed in (docs/plans/2026-12-01-google-account.md, Q5).
  Future<PairOffer> pairCreate() async {
    final reply = await _send('POST', '/pair');
    if (reply.statusCode != 200) throw _failure(reply);
    try {
      final data = jsonDecode(reply.body) as Map<String, Object?>;
      return PairOffer(
        code: data['code']! as String,
        secret: data['secret']! as String,
        ttl: (data['ttl']! as num).toInt(),
      );
    } on Object {
      throw const AccountException(AccountFailure.server, 'pair');
    }
  }

  /// What was left under the code, once; null while nothing is. [AccountFailure.noCode] when the code is gone.
  Future<PairedSession?> pairTake(String code, String secret) async {
    final reply = await _send('GET', '/pair/$code', extra: {'X-Sapoche-Pair': secret});
    if (reply.statusCode == 204) return null;
    if (reply.statusCode == 404 || reply.statusCode == 403) {
      AppLog.w('account', 'the pairing code is gone (${reply.statusCode})');
      throw const AccountException(AccountFailure.noCode);
    }
    if (reply.statusCode != 200) throw _failure(reply);
    try {
      final data = jsonDecode(reply.body) as Map<String, Object?>;
      String? text(String key) => (data[key] as String?)?.isEmpty ?? true ? null : data[key] as String;
      return PairedSession(
        session: data['session']! as String,
        name: text('name'),
        email: text('email'),
        photo: text('photo'),
      );
    } on Object {
      throw const AccountException(AccountFailure.server, 'pair');
    }
  }

  /// Leaves [session] (and what the screen shows of the person) under the code that another device is showing.
  Future<void> pairLeave(String session, String code, {String? name, String? email, String? photo}) async {
    final reply = await _send(
      'PUT',
      '/pair/$code',
      session: session,
      body: {'name': ?name, 'email': ?email, 'photo': ?photo},
    );
    if (reply.statusCode == 204) return;
    if (reply.statusCode == 404 || reply.statusCode == 409 || reply.statusCode == 400) {
      AppLog.w('account', 'the code typed to sign another device in was refused (${reply.statusCode})');
      throw const AccountException(AccountFailure.noCode);
    }
    throw _failure(reply);
  }
}
