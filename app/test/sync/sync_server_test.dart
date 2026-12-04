import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/recap/recap_rows.dart';
import 'package:sapoche/data/sync/recap_sync.dart';
import 'package:sapoche/data/sync/sync_client.dart';
import 'package:sapoche/data/sync/sync_crypto.dart';

import 'sync_harness.dart';

/// Two phones over HTTP against a real Worker (`wrangler dev --local`): `SYNC_SERVER=http://127.0.0.1:8787 SYNC_KEY=<the
/// ROOM_KEY it was started with> flutter test test/sync/sync_server_test.dart`. Skipped without them, as it needs a server.
void main() {
  final server = const String.fromEnvironment('SYNC_SERVER');
  final key = const String.fromEnvironment('SYNC_KEY');

  test('two phones sync through the real server', skip: server.isEmpty ? 'SYNC_SERVER is not set' : null, () async {
    SyncTransport wire() => HttpSyncTransport(server: () => server, headers: () async => {'X-Sapoche-Key': key}, client: http.Client());
    final clock = Clock();
    final a = Phone('A', FakeServer(), clock, transport: wire());
    final b = Phone('B', FakeServer(), clock, transport: wire());
    a.store
      ..setLiked(song('x'), true)
      ..setLiked(song('y'), true)
      ..createPlaylist('Road', [song('x'), song('y')])
      ..recordListen(song('x'));
    expect(await a.sync.enable(), isNull);
    expect(await b.sync.join(a.sync.key!), isNull);
    expectSame(a, b);
    b.store.setLiked(song('x'), false);
    b.store.addToPlaylist(b.store.playlists().single.id, [song('z')]);
    await b.syncNow();
    await a.syncNow();
    expectSame(a, b);
    expect(a.likes, {'y'});
    expect(a.playlists, {'Road': ['x', 'y', 'z']});
    // The server keeps an older copy at most every few hours, so a short test has none to put back
    expect(await a.sync.versions(), isA<List<SyncVersion>>());
    await a.sync.disable(deleteRemote: true);
  });

  test('two devices put their statistics together through the real server, and it is taken off with the library', skip: server.isEmpty ? 'SYNC_SERVER is not set' : null, () async {
    SyncTransport wire() => HttpSyncTransport(server: () => server, headers: () async => {'X-Sapoche-Key': key}, client: http.Client());
    final transport = wire();
    final shared = SyncKey.generate();
    RecapSync device(String id, int plays, [SyncTransport? t]) => RecapSync(
      ownRows: () async => RecapRows(
        days: [RecapDay(day: '2026-12-01', videoId: 'v${id}xxxxxxxxx'.substring(0, 11), plays: plays, ms: plays * 200000, roomMs: 0, firstAt: 1)],
        tracks: {'v${id}xxxxxxxxx'.substring(0, 11): Track(videoId: 'v${id}xxxxxxxxx'.substring(0, 11), title: 'T$id', artist: 'A', durMs: 200000)},
        exactSince: 1,
      ),
      clearOwn: () async {},
      key: () => shared,
      transport: t ?? transport,
      store: _Memory(),
      offload: false,
    );
    final a = device('a', 3);
    final b = device('b', 5);
    await a.sync('open');
    await b.sync('open');
    expect(await a.sync('open'), isTrue, reason: 'a hears of b');
    final rows = await a.rows();
    expect(rows.days.map((d) => d.plays).toList()..sort(), [3, 5]);
    expect(rows.devices, 2);
    // The same two again: the server says 412 to a stale write and the retry makes it right
    await b.sync('open');
    await a.sync('open');
    expect((await a.rows()).days.length, 2);
    // Gone with the library
    final secrets = await shared.deriveRecap();
    expect(await transport.get(secrets.docId), isNotNull);
    await transport.delete(secrets.docId, secrets.token);
    expect(await transport.get(secrets.docId), isNull);
  });
}

class _Memory implements RecapStateStore {
  String? text;

  @override
  Future<String?> read() async => text;

  @override
  Future<void> write(String text) async => this.text = text;
}
