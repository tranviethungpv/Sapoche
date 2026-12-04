import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/web/library_store.dart';
import 'package:sapoche/data/web/play_clock.dart';

// The cases of RecapStoreTests.swift for what the browser keeps; the clock of the person is fixed at UTC

Track song(String id) => Track(videoId: id, title: 'Title $id', artist: 'Artist', durMs: 200000);

const at = 1700000000000;
const dayMs = 86400000;

void main() {
  late LibraryStore library;

  setUp(() {
    library = LibraryStore(nowMs: () => at, offsetOf: (_) => 0);
  });

  String day(int ms) => RecapDays.dayOf(ms, 0);

  test('a new library has nothing counted and is recording', () {
    final rows = library.recapRows(0, at * 2);
    expect(rows.days, isEmpty);
    expect(rows.hours, isEmpty);
    expect(rows.backfill, isEmpty);
    expect(rows.recording, isTrue);
    expect(rows.exactSince, at);
  });

  test('every day is there when asked for up to the end of time, in a zone east of Greenwich', () {
    // 9999-12-31 23:59:59 UTC is the year 10000 in Tokyo: text order would put it before 2023 and find nothing
    final tokyo = LibraryStore(nowMs: () => at, offsetOf: (_) => 9 * 3600000);
    tokyo
      ..recordListen(song('a'))
      ..addListenTime(song('a'), at, 30000, false);
    final rows = tokyo.recapRows(0, 253402300799000);
    expect(rows.days, hasLength(1));
    expect(rows.hours, hasLength(1));
    expect(rows.tracks.keys, ['a']);
  });

  test('each listen is counted on its day with the time the first one counted', () {
    library
      ..recordListen(song('a'))
      ..recordListen(song('b'));
    final later = LibraryStore(nowMs: () => at + 1000, offsetOf: (_) => 0)..recordListen(song('a'));
    final rows = library.recapRows(at - dayMs, at + dayMs);
    expect(rows.days.map((d) => (d.day, d.videoId, d.plays, d.firstAt)), [(day(at), 'a', 1, at), (day(at), 'b', 1, at)]);
    expect(later.recapRows(at - dayMs, at + dayMs).days.single.firstAt, at + 1000);
    expect(rows.tracks.keys, {'a', 'b'});
  });

  test('played time is added to the day, the hour and the room time', () {
    library
      ..addListenTime(song('a'), at, 30000, false)
      ..addListenTime(song('a'), at + 60000, 20000, true);
    final rows = library.recapRows(at - dayMs, at + dayMs);
    expect(rows.days.fold(0, (n, d) => n + d.ms), 50000);
    expect(rows.days.fold(0, (n, d) => n + d.roomMs), 20000);
    expect(rows.hours.fold(0, (n, h) => n + h.ms), 50000);
    expect(rows.days.fold(0, (n, d) => n + d.plays), 0, reason: 'time alone is not a listen that counted');
  });

  test('a song that only had time keeps its details after the history is cleared', () {
    library
      ..addListenTime(song('a'), at, 10000, false)
      ..recordListen(song('b'))
      ..clearHistory();
    expect(library.recapRows(at - dayMs, at + dayMs).tracks.keys, {'a', 'b'});
  });

  test('with the switch off nothing is written and the history still is', () {
    library
      ..setRecapRecording(false)
      ..recordListen(song('a'))
      ..addListenTime(song('a'), at, 10000, false);
    final rows = library.recapRows(0, at * 2);
    expect(rows.recording, isFalse);
    expect(rows.days, isEmpty);
    expect(library.recent(), hasLength(1));
    library
      ..setRecapRecording(true)
      ..addListenTime(song('a'), at, 10000, false);
    expect(library.recapRows(0, at * 2).days, hasLength(1));
  });

  test('clearing forgets the statistics and keeps the history', () {
    library
      ..recordListen(song('a'))
      ..addListenTime(song('a'), at, 10000, false)
      ..recapClear();
    final rows = library.recapRows(0, at * 2);
    expect(rows.days, isEmpty);
    expect(rows.hours, isEmpty);
    expect(rows.backfill, isEmpty);
    expect(library.recent().map((e) => e.track.videoId), ['a']);
  });

  test('only the rows of the days asked for come back', () {
    const later = at + 5 * dayMs;
    library
      ..addListenTime(song('a'), at, 10000, false)
      ..addListenTime(song('b'), later, 10000, false);
    final rows = library.recapRows(later - 3600000, later + 3600000);
    expect(rows.days.map((d) => d.videoId), ['b']);
    expect(rows.tracks.keys, {'b'});
  });

  test('a document from before the statistics keeps its listens as a frozen copy and counts none of them', () {
    final old = jsonEncode({
      'v': 3,
      'next': 1,
      'tracks': [
        ['old', 'Old song', 'Old artist', null, 1000],
      ],
      'likes': <Object?>[],
      'history': [
        ['old', 100, null],
        ['old', 200, null],
        ['old', 300, null],
      ],
      'playlists': <Object?>[],
      'folders': <Object?>[],
    });
    final upgraded = LibraryStore(stored: old, nowMs: () => at, offsetOf: (_) => 0);
    final rows = upgraded.recapRows(0, 1000);
    expect(rows.backfill, hasLength(3));
    expect(rows.days, isEmpty, reason: 'a listen is never both estimated and counted');
    expect(rows.tracks.keys, {'old'});
    expect(rows.exactSince, at);
    expect(upgraded.takeUpgradeNote(), 'recap tables ready (v4), backfilled 3 listens from 1970-01');
    expect(upgraded.takeUpgradeNote(), isNull);
    upgraded.clearHistory();
    expect(upgraded.recapRows(0, 1000).tracks.keys, {'old'});
  });

  test('what was counted comes back after the document is saved and read again', () async {
    final disk = _Disk();
    final a = LibraryStore(disk: disk, nowMs: () => at, offsetOf: (_) => 0, saveAfter: Duration.zero)
      ..recordListen(song('a'))
      ..addListenTime(song('a'), at, 10000, true)
      ..setRecapRecording(false);
    await a.flush();
    final b = LibraryStore(stored: disk.json, nowMs: () => at + 5, offsetOf: (_) => 0);
    final rows = b.recapRows(at - dayMs, at + dayMs);
    expect(rows.days.single.plays, 1);
    expect(rows.days.single.ms, 10000);
    expect(rows.days.single.roomMs, 10000);
    expect(rows.recording, isFalse);
    expect(rows.exactSince, at);
    expect(b.takeUpgradeNote(), isNull);
  });
}

class _Disk implements LibraryDisk {
  String? json;

  @override
  Future<String?> read() async => json;

  @override
  Future<void> write(String json) async => this.json = json;
}
