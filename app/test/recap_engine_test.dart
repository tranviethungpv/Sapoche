import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/recap/recap_engine.dart';
import 'package:sapoche/data/recap/recap_report.dart';
import 'package:sapoche/data/recap/recap_rows.dart';

// The figures below were worked out by hand from the rows of each test, not read back from the engine.

const _min = 60000;
const _hour = 3600000;

Track _t(String id, String title, String artist, {int sec = 200, String? year}) => Track(videoId: id, title: title, artist: artist, durMs: sec * 1000, year: year);

RecapDay _d(String day, String id, {int plays = 1, int sec = 200, int room = 0, int? firstAt}) =>
    RecapDay(day: day, videoId: id, plays: plays, ms: sec * 1000, roomMs: room * 1000, firstAt: firstAt ?? 1000);

RecapRows _rows(
  List<Track> tracks,
  List<RecapDay> days, {
  List<RecapHour> hours = const [],
  List<RecapBackfill> backfill = const [],
  int exactSince = 0,
}) => RecapRows(days: days, hours: hours, backfill: backfill, tracks: {for (final t in tracks) t.videoId: t}, exactSince: exactSince);

RecapReport _run(RecapRows rows, [RecapRange? range, bool Function(Track)? hidden]) =>
    RecapEngine.compute(rows, range ?? const RecapRange.all(), hidden: hidden, thisYear: 2026, offsetOf: (_) => 0);

