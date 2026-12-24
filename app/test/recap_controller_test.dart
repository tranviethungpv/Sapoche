import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/log_line.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/music_models.dart';
import 'package:sapoche/data/recap/recap_controller.dart';
import 'package:sapoche/data/recap/recap_info.dart';
import 'package:sapoche/data/recap/recap_report.dart';
import 'package:sapoche/data/recap/recap_rows.dart';

Track _t(String id, String artist) => Track(videoId: id, title: 'Song $id', artist: artist, durMs: 200000);

RecapDay _d(String day, String id, {int plays = 1, int sec = 200}) => RecapDay(day: day, videoId: id, plays: plays, ms: sec * 1000, roomMs: 0, firstAt: 1000);

RecapRows _rows(List<Track> tracks, List<RecapDay> days, {bool recording = true}) =>
    RecapRows(days: days, tracks: {for (final t in tracks) t.videoId: t}, recording: recording, exactSince: 1);

RecapController _controller(RecapRows rows, {DateTime? now, List<BlockedItem> blocked = const [], RecapPeriod period = RecapPeriod.year}) =>
    RecapController(read: () async => rows, blocked: () => blocked, now: () => now ?? DateTime(2026, 12, 20), period: period);

void main() {
  final a = _t('a', 'Hana');
  final b = _t('b', 'Kenji');

  group('the periods', () {
    test('this year runs from the first of January to the last of December', () {
      final range = _controller(const RecapRows()).range;
      expect((range.from, range.to), ('2026-01-01', '2026-12-31'));
    });

    test('this month runs from the first to today', () {
      final range = _controller(const RecapRows(), period: RecapPeriod.month).range;
      expect((range.from, range.to), ('2026-12-01', '2026-12-20'));
    });

    test('4 weeks are 28 days with today, across the turn of a year', () {
      final range = _controller(const RecapRows(), now: DateTime(2027, 1, 10), period: RecapPeriod.weeks4).range;
      expect((range.from, range.to), ('2026-12-14', '2027-01-10'));
    });

    test('a month ends on its own last day', () {
      expect(RecapRange.month(2028, 2).to, '2028-02-29');
      expect(RecapRange.month(2027, 2).to, '2027-02-28');
      expect(RecapRange.month(2026, 12).to, '2026-12-31');
      expect(RecapRange.month(2026, 4).to, '2026-04-30');
    });
  });

  group('the moment of the card', () {
    String? at(int y, int m, int d) => RecapMoment.at(DateTime(y, m, d))?.key;

    test('December and the first half of January offer the year', () {
      expect(at(2026, 12, 1), 'y2026');
      expect(at(2026, 12, 31), 'y2026');
      expect(at(2027, 1, 1), 'y2026');
      expect(at(2027, 1, 15), 'y2026');
    });

    test('the first three days of the other months offer the month before', () {
      expect(at(2027, 2, 1), 'm2027-1');
      expect(at(2027, 2, 3), 'm2027-1');
      expect(at(2026, 3, 2), 'm2026-2');
      expect(at(2026, 11, 3), 'm2026-10');
    });

    test('the rest of the days offer nothing', () {
      expect(at(2027, 1, 16), isNull);
      expect(at(2027, 2, 4), isNull);
      expect(at(2026, 6, 15), isNull);
    });

    test('the range of a moment is the year or the month', () {
      expect(RecapMoment.at(DateTime(2027, 1, 2))!.range.from, '2026-01-01');
      final month = RecapMoment.at(DateTime(2026, 11, 2))!.range;
      expect((month.from, month.to), ('2026-10-01', '2026-10-31'));
    });
  });

  group('the report', () {
    test('is worked out when the page loads', () async {
      final controller = _controller(_rows([a, b], [_d('2026-12-01', 'a', plays: 3, sec: 600), _d('2026-12-02', 'b')]));
      expect(controller.report, isNull);
      expect(controller.loading, isTrue);
      await controller.load();
      expect(controller.loading, isFalse);
      expect(controller.failed, isFalse);
      expect(controller.report!.totalMs, 800 * 1000);
      expect(controller.topTracks().map((t) => t.videoId), ['a', 'b']);
      expect(controller.topTracks(1).map((t) => t.videoId), ['a']);
    });

    test('the diary has the milestones and no name of a song or an artist', () async {
      final lines = <String>[];
      AppLog.attach((line, {String tag = '', LogLevel? level}) async => lines.add('${level?.name ?? ''} $tag $line'));
      final tracks = [a, b];
      await _controller(_rows(tracks, [_d('2026-12-01', 'a'), _d('2026-12-02', 'b')])).load();
      expect(lines.where((l) => l.contains('recap') && l.contains('opened range=year rows=2 in ')), hasLength(1));
      expect(lines.where((l) => l.contains('below the bar: songs=2 artists=2')), hasLength(1), reason: 'two songs are below the bar and it is said once');
      for (final line in lines) {
        expect(line, isNot(contains('Hana')));
        expect(line, isNot(contains('Kenji')));
        expect(line, isNot(contains('Song a')));
      }
      lines.clear();
      final failing = RecapController(read: () async => throw StateError('disk'), blocked: () => const [], now: () => DateTime(2026, 12, 20));
      await failing.load();
      expect(lines.single, contains('could not read the listening rows'));
    });

    test('another period works the same rows again', () async {
      final controller = _controller(_rows([a], [_d('2025-06-01', 'a'), _d('2026-12-01', 'a')]));
      await controller.load();
      expect(controller.report!.totalMs, 200 * 1000);
      await controller.select(RecapPeriod.all);
      expect(controller.report!.totalMs, 400 * 1000);
      await controller.select(RecapPeriod.custom, range: RecapRange.year(2025));
      expect(controller.report!.totalMs, 200 * 1000);
      expect(controller.customYear, 2025);
      expect(controller.period, RecapPeriod.custom);
    });

    test('a custom period without a range changes nothing', () async {
      final controller = _controller(_rows([a], [_d('2026-12-01', 'a')]));
      await controller.load();
      await controller.select(RecapPeriod.custom);
      expect(controller.period, RecapPeriod.year);
    });

    test('a blocked song and a blocked artist leave the lists and keep their minutes', () async {
      final blocked = [
        const BlockedItem(kind: 'song', key: 'a', label: 'A'),
        const BlockedItem(kind: 'artist', key: 'kenji', label: 'Kenji'),
      ];
      final c = _t('c', 'Mika');
      final controller = _controller(_rows([a, b, c], [_d('2026-12-01', 'a'), _d('2026-12-01', 'b'), _d('2026-12-01', 'c')]), blocked: blocked);
      await controller.load();
      expect(controller.report!.totalMs, 600 * 1000);
      expect(controller.topTracks().map((t) => t.videoId), ['c']);
      expect(controller.report!.topArtists.map((x) => x.name), ['Mika']);
    });

    test('lists the years that have something, the latest first', () async {
      final controller = _controller(_rows([a], [_d('2024-02-01', 'a'), _d('2026-12-01', 'a'), _d('2025-03-01', 'a')]));
      await controller.load();
      expect(controller.years, [2026, 2025, 2024]);
    });

    test('knows that recording is off', () async {
      final controller = _controller(_rows([a], [], recording: false));
      await controller.load();
      expect(controller.recording, isFalse);
      expect(controller.report!.totalMs, 0);
    });

    test('a failure to read is said, and trying again works', () async {
      var fail = true;
      final controller = RecapController(
        read: () async => fail ? throw StateError('no database') : _rows([a], [_d('2026-12-01', 'a')]),
        blocked: () => const [],
        now: () => DateTime(2026, 12, 20),
      );
      await controller.load();
      expect(controller.failed, isTrue);
      expect(controller.report, isNull);
      fail = false;
      await controller.load();
      expect(controller.failed, isFalse);
      expect(controller.report!.totalMs, 200 * 1000);
    });

    test('many rows are worked out in an isolate and come out the same', () async {
      final tracks = [for (var i = 0; i < 300; i++) _t('s$i', 'Artist ${i % 20}')];
      final days = [
        for (var n = 0; n < 12; n++)
          for (var i = 0; i < 300; i++) _d('2026-${(n + 1).toString().padLeft(2, '0')}-${(i % 28 + 1).toString().padLeft(2, '0')}', 's$i', plays: 1 + i % 4),
      ];
      expect(days.length, greaterThan(RecapController.isolateRows));
      final controller = _controller(_rows(tracks, days));
      await controller.load();
      expect(controller.report!.totalMs, days.length * 200 * 1000);
      expect(controller.report!.topSongs, hasLength(100));
      expect(controller.report!.enough, isTrue);
    });

    test('a few hundred rows do not hold the page: the report is not worked on its thread', () async {
      final tracks = [for (var i = 0; i < 300; i++) _t('s$i', 'Artist ${i % 20}')];
      final controller = _controller(_rows(tracks, [for (final t in tracks) _d('2026-12-01', t.videoId)]));
      // The rows come in microtasks, and so would the report if it were worked here; an isolate answers in a later event.
      final loading = controller.load();
      for (var i = 0; i < 50; i++) {
        await Future<void>.microtask(() {});
      }
      expect(controller.report, isNull);
      await loading;
      expect(controller.report!.totalMs, 300 * 200 * 1000);
    });

    test('a pick made while another is being worked leaves the last one', () async {
      final controller = _controller(_rows([a], [_d('2025-06-01', 'a'), _d('2026-12-01', 'a')]));
      await controller.load();
      final first = controller.select(RecapPeriod.all);
      final second = controller.select(RecapPeriod.year);
      await Future.wait([first, second]);
      expect(controller.period, RecapPeriod.year);
      expect(controller.report!.totalMs, 200 * 1000);
    });
  });

  group('the years of the songs', () {
    String id(int n) => 'v${n.toString().padLeft(10, '0')}';
    List<Track> tracks(int n) => [for (var i = 0; i < n; i++) _t(id(i), 'Artist ${i % 5}')];
    List<RecapDay> days(List<Track> of, {String day = '2026-12-01'}) => [for (final t in of) _d(day, t.videoId)];

    setUp(() => SharedPreferences.setMockInitialValues({}));

    RecapController controllerWith(RecapRows rows, RecapInfo info) => RecapController(read: () async => rows, blocked: () => const [], now: () => DateTime(2026, 12, 20), info: info);

    test('the age is told once the years have come in, without the page waiting for it', () async {
      final own = tracks(30);
      var asked = 0;
      final info = RecapInfo(songLookup: (v) async {
        asked++;
        return MusicTrack(videoId: v, title: 'x', artist: 'y', durMs: 1, year: '1995');
      });
      final controller = controllerWith(_rows(own, days(own)), info);
      final loadingSeen = <bool>[];
      controller.addListener(() => loadingSeen.add(controller.loading));
      await controller.load();
      expect(controller.report!.age, isNull, reason: 'no year is in the rows');
      expect(controller.report!.ageCoverage, 0);
      expect(controller.report!.noYear, hasLength(30));
      await pumpEventQueue(times: 400);
      expect(asked, 30);
      final age = controller.report!.age!;
      expect(age.medianYear, 1995);
      expect(age.coverage, 1.0);
      expect(controller.report!.ageCoverage, 1.0);
      expect(controller.report!.noYear, isEmpty);
      // The page was loading once, at the start, and never again for the years
      expect(loadingSeen.skipWhile((l) => l).contains(true), isFalse);
      expect(controller.loading, isFalse);
      expect(controller.lookingUpYears, isFalse);
    });

    test('it is said that the years are being looked up while they are, and not asked again when they are in', () async {
      final own = tracks(30);
      var asked = 0;
      final info = RecapInfo(songLookup: (v) async {
        asked++;
        await Future<void>.delayed(Duration.zero);
        return MusicTrack(videoId: v, title: 'x', artist: 'y', durMs: 1, year: '2010');
      });
      final controller = controllerWith(_rows(own, days(own)), info);
      final looking = <bool>[];
      controller.addListener(() => looking.add(controller.lookingUpYears));
      await controller.load();
      await pumpEventQueue(times: 800);
      expect(looking, contains(true));
      expect(controller.lookingUpYears, isFalse);
      final before = asked;
      await controller.reload();
      await pumpEventQueue(times: 400);
      expect(asked, before, reason: 'the years kept are the ones used, and the report is not worked out again for nothing');
      expect(controller.report!.age!.medianYear, 2010);
    });

    test('years that were kept from before are in the first report', () async {
      final own = tracks(30);
      final first = RecapInfo(songLookup: (v) async => MusicTrack(videoId: v, title: 'x', artist: 'y', durMs: 1, year: '1988'));
      await first.fill([], yearOf: [for (final t in own) t.videoId]);
      // Another start of the app: a new info that has read nothing yet
      final cold = RecapInfo(songLookup: (v) async => fail('asked $v again after a restart'));
      final controller = controllerWith(_rows(own, days(own)), cold);
      await controller.load();
      expect(controller.report!.age!.medianYear, 1988);
      expect(controller.report!.noYear, isEmpty);
    });

    test('when YouTube Music has no year the report stays as it was, and nothing goes on asking', () async {
      final own = tracks(30);
      var asked = 0;
      final info = RecapInfo(songLookup: (v) async {
        asked++;
        return MusicTrack(videoId: v, title: 'x', artist: 'y', durMs: 1);
      });
      final controller = controllerWith(_rows(own, days(own)), info);
      await controller.load();
      await pumpEventQueue(times: 400);
      expect(asked, 30);
      expect(controller.report!.age, isNull);
      expect(controller.report!.noYear, hasLength(30));
      expect(controller.failed, isFalse);
    });

    test('when it cannot be asked the page is as it was', () async {
      final own = tracks(30);
      final info = RecapInfo(songLookup: (v) async => throw StateError('no network'));
      final controller = controllerWith(_rows(own, days(own)), info);
      await controller.load();
      await pumpEventQueue(times: 400);
      expect(controller.report!.totalMs, 30 * 200 * 1000);
      expect(controller.report!.age, isNull);
      expect(controller.failed, isFalse);
      expect(controller.loading, isFalse);
    });

    test('the year before is worked out with the years too, so that the two ages can be set side by side', () async {
      final own = tracks(30);
      final rows = _rows(own, [...days(own), ...days(own, day: '2025-06-01')]);
      final info = RecapInfo(songLookup: (v) async => MusicTrack(videoId: v, title: 'x', artist: 'y', durMs: 1, year: '2000'));
      final controller = controllerWith(rows, info);
      await controller.load();
      await pumpEventQueue(times: 800);
      expect(controller.compare, isNotNull);
      expect(controller.compare!.age, 2026 - 2000 + 18);
      expect(controller.compare!.previousAge, 2026 - 2000 + 18);
    });

    test('a year of many rows, worked out in an isolate, takes the years along', () async {
      final own = tracks(300);
      final rows = _rows(own, [
        for (var n = 0; n < 12; n++)
          for (var i = 0; i < 300; i++) _d('2026-${(n + 1).toString().padLeft(2, '0')}-${(i % 28 + 1).toString().padLeft(2, '0')}', own[i].videoId),
      ]);
      expect(rows.days.length, greaterThan(RecapController.isolateRows));
      final info = RecapInfo(songLookup: (v) async => MusicTrack(videoId: v, title: 'x', artist: 'y', durMs: 1, year: '2015'));
      await info.fill([], yearOf: [for (final t in own.take(100)) t.videoId]);
      final controller = controllerWith(rows, info);
      await controller.load();
      expect(controller.report!.age!.medianYear, 2015);
      expect(controller.report!.ageCoverage, closeTo(1 / 3, 1e-9));
    });

    test('a period picked while the years come in keeps the period that was picked', () async {
      final own = tracks(30);
      final rows = _rows(own, [...days(own), ...days(own, day: '2025-06-01')]);
      final info = RecapInfo(songLookup: (v) async {
        await Future<void>.delayed(Duration.zero);
        return MusicTrack(videoId: v, title: 'x', artist: 'y', durMs: 1, year: '2001');
      });
      final controller = controllerWith(rows, info);
      await controller.load();
      await controller.select(RecapPeriod.all);
      await pumpEventQueue(times: 800);
      expect(controller.period, RecapPeriod.all);
      expect(controller.report!.totalMs, 60 * 200 * 1000, reason: 'the report of all the time, not of the year it began with');
      expect(controller.report!.age!.medianYear, 2001);
    });

    test('the diary says how much of the listening the years cover, and names no song', () async {
      final lines = <String>[];
      AppLog.attach((line, {String tag = '', LogLevel? level}) async => lines.add('$tag $line'));
      final own = tracks(30);
      final info = RecapInfo(songLookup: (v) async => MusicTrack(videoId: v, title: 'Secret title', artist: 'Secret artist', durMs: 1, year: '2003'));
      final controller = controllerWith(_rows(own, days(own)), info);
      await controller.load();
      await pumpEventQueue(times: 400);
      final all = lines.join('\n');
      expect(all, contains('age none coverage=0% years=0'));
      expect(all, contains('refreshed range=year'));
      expect(all, contains('age told coverage=100% years=30'));
      expect(all, isNot(contains('Secret')));
    });
  });
}
