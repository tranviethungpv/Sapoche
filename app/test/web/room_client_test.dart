import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/web/clocks.dart';
import 'package:sapoche/data/web/room_client.dart';
import 'package:sapoche/data/web/room_socket.dart';

/// The pictures of the members, with the same cases as RoomClientTest.kt: a socket stands in for the server, answers
/// the join with [state] and a request for a picture with [picture].
class _Room {
  _Room({this.state, this.picture, this.pong = false});

  final String Function()? state;
  final String Function(String text)? picture;
  final bool pong;
  final received = <String>[];
  var opens = 0;
  var closed = 0;
  var failFirstOpen = false;
  void Function(String text)? _toClient;

  /// Says something to the client as the server would.
  void push(String text) => _toClient!(text);

  SocketOpener get opener => (url, {required onOpen, required onMessage, required onClose}) {
    opens += 1;
    final shouldFail = failFirstOpen && opens == 1;
    _toClient = onMessage;
    final socket = _Socket(
      (text) {
        received.add(text);
        String? reply;
        if (text.contains('"join"')) {
          reply = state?.call();
        } else if (text.contains('"avatar.get"')) {
          reply = picture?.call(text);
        } else if (pong && text.contains('"ping"')) {
          final m = RegExp(r'"c0":(\d+)').firstMatch(text);
          if (m != null) reply = '{"t":"pong","c0":${m.group(1)},"s1":0}';
        }
        if (reply != null) scheduleMicrotask(() => onMessage(reply!));
      },
      onClose: () => closed += 1,
    );
    scheduleMicrotask(() {
      if (shouldFail) {
        onClose(-1, false);
      } else {
        onOpen();
      }
    });
    return socket;
  };

  Iterable<String> get(String id) => received.where((t) => t.contains('"avatar.get"') && t.contains('"$id"'));
}

class _Socket implements RoomSocket {
  _Socket(this._onSend, {this.onClose});

  final void Function(String text) _onSend;
  final void Function()? onClose;

  @override
  void send(String text) => _onSend(text);

  @override
  void close(int code, String reason) => onClose?.call();
}

String _state(int protocol, String members, {String you = 'me'}) =>
    '{"t":"state","serverNow":0,"you":"$you","protocol":$protocol,'
    '"state":{"queue":[],"index":0,"phase":"idle","startedAt":0,"positionMs":0,"epoch":0},"members":$members}';

RoomClient _client(
  _Room room, {
  String? appVersion,
  String key = '',
  Duration probeTimeout = const Duration(milliseconds: 2000),
  void Function(String)? log,
}) => RoomClient(
  baseUrl: Uri.parse('https://sapoche.example'),
  roomCode: 'ABC234',
  clientId: 'device-secret',
  name: 'Me',
  clock: ClockSync(),
  nowMs: () => DateTime.now().millisecondsSinceEpoch,
  probeAuth: () async => null,
  opener: room.opener,
  create: false,
  probeTimeout: probeTimeout,
  appVersion: appVersion,
  key: key,
  log: log ?? (_) {},
);

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 50));

