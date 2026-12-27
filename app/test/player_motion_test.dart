import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/app_settings.dart' show PlayerStyle;
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/calm.dart';
import 'package:sapoche/data/models.dart' show PlayerPosition;
import 'package:sapoche/ui/player/centred_player.dart';
import 'package:sapoche/ui/player/player_stage.dart' show PlayerPanelStage;
import 'package:sapoche/ui/player/spotify_panels.dart';
import 'package:sapoche/ui/player/lyrics_view.dart';
import 'package:sapoche/ui/player/parts.dart' show NowPlayingPanel;
import 'package:sapoche/ui/player/player_motion.dart';
import 'package:sapoche/ui/player/rising_panel.dart';
import 'package:sapoche/ui/player/up_next_view.dart';
import 'package:sapoche/ui/player_sheet.dart';
import 'package:sapoche/ui/widgets/fade_mask.dart';
import 'package:sapoche/ui/widgets/mini_player.dart';
import 'package:sapoche/ui/widgets/playback_bar.dart';

import 'fake_backend.dart';
import 'landscape_player_test.dart' show openOnSide;
import 'pump_app.dart';

/// The cover drawn in flight, if one flies.
Finder flying() => find.byKey(CoverFlightLayer.coverKey);

/// Opens [panel] from the sheet, as its button does, and draws the first frame of the change and the one after it,
/// where a flight starts.
Future<void> choose(WidgetTester tester, NowPlayingPanel panel) async {
  PlayerSheetScope.of(tester.element(find.byType(CoverFlightLayer)))
          .panel
          .value =
      panel;
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 16));
}

