import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/web/wire.dart';
import 'package:sapoche/data/web/session_memory.dart';

// The cases of SessionMemoryTest.kt

TrackRef song(String id, {String? artist}) =>
    TrackRef(id.padRight(11, 'x'), 'Song $id', artist ?? 'Artist $id', null, 200000);

void main() {
  test('a song left stays out for the session and comes back after it', () {
    final memory = SessionMemory(ttlMs: 1000);
    memory.left(song('a'), 0, rests: false);
    expect(memory.songsOut(500).ids, {'axxxxxxxxxx'});
    expect(memory.songsOut(1500).ids, isEmpty);
  });

  test('an artist rests for two batches, but not the one the person chose', () {
    final memory = SessionMemory();
    memory.left(song('a', artist: 'Mei'), 0, rests: true);
    memory.left(song('b', artist: 'Chosen'), 0, rests: true);
    expect(memory.resting({'chosen'}), {'mei'});
    memory.batchDone();
    expect(memory.resting({'chosen'}), {'mei'}, reason: 'one batch left');
    memory.batchDone();
    expect(memory.resting({}), isEmpty, reason: 'the rest is over');
  });

  test('a song left without resting leaves the artist alone', () {
    final memory = SessionMemory();
    memory.left(song('a', artist: 'Mei'), 0, rests: false);
    expect(memory.resting({}), isEmpty);
  });

  test('a song whose radio ran dry is set aside for the session', () {
    final memory = SessionMemory(ttlMs: 1000);
    memory.ranDry('a', 0);
    expect(memory.drySeeds(500), {'a'});
    expect(memory.drySeeds(1500), isEmpty);
  });

  test('the songs liked are seeds, the latest first, a few of them', () {
    final memory = SessionMemory();
    memory.liked(song('a'), 0);
    memory.liked(song('b'), 1);
    memory.liked(song('c'), 2);
    memory.liked(song('b'), 3);
    expect(memory.likedSeeds(4), ['bxxxxxxxxxx', 'cxxxxxxxxxx']);
    expect(memory.likedSeeds(SessionMemory.sessionMs + 10), isEmpty);
  });

  test('it is empty when nothing was left, rests or was liked', () {
    final memory = SessionMemory();
    expect(memory.isEmpty(0), isTrue);
    memory.left(song('a'), 0, rests: true);
    expect(memory.isEmpty(0), isFalse);
  });
}
