import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/web/taste.dart';
import 'package:sapoche/data/web/wire.dart';

// The cases of TasteTest.kt and SuggestionsTest.kt, for the Dart copy of the two

const day = 24 * 60 * 60 * 1000;
const now = 1000 * day;

TrackRef song(String id, [String? artist, int sec = 200]) =>
    TrackRef(id, 'Title $id', artist ?? 'Artist $id', null, sec * 1000);

Stamped heard(String id, [int daysAgo = 1, String? artist]) => Stamped(song(id, artist), now - daysAgo * day);

Taste taste({
  List<Stamped> heard = const [],
  List<Stamped> liked = const [],
  List<Stamped> skipped = const [],
  int Function(int)? hourOf,
}) => Taste(heard: heard, liked: liked, skipped: skipped, now: now, hourOf: hourOf ?? (_) => 12);

List<String> ids(List<TrackRef> list) => [for (final t in list) t.videoId];

void main() {
  group('taste', () {
    test('a song another member picked counts for less than one chosen', () {
      final others = Stamped(song('o'), now, ListenSource.weight(ListenSource.roomOther));
      // Half a point is just the line for an artist to be known; a skipped one of theirs does not weigh a whole skip
      expect(taste(heard: [others]).knows('Artist o'), isTrue);
      expect(taste(heard: [Stamped(song('o'), now, 0.4)]).knows('Artist o'), isFalse);
      final skipped = [
        for (final id in ['s', 't', 'u']) Stamped(song(id, 'Same'), now - day, ListenSource.weight(ListenSource.roomOther)),
      ];
      expect(taste(skipped: skipped).dislikes('Same'), isFalse);
      expect(taste(skipped: [heard('s', 1, 'Same'), heard('t', 1, 'Same'), heard('u', 1, 'Same')]).dislikes('Same'), isTrue);
    });

    test('only songs another member picked are weighed down', () {
      expect(ListenSource.weight(ListenSource.roomOther), 0.5);
      for (final source in [null, ListenSource.chosen, ListenSource.auto, ListenSource.shelf]) {
        expect(ListenSource.weight(source), 1.0);
      }
    });

    test('listen sources remember what autoplay and the shelves put on the queue', () {
      final sources = ListenSources(keep: 3);
      expect(sources.of('a'), ListenSource.chosen);
      sources
        ..mark(['a', 'b'], ListenSource.auto)
        ..mark(['c'], ListenSource.shelf);
      expect(['a', 'b', 'c'].map(sources.of), [ListenSource.auto, ListenSource.auto, ListenSource.shelf]);
      // Put on the queue by hand later, it is a choice again
      sources.mark(['a'], ListenSource.chosen);
      expect(sources.of('a'), ListenSource.chosen);
      // The oldest is forgotten past the limit
      sources.mark(['d', 'e'], ListenSource.auto);
      expect(sources.of('b'), ListenSource.chosen);
      expect(sources.of('e'), ListenSource.auto);
    });

    test("in a room the queue item says whether it was autoplay's or another member's", () {
      final sources = ListenSources()..mark(['v'], ListenSource.shelf);
      QueueEntry item(String by, {bool auto = false}) =>
          QueueEntry(id: 'i', videoId: 'v', title: 'T', artist: 'A', durMs: 1000, addedBy: by, auto: auto);
      expect(sources.of('v', item: item('dev-b', auto: true), you: 'dev-a'), ListenSource.auto);
      expect(sources.of('v', item: item('dev-b'), you: 'dev-a'), ListenSource.roomOther);
      expect(sources.of('v', item: item('dev-a'), you: 'dev-a'), ListenSource.shelf);
    });

    test('a song the person asked not to count is left out of everything it did', () {
      final listens = [heard('a', 1, 'Adele'), heard('a', 2, 'Adele'), heard('b', 1, 'Beck')];
      expect(taste(heard: listens).knows('Adele'), isTrue);
      final quiet = Taste(heard: listens, liked: const [], skipped: const [], now: now, hourOf: (_) => 12, quietSongs: {'a'});
      expect(quiet.knows('Adele'), isFalse, reason: "the plays of that song were all of the artist's");
      expect(quiet.songScore('a'), 0);
      expect(quiet.knows('Beck'), isTrue);
      expect(quiet.seeds(5), ['b']);
    });

    test('an artist the person wants fewer suggestions of has no score, is no seed and is never offered', () {
      final listens = [heard('a', 1, 'Adele'), heard('b', 1, 'Beck'), heard('c', 1, 'Cher')];
      final quiet = Taste(heard: listens, liked: const [], skipped: const [], now: now, hourOf: (_) => 12, quietArtists: {'beck'});
      expect(quiet.isQuiet('Beck - Topic'), isTrue);
      expect(quiet.knows('Beck'), isFalse);
      expect(quiet.artistScore('Beck'), 0);
      expect(quiet.seeds(5)..sort(), ['a', 'c']);
      expect([for (final t in quiet.offer(5)) t.videoId]..sort(), ['a', 'c'], reason: 'and a room is not told of them');
      // The songs are still in the taste, so they can still be played and shown where they were
      expect(quiet.songScore('b'), greaterThan(0));
    });

    test('a song a new person started with counts as heard when it was chosen', () {
      const label = '{"videoId":"bNp9pn0ni3I","title":"Chiều hôm ấy","artist":"Jaykii","thumb":"https://x/t.jpg","durMs":215000}';
      final track = TasteMarks.starterTrack(label)!;
      expect((track.videoId, track.title, track.artist, track.durMs), ('bNp9pn0ni3I', 'Chiều hôm ấy', 'Jaykii', 215000));
      expect(taste(heard: [Stamped(TrackRef.of(track), now - day)]).knows('Jaykii'), isTrue);
      expect(TasteMarks.starterTrack('not json'), isNull);
      expect(TasteMarks.starterTrack('{"title":"no id"}'), isNull);
      expect(TasteMarks.starterTrack(TasteMarks.starterLabel(track))!.videoId, 'bNp9pn0ni3I');
    });

    test('listen sources encode and restore across restarts respecting the limit and notifying on change', () {
      var changes = 0;
      final first = ListenSources(keep: 2)..onChange = () => changes++;
      first.mark(['a'], ListenSource.auto);
      first.mark(['b'], ListenSource.shelf);
      first.mark(['c'], ListenSource.auto);
      expect(changes, 3);
      final encoded = first.encode();

      final restored = ListenSources(keep: 2);
      final count = restored.restore('$encoded\nbadline\n\tauto\nx\tchosen');
      expect(count, 2);
      expect(restored.of('a'), ListenSource.chosen);
      expect(restored.of('b'), ListenSource.shelf);
      expect(restored.of('c'), ListenSource.auto);
    });

    test('skipWeight halves chosen skips and dislikes requires two distinct songs', () {
      expect(ListenSource.skipWeight(ListenSource.chosen), 0.5);
      expect(ListenSource.skipWeight(ListenSource.roomOther), 0.5);
      expect(ListenSource.skipWeight(ListenSource.auto), 1.0);
      expect(ListenSource.skipWeight(ListenSource.shelf), 1.0);

      final oneSongRepeated = taste(skipped: [heard('a1', 1, 'Band'), heard('a1', 2, 'Band'), heard('a1', 3, 'Band')]);
      expect(oneSongRepeated.dislikes('Band'), isFalse);

      final twoSongs = taste(skipped: [heard('a1', 1, 'Band'), heard('a2', 2, 'Band')]);
      expect(twoSongs.dislikes('Band'), isTrue);
    });

    test('an artist is known once listened to', () {
      final t = taste(heard: [heard('a', 1, 'Jack, K-ICM')]);
      expect(t.knows('Jack'), isTrue);
      expect(t.knows('jack - Topic'), isTrue);
      expect(t.knows('Someone else'), isFalse);
    });

    test('old listens count for less than new ones', () {
      final t = taste(heard: [heard('old', 90), heard('new', 1)]);
      // Three half-lives later a listen is worth an eighth: the artist is not known any more
      expect(t.knows('Artist old'), isFalse);
      expect(t.knows('Artist new'), isTrue);
    });

    test('songs left again and again make an artist disliked', () {
      final skips = [heard('a', 1, 'Same'), heard('b', 2, 'Same')];
      expect(taste(skipped: skips).dislikes('Same'), isTrue);
      // A heard song of the artist makes up for a skip
      expect(taste(heard: [heard('c', 1, 'Same')], skipped: skips).dislikes('Same'), isFalse);
    });

    test('a like weighs more than a listen', () {
      final t = taste(heard: [heard('a'), heard('b'), heard('b', 2)], liked: [heard('a')]);
      expect(t.seeds(2), ['a', 'b'], reason: 'a: 1 listen and a like beat b: 2 listens');
    });

    test('seeds are the best loved songs, one for each artist', () {
      final listens = [
        heard('a1', 1, 'A'), heard('a1', 2, 'A'), heard('a1', 3, 'A'),
        heard('a2', 1, 'A'), heard('a2', 2, 'A'),
        heard('b1', 1, 'B'),
        heard('c1', 1, 'C'),
      ];
      expect(taste(heard: listens).seeds(3), ['a1', 'b1', 'c1']);
    });

    test('a song from a file on this device is never a seed, but still tells what is liked', () {
      final t = taste(heard: [heard('local:0123456789abcdef', 1, 'Mine'), heard('b', 2, 'Other')]);
      expect(t.seeds(5), ['b']);
      expect(t.knows('Mine'), isTrue);
    });

    test('what is played at this hour does not seed from a file on this device', () {
      final plays = [for (var i = 1; i <= 6; i++) heard('local:0123456789abcdef', i, 'Mine')];
      expect(taste(heard: plays).contextSeeds('afternoon'), isEmpty);
    });

    test('a second song of an artist fills a seed that would be empty', () {
      final listens = [heard('a1', 1, 'A'), heard('a1', 2, 'A'), heard('a2', 1, 'A'), heard('b1', 1, 'B')];
      expect(taste(heard: listens).seeds(3), ['a1', 'b1', 'a2']);
    });

    test('songs that were only skipped are not seeds, nor are blocked ones', () {
      final t = taste(heard: [heard('a'), heard('b'), heard('c')], skipped: [heard('c'), heard('c', 2)]);
      expect(t.seeds(5), ['a', 'b']);
      expect(t.seeds(5, const Blocklist(songs: {'a'})), ['b']);
      expect(t.seeds(5, const Blocklist(artists: {'artist b'})), ['a']);
    });

    test('nothing is known about someone who has not listened', () {
      final t = taste();
      expect(t.seeds(5), isEmpty);
      expect(t.knows('Anyone'), isFalse);
      expect(t.dislikes('Anyone'), isFalse);
    });

    test('the time of day is cut in four', () {
      expect(
        [4, 5, 10, 11, 16, 17, 21, 22].map(Taste.bucketOf),
        ['night', 'morning', 'morning', 'afternoon', 'afternoon', 'evening', 'evening', 'night'],
      );
    });

    test('what is played at this hour seeds the mix for it', () {
      // Each listen has a moment of its own, so the test can say which hour it was at
      Stamped at(String id, int daysAgo, int ms) => Stamped(song(id), now - daysAgo * day - ms);
      final morning = [for (var i = 1; i <= 5; i++) at('m1', i, 1000), for (var i = 1; i <= 2; i++) at('m2', i, 2000)];
      final evening = [for (var i = 1; i <= 3; i++) at('e1', i, 3000)];
      const hours = {1000: 8, 2000: 8, 3000: 20};
      final t = taste(heard: [...morning, ...evening], hourOf: (s) => hours[(now - s) % day]!);
      expect(ids(t.contextSeeds('morning')), ['m1', 'm2']);
      expect(ids(t.contextSeeds('evening')), isEmpty, reason: 'three listens do not make a habit');
      expect(t.contextSeeds('night'), isEmpty);
    });

    test('the songs heard last are what autoplay falls back on', () {
      final listens = [
        heard('old', 9),
        heard('a1', 3, 'A'),
        heard('a2', 4, 'A'),
        heard('new', 1),
        heard('left', 2),
        heard('used', 1),
        heard('local:0123456789abcdef', 1),
      ];
      final t = taste(heard: listens, skipped: [heard('left', 1)]);
      // One for each artist, the latest first; not a song used already, left more than heard, or from a file
      expect(ids(t.recentSeeds({'used'}, count: 5)), ['new', 'a1', 'old']);
      expect(ids(t.recentSeeds({'used'}, count: 1)), ['new']);
      expect(ids(t.recentSeeds({'used'}, block: const Blocklist(songs: {'new'}), count: 5)), ['a1', 'old']);
    });

    test('two songs of one artist are one seed for a time of day', () {
      final listens = [
        for (var i = 1; i <= 4; i++) heard('s1', i, 'Same'),
        for (var i = 1; i <= 3; i++) heard('s2', i, 'Same'),
        heard('o', 1, 'Other'),
      ];
      expect(ids(taste(heard: listens).contextSeeds('afternoon')), ['s1', 'o']);
    });

    test('an artist is a name in plain letters', () {
      expect(Taste.artistKey('Sơn Tùng M-TP'), 'sơn tùng m tp');
      expect(Taste.artistKey('Jack & K-ICM'), 'jack');
      expect(Taste.artistKey('Noo Phước Thịnh - Topic'), 'noo phước thịnh');
      expect(Taste.artistLabel('Jack, K-ICM'), 'Jack');
    });

    test('an artist credit is split at "và" and "x" but not inside a name', () {
      expect(Taste.artistKey('Hà và Nam'), 'hà');
      expect(Taste.artistKey('Alex'), 'alex');
      expect(Taste.artistKey('Andy and Bo'), 'andy');
      expect(Taste.artistKey('Soobin x Hoàng'), 'soobin');
    });
    test('one song played over and over makes an artist less loved than many songs', () {
      final one = taste(heard: [for (var d = 1; d <= 4; d++) heard('x', d, 'One')]);
      final many = taste(heard: [for (var d = 1; d <= 4; d++) heard('m$d', d, 'Many')]);
      expect(one.artistScore('One'), lessThan(many.artistScore('Many')));
      expect(one.songScore('x'), greaterThan(many.songScore('m1')), reason: 'the song itself keeps every listen');
      expect(Taste.diminished(4), closeTo(1 + log(4), 1e-9));
      expect(Taste.diminished(0.5), 0.5);
    });

    test('a guest of a song gets a share of it when the person hears them as the first artist too', () {
      final alone = taste(heard: [heard('g', 1, 'Guest')]);
      final featured = taste(heard: [heard('g', 1, 'Guest'), heard('a', 1, 'Main feat. Guest')]);
      expect(featured.artistScore('Guest'), closeTo(alone.artistScore('Guest') * 1.5, 1e-9));
      // A word of a band's name is never taken for an artist
      expect([for (final a in taste(heard: [heard('m', 1, 'Mumford & Sons')]).artistScores()) a.key], ['mumford']);
    });

    test('every artist of a credit, the first first', () {
      expect(Taste.artistKeys('A feat. B & C'), ['a', 'b', 'c']);
      expect(Taste.artistKeys('Sơn Tùng M-TP - Topic'), ['sơn tùng m tp']);
      expect(Taste.artistKeys('Jack, K-ICM, Jack'), ['jack', 'k icm']);
    });

    test('half the seeds take turns from day to day', () {
      Taste on(int d) => Taste(
        heard: [
          for (var n = 1; n <= 30; n++)
            for (var i = 1; i <= 31 - n; i++) Stamped(song('s$n', 'Artist $n'), d * day - i * 1000),
        ],
        liked: const [],
        skipped: const [],
        now: d * day,
      );
      final today = on(1000).seeds(8);
      final tomorrow = on(1001).seeds(8);
      expect(today, hasLength(8));
      expect(today.take(4), ['s1', 's2', 's3', 's4'], reason: 'the best loved are always there');
      expect(tomorrow.take(4), today.take(4));
      expect(tomorrow.skip(4), isNot(today.skip(4)), reason: 'the rest take turns');
      expect(on(1000).seeds(8), today, reason: 'the same all day');
      expect(today.skip(4).every((id) => int.parse(id.substring(1)) >= 5 && int.parse(id.substring(1)) <= 24), isTrue);
    });

    test('a listen left before half of the song counts for half', () {
      expect(Taste.share(20), Taste.partial);
      expect(Taste.share(50), 1.0);
      expect(Taste.share(null), 1.0, reason: 'not known: it still plays, or was heard before this was kept');
      expect(Taste.playedPct(40000, 200000), 20);
      expect(Taste.playedPct(250000, 200000), 100);
      expect(Taste.playedPct(40000, 0), isNull);
      Taste at(int? pct) => Taste(heard: [Stamped(song('a'), now - day, Taste.share(pct))], liked: const [], skipped: const [], now: now);
      expect(at(20).songScore('a'), closeTo(at(95).songScore('a') / 2, 1e-9));
    });

    test("the seeds turn at the person's midnight, not at UTC's", () {
      const hanoi = 7 * 60 * 60 * 1000;
      // 23:30 and 00:30 in Hanoi are 16:30 and 17:30 of the same day in UTC
      final before = 1000 * day + (16 * 60 + 30) * 60000;
      final after = before + 60 * 60000;
      expect(Taste.dayOf(after, hanoi), Taste.dayOf(before, hanoi) + 1);
      expect(Taste.dayOf(after, 0), Taste.dayOf(before, 0));
    });

    test('a single old skip or skip plus listen does not reject a song forever', () {
      final taste = Taste(
        heard: [Stamped(song('rec', 'A'), now - day)],
        liked: const [],
        skipped: [
          Stamped(song('old', 'B'), now - 60 * day),
          Stamped(song('rec', 'A'), now - day),
          Stamped(song('bad', 'C'), now - day),
        ],
        now: now,
      );
      expect(taste.rejects('old'), isFalse);
      expect(taste.rejects('rec'), isFalse);
      expect(taste.rejects('bad'), isTrue);
      expect(ids(Suggestions.rank([song('old', 'B'), song('rec', 'A'), song('bad', 'C')], taste)), ['old', 'rec']);
    });
  });

  group('suggestions', () {
    TrackRef track(String id, [int sec = 200]) => TrackRef(id, 'Title $id', 'Artist', null, sec * 1000);
    TrackRef by(String id, String artist) => TrackRef(id, 'Title $id', artist, null, 200000);
    Taste tasteOf(List<String> known) =>
        Taste(heard: [for (var i = 0; i < known.length; i++) Stamped(by('k$i', known[i]), now - 1000)], liked: const [], skipped: const [], now: now);

    test('seeds take turns', () {
      final mixed = Suggestions.mix([
        [track('a1'), track('a2'), track('a3')],
        [track('b1'), track('b2')],
        [track('c1')],
      ], {}, 10);
      expect(ids(mixed), ['a1', 'b1', 'c1', 'a2', 'b2', 'a3']);
    });

    test('hour long mixes and clips are not songs', () {
      final mixed = Suggestions.mix([
        [track('mix', 3600), track('clip', 20), track('ok'), track('edge', 600), track('short', 60)],
      ], {}, 10);
      expect(ids(mixed), ['ok', 'edge', 'short']);
    });

    test('songs already known are left out', () {
      final mixed = Suggestions.mix([
        [track('a'), track('b'), track('c')],
      ], {'a', 'c'}, 10);
      expect(ids(mixed), ['b']);
    });

    test('a song two seeds agree on comes once', () {
      final mixed = Suggestions.mix([
        [track('x'), track('a')],
        [track('x'), track('b')],
      ], {}, 10);
      expect(ids(mixed), ['x', 'b', 'a'], reason: 'the second seed skips the repeat and gives its next song');
    });

    test('the video, the audio and the lyrics of one song are one song', () {
      String key(String title, String artist) => Suggestions.songKey(TrackRef('id', title, artist, null, 200000));
      final lacTroi = key('Lạc Trôi', 'Sơn Tùng M-TP - Topic');
      expect(key('Lạc Trôi (Official Music Video)', 'Sơn Tùng M-TP Official'), lacTroi);
      expect(key('Sơn Tùng M-TP - Lạc Trôi [Lyrics]', 'Sơn Tùng M-TP'), lacTroi);
      expect(key('LẠC TRÔI | OFFICIAL MV', 'Sơn Tùng M-TP'), lacTroi);
      expect(key('Lạc Trôi ft. Someone', 'Sơn Tùng M-TP'), lacTroi);
      expect(key('Adele - Hello (Live at the BBC)', 'AdeleVEVO'), key('Hello', 'Adele'));
      expect(key('Hello', 'Adele'), isNot(key('Hello', 'Lionel Richie')), reason: 'the same title by another artist');
      expect(key('Hello - Remix', 'Adele'), isNot(key('Hello', 'Adele')), reason: 'a dash that is not the artist stays');
      expect(key('(Official Video)', 'Adele'), 'id', reason: 'a title of nothing but brackets is only itself');
    });

    test('another version of a song taken or left out comes no more', () {
      TrackRef t(String id, String title) => TrackRef(id, title, 'Adele', null, 200000);
      var versions = 0;
      final mixed = Suggestions.mix(
        [
          [t('seed', 'Hello'), t('mv', 'Hello (Official Video)'), t('a', 'Skyfall')],
          [t('b', 'Skyfall [Lyrics]'), t('c', 'Easy On Me')],
        ],
        {'seed'},
        10,
        null,
        () => versions++,
      );
      expect([for (final x in mixed) x.videoId], ['a', 'c']);
      expect(versions, 2);
      final taste = Taste(heard: const [], liked: const [], skipped: const [], now: 0);
      final lists = [
        [t('seed', 'Hello'), t('mv', 'Hello (Official Video)'), t('a', 'Skyfall'), t('b', 'Skyfall [Lyrics]')],
      ];
      expect([for (final x in Suggestions.compose(lists, taste, const Blocklist(), {'seed'}, 10)) x.videoId], ['a']);
      expect([for (final x in Suggestions.discover(lists, taste, const Blocklist(), {'seed'}, 10)) x.videoId], ['a']);
    });

    test("a room that left two of autoplay's songs in a row is not given more like the last one", () {
      const seeds = ['a3', 'm1', 'o1'];
      expect(Suggestions.roomSeeds(seeds, ['a3', 'a2', 'a1'], {'a1'}), ['m1', 'o1']);
      expect(Suggestions.roomSeeds(seeds, ['a3', 'a2', 'a1'], {'a2', 'a1'}), seeds, reason: 'one left is not enough');
      expect(Suggestions.roomSeeds(['m1'], const [], const {}), ['m1'], reason: "a member's song is never left out");
      expect(Suggestions.roomSeeds(['a3'], ['a3', 'a2'], const {}), ['a3'], reason: 'with no other seed it stays');
    });

    test('it stops at the limit', () {
      final mixed = Suggestions.mix([
        [track('a'), track('b')],
        [track('c'), track('d')],
      ], {}, 3);
      expect(ids(mixed), ['a', 'c', 'b']);
    });

    test('a seed that has nothing does not hold up the others', () {
      final mixed = Suggestions.mix([
        const [],
        [track('a'), track('b')],
      ], {}, 10);
      expect(ids(mixed), ['a', 'b']);
    });

    test('nothing in, nothing out', () {
      expect(Suggestions.mix(const [], {}, 5), isEmpty);
      expect(Suggestions.mix([[track('a')]], {}, 0), isEmpty);
    });

    test('what the mix is told to refuse stays out', () {
      final mixed = Suggestions.mix([
        [track('a'), track('b'), track('c')],
      ], {}, 10, (t) => t.videoId != 'b');
      expect(ids(mixed), ['a', 'c']);
    });

    test('mostly artists the person knows, with new ones in between', () {
      final known = [for (var i = 1; i <= 9; i++) by('k$i', 'Known $i')];
      final fresh = [for (var i = 1; i <= 9; i++) by('f$i', 'Fresh $i')];
      final t = tasteOf([for (var i = 1; i <= 9; i++) 'Known $i']);
      final mixed = Suggestions.compose([[...known, ...fresh]], t, const Blocklist(), {}, 10);
      // Three of ten come from artists the person does not know, at the third, sixth and ninth place
      expect(ids(mixed), ['k1', 'k2', 'f1', 'k3', 'k4', 'f2', 'k5', 'k6', 'f3', 'k7']);
    });

    test('when one kind runs out the other fills the list', () {
      final t = tasteOf(['Known']);
      final onlyFresh = Suggestions.compose([
        [by('f1', 'A'), by('f2', 'B'), by('f3', 'C')],
      ], t, const Blocklist(), {}, 10);
      expect(ids(onlyFresh), ['f1', 'f2', 'f3']);
      final onlyKnown = Suggestions.compose([
        [by('k1', 'Known'), by('k2', 'Known'), by('k3', 'Known')],
      ], t, const Blocklist(), {}, 10);
      expect(ids(onlyKnown), ['k1', 'k2'], reason: 'and no artist comes more than twice');
    });

    test('blocked and disliked artists are never offered', () {
      final skipped = [Stamped(by('s1', 'Disliked'), now - 1000), Stamped(by('s2', 'Disliked'), now - 2000)];
      final t = Taste(heard: const [], liked: const [], skipped: skipped, now: now);
      final lists = [
        [by('a', 'Disliked'), by('b', 'Blocked'), by('c', 'Fine'), by('d', 'Fine 2')],
      ];
      final mixed = Suggestions.compose(lists, t, const Blocklist(artists: {'blocked'}), {'d'}, 10);
      expect(ids(mixed), ['c']);
    });

    test('an artist the person wants fewer suggestions of is no stranger to be tried', () {
      final t = Taste(
        heard: [Stamped(by('k0', 'Known'), now - 1000)],
        liked: const [],
        skipped: const [],
        now: now,
        quietArtists: {'quiet'},
      );
      final lists = [
        [by('q1', 'Quiet'), by('n1', 'New'), by('k1', 'Known')],
      ];
      expect(ids(Suggestions.discover(lists, t, const Blocklist(), {}, 10)), ['n1']);
      expect(ids(Suggestions.compose(lists, t, const Blocklist(), {}, 10)), ['k1', 'n1']);
      // And autoplay does not keep a place for them either
      final ranked = Suggestions.rank([by('a', 'Known'), by('b', 'Known 2'), by('c', 'Known 3'), by('d', 'Known 4'), by('q', 'Quiet'), by('s', 'Stranger')], t);
      expect(ranked[4].videoId, 's');
    });

    test('discover offers one song of each artist that is new', () {
      final t = tasteOf(['Known']);
      final lists = [
        [by('k1', 'Known'), by('n1', 'New'), by('n2', 'New'), by('m1', 'More')],
        [by('o1', 'Other'), by('n3', 'New')],
      ];
      expect(ids(Suggestions.discover(lists, t, const Blocklist(), {}, 10)), ['n1', 'o1', 'm1']);
      expect(ids(Suggestions.discover(lists, t, const Blocklist(), {}, 1)), ['n1']);
    });

    test('ranking keeps the order of the radio for a stranger', () {
      final list = [by('a', 'X'), by('b', 'Y'), by('c', 'Z'), by('d', 'W')];
      expect(ids(Suggestions.rank(list, taste())), ['a', 'b', 'c', 'd']);
    });

    test('ranking lifts songs by artists the person loves, a few places at most', () {
      final t = tasteOf(['Loved']);
      // The loved artist's song stands fifth: what it adds is worth four places, and no more
      final list = [by('a', 'A'), by('b', 'B'), by('c', 'C'), by('d', 'D'), by('e', 'Loved')];
      expect(ids(Suggestions.rank(list, t)), ['e', 'a', 'b', 'c', 'd']);
      final far = [for (final x in 'abcdefgh'.split('')) by(x, x.toUpperCase()), by('i', 'Loved')];
      expect(ids(Suggestions.rank(far, t)).first, 'a', reason: 'at the ninth place it does not reach the top');
    });

    test('a song left more than it was heard is dropped', () {
      final t = taste(skipped: [Stamped(by('bad', 'Y'), now - 1000)]);
      expect(ids(Suggestions.rank([by('bad', 'Y'), by('ok', 'Z')], t)), ['ok']);
    });

    test('no artist comes more than twice in a ranking', () {
      final list = [for (var i = 1; i <= 8; i++) by('k$i', 'Known'), by('n1', 'New 1'), by('n2', 'New 2')];
      expect(ids(Suggestions.rank(list, tasteOf(['Known']))), ['k1', 'k2', 'n1', 'n2']);
    });

    test('every fifth place is for an artist not known yet when the list has one', () {
      final t = tasteOf(['A', 'B', 'C', 'D', 'E']);
      final list = [by('a', 'A'), by('b', 'B'), by('c', 'C'), by('d', 'D'), by('e', 'E'), by('s', 'Stranger')];
      // By score e would be fifth; the place is for the stranger
      expect(ids(Suggestions.rank(list, t)), ['a', 'b', 'c', 'd', 's', 'e']);
      expect(ids(Suggestions.rank(list.sublist(0, 5), t)), ['a', 'b', 'c', 'd', 'e']);
    });

    test("the room's taste counts every member the same and lifts what others shared, for half of the weight (G9)", () {
      final room = Suggestions.groupTaste([
        ['Friend', 'Friend', 'Solo'],
        ['friend'],
        ['Other'],
      ]);
      expect(room[Taste.artistKey('Friend')], 1.0, reason: 'two of three members shared it, the most shared');
      expect(room[Taste.artistKey('Other')], 0.5, reason: 'one of three: half as much');
      expect(room[Taste.artistKey('Solo')], 0.5, reason: 'a member who shares two songs of an artist counts once');
      expect(Suggestions.groupTaste(const []), isEmpty);
      expect(Suggestions.groupTaste(const [[], []]), isEmpty);

      final mine = tasteOf(['Mine']);
      final list = [by('a', 'A'), by('b', 'B'), by('c', 'C'), by('d', 'Friend'), by('e', 'E'), by('f', 'F')];
      final alone = ids(Suggestions.rank(list, mine));
      final together = ids(Suggestions.rank(list, mine, const {}, const {}, 5, const {}, null, null, false, const {}, 0.5, 1, 1.0, room));
      expect(together.indexOf('d'), lessThan(alone.indexOf('d')), reason: "the room's favourite is pulled up, as Jam does");
      expect({...together}, {...alone}, reason: 'nothing is added or lost');
      final withMine = [by('a', 'A'), by('m', 'Mine'), by('e', 'Friend')];
      final half = Suggestions.groupTaste([
        ['Friend'],
      ]);
      expect(ids(Suggestions.rank(withMine, mine, const {}, const {}, 5, const {}, null, null, false, const {}, 0.5, 1, 1.0, half)).first, 'm',
          reason: "half and half: the device's own favourite still comes first");
    });

    test('ranking gives the same order every time', () {
      final t = tasteOf(['Known']);
      final list = [by('a', 'Known'), by('b', 'B'), by('c', 'Known'), by('d', 'D'), by('e', 'E'), by('f', 'F')];
      expect(ids(Suggestions.rank(list, t)), ids(Suggestions.rank(list, t)));
    });

    test('the taste tells how much each artist and each song is loved', () {
      final t = taste(
        heard: [heard('a', 1, 'Adele - Topic'), heard('b', 1, 'Adele')],
        skipped: [Stamped(song('x', 'Beck'), now)],
      );
      final artists = t.artistScores();
      expect(artists.first.key, 'adele');
      expect(artists.first.label, 'Adele');
      expect(artists.last.score, lessThan(0));
      expect(t.songScore('x'), lessThan(0));
      expect(t.songScore('unknown'), 0);
      // Either way counts: a song left again and again weighs as much as one loved
      expect(t.songScores(limit: 1).keys, ['x']);
    });

    test('autoplay carries on from the chosen song and the last song heard', () {
      // Autoplay's songs after the chosen song "c", the latest first: a3 was left, a2 was heard
      expect(Suggestions.carryOnSeeds('c', ['a3', 'a2', 'a1'], {'a2', 'a1'}), ['c', 'a2']);
      expect(Suggestions.carryOnSeeds('c', [], {}), ['c']);
    });

    test('after two songs left in a row autoplay goes back to the chosen song', () {
      expect(Suggestions.skipStreak(['a3', 'a2', 'a1'], {'a1'}), 2);
      expect(Suggestions.carryOnSeeds('c', ['a3', 'a2', 'a1'], {'a1'}), ['c']);
    });

    test('two songs of one artist are kept apart, also from the song before the first (G7)', () {
      final list = [by('a1', 'A'), by('a2', 'A'), by('b1', 'B'), by('c1', 'C'), by('a3', 'A')];
      final spread = Suggestions.keepApart(list, 'A');
      expect(ids(spread.list), ['b1', 'a1', 'c1', 'a2', 'a3']);
      expect(spread.moved, 2);
      expect(ids(Suggestions.keepApart(list, 'B').list), ['a1', 'b1', 'a2', 'c1', 'a3']);
    });

    test('songs of one artist stay together when there is no other to put between (G7)', () {
      final spread = Suggestions.keepApart([by('a1', 'A'), by('a2', 'A'), by('a3', 'A')], 'A');
      expect(ids(spread.list), ['a1', 'a2', 'a3']);
      expect(spread.moved, 0);
    });

    test('only the moves within the batch are counted (G7)', () {
      final spread = Suggestions.keepApart([by('a1', 'A'), by('b1', 'B'), by('b2', 'B'), by('c1', 'C')], null, within: 2);
      expect(ids(spread.list), ['a1', 'b1', 'c1', 'b2']);
      expect(spread.moved, 0);
    });

    test('asked for what the person knows, two loved songs in five may come back; asked for what is new, fondness counts for half (G12)', () {
      const hour = 60 * 60 * 1000;
      final listens = [
        for (final id in ['f1', 'f2'])
          for (var i = 1; i <= 3; i++) Stamped(by(id, 'Loved $id'), now - 3 * 24 * hour - i * hour),
      ];
      final t = Taste(heard: listens, liked: const [], skipped: const [], now: now);
      final list = [by('f1', 'Loved f1'), by('f2', 'Loved f2'), by('a', 'A'), by('b', 'B'), by('c', 'C'), by('d', 'D'), by('e', 'E')];
      expect(ids(Suggestions.rank(list, t, const {'f1', 'f2'}, const {}, 5, const {}, null, null, false, const {}, 0.5, 2)), ['a', 'f1', 'f2', 'b', 'c', 'd', 'e']);

      final loved = tasteOf(['Loved']);
      final fifth = [by('a', 'A'), by('b', 'B'), by('c', 'C'), by('d', 'D'), by('e', 'Loved')];
      expect(ids(Suggestions.rank(fifth, loved)), ['e', 'a', 'b', 'c', 'd']);
      expect(ids(Suggestions.rank(fifth, loved, const {}, const {}, 5, const {}, null, null, false, const {}, 0.5, 1, 0.0)).first, 'a', reason: 'the loved artist is not lifted to the top');
    });

    test('a loved song heard this week comes back once it rested, one in five at most and never first', () {
      const hour = 60 * 60 * 1000;
      final listens = [
        for (final id in ['f1', 'f2'])
          for (var i = 1; i <= 3; i++) Stamped(by(id, 'Loved $id'), now - 3 * 24 * hour - i * hour),
        Stamped(by('once', 'Once'), now - 3 * 24 * hour),
      ];
      final t = Taste(heard: listens, liked: const [], skipped: const [], now: now);
      expect(Suggestions.familiar({'f1', 'f2', 'once'}, {'f2'}, t), {'f1'}, reason: 'f2 was heard lately, once is not loved enough');
      const familiar = {'f1', 'f2'};
      final list = [by('f1', 'Loved f1'), by('f2', 'Loved f2'), by('a', 'A'), by('b', 'B'), by('c', 'C'), by('d', 'D'), by('e', 'E')];
      expect(ids(Suggestions.rank(list, t, familiar)), ['a', 'f1', 'b', 'c', 'd', 'e', 'f2']);
      // Loved songs alone are better than nothing
      expect(ids(Suggestions.rank(list.take(2).toList(), t, familiar)), ['f1', 'f2']);
    });
  });
}
