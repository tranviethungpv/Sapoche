import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/web/play_clock.dart';

// The cases of PlayClockTest.kt and PlayClockTests.swift: the three read the same vectors

void main() {
  final vectors = jsonDecode(File('../native/sync/src/test/resources/recap_vectors.json').readAsStringSync()) as Map<String, dynamic>;
  final base = vectors['base'] as int;

  test('every case of the vectors comes out the same', () {
    for (final item in vectors['clock'] as List) {
      final name = item['name'] as String;
      final got = <List<Object?>>[];
      final logged = <String>[];
      var wallNow = base;
      var room = false;
      final clock = PlayClock(
        wall: () => wallNow,
        room: () => room,
        log: logged.add,
        commit: (id, endAt, ms, inRoom) => got.add([id, endAt - base, ms, inRoom]),
      );
      for (final event in item['events'] as List) {
        final t = event['t'] as int;
        wallNow = base + t;
        switch (event['op'] as String) {
          case 'begin':
            clock.begin(event['id'] as String?, t);
          case 'play':
            clock.setPlaying(true, t);
          case 'pause':
            clock.setPlaying(false, t);
          case 'checkpoint':
            clock.checkpoint(t);
          case 'room':
            room = event['on'] as bool;
        }
      }
      expect(got, [for (final c in item['commits'] as List) (c as List).cast<Object?>()], reason: name);
      expect(logged, (item['log'] as List).cast<String>(), reason: name);
    }
  });

  test('a checkpoint is due a minute after the stretch began and not while nothing plays', () {
    final clock = PlayClock(wall: () => 0, commit: (_, _, _, _) {});
    expect(clock.msUntilCheckpoint(0), isNull);
    clock.begin('a', 0);
    expect(clock.msUntilCheckpoint(0), isNull);
    clock.setPlaying(true, 1000);
    expect(clock.msUntilCheckpoint(1000), 60000);
    expect(clock.msUntilCheckpoint(51000), 10000);
    expect(clock.msUntilCheckpoint(100000), 0);
    clock.setPlaying(false, 20000);
    expect(clock.msUntilCheckpoint(20000), isNull);
  });

  test('a stretch is cut where the local hour changes', () {
    for (final item in vectors['slices'] as List) {
      final offset = (item['offsetMin'] as int) * 60000;
      final got = RecapDays.slices(item['endAt'] as int, item['ms'] as int, (_) => offset);
      final want = [for (final s in item['slices'] as List) (s[0] as String, s[1] as int, s[2] as int)];
      expect(got, want, reason: item['name'] as String);
    }
  });

  test('the day is the day on the wall of the person', () {
    for (final item in vectors['days'] as List) {
      expect(RecapDays.dayOf(item['at'] as int, (item['offsetMin'] as int) * 60000), item['day']);
    }
  });

  test('a stretch of no length has no slices', () {
    expect(RecapDays.slices(1000, 0, (_) => 0), isEmpty);
  });
}