/// Lets a change run out: the cover's spring is the longest of it ([PlayerMotion.coverMs]).
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  setUp(PlayerMotion.reset);
  tearDown(() {
    Calm.chosen = null;
    Calm.warm = false;
    PlayerMotion.reset();
  });

  testWidgets('out of the mini player and back: the flying cover never asks for a place that is not laid out', (
    tester,
  ) async {
    final (backend, _) = await pumpApp(tester, listen: false);
    backend.emit(StateEvent(sampleRoom()));
    await tester.pumpAndSettle();
    await moving(tester);
    await tester.tap(find.byType(MiniPlayer));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      expect(tester.takeException(), isNull, reason: 'opening, frame $i');
    }
    PlayerSheetScope.of(tester.element(find.byType(CoverFlightLayer))).close();
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      expect(tester.takeException(), isNull, reason: 'closing, frame $i');
    }
    await settle(tester);
  });

  group('the level', () {
    Future<PlayerMotionLevel> levelIn(
      WidgetTester tester, {
      bool reduce = false,
    }) async {
      late PlayerMotionLevel level;
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(disableAnimations: reduce),
          child: Builder(
            builder: (context) {
              level = PlayerMotion.of(context);
              return const SizedBox();
            },
          ),
        ),
      );
      return level;
    }

    testWidgets('follows the effects of Settings, the system and the phone', (
      tester,
    ) async {
      expect(await levelIn(tester), PlayerMotionLevel.full);
      expect(await levelIn(tester, reduce: true), PlayerMotionLevel.fade);
      Calm.warm = true;
      expect(await levelIn(tester), PlayerMotionLevel.fade);
      Calm.warm = false;
      Calm.chosen = EffectsLevel.light;
      expect(await levelIn(tester), PlayerMotionLevel.fade);
      Calm.chosen = EffectsLevel.minimal;
      expect(await levelIn(tester), PlayerMotionLevel.none);
      expect(await levelIn(tester, reduce: true), PlayerMotionLevel.none);
      Calm.chosen = EffectsLevel.full;
      expect(await levelIn(tester), PlayerMotionLevel.full);
    });

    testWidgets('a session whose changes were too slow only fades', (
      tester,
    ) async {
      const fast = Duration(milliseconds: 16);
      const slow = Duration(milliseconds: 50);
      // The first two frames build the new layout and are not counted
      PlayerMotion.judge([slow, slow, fast, fast, fast, fast, slow, fast], 'x');
      expect(await levelIn(tester), PlayerMotionLevel.full);
      PlayerMotion.judge([fast, fast, slow, slow, slow, slow, fast, fast], 'x');
      expect(await levelIn(tester), PlayerMotionLevel.fade);
      expect(PlayerMotion.header, contains('slowed'));
    });
  });

  testWidgets('the log says the level once, and why it was slowed', (
    tester,
  ) async {
    final lines = <String>[];
    AppLog.attach((line, {tag = '', level}) async => lines.add('$tag $line'));
    addTearDown(() => AppLog.attach((_, {tag = '', level}) async {}));
    for (var i = 0; i < 2; i++) {
      await tester.pumpWidget(
        Builder(
          builder: (context) {
            PlayerMotion.of(context);
            return const SizedBox();
          },
        ),
      );
    }
    expect(lines.where((l) => l.contains('player motion: level=full')).length, 1);
    const slow = Duration(milliseconds: 60);
    PlayerMotion.judge(List.filled(10, slow), 'rotate');
    expect(
      lines.last,
      'ui player motion slowed: 8/8 frames over 33 ms (worst 60 ms) during rotate, fade until restart',
    );
  });

  group('a panel opened', () {
    testWidgets('the cover shrinks to the small one over the panel, upright', (
      tester,
    ) async {
      addTearDown(tester.view.reset);
      final (_, _) = await openUpright(tester, PlayerStyle.appleMusic);
      await choose(tester, NowPlayingPanel.lyrics);
      expect(flying(), findsOneWidget, reason: 'one cover in flight');
      final start = tester.getRect(flying());
      await tester.pump(const Duration(milliseconds: 140));
      final middle = tester.getRect(flying());
      expect(middle.width, lessThan(start.width));
      await settle(tester);
      expect(flying(), findsNothing, reason: 'landed');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a second touch in the middle goes back from where it is', (
      tester,
    ) async {
      addTearDown(tester.view.reset);
      await openUpright(tester, PlayerStyle.appleMusic);
      await choose(tester, NowPlayingPanel.upNext);
      await tester.pump(const Duration(milliseconds: 100));
      final there = tester.getRect(flying());
      await choose(tester, NowPlayingPanel.cover);
      expect(flying(), findsOneWidget);
      final back = tester.getRect(flying());
      expect((back.center - there.center).distance, lessThan(40));
      await settle(tester);
      expect(flying(), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the full cover flies with its melting foot, which goes as it lands small, and lands alone', (
      tester,
    ) async {
      addTearDown(tester.view.reset);
      await openUpright(tester, PlayerStyle.appleMusic);
      await choose(tester, NowPlayingPanel.lyrics);
      Finder melts() => find.descendant(of: find.byType(CoverFlightLayer), matching: find.byType(FadeMask));
      expect(melts(), findsOneWidget, reason: 'leaves as the full cover is drawn, melting at its foot');
      // Near the end of the spring the cover is still the flying one, and every place stays hidden: no two covers
      await tester.pump(const Duration(milliseconds: 450));
      expect(flying(), findsOneWidget);
      expect(melts(), findsNothing, reason: 'the small cover does not melt');
      final places = tester.widgetList<Opacity>(
        find.descendant(of: find.byType(MorphSlot), matching: find.byType(Opacity)),
      );
      expect(places.every((o) => o.opacity == 0), isTrue);
      await settle(tester);
      expect(flying(), findsNothing);
      expect(tester.takeException(), isNull);
    });

    // Owner 2026-12-22: the cover jumped into its place as it landed, as the panel it lands in still rose
    for (final style in PlayerStyle.values) {
      for (final (w, h) in [(393.0, 852.0), (852.0, 393.0)]) {
        testWidgets('${style.name} ${w.toInt()}x${h.toInt()}: the cover lands where its place is, both ways', (tester) async {
          addTearDown(tester.view.reset);
          await openOnSide(tester, style, w, h);
          await moving(tester);
          for (final panel in [NowPlayingPanel.upNext, NowPlayingPanel.cover]) {
            await choose(tester, panel);
            Rect? last;
            for (var i = 0; i < 60 && flying().evaluate().isNotEmpty; i++) {
              last = tester.getRect(flying());
              await tester.pump(const Duration(milliseconds: 16));
            }
            expect(flying(), findsNothing, reason: 'landed');
            if (last == null) continue;
            final shown = find.byWidgetPredicate((x) => x is Opacity && x.opacity == 1);
            final place = tester
                .elementList(find.byType(MorphSlot))
                .map((e) => tester.getRect(find.byElementPredicate((x) => identical(x, e))))
                .where((r) => r.width > 0)
                .toList();
            expect(shown, findsWidgets);
            final near = place.map((r) => (r.center - last!.center).distance + (r.width - last.width).abs()).reduce(math.min);
            expect(near, lessThan(1.5), reason: '$panel: last frame $last, places $place');
            await settle(tester);
          }
          expect(tester.takeException(), isNull);
        });
      }
    }

    // Owner 2026-12-23: every style is to move, not only the tablet on its side. Upright (and in the small player) the
    // way is up and down, as in the owner's recording of Apple Music
    for (final style in PlayerStyle.values) {
      for (final (w, h) in [(393.0, 852.0), (800.0, 1280.0), (540.0, 400.0)]) {
        // There the queue is a sheet over the face, which stays
        if (style == PlayerStyle.spotify && h > 480) continue;
        testWidgets('${style.name} ${w.toInt()}x${h.toInt()}: the queue comes from below as the cover goes up, and goes down as it comes back', (tester) async {
          addTearDown(tester.view.reset);
          await openOnSide(tester, style, w, h);
          await moving(tester);
          final faces = tester.stateList(find.byType(PlayerSwitcher)).toSet();
          Rect queue() => tester.getRect(find.byType(UpNextView).first);
          double bar() => tester.getRect(find.byType(PlaybackBar).first).top;
          final still = bar();

          await choose(tester, NowPlayingPanel.upNext);
          expect(tester.stateList(find.byType(PlayerSwitcher)).toSet().intersection(faces), isNotEmpty, reason: 'not built anew');
          expect(flying(), findsOneWidget);
          final from = tester.getRect(flying());
          final tops = <double>[queue().top];
          final sizes = <double>[from.width];
          final heads = <Rect>[];
          for (var i = 0; i < 60 && flying().evaluate().isNotEmpty; i++) {
            sizes.add(tester.getRect(flying()).width);
            tops.add(queue().top);
            expect(bar(), closeTo(still, 0.01), reason: 'the seek bar stands still');
            heads.add(tester.getRect(find.descendant(of: find.byType(PlayerPanelStage), matching: find.byType(MorphSlot)).first));
            await tester.pump(const Duration(milliseconds: 16));
          }
          await settle(tester);
          final rest = queue().top;
          expect(tops.first - rest, greaterThan(40), reason: 'from well below');
          expect(tops.first - rest, lessThanOrEqualTo(PlayerMotion.liftMost + 1));
          for (var i = 1; i < tops.length; i++) {
            expect(tops[i], lessThanOrEqualTo(tops[i - 1] + 0.51), reason: 'only up');
            expect(tops[i], greaterThanOrEqualTo(rest - 0.51), reason: 'not past its place');
            expect(sizes[i], lessThanOrEqualTo(sizes[i - 1] + 0.51), reason: 'the cover only shrinks');
          }
          // The song at the head of the panel stands where the cover lands
          final head = tester.getRect(find.descendant(of: find.byType(PlayerPanelStage), matching: find.byType(MorphSlot)).first);
          for (final r in heads) {
            expect((r.topLeft - head.topLeft).distance, lessThan(1.1));
          }

          await choose(tester, NowPlayingPanel.cover);
          for (var i = 0; i < 4; i++) {
            expect(bar(), closeTo(still, 0.01), reason: 'the seek bar stands still');
            expect(queue().top, greaterThanOrEqualTo(rest - 0.51), reason: 'does not jump up first');
            final song = find.descendant(of: find.byType(PlayerPanelStage), matching: find.byType(MorphSlot)).first;
            expect((tester.getRect(song).topLeft - head.topLeft).distance, lessThan(1.1), reason: 'nor does the song over it');
            await tester.pump(const Duration(milliseconds: 16));
          }
          expect(queue().top, greaterThan(rest + 20), reason: 'down again');
          await settle(tester);
          expect(find.byType(UpNextView), findsNothing);
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('the full cover of a phone on its side: the panel slides in from the right', (tester) async {
      addTearDown(tester.view.reset);
      await openOnSide(tester, PlayerStyle.appleMusic, 852, 393);
      await moving(tester);
      await choose(tester, NowPlayingPanel.lyrics);
      final start = tester.getRect(find.byType(LyricsView)).left;
      await settle(tester);
      final rest = tester.getRect(find.byType(LyricsView)).left;
      expect(start - rest, inInclusiveRange(30, PlayerMotion.slide + 1));
      await choose(tester, NowPlayingPanel.cover);
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.getRect(find.byType(LyricsView)).left, greaterThan(rest + 10));
      await settle(tester);
      expect(tester.takeException(), isNull);
    });

    test('the spring stops at its place without going past it, as in the recording of Apple Music', () {
      const spring = CoverSpring();
      double at(double ms) => spring.transform(ms / PlayerMotion.coverMs);
      for (final (ms, there) in [(33.0, 0.15), (67.0, 0.41), (100.0, 0.62), (133.0, 0.77), (167.0, 0.86), (200.0, 0.92), (267.0, 0.98)]) {
        expect(at(ms), closeTo(there, 0.05), reason: '$ms ms');
      }
      for (var ms = 0.0; ms <= PlayerMotion.coverMs; ms += 5) {
        expect(at(ms), lessThanOrEqualTo(1));
      }
    });

    testWidgets('a paused cover leaves from the size it is seen at', (tester) async {
      addTearDown(tester.view.reset);
      final (backend, _) = await openUpright(tester, PlayerStyle.appleMusic);
      backend.emit(
        const PositionEvent(PlayerPosition(playing: false, positionMs: 4000, durationMs: 200000)),
      );
      await tester.pump();
      await settle(tester);
      final seen = tester.getRect(find.byType(MorphSlot).first);
      await choose(tester, NowPlayingPanel.lyrics);
      final start = tester.getRect(flying());
      expect((start.width - seen.width).abs(), lessThan(4), reason: '$start / $seen');
      await settle(tester);
      expect(tester.takeException(), isNull);
    });

    for (final style in PlayerStyle.values) {
      testWidgets('${style.name} on a tablet on its side: the place stays and what it shows fades', (
        tester,
      ) async {
        addTearDown(tester.view.reset);
        await openOnSide(tester, style, 1280, 800);
        await moving(tester);
        final before = tester.stateList(find.byType(PlayerSwitcher)).toSet();
        await choose(tester, NowPlayingPanel.lyrics);
        await tester.pump(const Duration(milliseconds: 60));
        // Built anew, the place would show the panel at once, with no fade
        expect(
          tester.stateList(find.byType(PlayerSwitcher)).toSet().intersection(before),
          isNotEmpty,
        );
        final faded = tester
            .widgetList<Opacity>(
              find.descendant(of: find.byType(PlayerSwitcher), matching: find.byType(Opacity)),
            )
            .where((o) => o.opacity > 0 && o.opacity < 1);
        expect(faded, isNotEmpty, reason: 'part-way through the fade');
        await settle(tester);
        expect(tester.takeException(), isNull);
      });
    }

    // Owner 2026-12-23: the cards were to move as the full cover does, the cover to the left and the panel in from the
    // right, and back
    for (final style in [PlayerStyle.spotify]) {
      testWidgets('${style.name} on a tablet on its side: a panel slides in from the right and the cover goes left', (
        tester,
      ) async {
        addTearDown(tester.view.reset);
        await openOnSide(tester, style, 1280, 800);
        await moving(tester);
        Rect cover() => flying().evaluate().isNotEmpty ? tester.getRect(flying()) : tester.getRect(find.byType(CoverSlot));
        double? panel() {
          final f = find.byType(LyricsView);
          return f.evaluate().isEmpty ? null : tester.getRect(f).left;
        }

        Future<(List<double>, List<double>)> film(NowPlayingPanel to) async {
          await choose(tester, to);
          final covers = <double>[], panels = <double>[];
          for (var i = 0; i < 44; i++) {
            covers.add(cover().left);
            if (panel() case final x?) panels.add(x);
            await tester.pump(const Duration(milliseconds: 16));
          }
          expect(tester.takeException(), isNull);
          return (covers, panels);
        }

        final shut = cover();
        final (going, coming) = await film(NowPlayingPanel.lyrics);
        final open = cover();
        expect(open.width, closeTo(shut.width, 1), reason: 'as large as before');
        expect(open.left, lessThan(shut.left - 20));
        expect(going.first, closeTo(shut.left, 12), reason: 'leaves from where it was');
        expect(going.toSet().length, greaterThan(8), reason: 'on its way, not at once');
        expect(coming.first, greaterThan(coming.last + PlayerMotion.slide * 0.7), reason: 'from the right');
        expect(coming.toSet().length, greaterThan(8));
        final (back, leaving) = await film(NowPlayingPanel.cover);
        expect(cover().left, closeTo(shut.left, 1));
        expect(back.first, closeTo(open.left, 12));
        expect(back.toSet().length, greaterThan(8));
        expect(leaving.last, greaterThan(leaving.first + 20), reason: 'out to the right');
        // Quickly there and back again: it turns round where it is
        await choose(tester, NowPlayingPanel.lyrics);
        await tester.pump(const Duration(milliseconds: 60));
        final there = cover().left;
        await choose(tester, NowPlayingPanel.cover);
        expect(cover().left, closeTo(there, 14));
        await settle(tester);
        expect(cover().left, closeTo(shut.left, 1));
        expect(tester.takeException(), isNull);
      });

      testWidgets('${style.name} on its side: one panel for another rises, and at the Light effects nothing slides', (
        tester,
      ) async {
        addTearDown(tester.view.reset);
        await openOnSide(tester, style, 1280, 800);
        await moving(tester);
        await choose(tester, NowPlayingPanel.upNext);
        await settle(tester);
        final open = tester.getRect(find.byType(CoverSlot));
        await choose(tester, NowPlayingPanel.lyrics);
        final x = tester.getRect(find.byType(LyricsView)).left;
        await settle(tester);
        expect(tester.getRect(find.byType(LyricsView)).left, closeTo(x, 0.5));
        expect(tester.getRect(find.byType(CoverSlot)), open);
        Calm.chosen = EffectsLevel.light;
        await choose(tester, NowPlayingPanel.cover);
        final at = tester.getRect(find.byType(CoverSlot)).left;
        await settle(tester);
        expect(tester.getRect(find.byType(CoverSlot)).left, closeTo(at, 0.5), reason: 'there at once');
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('at the Minimal effects nothing flies', (tester) async {
      addTearDown(tester.view.reset);
      await openUpright(tester, PlayerStyle.spotify);
      // After the app is up, which sets the level saved in its settings
      Calm.chosen = EffectsLevel.minimal;
      await tester.pump();
      await choose(tester, NowPlayingPanel.lyrics);
      expect(flying(), findsNothing);
      await choose(tester, NowPlayingPanel.cover);
      expect(flying(), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('at the Light effects it only fades', (tester) async {
      addTearDown(tester.view.reset);
      await openUpright(tester, PlayerStyle.spotify);
      Calm.chosen = EffectsLevel.light;
      await tester.pump();
      await choose(tester, NowPlayingPanel.lyrics);
      expect(flying(), findsNothing);
      expect(
        find.descendant(
          of: find.byType(PlayerSwitcher),
          matching: find.byType(FadeTransition),
        ),
        findsWidgets,
      );
      await settle(tester);
      expect(tester.takeException(), isNull);
    });
  });

  group('the lyrics and the queue of the cards come up over the face', () {
    for (final (panel, page) in [(NowPlayingPanel.lyrics, SpotifyLyrics), (NowPlayingPanel.upNext, SpotifyQueue)]) {
      for (final (w, h) in [(393.0, 852.0), (800.0, 1280.0)]) {
        testWidgets('${panel.name} ${w.toInt()}x${h.toInt()}: up and down, the face standing still', (tester) async {
          addTearDown(tester.view.reset);
          await openOnSide(tester, PlayerStyle.spotify, w, h);
          await moving(tester);
          // The place of the lyrics goes once they are known to be none
          await settle(tester);
          final face = tester.getRect(find.byType(CoverSlot));
          double top() => tester.getRect(find.byType(page)).top;

          await choose(tester, panel);
          expect(top(), greaterThan(h * 0.9), reason: 'from the foot of the screen');
          var last = top();
          for (var i = 0; i < 40; i++) {
            await tester.pump(const Duration(milliseconds: 16));
            expect(top(), lessThanOrEqualTo(last), reason: 'only up');
            last = top();
            expect(tester.getRect(find.byType(CoverSlot)), face);
            expect(flying(), findsNothing);
          }
          final rest = top();
          expect(rest, lessThan(40));

          await choose(tester, NowPlayingPanel.cover);
          for (var i = 0; i < 40 && find.byType(page).evaluate().isNotEmpty; i++) {
            expect(top(), greaterThanOrEqualTo(last), reason: 'only down');
            last = top();
            await tester.pump(const Duration(milliseconds: 16));
          }
          expect(find.byType(page), findsNothing);
          expect(tester.getRect(find.byType(CoverSlot)), face);
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('${panel.name}: a pull follows the finger, back up when let go early, away when far', (tester) async {
        addTearDown(tester.view.reset);
        await openOnSide(tester, PlayerStyle.spotify, 393, 852);
        await moving(tester);
        final sheet = PlayerSheetScope.of(tester.element(find.byType(CoverFlightLayer)));
        await choose(tester, panel);
        await settle(tester);
        final rest = tester.getRect(find.byType(page)).top;
        Future<TestGesture> pull(double by) async {
          final finger = await tester.startGesture(Offset(190, rest + 34));
          for (var i = 0; i < 10; i++) {
            await finger.moveBy(Offset(0, by / 10));
            await tester.pump(const Duration(milliseconds: 40));
          }
          return finger;
        }

        final short = await pull(100);
        expect(tester.getRect(find.byType(page)).top, closeTo(rest + 100, 20));
        await short.up();
        await settle(tester);
        expect(tester.getRect(find.byType(page)).top, rest);
        final long = await pull(400);
        await long.up();
        await settle(tester);
        expect(find.byType(page), findsNothing);
        expect(sheet.panel.value, NowPlayingPanel.cover);
        expect(sheet.position.value, 1, reason: 'the player itself stays');
        expect(tester.takeException(), isNull);
      });
    }

    for (final (by, stays) in [(60.0, true), (450.0, false)]) {
      testWidgets('a list that scrolls by itself under a pull of ${by.toInt()}: the page still goes all the way ${stays ? 'up' : 'down'}', (tester) async {
        // The lyrics go to their next line whenever it comes, also while a finger holds the page by its head
        final lines = ScrollController();
        addTearDown(lines.dispose);
        var open = true;
        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) => RisingPanel(
                open: open,
                onClose: () => setState(() => open = false),
                child: Column(
                  children: [
                    const SizedBox(height: 80, width: double.infinity, child: Text('head')),
                    Expanded(
                      child: ListView.builder(
                        controller: lines,
                        itemBuilder: (_, i) => SizedBox(height: 50, child: Text('$i')),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        final finger = await tester.startGesture(tester.getCenter(find.text('head')));
        for (var i = 0; i < 10; i++) {
          if (i == 3) lines.animateTo(150, duration: const Duration(milliseconds: 60), curve: Curves.ease);
          await finger.moveBy(Offset(0, by / 10));
          await tester.pump(const Duration(milliseconds: 40));
        }
        expect(tester.getRect(find.text('head')).top, closeTo(by, 20), reason: 'it follows the finger to the end');
        expect(lines.offset, 150, reason: 'the line is gone to all the same');
        await finger.up();
        await settle(tester);
        expect(open, stays);
        stays
            ? expect(tester.getRect(find.text('head')).top, 0)
            : expect(find.text('head'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a pull from the top of the songs moves the queue, further down it scrolls them', (tester) async {
      addTearDown(tester.view.reset);
      await openOnSide(tester, PlayerStyle.spotify, 393, 852);
      await moving(tester);
      await choose(tester, NowPlayingPanel.upNext);
      await settle(tester);
      final list = find.descendant(of: find.byType(UpNextView), matching: find.byType(CustomScrollView));
      await tester.fling(list, const Offset(0, 500), 1500);
      await settle(tester);
      expect(find.byType(SpotifyQueue), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('the window', () {
    testWidgets('turned on its side: the cover flies and the player fades in', (
      tester,
    ) async {
      addTearDown(tester.view.reset);
      await openUpright(tester, PlayerStyle.appleMusic);
      tester.view.physicalSize = const Size(1280 * 2, 800 * 2);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byType(CentredPlayer), findsOneWidget);
      expect(flying(), findsOneWidget);
      // What stood there goes out over the new layout: no moment with nothing but the colours of the cover
      final leaving = find.byKey(const ValueKey('leaving-layout'));
      expect(leaving, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 60));
      expect(leaving, findsOneWidget);
      expect(
        find.ancestor(
          of: find.byType(CentredPlayer),
          matching: find.byType(FadeTransition),
        ),
        findsWidgets,
      );
      await settle(tester);
      expect(flying(), findsNothing);
      expect(leaving, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('dragged to another size, nothing moves but at once', (
      tester,
    ) async {
      addTearDown(tester.view.reset);
      await openOnSide(tester, PlayerStyle.spotify, 1280, 800);
      await moving(tester);
      tester.view.physicalSize = const Size(1180 * 2, 820 * 2);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(flying(), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}

/// Opens the player upright on a phone: [openOnSide] at a phone's size held up, with the system's motion on.
Future<(FakeBackend, void)> openUpright(
  WidgetTester tester,
  PlayerStyle style,
) async {
  final backend = await openOnSide(tester, style, 393, 852);
  await moving(tester);
  return (backend, null);
}

/// Turns the system's "reduce motion" off, which the tests' app has on so that running titles do not keep it busy.
Future<void> moving(WidgetTester tester) async {
  tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
  await tester.pump();
}