void main() {
  test('the version of the app goes in every join, and is left out when it is not known', () async {
    final room = _Room(state: () => _state(17, '[]'));
    final client = _client(room, appVersion: '1.26.0')..start();
    await _settle();
    client.rename('Anna');
    await _settle();
    final joins = room.received.where((t) => t.contains('"join"')).map((t) => jsonDecode(t) as Map<String, dynamic>).toList();
    expect(joins, hasLength(2));
    expect(joins.map((j) => j['app']), ['1.26.0', '1.26.0']);
    client.close();

    final bare = _Room(state: () => _state(17, '[]'));
    final older = _client(bare)..start();
    await _settle();
    expect(jsonDecode(bare.received.firstWhere((t) => t.contains('"join"'))), isNot(contains('app')));
    older.close();
  });

  test('the key in the address of the room never reaches the log', () async {
    final lines = <String>[];
    final client = _client(_Room(state: () => _state(17, '[]')), key: 's3cret', log: lines.add)..start();
    await _settle();
    expect(lines, contains('connected to wss://sapoche.example/room/ABC234'));
    expect(lines.join('\n'), isNot(contains('s3cret')));
    client.close();
  });

  test('pictures are shared and fetched once the server speaks protocol 8', () async {
    const members = '[{"id":"me","name":"Me","ready":false},{"id":"you","name":"You","ready":false,"av":"abcd1234"}]';
    final room = _Room(
      state: () => _state(8, members),
      picture: (_) => '{"t":"avatar","id":"you","av":"abcd1234","data":"UElDVA=="}',
    );
    final heard = <(String, String?, String?)>[];
    final client = _client(room);
    client.onAvatar = (id, av, data, _) => heard.add((id, av, data));
    client.setAvatar('TUlORQ==');
    client.start();
    await _settle();
    expect(heard, [('you', 'abcd1234', 'UElDVA==')]);
    expect(room.received.any((t) => t.contains('"avatar.set"') && t.contains('TUlORQ==')), isTrue);
    expect(room.get('you'), hasLength(1));
    expect(room.get('me'), isEmpty, reason: 'its own picture is not asked for');
    client.close();
  });

  test('its own picture is not asked for when the room lists it by a public id', () async {
    const members = '[{"id":"a1b2c3d4e5f60718","name":"Me","ready":false,"av":"ffff0000"},'
        '{"id":"you","name":"You","ready":false,"av":"abcd1234"}]';
    final room = _Room(state: () => _state(9, members, you: 'a1b2c3d4e5f60718'));
    final client = _client(room)..start();
    await _settle();
    expect(room.get('you'), hasLength(1));
    expect(room.get('a1b2c3d4e5f60718'), isEmpty);
    client.close();
  });

  test('an older server is sent no pictures, which it would answer with an error', () async {
    final room = _Room(state: () => _state(7, '[{"id":"you","name":"You","ready":false,"av":"abcd1234"}]'));
    final client = _client(room)
      ..setAvatar('TUlORQ==')
      ..start();
    await _settle();
    expect(room.received.where((t) => t.contains('avatar')), isEmpty);
    client.close();
  });

  test('a picture is fetched again only when its fingerprint changed, and dropped when it is taken away', () async {
    String members(String extra, {bool ready = false}) => '[{"id":"you","name":"You","ready":$ready$extra}]';
    final room = _Room(state: () => _state(8, members(',"av":"aaaa0001"')));
    final heard = <(String, String?, String?)>[];
    final client = _client(room);
    client.onAvatar = (id, av, data, _) => heard.add((id, av, data));
    client.start();
    await _settle();
    expect(room.get('you'), hasLength(1));

    // Somebody becomes ready: the list is told again with the same picture
    room.push('{"t":"members","members":${members(',"av":"aaaa0001"', ready: true)}}');
    await _settle();
    expect(room.get('you'), hasLength(1), reason: 'the same picture is not fetched twice');

    room.push('{"t":"members","members":${members(',"av":"aaaa0002"', ready: true)}}');
    await _settle();
    expect(room.get('you'), hasLength(2), reason: 'a new picture is');

    room.push('{"t":"members","members":${members('', ready: true)}}');
    await _settle();
    expect(heard, [('you', null, null)], reason: 'taking the picture away is told');
    client.close();
  });

  group('the notices of the chat', () {
    const push = '{"t":"push.set","sub":{"endpoint":"https://fcm.googleapis.com/x","keys":{"p256dh":"a","auth":"b"}},"room":"ABC234"}';
    Iterable<String> pushes(_Room room) => room.received.where((t) => t.contains('"push.'));

    test('are asked for once per connection, after the server has said it is of protocol 13', () async {
      final room = _Room(state: () => _state(13, '[]'));
      final client = _client(room)..setPush(push);
      client.start();
      await _settle();
      expect(pushes(room), [push]);
      client.close();
    });

    test('are not asked of a server that does not know them', () async {
      final room = _Room(state: () => _state(12, '[]'));
      final client = _client(room)..setPush(push);
      client.start();
      await _settle();
      expect(pushes(room), isEmpty);
      client.close();
    });

    test('are asked for at once when the person turns them on in the room, and taken back when they turn them off', () async {
      final room = _Room(state: () => _state(13, '[]'));
      final client = _client(room);
      client.start();
      await _settle();
      client.setPush(push);
      expect(pushes(room), [push]);
      client.setPush(null);
      expect(pushes(room).last, '{"t":"push.clear"}');
      client.setPush(null);
      expect(pushes(room), hasLength(2), reason: 'there is nothing to take back the second time');
      client.close();
    });
  });

  group('reconnectNow probe', () {
    test('keeps a healthy socket when the probe is answered', () async {
      final lines = <String>[];
      final room = _Room(state: () => _state(17, '[]'), pong: true);
      final client = _client(room, key: 's3cret', probeTimeout: const Duration(milliseconds: 120), log: lines.add)..start();
      await _settle();
      expect(room.opens, 1);

      client.reconnectNow();
      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(room.opens, 1, reason: 'a healthy connection must not be dropped');
      expect(lines, contains('network changed, probing the connection'));
      expect(lines.any((l) => l.startsWith('connection answered the probe in ') && l.endsWith('ms, keeping it')), isTrue);
      final probeLog = lines.where((l) => l.contains('probe')).join('\n');
      expect(probeLog, isNot(contains('sapoche.example')));
      expect(probeLog, isNot(contains('s3cret')));
      expect(probeLog, isNot(contains('ABC234')));
      client.close();
    });

    test('drops a stalled socket after the probe times out and reconnects at once', () async {
      final lines = <String>[];
      final room = _Room(state: () => _state(17, '[]'), pong: false);
      final client = _client(room, probeTimeout: const Duration(milliseconds: 100), log: lines.add)..start();
      await _settle();
      expect(room.opens, 1);

      client.reconnectNow();
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(room.opens, 1, reason: 'still waiting for the probe');
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(room.opens, 2, reason: 'stalled socket replaced right after timeout without backoff');
      expect(lines, contains('connection did not answer the probe in 100ms, reconnecting now'));
      client.close();
    });

    test('wakes a client waiting in backoff immediately', () async {
      final room = _Room(state: () => _state(17, '[]'))..failFirstOpen = true;
      final client = _client(room)..start();
      await _settle();
      expect(room.opens, 1);

      client.reconnectNow();
      await _settle();
      expect(room.opens, 2, reason: 'woke up before the 1000ms backoff');
      expect(client.connection, Connection.connected);
      client.close();
    });
  });
}
