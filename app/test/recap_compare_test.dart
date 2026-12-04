import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/log_line.dart' show LogLevel;
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/recap/recap_compare.dart';
import 'package:sapoche/data/recap/recap_controller.dart';
import 'package:sapoche/data/recap/recap_report.dart';
import 'package:sapoche/data/recap/recap_rows.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/ui/recap/recap_page.dart' show RecapScreen;

import 'pump_app.dart';

/// [count] songs, [artists] artists, all heard on [day] for [sec] seconds each; song ids are [prefix] and the number.
(List<Track>, List<RecapDay>) _listening(String day, {int count = 40, int artists = 8, int offset = 0, int sec = 200, String prefix = 'v'}) {
  final tracks = [
    for (var i = 0; i < count; i++)
      Track(videoId: '$prefix${(i + offset).toString().padLeft(10, '0')}', title: 'Tune ${i + offset}', artist: 'Artist ${(i + offset) % artists}', durMs: 200000, year: '${1990 + (i + offset) % 30}'),
  ];
  return (tracks, [for (final t in tracks) RecapDay(day: day, videoId: t.videoId, plays: 1, ms: sec * 1000, roomMs: 0, firstAt: 1000)]);
}

RecapRows _two({String before = '2025-06-10', String now = '2026-03-10', int beforeSec = 200, int nowSec = 300, int beforeOffset = 0, int nowOffset = 0}) {
  final (t1, d1) = _listening(before, sec: beforeSec, offset: beforeOffset);
  final (t2, d2) = _listening(now, sec: nowSec, offset: nowOffset);
  return RecapRows(days: [...d1, ...d2], tracks: {for (final t in [...t1, ...t2]) t.videoId: t}, exactSince: 1);
}

RecapController _controller(RecapRows rows, {DateTime? now, RecapPeriod period = RecapPeriod.year, RecapRange? range}) =>
    RecapController(read: () async => rows, blocked: () => const [], now: () => now ?? DateTime(2026, 12, 20), period: period, range: range);

