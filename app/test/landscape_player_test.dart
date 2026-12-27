import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/app_settings.dart' show PlayerStyle;
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/music_models.dart' show Lyrics;
import 'package:sapoche/strings.dart';
import 'package:sapoche/theme/theme.dart';
import 'package:sapoche/ui/player/centred_player.dart';
import 'package:sapoche/ui/player/landscape_player.dart';
import 'package:sapoche/ui/player/lyrics_view.dart';
import 'package:sapoche/ui/player/spotify_player.dart' show PlayerCards;
import 'package:sapoche/ui/player/parts.dart' show NowPlayingPanel, PlayerToolbar, TransportRow;
import 'package:sapoche/ui/player/up_next_view.dart';
import 'package:sapoche/ui/player_sheet.dart';
import 'package:sapoche/ui/widgets/fade_mask.dart';
import 'package:sapoche/ui/widgets/playback_bar.dart';
import 'package:sapoche/ui/widgets/meta_line.dart';
import 'package:sapoche/ui/widgets/queue_handle.dart';
import 'package:sapoche/ui/widgets/track_tile.dart';
import 'package:sapoche/ui/widgets/whole_pixel_clip.dart';

import 'fake_backend.dart';
import 'player_panels_test.dart' show openPanel;
import 'pump_app.dart';

/// Opens the player in [style] and turns the window to [width] x [height] dp at [ratio] device pixels to the dp.
Future<FakeBackend> openOnSide(
  WidgetTester tester,
  PlayerStyle style,
  double width,
  double height, {
  double ratio = 2,
  bool video = false,
  bool solo = false,
  double textScale = 1,
  Lyrics? lyrics,
}) async {
  tester.platformDispatcher.clearTextScaleFactorTestValue();
  final (backend, _) = await pumpApp(
    tester,
    prefs: {'player_style': style.name},
  );
  backend.lyricsResult = lyrics;
  AppLog.attach(backend.note);
  addTearDown(() => AppLog.attach((_, {tag = '', level}) async {}));
  backend.emit(StateEvent(sampleRoom(video: video, solo: solo)));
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
  // What the upright pages do with large print is not for here
  expect(tester.takeException(), isNull, reason: 'upright');
  if (textScale != 1) {
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
  }
  // After the app is up: it sets a ratio of its own
  tester.view.devicePixelRatio = ratio;
  tester.view.physicalSize = Size(width * ratio, height * ratio);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  return backend;
}

/// The player laid out on its side, or as the one column in the middle that the full cover has in a big window.
final sideways = find.byWidgetPredicate((w) => w is LandscapePlayer || w is CentredPlayer);

