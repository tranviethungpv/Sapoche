import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/app_settings.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/glass_config.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/music_models.dart';
import 'package:sapoche/data/tv_mode.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/theme/palette.dart';
import 'package:sapoche/theme/theme.dart';
import 'package:sapoche/ui/artist_page.dart';
import 'package:sapoche/ui/chat_sheet.dart';
import 'package:sapoche/ui/collection_screen.dart';
import 'package:sapoche/ui/home_shell.dart';
import 'package:sapoche/ui/log_page.dart';
import 'package:sapoche/ui/now_playing_page.dart';
import 'package:sapoche/ui/player/apple_music_player.dart';
import 'package:sapoche/ui/player/classic_player.dart';
import 'package:sapoche/ui/player/comments_view.dart';
import 'package:sapoche/ui/player/parts.dart';
import 'package:sapoche/ui/player/up_next_view.dart';
import 'package:sapoche/ui/player_sheet.dart';
import 'package:sapoche/ui/search_page.dart';
import 'package:sapoche/ui/widgets/glass.dart';
import 'package:sapoche/ui/widgets/like_button.dart';
import 'package:sapoche/ui/widgets/liquid/glass_field.dart';
import 'package:sapoche/ui/widgets/liquid/glass_surfaces.dart';
import 'package:sapoche/ui/widgets/menu_lines.dart';
import 'package:sapoche/ui/widgets/play_row.dart';
import 'package:sapoche/ui/widgets/mini_player.dart';
import 'package:sapoche/ui/widgets/reactions.dart';
import 'package:sapoche/ui/widgets/track_tile.dart';

import 'fake_backend.dart';
import 'landscape_test.dart' show resize;
import 'pump_app.dart';
import 'shots/shot_data.dart' show shotComments, shotLog;

