// The player's cover in flight, held to the picture at rest pixel by pixel: nothing on it may come, go or change in the one
// frame where a flight begins or ends (`docs/systems/ui-player.md`). Drawn with a status bar and real pictures: without
// them the blur under the status bar was not there to be seen missing (owner 2026-12-24).
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/backend.dart' show PositionEvent, StateEvent;
import 'package:sapoche/data/models.dart' show PlayerPosition;
import 'package:sapoche/ui/player/parts.dart' show ModeToggle, NowPlayingPanel, PlayerCoverArt, PlayerGrabber;
import 'package:sapoche/ui/player/player_motion.dart';
import 'package:sapoche/ui/player_sheet.dart';
import 'package:sapoche/ui/scope.dart';

import 'shots/motion_pops.dart' show drawScreen;
import 'shots/shot_covers.dart';
import 'shots/shot_data.dart' show busyRoom;
import 'shots/shot_harness.dart';
import 'shots/shot_screens.dart';

const _phone = ShotSize('p393', 393, 852, top: 59, bottom: 34);
const _side = ShotSize('l852', 852, 393, top: 24, bottom: 21);

/// A low window, where the full cover is laid out small (`_CompactCover`).
const _low = ShotSize('s540', 540, 400, top: 24);

/// The side of the squares two pictures are compared in, in pixels.
const _cell = 16;

/// What two pictures may differ by and still be one to the eye: the last bit of a flight is part of a pixel.
const _same = 3.0;

/// How much two pictures differ in the worst square of [_cell] pixels, of 255, and where that is.
(double, Offset) _worst((Uint8List, int) a, (Uint8List, int) b, {Rect? within}) {
  final width = a.$2, height = a.$1.length ~/ 4 ~/ width;
  var worst = 0.0;
  var at = Offset.zero;
  for (var y = 0; y + _cell <= height; y += _cell) {
    for (var x = 0; x + _cell <= width; x += _cell) {
      final cell = Rect.fromLTWH(x + 0.0, y + 0.0, _cell + 0.0, _cell + 0.0);
      if (within != null && within.expandToInclude(cell) != within) continue;
      var sum = 0;
      for (var j = 0; j < _cell; j++) {
        for (var i = 0; i < _cell; i++) {
          final k = ((y + j) * width + x + i) * 4;
          sum += (a.$1[k] - b.$1[k]).abs() + (a.$1[k + 1] - b.$1[k + 1]).abs() + (a.$1[k + 2] - b.$1[k + 2]).abs();
        }
      }
      final mean = sum / (_cell * _cell * 3);
      if (mean > worst) {
        worst = mean;
        at = Offset(x.toDouble(), y.toDouble());
      }
    }
  }
  return (worst, at);
}

