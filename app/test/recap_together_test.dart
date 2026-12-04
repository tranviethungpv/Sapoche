import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/recap/recap_engine.dart';
import 'package:sapoche/data/recap/recap_report.dart';
import 'package:sapoche/data/recap/recap_rows.dart';

// The figures below were worked out by hand from the rows of each test, not read back from the engine.

const _min = 60000;

Track _t(String id, String title, String artist) => Track(videoId: id, title: title, artist: artist, durMs: 200000);

RecapDay _d(String day, String id, {int plays = 1, int sec = 200, int room = 0}) =>
    RecapDay(day: day, videoId: id, plays: plays, ms: sec * 1000, roomMs: room * 1000, firstAt: 1000);

/// The row of a person, of the room, and of this person.
RecapRoom _who(String day, String room, String id, String name, {int min = 0, int added = 0}) =>
    RecapRoom(day: day, roomKey: room, memberId: id, name: name, ms: min * _min, added: added);

RecapRoom _place(String day, String room, String name, int min) => _who(day, room, RecapRoom.roomId, name, min: min);

RecapRoom _me(String day, String room, {int added = 0}) => _who(day, room, RecapRoom.meId, 'Me', added: added);

// A room is only ever there beside some listening, so a report without any days is the empty one
RecapReport _run(List<RecapRoom> rooms, {List<RecapDay>? days, RecapRange? range, bool Function(Track)? hidden}) => RecapEngine.compute(
  RecapRows(days: days ?? [_d('2026-12-01', 'a')], rooms: rooms, tracks: {for (final t in [_t('a', 'Night Rain', 'Hana'), _t('b', 'Morning', 'Kenji')]) t.videoId: t}),
  range ?? const RecapRange.all(),
  hidden: hidden,
  thisYear: 2026,
  offsetOf: (_) => 0,
);