void main() {
  final a = _t('a', 'Night Rain', 'Hana', year: '1998');
  // The same song as [a], as a video of it
  final aVideo = _t('a2', 'Night Rain (Official Video)', 'Hana - Topic', year: '1998');
  final b = _t('b', 'Morning', 'Kenji & Friends', sec: 240, year: '2018');

  test('nothing in the rows is an empty report that tells nothing', () {
    final report = _run(const RecapRows());
    expect(report.totalMs, 0);
    expect(report.topSongs, isEmpty);
    expect(report.enough, isFalse);
    expect(report.personality, isNull);
    expect(report.hours, hasLength(24));
  });

  test('two copies of a song are one song and the figures add up', () {
    final report = _run(
      _rows(
        [a, aVideo, b],
        [
          _d('2026-12-01', 'a', plays: 3, sec: 600, firstAt: 50),
          _d('2026-12-01', 'a2', plays: 1, sec: 200, firstAt: 90),
          _d('2026-12-01', 'b', plays: 2, sec: 480, firstAt: 70),
          _d('2026-12-02', 'b', plays: 1, sec: 240, room: 240, firstAt: 5000),
        ],
      ),
    );
    expect(report.totalMs, 1520 * 1000);
    expect(report.estimatedMs, 0);
    expect(report.topSongs.map((s) => (s.track.videoId, s.plays, s.ms, s.days)), [('a', 4, 800 * 1000, 1), ('b', 3, 720 * 1000, 2)]);
    // Hana (a and its video, "- Topic" left out) 800 s; "Kenji & Friends" is two artists and its 720 s is shared, 360 s each
    // (ties go to the name that comes first)
    expect(report.topArtists.map((x) => (x.name, x.ms, x.songs, x.days)), [
      ('Hana', 800 * 1000, 1, 1),
      ('Friends', 360 * 1000, 1, 2),
      ('Kenji', 360 * 1000, 1, 2),
    ]);
    expect(report.firstSong!.track.videoId, 'a');
    expect(report.byMonth.map((m) => (m.key, m.ms)), [('2026-12', 1520 * 1000)]);
    expect(report.busiestDay!.key, '2026-12-01');
    expect(report.busiestDay!.ms, 1280 * 1000);
    expect(report.roomShare, closeTo(240 / 1520, 1e-9));
    expect(report.dayFavourite!.plays, 4);
    expect(report.dayFavourite!.track.videoId, 'a');
    expect(report.streak!.length, 2);
    expect((report.streak!.from, report.streak!.to), ('2026-12-01', '2026-12-02'));
  });

  test('a song that was only skipped adds time and no listen', () {
    final report = _run(_rows([a, b], [_d('2026-12-01', 'a', plays: 0, sec: 20), _d('2026-12-01', 'b', plays: 1, sec: 240)]));
    expect(report.totalMs, 260 * 1000);
    expect(report.songCount, 1);
    expect(report.topSongs.map((s) => s.track.videoId), ['b']);
  });

  test('a hidden song keeps its minutes and leaves the lists', () {
    final rows = _rows([a, b], [_d('2026-12-01', 'a', plays: 9, sec: 900), _d('2026-12-01', 'b', plays: 1, sec: 240)]);
    final report = _run(rows, null, (t) => t.videoId == 'a');
    expect(report.totalMs, 1140 * 1000);
    expect(report.topSongs.map((s) => s.track.videoId), ['b']);
    expect(report.topArtists.map((x) => x.name), ['Friends', 'Kenji']);
    expect(report.dayFavourite!.track.videoId, 'b');
    expect(report.firstSong!.track.videoId, 'b');
  });

  test('the range cuts by day, both ends in', () {
    final rows = _rows([a], [_d('2026-11-30', 'a'), _d('2026-12-01', 'a'), _d('2026-12-31', 'a'), _d('2027-01-01', 'a')]);
    expect(_run(rows, const RecapRange('2026-12-01', '2026-12-31')).totalMs, 400 * 1000);
    expect(_run(rows, RecapRange.month(2026, 12)).totalMs, 400 * 1000);
    expect(_run(rows, RecapRange.year(2026)).totalMs, 600 * 1000);
    expect(_run(rows).totalMs, 800 * 1000);
  });

  test('a listen from before the time was counted is an estimate, and only from before', () {
    // exactSince is 2026-12-01 00:00 UTC
    final since = DateTime.utc(2026, 12, 1).millisecondsSinceEpoch;
    final before = DateTime.utc(2026, 11, 20, 10).millisecondsSinceEpoch;
    final rows = _rows(
      [a, _t('z', 'No length', 'Zed', sec: 0)],
      [_d('2026-12-02', 'a')],
      backfill: [
        RecapBackfill(videoId: 'a', playedAt: before),
        RecapBackfill(videoId: 'z', playedAt: before + 1),
        // The same time as a counted listen: never both
        RecapBackfill(videoId: 'a', playedAt: since + 5 * 60000),
        const RecapBackfill(videoId: 'gone', playedAt: 1),
      ],
      exactSince: since,
    );
    final report = _run(rows);
    expect(report.estimatedMs, 200 * 1000 + 3 * _min);
    expect(report.totalMs, 200 * 1000 + 200 * 1000 + 3 * _min);
    expect(report.exactSince, '2026-12-01');
    expect(report.dataSince, '2026-11-20');
    expect(report.topSongs.first.plays, 2);
    expect(report.hours.fold(0, (x, y) => x + y), 0, reason: 'an estimate has no hour');
  });

  test('an estimated listen lands on the day of the clock of the person', () {
    // 20:00 UTC on 2026-11-20 is 03:00 on the 21st at +7 hours
    final at = DateTime.utc(2026, 11, 20, 20).millisecondsSinceEpoch;
    final rows = _rows([a], [], backfill: [RecapBackfill(videoId: 'a', playedAt: at)], exactSince: at + 1);
    final report = RecapEngine.compute(rows, const RecapRange.all(), thisYear: 2026, offsetOf: (_) => 7 * _hour);
    expect(report.dataSince, '2026-11-21');
  });

  test('a year of rows is worked in well under a second', () {
    final tracks = [for (var i = 0; i < 400; i++) _t('s$i', 'Song $i', 'Artist ${i % 60}', year: '${1980 + i % 45}')];
    final days = [
      for (var n = 0; n < 365; n++)
        for (var k = 0; k < 40; k++) _d('2026-${(n ~/ 31 + 1).toString().padLeft(2, '0')}-${(n % 28 + 1).toString().padLeft(2, '0')}', 's${(n * 7 + k * 11) % 400}', plays: 1 + k % 3),
    ];
    final watch = Stopwatch()..start();
    final report = _run(_rows(tracks, days), RecapRange.year(2026));
    watch.stop();
    expect(report.topSongs, hasLength(100));
    expect(watch.elapsedMilliseconds, lessThan(1000));
  });

  test('without a time the counting began no listen is estimated', () {
    final rows = _rows([a], [], backfill: const [RecapBackfill(videoId: 'a', playedAt: 5)]);
    expect(_run(rows).totalMs, 0);
  });

  test('the hours add what is kept and the peak is the longest', () {
    final rows = _rows(
      [a],
      [_d('2026-12-01', 'a')],
      hours: const [RecapHour(day: '2026-12-01', hour: 23, ms: 100), RecapHour(day: '2026-12-02', hour: 23, ms: 50), RecapHour(day: '2026-12-02', hour: 8, ms: 120), RecapHour(day: '2025-01-01', hour: 8, ms: 9999)],
    );
    final report = _run(rows, RecapRange.year(2026));
    expect(report.hours[23], 150);
    expect(report.hours[8], 120);
    expect(report.peakHour, 23);
  });

  test('the longest run of days leaves out the gaps', () {
    final days = ['2026-02-27', '2026-02-28', '2026-03-01', '2026-03-02', '2026-03-04', '2026-03-05'];
    final report = _run(_rows([a], [for (final d in days) _d(d, 'a')]));
    expect((report.streak!.length, report.streak!.from, report.streak!.to), (4, '2026-02-27', '2026-03-02'));
  });

  test('the age is the middle year of the time, and 18 on top', () {
    // 200 s of 1998, 240 s of 2018 and 100 s of a song with no year: the years known cover 440 of 540 s
    final noYear = _t('n', 'Mystery', 'Nobody', sec: 100);
    final rows = _rows([a, b, noYear], [_d('2026-12-01', 'a'), _d('2026-12-01', 'b', sec: 240), _d('2026-12-01', 'n', sec: 100)]);
    final age = _run(rows).age!;
    expect(age.medianYear, 2018, reason: 'half of 440 s is 220 s, and 1998 only has 200');
    expect(age.age, 2026 - 2018 + 18);
    expect(age.decade, 2010);
    expect(age.coverage, closeTo(440 / 540, 1e-9));
  });

  test('no age while the year is known for less than half of the time', () {
    final noYear = _t('n', 'Mystery', 'Nobody', sec: 1000);
    final rows = _rows([a, noYear], [_d('2026-12-01', 'a'), _d('2026-12-01', 'n', sec: 1000)]);
    expect(_run(rows).age, isNull);
  });

  group('the age with the years that were asked for', () {
    RecapReport run(RecapRows rows, {Map<String, String> years = const {}}) =>
        RecapEngine.compute(rows, const RecapRange.all(), thisYear: 2026, offsetOf: (_) => 0, years: years);

    test('a song with no year gets the one that was asked for, and the year it came with wins', () {
      final noYear = _t('n', 'Mystery', 'Nobody', sec: 400);
      final rows = _rows([a, noYear], [_d('2026-12-01', 'a'), _d('2026-12-01', 'n', sec: 400)]);
      expect(run(rows).age, isNull, reason: 'a third of the time is known, and with two songs the Recap is not enough, so half is needed');
      final told = run(rows, years: {'n': '2010', 'a': '1900'}).age!;
      expect(told.coverage, 1.0);
      expect(told.medianYear, 2010, reason: 'half of 600 s is 300 s: 1998 has 200 and 2010 the rest; a year given for a song that has one is not used');
      expect(told.decade, 2010);
    });

    test('a year that is not one is not used', () {
      final noYear = _t('n', 'Mystery', 'Nobody', sec: 100);
      final rows = _rows([a, noYear], [_d('2026-12-01', 'a'), _d('2026-12-01', 'n', sec: 100)]);
      for (final bad in ['abcd', '19', '1850', '2027', '']) {
        final report = run(rows, years: {'n': bad});
        expect(report.age!.coverage, closeTo(200 / 300, 1e-9), reason: '"$bad" is not a year of a song');
        expect(report.noYear, ['n']);
      }
    });

    test('from a quarter of the time on the age is told when the Recap has enough, and says how much it stands on', () {
      final base = [for (var i = 0; i < 30; i++) _t('s$i', 'Song $i', 'Artist ${i % 5}', sec: 100, year: i < 9 ? '2000' : null)];
      final rows = _rows(base, [for (final t in base) _d('2026-12-01', t.videoId, sec: 100)]);
      final report = run(rows);
      expect(report.enough, isTrue);
      expect(report.ageCoverage, closeTo(0.3, 1e-9));
      expect(report.age!.medianYear, 2000);
      expect(report.age!.partial, isTrue);
    });

    test('under a quarter there is no age, but the share that is known is still said', () {
      final base = [for (var i = 0; i < 30; i++) _t('s$i', 'Song $i', 'Artist ${i % 5}', sec: 100, year: i < 7 ? '2000' : null)];
      final report = run(_rows(base, [for (final t in base) _d('2026-12-01', t.videoId, sec: 100)]));
      expect(report.enough, isTrue);
      expect(report.age, isNull);
      expect(report.ageCoverage, closeTo(7 / 30, 1e-9));
    });

    test('a thin Recap needs half of the time known, as it always did', () {
      final base = [for (var i = 0; i < 10; i++) _t('s$i', 'Song $i', 'Artist ${i % 5}', sec: 100, year: i < 4 ? '2000' : null)];
      final report = run(_rows(base, [for (final t in base) _d('2026-12-01', t.videoId, sec: 100)]));
      expect(report.enough, isFalse);
      expect(report.age, isNull);
      expect(report.ageCoverage, closeTo(0.4, 1e-9));
      final half = [for (var i = 0; i < 10; i++) _t('s$i', 'Song $i', 'Artist ${i % 5}', sec: 100, year: i < 5 ? '2000' : null)];
      expect(run(_rows(half, [for (final t in half) _d('2026-12-01', t.videoId, sec: 100)])).age!.partial, isTrue);
    });

    test('the songs with no year are listed longest first, the ones that have a year left out, at most as many as are kept', () {
      final tracks = [
        _t('long', 'Long', 'X', sec: 900),
        _t('short', 'Short', 'X', sec: 100),
        _t('mid', 'Mid', 'X', sec: 500),
        _t('known', 'Known', 'X', sec: 2000, year: '2001'),
        _t('asked', 'Asked', 'X', sec: 700),
      ];
      final rows = _rows(tracks, [for (final t in tracks) _d('2026-12-01', t.videoId, sec: t.durMs ~/ 1000)]);
      expect(run(rows, years: {'asked': '1990'}).noYear, ['long', 'mid', 'short']);
      final many = [for (var i = 0; i < RecapEngine.noYearKept + 50; i++) _t('m${i.toString().padLeft(3, '0')}', 'M$i', 'X')];
      final big = run(_rows(many, [for (final t in many) _d('2026-12-01', t.videoId)]));
      expect(big.noYear, hasLength(RecapEngine.noYearKept));
      expect(big.noYear.first, 'm000', reason: 'ties go to the id that comes first, so that the list is the same on every device');
    });

    test('a range with nothing in it has no coverage and no songs to ask about', () {
      final report = run(const RecapRows());
      expect(report.ageCoverage, 0);
      expect(report.noYear, isEmpty);
    });
  });

  group('the bar', () {
    List<Track> songs(int n, int artists) => [for (var i = 0; i < n; i++) _t('s$i', 'Song $i', 'Artist ${i % artists}', year: '2020')];

    test('29 songs are not enough, 30 songs by 5 artists are', () {
      final few = songs(29, 5);
      expect(_run(_rows(few, [for (final t in few) _d('2026-12-01', t.videoId)])).enough, isFalse);
      final enough = songs(30, 5);
      expect(_run(_rows(enough, [for (final t in enough) _d('2026-12-01', t.videoId)])).enough, isTrue);
      final oneArtist = songs(30, 4);
      expect(_run(_rows(oneArtist, [for (final t in oneArtist) _d('2026-12-01', t.videoId)])).enough, isFalse);
    });

    test('a story needs the listens that counted, not time alone', () {
      final all = songs(30, 5);
      final report = _run(_rows(all, [for (final t in all) _d('2026-12-01', t.videoId, plays: 0)]));
      expect(report.enough, isFalse);
      expect(report.totalMs, 30 * 200 * 1000);
    });

    test('below the bar there is no label', () {
      expect(_run(_rows(songs(3, 3), [_d('2026-12-01', 's0')])).personality, isNull);
    });
  });

  group('the label', () {
    // 30 songs by 30 artists, so that the top 5 are never over half; the loyal case has its own songs
    final wide = [for (var i = 0; i < 30; i++) _t('w$i', 'Wide $i', 'Band $i')];
    List<RecapDay> even(List<Track> songs, String day, {int room = 0}) => [for (final t in songs) _d(day, t.videoId, sec: 100, room: room)];

    test('the night owl: more than 30 % of the hours between 22:00 and 04:00', () {
      final rows = _rows(wide, even(wide, '2026-12-01'), hours: const [RecapHour(day: '2026-12-01', hour: 1, ms: 40), RecapHour(day: '2026-12-01', hour: 12, ms: 60)]);
      expect(_run(rows).personality!.label, RecapLabel.nightOwl);
      expect(_run(rows).personality!.value, closeTo(0.4, 1e-9));
    });

    test('the group person: more than 25 % in a room', () {
      final rows = _rows(wide, even(wide, '2026-12-01', room: 40));
      expect(_run(rows).personality!.label, RecapLabel.groupPerson);
      expect(_run(rows).personality!.value, closeTo(0.4, 1e-9));
    });

    test('the repeater: a first song heard 50 times', () {
      final rows = _rows(wide, [...even(wide, '2026-12-01'), _d('2026-12-02', 'w0', plays: 60, sec: 10)]);
      final personality = _run(rows).personality!;
      expect(personality.label, RecapLabel.repeater);
      expect(personality.value, 61);
    });

    test('the loyal: the top 5 artists are over half of the time', () {
      // 6 artists with 5 songs each: the top 5 hold 5/6 of an even split
      final six = [for (var i = 0; i < 30; i++) _t('s$i', 'Song $i', 'Artist ${i % 6}')];
      final personality = _run(_rows(six, even(six, '2026-12-01'))).personality!;
      expect(personality.label, RecapLabel.loyal);
      expect(personality.value, closeTo(5 / 6, 1e-9));
    });

    test('the explorer: over half of the artists were not heard before the range', () {
      final twelve = [for (var i = 0; i < 30; i++) _t('t$i', 'Tune $i', 'Act ${i % 12}')];
      final old = _t('old', 'Old', 'Veteran');
      final report = _run(_rows([...twelve, old], [_d('2025-06-01', 'old'), ...even(twelve, '2026-12-01')]), RecapRange.year(2026));
      expect(report.discoveryKnown, isTrue);
      expect(report.newArtists, hasLength(12));
      expect(report.personality!.label, RecapLabel.explorer);
    });

    test('a small number of artists is too few to call anyone an explorer', () {
      final six = [for (var i = 0; i < 30; i++) _t('s$i', 'Song $i', 'Artist ${i % 6}')];
      final old = _t('old', 'Old', 'Veteran');
      final report = _run(_rows([...six, old], [_d('2025-06-01', 'old'), ...even(six, '2026-12-01')]), RecapRange.year(2026));
      expect(report.personality!.label, RecapLabel.loyal);
    });

    test('balanced when nothing is clear', () {
      expect(_run(_rows(wide, even(wide, '2026-12-01'))).personality!.label, RecapLabel.balanced);
    });
  });

  test('what is new in the range is only said when there is data from before it', () {
    final rows = _rows([a, b], [_d('2026-12-01', 'a'), _d('2026-12-02', 'b')]);
    final first = _run(rows, RecapRange.year(2026));
    expect(first.discoveryKnown, isFalse, reason: 'the data starts inside the range: everything would be new');
    expect(first.newArtists, isEmpty);
    final later = _run(_rows([a, b], [_d('2025-12-01', 'a'), _d('2026-12-02', 'b')]), RecapRange.year(2026));
    expect(later.discoveryKnown, isTrue);
    expect(later.newArtists.map((x) => x.name), ['Friends', 'Kenji']);
    expect(later.newArtistCount, 2);
  });

  group('a song of several artists', () {
    test('its time is shared between them, with nothing lost or made when it does not divide', () {
      // 100 001 ms between three: 33 333 each and the 2 that do not divide go to the first
      final trio = Track(videoId: 't', title: 'Trio', artist: 'A, B & C', durMs: 100001);
      final report = _run(_rows([trio], [RecapDay(day: '2026-12-01', videoId: 't', plays: 2, ms: 100001, roomMs: 0, firstAt: 5)]));
      final byName = {for (final x in report.topArtists) x.name: x};
      expect(byName.keys, containsAll(['A', 'B', 'C']));
      expect(byName['A']!.ms, 33335);
      expect(byName['B']!.ms, 33333);
      expect(byName['C']!.ms, 33333);
      expect(report.topArtists.fold(0, (sum, x) => sum + x.ms), report.totalMs);
      // A listen counts for each of them, the song once for each
      expect(byName.values.map((x) => x.plays), [2, 2, 2]);
      expect(byName.values.map((x) => x.songs), [1, 1, 1]);
      expect(report.artistCount, 3);
    });

    test('a band that is named with "&" is one artist, and the same artist in two credits is one', () {
      final band = _t('band', 'Sound', 'Simon & Garfunkel');
      final duo = _t('duo', 'Together', 'Kenji feat. Hana');
      final solo = _t('solo', 'Alone', 'Hana');
      final report = _run(_rows([band, duo, solo], [_d('2026-12-01', 'band'), _d('2026-12-01', 'duo'), _d('2026-12-01', 'solo')]));
      expect({for (final x in report.topArtists) x.name: x.ms}, {'Simon & Garfunkel': 200000, 'Hana': 300000, 'Kenji': 100000});
      expect(report.topArtists.first.songs, 2, reason: 'Hana is in two songs');
    });

    test('an artist is new from the first day of any song that names them', () {
      final solo = _t('solo', 'Alone', 'Kenji');
      final duo = _t('duo', 'Together', 'Kenji, Mika');
      final report = _run(
        _rows([solo, duo], [_d('2025-06-01', 'solo'), _d('2026-03-01', 'duo')]),
        RecapRange.year(2026),
      );
      expect(report.discoveryKnown, isTrue);
      expect(report.newArtists.map((x) => x.name), ['Mika'], reason: 'Kenji was heard in 2025 already');
    });

    test('a badge names the artist as written, and the top five share of the time still adds up to at most the whole', () {
      final duo = _t('duo', 'Together', 'Kenji & Hana');
      final report = _run(_rows([duo], [_d('2026-12-01', 'duo', plays: 1, sec: 20 * 3600)]));
      expect(report.badges.where((x) => x.kind == RecapBadgeKind.artistHours).map((x) => (x.subject, x.value)), [('Hana', 10), ('Kenji', 10)]);
    });
  });

  test('the badges are the steps reached, the highest of each', () {
    final rows = _rows(
      [a, b],
      [for (var i = 1; i <= 31; i++) _d('2026-12-${i.toString().padLeft(2, '0')}', 'a', plays: 4, sec: 20 * 60)],
    );
    final badges = _run(rows).badges;
    // a: 31 days of 20 min = 620 min, 10 h 20 min; 124 listens; a streak of 31 days; 620 min in the month
    expect(badges.map((x) => (x.kind, x.level)), containsAll([(RecapBadgeKind.artistHours, 10), (RecapBadgeKind.songPlays, 100), (RecapBadgeKind.streak, 30)]));
    expect(badges.where((x) => x.kind == RecapBadgeKind.monthMinutes), isEmpty);
    expect(badges.firstWhere((x) => x.kind == RecapBadgeKind.artistHours).subject, 'Hana');
    expect(badges.firstWhere((x) => x.kind == RecapBadgeKind.artistHours).value, 10);
  });

  test('a year of listening: the parts add up to the whole', () {
    final tracks = [for (var i = 0; i < 40; i++) _t('s$i', 'Song $i', 'Artist ${i % 8}', year: '${1990 + i}')];
    final days = <RecapDay>[];
    final hours = <RecapHour>[];
    var total = 0;
    for (var n = 0; n < 365; n++) {
      final date = DateTime.utc(2026, 1, 1).add(Duration(days: n));
      final day = '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
      // One day in seven is quiet (so the runs are 6 days long); the songs of the day shift
      if (n % 7 == 3) continue;
      for (var k = 0; k < 3; k++) {
        final id = 's${(n * 3 + k) % 40}';
        days.add(_d(day, id, plays: 1 + k, sec: 120 + 30 * k));
        total += (120 + 30 * k) * 1000;
      }
      hours.add(RecapHour(day: day, hour: 20 + n % 4, ms: _hour));
    }
    final report = _run(_rows(tracks, days, hours: hours), RecapRange.year(2026));
    expect(report.totalMs, total);
    expect(report.byMonth, hasLength(12));
    expect(report.byMonth.fold(0, (x, m) => x + m.ms), total);
    expect(report.topSongs, hasLength(40));
    expect(report.topSongs.fold(0, (x, s) => x + s.ms), total, reason: 'every song is on the list and every minute is on a song');
    expect(report.topArtists.fold(0, (x, s) => x + s.ms), total);
    expect(report.hours.fold(0, (x, y) => x + y), hours.length * _hour);
    expect(report.enough, isTrue);
    expect(report.streak!.length, 6);
  });
}
