import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/music_models.dart' show MusicTrack;
import 'package:sapoche/data/web/music_parser.dart' show RadioChip, WatchNext;
import 'package:sapoche/data/web/library_store.dart';
import 'package:sapoche/data/web/suggestion_feed.dart';
import 'package:sapoche/data/web/taste.dart';
import 'package:sapoche/data/web/wire.dart';

// What SuggestionFeed.kt does, for the Dart copy

const hour = 60 * 60 * 1000;

Track song(String id, String artist) => Track(videoId: id, title: 'Song $id', artist: artist, durMs: 200000);

TrackRef ref(String id, String artist, {int sec = 200}) => TrackRef(id, 'Song $id', artist, null, sec * 1000);

void main() {
  var clock = 100 * 24 * hour;
  late LibraryStore library;
  late Map<String, List<TrackRef>> radios;
  late List<String> asked;
  late SuggestionFeed feed;

  setUp(() {
    clock = 100 * 24 * hour;
    // The library keeps its own times: the feed's clock and the library's are the same one
    library = LibraryStore(nowMs: () => clock);
    radios = {};
    asked = [];
    feed = SuggestionFeed(
      store: library,
      now: () => clock,
      radio: (id) async {
        asked.add(id);
        final list = radios[id];
        if (list == null) throw StateError('no radio');
        return list;
      },
    );
  });

  test('nothing is offered until something was heard and its radio was fetched', () async {
    expect(feed.forYou(), isEmpty);
    library.recordListen(song('a', 'Known'));
    expect(feed.forYou(), isEmpty, reason: 'the radio of the seed was not fetched yet');
    radios['a'] = [ref('x', 'New'), ref('y', 'Newer')];
    expect(await feed.renew(force: false), isTrue);
    expect(feed.forYou().map((t) => t.videoId), unorderedEquals(['x', 'y']));
  });

  test('a list that is fresh is not fetched again, an old one is, and force fetches it anyway', () async {
    library.recordListen(song('a', 'Known'));
    radios['a'] = [ref('x', 'New')];
    await feed.renew(force: false);
    expect(asked, ['a']);
    clock += hour;
    expect(await feed.renew(force: false), isFalse);
    expect(asked, ['a']);
    expect(await feed.renew(force: true), isTrue);
    expect(asked, ['a', 'a']);
    clock += 13 * hour;
    await feed.renew(force: false);
    expect(asked.length, 3);
  });

  test('one seed that fails does not stop the others, and keeps what it had', () async {
    library
      ..recordListen(song('a', 'A'))
      ..recordListen(song('b', 'B'))
      ..recordListen(song('b', 'B'));
    radios['a'] = [ref('x', 'New')];
    radios['b'] = [ref('y', 'Newer')];
    await feed.renew(force: false);
    radios.remove('b');
    clock += 13 * hour;
    await feed.renew(force: false);
    expect(feed.forYou().map((t) => t.videoId), unorderedEquals(['x', 'y']));
  });

  test('clips and hour long mixes are not kept as suggestions', () async {
    library.recordListen(song('a', 'Known'));
    radios['a'] = [ref('clip', 'N', sec: 20), ref('mix', 'M', sec: 3600), ref('ok', 'O')];
    await feed.renew(force: false);
    expect(feed.forYou().map((t) => t.videoId), ['ok']);
  });

  test('what plays on after a song leaves out what was heard this week and what is blocked', () async {
    library
      ..recordListen(song('h', 'Heard'))
      ..block(SuggestionFeed.artist, 'blocked', 'Blocked');
    radios['s'] = [ref('h', 'Heard'), ref('b', 'Blocked'), ref('k', 'Fine'), ref('q', 'Fine Two'), ref('s', 'Itself')];
    final more = await feed.after('s', {'q'}, 10);
    expect(more.map((t) => t.videoId), ['k']);
  });

  test('when the radio holds only what was heard this week, what was not heard in the last hour is given again', () async {
    library.recordListen(song('old', 'Old'));
    clock += 2 * hour;
    library
      ..recordListen(song('new', 'New'))
      ..block(SuggestionFeed.artist, 'blocked', 'Blocked');
    radios['s'] = [ref('old', 'Old'), ref('new', 'New'), ref('b', 'Blocked')];
    final more = await feed.after('s', {}, 10);
    expect(more.map((t) => t.videoId), ['old']);
  });

  test('what plays on after several songs takes them in turns, and a seed that has no radio does not stop the rest', () async {
    radios['s1'] = [ref('a1', 'A1'), ref('a2', 'A2')];
    radios['s2'] = [ref('b1', 'B1'), ref('b2', 'B2')];
    // s3 has no radio at all: asking for it throws
    final more = await feed.afterMany(['s1', 's2', 's3'], {}, 10);
    expect(more.map((t) => t.videoId), ['a1', 'b1', 'a2', 'b2']);
  });

  test('the personal queue carries on from the chosen song and the last song heard, and goes back after two left', () async {
    final lines = <String>[];
    final logged = SuggestionFeed(
      store: library,
      now: () => clock,
      log: lines.add,
      radio: (id) async {
        asked.add(id);
        return radios[id] ?? (throw StateError('no radio'));
      },
    );
    radios['c'] = [ref('c1', 'C1'), ref('c2', 'C2')];
    radios['a2'] = [ref('h1', 'H1')];
    // Autoplay's songs after the chosen song c, the latest first: a3 was left, a2 heard
    library.recordListen(song('a2', 'A2'));
    final more = await logged.carryOn('c', ['a3', 'a2'], {'c', 'a2', 'a3'}, 5);
    expect(asked, ['c', 'a2']);
    expect(more.map((t) => t.videoId), ['c1', 'c2', 'h1']);
    expect(lines.first, 'autoplay carries on from the chosen song and the last song heard');
    expect(lines.last, 'picked 3 of 3 from 2 radios: 0 loved and heard this week, 3 by new artists, 0 other versions left out, 0 left more than heard, 0 in more than one radio, aim 5, 0 off the context, 0 lifted by fondness from far down');
    asked.clear();
    lines.clear();
    await logged.carryOn('c', ['a4', 'a3', 'a2'], {'c'}, 5);
    expect(asked, ['c']);
    expect(lines.first, 'autoplay goes back to the chosen song after 2 songs left in a row');
    // Nothing of the songs or their artists is told
    expect(lines.join('\n'), isNot(contains('Song')));
  });

  test('when the radio of the chosen song has nothing left, a song heard lately takes over', () async {
    final lines = <String>[];
    final logged = SuggestionFeed(
      store: library,
      now: () => clock,
      log: lines.add,
      radio: (id) async {
        asked.add(id);
        return radios[id] ?? (throw StateError('no radio'));
      },
    );
    for (final id in ['far', 'near', 'gone', 'spent']) {
      library.recordListen(song(id, 'Artist $id'));
      clock += hour;
    }
    radios['c'] = [ref('c1', 'C1')];
    radios['spent'] = [ref('c1', 'C1')];
    radios['near'] = [ref('n1', 'N1'), ref('n2', 'N2')];
    logged.noteSkipped(ref('c1', 'C1'));
    // The latest gives only what was left, the next has no radio, the third has songs
    final more = await logged.carryOn('c', const ['c1'], {'c', 'c1'}, 5);
    expect(asked, ['c', 'spent', 'gone', 'near']);
    expect(more.map((t) => t.videoId), ['n1', 'n2']);
    expect(lines.last, "the chosen song's radio has nothing left: 2 songs like one heard lately");

    // Those that gave nothing are not asked again, and with none left it says so
    asked.clear();
    radios['near'] = [ref('c1', 'C1')];
    expect(await logged.carryOn('c', const ['c1'], {'c', 'c1'}, 5), isEmpty);
    expect(asked, ['c', 'near', 'far']);
    expect(lines.last, contains('autoplay ran dry'));
  });

  test('without the network no song heard lately is set aside', () async {
    library.recordListen(song('near', 'Near'));
    radios['c'] = [ref('c1', 'C1')];
    feed.noteSkipped(ref('c1', 'C1'));
    expect(await feed.carryOn('c', const ['c1'], {'c', 'c1'}, 5), isEmpty);
    radios['near'] = [ref('n1', 'N1')];
    expect((await feed.carryOn('c', const ['c1'], {'c', 'c1'}, 5)).single.videoId, 'n1');
  });

  test("autoplay's next songs make way after two left in a row, and a room leaves its last song out", () async {
    final lines = <String>[];
    final logged = SuggestionFeed(
      store: library,
      now: () => clock,
      log: lines.add,
      radio: (id) async {
        asked.add(id);
        return radios[id] ?? (throw StateError('no radio'));
      },
    );
    radios['c'] = [ref('c1', 'C1'), ref('c2', 'C2')];
    radios['m'] = [ref('m1', 'M1')];
    library.recordListen(song('a1', 'A1'));
    expect(await logged.turnBack('c', ['a2', 'a1'], {'c'}, 5), isEmpty, reason: 'one left is not enough');
    expect(asked, isEmpty);
    final more = await logged.turnBack('c', ['a3', 'a2', 'a1'], {'c'}, 5);
    expect(asked, ['c']);
    expect(more.map((t) => t.videoId), ['c1', 'c2']);
    expect(lines.first, "autoplay's next songs make way for songs like the chosen song after 2 songs left in a row");
    asked.clear();
    lines.clear();
    await logged.forRoom(['a3', 'm'], ['a3', 'a2', 'a1'], {'m'}, 5);
    expect(asked, ['m']);
    expect(lines.first, 'room autoplay leaves the last song out after 2 songs left in a row');
  });

  test("a room's autoplay lifts the artists the members shared, and tells only how many (G9)", () async {
    final lines = <String>[];
    final logged = SuggestionFeed(
      store: library,
      now: () => clock,
      log: lines.add,
      radio: (id) async => radios[id] ?? (throw StateError('no radio')),
    );
    radios['r'] = [ref('x1', 'X1'), ref('x2', 'X2'), ref('x3', 'X3'), ref('f1', 'Friend'), ref('x4', 'X4'), ref('x5', 'X5')];
    final alone = await logged.forRoom(['r'], const [], {'r'}, 6);
    expect(lines.where((l) => l.startsWith('room autoplay ranks')), isEmpty, reason: 'nobody shared anything');
    final together = await logged.forRoom(
      ['r'],
      const [],
      {'r'},
      6,
      members: const [
        ['Friend'],
        ['friend', 'Else'],
      ],
    );
    expect(together.map((t) => t.videoId).toList().indexOf('f1'), lessThan(alone.map((t) => t.videoId).toList().indexOf('f1')));
    expect(lines.where((l) => l.startsWith('room autoplay ranks')).single, 'room autoplay ranks for 2 members, 2 artists offered');
  });

  test('a loved song heard this week but not lately comes back, one in five', () async {
    for (var i = 0; i < 3; i++) {
      library.recordListen(song('loved', 'Loved'));
    }
    clock += 3 * 24 * hour;
    radios['s'] = [ref('loved', 'Loved'), for (var i = 1; i <= 6; i++) ref('n$i', 'New $i')];
    final more = await feed.after('s', {}, 10);
    expect(more.map((t) => t.videoId), ['n1', 'loved', 'n2', 'n3', 'n4', 'n5', 'n6']);
    // Heard yesterday: it rests
    library.recordListen(song('loved', 'Loved'));
    clock += 24 * hour;
    expect((await feed.after('s', {}, 10)).map((t) => t.videoId), isNot(contains('loved')));
  });

  test('a mix for this time of day is empty until enough was heard at this hour', () async {
    final (bucket, tracks) = await feed.contextMix();
    expect(bucket, isNotEmpty);
    expect(tracks, isEmpty);
  });

  test('cached taste reflects likes, skips and clock jumps immediately', () {
    library.setLiked(song('a', 'Alpha'), true);
    final before = feed.profile();
    expect(before.artists.map((a) => a.label), ['Alpha']);

    // Liking another artist bumps library revision and invalidates the cached taste immediately
    library.setLiked(song('b', 'Beta'), true);
    final afterLike = feed.profile();
    expect(afterLike.artists.map((a) => a.label), containsAll(['Alpha', 'Beta']));

    // Skipping a song bumps library revision even though skips do not fire onChanged
    library.recordSkip(song('b', 'Beta'));
    final afterSkip = feed.profile();
    expect(afterSkip.songs['b']!, lessThan(afterLike.songs['b']!));
  });

  test('picked log reports how many songs were left more than heard', () async {
    final lines = <String>[];
    final logged = SuggestionFeed(
      store: library,
      now: () => clock,
      log: lines.add,
      radio: (id) async => radios[id] ?? const [],
    );
    library.recordSkip(song('bad', 'Bad'), source: ListenSource.auto);
    radios['s'] = [ref('bad', 'Bad'), ref('ok', 'Ok')];
    final picked = await logged.after('s', {}, 5);
    expect(picked.map((t) => t.videoId), ['ok']);
    expect(lines.last, contains('1 left more than heard'));
  });

  test('autoplay leaves out other versions of songs heard this week while keeping familiar songs', () async {
    library.recordListen(const Track(videoId: 'aud1', title: 'Lac Troi', artist: 'Son Tung', durMs: 200000));
    radios['s'] = [
      const TrackRef('mv1', 'Lac Troi (Official MV)', 'Son Tung', null, 200000),
      ref('ok', 'Other'),
    ];
    final picked = await feed.after('s', {}, 5);
    expect(picked.map((t) => t.videoId), ['ok']);
  });

  test('voting lifts a song in both radios and renew logs seeds and taking turns', () async {
    final lines = <String>[];
    final logged = SuggestionFeed(
      store: library,
      now: () => clock,
      log: lines.add,
      radio: (id) async => radios[id] ?? const [],
    );
    radios['c'] = [ref('c1', 'C1'), ref('both', 'Shared'), ref('c2', 'C2')];
    radios['a2'] = [ref('h1', 'H1'), ref('both', 'Shared'), ref('h2', 'H2')];
    library.recordListen(song('a2', 'A2'));
    final picked = await logged.carryOn('c', ['a2'], {'c', 'a2'}, 5);
    expect(picked.first.videoId, 'both');
    expect(lines.last, contains('1 in more than one radio'));
    expect(lines.last, contains(', aim 5'));

    // Single radio keeps the exact same order
    final singlePool = Suggestions.mix([radios['c']!], {}, 10);
    final (singleVotes, _) = Suggestions.vote([radios['c']!], const [1.0]);
    final taste = Taste(heard: const [], liked: const [], skipped: const [], now: clock);
    expect(
      Suggestions.rank(singlePool, taste).map((t) => t.videoId),
      Suggestions.rank(singlePool, taste, const {}, singleVotes).map((t) => t.videoId),
    );

    // renew logs seeds, taking turns, fetched, kept
    lines.clear();
    await logged.renew(force: false);
    expect(lines.any((l) => l.startsWith('suggestions renewed: ')), isTrue);
  });
  group('a chip is kept for the next batches (G6)', () {
    final lines = <String>[];
    SuggestionFeed withChip({int songs = 12, String? continuation, int more = 0, bool pairs = false}) {
      radios['a'] = [ref('x', 'New')];
      radios['b'] = [ref('y', 'New')];
      // With pairs, the radio of the chip has two songs of each artist one after the other
      MusicTrack c(String id) => MusicTrack(
        videoId: id,
        title: 'Song $id',
        artist: pairs ? 'Star ${int.parse(id.substring(1)) ~/ 2}' : 'Star $id',
        durMs: 200000,
        isSong: true,
      );
      return SuggestionFeed(
        store: library,
        now: () => clock,
        log: lines.add,
        radio: (id) async => radios[id] ?? (throw StateError('no radio')),
        watchNextChip: (playlistId, params) async =>
            WatchNext([for (var i = 0; i < songs; i++) c('c$i')], continuation: continuation),
        watchNextMore: (token) async => WatchNext([for (var i = 0; i < more; i++) c('m$i')]),
      );
    }

    setUp(lines.clear);

    test('it stays on while the song stays, and its radio goes on from where it was', () async {
      final chips = withChip();
      expect(chips.contextInfo().activeChip, isNull);
      final first = await chips.filterByChip('RDAT1', 'p1', 'Chill', 'a', {'a'}, 5);
      expect(first, hasLength(5));
      expect(chips.contextInfo().activeChip, 'Chill');
      final seen = {'a', for (final t in first) t.videoId};
      final second = await chips.carryOn('a', const [], seen, 5);
      expect(second.every((t) => t.videoId.startsWith('c')), isTrue, reason: 'still the chip radio');
      expect(second.map((t) => t.videoId).toSet().intersection(seen), isEmpty);
      expect(chips.contextInfo().activeChip, 'Chill');
      expect(lines, contains('autoplay keeps the chip Chill for 5 more songs'));
    });

    test('it goes on to the next page of the radio when the first is used up', () async {
      final chips = withChip(songs: 5, continuation: 'CONT', more: 5);
      final first = await chips.filterByChip('RDAT1', 'p1', 'Chill', 'a', {'a'}, 5);
      final second = await chips.carryOn('a', const [], {'a', for (final t in first) t.videoId}, 5);
      expect(second, hasLength(5));
      expect(second.every((t) => t.videoId.startsWith('m')), isTrue);
    });

    test('another song, or a radio that ran out, goes back to the radio of the song', () async {
      final chips = withChip(songs: 5);
      final first = await chips.filterByChip('RDAT1', 'p1', 'Chill', 'a', {'a'}, 5);
      final seen = {'a', for (final t in first) t.videoId};
      final out = await chips.carryOn('a', const [], seen, 5);
      expect(out.map((t) => t.videoId), ['x'], reason: "the radio of the song");
      expect(chips.contextInfo().activeChip, isNull);
      expect(lines.any((l) => l.startsWith('the chip radio ran out after 5 songs')), isTrue);

      final other = withChip();
      await other.filterByChip('RDAT1', 'p1', 'Chill', 'a', {'a'}, 5);
      final b = await other.carryOn('b', const [], {'b'}, 5);
      expect(b.map((t) => t.videoId), ['y']);
      expect(other.contextInfo().activeChip, isNull, reason: 'the chip was for another song');
    });

    test('its songs do not start with the artist they follow, nor play one artist twice in a row', () async {
      final chips = withChip(pairs: true);
      final first = await chips.filterByChip('RDAT1', 'p1', 'Chill', 'a', {'a'}, 6, previousArtist: 'Star 0');
      expect(first, hasLength(6));
      expect(first.first.artist, isNot('Star 0'));
      for (var i = 1; i < first.length; i++) {
        expect(first[i].artist, isNot(first[i - 1].artist), reason: 'song $i');
      }
      expect(lines.any((l) => l.endsWith('songs moved apart so no artist plays twice in a row')), isTrue);
      // The next batch starts away from the artist the last one ended with
      final second = await chips.carryOn('a', const [], {'a', for (final t in first) t.videoId}, 4);
      expect(second.first.artist, isNot(first.last.artist));
    });
  });
  test('the discovery level is logged when it changes, and anything unknown is auto (G12)', () {
    final lines = <String>[];
    final level = SuggestionFeed(store: library, now: () => clock, log: lines.add, radio: (_) async => const []);
    level.setDiscovery('new');
    level.setDiscovery('new');
    expect(level.discovery, 'new');
    level.setDiscovery('nonsense');
    expect(level.discovery, 'auto');
    expect(lines, ['autoplay discovery set to new', 'autoplay discovery set to auto']);
  });

  test('asked for what is new, loved songs heard this week are not given back (G12)', () async {
    for (final id in ['f1', 'f2']) {
      library
        ..recordListen(song(id, 'Loved $id'))
        ..recordListen(song(id, 'Loved $id'))
        ..recordListen(song(id, 'Loved $id'));
    }
    clock += 3 * 24 * hour;
    radios['a'] = [ref('f1', 'Loved f1'), ref('f2', 'Loved f2'), for (var i = 0; i < 8; i++) ref('n$i', 'New $i')];
    final knows = await feed.after('a', {'a'}, 10);
    expect(knows.map((t) => t.videoId), anyOf(contains('f1'), contains('f2')), reason: 'by default they come back');
    feed.setDiscovery('new');
    final newer = await feed.after('a', {'a'}, 10);
    expect(newer.map((t) => t.videoId), isNot(contains('f1')));
    expect(newer.map((t) => t.videoId), isNot(contains('f2')));
  });

  group('the Familiar chip and the reasons (G10)', () {
    final lines = <String>[];
    SuggestionFeed make() => SuggestionFeed(
      store: library,
      now: () => clock,
      log: lines.add,
      radio: (id) async => radios[id] ?? (throw StateError('no radio')),
    );

    setUp(lines.clear);

    test('it gives what was liked, not what was heard in the last hour, and keeps it for the next batches', () async {
      for (var i = 0; i < 6; i++) {
        library.setLiked(song('l$i', 'Loved $i'), true);
      }
      clock += 2 * hour;
      library.recordListen(song('l0', 'Loved 0'));
      final familiar = make();
      final first = await familiar.filterByChip(SuggestionFeed.familiarId, null, 'Familiar', 'anchor', {'anchor'}, 3);
      expect(first, hasLength(3));
      expect(first.map((t) => t.videoId), isNot(contains('l0')), reason: 'heard a moment ago');
      expect(familiar.contextInfo().activeChip, 'Familiar');
      expect(familiar.contextInfo().reasons[first.first.videoId], 'familiar');
      expect(lines, contains('familiar chip: 3 songs (0 from downloads)'));
      final second = await familiar.carryOn('anchor', const [], {'anchor', ...first.map((t) => t.videoId)}, 3);
      expect(second.map((t) => t.videoId).toSet().intersection(first.map((t) => t.videoId).toSet()), isEmpty);
      expect(familiar.contextInfo().activeChip, 'Familiar', reason: 'kept like any chip');
    });

    test('without the internet it offers nothing, as the web keeps no downloads', () async {
      for (var i = 0; i < 6; i++) {
        library.setLiked(song('l$i', 'Loved $i'), true);
      }
      final offline = SuggestionFeed(
        store: library,
        now: () => clock,
        log: lines.add,
        online: () => false,
        radio: (id) async => radios[id] ?? (throw StateError('no radio')),
      );
      expect(await offline.filterByChip(SuggestionFeed.familiarId, null, 'Familiar', 'anchor', {'anchor'}, 3), isEmpty);
      expect(offline.contextInfo().activeChip, isNull);
    });

    test('with nothing loved it says so and the chip is not left on', () async {
      final familiar = make();
      expect(await familiar.filterByChip(SuggestionFeed.familiarId, null, 'Familiar', 'anchor', {'anchor'}, 3), isEmpty);
      expect(familiar.contextInfo().activeChip, isNull);
      expect(lines, contains('familiar chip found nothing fitting the context'));
    });

    test('each song of a batch carries the reason it was chosen, and none of it is logged', () async {
      library.recordListen(song('a', 'Known'));
      radios['a'] = [ref('x', 'New artist'), ref('y', 'Another')];
      final feed2 = make();
      final batch = await feed2.carryOn('a', const [], {'a'}, 5);
      final reasons = feed2.contextInfo().reasons;
      expect(batch, isNotEmpty);
      for (final t in batch) {
        expect(reasons[t.videoId], anyOf(startsWith('new'), startsWith('fond|'), startsWith('anchor|'), 'familiar'));
      }
      expect(reasons[batch.first.videoId], 'new', reason: 'an artist not heard before');
      expect(lines.any((l) => l.contains('New artist')), isFalse, reason: 'no names in the log');
    });
  });
  test('the chips of the song playing are had for the header before any round of autoplay ran', () async {
    var asked = 0;
    final warm = SuggestionFeed(
      store: library,
      now: () => clock,
      radio: (id) async => const [],
      watchNext: (id) async {
        asked++;
        return const WatchNext([], chips: [RadioChip('Mandopop', 'RDAT1', 'p1')]);
      },
    );
    expect(warm.contextInfo().chips, isEmpty);
    await warm.warmContext('a');
    expect(warm.contextInfo().chips.map((c) => c.label), ['Mandopop']);
    await warm.warmContext('b');
    expect(asked, 1, reason: 'asked once, then the chips are kept');
  });
}
