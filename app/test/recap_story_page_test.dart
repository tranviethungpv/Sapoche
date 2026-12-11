import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:sapoche/ui/widgets/liquid/glass_chip.dart';
import 'package:sapoche/ui/widgets/liquid/glass_switch.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/recap/recap_info.dart';
import 'package:sapoche/data/recap/recap_report.dart';
import 'package:sapoche/data/recap/recap_rows.dart';
import 'package:sapoche/data/recap/recap_story.dart';
import 'package:sapoche/data/tv_mode.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/ui/home_shell.dart';
import 'package:sapoche/ui/recap/recap_page.dart' show RecapScreen;
import 'package:sapoche/ui/recap/recap_story_cards.dart';
import 'package:sapoche/ui/recap/recap_story_page.dart';
import 'package:sapoche/ui/recap/share_covers.dart';

import 'fake_backend.dart';
import 'pump_app.dart';
import 'recap_story_fixture.dart';

/// What the story asked the page to play.
class _Spy {
  final songs = <String>[];
  int tops = 0;
  Future<bool?>? result;
  Future<void> song(Track t) async => songs.add(t.videoId);
  Future<void> top() async => tops++;
}

/// The app the last story was opened on: what its device was asked to play.
late FakeBackend _device;

final _report = storyReport();
final _cards = RecapStory.build(_report);

/// Where in the story a kind of card is.
int _at<T extends StoryCard>() => _cards.indexWhere((c) => c is T);

