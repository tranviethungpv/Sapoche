import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/recap/recap_compare.dart';
import 'package:sapoche/data/recap/recap_import.dart';
import 'package:sapoche/data/recap/recap_rows.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/ui/recap/recap_page.dart' show RecapScreen;
import 'package:shared_preferences/shared_preferences.dart';

import 'pump_app.dart';

int _s(int year, int month, int day) => DateTime(year, month, day, 12).millisecondsSinceEpoch ~/ 1000;

Map<String, Object?> _listen(int at, String artist, String title) => {
  'listened_at': at,
  'track_metadata': {'artist_name': artist, 'track_name': title},
};

/// ListenBrainz with [all] (newest first), as `max_ts` asks for them.
http.Client _service(List<Map<String, Object?>> all, {Future<void>? hold, int status = 200}) => MockClient((r) async {
  if (hold != null) await hold;
  if (status != 200) return http.Response('{}', status);
  final maxTs = int.tryParse(r.url.queryParameters['max_ts'] ?? '');
  final left = [for (final l in all) if (maxTs == null || (l['listened_at']! as int) < maxTs) l];
  return http.Response(jsonEncode({'payload': {'count': left.length, 'listens': left}}), 200, headers: {'content-type': 'application/json'});
});

RecapImporter _importer(http.Client client) => RecapImporter(reader: ListenBrainzReader(userAgent: 'Sapoche/test', client: client, wait: (_) async {}));

final _year = DateTime.now().year;

/// 40 songs by 8 artists in this year, so that "All time" has a year of its own.
RecapRows _rows() {
  final tracks = [for (var i = 0; i < 40; i++) Track(videoId: 'v${i.toString().padLeft(10, '0')}', title: 'Tune $i', artist: 'Artist ${i % 8}', durMs: 200000)];
  return RecapRows(
    days: [for (var i = 0; i < 40; i++) RecapDay(day: '$_year-01-${(i % 28 + 1).toString().padLeft(2, '0')}', videoId: tracks[i].videoId, plays: 2, ms: 400000, roomMs: 0, firstAt: 1000 + i)],
    tracks: {for (final t in tracks) t.videoId: t},
    exactSince: 1,
  );
}

final _listens = [
  _listen(_s(2019, 12, 2), 'Radiohead', 'Creep'),
  _listen(_s(2019, 6, 1), 'Radiohead', 'Creep'),
  _listen(_s(2019, 6, 1) - 100, 'Radiohead', 'Karma Police'),
  _listen(_s(2018, 3, 3), 'Queen', 'Bohemian Rhapsody'),
];

Future<void> _openAllTime(WidgetTester tester, {RecapImporter? importer, String language = 'en'}) async {
  final (backend, _) = await pumpApp(tester, listen: false, prepare: (b) => b.recap = _rows(), recapImport: importer);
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
  await tester.drag(find.byKey(const ValueKey('recap-weeks4')), const Offset(-300, 0));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('recap-all')));
  await tester.pumpAndSettle();
}

/// Brings the row that opens the screen clear of the bar at the foot, and touches it.
Future<void> _tapOpen(WidgetTester tester) async {
  await tester.scrollUntilVisible(find.byKey(const ValueKey('recap-import-open')), 300, scrollable: _scrollable);
  await tester.drag(_scrollable, const Offset(0, -200));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('recap-import-open')));
  await tester.pumpAndSettle();
}

