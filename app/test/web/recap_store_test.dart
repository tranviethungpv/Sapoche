import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/recap/recap_rows.dart';
import 'package:sapoche/data/web/library_store.dart';
import 'package:sapoche/data/web/play_clock.dart';
import 'package:sapoche/data/web/together.dart';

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

  // ---------------------------------------------------------------- listening together

  TogetherHere here(List<(String, String)> others, {String name = 'Family'}) => TogetherHere('k1', name, [for (final (id, who) in others) TogetherPerson(id, who)]);

  RecapRoom row(List<RecapRoom> rows, String id) => rows.singleWhere((r) => r.memberId == id);

  List<RecapRoom> rooms() => library.recapRows(0, at * 2).rooms;

  test('time with others goes to the room and to each of them on the day', () {
    library
      ..addRoomTime(here([('u1', 'Ann'), ('u2', 'Binh')]), at, 30000)
      ..addRoomTime(here([('u1', 'Ann')]), at + 60000, 20000);
    final rows = rooms();
    expect(rows, hasLength(3));
    expect(row(rows, '').ms, 50000);
    expect(row(rows, '').name, 'Family');
    expect(row(rows, 'u1').ms, 50000);
    expect(row(rows, 'u2').ms, 30000);
    expect(row(rows, 'u1').day, day(at));
    expect(row(rows, 'u1').roomKey, 'k1');
  });

  test('nobody else there is no row of the room', () {
    library.addRoomTime(here([]), at, 30000);
    expect(rooms(), isEmpty);
  });

  test('a stretch over midnight is cut between the two days for the people as for the songs', () {
    const midnight = (at ~/ dayMs + 1) * dayMs;
    library.addRoomTime(here([('u1', 'Ann')]), midnight + 20000, 50000);
    final rows = rooms().where((r) => r.memberId == 'u1').toList()..sort((a, b) => a.day.compareTo(b.day));
    expect(rows.map((r) => r.ms), [30000, 20000]);
  });

  test('a name that is empty does not take the name that was there', () {
    library
      ..addRoomTime(here([('u1', 'Ann')]), at, 10000)
      ..addRoomTime(here([('u1', '')], name: ''), at + 20000, 10000)
      ..addRoomTime(here([('u1', 'Ann M.')]), at + 40000, 10000);
    final rows = rooms();
    expect(row(rows, '').name, 'Family');
    expect(row(rows, 'u1').name, 'Ann M.');
    expect(row(rows, 'u1').ms, 30000);
  });

  test('a song that was heard is one more for who put it on the queue', () {
    library
      ..addRoomAdded('k1', const TogetherPerson('u1', 'Ann'), at)
      ..addRoomAdded('k1', const TogetherPerson('u1', 'Ann'), at + 1000)
      ..addRoomAdded('k1', const TogetherPerson(Together.me, 'Me'), at);
    final rows = rooms();
    expect(row(rows, 'u1').added, 2);
    expect(row(rows, 'u1').ms, 0);
    expect(row(rows, 'me').added, 1);
  });

  test('with the switch off no room is written either', () {
    library
      ..setRecapRecording(false)
      ..addRoomTime(here([('u1', 'Ann')]), at, 10000)
      ..addRoomAdded('k1', const TogetherPerson('u1', 'Ann'), at);
    expect(rooms(), isEmpty);
  });

  test('clearing the statistics forgets the rooms too', () {
    library
      ..addRoomTime(here([('u1', 'Ann')]), at, 10000)
      ..recapClear();
    expect(rooms(), isEmpty);
  });

  test('only the rooms of the days asked for come back', () {
    library
      ..addRoomTime(here([('u1', 'Ann')]), at, 10000)
      ..addRoomTime(here([('u2', 'Binh')]), at + 5 * dayMs, 10000);
    final rows = library.recapRows(at + 5 * dayMs - 3600000, at + 5 * dayMs + 3600000).rooms;
    expect(rows.map((r) => r.memberId).toSet(), {'', 'u2'});
  });

  test('the rooms are kept with the rest and come back after a restart', () async {
    final disk = _Disk();
    final a = LibraryStore(disk: disk, nowMs: () => at, offsetOf: (_) => 0, saveAfter: Duration.zero)
      ..addRoomTime(here([('u1', 'Ann')]), at, 10000)
      ..addRoomAdded('k1', const TogetherPerson('u1', 'Ann'), at);
    await a.flush();
    final b = LibraryStore(stored: disk.json, nowMs: () => at + 5, offsetOf: (_) => 0);
    final rows = b.recapRows(0, at * 2).rooms;
    expect(row(rows, 'u1').ms, 10000);
    expect(row(rows, 'u1').added, 1);
    expect(row(rows, '').ms, 10000);
  });
}

class _Disk implements LibraryDisk {
  String? json;

  @override
  Future<String?> read() async => json;

  @override
  Future<void> write(String json) async => this.json = json;
}