void main() {
  test('no rows of rooms, nothing to tell', () {
    expect(_run(const [], days: [_d('2026-12-01', 'a')]).together, isNull);
  });

  test('under the bar the time with others is not told, at it it is', () {
    final under = [_place('2026-12-01', 'r1', 'Family', 9), _who('2026-12-01', 'r1', 'u1', 'Ann', min: 9)];
    expect(_run(under, days: [_d('2026-12-01', 'a')]).together, isNull);
    final at = [_place('2026-12-01', 'r1', 'Family', 10), _who('2026-12-01', 'r1', 'u1', 'Ann', min: 10)];
    expect(_run(at, days: [_d('2026-12-01', 'a')]).together!.totalMs, 10 * _min);
  });

  test('the time with others adds the rooms, the people are ranked by their time, a room by its own', () {
    final rows = [
      // Day one: two rooms. Family 60 min with Ann (60) and Binh (30); Work 20 min with Binh (20)
      _place('2026-12-01', 'r1', 'Family', 60),
      _who('2026-12-01', 'r1', 'u1', 'Ann', min: 60, added: 4),
      _who('2026-12-01', 'r1', 'u2', 'Binh', min: 30, added: 1),
      _me('2026-12-01', 'r1', added: 3),
      _place('2026-12-01', 'r2', 'Work', 20),
      _who('2026-12-01', 'r2', 'u2', 'Binh', min: 20, added: 5),
      // Day two: Family again for 30, Ann has changed her name, Chi comes for 5 minutes
      _place('2026-12-02', 'r1', 'Family', 30),
      _who('2026-12-02', 'r1', 'u1', 'Ann M.', min: 30),
      _who('2026-12-02', 'r1', 'u3', 'Chi', min: 5, added: 2),
      _me('2026-12-02', 'r1', added: 2),
    ];
    final together = _run(rows).together!;
    expect(together.totalMs, 110 * _min);
    expect(together.places.map((p) => (p.name, p.ms, p.days)), [('Family', 90 * _min, 2), ('Work', 20 * _min, 1)]);
    // Ann 90, Binh 50, Chi 5; the latest name wins
    expect(together.people.map((p) => (p.id, p.name, p.ms)), [('u1', 'Ann M.', 90 * _min), ('u2', 'Binh', 50 * _min), ('u3', 'Chi', 5 * _min)]);
    expect(together.peopleCount, 3);
    expect(together.addedByMe, 5);
    // Binh put 6 songs on, Ann 4, Chi 2
    expect(together.topAdder!.id, 'u2');
    expect(together.topAdder!.added, 6);
  });

  test('only three people and three rooms are kept, the rest still count in how many', () {
    final rows = <RecapRoom>[
      for (var i = 0; i < 5; i++) _place('2026-12-01', 'r$i', 'Room $i', 10 + i),
      for (var i = 0; i < 5; i++) _who('2026-12-01', 'r0', 'u$i', 'P$i', min: 10 + i),
    ];
    final together = _run(rows).together!;
    expect(together.places.map((p) => p.name), ['Room 4', 'Room 3', 'Room 2']);
    expect(together.people.map((p) => p.name), ['P4', 'P3', 'P2']);
    expect(together.peopleCount, 5);
  });

  test('a tie goes to the smaller key, so the same rows always tell the same', () {
    final rows = [
      _place('2026-12-01', 'r1', 'A', 30),
      _who('2026-12-01', 'r1', 'u2', 'Two', min: 30),
      _who('2026-12-01', 'r1', 'u1', 'One', min: 30),
    ];
    expect(_run(rows).together!.people.map((p) => p.id), ['u1', 'u2']);
  });

  test('a room without a name says so with an empty name, and takes a later name', () {
    final rows = [_place('2026-12-01', 'r1', '', 20), _place('2026-12-02', 'r1', 'Late', 20), _who('2026-12-01', 'r1', 'u1', 'Ann', min: 40)];
    expect(_run(rows).together!.places.single.name, 'Late');
    expect(_run([_place('2026-12-01', 'r1', '', 20)]).together!.places.single.name, '');
  });

  test('the range cuts the days, both ends in', () {
    final rows = [
      _place('2026-11-30', 'r1', 'Family', 40),
      _place('2026-12-01', 'r1', 'Family', 15),
      _who('2026-11-30', 'r1', 'u1', 'Ann', min: 40, added: 9),
      _who('2026-12-01', 'r1', 'u1', 'Ann', min: 15, added: 1),
      _me('2026-11-30', 'r1', added: 7),
    ];
    final together = _run(rows, range: const RecapRange('2026-12-01', '2026-12-31')).together!;
    expect(together.totalMs, 15 * _min);
    expect(together.people.single.ms, 15 * _min);
    expect(together.topAdder!.added, 1);
    expect(together.addedByMe, 0);
    expect(_run(rows, range: const RecapRange('2026-11-01', '2026-11-30')).together!.totalMs, 40 * _min);
  });

  test('the song heard longest in rooms is the one with the most room time, and a hidden one is left out', () {
    final days = [_d('2026-12-01', 'a', sec: 900, room: 300), _d('2026-12-01', 'b', sec: 400, room: 400), _d('2026-12-02', 'a', sec: 200, room: 200)];
    final rooms = [_place('2026-12-01', 'r1', 'Family', 30), _who('2026-12-01', 'r1', 'u1', 'Ann', min: 30)];
    final together = _run(rooms, days: days).together!;
    // a: 300 + 200 = 500 s in rooms, b: 400 s
    expect(together.topSong!.track.videoId, 'a');
    expect(together.topSongMs, 500 * 1000);
    final hidden = _run(rooms, days: days, hidden: (t) => t.videoId == 'a').together!;
    expect(hidden.topSong!.track.videoId, 'b');
    expect(hidden.topSongMs, 400 * 1000);
    expect(_run(rooms, days: [_d('2026-12-01', 'a')]).together!.topSong, isNull);
  });

  test('nobody adding songs is no top adder', () {
    final rooms = [_place('2026-12-01', 'r1', 'Family', 30), _who('2026-12-01', 'r1', 'u1', 'Ann', min: 30)];
    expect(_run(rooms).together!.topAdder, isNull);
  });

  test('a row of a member of the room that was never there for any time is not counted among the people', () {
    final rooms = [_place('2026-12-01', 'r1', 'Family', 30), _who('2026-12-01', 'r1', 'u9', 'Added only', added: 3), _who('2026-12-01', 'r1', 'u1', 'Ann', min: 30)];
    final together = _run(rooms).together!;
    expect(together.peopleCount, 1);
    // They did put songs on the queue, which is told by the top adder
    expect(together.topAdder!.id, 'u9');
  });
}
