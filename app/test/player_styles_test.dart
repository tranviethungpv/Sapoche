import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:sapoche/ui/widgets/fade_mask.dart';
import 'package:sapoche/ui/widgets/glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/ui/player/player_motion.dart' show PanelHides;
import 'package:sapoche/data/app_settings.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/music_models.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/theme/palette.dart';
import 'package:sapoche/theme/theme.dart';
import 'package:sapoche/ui/now_playing_page.dart';
import 'package:sapoche/ui/player/apple_music_player.dart';
import 'package:sapoche/ui/player/player_stage.dart';
import 'package:sapoche/ui/player/comments_view.dart';
import 'package:sapoche/ui/player/parts.dart';
import 'package:sapoche/ui/player/spotify_player.dart';
import 'package:sapoche/ui/player/spotify_panels.dart';
import 'package:sapoche/ui/player/up_next_view.dart' show QueueFoot;
import 'package:sapoche/ui/player/lyrics_ticker.dart';
import 'package:sapoche/ui/player/look.dart' show PlayerLookScope;
import 'package:sapoche/ui/player/lyrics_view.dart';
import 'package:sapoche/ui/player_sheet.dart';
import 'package:sapoche/ui/scope.dart';
import 'package:sapoche/ui/widgets/artwork.dart';
import 'package:sapoche/ui/widgets/edge_fade.dart';
import 'package:sapoche/ui/widgets/flat_backdrop.dart';
import 'package:sapoche/ui/widgets/player_backdrop.dart';
import 'package:sapoche/ui/widgets/transport.dart' show PlayPauseButton;
import 'package:sapoche/ui/widgets/volume_bar.dart';

import 'fake_backend.dart';
import 'landscape_test.dart' show resize;
import 'palette_test.dart' show contrast;
import 'pump_app.dart';

/// Opens the full player in [style] on the first song of a room, as `openPlayer` does for the default one.
Future<FakeBackend> openStyled(
  WidgetTester tester,
  PlayerStyle style, {
  bool inRoom = false,
  Lyrics? lyrics,
  ThemeMode mode = ThemeMode.light,
  bool video = false,
  int positionMs = 4000,
}) => openStored(
  tester,
  style.name,
  lyrics: lyrics,
  mode: mode,
  video: video,
  positionMs: positionMs,
);

