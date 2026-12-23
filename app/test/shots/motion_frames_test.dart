// Frames of what moves, 20 ms apart, for a look at the motion: the player's changes (`docs/plans/2026-12-22-player-motion.md`)
// and the changes between pages, sheets, menus and dialogs (`docs/systems/ui-apple.md`).
//
//   MOTION_OUT=/some/folder [MOTION_ONLY=menu,dialog] flutter test test/shots/motion_frames_test.dart
import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/ui/collection_screen.dart';
import 'package:sapoche/ui/home_shell.dart';
import 'package:sapoche/ui/player/parts.dart' show NowPlayingPanel;
import 'package:sapoche/ui/player/player_motion.dart';
import 'package:sapoche/ui/player_sheet.dart';
import 'package:sapoche/ui/widgets/mini_player.dart';
import 'package:sapoche/ui/widgets/track_tile.dart';

import 'shot_covers.dart';
import 'shot_data.dart';
import 'shot_harness.dart';
import 'shot_screens.dart';

void main() => film();

/// Films every change, or the share [part] of [parts] of them (`tool/shots.py motion` runs several at once).
void film({int part = 0, int parts = 1}) {
  final out = Platform.environment['MOTION_OUT'];
  if (out == null) {
    test('draws the frames', () {}, skip: 'set MOTION_OUT to draw them');
    return;
  }
  final only = Platform.environment['MOTION_ONLY']?.split(',');
  final dir = Directory(out)..createSync(recursive: true);
  setUpAll(() async {
    await loadFonts();
    goldenFileComparator = FolderWriter(dir);
  });

  Future<void> shoot(WidgetTester t, String name, int from, int n) async {
    for (var i = 0; i < n; i++) {
      if (i > 0) await t.pump(const Duration(milliseconds: 20));
      final k = (from + i).toString().padLeft(3, '0');
      await expectLater(find.byType(MaterialApp).first, matchesGoldenFile('${name}_$k.png'));
    }
  }

  // Frames enough for the cover's spring to rest ([PlayerMotion.coverMs])
  const n = 32;
  const phone = ShotSize('p393', 393, 852, top: 59, bottom: 34);

  void panel(WidgetTester t, NowPlayingPanel p) =>
      PlayerSheetScope.of(t.element(find.byType(CoverFlightLayer))).panel.value = p;

  var at = 0;

  /// One change: the screen [id] at [size], still, then with motion on and [act] done to it.
  void frames(String name, String id, ShotSize size, Future<void> Function(WidgetTester t) act, {bool dark = false}) {
    if (only != null && !only.contains(name) || at++ % parts != part) return;
    testWidgets(name, (t) async {
      startCovers();
      try {
        final screen = shotScreens.firstWhere((s) => s.id == id);
        await pumpShot(t, screen, ShotCombo(size, dark: dark));
        await settleCovers(t);
        t.platformDispatcher.clearAccessibilityFeaturesTestValue();
        await t.pump();
        await shoot(t, name, 0, 1);
        await act(t);
        // What still runs (a long title, a timer) is not to outlive the test
        t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
        await t.pump(const Duration(seconds: 2));
      } finally {
        for (final c in shotCleanups) {
          c();
        }
        shotCleanups.clear();
        stopCovers();
      }
    });
  }

  /// Opens [to] and goes back to the cover.
  Future<void> Function(WidgetTester) thereAndBack(String name, NowPlayingPanel to) => (t) async {
    panel(t, to);
    await t.pump();
    await shoot(t, name, 1, n);
    panel(t, NowPlayingPanel.cover);
    await t.pump();
    await shoot(t, name, 1 + n, n);
  };

  frames('full-tablet', 'player-wide-apple', const ShotSize('t1280', 1280, 800, dpr: 1), thereAndBack('full-tablet', NowPlayingPanel.lyrics), dark: true);
  frames('full-phone', 'player-apple', phone, thereAndBack('full-phone', NowPlayingPanel.lyrics), dark: true);
  frames('cards-phone', 'player-spotify', phone, thereAndBack('cards-phone', NowPlayingPanel.lyrics), dark: true);
  frames('full-turn', 'player-apple', const ShotSize('t800', 800, 1280, dpr: 1), (t) async {
    t.view.physicalSize = const Size(1280, 800);
    await t.pump();
    await shoot(t, 'full-turn', 1, n);
    t.view.physicalSize = const Size(800, 1280);
    await t.pump();
    await shoot(t, 'full-turn', 1 + n, n);
  }, dark: true);

  // The player out of the mini player, and down again
  frames('player-open', 'home-in-room', phone, (t) async {
    await t.tap(find.byType(MiniPlayer));
    await t.pump();
    await shoot(t, 'player-open', 1, n);
    PlayerSheetScope.of(t.element(find.byType(CoverFlightLayer))).close();
    await t.pump();
    await shoot(t, 'player-open', 1 + n, n);
  });

  // Down into the mini player where the cover flies: the cards of a phone, and the player bar of a wide window
  for (final (name, id, size) in [
    ('player-close-cards', 'player-spotify', phone),
    ('player-close-wide', 'player-wide-apple', const ShotSize('t1280', 1280, 800, dpr: 1)),
  ]) {
    frames(name, id, size, (t) async {
      PlayerSheetScope.of(t.element(find.byType(CoverFlightLayer))).close();
      await t.pump();
      await shoot(t, name, 1, n);
    });
  }

  // The bars at the foot folding as the page is scrolled down, and coming back at its top
  frames('bars-fold', 'home-in-room', phone, (t) async {
    Future<void> scroll(double dy) async {
      final finger = await t.startGesture(const Offset(380, 450));
      for (var i = 0; i < 8; i++) {
        await finger.moveBy(Offset(0, dy / 8));
        await t.pump(const Duration(milliseconds: 8));
      }
      await finger.up();
    }

    await scroll(-160);
    await shoot(t, 'bars-fold', 1, n);
    await scroll(400);
    await shoot(t, 'bars-fold', 1 + n, n);
  });

  // The sidebar over the pages of a tablet held upright
  frames('sidebar', 'home', const ShotSize('t820', 820, 1180, dpr: 1, top: 24, bottom: 20), (t) async {
    await t.tap(find.byKey(const ValueKey('sidebar-open')));
    await t.pump();
    await shoot(t, 'sidebar', 1, n);
    await t.binding.handlePopRoute();
    await t.pump();
    await shoot(t, 'sidebar', 1 + n, n);
  });

  // A page of a tab, and Back
  frames('page-push', 'home', phone, (t) async {
    final shell = t.element(find.byType(HomeShell));
    openCollection(shell, id: albumPage.id, title: albumPage.title);
    await t.pump();
    await shoot(t, 'page-push', 1, n);
    await t.pump(const Duration(milliseconds: 300));
    await t.binding.handlePopRoute();
    await t.pump();
    await shoot(t, 'page-push', 1 + n, n);
  });

  // A finger resting on a song: the row lifted out of the page, and its menu beside it
  frames('menu-hold', 'liked', phone, (t) async {
    final finger = await t.startGesture(t.getCenter(find.byType(TrackTile).at(2)));
    await t.pump(const Duration(milliseconds: 600));
    await finger.up();
    await t.pump();
    await shoot(t, 'menu-hold', 1, n);
    await t.binding.handlePopRoute();
    await t.pump();
    await shoot(t, 'menu-hold', 1 + n, n);
  });

  // The menu of a song, from its button
  for (final (name, size) in [('menu-phone', phone), ('menu-wide', const ShotSize('t1180', 1180, 820, dpr: 1, top: 24, bottom: 20))]) {
    frames(name, 'liked', size, (t) async {
      await t.tap(find.byIcon(CupertinoIcons.ellipsis).first);
      await t.pump();
      await shoot(t, name, 1, n);
      await t.binding.handlePopRoute();
      await t.pump();
      await shoot(t, name, 1 + n, n);
    });
  }

  // A sheet: the sleep timer of the player
  frames('sheet', 'player-spotify', phone, (t) async {
    await t.tap(find.byTooltip(S.sleepTimer).first);
    await t.pump();
    await shoot(t, 'sheet', 1, n);
    await t.binding.handlePopRoute();
    await t.pump();
    await shoot(t, 'sheet', 1 + n, n);
  });

  // An alert that asks before it signs out
  frames('dialog', 'account-page', phone, (t) async {
    await t.tap(find.byKey(const ValueKey('account-sign-out-all')));
    await t.pump();
    await shoot(t, 'dialog', 1, n);
    await t.binding.handlePopRoute();
    await t.pump();
    await shoot(t, 'dialog', 1 + n, n);
  });
}
