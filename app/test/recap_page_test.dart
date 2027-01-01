import 'package:sapoche/ui/widgets/liquid/glass_chip.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/music_models.dart';
import 'package:sapoche/data/recap/musicbrainz.dart';
import 'package:sapoche/data/recap/recap_info.dart';
import 'package:sapoche/data/recap/recap_rows.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/ui/scope.dart';
import 'package:sapoche/ui/widgets/motion.dart';
import 'package:sapoche/ui/recap/recap_bars.dart';
import 'package:sapoche/ui/recap/recap_card.dart';
import 'package:sapoche/ui/recap/recap_page.dart' show RecapScreen;
import 'package:sapoche/ui/widgets/track_tile.dart';

import 'fake_backend.dart';
import 'pump_app.dart';
import 'package:sapoche/ui/widgets/spinner.dart';

/// The year the page opens on, as the page reads it.
final _year = DateTime.now().year;

String _day(int n, {int? year, int month = 1}) => '${year ?? _year}-${month.toString().padLeft(2, '0')}-${(n % 28 + 1).toString().padLeft(2, '0')}';

/// 40 songs by 8 artists over some days of a month ([month] of [year], January of this year if not told): past the bar, with years on the songs.
RecapRows _rows({
  bool recording = true,
  int exactSince = 1,
  List<RecapBackfill> backfill = const [],
  List<RecapRoom> rooms = const [],
  bool hours = true,
  bool Function(int song)? hasYear,
  int firstYear = 1995,
  int? year,
  int month = 1,
}) {
  final tracks = [
    for (var i = 0; i < 40; i++)
      Track(videoId: 'v${i.toString().padLeft(10, '0')}', title: 'Tune $i', artist: 'Artist ${i % 8}', durMs: 200000, year: hasYear == null || hasYear(i) ? '${firstYear + i}' : null),
  ];
  return RecapRows(
    days: [for (var i = 0; i < 40; i++) RecapDay(day: _day(i, year: year, month: month), videoId: tracks[i].videoId, plays: 1 + i % 5, ms: (200 + i * 10) * 1000, roomMs: i % 3 == 0 ? 60000 : 0, firstAt: 1000 + i)],
    hours: hours ? [for (var h = 0; h < 24; h++) RecapHour(day: _day(h, year: year, month: month), hour: h, ms: (h == 21 ? 40 : 5) * 60000)] : const [],
    backfill: backfill,
    rooms: rooms,
    tracks: {for (final t in tracks) t.videoId: t},
    exactSince: exactSince,
    recording: recording,
  );
}

/// Time with others over some days of this year: "Family" with Ann (four hours), Binh (one) and Chi (fifty minutes), a room with
/// no name, and songs put on the queue by this person (5) and by Binh (9).
List<RecapRoom> _rooms() {
  const hour = 3600000;
  RecapRoom row(String day, String room, String id, String name, {int ms = 0, int added = 0}) => RecapRoom(day: '$_year-$day', roomKey: room, memberId: id, name: name, ms: ms, added: added);
  return [
    row('01-05', 'r1', RecapRoom.roomId, 'Family', ms: 3 * hour),
    row('01-05', 'r1', 'u1', 'Ann', ms: 3 * hour, added: 6),
    row('01-05', 'r1', 'u2', 'Binh', ms: hour, added: 9),
    row('01-05', 'r1', RecapRoom.meId, 'Me', added: 5),
    row('01-10', 'r1', RecapRoom.roomId, 'Family', ms: hour),
    row('01-10', 'r1', 'u1', 'Ann', ms: hour),
    row('01-10', 'r1', 'u3', 'Chi', ms: 20 * 60000),
    row('01-12', 'r2', RecapRoom.roomId, '', ms: 30 * 60000),
    row('01-12', 'r2', 'u3', 'Chi', ms: 30 * 60000),
  ];
}

/// The app on its home page: it waits for the first state from the native side before it draws anything.
Future<FakeBackend> _home(WidgetTester tester, {void Function(FakeBackend backend)? prepare, double? width, double? height, String language = 'en', RecapInfo? info}) async {
  final (backend, _) = await pumpApp(tester, listen: false, prepare: prepare, recapInfo: info);
  S.current = language;
  if (width != null) {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = Size(width, height!);
    addTearDown(tester.view.resetPhysicalSize);
  }
  backend.emit(const StateEvent(RoomSnapshot()));
  backend.emit(const LibraryEvent());
  await tester.pumpAndSettle();
  return backend;
}

