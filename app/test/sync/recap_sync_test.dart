import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/log_line.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/recap/recap_rows.dart';
import 'package:sapoche/data/sync/recap_doc.dart';
import 'package:sapoche/data/sync/recap_sync.dart';
import 'package:sapoche/data/sync/sync_client.dart';
import 'package:sapoche/data/sync/sync_crypto.dart';

import 'sync_harness.dart';

// The figures below are worked out by hand from the rows each test makes, not read back from the code.

class _Memory implements RecapStateStore {
  String? text;
  var writes = 0;

  @override
  Future<String?> read() async => text;

  @override
  Future<void> write(String text) async {
    this.text = text;
    writes++;
  }
}

/// A device: the rows its native side would hold, and the sync that keeps them with the others'.
class _Phone {
  _Phone(this.server, this.keyOf, {int Function()? now, _Memory? store}) : store = store ?? _Memory(), _now = now ?? (() => clock) {
    sync = RecapSync(
      ownRows: () async => rows,
      clearOwn: () async {
        rows = RecapRows(exactSince: _now());
        clears++;
      },
      key: () => keyOf.key,
      transport: server,
      store: this.store,
      nowMs: _now,
      offload: false,
    );
  }

  static var clock = 1000000;

  final FakeServer server;
  final _Key keyOf;
  final _Memory store;
  final int Function() _now;
  late RecapSync sync;
  RecapRows rows = const RecapRows(exactSince: 1000);
  var clears = 0;

  /// This phone hears [plays] plays of [id] on [day].
  void hear(String day, String id, {int plays = 1, int ms = 200000, int roomMs = 0}) {
    final days = [...rows.days];
    final i = days.indexWhere((d) => d.day == day && d.videoId == id);
    final was = i < 0 ? null : days[i];
    final next = RecapDay(day: day, videoId: id, plays: (was?.plays ?? 0) + plays, ms: (was?.ms ?? 0) + ms, roomMs: (was?.roomMs ?? 0) + roomMs, firstAt: was?.firstAt ?? 5000);
    if (i < 0) {
      days.add(next);
    } else {
      days[i] = next;
    }
    rows = RecapRows(
      days: days,
      hours: rows.hours,
      rooms: rows.rooms,
      backfill: rows.backfill,
      tracks: {...rows.tracks, id: Track(videoId: id, title: 'Song $id', artist: 'Artist', durMs: 200000)},
      exactSince: rows.exactSince,
    );
  }

  /// The plays of [id] over all the days, as the report would add them up.
  Future<int> plays(String id) async => (await sync.rows()).days.where((d) => d.videoId == id).fold<int>(0, (a, d) => a + d.plays);

  Future<int> totalMs() async => (await sync.rows()).days.fold<int>(0, (a, d) => a + d.ms);
}

class _Key {
  SyncKey? key = SyncKey.generate();
}

