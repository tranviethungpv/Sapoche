import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/app_settings.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/calm.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/music_models.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/ui/now_playing_page.dart';
import 'package:sapoche/ui/player/apple_music_player.dart';
import 'package:sapoche/ui/player/centred_player.dart';
import 'package:sapoche/ui/player/comments_view.dart';
import 'package:sapoche/ui/player/landscape_player.dart';
import 'package:sapoche/ui/player/lyrics_view.dart';
import 'package:sapoche/ui/player/parts.dart';
import 'package:sapoche/ui/player/up_next_view.dart';
import 'package:sapoche/ui/player_sheet.dart';
import 'package:sapoche/ui/widgets/motion.dart' show Waits;
import 'package:sapoche/ui/widgets/playback_bar.dart';
import 'package:sapoche/ui/widgets/player_bar.dart';
import 'package:sapoche/ui/widgets/transport.dart' show PlayPauseButton;
import 'package:sapoche/ui/widgets/volume_bar.dart';

import 'fake_backend.dart';
import 'landscape_test.dart' show inside, resize;
import 'pump_app.dart';
import 'shots/shot_data.dart' show shotComments;

/// The windows the full cover is drawn in: phones upright and on their side, small windows, tablets, computers.
const windows = [
  (390.0, 844.0),
  (360.0, 640.0),
  (320.0, 568.0),
  (844.0, 390.0),
  (640.0, 360.0),
  (540.0, 360.0),
  (800.0, 1280.0),
  (820.0, 640.0),
  (1180.0, 820.0),
  (1280.0, 800.0),
  (1440.0, 900.0),
  (1920.0, 1080.0),
];

const _lyrics = Lyrics(
  lines: [
    LyricLine(0, 'line one'),
    LyricLine(3000, 'line two'),
    LyricLine(9000, 'line three'),
    LyricLine(14000, 'line four'),
    LyricLine(20000, 'line five'),
  ],
);