void main() {
  setUp(() {
    GlassConfig.chooseLiquid(true);
    GlassConfig.reduceTransparency.value = false;
    GlassConfig.refracts = true;
  });

  tearDown(() {
    GlassConfig.chooseLiquid(null);
    GlassConfig.reduceTransparency.value = false;
    GlassConfig.refracts = false;
  });

  group('A1–A3: Apple Music player glass placement', () {
    Future<FakeBackend> openApplePlayer(
      WidgetTester tester, {
      bool withComments = false,
      PlayerStyle style = PlayerStyle.appleMusic,
      bool video = false,
    }) async {
      final (backend, _) = await pumpApp(
        tester,
        prefs: {'player_style': style.name},
        commentsTransport: withComments ? shotComments : null,
      );
      backend.emit(StateEvent(sampleRoom(video: video)));
      backend.emit(
        const PositionEvent(
          PlayerPosition(playing: true, positionMs: 4000, durationMs: 200000),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      await tapMiniPlayer(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      return backend;
    }

    testWidgets('A1: Full cover Like+More and React+Chat are bare icons with no Glass pill', (tester) async {
      await openApplePlayer(tester);
      expect(find.byType(AppleMusicPlayer), findsOneWidget);

      final likeGlass = find.ancestor(
        of: find.byType(LikeButton).last,
        matching: find.byType(Glass),
      );
      expect(likeGlass, findsNothing);

      final moreGlass = find.ancestor(
        of: find.byType(PlayerMoreButton).last,
        matching: find.byType(Glass),
      );
      expect(moreGlass, findsNothing);

      final reactGlass = find.ancestor(
        of: find.byType(ReactButton).last,
        matching: find.byType(Glass),
      );
      expect(reactGlass, findsNothing);

    });

    testWidgets('Audio/Video toggle is a bare shadowed icon with no glass, as audio and as video', (tester) async {
      for (final video in [false, true]) {
        await openApplePlayer(tester, video: video);
        final toggles = find.byType(ModeToggle);
        expect(toggles, findsWidgets, reason: 'video=$video');
        expect(
          find.ancestor(of: toggles, matching: find.byType(Glass)),
          findsNothing,
          reason: 'video=$video',
        );
        expect(
          find.descendant(of: toggles, matching: find.byType(Glass)),
          findsNothing,
          reason: 'video=$video',
        );
        expect(
          find.descendant(of: find.byType(AppleMusicPlayer), matching: find.byType(LiquidGlass)),
          findsNothing,
          reason: 'video=$video',
        );
        expect(
          find.descendant(
            of: toggles,
            matching: find.byIcon(video ? CupertinoIcons.music_note : Icons.ondemand_video_rounded),
          ),
          findsWidgets,
          reason: 'video=$video',
        );
        // Over the cover or the picture, the white glyph carries its own shadow to read on any frame
        final onPicture = find.byWidgetPredicate((w) => w is ModeToggle && w.onPicture);
        if (onPicture.evaluate().isNotEmpty) {
          final icon = tester.widget<Icon>(find.descendant(of: onPicture.first, matching: find.byType(Icon)));
          expect(icon.shadows, isNotEmpty, reason: 'video=$video');
        }
      }
    });

    testWidgets('Audio/Video pill of the classic player is a flat surface that never joins a glass layer', (tester) async {
      await openApplePlayer(tester, style: PlayerStyle.classic);
      final pill = find.byType(ModePill);
      expect(pill, findsOneWidget);
      expect(find.descendant(of: pill, matching: find.byType(LiquidGlass)), findsNothing);
      final ground = find.descendant(of: pill, matching: find.byType(Glass));
      expect(ground, findsOneWidget);
      expect(GlassLayerScope.of(tester.element(ground)), isFalse);
    });

    testWidgets('A2 & A3: no LiquidGlass inside PlayerPanelStage (queue and comments)', (tester) async {
      await openApplePlayer(tester, withComments: true);

      // Queue panel: Shuffle / Repeat / Autoplay pills stay flat (no LiquidGlass)
      await tester.tap(find.byTooltip(S.upNext));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(PlayerPanelStage), findsOneWidget);
      expect(find.byType(UpNextView), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(PlayerPanelStage),
          matching: find.byType(LiquidGlass),
        ),
        findsNothing,
      );

      // Comments panel: Top / Newest pills inside ListView stay flat (no LiquidGlass)
      PlayerSheetScope.of(tester.element(find.byType(NowPlayingPage))).panel.value = NowPlayingPanel.comments;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(CommentsView), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(PlayerPanelStage),
          matching: find.byType(LiquidGlass),
        ),
        findsNothing,
      );
    });
  });

  group('A4 & A5: PlayRow flat and top-right floating More button', () {
    testWidgets('A5: PlayRow has no GlassLayer and no LiquidGlass (upright and inline)', (tester) async {
      for (final inline in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Palette.light),
            home: Scaffold(
              body: PlayRow(
                inline: inline,
                onPlay: () {},
                onShuffle: () {},
              ),
            ),
          ),
        );
        expect(
          find.descendant(
            of: find.byType(PlayRow),
            matching: find.byType(GlassLayer),
          ),
          findsNothing,
          reason: 'inline=$inline',
        );
        expect(
          find.descendant(
            of: find.byType(PlayRow),
            matching: find.byType(LiquidGlass),
          ),
          findsNothing,
          reason: 'inline=$inline',
        );
      }
    });

    testWidgets('A4: album places floating live More in AppBar on phone and wide split without covering first row', (tester) async {
      final (backend, _) = await pumpApp(tester, listen: false);
      backend.collectionResult = const CollectionPage(
        id: 'MPREb_a',
        title: 'An Album',
        kind: 'Album',
        owner: 'Zen',
        tracks: [
          MusicTrack(videoId: 's1aaaaaaaaa', title: 'Track One', artist: 'Zen', durMs: 200000, isSong: true),
        ],
      );
      backend.emit(const StateEvent(RoomSnapshot()));
      backend.emit(const LibraryEvent());
      await tester.pumpAndSettle();

      // Portrait phone
      openCollection(tester.element(find.byType(HomeShell)), id: 'MPREb_a', title: 'An Album');
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(PlayRow), matching: find.byType(MoreMenuButton)),
        findsNothing,
      );
      final appBarMore = find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(MoreMenuButton),
      );
      expect(appBarMore, findsOneWidget);
      final glass = tester.widget<Glass>(
        find.descendant(of: appBarMore, matching: find.byType(Glass)),
      );
      expect(glass.live, isTrue);
      expect(glass.squish, isTrue);
      expect(glass.pinned, isTrue);

      // Wide split (1280x800): More stays in AppBar at top-right, first song sits completely below it
      await resize(tester, 1280, 800);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(PlayRow), matching: find.byType(MoreMenuButton)),
        findsNothing,
      );
      final moreRect = tester.getRect(appBarMore);
      final firstTrack = tester.getRect(find.text('Track One'));
      expect(moreRect.bottom, lessThanOrEqualTo(firstTrack.top));
    });

    testWidgets('A4: artist places floating live More in AppBar on portrait and split', (tester) async {
      final (backend, _) = await pumpApp(tester, listen: false);
      backend.artistResult = const ArtistPage(
        id: 'UCzen',
        name: 'Zen',
        topSongs: [
          MusicTrack(videoId: 's1aaaaaaaaa', title: 'Hit', artist: 'Zen', durMs: 200000, isSong: true),
        ],
      );
      backend.emit(const StateEvent(RoomSnapshot()));
      backend.emit(const LibraryEvent());
      await tester.pumpAndSettle();

      openArtist(tester.element(find.byType(HomeShell)), 'UCzen');
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(PlayRow), matching: find.byType(MoreMenuButton)),
        findsNothing,
      );
      expect(
        find.descendant(of: find.byType(AppBar), matching: find.byType(MoreMenuButton)),
        findsOneWidget,
      );
    });
  });

  group('A6 & A7: Log error jump and Chat sheet', () {
    testWidgets('A6: log error jump pill is live refractive glass with squish, pinned', (tester) async {
      final (backend, _) = await pumpApp(tester, listen: false);
      backend.logLines = shotLog();
      backend.logInfoLines = const ['app: 2.1.1+151', 'platform: Android 14'];
      backend.emit(const StateEvent(RoomSnapshot()));
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(HomeShell))).push(
        MaterialPageRoute<void>(builder: (_) => const LogPage()),
      );
      await tester.pumpAndSettle();
      final jumpGlass = tester.widget<Glass>(
        find.ancestor(
          of: find.byKey(const ValueKey('log-error-previous')),
          matching: find.byType(Glass),
        ),
      );
      expect(jumpGlass.live, isTrue);
      expect(jumpGlass.squish, isTrue);
      expect(jumpGlass.pinned, isTrue);
    });

    testWidgets('A7: chat tray is solid (no GlassSheet) and pads messages for floating glass composer', (tester) async {
      final (backend, _) = await pumpApp(tester, listen: false);
      final room = sampleRoom();
      backend.emit(StateEvent(room));
      backend.emit(
        ChatEvent(
          room: room.room!,
          replace: true,
          messages: [
            ChatMessage(
              id: 1,
              by: 'other',
              name: 'Bob',
              text: 'Hello there',
              at: DateTime.now().millisecondsSinceEpoch,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      showChatSheet(tester.element(find.byType(HomeShell)));
      await tester.pumpAndSettle();

      expect(find.byType(ChatSheet), findsOneWidget);
      expect(find.byType(GlassSheet), findsNothing);
      final list = tester.widget<ListView>(
        find.descendant(of: find.byType(ChatSheet), matching: find.byType(ListView)).first,
      );
      final pad = list.padding! as EdgeInsets;
      expect(pad.bottom, greaterThanOrEqualTo(60));
    });
  });

  group('B: iOS 27 Search field', () {
    testWidgets('uses flat GlassField with no live glass, and re-tapping Search focuses field', (tester) async {
      final (backend, _) = await pumpApp(tester, listen: false);
      backend.emit(const StateEvent(RoomSnapshot()));
      backend.emit(const LibraryEvent());
      await tester.pumpAndSettle();

      // First tap on Search opens the tab without forcing the keyboard up
      await tester.tap(find.byTooltip(S.tabSearch));
      await tester.pumpAndSettle();
      expect(find.byType(SearchPage), findsOneWidget);
      expect(
        find.descendant(of: find.byType(SearchPage), matching: find.byType(GlassField)),
        findsOneWidget,
      );
      final liveGlassInSearch = find.descendant(
        of: find.byType(SearchPage),
        matching: find.byWidgetPredicate((w) => w is Glass && w.live),
      );
      expect(liveGlassInSearch, findsNothing);

      final field = tester.widget<TextField>(
        find.descendant(of: find.byType(SearchPage), matching: find.byType(TextField)),
      );
      expect(field.focusNode?.hasFocus ?? false, isFalse);

      // Re-tapping Search while already on Search focuses the field (opens keyboard)
      await tester.tap(find.byTooltip(S.tabSearch));
      await tester.pumpAndSettle();
      expect(field.focusNode?.hasFocus ?? false, isTrue);
    });
  });

  group('C: iOS 27 anchored song & collection menus + fallback W log', () {
    testWidgets('song menu opens as anchored glass menu with 3 borderless quick buttons, album subtitle, and Apple order', (tester) async {
      final (backend, _) = await pumpApp(tester, listen: false);
      backend.searchResults = const [
        MusicTrack(
          videoId: 'abc12345678',
          title: 'Just Tonight',
          artist: 'Jimmy Eat World',
          album: 'Futures',
          durMs: 200000,
          isSong: true,
        ),
      ];
      backend.emit(const StateEvent(RoomSnapshot()));
      backend.emit(const LibraryEvent());
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip(S.tabSearch));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'futures');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      // Tap "…" on the track row
      await tester.tap(find.byIcon(CupertinoIcons.ellipsis).first);
      await tester.pumpAndSettle();

      expect(find.byType(ActionSheet), findsNothing);
      expect(find.byType(GlassMenuBody<String>), findsOneWidget);
      // Real glass once it stands, flat while it grows in (refracting each frame of the opening is what costs)
      final menuGlass = tester.widget<Glass>(
        find.descendant(of: find.byType(GlassMenuBody<String>), matching: find.byType(Glass)).first,
      );
      expect(menuGlass.live, isTrue);
      expect(menuGlass.deferTransition, isTrue);
      // No duplicate song header inside floating menu
      expect(find.text('Just Tonight'), findsOneWidget);

      // 3 quick actions at top (Download, Like, Share) — all at the same Y, above Add to playlist
      final dlY = tester.getTopLeft(find.byKey(const ValueKey('menu-download'))).dy;
      final likeY = tester.getTopLeft(find.byKey(const ValueKey('menu-like'))).dy;
      final shareY = tester.getTopLeft(find.byKey(const ValueKey('menu-share'))).dy;
      expect(dlY, closeTo(likeY, 1));
      expect(likeY, closeTo(shareY, 1));

      // Apple grouping order: Add to playlist -> Play next -> Add to queue -> Go to album (with subtitle) -> Go to artist -> Song info -> Not interested
      final order = [
        'menu-playlist',
        'menu-next',
        'menu-end',
        'menu-album',
        'menu-artist',
        'menu-info',
        'menu-blocked',
      ];
      for (var i = 0; i < order.length - 1; i++) {
        expect(
          tester.getTopLeft(find.byKey(ValueKey(order[i]))).dy,
          lessThan(tester.getTopLeft(find.byKey(ValueKey(order[i + 1]))).dy),
          reason: '${order[i]} must sit above ${order[i + 1]}',
        );
      }
      expect(find.text('Futures'), findsWidgets);
    });

    testWidgets('the anchored menu stays above the mini player while the bars are open', (tester) async {
      final (backend, _) = await pumpApp(tester, listen: false);
      // A phone held upright: below the row there is not room for the whole menu, so it is held up by the bars
      await resize(tester, 393, 700);
      backend.searchResults = const [
        MusicTrack(videoId: 'clear123456', title: 'Clear Of It', artist: 'Artist', album: 'An Album', durMs: 180000, isSong: true),
      ];
      backend.emit(StateEvent(sampleRoom()));
      backend.emit(const LibraryEvent());
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(S.tabSearch));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'clear');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(CupertinoIcons.ellipsis).first);
      await tester.pumpAndSettle();
      final menu = find.byType(GlassMenuBody<String>);
      expect(menu, findsOneWidget);
      expect(tester.getRect(menu).bottom, lessThanOrEqualTo(tester.getRect(find.byType(MiniPlayer)).top));
    });

    testWidgets('long-pressing a TrackTile opens the anchored menu at the finger', (tester) async {
      final (backend, _) = await pumpApp(tester, listen: false);
      backend.searchResults = const [
        MusicTrack(
          videoId: 'long1234567',
          title: 'Hold Me',
          artist: 'Artist',
          durMs: 180000,
          isSong: true,
        ),
      ];
      backend.emit(const StateEvent(RoomSnapshot()));
      backend.emit(const LibraryEvent());
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip(S.tabSearch));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'hold');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      await tester.longPress(find.byType(TrackTile).first);
      await tester.pumpAndSettle();
      expect(find.byType(GlassMenuBody<String>), findsOneWidget);
      expect(find.byKey(const ValueKey('menu-playlist')), findsOneWidget);
    });

    testWidgets('logs W with reason=tv when falling back to sheet on TV', (tester) async {
      final logs = <String>[];
      AppLog.attach(
        (line, {tag = 'ui', level}) async =>
            logs.add('${level?.letter} [$tag] $line'),
      );
      addTearDown(() => AppLog.attach((_, {tag = '', level}) async {}));

      final (backend, _) = await pumpApp(
        tester,
        listen: false,
        prefs: const {'tv_mode': 'on'},
      );
      addTearDown(() {
        Tv.mode = TvMode.auto;
        Tv.device = false;
      });
      await resize(tester, 1920, 1080);
      backend.collectionResult = const CollectionPage(
        id: 'MPREb_tv',
        title: 'Secret Album Title',
        kind: 'Album',
        owner: 'Zen',
        tracks: [
          MusicTrack(videoId: 'tv111111111', title: 'Secret Song', artist: 'Zen', durMs: 200000, isSong: true),
        ],
      );
      backend.emit(const StateEvent(RoomSnapshot()));
      backend.emit(const LibraryEvent());
      await tester.pumpAndSettle();

      openCollection(tester.element(find.byType(HomeShell)), id: 'MPREb_tv', title: 'Secret Album Title');
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip(S.showMore).last);
      await tester.pumpAndSettle();
      expect(find.byType(ActionSheet), findsOneWidget);
      expect(logs, contains('W [ui] song menu fell back to sheet: reason=tv'));
      expect(logs.any((l) => l.contains('Secret')), isFalse);
    });

    Future<FakeBackend> searchOneSong(WidgetTester tester, {required Size size}) async {
      final (backend, _) = await pumpApp(tester, listen: false);
      await resize(tester, size.width, size.height);
      backend.searchResults = const [
        MusicTrack(
          videoId: 'tall1234567',
          title: 'Private Title',
          artist: 'Artist',
          album: 'Private Album',
          durMs: 180000,
          isSong: true,
        ),
      ];
      backend.emit(const StateEvent(RoomSnapshot()));
      backend.emit(const LibraryEvent());
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip(S.tabSearch));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'tall');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      return backend;
    }

    testWidgets('a phone on its side keeps the anchored menu, capped to the screen and scrolling, with no W', (tester) async {
      final logs = <String>[];
      AppLog.attach(
        (line, {tag = 'ui', level}) async =>
            logs.add('${level?.letter} [$tag] $line'),
      );
      addTearDown(() => AppLog.attach((_, {tag = '', level}) async {}));

      await searchOneSong(tester, size: const Size(844, 390));
      await tester.tap(find.byIcon(CupertinoIcons.ellipsis).first);
      await tester.pumpAndSettle();
      expect(find.byType(ActionSheet), findsNothing);
      final menu = find.byType(GlassMenuBody<String>);
      expect(menu, findsOneWidget);
      expect(tester.getRect(menu).top, greaterThanOrEqualTo(0));
      expect(tester.getRect(menu).bottom, lessThanOrEqualTo(390));
      expect(logs.where((l) => l.contains('fell back')), isEmpty);

      // The last line is reached by scrolling inside the menu
      final last = find.byKey(const ValueKey('menu-blocked'));
      await tester.dragUntilVisible(
        last,
        find.descendant(of: menu, matching: find.byType(Scrollable)).first,
        const Offset(0, -80),
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(last).bottom, lessThanOrEqualTo(390));
    });

    testWidgets('logs W with reason=too-tall when the screen cannot hold the quick row and 3 lines', (tester) async {
      final logs = <String>[];
      AppLog.attach(
        (line, {tag = 'ui', level}) async =>
            logs.add('${level?.letter} [$tag] $line'),
      );
      addTearDown(() => AppLog.attach((_, {tag = '', level}) async {}));
      // A phone on its side with the largest text: the quick row and three lines are taller than the screen
      await resize(tester, 844, 390);
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Palette.light),
          home: Scaffold(
            body: Center(
              child: Builder(
                builder: (ctx) => TextButton(
                  onPressed: () => showAnchoredMenu(
                    ctx,
                    lines: const [
                      MenuLine('download', CupertinoIcons.arrow_down_circle, 'Download', short: 'Download'),
                      MenuLine('like', CupertinoIcons.heart, 'Like', short: 'Like'),
                      MenuLine('share', CupertinoIcons.share, 'Share', short: 'Share'),
                      MenuLine('playlist', CupertinoIcons.text_badge_plus, 'Add to playlist'),
                      MenuLine('next', Icons.playlist_play_rounded, 'Play next'),
                      MenuLine('end', CupertinoIcons.list_bullet, 'Add to queue'),
                      MenuLine('info', CupertinoIcons.info_circle, 'Song info'),
                    ],
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(ActionSheet), findsOneWidget);
      expect(find.byType(GlassMenuBody<String>), findsNothing);
      expect(logs, contains('W [ui] song menu fell back to sheet: reason=too-tall'));
    });

    testWidgets('logs W with reason=no-anchor when context has no RenderBox anchor', (tester) async {
      final logs = <String>[];
      AppLog.attach(
        (line, {tag = 'ui', level}) async =>
            logs.add('${level?.letter} [$tag] $line'),
      );
      addTearDown(() => AppLog.attach((_, {tag = '', level}) async {}));

      late BuildContext noBoxContext;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Palette.light),
          home: Scaffold(
            body: Builder(
              builder: (ctx) {
                noBoxContext = ctx;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      // Force no-anchor by calling showAnchoredMenu from an Element whose RenderObject is a RenderSliver / or unattached:
      // Use a SliverToBoxAdapter builder context (RenderObject is RenderSliver, not RenderBox).
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Palette.light),
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                SliverLayoutBuilder(
                  builder: (ctx, _) {
                    noBoxContext = ctx;
                    return const SliverToBoxAdapter(child: SizedBox(height: 10));
                  },
                ),
              ],
            ),
          ),
        ),
      );
      showAnchoredMenu(
        noBoxContext,
        lines: const [MenuLine('a', CupertinoIcons.info_circle, 'Info')],
      );
      await tester.pumpAndSettle();
      expect(find.byType(ActionSheet), findsOneWidget);
      expect(logs, contains('W [ui] song menu fell back to sheet: reason=no-anchor'));
    });
  });
}