void main() {
  group('the document', () {
    test('makes the same text for the same statistics, whatever the order they were put in', () {
      final a = RecapDoc(epoch: 2)
        ..parts['b'] = RecapPart(days: [RecapDay(day: '2026-12-01', videoId: 'x', plays: 1, ms: 5, roomMs: 0)])
        ..parts['a'] = const RecapPart();
      final b = RecapDoc(epoch: 2)
        ..parts['a'] = const RecapPart()
        ..parts['b'] = RecapPart(days: [RecapDay(day: '2026-12-01', videoId: 'x', plays: 1, ms: 5, roomMs: 0)]);
      expect(jsonEncode(a.toJson()), jsonEncode(b.toJson()));
    });

    test('is read back as it was written, every figure of every row', () {
      final part = RecapPart(
        epoch: 3,
        until: 99,
        exactSince: 7,
        days: [RecapDay(day: '2026-12-01', videoId: 'x', plays: 2, ms: 400, roomMs: 100, firstAt: 50)],
        hours: [const RecapHour(day: '2026-12-01', hour: 23, ms: 400)],
        rooms: [const RecapRoom(day: '2026-12-01', roomKey: 'k', memberId: 'u1', name: 'Ann', ms: 60000, added: 2)],
        backfill: [const RecapBackfill(videoId: 'y', playedAt: 123)],
      );
      final doc = RecapDoc(epoch: 3, parts: {'dev': part}, tracks: {'x': const Track(videoId: 'x', title: 'T', artist: 'A', durMs: 1000, thumb: 'u', year: '1999')});
      final back = RecapDoc.fromJson((jsonDecode(jsonEncode(doc.toJson())) as Map).cast<String, Object?>());
      expect(jsonEncode(back.toJson()), jsonEncode(doc.toJson()));
      expect(back.tracks['x']!.year, '1999');
      expect(back.parts['dev']!.rooms.single.name, 'Ann');
    });

    test('a document that is not one, or is of a newer kind, is a FormatException and nothing else', () {
      expect(() => RecapDoc.fromJson({'v': 2, 'parts': {}}), throwsFormatException);
      expect(() => RecapDoc.fromJson({'parts': {}}), throwsFormatException);
      expect(() => RecapDoc.fromJson({'v': 1, 'parts': {'a': 'text'}}), throwsFormatException);
      expect(() => RecapDoc.fromJson({'v': 1, 'parts': {'a': {'days': [['2026-12-01']]}}}), throwsFormatException);
      expect(() => RecapDoc.fromJson({'v': 1, 'tracks': {'a': 5}}), throwsFormatException);
    });

    test('the same device twice takes the larger figure of each, so that putting a copy in again adds nothing', () {
      RecapDay day(int plays, int ms, [int? first]) => RecapDay(day: '2026-12-01', videoId: 'x', plays: plays, ms: ms, roomMs: ms ~/ 2, firstAt: first);
      final older = RecapPart(until: 1, exactSince: 500, days: [day(2, 400, 70)], backfill: const [RecapBackfill(videoId: 'y', playedAt: 5)]);
      final newer = RecapPart(until: 2, exactSince: 300, days: [day(3, 300, 40)], backfill: const [RecapBackfill(videoId: 'y', playedAt: 5), RecapBackfill(videoId: 'z', playedAt: 6)]);
      final merged = RecapPart.merge(older, newer);
      expect((merged.days.single.plays, merged.days.single.ms, merged.days.single.roomMs, merged.days.single.firstAt), (3, 400, 200, 40));
      expect(merged.exactSince, 300);
      expect(merged.backfill.length, 2);
      expect(merged.until, 2);
      expect(RecapPart.merge(merged, newer).sameContent(merged), isTrue);
      expect(RecapPart.merge(merged, merged).sameContent(merged), isTrue);
    });

    test('adding up parts sums the same song of the same day and counts the devices that hold something', () {
      RecapPart part(int plays) => RecapPart(
        exactSince: plays * 100,
        days: [RecapDay(day: '2026-12-01', videoId: 'x', plays: plays, ms: plays * 1000, roomMs: 0, firstAt: 900 - plays)],
        hours: [RecapHour(day: '2026-12-01', hour: 8, ms: plays * 1000)],
      );
      final doc = RecapDoc(parts: {'a': part(1), 'b': part(2), 'c': const RecapPart(exactSince: 1)});
      final rows = doc.rows(recording: true);
      expect(rows.days.single.plays, 3);
      expect(rows.days.single.ms, 3000);
      expect(rows.days.single.firstAt, 898);
      expect(rows.hours.single.ms, 3000);
      // The empty part does not pull the date back to its own
      expect(rows.exactSince, 100);
      expect(rows.devices, 2);
    });
  });

  group('a person with one device', () {
    test('without a key nothing goes anywhere and the rows are the native ones, as they were before', () async {
      final server = FakeServer();
      final p = _Phone(server, _Key()..key = null);
      p.hear('2026-12-01', 'a');
      await p.sync.load();
      expect(await p.sync.sync('open'), isFalse);
      expect(identical(await p.sync.rows(), p.rows), isTrue);
      expect(server.gets + server.puts, 0);
      expect((await p.sync.rows()).devices, 1);
    });

    test('with a key its statistics go up, once, and a second run with nothing new puts nothing', () async {
      final server = FakeServer();
      final p = _Phone(server, _Key());
      p.hear('2026-12-01', 'a');
      await p.sync.sync('open');
      expect(server.puts, 1);
      await p.sync.sync('open');
      expect(server.puts, 1, reason: 'nothing changed');
      p.hear('2026-12-01', 'a');
      await p.sync.sync('open');
      expect(server.puts, 2);
    });

    test('a person who has heard nothing makes no document', () async {
      final server = FakeServer();
      final p = _Phone(server, _Key());
      await p.sync.sync('open');
      expect(server.puts, 0);
    });

    test('what the server holds is sealed: the same key opens it, another does not, and it is not a library', () async {
      final server = FakeServer();
      final keys = _Key();
      final p = _Phone(server, keys);
      p.hear('2026-12-01', 'a');
      await p.sync.sync('open');
      final recap = await keys.key!.deriveRecap();
      final library = await keys.key!.derive();
      expect(recap.docId, isNot(library.docId));
      expect(recap.token, isNot(library.token));
      expect(server.blobs.keys, [recap.docId]);
      final json = await SyncSeal.openJson(server.blobs[recap.docId]!, recap);
      expect(RecapDoc.fromJson(json).parts.length, 1);
      await expectLater(SyncSeal.openJson(server.blobs[recap.docId]!, await SyncKey.generate().deriveRecap()), throwsFormatException);
      // Nothing of the kind can be passed off for a library, nor the other way
      await expectLater(SyncSeal.open(server.blobs[recap.docId]!, recap), throwsFormatException);
      expect(server.blobs[recap.docId]!.length, lessThan(2000));
      expect(utf8.decode(server.blobs[recap.docId]!, allowMalformed: true), isNot(contains('Song a')));
    });
  });

  group('three devices of one person', () {
    test('each ends with the same figures, every run after that changes nothing, and nothing is counted twice', () async {
      final server = FakeServer();
      final keys = _Key();
      final a = _Phone(server, keys)..hear('2026-12-01', 'x', plays: 2, ms: 400000);
      final b = _Phone(server, keys)
        ..hear('2026-12-01', 'x', plays: 1, ms: 200000)
        ..hear('2026-12-02', 'y');
      final c = _Phone(server, keys)..hear('2026-12-03', 'z', plays: 4, ms: 800000);
      for (var round = 0; round < 3; round++) {
        for (final p in [a, b, c]) {
          await p.sync.sync('open');
        }
      }
      for (final p in [a, b, c]) {
        expect(await p.plays('x'), 3, reason: 'a and b both heard it that day');
        expect(await p.plays('y'), 1);
        expect(await p.plays('z'), 4);
        expect(await p.totalMs(), 400000 + 200000 + 200000 + 800000);
        expect((await p.sync.rows()).devices, 3);
      }
      final puts = server.puts;
      for (final p in [a, b, c]) {
        await p.sync.sync('open');
      }
      expect(server.puts, puts, reason: 'a run with nothing new puts nothing');
    });

    test('the songs of the others come with their names, though this device never heard them', () async {
      final server = FakeServer();
      final keys = _Key();
      final a = _Phone(server, keys)..hear('2026-12-01', 'x');
      final b = _Phone(server, keys)..hear('2026-12-01', 'y');
      await a.sync.sync('open');
      await b.sync.sync('open');
      await a.sync.sync('open');
      expect((await a.sync.rows()).tracks.keys.toSet(), {'x', 'y'});
      expect((await a.sync.rows()).tracks['y']!.title, 'Song y');
    });

    test('two phones that write at the same moment lose nothing: the later one starts over on what it finds', () async {
      final server = FakeServer();
      final keys = _Key();
      final a = _Phone(server, keys)..hear('2026-12-01', 'x');
      final b = _Phone(server, keys)..hear('2026-12-01', 'y');
      await a.sync.sync('open');
      // b has read the document and is about to write; a writes first
      server.beforePut = () async {
        a.hear('2026-12-02', 'w');
        await a.sync.sync('open');
      };
      await b.sync.sync('open');
      await a.sync.sync('open');
      for (final p in [a, b]) {
        expect({for (final d in (await p.sync.rows()).days) d.videoId}, {'x', 'y', 'w'});
      }
    });

    test('the rows of a part added since a phone last ran show at its next run and tell the page to read again', () async {
      final server = FakeServer();
      final keys = _Key();
      final a = _Phone(server, keys)..hear('2026-12-01', 'x');
      final b = _Phone(server, keys);
      await a.sync.sync('open');
      await b.sync.load();
      var told = 0;
      b.sync.addListener(() => told++);
      expect(await b.sync.sync('open'), isTrue);
      expect(told, 1);
      expect(await b.sync.sync('open'), isFalse, reason: 'nothing new now');
      expect(told, 1);
    });
  });

  group('a new phone, a phone set up again', () {
    test('a phone that was wiped starts its own part from nothing and the old one is not lost nor counted twice', () async {
      final server = FakeServer();
      final keys = _Key();
      final old = _Phone(server, keys)..hear('2026-12-01', 'x', plays: 3, ms: 600000);
      await old.sync.sync('open');
      // The same phone after the app was deleted: a new id, nothing counted, the same key
      final fresh = _Phone(server, keys);
      await fresh.sync.load();
      await fresh.sync.sync('start');
      expect(await fresh.plays('x'), 3);
      fresh.hear('2026-12-05', 'x');
      fresh.hear('2026-12-05', 'n');
      await fresh.sync.sync('open');
      await fresh.sync.sync('open');
      expect(await fresh.plays('x'), 4);
      expect(await fresh.plays('n'), 1);
      // And again from yet another phone
      final third = _Phone(server, keys);
      await third.sync.sync('start');
      expect(await third.plays('x'), 4);
      expect((await third.sync.rows()).devices, 2);
    });

    test('the state that is kept is read back after the app was closed', () async {
      final server = FakeServer();
      final keys = _Key();
      final a = _Phone(server, keys)..hear('2026-12-01', 'x');
      final b = _Phone(server, keys)..hear('2026-12-01', 'y');
      await a.sync.sync('open');
      await b.sync.sync('open');
      await a.sync.sync('open');
      // The app of a is closed and opened: the server is not reachable
      final again = _Phone(server, keys, store: a.store)..rows = a.rows;
      server.down = SyncFailure.offline;
      await again.sync.load();
      expect({for (final d in (await again.sync.rows()).days) d.videoId}, {'x', 'y'}, reason: 'what the other device sent is kept on this one');
    });
  });

  group('clearing', () {
    test('a clearing on one device clears the others at their next run, and what is heard after is counted', () async {
      final server = FakeServer();
      final keys = _Key();
      final a = _Phone(server, keys)..hear('2026-12-01', 'x');
      final b = _Phone(server, keys)..hear('2026-12-01', 'y');
      final c = _Phone(server, keys)..hear('2026-12-01', 'z');
      for (final p in [a, b, c, a, b]) {
        await p.sync.sync('open');
      }
      // a clears (the native side first, then the sync is told), and c is not on the network
      a.rows = RecapRows(exactSince: 9000);
      await a.sync.cleared();
      await a.sync.sync('open');
      expect(await a.plays('y'), 0);
      expect((await a.sync.rows()).devices, 1);
      await b.sync.sync('open');
      expect(b.clears, 1, reason: 'b was told');
      expect(await b.plays('y'), 0);
      expect(await b.plays('x'), 0);
      b.hear('2026-12-07', 'b1');
      await b.sync.sync('open');
      await c.sync.sync('open');
      expect(c.clears, 1);
      expect({for (final d in (await c.sync.rows()).days) d.videoId}, {'b1'});
      await a.sync.sync('open');
      expect({for (final d in (await a.sync.rows()).days) d.videoId}, {'b1'});
    });

    test('a device that clears with nothing synced yet does not clear the others when it joins their library', () async {
      final server = FakeServer();
      final keys = _Key();
      final a = _Phone(server, keys)..hear('2026-12-01', 'x');
      await a.sync.sync('open');
      final other = _Key()..key = null;
      final newcomer = _Phone(server, other)..hear('2026-12-02', 'n');
      await newcomer.sync.load();
      await newcomer.sync.cleared();
      newcomer.rows = RecapRows(exactSince: 9000);
      newcomer.hear('2026-12-03', 'm');
      other.key = keys.key;
      await newcomer.sync.sync('start');
      await a.sync.sync('open');
      expect(a.clears, 0, reason: 'a clearing from before the library was joined is no business of the others');
      expect({for (final d in (await a.sync.rows()).days) d.videoId}, {'x', 'm'});
    });

    test('clearing with the key off clears what was restored from a file too, and keeps the rest of the numbers sane', () async {
      final server = FakeServer();
      final keys = _Key()..key = null;
      final src = _Phone(server, _Key())..hear('2026-12-01', 'x');
      final file = await _fileOf(src);
      final p = _Phone(server, keys)..hear('2026-12-02', 'y');
      await p.sync.restore(file);
      expect(await p.plays('x'), 1);
      await p.sync.cleared();
      expect(await p.plays('x'), 0);
    });
  });

  group('the backup file', () {
    test('putting the same file in twice, or after the server, counts nothing twice', () async {
      final server = FakeServer();
      final keys = _Key();
      final old = _Phone(server, keys)..hear('2026-12-01', 'x', plays: 2, ms: 400000);
      final file = await _fileOf(old);
      final fresh = _Phone(server, _Key()..key = null);
      final first = await fresh.sync.restore(file);
      expect((first.devices, first.added), (1, 1));
      final second = await fresh.sync.restore(file);
      expect(second.added, 0);
      expect(await fresh.plays('x'), 2);
      // Now the person turns sync on, and the old phone had put its part up too
      await old.sync.sync('open');
      keys.key = keys.key;
      final withKey = _Key()..key = keys.key;
      final same = _Phone(server, withKey, store: fresh.store)..rows = fresh.rows;
      await same.sync.load();
      await same.sync.sync('start');
      expect(await same.plays('x'), 2);
      await same.sync.restore(file);
      expect(await same.plays('x'), 2);
    });

    test('the part of this very device in a file is left out: its own store knows more than the file', () async {
      final server = FakeServer();
      final p = _Phone(server, _Key()..key = null)..hear('2026-12-01', 'x');
      final file = (await p.sync.backup())!.text;
      p.hear('2026-12-01', 'x');
      final result = await p.sync.restore(file);
      expect(result.added, 0);
      expect(await p.plays('x'), 2);
    });

    test('a file with nothing in it is no file, and one that is not ours is refused without harm', () async {
      final server = FakeServer();
      final p = _Phone(server, _Key()..key = null);
      expect(await p.sync.backup(), isNull);
      p.hear('2026-12-01', 'x');
      await expectLater(p.sync.restore('not base64 at all'), throwsFormatException);
      await expectLater(p.sync.restore(base64Encode(utf8.encode('{"v":1}'))), throwsFormatException);
      expect(await p.plays('x'), 1);
    });

    test('a file taken before a clearing is put in as the statistics stand now', () async {
      final server = FakeServer();
      final keys = _Key();
      final old = _Phone(server, keys)..hear('2026-12-01', 'x');
      await old.sync.sync('open');
      final file = await _fileOf(old);
      final me = _Phone(server, keys);
      await me.sync.sync('start');
      await me.sync.cleared();
      await me.sync.sync('open');
      expect(await me.plays('x'), 0);
      await me.sync.restore(file);
      expect(await me.plays('x'), 1, reason: 'the person put it back on purpose');
    });
  });

  group('what the server may do', () {
    test('an unreachable server is a line in the log: the page still reads', () async {
      final server = FakeServer()..down = SyncFailure.offline;
      final p = _Phone(server, _Key())..hear('2026-12-01', 'x');
      expect(await p.sync.sync('open'), isFalse);
      expect(await p.plays('x'), 1);
    });

    test('a document that cannot be opened is not written over', () async {
      final server = FakeServer();
      final keys = _Key();
      final a = _Phone(server, keys)..hear('2026-12-01', 'x');
      await a.sync.sync('open');
      final id = (await keys.key!.deriveRecap()).docId;
      final saved = server.blobs[id]!;
      server.blobs[id] = (saved.sublist(0)..[saved.length - 1] ^= 1);
      final puts = server.puts;
      final b = _Phone(server, keys)..hear('2026-12-02', 'y');
      expect(await b.sync.sync('open'), isFalse);
      expect(server.puts, puts);
      expect(await b.plays('y'), 1);
    });

    test('a document of a newer kind is not written over either', () async {
      final server = FakeServer();
      final keys = _Key();
      final secrets = await keys.key!.deriveRecap();
      server.blobs[secrets.docId] = await SyncSeal.sealJson({'v': 2, 'parts': {}}, secrets);
      server.tokens[secrets.docId] = secrets.token;
      final p = _Phone(server, keys)..hear('2026-12-01', 'x');
      final puts = server.puts;
      expect(await p.sync.sync('open'), isFalse);
      expect(server.puts, puts);
    });

    test('a library that was replaced by one under a new key does not get statistics put in the old address', () async {
      final server = FakeServer();
      final keys = _Key();
      final secrets = await keys.key!.deriveRecap();
      server.retired.add(secrets.docId);
      final p = _Phone(server, keys)..hear('2026-12-01', 'x');
      expect(await p.sync.sync('open'), isFalse);
      expect(server.blobs, isEmpty);
    });

    test('a new key carries what the device holds of the others to the new document', () async {
      final server = FakeServer();
      final keys = _Key();
      final a = _Phone(server, keys)..hear('2026-12-01', 'x');
      final b = _Phone(server, keys)..hear('2026-12-01', 'y');
      await a.sync.sync('open');
      await b.sync.sync('open');
      await a.sync.sync('open');
      keys.key = SyncKey.generate();
      await a.sync.sync('start');
      final fresh = _Phone(server, keys);
      await fresh.sync.sync('start');
      expect({for (final d in (await fresh.sync.rows()).days) d.videoId}, {'x', 'y'});
    });
  });

  group('the diary', () {
    test('tells what was done and why it was not, and nothing of the people, the songs, the key or the addresses', () async {
      final lines = <String>[];
      AppLog.attach((line, {String tag = '', LogLevel? level}) async => lines.add('${level?.name ?? ''} $tag $line'));
      final server = FakeServer();
      final keys = _Key();
      final a = _Phone(server, keys)..hear('2026-12-01', 'x');
      a.rows = RecapRows(
        days: a.rows.days,
        tracks: a.rows.tracks,
        exactSince: 1,
        rooms: const [RecapRoom(day: '2026-12-01', roomKey: 'roomkeyhash', memberId: 'u1', name: 'Ann Secret', ms: 600000, added: 1)],
      );
      final b = _Phone(server, keys)..hear('2026-12-02', 'y');
      await a.sync.sync('open');
      await b.sync.sync('open');
      await a.sync.sync('open');
      final file = (await a.sync.backup())!.text;
      await _Phone(server, _Key()..key = null).sync.restore(file);
      a.rows = RecapRows(exactSince: 9);
      await a.sync.cleared();
      await a.sync.idle;
      await b.sync.sync('open');
      server.down = SyncFailure.offline;
      await a.sync.sync('open');
      server.down = null;
      final id = (await keys.key!.deriveRecap());
      final all = lines.join('\n');
      expect(all, contains('recap doc pushed'));
      expect(all, contains('recap doc pulled devices='));
      expect(all, contains('recap in backup: devices='));
      expect(all, contains('recap restored from file: devices='));
      expect(all, contains('cleared (this device'));
      expect(all, contains('cleared on another device'));
      expect(all, contains('recap doc skipped: offline'));
      for (final secret in ['Ann Secret', 'Song', 'Artist', 'roomkeyhash', keys.key!.code, keys.key!.display, id.docId, id.token, 'u1']) {
        expect(all, isNot(contains(secret)), reason: secret);
      }
      // K for milestones, W for what was skipped
      expect(lines.where((l) => l.contains('recap doc skipped')).every((l) => l.startsWith('warn')), isTrue);
    });
  });

  group('when it runs', () {
    test('leaving the app runs it once an hour at most, coming back once a day, the page once in five minutes', () async {
      final server = FakeServer();
      var now = 1800000000000;
      final p = _Phone(server, _Key(), now: () => now)..hear('2026-12-01', 'x');
      await p.sync.load();
      // load() starts the first run
      await p.sync.idle;
      final gets = server.gets;
      expect(gets, 1);
      now += 30 * 60000;
      p.sync.appMoved(resumed: false);
      await p.sync.idle;
      expect(server.gets, gets, reason: 'half an hour is too soon to leave');
      now += 31 * 60000;
      p.sync.appMoved(resumed: false);
      await p.sync.idle;
      expect(server.gets, gets + 1);
      p.sync.appMoved(resumed: true);
      await p.sync.idle;
      expect(server.gets, gets + 1, reason: 'a day has not passed');
      expect(await p.sync.pageOpened(), isFalse);
      expect(server.gets, gets + 1, reason: 'the page asked a moment ago');
      now += 6 * 60000;
      await p.sync.pageOpened();
      expect(server.gets, gets + 2);
      now += 25 * 3600000;
      p.sync.appMoved(resumed: true);
      await p.sync.idle;
      expect(server.gets, gets + 3);
    });

    test('a part that has not been written for a month is written again, so that the server does not let it expire', () async {
      final server = FakeServer();
      var now = 1800000000000;
      final p = _Phone(server, _Key(), now: () => now)..hear('2026-12-01', 'x');
      await p.sync.sync('open');
      expect(server.puts, 1);
      now += 29 * 86400000;
      await p.sync.sync('open');
      expect(server.puts, 1, reason: 'nothing changed and it is still fresh');
      now += 2 * 86400000;
      await p.sync.sync('open');
      expect(server.puts, 2, reason: 'a month has passed');
      await p.sync.sync('open');
      expect(server.puts, 2);
    });

    test('runs that come while one is going wait for it and make no second request', () async {
      final server = FakeServer();
      final p = _Phone(server, _Key())..hear('2026-12-01', 'x');
      final one = p.sync.sync('open');
      final two = p.sync.sync('page');
      await Future.wait([one, two]);
      expect(server.gets, 1);
    });
  });

  group('beside the library', () {
    test('the statistics follow a library that is started or joined, without being asked', () async {
      final server = FakeServer();
      final clock = Clock();
      final (lib, stats) = await _both(server, clock);
      stats.hear('2026-12-01', 'x');
      expect(server.puts, 0, reason: 'no library, no statistics on the server');
      await lib.sync.enable();
      await stats.sync.idle;
      for (var i = 0; i < 50 && server.blobs.length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(server.blobs.length, 2, reason: 'the library and the statistics');
      // A second phone joins with the key, and has the first one's statistics soon after
      final (lib2, stats2) = await _both(server, clock);
      await lib2.sync.join(lib.sync.key!);
      for (var i = 0; i < 50 && await stats2.plays('x') == 0; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(await stats2.plays('x'), 1);
    });

    test('turning the library off with its copy on the server takes the statistics off too, and a new key closes the old address', () async {
      final server = FakeServer();
      final clock = Clock();
      final (lib, stats) = await _both(server, clock);
      stats.hear('2026-12-01', 'x');
      await lib.sync.enable();
      for (var i = 0; i < 50 && server.blobs.length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(server.blobs.length, 2);
      await lib.sync.disable(deleteRemote: true);
      expect(server.blobs, isEmpty);
      // Without deleting, the server keeps them for the other phones
      await lib.sync.enable();
      for (var i = 0; i < 50 && server.blobs.length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final old = lib.sync.key!;
      final rekeyed = await lib.sync.rekey();
      expect(rekeyed, isNotNull);
      await lib.sync.retire(old);
      final secrets = await old.deriveRecap();
      expect(server.retired, contains(secrets.docId));
      expect(server.blobs.containsKey(secrets.docId), isFalse);
    });

    test('a device whose own store knows less than the server holds of it (restored from an old copy) does not take figures back', () async {
      final server = FakeServer();
      final keys = _Key();
      final p = _Phone(server, keys)..hear('2026-12-01', 'x', plays: 5, ms: 1000000);
      await p.sync.sync('open');
      // The same device, with the same state, but a store that came back from an older copy
      final back = _Phone(server, keys, store: p.store)..hear('2026-12-01', 'x', plays: 2, ms: 400000);
      await back.sync.load();
      await back.sync.sync('open');
      final other = _Phone(server, keys);
      await other.sync.sync('start');
      expect(await other.plays('x'), 5);
    });
  });

  group('size', () {
    test('a year of heavy listening on one device is far below what the server takes', () async {
      final server = FakeServer();
      final keys = _Key();
      final p = _Phone(server, keys);
      final days = <RecapDay>[];
      final hours = <RecapHour>[];
      final tracks = <String, Track>{};
      var n = 0;
      for (var d = 0; d < 365; d++) {
        final day = DateTime.utc(2026).add(Duration(days: d));
        final label = '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
        for (var s = 0; s < 40; s++) {
          // Plenty of songs heard once, some again and again
          final id = s < 10 ? 'fav${s % 7}xxxxxxx' : 'song${(n++ % 3000).toString().padLeft(7, '0')}';
          days.add(RecapDay(day: label, videoId: id.padRight(11, 'x').substring(0, 11), plays: 1 + s % 3, ms: 190000 + s * 1000, roomMs: s % 5 == 0 ? 60000 : 0, firstAt: 1764000000000 + d * 86400000 + s * 1000));
          tracks[id.padRight(11, 'x').substring(0, 11)] = Track(
            videoId: id.padRight(11, 'x').substring(0, 11),
            title: 'A song title of a typical length $s',
            artist: 'An artist name ${s % 90}',
            thumb: 'https://lh3.googleusercontent.com/${id}abcdefghijklmnopqrstuvwxyz0123456789=w226-h226-l90-rj',
            durMs: 200000,
            year: '2019',
          );
        }
        for (var h = 7; h < 24; h++) {
          hours.add(RecapHour(day: label, hour: h, ms: 1200000));
        }
      }
      p.rows = RecapRows(days: days, hours: hours, tracks: tracks, exactSince: 1764000000000);
      await p.sync.sync('open');
      final bytes = server.blobs.values.single.length;
      // The server takes 4 MiB; this is what a very heavy year weighs, and the log of it
      // ignore: avoid_print
      print('recap document of one very heavy year: $bytes bytes sealed (${days.length} rows of days)');
      expect(bytes, lessThan(1024 * 1024), reason: 'a very heavy year must leave room for years more');
    });

    test('putting three heavy devices together for the page, and a run that opens and puts them, take a fraction of a second here', () async {
      final server = FakeServer();
      final keys = _Key();
      final phones = <_Phone>[];
      for (var k = 0; k < 3; k++) {
        final p = _Phone(server, keys);
        final days = <RecapDay>[];
        final tracks = <String, Track>{};
        for (var d = 0; d < 365; d++) {
          final day = DateTime.utc(2026).add(Duration(days: d));
          final label = '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
          for (var s = 0; s < 40; s++) {
            final id = 'd${k}s${(d * 40 + s) % 3000}'.padRight(11, 'x');
            days.add(RecapDay(day: label, videoId: id, plays: 1, ms: 200000, roomMs: 0, firstAt: 1 + d));
            tracks[id] = Track(videoId: id, title: 'Title $id', artist: 'Artist ${s % 90}', durMs: 200000);
          }
        }
        p.rows = RecapRows(days: days, tracks: tracks, exactSince: 1);
        phones.add(p);
      }
      for (final p in phones) {
        await p.sync.sync('open');
      }
      final watch = Stopwatch()..start();
      await phones[0].sync.sync('open');
      final run = watch.elapsedMilliseconds;
      watch
        ..reset()
        ..start();
      final rows = await phones[0].sync.rows();
      final put = watch.elapsedMilliseconds;
      // ignore: avoid_print
      print('recap, 3 heavy devices: a run that only reads took ${run}ms, adding them up for the page ${put}ms (${rows.days.length} day rows)');
      expect(rows.devices, 3);
      expect(rows.days.length, greaterThan(40000));
      expect(run + put, lessThan(5000));
    });

    test('load, save, backup and restore give the same statistics when offloaded to an isolate', () async {
      final server = FakeServer();
      final key = _Key()..key = SyncKey.generate();
      final store = _Memory();
      final rowsA = const RecapRows(exactSince: 1000);
      var currentRows = RecapRows(
        exactSince: rowsA.exactSince,
        days: const [RecapDay(day: '2026-06-01', videoId: 'v1', plays: 3, ms: 600000, roomMs: 0, firstAt: 2000)],
        tracks: const {'v1': Track(videoId: 'v1', title: 'Song 1', artist: 'Artist', durMs: 200000)},
      );
      final iso = RecapSync(
        ownRows: () async => currentRows,
        clearOwn: () async => currentRows = const RecapRows(exactSince: 1000),
        key: () => key.key,
        transport: server,
        store: store,
        nowMs: () => 5000000,
        offload: true,
        offloadBytes: 0,
      );
      await iso.load();
      await iso.sync('test');
      final packed = await iso.backup();
      expect(packed, isNotNull);

      final otherStore = _Memory();
      final other = RecapSync(
        ownRows: () async => const RecapRows(exactSince: 1000),
        clearOwn: () async {},
        key: () => null,
        transport: server,
        store: otherStore,
        nowMs: () => 5000000,
        offload: true,
        offloadBytes: 0,
      );
      final restored = await other.restore(packed!.text);
      expect(restored.devices, 1);
      expect(restored.added, 1);

      // Reload persisted state via isolate and check plays match
      final reloaded = RecapSync(
        ownRows: () async => const RecapRows(exactSince: 1000),
        clearOwn: () async {},
        key: () => null,
        transport: server,
        store: otherStore,
        nowMs: () => 5000000,
        offload: true,
        offloadBytes: 0,
      );
      await reloaded.load();
      final after = await reloaded.rows();
      expect(after.days.single.plays, 3);
    });
  });
}

/// A phone that has both: the library sync, and the statistics that follow it.
Future<(Phone, _Phone)> _both(FakeServer server, Clock clock) async {
  final library = Phone('p${clock.now}', server, clock);
  final keys = _Key();
  final stats = _Phone(server, keys, now: () => clock.now += 1);
  // The statistics read the key of the library, whenever it changes
  keys.key = null;
  stats.sync = RecapSync(
    ownRows: () async => stats.rows,
    clearOwn: () async => stats.rows = RecapRows(exactSince: clock.now),
    key: () => library.sync.key,
    transport: server,
    store: stats.store,
    nowMs: () => clock.now += 1,
    offload: false,
  );
  stats.sync.attach(library.sync);
  await stats.sync.load();
  await library.sync.load();
  return (library, stats);
}

Future<String> _fileOf(_Phone phone) async => (await phone.sync.backup())!.text;