/// Shows [panel], as its button or its card does.
Future<void> show(WidgetTester tester, NowPlayingPanel panel) async {
  PlayerSheetScope.of(tester.element(sideways))
          .panel
          .value =
      panel;
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

bool onWholePixel(double v, double ratio) =>
    ((v * ratio) - (v * ratio).roundToDouble()).abs() < 1e-6;

void main() {
  group('the shape of the window', () {
    test('three tiers: a phone, a tablet or a small window, a wide computer screen', () {
      expect(landscapeTierFor(const Size(844, 390)), LandscapeTier.s);
      expect(landscapeTierFor(const Size(640, 360)), LandscapeTier.s);
      expect(landscapeTierFor(const Size(1024, 768)), LandscapeTier.m);
      expect(landscapeTierFor(const Size(1366, 1024)), LandscapeTier.m);
      expect(landscapeTierFor(const Size(1280, 720)), LandscapeTier.m);
      expect(landscapeTierFor(const Size(1440, 900)), LandscapeTier.l);
      expect(landscapeTierFor(const Size(1920, 1080)), LandscapeTier.l);
    });

    test(
      'on its side only when wide enough and tall enough for the controls',
      () {
        expect(
          playerIsLandscape(const Size(844, 390), EdgeInsets.zero),
          isTrue,
        );
        expect(
          playerIsLandscape(const Size(540, 360), EdgeInsets.zero),
          isFalse,
        );
        expect(
          playerIsLandscape(const Size(390, 844), EdgeInsets.zero),
          isFalse,
        );
        expect(
          playerIsLandscape(
            const Size(700, 300),
            const EdgeInsets.only(top: 24),
          ),
          isFalse,
        );
      },
    );

    test('the cards of a phone: an open panel puts a cover as tall as the window beside it', () {
      final f = LandscapeFrame(const Size(844, 390), EdgeInsets.zero);
      final z = CardsLandscape.of(f, inRoom: false, ratio: 3, panel: true);
      expect(z.cover, isNotNull);
      expect(z.cover!.height, closeTo(f.content.height, 1));
      expect(z.cards.left, greaterThan(z.cover!.right));
      expect(
        CardsLandscape.of(
          LandscapeFrame(const Size(1180, 820), EdgeInsets.zero),
          inRoom: false,
          ratio: 2,
          panel: true,
        ).cover,
        isNull,
        reason: 'a wide face keeps its cover',
      );
    });

    test('a panel of the cards on a tablet moves the face to the left as it is', () {
      for (final size in [const Size(1205, 753), const Size(1180, 820), const Size(1366, 1024)]) {
        final f = LandscapeFrame(size, EdgeInsets.zero);
        CardsLandscape at(bool panel) => CardsLandscape.of(f, inRoom: false, ratio: 2, panel: panel);
        final shut = at(false), open = at(true);
        expect(open.face.size, shut.face.size, reason: '$size');
        expect(open.face.left, lessThan(shut.face.left), reason: '$size');
        expect(open.cards.left, greaterThan(open.face.right), reason: '$size');
        expect(open.cards.width, greaterThan(shut.cards.width), reason: '$size');
        expect(open.cards.right, lessThanOrEqualTo(f.content.right + 1), reason: '$size');
      }
    });

    test('the full cover runs from the left edge to the foot, its right edge on a whole pixel', () {
      for (final ratio in [1.7125, 2.625, 3.0]) {
        final z = FullLandscape.of(
          LandscapeFrame(const Size(1180, 820), EdgeInsets.zero),
          ratio: ratio,
        );
        expect(z.bleed.left, 0);
        expect(z.bleed.top, 0);
        expect(z.bleed.bottom, 820, reason: 'to the foot of the window');
        expect(onWholePixel(z.bleed.right, ratio), isTrue, reason: '$ratio');
        expect(z.controls.left, greaterThan(z.bleed.right));
      }
    });

    test('the full cover leaves air at the right edge, past the margin', () {
      for (final (size, air) in [
        (const Size(844, 390), 32.0),
        (const Size(1280, 800), 64.0),
      ]) {
        final z = FullLandscape.of(LandscapeFrame(size, EdgeInsets.zero), ratio: 1);
        expect(size.width - z.panel.right, greaterThanOrEqualTo(air), reason: '$size');
        expect(size.width - z.controls.right, greaterThanOrEqualTo(air), reason: '$size');
      }
    });

    test('the full cover keeps a whole gap before the controls and the lyrics, a camera at the left or not', () {
      for (final (size, pad) in [
        // Sharp SH-51G on its side, its camera at the left
        (const Size(891.4, 411.4), const EdgeInsets.only(left: 39.6, bottom: 24)),
        (const Size(844, 390), EdgeInsets.zero),
        (const Size(640, 360), EdgeInsets.zero),
        (const Size(1280, 800), EdgeInsets.zero),
      ]) {
        final f = LandscapeFrame(size, pad);
        final z = FullLandscape.of(f, ratio: 2.625);
        expect(z.controls.left - z.bleed.right, greaterThanOrEqualTo(f.gap - 0.5), reason: '$size');
        expect(z.panel.left - z.bleed.right, greaterThanOrEqualTo(f.gap - 0.5), reason: '$size');
        expect(z.controls.width, greaterThanOrEqualTo(280), reason: '$size');
        expect(z.bleed.right, greaterThanOrEqualTo(size.height * 0.8 - 0.5), reason: '$size: the cover stays big');
      }
      // The controls keep their whole width on a phone
      final phone = FullLandscape.of(
        LandscapeFrame(const Size(891.4, 411.4), const EdgeInsets.only(left: 39.6, bottom: 24)),
        ratio: 2.625,
      );
      expect(phone.controls.width, closeTo(380, 0.5));
    });

    // Owner 2026-12-22 on the SH-51G: the rows sat too close together
    for (final (w, h, pad, least) in [
      (891.4, 411.4, const FakeViewPadding(left: 104, bottom: 63), 10.0),
      (640.0, 360.0, FakeViewPadding.zero, 2.0),
    ]) {
      testWidgets('the full cover on its side at ${w.toInt()}x${h.toInt()} spaces its rows by the room, unscaled', (tester) async {
        addTearDown(tester.view.reset);
        tester.view.padding = pad;
        await openOnSide(tester, PlayerStyle.appleMusic, w, h, ratio: 2.625);
        final bar = tester.getRect(find.byType(PlaybackBar));
        final buttons = tester.getRect(find.byType(TransportRow));
        expect(buttons.top - bar.bottom, greaterThanOrEqualTo(least));
        final tools = tester.getRect(find.byType(PlayerToolbar));
        final z = FullLandscape.of(
          LandscapeFrame(Size(w, h), EdgeInsets.fromLTRB(pad.left / 2.625, 0, 0, pad.bottom / 2.625)),
          ratio: 2.625,
        );
        expect(tools.width, closeTo(z.controls.width, 1), reason: 'not scaled down to fit');
        expect(tester.takeException(), isNull);
      });
    }

    test('the cards: two columns of them on a wide screen, one on a phone', () {
      expect(
        CardsLandscape.of(
          LandscapeFrame(const Size(844, 390), EdgeInsets.zero),
          inRoom: false,
          ratio: 3,
        ).twoColumns,
        isFalse,
      );
      expect(
        CardsLandscape.of(
          LandscapeFrame(const Size(1920, 1080), EdgeInsets.zero),
          inRoom: false,
          ratio: 1,
        ).twoColumns,
        isTrue,
      );
    });
  });

  group('every style at every size', () {
    for (final style in PlayerStyle.values) {
      for (final (w, h) in [
        (844.0, 390.0),
        (640.0, 360.0),
        (1024.0, 768.0),
        (1180.0, 820.0),
        (1366.0, 1024.0),
        (1280.0, 720.0),
        (1920.0, 1080.0),
      ]) {
        testWidgets(
          '${style.name} ${w}x$h: nothing spills, with the cover, the lyrics, the queue, a video',
          (tester) async {
            addTearDown(tester.view.reset);
            await openOnSide(tester, style, w, h);
            expect(tester.takeException(), isNull, reason: 'cover');
            expect(sideways, findsOneWidget);
            for (final panel in [
              NowPlayingPanel.lyrics,
              NowPlayingPanel.upNext,
              NowPlayingPanel.comments,
            ]) {
              await show(tester, panel);
              expect(tester.takeException(), isNull, reason: '$panel');
              // The cover never gives way to a panel
              expect(
                find.byType(CoverSlot),
                findsOneWidget,
                reason: '$panel: the cover is not gone',
              );
            }
            await show(tester, NowPlayingPanel.cover);
          },
        );
      }
      testWidgets('${style.name} 640x360: the panels in large print', (
        tester,
      ) async {
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await openOnSide(tester, style, 640, 360, textScale: 1.3);
        for (final panel in [
          NowPlayingPanel.lyrics,
          NowPlayingPanel.upNext,
          NowPlayingPanel.comments,
        ]) {
          await show(tester, panel);
          expect(tester.takeException(), isNull, reason: '$panel');
        }
      });
      for (final (w, h, solo) in [
        (732.0, 360.0, true),
        (1024.0, 768.0, false),
      ]) {
        testWidgets(
          '${style.name} ${w}x$h: a video in large print${solo ? ', out of a room' : ''}',
          (tester) async {
            addTearDown(tester.view.reset);
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );
            await openOnSide(
              tester,
              style,
              w,
              h,
              video: true,
              solo: solo,
              textScale: 1.3,
            );
            expect(tester.takeException(), isNull);
            expect(sideways, findsOneWidget);
          },
        );
      }
    }
  });

  group('no line across', () {
    // A phone's window of whole device pixels at each ratio (the second is the SH-51G)
    for (final (ratio, w, h) in [(1.7125, 1500, 700), (2.625, 2340, 1080)]) {
      testWidgets(
        'the full cover\'s mask ends on whole pixels and leaves its last columns undrawn at $ratio',
        (tester) async {
          addTearDown(tester.view.reset);
          await openOnSide(
            tester,
            PlayerStyle.appleMusic,
            w / ratio,
            h / ratio,
            ratio: ratio,
          );
          expect(tester.takeException(), isNull);
          final masks = find.descendant(
            of: find.byType(LandscapePlayer),
            matching: find.byType(FadeMask),
          );
          final bleed = masks
              .evaluate()
              .map((e) => e.renderObject! as RenderBox)
              .where((r) => r.size.height > 300)
              .toList();
          expect(bleed, isNotEmpty);
          for (final box in bleed) {
            final at = box.localToGlobal(Offset.zero);
            for (final v in [at.dx, at.dy, box.size.width, box.size.height]) {
              expect(onWholePixel(v, ratio), isTrue, reason: '$v at $ratio');
            }
          }
          final clip = find.descendant(
            of: masks.first,
            matching: find.byType(WholePixelClip),
          );
          expect(clip, findsWidgets);
          expect(
            tester.widget<WholePixelClip>(clip.first).axis,
            Axis.horizontal,
          );
          // Beside a panel the cover stays sharp, its last columns left undrawn as well
          await openPanel(tester, S.lyrics);
          expect(tester.takeException(), isNull);
          expect(
            find.descendant(
              of: masks.first,
              matching: find.byType(ImageFiltered),
            ),
            findsNothing,
          );
          expect(
            tester
                .widget<WholePixelClip>(
                  find
                      .descendant(
                        of: masks.first,
                        matching: find.byType(WholePixelClip),
                      )
                      .first,
                )
                .axis,
            Axis.horizontal,
          );
        },
      );
    }

    testWidgets(
      'the cover beside a panel of the cards stands on whole pixels',
      (tester) async {
        addTearDown(tester.view.reset);
        await openOnSide(
          tester,
          PlayerStyle.spotify,
          2340 / 2.625,
          1080 / 2.625,
          ratio: 2.625,
        );
        await show(tester, NowPlayingPanel.lyrics);
        final cover = tester.getRect(find.byType(CoverSlot));
        for (final v in [cover.left, cover.top]) {
          expect(onWholePixel(v, 2.625), isTrue, reason: '$v');
        }
      },
    );
  });

  group('a notch', () {
    for (final style in PlayerStyle.values) {
      testWidgets(
        '${style.name}: the controls keep clear of a notch at the left, the full cover runs under it',
        (tester) async {
          addTearDown(tester.view.reset);
          await openOnSide(tester, style, 844, 390);
          tester.view.padding = const FakeViewPadding(left: 48 * 2);
          tester.view.viewPadding = const FakeViewPadding(left: 48 * 2);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          expect(tester.takeException(), isNull);
          expect(
            tester.getRect(find.byTooltip(S.close)).left,
            greaterThanOrEqualTo(48),
          );
          expect(
            tester.getRect(find.byType(PlaybackBar)).left,
            greaterThanOrEqualTo(48),
          );
          if (style == PlayerStyle.appleMusic) {
            final masks = find.descendant(
              of: find.byType(LandscapePlayer),
              matching: find.byType(FadeMask),
            );
            expect(tester.getRect(masks.first).left, 0);
          } else {
            expect(
              tester.getRect(find.byType(CoverSlot)).left,
              greaterThanOrEqualTo(48),
            );
          }
        },
      );
    }
  });

  group('the buttons of each look', () {
    testWidgets('full cover: a phone on its side keeps the icons of its foot', (
      tester,
    ) async {
      addTearDown(tester.view.reset);
      await openOnSide(tester, PlayerStyle.appleMusic, 844, 390);
      for (final label in [S.lyrics, S.playOn, S.upNext]) {
        expect(
          find.descendant(
            of: find.byType(LandscapePlayer),
            matching: find.byTooltip(label),
          ),
          findsOneWidget,
          reason: label,
        );
      }
    });

    testWidgets(
      'cards: shuffle on the face, and a touch on the lyrics card opens the lyrics',
      (tester) async {
        addTearDown(tester.view.reset);
        await openOnSide(tester, PlayerStyle.spotify, 844, 390, lyrics: const Lyrics(plain: 'words'));
        expect(
          find.descendant(
            of: find.byType(LandscapePlayer),
            matching: find.byTooltip(S.shuffle),
          ),
          findsOneWidget,
        );
        await tester.tap(
          find
              .descendant(
                of: find.byType(LandscapePlayer),
                matching: find.text(S.lyrics),
              )
              .first,
        );
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(LyricsView), findsOneWidget);
        expect(find.byType(CoverSlot), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('the panels', () {
    for (final solo in [false, true]) {
      testWidgets(
        'the queue beside the full cover says "Up next" once, says which song is next with no wash behind it, and has its buttons as icons (solo: $solo)',
        (tester) async {
          addTearDown(tester.view.reset);
          await openOnSide(tester, PlayerStyle.appleMusic, 1440, 900, solo: solo);
          await show(tester, NowPlayingPanel.upNext);
          final column = find.byType(UpNextView);
          expect(
            find.descendant(of: column, matching: find.text(S.upNext)),
            findsOneWidget,
          );
          // "Next" starts the line under the first song only
          expect(
            find.descendant(
              of: column,
              matching: find.byWidgetPredicate(
                (w) => w is MetaLine && w.lead == S.playsNext,
              ),
            ),
            findsOneWidget,
          );
          // The accent behind the first row read as a focus that would not go away (owner, 2026-12-24)
          final accent = tester.element(column).palette.primary;
          expect(
            find.descendant(
              of: find.descendant(of: column, matching: find.byType(CustomScrollView)),
              matching: find.byWidgetPredicate((w) {
                final look = w is DecoratedBox ? w.decoration : null;
                final color = look is BoxDecoration ? look.color : null;
                return color != null && color.a > 0 && color.withValues(alpha: 1) == accent.withValues(alpha: 1);
              }),
            ),
            findsNothing,
          );
          expect(
            find.descendant(of: column, matching: find.byTooltip(S.shuffle)),
            findsOneWidget,
          );
          // Icons alone: no words beside them
          expect(
            find.descendant(of: column, matching: find.text(S.shuffle)),
            findsNothing,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }

    /// A person alone, a queue of two songs and three that autoplay lined up after them.
    RoomSnapshot aloneWithAutoplay() {
      final base = sampleRoom(local: true, songs: 3);
      return RoomSnapshot(
        you: base.you,
        phase: 'playing',
        queue: [
          ...base.queue,
          for (var i = 0; i < 3; i++)
            QueueEntry(id: 'auto$i', videoId: 'autovideo$i', title: 'Auto $i', artist: 'Radio', durMs: 180000, addedBy: base.you ?? '', auto: true),
        ],
      );
    }

    Finder grip(String title) => find.descendant(
      of: find.ancestor(of: find.text(title), matching: find.byType(TrackTile)),
      matching: find.byType(QueueHandle),
    );

    for (final style in PlayerStyle.values) {
      for (final kind in [PointerDeviceKind.stylus, PointerDeviceKind.mouse]) {
        testWidgets('on a tablet the grips stay with a ${kind.name} about, and a finger drags one (${style.name})', (tester) async {
          addTearDown(tester.view.reset);
          final backend = await openOnSide(tester, style, 1138, 900);
          backend.emit(StateEvent(aloneWithAutoplay()));
          await tester.pump(const Duration(milliseconds: 400));
          await show(tester, NowPlayingPanel.upNext);
          // The pen of the tablet, or the touchpad of its cover, was over the screen once and stays known to Flutter
          final pen = await tester.createGesture(kind: kind, pointer: 9);
          await pen.addPointer(location: const Offset(4, 4));
          addTearDown(pen.removePointer);
          backend.emit(StateEvent(aloneWithAutoplay()));
          await tester.pump(const Duration(milliseconds: 400));
          for (final title in ['Song 1', 'Song 2', 'Auto 0', 'Auto 1', 'Auto 2']) {
            expect(grip(title), findsOneWidget, reason: title);
          }
          final step = tester.getSize(find.ancestor(of: find.text('Auto 0'), matching: find.byType(TrackTile))).height / 5;
          final hand = await tester.startGesture(tester.getCenter(grip('Auto 0')));
          await tester.pump(const Duration(milliseconds: 50));
          for (var i = 0; i < 6; i++) {
            await hand.moveBy(Offset(0, step));
            await tester.pump(const Duration(milliseconds: 20));
          }
          await hand.up();
          for (var i = 0; i < 4; i++) {
            await tester.pump(const Duration(milliseconds: 150));
          }
          expect(backend.calls, contains('move auto0 4'));
          await tester.pump(const Duration(seconds: 10));
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('on a computer the grip shows only under the mouse', (tester) async {
      addTearDown(tester.view.reset);
      final backend = await openOnSide(tester, PlayerStyle.appleMusic, 1440, 900);
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse, pointer: 9);
      await mouse.addPointer(location: const Offset(4, 4));
      backend.emit(StateEvent(aloneWithAutoplay()));
      await tester.pump(const Duration(milliseconds: 400));
      await show(tester, NowPlayingPanel.upNext);
      expect(grip('Auto 0'), findsNothing);
      await mouse.moveTo(tester.getCenter(find.text('Auto 0')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(grip('Auto 0'), findsOneWidget);
      expect(grip('Auto 1'), findsNothing);
      await mouse.removePointer();
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('the cards give way to the panel, which goes back to them', (
      tester,
    ) async {
      addTearDown(tester.view.reset);
      await openOnSide(tester, PlayerStyle.spotify, 1180, 820);
      await show(tester, NowPlayingPanel.lyrics);
      expect(find.byType(LyricsView), findsOneWidget);
      expect(find.byType(CoverSlot), findsOneWidget);
      await tester.tap(find.text(S.showLess));
      // The panel fades out beside the cards coming back, and is gone once it has
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.byType(LyricsView), findsNothing);
    });

    for (final style in PlayerStyle.values) {
      for (final (w, h) in [(844.0, 390.0), (1024.0, 768.0)]) {
        final keeps = style == PlayerStyle.spotify && w > 900;
        testWidgets(
          '${style.name} ${w}x$h: the lyrics stand right of a cover as large as before, over a short row of controls',
          (tester) async {
            addTearDown(tester.view.reset);
            await openOnSide(tester, style, w, h);
            final before = tester.getRect(find.byType(CoverSlot));
            await show(tester, NowPlayingPanel.lyrics);
            expect(tester.takeException(), isNull);
            final lyrics = tester.getRect(find.byType(LyricsView));
            final cover = tester.getRect(find.byType(CoverSlot));
            expect(lyrics.left, greaterThan(cover.left + cover.width / 2));
            expect(find.byType(ImageFiltered), findsNothing, reason: 'sharp');
            if (style == PlayerStyle.appleMusic && w > 900) {
              expect(cover.size, before.size, reason: 'moved as it is');
              expect(cover.left, lessThan(before.left));
            } else if (style != PlayerStyle.spotify) {
              expect(cover.size.width, closeTo(before.width, 1), reason: 'not shrunk');
              expect(cover.top, closeTo(before.top, 1));
              expect(cover.left, lessThanOrEqualTo(before.left), reason: 'to the left for the panel');
            } else if (!keeps) {
              expect(cover.height, greaterThan(before.height));
            }
            expect(find.byType(PlaybackBar), findsOneWidget);
            if (keeps) return;
            // The lit Lyrics under the panel goes back
            final lit = find.descendant(
              of: sideways,
              matching: find.byTooltip(S.lyrics),
            );
            expect(lit, findsOneWidget);
            await tester.tap(lit);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 400));
            expect(find.byType(LyricsView), findsNothing);
            expect(tester.getRect(find.byType(CoverSlot)), before);
          },
        );
      }
    }

    testWidgets(
      'the comments open beside the cover and their lit button closes them',
      (tester) async {
        addTearDown(tester.view.reset);
        await openOnSide(tester, PlayerStyle.spotify, 844, 390);
        await show(tester, NowPlayingPanel.comments);
        expect(tester.takeException(), isNull);
        expect(find.byType(CoverSlot), findsOneWidget);
        await openPanel(tester, S.youtubeComments);
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(PlayerCards), findsOneWidget, reason: 'the cards are back');
      },
    );
  });

  group('the diary', () {
    testWidgets('says the layout once, and again when it changes', (
      tester,
    ) async {
      addTearDown(tester.view.reset);
      final backend = await openOnSide(tester, PlayerStyle.spotify, 851, 393);
      const line = 'player landscape: tier=S look=cards 851x393 side=none';
      expect(backend.notes.where((n) => n == line), hasLength(1));
      backend.emit(StateEvent(sampleRoom(phase: 'paused')));
      await tester.pump();
      expect(backend.notes.where((n) => n == line), hasLength(1));
      await show(tester, NowPlayingPanel.upNext);
      expect(backend.notes, contains('player landscape: tier=S look=cards 851x393 side=panel'));
      tester.view.physicalSize = const Size(1921 * 2, 1081 * 2);
      await tester.pump();
      expect(
        backend.notes,
        contains('player landscape: tier=L look=cards 1921x1081 side=panel'),
      );
      expect(backend.notes.join('\n'), isNot(contains('Song 0')));
    });

    testWidgets('says why a short window keeps the upright player', (
      tester,
    ) async {
      addTearDown(tester.view.reset);
      final backend = await openOnSide(tester, PlayerStyle.appleMusic, 701, 270);
      expect(tester.takeException(), isNull);
      expect(find.byType(LandscapePlayer), findsNothing);
      expect(
        backend.notes,
        contains(
          'player landscape too short: 701x270, using the upright player',
        ),
      );
    });
  });
}