Future<FakeBackend> _openRecap(WidgetTester tester, {RecapRows? rows, Object? error, double width = 411, double height = 914, String language = 'en', RecapInfo? info}) async {
  final backend = await _home(tester, width: width, height: height, language: language, info: info, prepare: (b) {
    b.recap = rows ?? _rows();
    b.recapError = error;
  });
  await tester.tap(find.text(S.tabLibrary).last);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('recap-row')));
  await tester.pumpAndSettle();
  return backend;
}

/// The list of the page, not the one of a sheet or of the tab under it.
final _scrollable = find.descendant(of: find.byType(RecapScreen), matching: find.byType(Scrollable)).first;

void main() {
  tearDown(() => S.current = 'en');

  group('the way in', () {
    testWidgets('the library has a row for the Recap and one for the Top 100', (tester) async {
      await _home(tester);
      await tester.tap(find.text(S.tabLibrary).last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('recap-row')), findsOneWidget);
      expect(find.text('Recap'), findsWidgets);
      expect(find.text('Top 100 of $_year'), findsOneWidget);
    });
  });

  group('the chart of days', () {
    // The two dates under it are long in English: they shrink on a narrow phone with big text instead of running off the screen
    for (final (width, scale) in [(360.0, 1.3), (360.0, 2.0), (320.0, 2.0)]) {
      testWidgets('keeps its dates on a $width wide phone at text $scale', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await _openRecap(tester, rows: _rows(hours: false), width: width, height: 800);
        await tester.scrollUntilVisible(find.text('Age of your music'), 300, scrollable: _scrollable);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('the age of the music', () {
    // Song i is heard for (200 + 10 i) seconds: the last twenty are 9 900 of 15 800 s, the first four 860
    final ageCard = find.byKey(const ValueKey('recap-age-waiting'));
    final partial = find.byKey(const ValueKey('recap-age-partial'));

    // A spinner never settles, so the page is pumped for a moment instead
    Future<void> toAge(WidgetTester tester) async {
      await tester.scrollUntilVisible(find.text('Age of your music'), 300, scrollable: _scrollable);
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('with every year known it is told plainly, with no note and no waiting card', (tester) async {
      await _openRecap(tester, rows: _rows(firstYear: 1980));
      await toAge(tester);
      expect(find.text('Age of your music'), findsOneWidget);
      expect(partial, findsNothing);
      expect(ageCard, findsNothing);
    });

    testWidgets('with the year known for part of the time it is told, and says how much it stands on', (tester) async {
      await _openRecap(tester, rows: _rows(hasYear: (i) => i >= 20, firstYear: 1980));
      await toAge(tester);
      expect(partial, findsOneWidget);
      expect(find.text('Based on the 63% of your listening whose year is known.'), findsOneWidget);
      expect(ageCard, findsNothing);
    });

    testWidgets('with too little known a card says why it is not there, with the share and the share that is needed', (tester) async {
      await _openRecap(tester, rows: _rows(hasYear: (i) => i < 4));
      await toAge(tester);
      expect(ageCard, findsOneWidget);
      expect(find.text('Not enough to tell yet'), findsOneWidget);
      expect(find.textContaining('known for 5% of your listening; 25% is needed'), findsOneWidget);
      expect(find.byType(Spinner), findsNothing);
      expect(partial, findsNothing);
    });

    testWidgets('it says so in Vietnamese', (tester) async {
      await _openRecap(tester, rows: _rows(hasYear: (i) => i < 4), language: 'vi');
      await tester.scrollUntilVisible(find.text('Tuổi nghe nhạc'), 300, scrollable: _scrollable);
      await tester.pumpAndSettle();
      expect(find.text('Chưa đủ để biết'), findsOneWidget);
      expect(find.textContaining('Mới biết năm phát hành của 5% thời gian nghe, cần ít nhất 25%'), findsOneWidget);
    });

    testWidgets('while the years are being looked up the card says so, and the age takes its place when they are in', (tester) async {
      final gate = Completer<void>();
      final info = RecapInfo(
        songLookup: (id) async {
          await gate.future;
          return MusicTrack(videoId: id, title: 'x', artist: 'y', durMs: 1, year: '2005');
        },
      );
      await _openRecap(tester, rows: _rows(hasYear: (_) => false), info: info);
      await toAge(tester);
      expect(ageCard, findsOneWidget);
      expect(find.text('Looking up the years of your songs…'), findsOneWidget);
      expect(find.text('Working it out'), findsOneWidget);
      expect(find.text('Not enough to tell yet'), findsNothing, reason: 'it is not that there is not enough, it is that it is being worked out');
      expect(find.byType(Spinner), findsOneWidget);
      gate.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await toAge(tester);
      expect(ageCard, findsNothing);
      expect(find.text('Age of your music'), findsOneWidget);
      expect(partial, findsNothing, reason: 'every song has its year now');
      expect(find.byType(Spinner), findsNothing);
      expect(find.textContaining('2005 or earlier'), findsOneWidget);
    });

    testWidgets('when the years cannot be had the card stays, with the share that is known', (tester) async {
      final info = RecapInfo(songLookup: (id) async => throw StateError('no network'));
      await _openRecap(tester, rows: _rows(hasYear: (_) => false), info: info);
      await toAge(tester);
      expect(ageCard, findsOneWidget);
      expect(find.textContaining('known for 0% of your listening'), findsOneWidget);
      expect(find.byType(Spinner), findsNothing);
    });

    testWidgets('below 30 songs and 5 artists there is no card of it', (tester) async {
      final t = _rows(hasYear: (_) => false).tracks.values.take(3).toList();
      final rows = RecapRows(
        days: [for (final (i, x) in t.indexed) RecapDay(day: _day(i), videoId: x.videoId, plays: 1, ms: 200000, roomMs: 0)],
        tracks: {for (final x in t) x.videoId: x},
        exactSince: 1,
      );
      await _openRecap(tester, rows: rows);
      expect(ageCard, findsNothing);
      expect(find.text('Not enough to tell yet'), findsNothing);
    });

    for (final (width, height, language, scale) in [(320.0, 568.0, 'vi', 1.0), (360.0, 800.0, 'en', 1.3), (360.0, 800.0, 'en', 2.0), (1280.0, 800.0, 'vi', 1.3), (411.0, 914.0, 'en', 1.0)]) {
      for (final (name, has) in <(String, bool Function(int))>[('waiting', (i) => i < 4), ('partial', (i) => i >= 20)]) {
        testWidgets('the $name card fits a $width wide phone in $language at text $scale', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await _openRecap(tester, rows: _rows(hasYear: has, hours: false, firstYear: 1980), width: width, height: height, language: language);
          await tester.scrollUntilVisible(find.byKey(ValueKey(name == 'waiting' ? 'recap-age-waiting' : 'recap-age-partial')), 300, scrollable: _scrollable);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('the albums', () {
    // The 40 songs are on four albums of ten: song i is on album i ~/ 10
    RecapInfo albumsOf({bool failing = false}) => RecapInfo(
      songLookup: (id) async {
        if (failing) throw StateError('no network');
        final n = int.parse(id.substring(1));
        return MusicTrack(videoId: id, title: 'Tune $n', artist: 'Artist ${n % 8}', durMs: 200000, album: 'Album ${n ~/ 10}', albumId: 'MPRE${n ~/ 10}');
      },
    );

    testWidgets('appear under the artists once YouTube Music has said which album each song is on', (tester) async {
      await _openRecap(tester, info: albumsOf());
      await tester.scrollUntilVisible(find.text('Top albums'), 300, scrollable: _scrollable);
      expect(find.text('Top albums'), findsOneWidget);
      // The songs of the highest numbers were heard the longest, so album 3 comes first
      await tester.scrollUntilVisible(find.byKey(const ValueKey('recap-album-MPRE0')), 100, scrollable: _scrollable);
      final order = [for (var i = 3; i >= 0; i--) find.byKey(ValueKey('recap-album-MPRE$i'))];
      for (final row in order) {
        expect(row, findsOneWidget);
      }
      for (var i = 1; i < order.length; i++) {
        expect(tester.getTopLeft(order[i - 1]).dy, lessThan(tester.getTopLeft(order[i]).dy));
      }
      expect(find.text('Album 3'), findsOneWidget);
      expect(find.textContaining('10 songs'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('say it in Vietnamese', (tester) async {
      await _openRecap(tester, info: albumsOf(), language: 'vi');
      await tester.scrollUntilVisible(find.text('Album nghe nhiều'), 300, scrollable: _scrollable);
      expect(find.text('Album nghe nhiều'), findsOneWidget);
    });

    testWidgets('are not there when nothing is known of them, and the page is the same', (tester) async {
      await _openRecap(tester, info: albumsOf(failing: true));
      await tester.scrollUntilVisible(find.text('Highlights'), 300, scrollable: _scrollable);
      expect(find.text('Top albums'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('are not there without the means to ask', (tester) async {
      await _openRecap(tester);
      await tester.scrollUntilVisible(find.text('Highlights'), 300, scrollable: _scrollable);
      expect(find.text('Top albums'), findsNothing);
    });
  });

  group('the genres and the passport', () {
    // The eight artists: Artist n is of genre g(n % 4) and of the country c(n % 3)
    RecapInfo askingMusicBrainz({List<String>? asked, bool Function()? on, bool failing = false}) => RecapInfo(
      songLookup: (id) async => null,
      genresOn: on,
      artistLookup: (name) async {
        asked?.add(name);
        if (failing) throw const MusicBrainzException('status 503');
        final n = int.parse(name.substring(7));
        return ArtistInfo(genres: ['genre ${n % 4}'], country: const ['VN', 'US', 'GB'][n % 3], matched: true, day: 1);
      },
    );

    testWidgets('are told under the artists once MusicBrainz has said what they are', (tester) async {
      final asked = <String>[];
      await _openRecap(tester, info: askingMusicBrainz(asked: asked));
      expect(asked.toSet(), {for (var i = 0; i < 8; i++) 'Artist $i'});
      await tester.scrollUntilVisible(find.textContaining('Your genres'), 300, scrollable: _scrollable);
      expect(find.textContaining('Your genres'), findsOneWidget);
      expect(find.textContaining('by MusicBrainz'), findsOneWidget);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('recap-genre-genre 3')), 100, scrollable: _scrollable);
      for (var g = 0; g < 4; g++) {
        expect(find.byKey(ValueKey('recap-genre-genre $g')), findsOneWidget);
      }
      expect(find.text('Genre 0'), findsOneWidget, reason: 'the first letter is a capital');
      await tester.scrollUntilVisible(find.byKey(const ValueKey('recap-country-GB')), 100, scrollable: _scrollable);
      expect(find.textContaining('Music passport', skipOffstage: false), findsOneWidget);
      expect(find.textContaining('3 countries', skipOffstage: false), findsOneWidget);
      expect(find.text('Vietnam'), findsOneWidget);
      expect(find.text('🇻🇳'), findsOneWidget);
      expect(find.textContaining('artists'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('say it in Vietnamese, with the names of the countries in Vietnamese', (tester) async {
      await _openRecap(tester, info: askingMusicBrainz(), language: 'vi');
      await tester.scrollUntilVisible(find.textContaining('Thể loại bạn nghe'), 300, scrollable: _scrollable);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('recap-country-GB')), 100, scrollable: _scrollable);
      expect(find.textContaining('Hộ chiếu âm nhạc', skipOffstage: false), findsOneWidget);
      expect(find.text('Việt Nam'), findsOneWidget);
      expect(find.text('Vương quốc Anh'), findsOneWidget);
    });

    testWidgets('are not asked, nor told, when the person has not allowed it', (tester) async {
      final asked = <String>[];
      await _openRecap(tester, info: askingMusicBrainz(asked: asked, on: () => false));
      await tester.scrollUntilVisible(find.text('Highlights'), 300, scrollable: _scrollable);
      expect(asked, isEmpty);
      expect(find.textContaining('Your genres'), findsNothing);
      expect(find.textContaining('Music passport'), findsNothing);
    });

    testWidgets('are not told when MusicBrainz cannot be asked, and the page is the same', (tester) async {
      await _openRecap(tester, info: askingMusicBrainz(failing: true));
      await tester.scrollUntilVisible(find.text('Highlights'), 300, scrollable: _scrollable);
      expect(find.textContaining('Your genres'), findsNothing);
      expect(find.textContaining('Music passport'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('the page', () {
    testWidgets('says how long, shows the top songs and artists, and has no overflow', (tester) async {
      await _openRecap(tester);
      expect(find.text('Time listened'), findsOneWidget);
      expect(find.textContaining('40 songs · 8 artists'), findsOneWidget);
      expect(find.text('Top songs'), findsOneWidget);
      // Five plays are the most, and of those the longest heard come first: 39, 34, 29, 24, 19
      expect(find.text('Tune 39'), findsOneWidget);
      // The card of the story is above the list, so the fifth song is a little further down than the window shows
      await tester.drag(_scrollable, const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(find.text('Tune 19'), findsOneWidget);
      expect(find.text('Tune 0'), findsNothing);
      await tester.scrollUntilVisible(find.text('Top artists'), 300, scrollable: _scrollable);
      expect(find.text('Top artists'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Highlights'), 300, scrollable: _scrollable);
      expect(find.byType(RecapBars), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the periods are chips, the current one chosen', (tester) async {
      await _openRecap(tester);
      expect(tester.widget<GlassChip>(find.byKey(const ValueKey('recap-year'))).selected, isTrue);
      await tester.drag(find.byKey(const ValueKey('recap-weeks4')), const Offset(-900, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('recap-all')));
      await tester.pumpAndSettle();
      expect(tester.widget<GlassChip>(find.byKey(const ValueKey('recap-all'))).selected, isTrue);
      expect(tester.widget<GlassChip>(find.byKey(const ValueKey('recap-year'))).selected, isFalse);
      // 4 weeks and this month have nothing in them when the days are in January and today is later
      await tester.drag(find.byKey(const ValueKey('recap-all')), const Offset(900, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('recap-weeks4')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('the sheet offers each year that has something, and picking one shows it', (tester) async {
      final tracks = _rows().tracks.values.take(2).toList();
      final rows = RecapRows(
        days: [
          RecapDay(day: '2025-05-01', videoId: tracks[0].videoId, plays: 1, ms: 300000, roomMs: 0),
          RecapDay(day: '$_year-01-02', videoId: tracks[1].videoId, plays: 1, ms: 120000, roomMs: 0),
        ],
        tracks: {for (final t in tracks) t.videoId: t},
        exactSince: 1,
      );
      await _openRecap(tester, rows: rows);
      expect(find.text('2 min'), findsOneWidget);
      await tester.drag(find.byKey(const ValueKey('recap-weeks4')), const Offset(-900, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('recap-choose')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('recap-year-2025')), findsOneWidget);
      expect(find.byKey(ValueKey('recap-year-$_year')), findsOneWidget);
      expect(find.byKey(const ValueKey('recap-dates')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('recap-year-2025')));
      await tester.pumpAndSettle();
      expect(find.text('5 min'), findsOneWidget);
      expect(tester.widget<GlassChip>(find.byKey(const ValueKey('recap-choose'))).selected, isTrue);
      expect(find.descendant(of: find.byKey(const ValueKey('recap-choose')), matching: find.text('2025')), findsOneWidget);
    });

    testWidgets('Play puts the top songs in the queue', (tester) async {
      final backend = await _openRecap(tester);
      await tester.tap(find.text(S.play).first);
      await tester.pumpAndSettle();
      final call = backend.calls.firstWhere((c) => c.startsWith('playList'));
      expect(call, contains('label=Top 100 · $_year'));
      expect(backend.lastAddedMany, hasLength(40));
      expect(backend.lastAddedMany.first.title, 'Tune 39', reason: 'five plays, and the longest heard of those');
    });

    testWidgets('a touch on a song plays the list from it', (tester) async {
      final backend = await _openRecap(tester);
      // The cards above the list (the story, the pictures to share) put the second song below the window
      await tester.drag(_scrollable, const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TrackTile).at(1));
      await tester.pumpAndSettle();
      final call = backend.calls.singleWhere((c) => c.startsWith('playList'));
      expect(call, contains('start=1'));
      expect(call, contains('label=Top 100 · $_year'));
      expect(backend.lastAddedMany, hasLength(40), reason: 'the whole list is the queue, not the five on show');
    });

    testWidgets('an estimate from before the counting is said, with the day', (tester) async {
      final since = DateTime(_year, 1, 20).millisecondsSinceEpoch;
      final tracks = _rows().tracks;
      final rows = RecapRows(
        days: _rows().days,
        hours: _rows().hours,
        tracks: tracks,
        backfill: [RecapBackfill(videoId: tracks.keys.first, playedAt: DateTime(_year, 1, 3).millisecondsSinceEpoch)],
        exactSince: since,
      );
      await _openRecap(tester, rows: rows);
      expect(find.textContaining('Before that it is an estimate'), findsOneWidget);
      expect(find.textContaining('Jan 20, $_year'), findsOneWidget);
    });

    testWidgets('milestones are listed, with what earned them', (tester) async {
      // 31 days in a row of one artist, 20 minutes a time: 10 h 20 min, 124 listens of one song, a streak of 31
      final tracks = [for (var i = 0; i < 35; i++) Track(videoId: 'm${i.toString().padLeft(10, '0')}', title: 'Piece $i', artist: i == 0 ? 'Hana' : 'Other ${i % 9}', durMs: 200000, year: '2010')];
      final days = [
        for (var d = 1; d <= 31; d++) RecapDay(day: '$_year-01-${d.toString().padLeft(2, '0')}', videoId: tracks[0].videoId, plays: 4, ms: 1200000, roomMs: 0, firstAt: 1000 + d),
        for (var i = 1; i < 35; i++) RecapDay(day: '$_year-02-01', videoId: tracks[i].videoId, plays: 1, ms: 200000, roomMs: 0, firstAt: 9000 + i),
      ];
      await _openRecap(tester, rows: RecapRows(days: days, tracks: {for (final t in tracks) t.videoId: t}, exactSince: 1));
      await tester.scrollUntilVisible(find.text('Milestones'), 300, scrollable: _scrollable);
      await tester.drag(_scrollable, const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(find.text('10 hours with Hana'), findsOneWidget);
      expect(find.text('100 plays of Piece 0'), findsOneWidget);
      expect(find.text('30 days in a row'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('listening together tells the time, the people, the rooms and the songs put on', (tester) async {
      await _openRecap(tester, rows: _rows(rooms: _rooms()));
      await tester.scrollUntilVisible(find.text('Listening together'), 300, scrollable: _scrollable);
      expect(find.text('Listening together'), findsOneWidget);
      await tester.drag(_scrollable, const Offset(0, -250));
      await tester.pumpAndSettle();
      final block = find.byKey(const ValueKey('recap-together'));
      // Family 3 h and 1 h, the room with no name half an hour: 4 h 30 min with three people
      expect(find.descendant(of: block, matching: find.text('4 h 30 min')), findsOneWidget);
      expect(find.descendant(of: block, matching: find.text('with 3 people')), findsOneWidget);
      // Ann 4 h, Binh 1 h, Chi 50 min
      for (final line in ['Ann', 'Binh', 'Chi']) {
        expect(find.descendant(of: block, matching: find.text(line)), findsOneWidget, reason: line);
      }
      expect(find.descendant(of: block, matching: find.text('4 h 0 min')), findsOneWidget);
      expect(find.descendant(of: block, matching: find.text('Family')), findsOneWidget);
      expect(find.descendant(of: block, matching: find.text('A room with no name')), findsOneWidget);
      // 5 of this person's songs played, and Binh's 9 are the most
      expect(find.descendant(of: block, matching: find.text('5 songs')), findsOneWidget);
      expect(find.descendant(of: block, matching: find.text('Most from Binh (9)')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('without time with others there is no such section', (tester) async {
      await _openRecap(tester, rows: _rows());
      await tester.scrollUntilVisible(find.text('Highlights'), 300, scrollable: _scrollable);
      await tester.drag(_scrollable, const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('recap-together')), findsNothing);
      expect(find.text('Listening together'), findsNothing);
    });

    testWidgets('a few minutes in a room are not a section either', (tester) async {
      final visit = [RecapRoom(day: '$_year-01-05', roomKey: 'r1', memberId: RecapRoom.roomId, name: 'Family', ms: 5 * 60000, added: 0)];
      await _openRecap(tester, rows: _rows(rooms: visit));
      await tester.drag(_scrollable, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(find.text('Listening together'), findsNothing);
    });

    for (final (width, height, language, scale) in [(320.0, 568.0, 'vi', 1.0), (1280.0, 800.0, 'en', 2.0)]) {
      testWidgets('listening together fits a $width wide phone in $language at text $scale', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        // Without the hours: the strip of their labels is another part of the page, with its own cases
        await _openRecap(tester, rows: _rows(rooms: _rooms(), hours: false), width: width, height: height, language: language);
        await tester.scrollUntilVisible(find.byKey(const ValueKey('recap-together')), 300, scrollable: _scrollable);
        await tester.drag(_scrollable, const Offset(0, -400));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('recap-together')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('while recording is off it says so', (tester) async {
      await _openRecap(tester, rows: _rows(recording: false));
      expect(find.textContaining('Recording is off'), findsOneWidget);
    });

    testWidgets('below 30 songs and 5 artists the numbers show and a line says why', (tester) async {
      final t = _rows().tracks.values.take(3).toList();
      final rows = RecapRows(
        days: [for (final (i, x) in t.indexed) RecapDay(day: _day(i), videoId: x.videoId, plays: 1, ms: 200000, roomMs: 0)],
        tracks: {for (final x in t) x.videoId: x},
        exactSince: 1,
      );
      await _openRecap(tester, rows: rows);
      expect(find.text('10 min'), findsOneWidget);
      expect(find.textContaining('30 songs by 5 artists'), findsOneWidget);
      expect(find.text('Your listening style'), findsNothing);
    });

    testWidgets('with nothing counted it says so and offers a way to find songs', (tester) async {
      await _openRecap(tester, rows: const RecapRows());
      expect(find.text('Nothing counted yet'), findsOneWidget);
      expect(find.byKey(const ValueKey('recap-find')), findsOneWidget);
      expect(find.text('Top songs'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('recap-find')));
      await tester.pumpAndSettle();
      expect(find.text('Nothing counted yet'), findsNothing, reason: 'the page is left');
    });

    testWidgets('when the rows cannot be read it says so and tries again', (tester) async {
      final backend = await _openRecap(tester, error: StateError('db'));
      expect(find.text('Could not read your listening statistics.'), findsOneWidget);
      backend.recapError = null;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Time listened'), findsOneWidget);
    });

    testWidgets('the charts say their numbers to a screen reader', (tester) async {
      final handle = tester.ensureSemantics();
      await _openRecap(tester);
      expect(find.bySemanticsLabel(RegExp('^Time listened: ')), findsOneWidget);
      // The chart of the hours itself, not a distance: where a drag of 200 ends depends on how much of the list is built
      await tester.scrollUntilVisible(find.byWidgetPredicate((w) => w is RecapBars && w.values.length == 24), 300, scrollable: _scrollable);
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel(RegExp('^Listening by hour of the day: .*21h 40 min')), findsOneWidget);
      handle.dispose();
    });

    testWidgets('a wide window and the biggest text still fit', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _openRecap(tester, width: 1280, height: 800);
      expect(find.text('Time listened'), findsOneWidget);
      await tester.drag(find.byType(ListView).last, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('a narrow phone in Vietnamese fits', (tester) async {
      await _openRecap(tester, width: 360, height: 780, language: 'vi');
      expect(find.text('Thời gian đã nghe'), findsOneWidget);
      expect(find.textContaining('40 bài · 8 nghệ sĩ'), findsOneWidget);
      await tester.drag(find.byType(ListView).last, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('the Top 100', () {
    Future<FakeBackend> openTop(WidgetTester tester) async {
      final backend = await _home(tester, prepare: (b) => b.recap = _rows());
      await tester.tap(find.text(S.tabLibrary).last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('recap-top-row')));
      await tester.pumpAndSettle();
      return backend;
    }

    testWidgets('lists the songs by plays, then by time', (tester) async {
      await openTop(tester);
      expect(find.text('Top 100 of $_year'), findsWidgets);
      expect(find.text('40 songs'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('recap-by-time')));
      await tester.pumpAndSettle();
      expect(tester.widget<GlassChip>(find.byKey(const ValueKey('recap-by-time'))).selected, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('keeps a copy as a playlist, named by the year', (tester) async {
      final backend = await openTop(tester);
      await tester.tap(find.byKey(const ValueKey('recap-save-copy')));
      await tester.pumpAndSettle();
      expect(backend.calls.where((c) => c.startsWith('createPlaylist Top 100 · $_year ')), hasLength(1));
      expect(find.textContaining('Saved as'), findsOneWidget);
    });

    testWidgets('with nothing heard it offers a way to find songs', (tester) async {
      await _home(tester);
      await tester.tap(find.text(S.tabLibrary).last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('recap-top-row')));
      await tester.pumpAndSettle();
      expect(find.text('Nothing counted yet'), findsNothing);
      expect(find.text(S.recapEmptyAction), findsOneWidget);
    });
  });

  group('the card on the home page', () {
    tearDown(() => recapCardNow = DateTime.now);

    Future<FakeBackend> home(WidgetTester tester, DateTime today, {bool recording = true, bool listened = true, int year = 2026, int month = 1}) async {
      recapCardNow = () => today;
      return _home(tester, prepare: (b) {
        b.recap = _rows(recording: recording, year: year, month: month);
        if (listened) b.recentSongs = [HistoryEntry(track: _rows().tracks.values.first, at: today, plays: 1)];
      });
    }

    testWidgets('is there in December and opens the year', (tester) async {
      // The page it opens reads the real clock: the year is the one it is
      await home(tester, DateTime(_year, 12, 5), year: _year);
      expect(find.text('Your year in music is ready'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('recap-card')));
      await tester.pumpAndSettle();
      expect(find.text('Time listened'), findsOneWidget);
    });

    testWidgets('says from the first of January that the year is complete', (tester) async {
      await home(tester, DateTime(2027, 1, 3));
      expect(find.text('Your 2026 is complete'), findsOneWidget);
      expect(find.text('Your year in music is ready'), findsNothing);
    });

    testWidgets('is the month before on the first days of a month', (tester) async {
      await home(tester, DateTime(2026, 11, 2), month: 10);
      expect(find.text('October 2026 of yours'), findsNothing);
      expect(find.text('Your October 2026'), findsOneWidget);
    });

    testWidgets('is not there on an ordinary day, with no song heard, or with recording off', (tester) async {
      await home(tester, DateTime(2026, 6, 15));
      expect(find.byKey(const ValueKey('recap-card')), findsNothing);
      await home(tester, DateTime(2026, 12, 5), listened: false);
      expect(find.byKey(const ValueKey('recap-card')), findsNothing);
      await home(tester, DateTime(2026, 12, 5), recording: false);
      expect(find.byKey(const ValueKey('recap-card')), findsNothing);
    });

    testWidgets('waits until there is enough heard for a story, then comes in without a jump', (tester) async {
      final today = DateTime(2026, 12, 5);
      recapCardNow = () => today;
      final all = _rows(year: 2026);
      final few = RecapRows(days: all.days.take(20).toList(), hours: all.hours, backfill: const [], rooms: const [], tracks: all.tracks, exactSince: 1, recording: true);
      final track = all.tracks.values.first;
      final backend = await _home(tester, prepare: (b) {
        b.recap = few;
        b.recentSongs = [HistoryEntry(track: track, at: today, plays: 1)];
      });
      expect(find.byKey(const ValueKey('recap-card')), findsNothing, reason: '20 songs are not a year in music');

      tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures();
      // Another song is heard, and now there is enough
      backend
        ..recap = all
        ..recentSongs = [HistoryEntry(track: track, at: today.add(const Duration(minutes: 5)), plays: 2)]
        ..emit(const LibraryEvent());
      final card = find.byKey(const ValueKey('recap-card'));
      for (var i = 0; i < 20 && card.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      double room() => tester.getSize(find.ancestor(of: card, matching: find.byType(Reveal))).height;
      final first = room();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(card, findsOneWidget);
      expect(first, lessThan(room() / 2), reason: 'it opens from nothing');
    });

    testWidgets('goes when the statistics are cleared', (tester) async {
      final backend = await home(tester, DateTime(2026, 12, 5));
      final card = find.byKey(const ValueKey('recap-card'));
      expect(card, findsOneWidget);
      backend.recap = const RecapRows(days: [], hours: [], backfill: [], rooms: [], tracks: {}, exactSince: 1, recording: true);
      await AppScope.of(tester.element(card)).library.clearRecap();
      await tester.pumpAndSettle();
      expect(card, findsNothing);
    });

    testWidgets('can be put away for that moment, and stays away', (tester) async {
      await home(tester, DateTime(2026, 12, 5));
      await tester.tap(find.byKey(const ValueKey('recap-card-hide')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('recap-card')), findsNothing);
    });
  });
}