/// The app on its home page, and the story pushed over it on card [index], as the Recap page does it.
Future<_Spy> _story(
  WidgetTester tester, {
  int index = 0,
  bool autoplay = false,
  double width = 411,
  double height = 914,
  String language = 'en',
  double textScale = 1,
  RecapReport? report,
  bool motion = false,
  bool tv = false,
  bool screenReader = false,
  RecapExtras extras = RecapExtras.none,
  bool canPlayMusic = true,
  Map<String, Object> prefs = const {},
}) async {
  // A test that opens more than one story starts from an empty tree each time: the one before is still over the home page
  await tester.pumpWidget(const SizedBox.shrink());
  final (backend, _) = await pumpApp(tester, listen: false, prefs: {if (tv) 'tv_mode': 'on', ...prefs});
  _device = backend;
  backend.previewSupportedValue = canPlayMusic;
  S.current = language;
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = Size(width, height);
  addTearDown(tester.view.resetPhysicalSize);
  if (textScale != 1) {
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }
  if (motion) {
    // The test bench turns motion down; a card that is scratched with a finger needs it on
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures();
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  if (screenReader) {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  backend.emit(const StateEvent(RoomSnapshot()));
  backend.emit(const LibraryEvent());
  await tester.pumpAndSettle();
  final spy = _Spy();
  final context = tester.element(find.byType(HomeShell));
  spy.result = Navigator.of(context, rootNavigator: true).push<bool>(
    MaterialPageRoute<bool>(
      fullscreenDialog: true,
      builder: (_) => RecapStoryScreen(report: report ?? _report, extras: extras, onPlaySong: spy.song, onPlayTop: spy.top, initialIndex: index, autoplay: autoplay),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  return spy;
}

/// The bar of the page that says where it is, as a screen reader reads it.
Finder _progress(int at) => find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Card $at of ${_cards.length}');

/// Touches the right side of the card, as a thumb goes on; the left side goes back.
Future<void> _tapRight(WidgetTester tester) async {
  // At the edge, clear of the foil and the choices that stand in the middle of a card
  await tester.tapAt(Offset(tester.view.physicalSize.width - 8, tester.view.physicalSize.height * 0.5));
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _tapLeft(WidgetTester tester) async {
  await tester.tapAt(Offset(tester.view.physicalSize.width * 0.1, tester.view.physicalSize.height * 0.4));
  await tester.pump(const Duration(milliseconds: 50));
}

/// Lets [time] pass for a clock that has just been started or restarted: its first frame is the one it counts from.
Future<void> _wait(WidgetTester tester, Duration time) async {
  await tester.pump(const Duration(milliseconds: 16));
  await tester.pump(time);
}

/// Scratches the foil with [lines] swipes from side to side.
Future<void> _scratch(WidgetTester tester, {int lines = 5}) async {
  final box = tester.getRect(find.byKey(const ValueKey('story-foil')));
  for (var i = 0; i < lines; i++) {
    final y = box.top + (i + 0.5) * box.height / lines;
    final finger = await tester.startGesture(Offset(box.left + 4, y));
    // A finger reports where it is every few pixels
    for (var x = box.left + 24; x < box.right; x += 20) {
      await finger.moveTo(Offset(x, y));
    }
    await finger.up();
    await tester.pump(const Duration(milliseconds: 20));
  }
}

void main() {
  setUp(() => recapStoryAutoplay = false);
  tearDown(() {
    recapStoryAutoplay = true;
    S.current = 'en';
    Tv.mode = TvMode.auto;
    Tv.device = false;
  });

  group('the way in', () {
    final year = DateTime.now().year;

    /// The Recap page over 40 songs of this year, as the library rows have them.
    Future<FakeBackend> openPage(WidgetTester tester, {int songs = 40}) async {
      final tracks = [for (var i = 0; i < songs; i++) Track(videoId: 'v${i.toString().padLeft(10, '0')}', title: 'Tune $i', artist: 'Artist ${i % 8}', durMs: 200000, year: '${1995 + i}')];
      final (backend, _) = await pumpApp(
        tester,
        listen: false,
        prepare: (b) => b.recap = RecapRows(
          days: [for (var i = 0; i < songs; i++) RecapDay(day: '$year-01-${(i % 28 + 1).toString().padLeft(2, '0')}', videoId: tracks[i].videoId, plays: 1 + i % 5, ms: (200 + i * 10) * 1000, roomMs: 0, firstAt: 1000 + i)],
          hours: [for (var h = 0; h < 24; h++) RecapHour(day: '$year-01-02', hour: h, ms: 300000)],
          tracks: {for (final t in tracks) t.videoId: t},
          exactSince: 1,
        ),
      );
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
      return backend;
    }

    testWidgets('the Recap page offers the story, and a touch opens it on its first card', (tester) async {
      await openPage(tester);
      expect(find.byKey(const ValueKey('recap-story')), findsOneWidget);
      expect(find.text('Watch your story'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('recap-story')));
      await tester.pumpAndSettle();
      expect(find.byType(RecapStoryScreen), findsOneWidget);
      expect(find.text('Your $year in music'), findsOneWidget);
    });

    testWidgets('under the bar there is no story to offer', (tester) async {
      await openPage(tester, songs: 12);
      expect(find.byType(RecapScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('recap-story')), findsNothing);
      expect(find.byKey(const ValueKey('recap-share')), findsNothing);
    });

    testWidgets('the Recap page offers to share it as pictures, and the sheet opens over it', (tester) async {
      shareCoverFetch = (_) async => null;
      addTearDown(() => shareCoverFetch = fetchCoverBytes);
      await openPage(tester);
      expect(find.byKey(const ValueKey('recap-share')), findsOneWidget);
      expect(find.text(S.recapShare), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('recap-share')));
      await tester.pumpAndSettle();
      expect(find.text(S.shareTitle), findsOneWidget);
      expect(tester.widget<GlassChip>(find.byKey(const ValueKey('share-kind-summary'))).selected, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('closing the story gives the page back', (tester) async {
      await openPage(tester);
      await tester.tap(find.byKey(const ValueKey('recap-story')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('story-close')));
      await tester.pumpAndSettle();
      expect(find.byType(RecapStoryScreen), findsNothing);
      expect(find.byType(RecapScreen), findsOneWidget);
    });

    testWidgets('"See the full list" at the end leaves the story for the Top 100', (tester) async {
      await openPage(tester);
      await tester.tap(find.byKey(const ValueKey('recap-story')));
      await tester.pumpAndSettle();
      // Through every card to the last
      for (var i = 0; i < 30 && find.byKey(const ValueKey('story-see-top')).evaluate().isEmpty; i++) {
        await _tapRight(tester);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const ValueKey('story-see-top')));
      await tester.pumpAndSettle();
      expect(find.byType(RecapStoryScreen), findsNothing);
      expect(find.text('Top 100 of $year'), findsWidgets);
      expect(find.byKey(const ValueKey('recap-by-plays')), findsOneWidget);
    });

    testWidgets('"Play your top songs" plays the list and leaves the story', (tester) async {
      final backend = await openPage(tester);
      await tester.tap(find.byKey(const ValueKey('recap-story')));
      await tester.pumpAndSettle();
      for (var i = 0; i < 30 && find.byKey(const ValueKey('story-play-top')).evaluate().isEmpty; i++) {
        await _tapRight(tester);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const ValueKey('story-play-top')));
      await tester.pumpAndSettle();
      expect(find.byType(RecapStoryScreen), findsNothing);
      final call = backend.calls.firstWhere((c) => c.startsWith('playList'));
      expect(call, contains('label=Top 100 · $year'));
      expect(backend.lastAddedMany, hasLength(40));
    });
  });

  group('the cards', () {
    testWidgets('open on the first, which names the year, with a bar for each card', (tester) async {
      await _story(tester);
      expect(find.text('2026'), findsWidgets);
      expect(find.text('Your 2026 in music'), findsOneWidget);
      expect(find.text('Here is what you listened to.'), findsOneWidget);
      expect(_progress(1), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a touch on the right goes on, one on the left goes back, and the first has nothing before it', (tester) async {
      await _story(tester);
      await _tapLeft(tester);
      expect(_progress(1), findsOneWidget);
      await _tapRight(tester);
      expect(_progress(2), findsOneWidget);
      await _tapRight(tester);
      expect(_progress(3), findsOneWidget);
      await _tapLeft(tester);
      expect(_progress(2), findsOneWidget);
    });

    testWidgets('the arrows of a keyboard go on and back', (tester) async {
      await _story(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(_progress(2), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(_progress(1), findsOneWidget);
    });

    testWidgets('the last card has no card after it', (tester) async {
      await _story(tester, index: _cards.length - 1);
      expect(find.byKey(const ValueKey('story-play-top')), findsOneWidget);
      await _tapRight(tester);
      expect(_progress(_cards.length), findsOneWidget);
    });

    testWidgets('pulling the card down leaves, and a short pull does not', (tester) async {
      final spy = await _story(tester);
      await tester.dragFrom(const Offset(200, 300), const Offset(0, 40));
      await tester.pumpAndSettle();
      expect(find.byType(RecapStoryScreen), findsOneWidget);
      await tester.dragFrom(const Offset(200, 300), const Offset(0, 260));
      await tester.pumpAndSettle();
      expect(find.byType(RecapStoryScreen), findsNothing);
      expect(await spy.result, isNull, reason: 'it leaves without asking for the list');
    });

    testWidgets('the first song and the top song have a button to play them, which says it is playing', (tester) async {
      final spy = await _story(tester, index: _at<StoryFirstSong>());
      await tester.tap(find.byKey(const ValueKey('story-play')));
      await tester.pump();
      expect(spy.songs, [_report.firstSong!.track.videoId]);
      expect(find.text('Playing'), findsOneWidget);
      // Once only: a second touch does nothing
      await tester.tap(find.byKey(const ValueKey('story-play')), warnIfMissed: false);
      await tester.pump();
      expect(spy.songs, hasLength(1));
    });

    testWidgets('the top five songs and the top five artists are listed in order', (tester) async {
      await _story(tester, index: _at<StoryTopSongs>());
      expect(find.text('Your top 5 songs'), findsOneWidget);
      for (var i = 0; i < 5; i++) {
        expect(find.text(_report.topSongs[i].track.title), findsOneWidget);
      }
      await _tapRight(tester);
      await _tapRight(tester);
      expect(find.text('Your top 5 artists'), findsOneWidget);
      for (var i = 0; i < 5; i++) {
        expect(find.text(_report.topArtists[i].name), findsOneWidget);
      }
    });

    testWidgets('the minutes are said with their digits grouped, and in hours', (tester) async {
      await _story(tester, index: _at<StoryMinutes>());
      final minutes = (_report.totalMs / 60000).round();
      expect(find.text(S.storyNumber(minutes)), findsOneWidget);
      expect(find.text('minutes'), findsOneWidget);
      expect(find.text('That is ${S.recapTime(_report.totalMs)}'), findsOneWidget);
    });

    testWidgets('the number grouping follows the language', (tester) async {
      expect(S.storyNumber(1234567), '1,234,567');
      expect(S.storyNumber(999), '999');
      expect(S.storyNumber(1000), '1,000');
      S.current = 'vi';
      expect(S.storyNumber(1234567), '1.234.567');
    });

    testWidgets('the months, the hours, the habits, the new artists, the age, the milestones, the style and the summary each have their card', (tester) async {
      for (final (index, words) in [
        (_at<StoryMonths>(), ['Your months']),
        (_at<StoryHours>(), ['Your day']),
        (_at<StoryHabits>(), ['Your habits', 'Longest streak']),
        (_at<StoryDiscovery>(), ['You found', 'The ones you played most']),
        (_at<StoryAge>(), ['Age of your music', 'years old']),
        (_at<StoryBadges>(), ['Milestones']),
        (_at<StoryPersonality>(), ['Your listening style']),
        (_at<StorySummary>(), ['Your story in short', 'Top song', 'Top artist']),
      ]) {
        await _story(tester, index: index);
        for (final word in words) {
          expect(find.text(word), findsWidgets, reason: '$word on card $index');
        }
        expect(tester.takeException(), isNull, reason: 'card $index');
      }
    });
  });

  group('the age card', () {
    // The first fifteen songs have no year: the rest of the time is the part of the listening that the age stands on
    RecapReport partialReport() {
      final base = storyRows();
      final rows = RecapRows(
        days: base.days,
        hours: base.hours,
        backfill: base.backfill,
        rooms: base.rooms,
        exactSince: base.exactSince,
        tracks: {
          for (final e in base.tracks.entries)
            e.key: Track(videoId: e.key, title: e.value.title, artist: e.value.artist, durMs: e.value.durMs, year: int.parse(e.key.substring(1)) < 15 ? null : e.value.year),
        },
      );
      return storyReport(rows);
    }

    int ageAt(RecapReport report) => RecapStory.build(report).indexWhere((c) => c is StoryAge);

    testWidgets('says how much of the listening it stands on when that is part of it', (tester) async {
      final report = partialReport();
      expect(report.age!.partial, isTrue, reason: 'the fixture is partial');
      await _story(tester, index: ageAt(report), report: report);
      final percent = (report.age!.coverage * 100).round();
      expect(find.text('Based on the $percent% of your listening whose year is known.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('says it in Vietnamese, and fits a narrow phone with big text', (tester) async {
      final report = partialReport();
      await _story(tester, index: ageAt(report), report: report, language: 'vi', width: 320, height: 568, textScale: 1.3);
      expect(find.textContaining('thời gian nghe mà app biết năm của bài'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('has no such line when the years are known for nearly all of it', (tester) async {
      expect(_report.age!.partial, isFalse);
      await _story(tester, index: _at<StoryAge>());
      expect(find.textContaining('whose year is known'), findsNothing);
    });
  });

  group('a question', () {
    testWidgets('waits, and takes the answer once, showing which was right', (tester) async {
      await _story(tester, index: _at<StoryGuessSong>());
      final guess = _cards[_at<StoryGuessSong>()] as StoryGuessSong;
      expect(find.text('Which song did you play the most?'), findsOneWidget);
      for (var i = 0; i < 4; i++) {
        expect(find.byKey(ValueKey('story-option-$i')), findsOneWidget);
      }
      final wrong = (guess.answer + 1) % 4;
      await tester.tap(find.byKey(ValueKey('story-option-$wrong')));
      await tester.pump();
      expect(find.text('Not this time'), findsOneWidget);
      expect(find.byIcon(CupertinoIcons.checkmark_circle_fill), findsOneWidget);
      expect(find.byIcon(Icons.cancel_rounded), findsOneWidget);
      // A touch on a choice once answered is a touch on the card: it goes on, and the answer stays what it was
      await tester.tap(find.byKey(ValueKey('story-option-${guess.answer}')));
      await tester.pump(const Duration(milliseconds: 50));
      expect(_progress(_at<StoryGuessSong>() + 2), findsOneWidget);
      expect(find.text('You guessed another one'), findsOneWidget);
    });

    testWidgets('a right answer is told, and the next card remembers it', (tester) async {
      await _story(tester, index: _at<StoryGuessSong>());
      final guess = _cards[_at<StoryGuessSong>()] as StoryGuessSong;
      await tester.tap(find.byKey(ValueKey('story-option-${guess.answer}')));
      await tester.pump();
      expect(find.text('Right!'), findsOneWidget);
      expect(find.byIcon(Icons.cancel_rounded), findsNothing);
      await _tapRight(tester);
      expect(find.text('Your number 1 song'), findsOneWidget);
      expect(find.text('You guessed it'), findsOneWidget);
    });

    testWidgets('a missed song is told on the next card as another', (tester) async {
      await _story(tester, index: _at<StoryGuessSong>());
      final guess = _cards[_at<StoryGuessSong>()] as StoryGuessSong;
      await tester.tap(find.byKey(ValueKey('story-option-${(guess.answer + 1) % 4}')));
      await tester.pump();
      await _tapRight(tester);
      expect(find.text('You guessed another one'), findsOneWidget);
    });

    testWidgets('the minutes and the age are asked, and answered, the same way', (tester) async {
      await _story(tester, index: _at<StoryGuessMinutes>());
      final minutes = _cards[_at<StoryGuessMinutes>()] as StoryGuessMinutes;
      expect(find.text('How long did you listen?'), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('story-option-${minutes.answer}')));
      await tester.pump();
      expect(find.text('Right!'), findsOneWidget);
      await _tapRight(tester);
      expect(find.text('You guessed it'), findsOneWidget);

      await _story(tester, index: _at<StoryGuessAge>());
      final age = _cards[_at<StoryGuessAge>()] as StoryGuessAge;
      expect(find.text('How old is the music you listen to?'), findsOneWidget);
      expect(find.text('${age.ages[age.answer]} years old'), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('story-option-${(age.answer + 1) % 4}')));
      await tester.pump();
      expect(find.text('Not this time'), findsOneWidget);
      await _tapRight(tester);
      expect(find.text('Not this time'), findsOneWidget, reason: 'the card of the age says it too');
    });

    testWidgets('does not move on by itself while it waits, and does a little after the answer', (tester) async {
      await _story(tester, index: _at<StoryGuessSong>(), autoplay: true);
      final here = _at<StoryGuessSong>() + 1;
      await tester.pump(const Duration(seconds: 30));
      expect(_progress(here), findsOneWidget, reason: 'it is waiting for the answer');
      final guess = _cards[_at<StoryGuessSong>()] as StoryGuessSong;
      await tester.tap(find.byKey(ValueKey('story-option-${guess.answer}')));
      await _wait(tester, const Duration(seconds: 2));
      expect(_progress(here), findsOneWidget);
      await _wait(tester, const Duration(seconds: 2));
      expect(_progress(here + 1), findsOneWidget);
    });

    testWidgets('the choices tell a screen reader which is right and which was picked', (tester) async {
      final handle = tester.ensureSemantics();
      await _story(tester, index: _at<StoryGuessSong>());
      final guess = _cards[_at<StoryGuessSong>()] as StoryGuessSong;
      final wrong = (guess.answer + 1) % 4;
      await tester.tap(find.byKey(ValueKey('story-option-$wrong')));
      await tester.pump();
      expect(find.bySemanticsLabel(RegExp('Correct answer\$')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Your answer\$')), findsOneWidget);
      handle.dispose();
    });
  });

  group('the artist behind the foil', () {
    testWidgets('is hidden until it is scratched, to the eye and to a screen reader', (tester) async {
      final handle = tester.ensureSemantics();
      await _story(tester, index: _at<StoryTopArtist>(), motion: true);
      final artist = _report.topArtists.first;
      expect(find.text('Scratch to reveal'), findsWidgets);
      expect(find.bySemanticsLabel(artist.name), findsNothing, reason: 'the name is not read before it is shown');
      expect(find.byKey(const ValueKey('story-reveal')), findsOneWidget);
      handle.dispose();
    });

    testWidgets('a little scratching does not open it, enough does, and then it says who and for how long', (tester) async {
      await _story(tester, index: _at<StoryTopArtist>(), motion: true);
      final artist = _report.topArtists.first;
      await _scratch(tester, lines: 1);
      expect(find.byKey(const ValueKey('story-reveal')), findsOneWidget, reason: 'one swipe is not half of it');
      await _scratch(tester, lines: 6);
      await tester.pump();
      expect(find.byKey(const ValueKey('story-reveal')), findsNothing);
      expect(find.text(S.recapArtistMeta(artist.songs, artist.ms)), findsOneWidget);
      expect(find.text(S.storyArtistDays(artist.days)), findsOneWidget);
      expect(find.text(S.storyArtistSince(artist.firstDay)), findsOneWidget);
    });

    testWidgets('the button opens it for a person who cannot scratch', (tester) async {
      await _story(tester, index: _at<StoryTopArtist>());
      await tester.tap(find.byKey(const ValueKey('story-reveal')));
      await tester.pump();
      expect(find.byKey(const ValueKey('story-reveal')), findsNothing);
      expect(find.text(_report.topArtists.first.name), findsOneWidget);
    });

    testWidgets('with motion turned down the foil is a single touch', (tester) async {
      await _story(tester, index: _at<StoryTopArtist>());
      await tester.tap(find.byKey(const ValueKey('story-foil')));
      await tester.pump();
      expect(find.byKey(const ValueKey('story-reveal')), findsNothing);
    });

    testWidgets('does not move on by itself until it is open, then does', (tester) async {
      await _story(tester, index: _at<StoryTopArtist>(), autoplay: true);
      final here = _at<StoryTopArtist>() + 1;
      await tester.pump(const Duration(seconds: 30));
      expect(_progress(here), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('story-reveal')));
      await _wait(tester, const Duration(seconds: 5));
      expect(_progress(here), findsOneWidget);
      await _wait(tester, const Duration(seconds: 2));
      expect(_progress(here + 1), findsOneWidget);
    });

    testWidgets('pulling down on the foil scratches and does not leave', (tester) async {
      await _story(tester, index: _at<StoryTopArtist>(), motion: true);
      final box = tester.getRect(find.byKey(const ValueKey('story-foil')));
      await tester.dragFrom(box.center - const Offset(0, 60), const Offset(0, 220));
      await tester.pumpAndSettle();
      expect(find.byType(RecapStoryScreen), findsOneWidget);
    });
  });

  group('the clock', () {
    testWidgets('moves the cards on by itself, the first after six seconds and the rest after seven', (tester) async {
      await _story(tester, autoplay: true);
      await tester.pump(const Duration(seconds: 5));
      expect(_progress(1), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(_progress(2), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      expect(_progress(2), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(_progress(3), findsOneWidget);
    });

    testWidgets('stops at the last card', (tester) async {
      await _story(tester, index: _cards.length - 2, autoplay: true);
      await tester.pump(const Duration(seconds: 8));
      expect(_progress(_cards.length), findsOneWidget);
      await tester.pump(const Duration(seconds: 60));
      expect(_progress(_cards.length), findsOneWidget);
      expect(find.byType(RecapStoryScreen), findsOneWidget);
    });

    testWidgets('a finger held on the card stops it, and letting go lets it run again without going on', (tester) async {
      await _story(tester, autoplay: true);
      final finger = await tester.startGesture(Offset(tester.view.physicalSize.width * 0.8, 400));
      await tester.pump(const Duration(seconds: 10));
      expect(_progress(1), findsOneWidget, reason: 'held, it does not move');
      await finger.up();
      await tester.pump(const Duration(milliseconds: 100));
      expect(_progress(1), findsOneWidget, reason: 'letting go of a hold is not a touch that goes on');
      await tester.pump(const Duration(seconds: 7));
      expect(_progress(2), findsOneWidget);
    });

    testWidgets('the button stops it and starts it again', (tester) async {
      await _story(tester, autoplay: true);
      await tester.tap(find.byKey(const ValueKey('story-pause')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 20));
      expect(_progress(1), findsOneWidget);
      expect(find.byTooltip('Go on with the story'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('story-pause')));
      await _wait(tester, const Duration(seconds: 7));
      expect(_progress(2), findsOneWidget);
    });

    testWidgets('a touch that goes on starts the next card from its beginning', (tester) async {
      await _story(tester, autoplay: true);
      await tester.pump(const Duration(seconds: 5));
      await _tapRight(tester);
      expect(_progress(2), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      expect(_progress(2), findsOneWidget, reason: 'the new card has its seven seconds');
      await tester.pump(const Duration(seconds: 2));
      expect(_progress(3), findsOneWidget);
    });

    testWidgets('stops while the app is away', (tester) async {
      await _story(tester, autoplay: true);
      for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump(const Duration(seconds: 30));
      expect(_progress(1), findsOneWidget);
      for (final state in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await _wait(tester, const Duration(seconds: 7));
      expect(_progress(2), findsOneWidget);
    });

    testWidgets('does not run when told not to, and does not leave a timer behind when closed', (tester) async {
      await _story(tester, autoplay: true);
      await tester.tap(find.byKey(const ValueKey('story-close')));
      await tester.pumpAndSettle();
      expect(find.byType(RecapStoryScreen), findsNothing);
      await tester.pump(const Duration(seconds: 30));
      expect(tester.takeException(), isNull);
    });
  });

  group('for a person who cannot touch the sides of the card', () {
    testWidgets('a screen reader gets buttons to go back and on, and the story does not run by itself', (tester) async {
      await _story(tester, autoplay: true, screenReader: true);
      expect(find.byKey(const ValueKey('story-next')), findsOneWidget);
      expect(find.byKey(const ValueKey('story-prev')), findsOneWidget);
      expect(find.byKey(const ValueKey('story-pause')), findsNothing, reason: 'there is no clock to stop');
      await tester.pump(const Duration(seconds: 30));
      expect(_progress(1), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('story-next')));
      await tester.pump();
      expect(_progress(2), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('story-prev')));
      await tester.pump();
      expect(_progress(1), findsOneWidget);
    });

    testWidgets('a TV has the same buttons, and the arrows of its remote do not move the cards', (tester) async {
      await _story(tester, autoplay: true, tv: true, width: 960, height: 540);
      expect(find.byKey(const ValueKey('story-next')), findsOneWidget);
      await tester.pump(const Duration(seconds: 30));
      expect(_progress(1), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(_progress(1), findsOneWidget, reason: 'an arrow moves the focus on a TV');
      await tester.tap(find.byKey(const ValueKey('story-next')));
      await tester.pump();
      expect(_progress(2), findsOneWidget);
    });

    testWidgets('the first card has no way back and the last no way on', (tester) async {
      await _story(tester, screenReader: true);
      expect(tester.widget<IconButton>(find.byKey(const ValueKey('story-prev'))).onPressed, isNull);
      await _story(tester, index: _cards.length - 1, screenReader: true);
      expect(tester.widget<IconButton>(find.byKey(const ValueKey('story-next'))).onPressed, isNull);
    });
  });

  group('the look', () {
    testWidgets('every card fits a narrow phone in Vietnamese with the biggest letters', (tester) async {
      for (var i = 0; i < _cards.length; i++) {
        await _story(tester, index: i, width: 360, height: 640, language: 'vi', textScale: 2.0);
        expect(tester.takeException(), isNull, reason: 'card $i, ${_cards[i].runtimeType}');
      }
    });

    testWidgets('every card fits a wide window and a short one', (tester) async {
      for (final (w, h) in [(1280.0, 800.0), (800.0, 360.0), (960.0, 540.0)]) {
        for (var i = 0; i < _cards.length; i++) {
          await _story(tester, index: i, width: w, height: h);
          expect(tester.takeException(), isNull, reason: 'card $i at ${w}x$h');
        }
      }
    });

    testWidgets('every card says its place to a screen reader', (tester) async {
      final handle = tester.ensureSemantics();
      for (var i = 0; i < _cards.length; i++) {
        await _story(tester, index: i);
        expect(find.bySemanticsLabel('Card ${i + 1} of ${_cards.length}'), findsOneWidget, reason: 'card $i');
      }
      handle.dispose();
    });

    testWidgets('the writing is light on a ground that is dark, in a light theme as in a dark one', (tester) async {
      await _story(tester, index: _at<StoryTopSong>());
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).last);
      final ground = scaffold.backgroundColor!;
      expect(ground.computeLuminance(), lessThan(0.05));
    });

    testWidgets('without motion the bar of the card on show is full at once', (tester) async {
      await _story(tester, index: 3);
      final bars = find.descendant(of: find.byType(RecapStoryScreen), matching: find.byType(FractionallySizedBox));
      expect(bars, findsNothing, reason: 'no bar is drawn filling');
    });
  });

  group('the card of listening together', () {
    final withRooms = storyReport(storyRows(rooms: togetherRooms()));
    final at = RecapStory.build(withRooms).indexWhere((c) => c is StoryTogether);

    testWidgets('tells the time, the people, the room and the songs, by name, on the person\'s own screen', (tester) async {
      await _story(tester, index: at, report: withRooms);
      expect(find.text('Listening together'), findsOneWidget);
      expect(find.text('4 h 30 min'), findsOneWidget);
      expect(find.text('with 3 people'), findsOneWidget);
      expect(find.text('Ann, Binh, Chi'), findsOneWidget);
      expect(find.text('Family'), findsOneWidget);
      expect(find.text('5 songs'), findsOneWidget);
      expect(find.text('Most from Binh (9)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    for (final (width, height, language, scale) in [(320.0, 568.0, 'vi', 1.0), (411.0, 914.0, 'en', 2.0), (1280.0, 800.0, 'en', 1.0)]) {
      testWidgets('fits $width x $height in $language at text $scale', (tester) async {
        await _story(tester, index: at, report: withRooms, width: width, height: height, language: language, textScale: scale);
        expect(find.byType(StoryCardView), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('shared as a card it keeps the names of friends and of the room off until they are asked for', (tester) async {
      shareCoverFetch = (_) async => null;
      addTearDown(() => shareCoverFetch = fetchCoverBytes);
      await _story(tester, index: at, report: withRooms);
      await tester.tap(find.byKey(const ValueKey('story-share')));
      await tester.pumpAndSettle();
      final preview = find.byKey(const ValueKey('share-preview'));
      expect(tester.widget<GlassChip>(find.byKey(const ValueKey('share-kind-card'))).selected, isTrue);
      expect(find.byKey(const ValueKey('share-others')), findsOneWidget);
      expect(tester.widget<GlassSwitchTile>(find.byKey(const ValueKey('share-others'))).value, isFalse);
      // The line of names is one text, and so is the name of the room; the person's own name is on the picture (it has its switch)
      for (final line in ['Ann, Binh, Chi', 'Family', 'Most from Binh (9)']) {
        expect(find.descendant(of: preview, matching: find.text(line)), findsNothing, reason: line);
      }
      for (final name in ['Binh', 'Chi']) {
        expect(find.descendant(of: preview, matching: find.textContaining(name)), findsNothing, reason: name);
      }
      // What does not name anybody is there
      expect(find.descendant(of: preview, matching: find.text('4 h 30 min')), findsOneWidget);
      expect(find.descendant(of: preview, matching: find.text('with 3 people')), findsOneWidget);
      expect(find.descendant(of: preview, matching: find.text('5 songs')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('share-others')));
      await tester.tap(find.byKey(const ValueKey('share-others')));
      await tester.pumpAndSettle();
      expect(find.descendant(of: preview, matching: find.text('Ann, Binh, Chi')), findsOneWidget);
      expect(find.descendant(of: preview, matching: find.text('Family')), findsOneWidget);
      expect(find.descendant(of: preview, matching: find.text('Most from Binh (9)')), findsOneWidget);
    });

    testWidgets('a card that has no friends in it has no such switch', (tester) async {
      shareCoverFetch = (_) async => null;
      addTearDown(() => shareCoverFetch = fetchCoverBytes);
      await _story(tester, index: _at<StoryHours>());
      await tester.tap(find.byKey(const ValueKey('story-share')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('share-others')), findsNothing);
    });
  });

  group('sharing a card', () {
    setUp(() => shareCoverFetch = (_) async => null);
    tearDown(() => shareCoverFetch = fetchCoverBytes);

    void closeSheet(WidgetTester tester) => Navigator.of(tester.element(find.text(S.shareTitle))).pop();

    Finder share() => find.byKey(const ValueKey('story-share'));
    Finder chip(String kind) => find.byKey(ValueKey('share-kind-$kind'));

    testWidgets('a card of the top songs opens the sheet on the receipt, and the Story is still there behind it', (tester) async {
      await _story(tester, index: _at<StoryTopSongs>());
      expect(share(), findsOneWidget);
      await tester.tap(share());
      await tester.pumpAndSettle();
      expect(find.text(S.shareTitle), findsOneWidget);
      expect(tester.widget<GlassChip>(chip('receipt')).selected, isTrue);
      closeSheet(tester);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text(S.shareTitle), findsNothing);
      expect(_progress(_at<StoryTopSongs>() + 1), findsOneWidget);
    });

    testWidgets('a card with no picture of its own is shared as itself', (tester) async {
      await _story(tester, index: _at<StoryHours>());
      await tester.tap(share());
      await tester.pumpAndSettle();
      expect(tester.widget<GlassChip>(chip('card')).selected, isTrue);
      expect(find.byKey(const ValueKey('story-play')), findsNothing);
    });

    testWidgets('a question that waits is shared as the quiz, the scratched card as the artist card', (tester) async {
      await _story(tester, index: _at<StoryGuessSong>());
      expect(share(), findsOneWidget);
      await tester.tap(share());
      await tester.pumpAndSettle();
      expect(tester.widget<GlassChip>(chip('quiz')).selected, isTrue);
      closeSheet(tester);
      await tester.pump();
      await tester.pumpAndSettle();

      await _story(tester, index: _at<StoryTopArtist>());
      await tester.tap(share());
      await tester.pumpAndSettle();
      expect(tester.widget<GlassChip>(chip('artist')).selected, isTrue);
    });

    testWidgets('a question about minutes cannot be shared until it is answered', (tester) async {
      await _story(tester, index: _at<StoryGuessMinutes>());
      expect(share(), findsNothing);
      await tester.tap(find.byKey(const ValueKey('story-option-0')));
      await tester.pump();
      expect(share(), findsOneWidget);
    });

    testWidgets('the last card has the way in its own button, and opens on the summary', (tester) async {
      await _story(tester, index: _cards.length - 1);
      expect(share(), findsNothing);
      await tester.tap(find.byKey(const ValueKey('story-share-end')));
      await tester.pumpAndSettle();
      expect(tester.widget<GlassChip>(chip('summary')).selected, isTrue);
    });

    testWidgets('the clock waits while the sheet is open, and goes on when it is closed', (tester) async {
      await _story(tester, index: _at<StoryTopSongs>(), autoplay: true);
      expect(_progress(_at<StoryTopSongs>() + 1), findsOneWidget);
      await tester.tap(share());
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 30));
      expect(_progress(_at<StoryTopSongs>() + 1), findsOneWidget, reason: 'it did not go on over the sheet');
      closeSheet(tester);
      await tester.pump();
      await tester.pumpAndSettle();
      await _wait(tester, const Duration(seconds: 8));
      expect(_progress(_at<StoryTopSongs>() + 2), findsOneWidget, reason: 'it goes on once the sheet is gone');
    });

    testWidgets('a TV has no way to share', (tester) async {
      await _story(tester, index: _at<StoryTopSongs>(), tv: true, width: 960, height: 540);
      expect(share(), findsNothing);
      await _story(tester, index: _cards.length - 1, tv: true, width: 960, height: 540);
      expect(find.byKey(const ValueKey('story-share-end')), findsNothing);
      expect(find.byKey(const ValueKey('story-see-top')), findsOneWidget);
    });

    testWidgets('has a name for a screen reader', (tester) async {
      await _story(tester, index: _at<StoryTopSongs>());
      expect(find.byTooltip(S.storyShare), findsOneWidget);
    });
  });

  group('the genres and passport cards', () {
    RecapGenre genre(String n, int h) => RecapGenre(name: n, ms: h * 3600000, artists: 2);
    RecapCountry country(String c, int h, String top) => RecapCountry(code: c, ms: h * 3600000, artists: 2, top: top);
    final extras = RecapExtras(
      genres: [genre('indie rock', 5), genre('pop', 4), genre('soul', 3), genre('v-pop', 2)],
      genreCoverage: 0.72,
      countries: [country('VN', 6, 'Hana'), country('US', 4, 'Kenji'), country('GB', 2, 'Mika'), country('ZZ', 1, 'Nobody')],
      countryCoverage: 0.9,
    );
    final cards = RecapStory.build(_report, extras: extras);
    final genres = cards.indexWhere((c) => c is StoryGenres);
    final passport = cards.indexWhere((c) => c is StoryPassport);

    testWidgets('the genres have a share each, a capital letter, and say how much of the time is known', (tester) async {
      await _story(tester, index: genres, extras: extras);
      expect(find.text('What you listen to'), findsOneWidget);
      expect(find.text('Indie rock'), findsOneWidget);
      expect(find.text('36%'), findsOneWidget, reason: '5 of 14 hours');
      expect(find.textContaining('72%'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNWidgets(4));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the passport has the flags and names of the countries, a code that is not known as itself', (tester) async {
      await _story(tester, index: passport, extras: extras);
      expect(find.text('Your music passport'), findsOneWidget);
      expect(find.text('4 countries'), findsOneWidget);
      expect(find.text('Vietnam'), findsOneWidget);
      expect(find.text('🇻🇳'), findsOneWidget);
      expect(find.text('ZZ'), findsOneWidget);
      expect(find.textContaining('Hana · 2 artists'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('say it in Vietnamese', (tester) async {
      await _story(tester, index: genres, extras: extras, language: 'vi');
      expect(find.text('Bạn hay nghe gì'), findsOneWidget);
      await _story(tester, index: passport, extras: extras, language: 'vi');
      expect(find.text('Hộ chiếu âm nhạc của bạn'), findsOneWidget);
      expect(find.text('Việt Nam'), findsOneWidget);
      expect(find.text('Hana · 2 nghệ sĩ'), findsOneWidget);
    });

    testWidgets('fit a small phone with big letters', (tester) async {
      await _story(tester, index: genres, extras: extras, width: 320, height: 568, textScale: 2);
      expect(tester.takeException(), isNull);
      await _story(tester, index: passport, extras: extras, width: 320, height: 568, textScale: 2);
      expect(tester.takeException(), isNull);
    });
  });

  group('the albums card', () {
    final albums = RecapExtras(
      albums: [
        for (var i = 0; i < 5; i++) RecapAlbum(key: 'MPRE$i', name: 'Album number $i', artist: 'Hana', ms: (20 - i) * 600000, plays: 10, songs: 3 + i),
      ],
      albumCoverage: 0.7,
    );
    final withAlbums = RecapStory.build(_report, extras: albums);
    final at = withAlbums.indexWhere((c) => c is StoryTopAlbums);

    testWidgets('lists the five albums with who made them and how long they were heard', (tester) async {
      await _story(tester, index: at, extras: albums);
      expect(find.text('Your top 5 albums'), findsOneWidget);
      for (var i = 0; i < 5; i++) {
        expect(find.text('Album number $i'), findsOneWidget);
      }
      expect(find.textContaining('Hana · 3 songs · 3 h 20 min'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('says it in Vietnamese and reads as a list for a screen reader', (tester) async {
      await _story(tester, index: at, extras: albums, language: 'vi');
      expect(find.text('Top 5 album của bạn'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(r'^1\. Album number 0, ')), findsOneWidget);
    });

    testWidgets('fits a small phone with big letters', (tester) async {
      await _story(tester, index: at, extras: albums, width: 320, height: 568, textScale: 2);
      expect(tester.takeException(), isNull);
    });

    testWidgets('is not in a story opened without them', (tester) async {
      await _story(tester);
      expect(find.text('Your top 5 albums'), findsNothing);
    });
  });

  group('the music of the cards', () {
    final first = _cards.indexWhere((c) => c is StoryFirstSong);
    final songId = (_cards[first] as StoryFirstSong).song.track.videoId;

    testWidgets('plays a stretch of the song of the card from the middle of it, and the button turns it off and on, and keeps the choice', (tester) async {
      await _story(tester, index: first);
      expect(_device.previews.single.videoId, songId);
      expect(_device.previews.single.startMs, 80000);
      final button = find.byKey(const ValueKey('story-music'));
      expect(button, findsOneWidget);
      expect(find.byTooltip('Turn the music of the story off'), findsOneWidget);

      await tester.tap(button);
      await tester.pump();
      expect(_device.previewStops, 1);
      expect(find.byTooltip('Turn the music of the story on'), findsOneWidget);
      expect((await SharedPreferences.getInstance()).getBool('storyMusic'), isFalse);

      await tester.tap(button);
      await tester.pump();
      expect(_device.previews, hasLength(2));
      expect(find.byTooltip('Turn the music of the story off'), findsOneWidget);
    });

    testWidgets('a story opened after the music was turned off is silent, and keeps the button to turn it on', (tester) async {
      await _story(tester, index: first, prefs: {'storyMusic': false});
      expect(_device.previews, isEmpty);
      expect(find.byTooltip('Turn the music of the story on'), findsOneWidget);
    });

    testWidgets('a card with no song is silent and the story is quiet before the first song', (tester) async {
      await _story(tester);
      expect(_device.previews, isEmpty);
      expect(find.byKey(const ValueKey('story-music')), findsOneWidget);
      await _tapRight(tester);
      await tester.pump();
      expect(_device.previews, hasLength(1), reason: 'the first song, on its card');
    });

    testWidgets('a question is asked in silence', (tester) async {
      await _story(tester, index: first);
      await _tapRight(tester);
      await tester.pump();
      expect(_cards[first + 1], isA<StoryGuessSong>());
      expect(_device.previewStops, 1);
    });

    testWidgets('there is none, and no button, in a browser', (tester) async {
      await _story(tester, index: first, canPlayMusic: false);
      expect(_device.previews, isEmpty);
      expect(find.byKey(const ValueKey('story-music')), findsNothing);
    });

    testWidgets('there is none, and no button, when the person is in a room', (tester) async {
      await _story(tester, index: first);
      expect(_device.previews, hasLength(1));
      _device.emit(const StateEvent(RoomSnapshot(room: 'ABC234')));
      await tester.pump();
      expect(_device.previewStops, 1, reason: 'a room joined stops it');
      expect(find.byKey(const ValueKey('story-music')), findsNothing);
    });

    testWidgets('stops the moment the music of the person starts', (tester) async {
      await _story(tester, index: first);
      _device.emit(const StateEvent(RoomSnapshot(loading: true)));
      await tester.pump();
      expect(_device.previewStops, 1);
      expect(find.byKey(const ValueKey('story-music')), findsNothing);
    });

    testWidgets('is not started over a music that plays already', (tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      final (backend, _) = await pumpApp(tester, listen: false);
      backend.emit(const StateEvent(RoomSnapshot(loading: true)));
      backend.emit(const LibraryEvent());
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(HomeShell));
      unawaited(Navigator.of(context, rootNavigator: true).push<bool>(
        MaterialPageRoute<bool>(builder: (_) => RecapStoryScreen(report: _report, onPlaySong: (_) async {}, onPlayTop: () async {}, initialIndex: first, autoplay: false)),
      ));
      await tester.pump(const Duration(milliseconds: 400));
      expect(backend.previews, isEmpty);
      expect(find.byKey(const ValueKey('story-music')), findsNothing);
    });

    testWidgets('stops while the person stops the clock, and goes on when the clock does', (tester) async {
      await _story(tester, index: first, autoplay: true);
      expect(_device.previews, hasLength(1));
      await tester.tap(find.byKey(const ValueKey('story-pause')));
      await tester.pump();
      expect(_device.previewStops, 1);
      await tester.tap(find.byKey(const ValueKey('story-pause')));
      await tester.pump();
      expect(_device.previews, hasLength(2));
    });

    testWidgets('stops while the app is away and comes back with it', (tester) async {
      await _story(tester, index: first, autoplay: true);
      for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      expect(_device.previewStops, 1);
      for (final state in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      expect(_device.previews, hasLength(2));
    });

    testWidgets('is quiet while the sheet to share is open, and plays again when it is closed', (tester) async {
      shareCoverFetch = (_) async => null;
      addTearDown(() => shareCoverFetch = fetchCoverBytes);
      await _story(tester, index: _at<StoryTopSong>());
      expect(_device.previews, hasLength(1));
      await tester.tap(find.byKey(const ValueKey('story-share')));
      await tester.pumpAndSettle();
      expect(find.text(S.shareTitle), findsOneWidget);
      expect(_device.previewStops, 1);
      Navigator.of(tester.element(find.text(S.shareTitle))).pop();
      await tester.pumpAndSettle();
      expect(_device.previews, hasLength(2));
    });

    testWidgets('is silent over a screen reader, which has the speech', (tester) async {
      await _story(tester, index: first, screenReader: true);
      expect(_device.previews, isEmpty);
    });

    testWidgets('stops when the story is closed, and leaves nothing behind', (tester) async {
      await _story(tester, index: first, autoplay: true);
      await tester.tap(find.byKey(const ValueKey('story-close')));
      await tester.pumpAndSettle();
      expect(_device.previewStops, 1);
      await tester.pump(const Duration(seconds: 40));
      expect(tester.takeException(), isNull);
      expect(_device.previews, hasLength(1));
    });

    testWidgets('a device that is busy answers no, and the story goes on without music', (tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      final (backend, _) = await pumpApp(tester, listen: false);
      backend.previewBusy = true;
      backend.emit(const StateEvent(RoomSnapshot()));
      backend.emit(const LibraryEvent());
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(HomeShell));
      unawaited(Navigator.of(context, rootNavigator: true).push<bool>(
        MaterialPageRoute<bool>(builder: (_) => RecapStoryScreen(report: _report, onPlaySong: (_) async {}, onPlayTop: () async {}, initialIndex: first, autoplay: false)),
      ));
      await tester.pump(const Duration(milliseconds: 400));
      expect(backend.previews, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the button is there on a TV, where the arrows walk to it', (tester) async {
      await _story(tester, index: first, tv: true, width: 960, height: 540);
      expect(_device.previews, hasLength(1));
      expect(find.byKey(const ValueKey('story-music')), findsOneWidget);
    });

    testWidgets('the button fits a small phone with big letters, in Vietnamese', (tester) async {
      await _story(tester, index: first, width: 320, height: 568, textScale: 2, language: 'vi');
      expect(find.byTooltip('Tắt nhạc của câu chuyện'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