void main() {
  tearDown(() => S.current = 'en');

  group('a change', () {
    test('is a percent of what it was, rounded', () {
      expect(const RecapChange(200, 250).percent, 25);
      expect(const RecapChange(300, 200).percent, -33);
      expect(const RecapChange(200, 250).direction, 1);
      expect(const RecapChange(300, 200).direction, -1);
    });

    test('within a percent is the same', () {
      expect(const RecapChange(1000, 1004).direction, 0);
      expect(const RecapChange(50, 50).direction, 0);
    });

    test('from nothing has no percent, and is new when there is something now', () {
      expect(const RecapChange(0, 10).percent, isNull);
      expect(const RecapChange(0, 10).direction, 1);
      expect(const RecapChange(0, 0).direction, 0);
    });

    test('says itself in both languages', () {
      expect(S.recapChange(25, 1), '▲ 25%');
      expect(S.recapChange(-33, -1), '▼ 33%');
      expect(S.recapChange(0, 0), 'Same');
      expect(S.recapChange(null, 1), 'New');
      S.current = 'vi';
      expect(S.recapChange(0, 0), 'Như cũ');
      expect(S.recapChange(null, 1), 'Mới');
    });
  });

  group('the year before that is fair', () {
    test('a year that is over is set against the whole year before', () {
      final r = RecapCompare.previousRange(2025, DateTime(2026, 12, 20));
      expect((r.from, r.to), ('2024-01-01', '2024-12-31'));
    });

    test('a year that is going on is set against the same days of the year before', () {
      final r = RecapCompare.previousRange(2026, DateTime(2026, 12, 4));
      expect((r.from, r.to), ('2025-01-01', '2025-12-04'));
      expect(RecapCompare.previousRange(2026, DateTime(2026, 1, 1)).to, '2025-01-01');
    });

    test('29 February counts as the 28th in a year that has none', () {
      final r = RecapCompare.previousRange(2028, DateTime(2028, 2, 29));
      expect(r.to, '2027-02-28');
      expect(RecapCompare.previousRange(2028, DateTime(2028, 3, 1)).to, '2027-03-01');
    });
  });

  group('the controller', () {
    test('sets the year beside the year before, up to the same day while it goes on', () async {
      final (t1, d1) = _listening('2025-03-10');
      // Heard in the last days of the year before: after the day of today in 2026, so not set against this year
      final (t3, d3) = _listening('2025-12-28', count: 5, offset: 100);
      final (t2, d2) = _listening('2026-03-10', sec: 300);
      final rows = RecapRows(days: [...d1, ...d2, ...d3], tracks: {for (final t in [...t1, ...t2, ...t3]) t.videoId: t}, exactSince: 1);
      final controller = _controller(rows, now: DateTime(2026, 4, 2));
      await controller.load();
      final compare = controller.compare!;
      expect((compare.year, compare.previousYear, compare.partial), (2026, 2025, true));
      expect(compare.time.before, 40 * 200 * 1000);
      expect(compare.time.after, 40 * 300 * 1000);
      expect(compare.time.percent, 50);
      expect(compare.songs.before, 40);
      expect(compare.days.before, 1);
    });

    test('a year that is over is set against the whole year before', () async {
      final (t1, d1) = _listening('2025-03-10');
      final (t3, d3) = _listening('2025-12-28', count: 5, offset: 100);
      final (t2, d2) = _listening('2026-03-10', sec: 300);
      final rows = RecapRows(days: [...d1, ...d2, ...d3], tracks: {for (final t in [...t1, ...t2, ...t3]) t.videoId: t}, exactSince: 1);
      final controller = _controller(rows, now: DateTime(2027, 1, 5), period: RecapPeriod.custom, range: RecapRange.year(2026));
      await controller.load();
      expect(controller.shownYear, 2026);
      final compare = controller.compare!;
      expect(compare.partial, isFalse);
      expect(compare.time.before, (40 * 200 + 5 * 200) * 1000);
    });

    test('has no comparison when there is no year before, or it is not enough, or the period is not a year', () async {
      final (t, d) = _listening('2026-03-10');
      final only = _controller(RecapRows(days: d, tracks: {for (final x in t) x.videoId: x}, exactSince: 1), now: DateTime(2026, 4, 2));
      await only.load();
      expect(only.compare, isNull);

      // A year before with 10 songs is below the bar: no story, so no comparison
      final (t1, d1) = _listening('2025-03-10', count: 10, artists: 2, prefix: 'w');
      final thin = _controller(RecapRows(days: [...d1, ...d], tracks: {for (final x in [...t1, ...t]) x.videoId: x}, exactSince: 1), now: DateTime(2026, 4, 2));
      await thin.load();
      expect(thin.compare, isNull);

      final all = _controller(_two(), now: DateTime(2026, 4, 2), period: RecapPeriod.all);
      await all.load();
      expect(all.compare, isNull);
      final month = _controller(_two(), now: DateTime(2026, 4, 2), period: RecapPeriod.month);
      await month.load();
      expect(month.compare, isNull);
    });

    test('follows the year that is picked', () async {
      final controller = _controller(_two(), now: DateTime(2026, 12, 20));
      await controller.load();
      expect(controller.compare, isNotNull);
      await controller.select(RecapPeriod.custom, range: RecapRange.year(2025));
      // Nothing before 2025
      expect(controller.compare, isNull);
      await controller.select(RecapPeriod.year);
      expect(controller.compare!.year, 2026);
    });

    test('marks an estimate when either year has one, and leaves a log line', () async {
      final lines = <String>[];
      AppLog.attach((line, {String tag = '', LogLevel? level}) async => lines.add('$tag $line'));
      final (t1, d1) = _listening('2025-03-10');
      final (t2, d2) = _listening('2026-03-10', sec: 300);
      final rows = RecapRows(
        days: [...d1, ...d2],
        tracks: {for (final t in [...t1, ...t2]) t.videoId: t},
        exactSince: DateTime(2026, 3, 1).millisecondsSinceEpoch,
        backfill: [for (final t in t1.take(3)) RecapBackfill(videoId: t.videoId, playedAt: DateTime(2025, 2, 1).millisecondsSinceEpoch)],
      );
      final controller = _controller(rows, now: DateTime(2026, 12, 20));
      await controller.load();
      expect(controller.compare, isNotNull);
      expect(controller.compare!.estimated, isTrue);
      expect(lines.any((l) => l.contains('time machine: 2026 beside 2025')), isTrue);
      expect(lines.join('\n').contains('Artist'), isFalse);
    });
  });

  group('who came and who left', () {
    test('lists the artists that entered and left the top 5', () async {
      // Last year: artists 0-4 (the others lightly); this year the heavy ones are artists 5-9
      final tracks = [for (var i = 0; i < 40; i++) Track(videoId: 'x${i.toString().padLeft(10, '0')}', title: 'T$i', artist: 'Artist ${i % 10}', durMs: 200000)];
      RecapDay row(String day, Track t, int sec) => RecapDay(day: day, videoId: t.videoId, plays: 1, ms: sec * 1000, roomMs: 0, firstAt: 1000);
      final rows = RecapRows(
        days: [
          for (final t in tracks) row('2025-03-10', t, int.parse(t.artist.substring(7)) < 5 ? 600 : 40),
          for (final t in tracks) row('2026-03-10', t, int.parse(t.artist.substring(7)) >= 5 ? 600 : 40),
        ],
        tracks: {for (final t in tracks) t.videoId: t},
        exactSince: 1,
      );
      final controller = _controller(rows, now: DateTime(2026, 12, 20));
      await controller.load();
      final compare = controller.compare!;
      expect({for (final a in compare.entered) a.name}, {'Artist 5', 'Artist 6', 'Artist 7', 'Artist 8', 'Artist 9'});
      expect({for (final a in compare.left) a.name}, {'Artist 0', 'Artist 1', 'Artist 2', 'Artist 3', 'Artist 4'});
    });
  });

  group('the years', () {
    test('are added up from the months, the oldest first', () async {
      final controller = _controller(_two(), now: DateTime(2026, 12, 20), period: RecapPeriod.all);
      await controller.load();
      final totals = RecapCompare.yearTotals(controller.report!);
      expect(totals.map((e) => e.$1), [2025, 2026]);
      expect(totals.first.$2, 40 * 200 * 1000);
      expect(totals.last.$2, 40 * 300 * 1000);
    });

    test('are none for an empty report', () {
      expect(RecapCompare.yearTotals(RecapReport.empty(const RecapRange.all())), isEmpty);
    });
  });

  group('the page', () {
    final year = DateTime.now().year;

    /// 40 songs on the first of January of this year and of the year before (the day that is in both however early today is).
    RecapRows rows({bool before = true}) {
      final (t2, d2) = _listening('$year-01-01', sec: 300);
      final (t1, d1) = _listening('${year - 1}-01-01', sec: 200);
      return RecapRows(days: [if (before) ...d1, ...d2], tracks: {for (final t in [if (before) ...t1, ...t2]) t.videoId: t}, exactSince: 1);
    }

    Future<void> open(WidgetTester tester, RecapRows data, {String language = 'en'}) async {
      final (backend, _) = await pumpApp(tester, listen: false, prepare: (b) => b.recap = data);
      S.current = language;
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(411, 914);
      addTearDown(tester.view.resetPhysicalSize);
      backend.emit(const StateEvent(RoomSnapshot()));
      backend.emit(const LibraryEvent());
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.tabLibrary).last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('recap-row')));
      await tester.pumpAndSettle();
    }

    final scrollable = find.descendant(of: find.byType(RecapScreen), matching: find.byType(Scrollable)).first;

    testWidgets('puts an arrow beside the total, and the Time Machine at the foot', (tester) async {
      await open(tester, rows());
      expect(find.textContaining('▲ 50%'), findsWidgets);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('recap-time-machine')), 400, scrollable: scrollable);
      expect(find.text(S.recapTimeMachine), findsOneWidget);
      // Its own heading for what changed in the taste, not a second "Your listening style"
      expect(find.text(S.recapYou).evaluate().length, lessThanOrEqualTo(1));
      expect(find.text(S.recapVsYear(year - 1, partial: DateTime.now().year == year)), findsWidgets);
    });

    testWidgets('says it in Vietnamese', (tester) async {
      await open(tester, rows(), language: 'vi');
      await tester.scrollUntilVisible(find.byKey(const ValueKey('recap-time-machine')), 400, scrollable: scrollable);
      expect(find.text('Cỗ máy thời gian'), findsOneWidget);
    });

    testWidgets('shows nothing of it when there is no year before', (tester) async {
      await open(tester, rows(before: false));
      expect(find.textContaining('▲'), findsNothing);
      expect(find.byKey(const ValueKey('recap-time-machine')), findsNothing);
    });
  });
}
