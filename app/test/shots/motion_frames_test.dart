// Frames of the player's changes, 20 ms apart, for a look at the motion (`docs/plans/2026-12-22-player-motion.md`).
//
//   MOTION_OUT=/some/folder flutter test test/shots/motion_frames_test.dart
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/ui/player/parts.dart' show NowPlayingPanel;
import 'package:sapoche/ui/player/player_motion.dart';
import 'package:sapoche/ui/player_sheet.dart';

import 'shot_harness.dart';
import 'shot_screens.dart';

void main() {
  final out = Platform.environment['MOTION_OUT'];
  if (out == null) {
    test('draws the frames', () {}, skip: 'set MOTION_OUT to draw them');
    return;
  }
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

  void panel(WidgetTester t, NowPlayingPanel p) =>
      PlayerSheetScope.of(t.element(find.byType(CoverFlightLayer))).panel.value = p;

  Future<void> start(WidgetTester t, String id, ShotSize size) async {
    final screen = shotScreens.firstWhere((s) => s.id == id);
    await pumpShot(t, screen, ShotCombo(size, dark: true));
    t.platformDispatcher.clearAccessibilityFeaturesTestValue();
    await t.pump();
  }

  testWidgets('full cover on a tablet on its side: lyrics, then back', (t) async {
    await start(t, 'player-wide-apple', const ShotSize('t1280', 1280, 800, dpr: 1));
    await shoot(t, 'full-tablet', 0, 1);
    panel(t, NowPlayingPanel.lyrics);
    await t.pump();
    await shoot(t, 'full-tablet', 1, n);
    panel(t, NowPlayingPanel.cover);
    await t.pump();
    await shoot(t, 'full-tablet', 1 + n, n);
  });

  testWidgets('full cover upright: the melting cover shrinks over the lyrics, then back', (t) async {
    await start(t, 'player-apple', const ShotSize('w393', 393, 852));
    await shoot(t, 'full-phone', 0, 1);
    panel(t, NowPlayingPanel.lyrics);
    await t.pump();
    await shoot(t, 'full-phone', 1, n);
    panel(t, NowPlayingPanel.cover);
    await t.pump();
    await shoot(t, 'full-phone', 1 + n, n);
  });

  testWidgets('classic upright: the cover shrinks over the lyrics, then back', (t) async {
    await start(t, 'player-wide', const ShotSize('w393', 393, 852));
    await shoot(t, 'classic-phone', 0, 1);
    panel(t, NowPlayingPanel.lyrics);
    await t.pump();
    await shoot(t, 'classic-phone', 1, n);
    panel(t, NowPlayingPanel.cover);
    await t.pump();
    await shoot(t, 'classic-phone', 1 + n, n);
  });

  testWidgets('full cover turned on its side', (t) async {
    await start(t, 'player-apple', const ShotSize('t800', 800, 1280, dpr: 1));
    await shoot(t, 'full-turn', 0, 1);
    t.view.physicalSize = const Size(1280, 800);
    await t.pump();
    await shoot(t, 'full-turn', 1, n);
    t.view.physicalSize = const Size(800, 1280);
    await t.pump();
    await shoot(t, 'full-turn', 1 + n, n);
  });
}