void main() {
  setUp(PlayerMotion.reset);
  tearDown(PlayerMotion.reset);

  testWidgets('the grabber and the button for the video stand in one place on the cover and over a panel', (t) async {
    startCovers();
    try {
      await pumpShot(t, shotScreens.firstWhere((s) => s.id == 'player-apple'), const ShotCombo(_phone, dark: true));
      await settleCovers(t);
      List<Rect> places() => [for (final type in [PlayerGrabber, ModeToggle]) t.getRect(find.byType(type))];
      final onCover = places();
      PlayerSheetScope.of(t.element(find.byType(CoverFlightLayer))).panel.value = NowPlayingPanel.lyrics;
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(places(), onCover);
    } finally {
      for (final c in shotCleanups) {
        c();
      }
      shotCleanups.clear();
      stopCovers();
    }
  });

  testWidgets('the blur under the status bar goes from one song to the next with the cover, not before it', (t) async {
    startCovers();
    try {
      final backend = await pumpShot(t, shotScreens.firstWhere((s) => s.id == 'player-apple'), const ShotCombo(_phone, dark: true));
      await settleCovers(t);
      t.platformDispatcher.clearAccessibilityFeaturesTestValue();
      await t.pump();
      // The cover on show was put there without motion, and would go without it
      backend.emit(StateEvent(busyRoom(index: 1)));
      await settleCovers(t);
      final before = await drawScreen(t);
      backend.emit(StateEvent(busyRoom(index: 2)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 1));
      final (change, at) = _worst(before, await drawScreen(t), within: Rect.fromLTWH(0, 0, _phone.width * 2, 200));
      expect(change, lessThan(_same), reason: 'at $at');
    } finally {
      for (final c in shotCleanups) {
        c();
      }
      shotCleanups.clear();
      stopCovers();
    }
  });

  for (final id in ['player-apple', 'player-spotify']) {
    testWidgets('$id opens on its colours: they do not come after it', (t) async {
      startCovers();
      try {
        final backend = await pumpShot(t, shotScreens.firstWhere((s) => s.id == id), const ShotCombo(_phone, dark: true));
        // Standing still, for the colours not to wander
        backend.emit(const PositionEvent(PlayerPosition(playing: false, positionMs: 4000, durationMs: 200000)));
        await settleCovers(t);
        t.platformDispatcher.clearAccessibilityFeaturesTestValue();
        await t.pump();
        final sheet = PlayerSheetScope.of(t.element(find.byType(CoverFlightLayer)));
        sheet.close();
        await t.pump();
        await t.pump(const Duration(seconds: 1));
        // The next song, which only the mini player has shown
        backend.emit(StateEvent(busyRoom(index: 1)));
        await settleCovers(t);
        sheet.open();
        await t.pump();
        for (var i = 0; i < 25; i++) {
          await t.pump(const Duration(milliseconds: 20));
        }
        final arrived = await drawScreen(t);
        await settleCovers(t);
        final (change, at) = _worst(arrived, await drawScreen(t), within: Rect.fromLTWH(0, 1000, _phone.width * 2, 300));
        // The colours of the full cover wander a little meanwhile; coming up from black they changed by 30 and more
        expect(change, lessThan(_same * 3), reason: 'at $at');
      } finally {
        for (final c in shotCleanups) {
          c();
        }
        shotCleanups.clear();
        stopCovers();
      }
    });
  }

  testWidgets('the shadow of the cover goes with it to the mini player', (t) async {
    startCovers();
    try {
      const tablet = ShotSize('t1180', 1180, 820, dpr: 1, top: 24, bottom: 20);
      await pumpShot(t, shotScreens.firstWhere((s) => s.id == 'player-wide-apple'), const ShotCombo(tablet, dark: true));
      await settleCovers(t);
      t.platformDispatcher.clearAccessibilityFeaturesTestValue();
      await t.pump();
      final shadow = find.descendant(
        of: find.byType(PlayerCoverArt),
        matching: find.byWidgetPredicate((w) => w is DecoratedBox && w.decoration is BoxDecoration && ((w.decoration as BoxDecoration).boxShadow?.isNotEmpty ?? false)),
      );
      expect(shadow, findsWidgets);
      PlayerSheetScope.of(t.element(find.byType(CoverFlightLayer))).close();
      await t.pump();
      await t.pump(const Duration(milliseconds: 60));
      expect(find.ancestor(of: shadow.first, matching: find.byWidgetPredicate((w) => w is Opacity && w.opacity == 0)), findsWidgets);
    } finally {
      for (final c in shotCleanups) {
        c();
      }
      shotCleanups.clear();
      stopCovers();
    }
  });

  for (final panel in [NowPlayingPanel.lyrics, NowPlayingPanel.upNext]) {
    testWidgets('the ${panel.name} of the cards comes up over the face and goes, with nothing changing at either end', (t) async {
      startCovers();
      try {
        final backend = await pumpShot(t, shotScreens.firstWhere((s) => s.id == 'player-spotify'), const ShotCombo(_phone, dark: true));
        // The line under the cover runs on by itself
        AppScope.of(t.element(find.byType(CoverFlightLayer))).settings.lyricsLine.value = false;
        // A name that fits, which does not run
        backend.emit(StateEvent(busyRoom(index: 1)));
        backend.emit(const PositionEvent(PlayerPosition(playing: false, positionMs: 4000, durationMs: 200000)));
        await settleCovers(t);
        t.platformDispatcher.clearAccessibilityFeaturesTestValue();
        await t.pump(const Duration(seconds: 1));
        for (final to in [panel, NowPlayingPanel.cover]) {
          final before = await drawScreen(t);
          PlayerSheetScope.of(t.element(find.byType(CoverFlightLayer))).panel.value = to;
          await t.pump();
          await t.pump(const Duration(microseconds: 1));
          final (start, startAt) = _worst(before, await drawScreen(t));
          expect(start, lessThan(_same), reason: 'leaving for ${to.name}, at $startAt');
          for (var i = 0; i < 62; i++) {
            await t.pump(const Duration(milliseconds: 8));
          }
          final last = await drawScreen(t);
          await t.pump(const Duration(seconds: 1));
          final (land, landAt) = _worst(last, await drawScreen(t));
          expect(land, lessThan(_same), reason: 'landing on ${to.name}, at $landAt');
        }
      } finally {
        for (final c in shotCleanups) {
          c();
        }
        shotCleanups.clear();
        stopCovers();
      }
    });
  }

  for (final (id, size) in [('player-apple', _phone), ('player-apple', _low), ('player-spotify', _side)]) {
    for (final dark in [true, false]) {
      for (final panel in [NowPlayingPanel.lyrics, NowPlayingPanel.upNext]) {
        testWidgets('$id ${size.name} ${dark ? 'dark' : 'light'} ${panel.name}', (t) async {
          startCovers();
          try {
            await pumpShot(t, shotScreens.firstWhere((s) => s.id == id), ShotCombo(size, dark: dark));
            await settleCovers(t);
            t.platformDispatcher.clearAccessibilityFeaturesTestValue();
            await t.pump();
            for (final to in [panel, NowPlayingPanel.cover]) {
              final before = await drawScreen(t);
              PlayerSheetScope.of(t.element(find.byType(CoverFlightLayer))).panel.value = to;
              await t.pump();
              await t.pump(const Duration(microseconds: 1));
              final flying = find.byKey(CoverFlightLayer.coverKey);
              expect(flying, findsOneWidget);
              final first = await drawScreen(t);
              var last = first;
              final way = <Rect>[];
              while (flying.evaluate().isNotEmpty) {
                way.add(t.getRect(flying));
                // The end of the way alone is looked at
                if (way.length > 55) last = await drawScreen(t);
                await t.pump(const Duration(milliseconds: 8));
                expect(way.length, lessThan(80));
              }
              final rest = await drawScreen(t);
              // The buttons under the cover light up at the touch, so the start is held to the cover's own place
              final place = way.first;
              final at = Rect.fromLTRB(place.left * size.dpr, place.top * size.dpr, place.right * size.dpr, place.bottom * size.dpr);
              final (start, startAt) = _worst(before, first, within: at);
              expect(start, lessThan(_same), reason: 'leaving for ${to.name}, at $startAt');
              final (land, landAt) = _worst(last, rest);
              expect(land, lessThan(_same), reason: 'landing on ${to.name}, at $landAt');
              // Slower and slower into its place, in every frame: a cover that stood still for some of them and then went
              // on by a pixel was seen to stutter
              final steps = [for (var i = 1; i < way.length; i++) (way[i].width - way[i - 1].width).abs()];
              for (var i = 20; i < steps.length; i++) {
                expect(steps[i], allOf(greaterThan(0), lessThan(steps[i - 1])), reason: 'to ${to.name}, frame $i');
              }
            }
          } finally {
            for (final c in shotCleanups) {
              c();
            }
            shotCleanups.clear();
            stopCovers();
          }
        });
      }
    }
  }
}