/// Opens the full cover on the first song of a room, in a window of [size].
Future<FakeBackend> openFull(
  WidgetTester tester,
  (double, double) size, {
  Map<String, Object> prefs = const {},
  bool solo = false,
  bool opened = true,
}) async {
  final (backend, _) = await pumpApp(
    tester,
    prefs: {'player_style': PlayerStyle.appleMusic.name, ...prefs},
    commentsTransport: shotComments,
  );
  AppLog.attach(backend.note);
  addTearDown(() => AppLog.attach((_, {tag = '', level}) async {}));
  backend.lyricsResult = _lyrics;
  backend.emit(StateEvent(sampleRoom(solo: solo)));
  backend.emit(
    const PositionEvent(
      PlayerPosition(
        playing: true,
        positionMs: 4000,
        durationMs: 200000,
        audioFormat: AudioFormat(codec: 'Opus', kbps: 131, hz: 48000),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 500));
  if (opened) {
    await tapMiniPlayer(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
  }
  await resize(tester, size.$1, size.$2);
  await tester.pump(const Duration(milliseconds: 600));
  return backend;
}

/// What is in the player: the pages under it have buttons of their own.
Finder inPlayer(Finder finder) =>
    find.descendant(of: find.byType(NowPlayingPage), matching: finder);

/// What a finger can touch in the player.
Finder within(Finder finder) => inPlayer(finder).hitTestable();

Future<void> show(WidgetTester tester, NowPlayingPanel panel) async {
  PlayerSheetScope.of(
        tester.element(find.byType(NowPlayingPage)),
      ).panel.value =
      panel;
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

Future<void> openMore(WidgetTester tester) async {
  await tester.tap(within(find.byType(PlayerMoreButton)).first);
  await tester.pumpAndSettle();
}

void setTimer(FakeBackend backend, [Duration left = const Duration(minutes: 12, seconds: 34)]) =>
    backend.emit(
      SleepEvent(
        SleepState(mode: SleepMode.time, endsAt: DateTime.now().add(left)),
      ),
    );

final chip = find.byKey(const ValueKey('sleep-chip'));
final hint = find.byKey(const ValueKey('player-menu-hint'));

void main() {
  group('everything is two touches away at the most', () {
    for (final size in windows) {
      testWidgets('${size.$1}x${size.$2}', (tester) async {
        await openFull(tester, size);
        expect(tester.takeException(), isNull);
        // One touch
        for (final label in [S.lyrics, S.upNext]) {
          final button = within(find.byTooltip(label));
          expect(button, findsOneWidget, reason: label);
          final box = tester.getSize(button);
          expect(box.width, greaterThanOrEqualTo(44), reason: label);
          expect(box.height, greaterThanOrEqualTo(44), reason: label);
        }
        for (final kind in [PlayPauseButton, ModeToggle]) {
          expect(within(find.byType(kind)), findsWidgets, reason: '$kind');
        }
        // Two: the "…", then the line, which is among the first
        await openMore(tester);
        expect(tester.takeException(), isNull);
        for (final label in [S.sleepTimer, S.comments]) {
          expect(find.text(label).hitTestable(), findsOneWidget, reason: '$label is in view as the menu opens');
        }
        await tester.tap(find.text(S.sleepTimer).hitTestable());
        await tester.pumpAndSettle();
        expect(find.text(S.sleepSongEnd), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await openMore(tester);
        await tester.tap(find.text(S.comments).hitTestable());
        await tester.pumpAndSettle();
        expect(within(find.byType(CommentsView)), findsOneWidget);
        expect(within(find.byKey(const ValueKey('comments-close'))), findsOneWidget);
        expect(tester.takeException(), isNull);
        // Shuffle and repeat: by the play button, or in the queue
        await show(tester, NowPlayingPanel.upNext);
        expect(within(find.byTooltip(S.shuffle)), findsWidgets);
        expect(within(find.byTooltip(S.repeatOff)), findsWidgets);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('the sleep timer', () {
    for (final size in windows) {
      testWidgets('${size.$1}x${size.$2}: while it runs what is left is always in view, and a touch opens its sheet', (
        tester,
      ) async {
        final backend = await openFull(tester, size);
        expect(chip, findsNothing);
        setTimer(backend);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        for (final panel in NowPlayingPanel.values) {
          await show(tester, panel);
          expect(tester.takeException(), isNull, reason: '$panel');
          expect(within(chip), findsOneWidget, reason: '$panel');
          final box = tester.getSize(within(chip));
          expect(box.height, greaterThanOrEqualTo(44), reason: '$panel');
          expect(find.descendant(of: chip, matching: find.textContaining('12:3')), findsOneWidget);
        }
        await show(tester, NowPlayingPanel.cover);
        // The test font is twice as wide as a real one: "Turn off" does not fit beside the time on the narrowest
        if (size.$1 < 390) return;
        await tester.tap(within(chip));
        await tester.pumpAndSettle();
        expect(find.text(S.sleepSongEnd), findsOneWidget);
      });
    }

    testWidgets('a screen reader is told what is left, and can open the sheet', (tester) async {
      final semantics = tester.ensureSemantics();
      final backend = await openFull(tester, windows.first);
      setTimer(backend, const Duration(minutes: 30));
      await tester.pump();
      await tester.pump();
      final label = S.sleepChip(S.sleepLeftLine(const Duration(minutes: 30)));
      expect(
        tester.getSemantics(find.bySemanticsLabel(label)),
        isSemantics(label: label, isButton: true, hasTapAction: true),
      );
      semantics.dispose();
    });

    testWidgets('it leaves with the timer, and says when the music stops after the song', (tester) async {
      final backend = await openFull(tester, windows.first);
      backend.emit(const SleepEvent(SleepState(mode: SleepMode.song)));
      await tester.pump();
      await tester.pump();
      expect(find.descendant(of: chip, matching: find.text(S.sleepSongEnd)), findsOneWidget);
      backend.emit(const SleepEvent(SleepState()));
      await tester.pump();
      await tester.pump();
      expect(chip, findsNothing);
    });

    testWidgets('the menu says how it stands', (tester) async {
      final backend = await openFull(tester, windows.first);
      setTimer(backend, const Duration(minutes: 30));
      await tester.pump();
      await tester.pump();
      await openMore(tester);
      expect(find.text(S.sleepLeftLine(const Duration(minutes: 30))), findsOneWidget);
    });
  });

  group('the comments', () {
    testWidgets('on the side of a phone the row over them names them and closes them', (tester) async {
      await openFull(tester, (844, 390));
      await show(tester, NowPlayingPanel.comments);
      expect(within(find.text(S.comments)), findsOneWidget);
      await tester.tap(within(find.byKey(const ValueKey('comments-close'))));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(find.byType(CommentsView), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('have a head of their own and a button that goes back to the cover', (tester) async {
      final semantics = tester.ensureSemantics();
      await openFull(tester, windows.first);
      await openMore(tester);
      await tester.tap(find.text(S.comments).hitTestable());
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(CommentsPanel), matching: find.textContaining(S.comments)),
        findsOneWidget,
        reason: 'named once',
      );
      final close = within(find.byKey(const ValueKey('comments-close')));
      expect(tester.getSize(close).height, greaterThanOrEqualTo(44));
      await tester.tap(close);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(find.byType(CommentsPanel), findsNothing);
      expect(
        PlayerSheetScope.of(tester.element(find.byType(NowPlayingPage))).position.value,
        1,
        reason: 'the player stays',
      );
      semantics.dispose();
    });

    testWidgets('from the bar of a big window they open the player on them', (tester) async {
      await openFull(tester, (1280, 800), opened: false);
      await tester.tap(
        find.descendant(of: find.byType(PlayerBar), matching: find.byType(PlayerMoreButton)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.comments).hitTestable());
      await tester.pumpAndSettle();
      expect(within(find.byType(CommentsPanel)), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('the note of where they are now', () {
    const unseen = {AppSettings.playerMenuHintKey: false};

    for (final size in [windows.first, (844.0, 390.0), (1280.0, 800.0)]) {
      testWidgets('shows once over the full cover, inside the window, and says so in the diary: ${size.$1}x${size.$2}', (
        tester,
      ) async {
        final backend = await openFull(tester, size, prefs: unseen);
        await tester.pump(Waits.beat);
        await tester.pump(const Duration(milliseconds: 500));
        expect(hint, findsOneWidget);
        expect(find.text(S.playerMenuHint), findsOneWidget);
        inside(tester, size.$1, size.$2, hint);
        expect(backend.notes.where((n) => n == 'player menu hint: shown'), hasLength(1));
        // A touch puts it away and still does what it does
        await tester.tap(within(find.byTooltip(S.lyrics)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(hint, findsNothing);
        expect(find.byType(LyricsView), findsOneWidget);
        await show(tester, NowPlayingPanel.cover);
        await tester.pump(Waits.beat);
        await tester.pump(const Duration(milliseconds: 500));
        expect(hint, findsNothing, reason: 'once');
      });
    }

    testWidgets('goes by itself', (tester) async {
      await openFull(tester, windows.first, prefs: unseen);
      await tester.pump(Waits.beat);
      await tester.pump(const Duration(milliseconds: 500));
      expect(hint, findsOneWidget);
      await tester.pump(Waits.offer);
      await tester.pump();
      expect(hint, findsNothing);
    });

    testWidgets('is not for the players that keep their buttons', (tester) async {
      final backend = await openFull(
        tester,
        windows.first,
        prefs: {...unseen, 'player_style': PlayerStyle.classic.name},
      );
      await tester.pump(Waits.beat);
      await tester.pump(const Duration(milliseconds: 500));
      expect(hint, findsNothing);
      expect(backend.notes, isNot(contains('player menu hint: shown')));
    });
  });

  group('the lyrics', () {
    /// How blurred each line is, by its words.
    Map<String, bool> blurred(WidgetTester tester) => {
      for (final e in inPlayer(
        find.descendant(of: find.byType(LyricsView), matching: find.byType(ImageFiltered)),
      ).evaluate())
        tester
                .widget<Text>(
                  find.descendant(of: find.byWidget(e.widget), matching: find.byType(Text)).first,
                )
                .data!:
            (e.widget as ImageFiltered).enabled,
    };

    testWidgets('are the more blurred the further they are from the one sung, and all sharp in a hand', (tester) async {
      await openFull(tester, windows.first);
      await show(tester, NowPlayingPanel.lyrics);
      await tester.pump(const Duration(milliseconds: 600));
      expect(blurred(tester), {
        'line one': true,
        'line two': false,
        'line three': true,
        'line four': true,
        'line five': true,
      });
      await tester.drag(find.byType(LyricsView), const Offset(0, -30));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(blurred(tester).values, everyElement(isFalse));
      expect(tester.takeException(), isNull);
    });

    for (final level in [EffectsLevel.light, EffectsLevel.minimal]) {
      testWidgets('are not blurred at the ${level.name} effects', (tester) async {
        await openFull(tester, windows.first);
        Calm.chosen = level;
        await show(tester, NowPlayingPanel.lyrics);
        await tester.pump(const Duration(milliseconds: 600));
        expect(blurred(tester).values, everyElement(isFalse));
      });
    }

    testWidgets('are not blurred in the classic player', (tester) async {
      await openFull(tester, windows.first, prefs: {'player_style': PlayerStyle.classic.name});
      await show(tester, NowPlayingPanel.lyrics);
      expect(blurred(tester), isEmpty);
    });
  });

  group('a big window has one column in the middle', () {
    test('where it fits', () {
      for (final (size, fits) in [
        (const Size(1180, 820), true),
        (const Size(1024, 768), true),
        (const Size(1440, 900), true),
        (const Size(844, 390), false),
        (const Size(820, 1180), false),
        (const Size(700, 600), false),
      ]) {
        expect(CentredFrame.fits(size, EdgeInsets.zero), fits, reason: '$size');
      }
    });

    test('a panel moves the column to the left as it is, and stands clear of it', () {
      for (final size in [
        const Size(800, 600),
        const Size(1024, 768),
        const Size(1180, 820),
        const Size(1440, 900),
        const Size(1920, 1080),
        const Size(2560, 1300),
      ]) {
        for (final volume in [false, true]) {
          CentredFrame at(bool open) => CentredFrame.of(
            size,
            EdgeInsets.zero,
            open: open,
            video: false,
            volume: volume,
            ratio: 2,
          );
          final shut = at(false), open = at(true);
          expect(open.column.width, closeTo(shut.column.width, 1e-6), reason: '$size');
          expect(open.column.height, closeTo(shut.column.height, 1e-6), reason: '$size');
          expect(open.art, shut.art, reason: '$size');
          expect(open.column.top, 0, reason: '$size: up to the window\'s top');
          expect(shut.column.center.dx, closeTo(size.width / 2, 1), reason: '$size');
          expect(open.column.left, lessThan(shut.column.left), reason: '$size');
          expect(open.column.right, lessThan(open.panel.left), reason: '$size');
          expect(open.panel.width, greaterThanOrEqualTo(300), reason: '$size');
          expect(open.panel.right, lessThanOrEqualTo(size.width - 30), reason: '$size');
          expect(open.art.height, greaterThanOrEqualTo(180), reason: '$size');
        }
      }
    });

    test('the cover is the largest thing there, as on an iPad', () {
      double cover(Size size, EdgeInsets padding) => CentredFrame.of(
        size,
        padding,
        open: false,
        video: false,
        volume: true,
        ratio: 2,
      ).art.width;
      // Apple Music on the 11 inch iPad: 465 of 1210 (docs/systems/ui-apple.md)
      expect(cover(const Size(1210, 834), EdgeInsets.zero), greaterThan(465));
      // A 16:10 Android tablet, lower and with a taskbar
      expect(
        cover(const Size(1205, 753), const EdgeInsets.only(top: 24, bottom: 48)),
        greaterThan(365),
      );
    });

    testWidgets('the song stands over the melted foot of the cover, the controls under it, drawn at their own size', (tester) async {
      for (final size in [(1210.0, 834.0), (1205.0, 705.0), (1440.0, 900.0)]) {
        await openFull(tester, size);
        Rect of(Type type) => tester.getRect(find.descendant(of: find.byType(CentredPlayer), matching: find.byType(type)).first);
        final cover = of(CoverSlot);
        for (final type in [PlayerTitleRow, PlaybackBar, TransportRow, VolumeBar]) {
          expect(of(type).width, inInclusiveRange(math.min(340.0, cover.width), math.max(341.0, cover.width)), reason: '$type at $size');
          expect(of(type).center.dx, closeTo(cover.center.dx, 1), reason: '$type at $size');
        }
        expect(of(TransportRow).height, closeTo(56, 1), reason: '$size: not shrunk to fit');
        expect(cover.top, 0, reason: '$size');
        expect(of(PlayerTitleRow).top, inInclusiveRange(cover.top + cover.height * 0.8, cover.bottom), reason: '$size');
        expect(of(PlaybackBar).top, greaterThan(cover.top + cover.height * 0.97), reason: '$size: the bar is not on the picture, gone by nine tenths');
        // The quality of the sound, or the running line of the lyrics, is all that stands between
        expect(of(VolumeBar).bottom - cover.bottom, lessThan(280), reason: '$size');
        // Small to look at, a finger's width to touch
        final buttons = find.descendant(of: find.byType(TransportRow), matching: find.byType(IconButton));
        expect(buttons, findsAtLeastNWidgets(4), reason: '$size');
        for (final button in buttons.evaluate()) {
          expect(button.size!.shortestSide, greaterThanOrEqualTo(48), reason: '${button.widget} at $size');
        }
        // The quality of the sound is between the times where there is the height, else in the row of the output
        final quality = of(PlayerQuality);
        if (size.$2 > 780) {
          expect(quality.center.dx, closeTo(cover.center.dx, 10), reason: '$size');
        } else {
          expect(quality.right, lessThan(cover.left), reason: '$size');
          expect(quality.center.dy, closeTo(tester.getRect(within(find.byTooltip(S.lyrics)).last).center.dy, 2), reason: '$size');
        }
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('the words of the song are large where the panel is wide', (tester) async {
      for (final (size, large) in [((1210.0, 834.0), 34.0), ((800.0, 600.0), 28.0)]) {
        await openFull(tester, size);
        await show(tester, NowPlayingPanel.lyrics);
        final line = tester.widget<Text>(find.descendant(of: find.byType(LyricsView), matching: find.byType(Text)).first);
        expect(line.style?.fontSize, large, reason: '$size');
      }
    });

    testWidgets('on a tablet and a computer, not on a phone', (tester) async {
      final backend = await openFull(tester, (1290, 810));
      expect(find.byType(CentredPlayer), findsOneWidget);
      expect(backend.notes, contains('player landscape: tier=centred look=full 1290x810 side=none'));
      final cover = tester.getRect(find.byType(CoverSlot));
      await show(tester, NowPlayingPanel.lyrics);
      expect(tester.getRect(find.byType(CoverSlot)).size, cover.size);
      expect(tester.getRect(find.byType(CoverSlot)).right, lessThan(tester.getRect(find.byType(LyricsView)).left));
      // The same button closes it
      await tester.tap(within(find.byTooltip(S.lyrics)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      expect(tester.getRect(find.byType(CoverSlot)), cover);
      await resize(tester, 844, 390);
      expect(find.byType(CentredPlayer), findsNothing);
      expect(find.byType(LandscapePlayer), findsOneWidget);
    });

    testWidgets('a tablet held up has the cover across all of it, with shuffle and repeat by the play button', (tester) async {
      for (final size in [(800.0, 1280.0), (1024.0, 1366.0)]) {
        await openFull(tester, size);
        expect(find.byType(AppleMusicPlayer), findsOneWidget);
        final cover = tester.getRect(find.byType(CoverSlot));
        expect(cover.topLeft, Offset.zero, reason: '$size');
        expect(cover.width, size.$1, reason: '$size: no edge of it inside the window');
        final song = tester.getRect(find.descendant(of: find.byType(AppleMusicPlayer), matching: find.byType(PlayerTitleRow)));
        expect(song.width, lessThan(560), reason: '$size');
        expect(song.top, lessThan(cover.bottom), reason: '$size: over the melted foot');
        final bar = tester.getRect(find.descendant(of: find.byType(AppleMusicPlayer), matching: find.byType(PlaybackBar)));
        expect(song.left, closeTo(bar.left, 1), reason: '$size');
        expect(within(find.byTooltip(S.shuffle)), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  });

  testWidgets('the queue has one head: its name, then the pills with icons alone, at every size', (tester) async {
    for (final size in [windows.first, (844.0, 390.0), (1280.0, 800.0)]) {
      await openFull(tester, size);
      await show(tester, NowPlayingPanel.upNext);
      final list = find.byType(UpNextView);
      final shuffle = find.descendant(of: list, matching: find.byTooltip(S.shuffle));
      expect(shuffle, findsOneWidget, reason: '$size');
      expect(find.descendant(of: list, matching: find.text(S.shuffle)), findsNothing, reason: '$size');
      expect(find.descendant(of: list, matching: find.byIcon(CupertinoIcons.shuffle)), findsOneWidget);
      final title = find.descendant(of: list, matching: find.text(S.upNext));
      if (size != windows.first) {
        // Upright it names the songs to come, under the pills: the song playing is above them
        expect(title, findsOneWidget);
        expect(tester.getRect(title.first).bottom, lessThanOrEqualTo(tester.getRect(shuffle).top + 1));
      }
      expect(tester.takeException(), isNull);
    }
  });
}