final _scrollable = find.descendant(of: find.byType(RecapScreen), matching: find.byType(Scrollable)).first;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => S.current = 'en');

  group('on the page of all the time', () {
    testWidgets('offers to bring listening in, and says what it is for', (tester) async {
      await _openAllTime(tester, importer: _importer(_service(const [])));
      await tester.scrollUntilVisible(find.byKey(const ValueKey('recap-import-open')), 300, scrollable: _scrollable);
      expect(find.text('Bring in your listening from ListenBrainz'), findsOneWidget);
      expect(find.text('The years before Sapoche then count in your Recap.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('offers nothing where nothing can be brought in', (tester) async {
      await _openAllTime(tester);
      await tester.scrollUntilVisible(find.textContaining('Highlights'), 300, scrollable: _scrollable);
      expect(find.byKey(const ValueKey('recap-import-open')), findsNothing);
    });

    testWidgets('once brought in, the years are on the page with their plays, and the chart has the years before Sapoche', (tester) async {
      final importer = _importer(_service(_listens));
      await importer.start('someone');
      await _openAllTime(tester, importer: importer);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('recap-imported-2019')), 300, scrollable: _scrollable);
      expect(find.text('2019'), findsWidgets);
      expect(find.textContaining('3 plays · about 9 min'), findsOneWidget);
      expect(find.textContaining('estimate from the plays brought in', skipOffstage: false), findsOneWidget);
      expect(find.byKey(const ValueKey('recap-imported-2018'), skipOffstage: false), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('says it in Vietnamese', (tester) async {
      await _openAllTime(tester, importer: _importer(_service(const [])), language: 'vi');
      await tester.scrollUntilVisible(find.byKey(const ValueKey('recap-import-open')), 300, scrollable: _scrollable);
      expect(find.text('Đưa lịch sử nghe từ ListenBrainz vào'), findsOneWidget);
    });
  });

  group('the screen that brings it in', () {
    Future<void> openScreen(WidgetTester tester, RecapImporter importer) async {
      await _openAllTime(tester, importer: importer);
      await _tapOpen(tester);
    }

    testWidgets('takes the name, reads, and tells how many plays over how many years; the years can be opened', (tester) async {
      final importer = _importer(_service(_listens));
      await openScreen(tester, importer);
      expect(find.textContaining('Only your ListenBrainz username is sent'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('recap-import-user')), 'someone');
      await tester.tap(find.byKey(const ValueKey('recap-import-start')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('recap-import-done')), findsOneWidget);
      expect(find.text('Brought in 4 plays over 2 years'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('recap-imported-2019')));
      await tester.pumpAndSettle();
      expect(find.text('2019, from ListenBrainz'), findsOneWidget);
      expect(find.text('Radiohead'), findsOneWidget);
      expect(find.text('Creep'), findsOneWidget);
      expect(find.textContaining('2 plays'), findsWidgets);
      expect(find.byType(Scrollable), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows how far it is while it reads, and the stop leaves what was there', (tester) async {
      final gate = Completer<void>();
      final importer = _importer(_service(_listens, hold: gate.future));
      await openScreen(tester, importer);
      await tester.enterText(find.byKey(const ValueKey('recap-import-user')), 'someone');
      await tester.tap(find.byKey(const ValueKey('recap-import-start')));
      await tester.pump();
      expect(find.byKey(const ValueKey('recap-import-progress')), findsOneWidget);
      expect(find.byKey(const ValueKey('recap-import-start')), findsNothing);
      expect(tester.widget<TextField>(find.byKey(const ValueKey('recap-import-user'))).enabled, isFalse);
      await tester.tap(find.byKey(const ValueKey('recap-import-stop')));
      await tester.pump();
      expect(find.byKey(const ValueKey('recap-import-stopped')), findsOneWidget);
      expect(find.text('Stopped. What was brought in before is kept.'), findsOneWidget);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('recap-import-stopped')), findsOneWidget);
    });

    testWidgets('says why when it cannot, in words', (tester) async {
      final importer = _importer(_service(const [], status: 404));
      await openScreen(tester, importer);
      await tester.enterText(find.byKey(const ValueKey('recap-import-user')), 'nobody');
      await tester.tap(find.byKey(const ValueKey('recap-import-start')));
      await tester.pumpAndSettle();
      expect(find.textContaining('No public listens for that name'), findsOneWidget);
      expect(find.byKey(const ValueKey('recap-import-start')), findsOneWidget, reason: 'it can be tried again');
    });

    testWidgets('an empty name does nothing', (tester) async {
      final importer = _importer(_service(_listens));
      await openScreen(tester, importer);
      await tester.tap(find.byKey(const ValueKey('recap-import-start')));
      await tester.pumpAndSettle();
      expect(importer.phase, ImportPhase.idle);
      expect(find.byKey(const ValueKey('recap-import-progress')), findsNothing);
    });

    testWidgets('deleting asks first, and then forgets the years', (tester) async {
      final importer = _importer(_service(_listens));
      await importer.start('someone');
      await openScreen(tester, importer);
      final delete = find.byKey(const ValueKey('recap-import-delete'));
      await tester.scrollUntilVisible(delete, 200, scrollable: find.byType(Scrollable).last);
      await tester.tap(delete);
      await tester.pumpAndSettle();
      expect(find.textContaining('Delete the listening brought in from ListenBrainz?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(importer.history.isEmpty, isFalse);
      await tester.tap(delete);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(importer.history.isEmpty, isTrue);
      expect(find.byKey(const ValueKey('recap-imported-2019')), findsNothing);
    });

    testWidgets('says it all in Vietnamese and fits a small phone with big letters', (tester) async {
      final importer = _importer(_service(_listens));
      await importer.start('someone');
      await _openAllTime(tester, importer: importer, language: 'vi');
      await _tapOpen(tester);
      // The page of the Recap has its own way with big letters; the screens of this are what is looked at
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(find.textContaining('Chỉ tên người dùng ListenBrainz được gửi'), findsOneWidget);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('recap-imported-2019')), 200, scrollable: find.byType(Scrollable).last);
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -150));
      await tester.pumpAndSettle();
      expect(find.text('Các năm đã đưa vào', skipOffstage: false), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('recap-imported-2019')));
      await tester.pumpAndSettle();
      expect(find.text('2019, từ ListenBrainz'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('the years that were brought in', () {
    test('are in the chart only for the years Sapoche has nothing of', () {
      // Sapoche: 2025 and 2026
      const totals = [(2025, 100), (2026, 200)];
      final history = ImportedHistory(
        years: [
          ImportedYear(year: 2026, plays: 5, byMonth: List.filled(12, 0), songs: const [], artists: const []),
          ImportedYear(year: 2024, plays: 10, byMonth: List.filled(12, 0), songs: const [], artists: const []),
          ImportedYear(year: 2025, plays: 99, byMonth: List.filled(12, 0), songs: const [], artists: const []),
          ImportedYear(year: 2020, plays: 0, byMonth: List.filled(12, 0), songs: const [], artists: const []),
        ],
      );
      expect(RecapCompare.withImported(totals, history), [(2024, 10 * RecapImporter.playMs), (2025, 100), (2026, 200)]);
    });
  });
}