/// [openStyled] with [style] as the phone has it stored, a name that is no style any more included.
Future<FakeBackend> openStored(
  WidgetTester tester,
  String style, {
  Lyrics? lyrics,
  ThemeMode mode = ThemeMode.light,
  bool video = false,
  int positionMs = 4000,
}) async {
  final (backend, _) = await pumpApp(
    tester,
    mode: mode,
    prefs: {'player_style': style},
  );
  backend.lyricsResult = lyrics;
  backend.emit(StateEvent(sampleRoom(video: video)));
  backend.emit(
    PositionEvent(
      PlayerPosition(
        playing: true,
        positionMs: positionMs,
        durationMs: 200000,
        audioFormat: const AudioFormat(codec: 'Opus', kbps: 131, hz: 48000),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 500));
  await tapMiniPlayer(tester);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
  return backend;
}

/// The scroll view of the cards: the app has others under the player.
Finder get pageScroll => find.descendant(
  of: find.byType(SpotifyPlayer),
  matching: find.byType(CustomScrollView),
);

Finder cardTitle(String title) =>
    find.descendant(of: find.byType(SpotifyPlayer), matching: find.text(title));

Finder tip(String start) => find.byWidgetPredicate(
  (w) => w is IconButton && (w.tooltip ?? '').startsWith(start),
);

/// Opens the sleep timer of the full cover, which is in the "…" of the song.
Future<void> openSleepSheet(WidgetTester tester) => tapInMore(tester, S.sleepTimer);

void main() {
  testWidgets('a phone that has never chosen has the full cover', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final fresh = await AppSettings.load();
    expect(fresh.playerStyle, PlayerStyle.appleMusic);
    expect(PlayerStyle.defaultStyle, PlayerStyle.appleMusic);
  });

  testWidgets('a value that is not a style is the default too, as the removed Classic', (tester) async {
    for (final stored in ['neon', 'classic']) {
      await openStored(tester, stored);
      expect(find.byType(AppleMusicPlayer), findsOneWidget, reason: stored);
      expect(tester.takeException(), isNull, reason: stored);
    }
  });

  testWidgets('changing the style changes the player that is open', (
    tester,
  ) async {
    await openStyled(tester, PlayerStyle.appleMusic);
    final model = AppScope.of(tester.element(find.byType(NowPlayingPage)));
    model.settings.playerStyle = PlayerStyle.spotify;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(SpotifyPlayer), findsOneWidget);
    expect(find.byType(FlatBackdrop), findsOneWidget);
    model.settings.playerStyle = PlayerStyle.appleMusic;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(AppleMusicPlayer), findsOneWidget);
    expect(find.descendant(of: find.byType(NowPlayingPage), matching: find.byType(PlayerBackdrop)), findsOneWidget);
  });

  testWidgets('choosing a style does not wake what listens to the settings', (
    tester,
  ) async {
    // The whole app listens to the settings (the theme, the language): a style chosen must not build it all again
    await pumpApp(tester);
    final model = AppScope.of(tester.element(find.byType(Scaffold).first));
    var woken = 0;
    model.settings.addListener(() => woken++);
    var styled = 0;
    model.settings.playerStyleListenable.addListener(() => styled++);
    model.settings.playerStyle = PlayerStyle.spotify;
    model.settings.playerStyle = PlayerStyle.spotify;
    model.settings.playerStyle = PlayerStyle.appleMusic;
    expect(woken, 0);
    expect(styled, 2, reason: 'once for each change, none for the same style');
  });

  testWidgets('the settings offer the two styles and keep the choice', (
    tester,
  ) async {
    await pumpApp(tester);
    await openTopic(tester, 'appearance');
    for (final style in PlayerStyle.values) {
      expect(
        find.byKey(ValueKey('player-style-${style.name}')),
        findsOneWidget,
      );
    }
    await tester.ensureVisible(
      find.byKey(const ValueKey('player-style-appleMusic')),
    );
    await tester.tap(find.byKey(const ValueKey('player-style-appleMusic')));
    await tester.pumpAndSettle();
    final model = AppScope.of(tester.element(find.byType(Scaffold).first));
    expect(model.settings.playerStyle, PlayerStyle.appleMusic);
    expect(find.text('Spotify'), findsOneWidget);
    expect(find.text('Apple Music'), findsOneWidget);
  });

  group('cards', () {
    testWidgets('the head names the room, or who made a song that has no album', (
      tester,
    ) async {
      final backend = await openStyled(tester, PlayerStyle.spotify);
      final artist = sampleRoom().current!.artist;
      // In the room the head names the room
      expect(find.text(S.room), findsOneWidget);
      final inRoom = find.text(artist).evaluate().length;
      // On its own, with a song that has no album: the artist too, so that the head is not left with only "Now playing"
      backend.emit(StateEvent(sampleRoom(local: true)));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text(S.room), findsNothing);
      expect(find.text(artist), findsNWidgets(inRoom + 1));
    });

    testWidgets('the face has shuffle and repeat by the play button', (
      tester,
    ) async {
      final backend = await openStyled(tester, PlayerStyle.spotify);
      expect(tip(S.shuffle), findsOneWidget);
      expect(tip('Repeat'), findsOneWidget);
      await tester.tap(tip(S.shuffle));
      await tester.pump();
      expect(
        backend.calls.any((c) => c.toLowerCase().contains('shuffle')),
        isTrue,
      );
      // The row below: where the sound goes, then sharing and the queue. Lyrics and comments are cards, and the sleep
      // timer and the rest are in the "…" of the song
      final row = find.byType(PlayerToolbar);
      for (final label in [S.playOn, S.shareSong, S.upNext]) {
        expect(find.descendant(of: row, matching: find.byTooltip(label)), findsOneWidget, reason: label);
      }
      for (final label in [S.sleepTimer, S.youtubeComments, S.addToPlaylist, S.lyrics, S.songInfo]) {
        expect(find.descendant(of: row, matching: find.byTooltip(label)), findsNothing, reason: label);
      }
      // The sleep timer is set from the menu, and one that runs stands in the row
      await openSleepSheet(tester);
      expect(find.text(S.sleepTimer), findsOneWidget);
      await tester.tap(find.text(S.sleepSongEnd));
      await tester.pumpAndSettle();
      expect(backend.calls, contains('sleep song 0'));
      backend.emit(const SleepEvent(SleepState(mode: SleepMode.song)));
      await tester.pumpAndSettle();
      expect(find.descendant(of: row, matching: find.byKey(const ValueKey('sleep-chip'))), findsOneWidget);
      expect(tester.takeException(), isNull);
      // The play button is a white disc: the accent is for what is on
      final disc = find.ancestor(
        of: find.byIcon(CupertinoIcons.pause_fill),
        matching: find.byType(Material),
      );
      expect(
        tester.widget<Material>(disc.first).color,
        const Color(0xFFFFFFFF),
      );
    });

    testWidgets('the cover takes 80 % of the width, in the middle', (tester) async {
      await openStyled(tester, PlayerStyle.spotify);
      final screen =
          tester.view.physicalSize.width / tester.view.devicePixelRatio;
      final cover = tester.getRect(
        find.byKey(
          PlayerSheetScope.of(tester.element(find.byType(SpotifyPlayer)))
              .pageCover,
        ),
      );
      expect(cover.width, closeTo(screen * 0.8, 1));
      expect(cover.center.dx, closeTo(screen / 2, 1));
    });

    testWidgets('the plus keeps the song, and the tick opens the playlists', (tester) async {
      final backend = await openStyled(tester, PlayerStyle.spotify);
      final title = find.byType(PlayerTitleRow);
      Finder plus(String label) => find.descendant(of: title, matching: find.byTooltip(label));
      await tester.tap(plus(S.like));
      await tester.pumpAndSettle();
      expect(backend.calls.any((c) => c.startsWith('like')), isTrue, reason: '${backend.calls}');
    });

    testWidgets('a finger turned back up brings the player back up with it', (
      tester,
    ) async {
      await openStyled(tester, PlayerStyle.spotify);
      final sheet = PlayerSheetScope.of(
        tester.element(find.byType(SpotifyPlayer)),
      );
      final scroll = tester.state<ScrollableState>(
        find.descendant(of: pageScroll, matching: find.byType(Scrollable)),
      );
      final gesture = await tester.startGesture(const Offset(200, 500));
      await gesture.moveBy(const Offset(0, 100));
      await gesture.moveBy(const Offset(0, 150));
      await tester.pump();
      final low = sheet.position.value;
      expect(low, lessThan(1), reason: 'the player is on its way down');
      // The finger turns: the player rises with it, and the page under it has not scrolled
      await gesture.moveBy(const Offset(0, -120));
      await tester.pump();
      expect(sheet.position.value, greaterThan(low));
      expect(scroll.position.pixels, 0);
      // All the way up and on: the page scrolls
      await gesture.moveBy(const Offset(0, -400));
      await gesture.moveBy(const Offset(0, -300));
      await tester.pump();
      expect(sheet.position.value, 1);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(sheet.position.value, 1);
      expect(scroll.position.pixels, greaterThan(0));
    });

    testWidgets('only the top edge of the lyrics card shows under the face', (
      tester,
    ) async {
      await openStyled(tester, PlayerStyle.spotify, lyrics: const Lyrics(plain: 'words'));
      // The cards come in once what they say is known
      await tester.pump(const Duration(milliseconds: 600));
      final screen =
          tester.view.physicalSize.height / tester.view.devicePixelRatio;
      final card = tester.getRect(
        find
            .ancestor(of: cardTitle(S.lyrics), matching: find.byType(Material))
            .first,
      );
      expect(card.top, lessThan(screen), reason: 'its edge is in view');
      expect(card.top, greaterThan(screen - 48), reason: 'only a little of it');
    });

    testWidgets('the name of the device is not on the face', (tester) async {
      final backend = await openStyled(tester, PlayerStyle.spotify);
      backend.emit(
        const OutputEvent(AudioOutput(kind: 'bluetooth', name: 'AirPods Pro')),
      );
      await tester.pump();
      expect(find.text('AirPods Pro'), findsNothing);
    });

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('it is dark, as Spotify is, in the ${mode.name} theme of the app', (
        tester,
      ) async {
        await openStyled(tester, PlayerStyle.spotify, mode: mode);
        expect(
          Theme.of(tester.element(find.byType(SpotifyPlayer))).brightness,
          Brightness.dark,
        );
      });
    }

    testWidgets(
      'scrolling shows the cards and a touch opens a page that Back closes',
      (tester) async {
        await openStyled(tester, PlayerStyle.spotify, lyrics: const Lyrics(plain: 'words'));
        await tester.drag(pageScroll, const Offset(0, -700));
        await tester.pump(const Duration(milliseconds: 400));
        // The queue has a button on the face, not a card
        expect(cardTitle(S.upNext), findsNothing);
        await tester.ensureVisible(cardTitle(S.lyrics));
        await tester.pump();
        await tester.tap(cardTitle(S.lyrics));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(SpotifyLyrics), findsOneWidget);
        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump();
        expect(find.byType(SpotifyLyrics), findsNothing);
        expect(pageScroll, findsOneWidget, reason: 'back on the face');
        expect(
          PlayerSheetScope.of(tester.element(find.byType(SpotifyPlayer)))
              .position
              .value,
          1,
        );
      },
    );

    testWidgets('the page of the lyrics: white once sung, black before', (tester) async {
      final backend = await openStyled(
        tester,
        PlayerStyle.spotify,
        lyrics: Lyrics(lines: [for (var i = 0; i < 6; i++) LyricLine(i * 4000, 'line $i')]),
      );
      backend.emit(const PositionEvent(PlayerPosition(playing: false, positionMs: 5000, durationMs: 200000)));
      PlayerLookScope.panelOf(tester.element(find.byType(PlayerMoreButton).first))!(NowPlayingPanel.lyrics);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      Color? of(int i) => DefaultTextStyle.of(
        tester.element(find.descendant(of: find.byType(LyricsView), matching: find.text('line $i'))),
      ).style.color;
      expect([for (var i = 0; i < 4; i++) of(i)], [Colors.white, Colors.white, Colors.black, Colors.black]);
    });

    testWidgets('the queue is a sheet with shuffle, repeat and the timer at its foot', (tester) async {
      final backend = await openStyled(tester, PlayerStyle.spotify);
      await tester.tap(find.byTooltip(S.upNext));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(SpotifyQueue), findsOneWidget);
      final foot = find.byType(QueueFoot);
      // Autoplay is there only where the room can have it, and here it cannot
      for (final word in [S.shuffle, S.repeat, S.sleepTimerShort]) {
        expect(find.descendant(of: foot, matching: find.text(word)), findsOneWidget, reason: word);
      }
      await tester.tap(find.descendant(of: foot, matching: find.text(S.repeat)));
      await tester.pump();
      expect(backend.calls, contains(startsWith('repeat')));
      await tester.tap(find.descendant(of: foot, matching: find.text(S.sleepTimerShort)));
      await tester.pumpAndSettle();
      expect(find.text(S.sleepTimer), findsWidgets);
    });

    testWidgets('the menu turns the line under the cover off, and it stays off', (tester) async {
      await openStyled(
        tester,
        PlayerStyle.spotify,
        lyrics: Lyrics(lines: [for (var i = 0; i < 6; i++) LyricLine(i * 4000, 'line $i')]),
      );
      final settings = AppScope.of(tester.element(find.byType(SpotifyPlayer))).settings;
      await tester.tap(find.byType(PlayerMoreButton).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.lyricsLine));
      await tester.pumpAndSettle();
      expect(settings.lyricsLine.value, isFalse);
      expect(find.byType(LyricsTicker), findsNothing);
    });

    testWidgets(
      'a pull down from the top of the page closes the player, in the middle it scrolls',
      (tester) async {
        await openStyled(tester, PlayerStyle.spotify);
        final sheet = PlayerSheetScope.of(
          tester.element(find.byType(SpotifyPlayer)),
        );
        // In the middle of the page the same pull only scrolls
        await tester.drag(pageScroll, const Offset(0, -900));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.drag(pageScroll, const Offset(0, 150));
        await tester.pump(const Duration(milliseconds: 400));
        expect(sheet.position.value, 1);
        // At the top it closes
        await tester.fling(pageScroll, const Offset(0, 900), 2000);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 800));
        expect(sheet.position.value, 0);
      },
    );
  });

  group('full cover', () {
    testWidgets(
      'in the small player the picture is a square as wide as the card, not a wide crop with the black of a 16:9 frame',
      (tester) async {
        // A song whose thumbnail is a square cover held in the black of a 16:9 frame shows the black at the sides of
        // the card, and the square's edges, if the picture is cropped wide
        await openStyled(tester, PlayerStyle.appleMusic);
        // Too narrow to be laid out on its side
        await resize(tester, 540, 360);
        final picture = find.descendant(
          of: find.byType(AppleMusicPlayer),
          matching: find.byType(Artwork),
        );
        expect(picture, findsOneWidget);
        final box = tester.getRect(picture);
        final card = tester.getRect(find.byType(AppleMusicPlayer));
        expect(box.width, closeTo(card.width, 1));
        expect(box.height, closeTo(box.width, 1), reason: 'a square, cut at the top and foot');
      },
    );

    testWidgets(
      'the cover ends on a whole device pixel, so that no row of it is left unmasked',
      (tester) async {
        // A screen whose pixel ratio is not a whole number (seen on the Tab S7): a cover that ends part-way through a pixel row
        // leaves that row partly unmasked, and the picture's last row shows as a thin line across the screen
        addTearDown(tester.view.reset);
        await openStyled(tester, PlayerStyle.appleMusic);
        tester.view.devicePixelRatio = 1.7125;
        tester.view.physicalSize = const Size(400 * 1.7125, 860 * 1.7125);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        final masks = find.descendant(
          of: find.byType(AppleMusicPlayer),
          matching: find.byType(FadeMask),
        );
        expect(masks, findsWidgets);
        // The cover's (the title's fade at its edge is small)
        final tall = [
          for (final mask in masks.evaluate())
            (mask.renderObject! as RenderBox).size.height,
        ].where((h) => h > 300);
        expect(tall, isNotEmpty);
        for (final h in tall) {
          final px = h * 1.7125;
          expect((px - px.roundToDouble()).abs(), lessThan(1e-6));
        }
      },
    );

    testWidgets(
      'three bare icons across the foot, the timer and the comments first in the "…"; plain buttons',
      (tester) async {
        await openStyled(tester, PlayerStyle.appleMusic);
        for (final label in [S.lyrics, S.playOn, S.upNext]) {
          expect(find.byTooltip(label), findsOneWidget, reason: label);
        }
        for (final label in [S.sleepTimer, S.youtubeComments]) {
          expect(find.byTooltip(label), findsNothing, reason: label);
        }
        // Bare icons, no glass pill wrapping the toolbar
        expect(
          find.ancestor(
            of: find.byTooltip(S.lyrics),
            matching: find.byType(Glass),
          ),
          findsNothing,
        );
        // The quality of the sound sits between the two times
        expect(find.byType(PlayerQuality), findsOneWidget);
        expect(tip(S.shuffle), findsNothing);
        expect(find.byType(VolumeBar), findsOneWidget);
        // The play button has no disc
        final play = find.ancestor(
          of: find.byIcon(CupertinoIcons.pause_fill),
          matching: find.byType(Material),
        );
        expect(tester.widget<Material>(play.first).color, Colors.transparent);
        // The cover is as wide as the screen
        final cover = tester.getRect(
          find.byKey(
            PlayerSheetScope.of(tester.element(find.byType(AppleMusicPlayer)))
                .pageCover,
          ),
        );
        expect(
          cover.width,
          tester.view.physicalSize.width / tester.view.devicePixelRatio,
        );
      },
    );

    testWidgets('Up next uses icon-only pills with tooltips and labels', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await openStyled(tester, PlayerStyle.appleMusic);
      await tester.tap(find.byTooltip(S.upNext));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byTooltip(S.shuffle), findsOneWidget);
      expect(find.byTooltip(S.repeatOff), findsOneWidget);
      // Icon-only: no text labels drawn inside the pills
      expect(find.text(S.shuffle), findsNothing);
      expect(find.text(S.repeat), findsNothing);
      semantics.dispose();
    });

    testWidgets('the play button stands taller than the skip buttons beside it', (
      tester,
    ) async {
      await openStyled(tester, PlayerStyle.appleMusic);
      final skip = tester
          .widget<IconButton>(
            find.widgetWithIcon(IconButton, CupertinoIcons.forward_fill).first,
          )
          .iconSize!;
      final play = tester
          .widget<Icon>(find.byIcon(CupertinoIcons.pause_fill).first)
          .size!;
      expect(play, greaterThan(skip));
      // As large as Apple Music's on an iPhone, and no larger
      expect(play, 60);
      expect(skip, 44);
    });

    testWidgets('the picture is blurred under the status bar', (tester) async {
      final (backend, _) = await pumpApp(
        tester,
        prefs: {'player_style': PlayerStyle.appleMusic.name},
      );
      tester.view
        ..padding = const FakeViewPadding(top: 48)
        ..viewPadding = const FakeViewPadding(top: 48);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      backend.emit(StateEvent(sampleRoom()));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      await tapMiniPlayer(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      // A blurred copy of the cover, in a mask that thins out to nothing below the bar (24 dp: 48 physical pixels at 2 per
      // dp, and 40 more): no layer with an edge of its own
      final blur = find.descendant(
        of: find.byType(AppleMusicPlayer),
        matching: find.byType(ImageFiltered),
      );
      expect(blur, findsOneWidget);
      final mask = find.ancestor(of: blur, matching: find.byType(FadeMask));
      expect(mask, findsWidgets);
      final reach = tester.getSize(mask.first).height;
      expect(reach, 24 + 40);
      expect(tester.getTopLeft(mask.first).dy, 0);
    });

    testWidgets('the comments open from the "…" of the song', (tester) async {
      await openStyled(tester, PlayerStyle.appleMusic);
      await tester.tap(find.byType(PlayerMoreButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.comments));
      await tester.pumpAndSettle();
      expect(find.byType(PlayerPanelStage), findsOneWidget);
      expect(find.byType(CommentsPanel), findsOneWidget);
      expect(await tester.binding.handlePopRoute(), isTrue);
    });
  });

  for (final style in PlayerStyle.values) {
    testWidgets('the lyrics of $style fade out over the seek bar, not cut off with a line', (tester) async {
      await openStyled(
        tester,
        style,
        lyrics: Lyrics(
          lines: [for (var i = 0; i < 30; i++) LyricLine(i * 4000, 'line $i')],
        ),
      );
      await resize(tester, 411, 914);
      PlayerLookScope.panelOf(tester.element(find.byType(PlayerMoreButton).first))!(NowPlayingPanel.lyrics);
      await tester.pumpAndSettle();
      final fade = tester.widget<EdgeFade>(find.ancestor(of: find.byType(LyricsView), matching: find.byType(EdgeFade)));
      expect((fade.top, fade.bottom), style == PlayerStyle.spotify ? (16, 32) : (24, 40));
    });
  }

  group('audio and video', () {
    for (final style in [PlayerStyle.spotify, PlayerStyle.appleMusic]) {
      testWidgets('$style: a button goes to the picture and back', (
        tester,
      ) async {
        final backend = await openStyled(tester, style);
        await tester.tap(find.byTooltip(S.modeVideo));
        await tester.pump();
        expect(backend.calls, contains('video true'));
      });

      testWidgets(
        '$style: while the picture shows the button is for the cover',
        (tester) async {
          final backend = await openStyled(tester, style, video: true);
          expect(find.byTooltip(S.modeVideo), findsNothing);
          await tester.tap(find.byTooltip(S.modeAudio));
          await tester.pump();
          expect(backend.calls, contains('video false'));
        },
      );

      // The picture takes the place of the cover, and everything else is where it was: nothing leaves the screen or
      // overlaps, on a phone upright and on its side, on a short phone and in a window with room
      for (final (width, height) in [
        (360.0, 800.0),
        (411.0, 914.0),
        (360.0, 640.0),
        (844.0, 390.0),
        (800.0, 360.0),
        (1280.0, 800.0),
      ]) {
        testWidgets('$style, the picture, ${width}x$height', (tester) async {
          await openStyled(tester, style, video: true);
          await resize(tester, width, height);
          expect(tester.takeException(), isNull);
          final frame = find.byKey(const ValueKey('video'));
          expect(frame, findsOneWidget, reason: 'the picture is there');
          final picture = tester.getRect(frame);
          expect(picture.width, greaterThan(100));
          expect(picture.left, greaterThanOrEqualTo(-0.5));
          expect(picture.right, lessThanOrEqualTo(width + 0.5));
          expect(picture.top, greaterThanOrEqualTo(-0.5));
          expect(picture.bottom, lessThanOrEqualTo(height + 0.5));
          // The seek bar and the play button are in view and below the picture (or beside it on its side)
          final bar = tester.getRect(
            find.bySemanticsLabel(S.songPosition).first,
          );
          expect(bar.bottom, lessThanOrEqualTo(height + 0.5));
          expect(bar.overlaps(picture), isFalse, reason: 'bar and picture');
          expect(find.byTooltip(S.modeAudio), findsOneWidget);
        });
      }
    }
  });

  // Too narrow to be laid out on its side (`landscape_player_test.dart`): the small player
  group('the small player of each style has the buttons of its look', () {
    /// What is in the card of the player: the pages beside it have buttons of their own.
    Finder inCard(Finder finder) =>
        find.descendant(of: find.byType(NowPlayingPage), matching: finder);

    for (final style in PlayerStyle.values) {
      testWidgets('$style', (tester) async {
        await openStyled(tester, style);
        await resize(tester, 540, 360);
        expect(tester.takeException(), isNull);
        expect(find.byType(NowPlayingPage), findsOneWidget);
        // No row of icons and no volume: the comments, where the sound goes and the sleep timer are in the "…"
        for (final label in [S.playOn, S.youtubeComments, S.sleepTimer]) {
          expect(
            inCard(find.byTooltip(label)),
            findsNothing,
            reason: '$style $label',
          );
        }
        expect(inCard(find.byType(VolumeBar)), findsNothing);
        // The cards have no button for the lyrics or the queue: they are cards, and shuffle and repeat are on the face
        for (final label in [S.lyrics, S.upNext]) {
          expect(
            inCard(find.byTooltip(label)),
            style == PlayerStyle.spotify ? findsNothing : findsOneWidget,
            reason: '$style $label',
          );
        }
        expect(
          inCard(tip(S.shuffle)),
          style == PlayerStyle.spotify ? findsOneWidget : findsNothing,
        );
      });
    }

    testWidgets(
      'the cards: a touch on the lyrics card opens the lyrics, and the small cover goes back',
      (tester) async {
        await openStyled(tester, PlayerStyle.spotify, lyrics: const Lyrics(plain: 'words'));
        await resize(tester, 540, 360);
        // The cards are under the cover and the song: only the top edge of the first shows until the column is scrolled
        await tester.drag(
          find.descendant(
            of: find.byType(NowPlayingPage),
            matching: find.byType(SingleChildScrollView),
          ),
          const Offset(0, -150),
        );
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(
          find.descendant(
            of: find.byType(NowPlayingPage),
            matching: find.text(S.lyrics),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(LyricsView), findsOneWidget);
        await tester.tap(find.byWidgetPredicate((w) => w is Semantics && w.properties.label == S.showCover));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(LyricsView), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('the lyrics run along with the song', () {
    const lyrics = Lyrics(
      lines: [
        LyricLine(0, 'line one'),
        LyricLine(4000, 'line two'),
        LyricLine(9000, 'line three'),
        LyricLine(14000, 'line four'),
        LyricLine(20000, 'line five'),
        LyricLine(26000, 'line six'),
      ],
    );

    /// The line that is lit: the only one of a lyric view at full strength.
    String lit(WidgetTester tester, Finder under) {
      final bright = tester
          .widgetList<AnimatedOpacity>(
            find.descendant(of: under, matching: find.byType(AnimatedOpacity)),
          )
          .where((o) => o.opacity == 1)
          .toList();
      expect(bright, hasLength(1));
      return (bright.single.child! as Text).data!;
    }

    Future<void> at(WidgetTester tester, FakeBackend backend, int ms) async {
      backend.emit(
        PositionEvent(
          PlayerPosition(playing: true, positionMs: ms, durationMs: 200000),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      // The old window finishes fading out in the frame after
      await tester.pump(const Duration(milliseconds: 400));
    }

    for (final style in [PlayerStyle.appleMusic, PlayerStyle.spotify]) {
      testWidgets('$style: one small line runs on the face of the player', (
        tester,
      ) async {
        final backend = await openStyled(tester, style, lyrics: lyrics);
        await tester.pump(const Duration(milliseconds: 600));
        final ticker = find.byType(LyricsTicker);
        expect(ticker, findsOneWidget);
        Finder text(String line) =>
            find.descendant(of: ticker, matching: find.text(line));
        await at(tester, backend, 5000);
        expect(text('line two'), findsOneWidget);
        expect(text('line three'), findsNothing, reason: 'one line, not two');
        await at(tester, backend, 15000);
        expect(text('line four'), findsOneWidget);
        expect(text('line five'), findsNothing);
        expect(text('line two'), findsNothing);
        // The line repaints every frame, so it has a layer of its own: the cover and the colours are not drawn again
        expect(
          find.descendant(of: ticker, matching: find.byType(RepaintBoundary)),
          findsWidgets,
        );
        // A touch opens the page of the lyrics
        await tester.tap(ticker);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump();
        expect(find.byType(LyricsView), findsOneWidget);
        // The page of the cards lies over the whole face
        if (style == PlayerStyle.spotify) return;
        // Gone, or faded with its room kept so that the buttons stay still
        expect(
          find.byType(LyricsTicker).evaluate().where(
            (e) => e.findAncestorWidgetOfExactType<PanelHides>()?.hidden != true,
          ),
          isEmpty,
          reason: 'the page has them',
        );
      });
    }

    testWidgets('a player opened again has the line being sung in its first frame', (tester) async {
      await openStyled(tester, PlayerStyle.appleMusic, lyrics: lyrics, positionMs: 5000);
      await tester.pump(const Duration(milliseconds: 600));
      final sheet = PlayerSheetScope.of(tester.element(find.byType(AppleMusicPlayer)));
      sheet.close();
      await tester.pumpAndSettle();
      expect(find.byType(LyricsTicker), findsNothing);
      sheet.open();
      // The player is built in the first of these frames: nothing waits, so nothing fades from the dots to the line
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (find.byType(LyricsTicker).evaluate().isEmpty) continue;
        expect(find.descendant(of: find.byType(LyricsTicker), matching: find.text('line two')), findsOneWidget);
        expect(
          find.descendant(of: find.byType(LyricsTicker), matching: find.byType(FadeTransition)),
          findsOneWidget,
          reason: 'one line, with no older one on its way out',
        );
      }
      expect(find.byType(LyricsTicker), findsOneWidget);
    });

    testWidgets(
      'a line longer than the place runs sideways, whole, with no dots',
      (tester) async {
        const long =
            'a line so long that the place for it cannot hold all of it at once without running sideways to the end';
        final backend = await openStyled(
          tester,
          PlayerStyle.spotify,
          // The song is before the long line when the player opens: it comes while the player is looked at
          positionMs: 1000,
          lyrics: const Lyrics(
            lines: [
              LyricLine(0, 'short'),
              LyricLine(4000, long),
              LyricLine(30000, 'after'),
            ],
          ),
        );
        await at(tester, backend, 4200);
        final ticker = find.byType(LyricsTicker);
        final text = tester.widget<Text>(
          find.descendant(of: ticker, matching: find.text(long)),
        );
        expect(
          text.overflow,
          TextOverflow.visible,
          reason: 'never cut with dots',
        );
        expect(text.maxLines, 1);
        double shift() => tester
            .widget<Transform>(
              find
                  .descendant(of: ticker, matching: find.byType(Transform))
                  .first,
            )
            .transform
            .getTranslation()
            .x;
        final first = shift();
        expect(first, 0, reason: 'it begins at its first word');
        // It stands at its start for a while, so that its first words can be read, before it runs
        await tester.pump(const Duration(milliseconds: 600));
        expect(shift(), 0, reason: 'still holding');
        await tester.pump(const Duration(seconds: 4));
        expect(shift(), lessThan(first), reason: 'it has run to the left');
        // The end of the line is in view by the time it is over: the run covers the whole of what did not fit
        await tester.pump(const Duration(seconds: 30));
        final end = shift();
        final width = tester
            .getSize(find.descendant(of: ticker, matching: find.text(long)))
            .width;
        final place = tester.getSize(ticker).width;
        expect(-end, closeTo(width - place, 1));
      },
    );

    testWidgets(
      'on the cards the cover is not left far from the top of its place',
      (tester) async {
        await openStyled(tester, PlayerStyle.spotify, lyrics: lyrics);
        await tester.pump(const Duration(milliseconds: 600));
        final cover = tester.getRect(
          find.byKey(
            PlayerSheetScope.of(tester.element(find.byType(SpotifyPlayer)))
                .pageCover,
          ),
        );
        final header = tester.getRect(find.text(S.room));
        final line = tester.getRect(find.byType(LyricsTicker));
        // The room left over is shared: most between the cover and the line of the lyrics, as Spotify has it
        final above = cover.top - header.bottom;
        final between = line.top - cover.bottom;
        expect(between, greaterThan(14), reason: 'more than the least gap');
        expect(
          above,
          lessThanOrEqualTo((above + between) * 0.75),
          reason: 'not all of the room is above',
        );
      },
    );

    for (final size in [const Size(360, 780), const Size(393, 852), const Size(440, 956)]) {
      testWidgets('the full cover of a phone of $size has its parts where Apple Music has them', (tester) async {
        await openStyled(tester, PlayerStyle.appleMusic, lyrics: lyrics);
        await resize(tester, size.width, size.height);
        await tester.pump(const Duration(milliseconds: 600));
        final bar = tester.getCenter(find.bySemanticsLabel(S.songPosition).first).dy;
        final play = tester.getCenter(
          find.descendant(of: find.byType(TransportRow), matching: find.byType(PlayPauseButton)),
        );
        // Apple: 99 from the seek bar to the pause glyph, and 125 of 440 from it to the outer icons of the foot
        expect(play.dy - bar, closeTo(99, 5), reason: '$size');
        final foot = tester.getCenter(
          find.descendant(of: find.byType(PlayerToolbar), matching: find.byTooltip(S.upNext)),
        );
        expect((foot.dx - play.dx) / size.width, closeTo(125 / 440, 0.004), reason: '$size');
        // The song, the line of the lyrics and the seek bar follow one another with no empty place between
        final artist = tester.getRect(find.text('Artist 0').last);
        final line = tester.getRect(find.byType(LyricsTicker));
        expect(line.top - artist.bottom, inInclusiveRange(4, 26), reason: '$size');
        expect(bar - line.bottom, lessThan(32), reason: '$size');
        // The picture goes on behind the song's name
        final cover = tester.getRect(find.byType(FullCoverPicture));
        expect(cover.bottom, greaterThan(tester.getRect(find.text('Song 0').last).top), reason: '$size');
      });
    }

    testWidgets('on the cards the song stands close to the seek bar', (
      tester,
    ) async {
      await openStyled(tester, PlayerStyle.spotify, lyrics: lyrics);
      await tester.pump(const Duration(milliseconds: 600));
      final artist = tester.getRect(find.text('Artist 0').first);
      final bar = tester.getRect(find.bySemanticsLabel(S.songPosition).first);
      // Not floating half way up the place above the bar: what is between them is a little more than the bar's own room
      // (a part of the spare room is under the song, so that the cover is not left near the head)
      expect(bar.top - artist.bottom, lessThan(64));
    });

    testWidgets('on the cards the line is between the cover and the title', (
      tester,
    ) async {
      await openStyled(tester, PlayerStyle.spotify, lyrics: lyrics);
      await tester.pump(const Duration(milliseconds: 600));
      final cover = tester.getRect(
        find.byKey(
          PlayerSheetScope.of(tester.element(find.byType(SpotifyPlayer)))
              .pageCover,
        ),
      );
      final ticker = tester.getRect(find.byType(LyricsTicker));
      final title = tester.getRect(find.text('Song 0').first);
      expect(ticker.top, greaterThanOrEqualTo(cover.bottom));
      // The title is not hard under the line of the lyrics: the room under the line is a part of the ticker
      expect(ticker.height, greaterThanOrEqualTo(28 + 8));
      expect(title.top, greaterThanOrEqualTo(ticker.bottom));
    });

    testWidgets('a song whose lyrics have no times has no lines to run', (
      tester,
    ) async {
      await openStyled(
        tester,
        PlayerStyle.appleMusic,
        lyrics: const Lyrics(plain: 'only words, no times'),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(LyricsTicker), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(LyricsTicker),
          matching: find.byType(GestureDetector),
        ),
        findsNothing,
        reason: 'the place is not taken',
      );
    });

    testWidgets('full cover: the page of the lyrics moves from line to line', (
      tester,
    ) async {
      final backend = await openStyled(
        tester,
        PlayerStyle.appleMusic,
        lyrics: lyrics,
      );
      await tester.tap(find.byTooltip(S.lyrics));
      await tester.pump(const Duration(milliseconds: 600));
      final view = find.byType(LyricsView);
      await at(tester, backend, 5000);
      expect(lit(tester, view), 'line two');
      await at(tester, backend, 15000);
      expect(lit(tester, view), 'line four');
      await at(tester, backend, 27000);
      expect(lit(tester, view), 'line six');
    });

    testWidgets('cards: the lyrics card runs on its own, without opening it', (
      tester,
    ) async {
      final backend = await openStyled(
        tester,
        PlayerStyle.spotify,
        lyrics: lyrics,
      );
      await tester.drag(pageScroll, const Offset(0, -700));
      await tester.pump(const Duration(milliseconds: 600));
      final card = find.ancestor(
        of: cardTitle(S.lyrics),
        matching: find.byType(Material),
      );
      await at(tester, backend, 5000);
      // White up to the line being sung, black after it
      String last() => (tester
              .widgetList<AnimatedDefaultTextStyle>(
                find.descendant(of: card.first, matching: find.byType(AnimatedDefaultTextStyle)),
              )
              .where((s) => s.child is Text && s.style.color == Colors.white && '${(s.child as Text).data}'.startsWith('line'))
              .last
              .child as Text)
          .data!;
      expect(last(), 'line two');
      await at(tester, backend, 15000);
      expect(last(), 'line four');
      // Near the end the window keeps its size and the lit line is further down it
      await at(tester, backend, 27000);
      expect(last(), 'line six');
    });
  });

  group('pulling the player down', () {
    /// How much of the cover shows while a finger holds the player part of the way down: 1 is the cover itself, 0 is
    /// that it is hidden and a flying square stands in for it.
    Future<double> coverWhilePulled(
      WidgetTester tester,
      PlayerStyle style,
    ) async {
      await openStyled(tester, style);
      final gesture = await tester.startGesture(const Offset(200, 400));
      await gesture.moveBy(const Offset(0, 150));
      await gesture.moveBy(const Offset(0, 150));
      await tester.pump();
      final sheet = PlayerSheetScope.of(
        tester.element(find.byType(NowPlayingPage)),
      );
      expect(sheet.inMotion, isTrue, reason: 'the player is on its way down');
      final shown = tester
          .widget<Opacity>(
            find
                .descendant(
                  of: find.byType(CoverSlot),
                  matching: find.byType(Opacity),
                )
                .first,
          )
          .opacity;
      await gesture.up();
      await tester.pumpAndSettle();
      return shown;
    }

    testWidgets('full cover: its own cover, with the melting foot, stays', (
      tester,
    ) async {
      expect(await coverWhilePulled(tester, PlayerStyle.appleMusic), 1);
    });

    testWidgets(
      'full cover: the square of a tablet flies to the small player, after turning too',
      (tester) async {
        await openStyled(tester, PlayerStyle.appleMusic);
        await resize(tester, 800, 1280);
        await resize(tester, 1280, 800);
        await resize(tester, 800, 1280);
        final gesture = await tester.startGesture(const Offset(400, 500));
        await gesture.moveBy(const Offset(0, 150));
        await gesture.moveBy(const Offset(0, 150));
        await tester.pump();
        final sheet = PlayerSheetScope.of(
          tester.element(find.byType(NowPlayingPage)),
        );
        expect(sheet.inMotion, isTrue);
        final shown = tester
            .widget<Opacity>(
              find
                  .descendant(
                    of: find.byType(CoverSlot),
                    matching: find.byType(Opacity),
                  )
                  .first,
            )
            .opacity;
        await gesture.up();
        await tester.pumpAndSettle();
        expect(shown, 0, reason: 'the flying cover stands in for it');
      },
    );

    testWidgets(
      'full cover: still stays after turning to landscape and back on a phone',
      (tester) async {
        await openStyled(tester, PlayerStyle.appleMusic);
        await resize(tester, 390, 844);
        await resize(tester, 844, 390);
        await resize(tester, 390, 844);
        final gesture = await tester.startGesture(const Offset(200, 400));
        await gesture.moveBy(const Offset(0, 150));
        await gesture.moveBy(const Offset(0, 150));
        await tester.pump();
        final sheet = PlayerSheetScope.of(
          tester.element(find.byType(NowPlayingPage)),
        );
        expect(sheet.inMotion, isTrue);
        final shown = tester
            .widget<Opacity>(
              find
                  .descendant(
                    of: find.byType(CoverSlot),
                    matching: find.byType(Opacity),
                  )
                  .first,
            )
            .opacity;
        await gesture.up();
        await tester.pumpAndSettle();
        expect(shown, 1);
      },
    );

    testWidgets(
      'full cover: still stays when pulled down in a narrow landscape window',
      (tester) async {
        await openStyled(tester, PlayerStyle.appleMusic);
        await resize(tester, 640, 360);
        final gesture = await tester.startGesture(const Offset(320, 120));
        await gesture.moveBy(const Offset(0, 80));
        await gesture.moveBy(const Offset(0, 80));
        await tester.pump();
        final sheet = PlayerSheetScope.of(
          tester.element(find.byType(NowPlayingPage)),
        );
        expect(sheet.inMotion, isTrue);
        final shown = tester
            .widget<Opacity>(
              find
                  .descendant(
                    of: find.byType(CoverSlot),
                    matching: find.byType(Opacity),
                  )
                  .first,
            )
            .opacity;
        await gesture.up();
        await tester.pumpAndSettle();
        expect(shown, 1);
      },
    );

    testWidgets(
      'full cover: still stays after switching to a panel and right back',
      (tester) async {
        await openStyled(tester, PlayerStyle.appleMusic);
        await tester.tap(find.byTooltip(S.lyrics));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(find.byTooltip(S.lyrics));
        await tester.pump(const Duration(milliseconds: 400));
        final gesture = await tester.startGesture(const Offset(200, 400));
        await gesture.moveBy(const Offset(0, 150));
        await gesture.moveBy(const Offset(0, 150));
        await tester.pump();
        final shown = tester
            .widget<Opacity>(
              find
                  .descendant(
                    of: find.byType(CoverSlot),
                    matching: find.byType(Opacity),
                  )
                  .first,
            )
            .opacity;
        await gesture.up();
        await tester.pumpAndSettle();
        expect(shown, 1);
      },
    );

  });

  group('full cover stays white-on-colour in the light theme', () {
    testWidgets('uses the dark on-cover palette and light system bars when the app is light', (
      tester,
    ) async {
      await openStyled(tester, PlayerStyle.appleMusic);
      final player = tester.element(find.byType(AppleMusicPlayer));
      expect(Theme.of(player).brightness, Brightness.dark);

      final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
        find.descendant(
          of: find.byType(NowPlayingPage),
          matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
        ),
      );
      expect(region.value.statusBarIconBrightness, Brightness.light);
      expect(region.value.systemNavigationBarIconBrightness, Brightness.light);
      expect(region.value.statusBarBrightness, Brightness.dark);
    });

    testWidgets(
      'a glass sheet opened from it, as the sleep timer, uses plain dark glass over the dark cover',
      (tester) async {
        await openStyled(tester, PlayerStyle.appleMusic);
        await openSleepSheet(tester);
        final sheet = tester.element(find.text(S.sleepSongEnd));
        expect(Theme.of(sheet).brightness, Brightness.dark);
        // Plain dark page greys, not the see-through ones made for a cover
        expect(sheet.palette.textSecondary, Palette.dark.textSecondary);
      },
    );

    testWidgets(
      'a sheet opened from it in the dark theme has the greys of a plain page',
      (tester) async {
        await openStyled(tester, PlayerStyle.appleMusic, mode: ThemeMode.dark);
        final app = tester.element(find.byType(NowPlayingPage));
        await openSleepSheet(tester);
        final sheet = tester.element(find.text(S.sleepSongEnd));
        expect(Theme.of(sheet).brightness, Brightness.dark);
        expect(sheet.palette.textSecondary, app.palette.textSecondary);
      },
    );

    for (final style in PlayerStyle.values) {
      testWidgets('a song held in the queue of ${style.name} is read on the ground it is lifted on', (tester) async {
        final backend = await openStyled(tester, style);
        final room = sampleRoom();
        backend.emit(
          StateEvent(
            RoomSnapshot(
              you: room.you,
              members: room.members,
              phase: 'playing',
              queue: [
                room.queue.first,
                for (final (i, name) in ['Lined up', 'After it'].indexed)
                  QueueEntry(id: 'auto$i', videoId: 'auto${i}xxxxxx', title: name, artist: 'Someone', durMs: 180000, addedBy: room.you ?? '', auto: true),
              ],
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(tip(S.upNext).last);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        final song = find.descendant(of: find.byType(NowPlayingPage), matching: find.text('Lined up')).hitTestable();
        final words = tester.renderObject<RenderParagraph>(song.last).text.style!.color!;
        await tester.longPress(song.last);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        final lifted = tester.widget<DecoratedBox>(find.byKey(const ValueKey('menu-preview')));
        final ground = (lifted.decoration as BoxDecoration).color!;
        expect(contrast(Color.alphaBlend(words, ground), ground), greaterThanOrEqualTo(4.5), reason: '$words on $ground');
      });
    }

    testWidgets('and so do the cards', (
      tester,
    ) async {
      await openStyled(tester, PlayerStyle.spotify);
      final backdrop = tester.element(find.byType(NowPlayingPage));
      expect(Theme.of(backdrop).brightness, Brightness.light);
      final inner = tester.element(
        find.descendant(
          of: find.byType(NowPlayingPage),
          matching: find.byType(TransportRow),
        ),
      );
      expect(Theme.of(inner).brightness, Brightness.dark);
    });
  });
}
