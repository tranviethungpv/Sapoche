// Frames of what moves, 20 ms apart, for a look at the motion: the player's changes (`docs/plans/2026-12-22-player-motion.md`)
// and the changes between pages, sheets, menus and dialogs (`docs/systems/ui-apple.md`).
//
//   MOTION_OUT=/some/folder [MOTION_ONLY=menu,dialog] flutter test test/shots/motion_frames_test.dart
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/backend.dart' show PositionEvent, StateEvent;
import 'package:sapoche/data/models.dart' show PlayerPosition;
import 'package:sapoche/strings.dart';
import 'package:sapoche/ui/chat_sheet.dart';
import 'package:sapoche/ui/collection_screen.dart';
import 'package:sapoche/ui/home_shell.dart';
import 'package:sapoche/ui/player/parts.dart' show NowPlayingPanel, PlayerToolbar;
import 'package:sapoche/ui/player/player_motion.dart';
import 'package:sapoche/ui/player_sheet.dart';
import 'package:sapoche/ui/scope.dart';
import 'package:sapoche/ui/sleep_sheet.dart';
import 'package:sapoche/ui/widgets/liquid/glass_snack_bar.dart';
import 'package:sapoche/ui/widgets/mini_player.dart';
import 'package:sapoche/ui/widgets/track_menu.dart';
import 'package:sapoche/ui/widgets/track_tile.dart';

import '../fake_backend.dart';
import 'motion_pops.dart';
import 'shot_covers.dart';
import 'shot_data.dart';
import 'shot_harness.dart';
import 'shot_screens.dart';

void main() => film();

/// Films every change, or the share [part] of [parts] of them (`tool/shots.py motion` runs several at once).
///
/// With [pops] nothing is written: every frame, 8 ms apart, goes through [PopFinder], and a change where something comes or
/// goes in one frame fails. With MOTION_OUT too, the frame before each and the frame itself are put there side by side.
void film({int part = 0, int parts = 1, bool pops = false}) {
  final out = Platform.environment['MOTION_OUT'];
  if (out == null && !pops) {
    test('draws the frames', () {}, skip: 'set MOTION_OUT to draw them');
    return;
  }
  final only = Platform.environment['MOTION_ONLY']?.split(',');
  setUpAll(() async {
    await loadFonts();
    if (out == null) return;
    final dir = Directory(out)..createSync(recursive: true);
    if (!pops) goldenFileComparator = FolderWriter(dir);
  });

  late FakeBackend backend;

  // The change being looked through, and where its steps are said
  final steps = <String>[];

  // The screen at rest before the change, what its first frame is held against; null ([touched]) where that is another
  // picture by right: a finger moved it, another tab takes its place at once, an alert blurs what is under it
  (Uint8List, int)? rest;
  void touched() => rest = null;

  Future<void> shoot(WidgetTester t, String name, int from, int n) async {
    if (pops) {
      if (n == 1) return;
      final finder = PopFinder(keep: out != null);
      final moving = rest == null;
      if (rest case final still?) finder.add(still);
      // Long enough for what comes after the motion has ended too
      for (var i = 0; i < 110; i++) {
        if (i > 0) await t.pump(const Duration(milliseconds: 8));
        finder.add(rest = await drawScreen(t));
      }
      final found = finder.pops(moving: moving);
      steps.addAll([for (final p in found) '$name${from == 1 ? '' : ' (back)'}: $p']);
      if (out != null) await finder.write(t, found, '$out/$name${from == 1 ? '' : '-back'}');
      return;
    }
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
        steps.clear();
        backend = await pumpShot(t, screen, ShotCombo(pops ? ShotSize(size.name, size.width, size.height, dpr: 1, top: size.top, bottom: size.bottom, side: size.side) : size, dark: dark));
        // A song that plays has its time go on under the motion, which is a step each second and is as it should be
        if (pops) backend.emit(const PositionEvent(PlayerPosition(playing: false, positionMs: 4000, durationMs: 200000)));
        await settleCovers(t);
        t.platformDispatcher.clearAccessibilityFeaturesTestValue();
        await t.pump();
        // The theme goes over to pages that slide, which takes it a moment
        await t.pump(const Duration(milliseconds: 300));
        await shoot(t, name, 0, 1);
        // What is still to come from the disk and the network comes in now, not in the middle of the motion
        await settleCovers(t);
        rest = pops ? await drawScreen(t) : null;
        await act(t);
        // What still runs (a long title, a timer) is not to outlive the test
        t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
        await t.pump(const Duration(seconds: 2));
        expect(steps, isEmpty, reason: 'these came or went in one frame');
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
    touched();
    await shoot(t, 'bars-fold', 1, n);
    await scroll(400);
    touched();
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
    final at = t.element(find.byType(PlayerToolbar));
    unawaited(showSleepSheet(at, AppScope.roomOf(at)));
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
    touched();
    await shoot(t, 'dialog', 1, n);
    await t.binding.handlePopRoute();
    await t.pump();
    await shoot(t, 'dialog', 1 + n, n);
  });

  // The rest of what the player does, in both styles: the queue, one panel for the other, the next song, on its side, and
  // up out of the bar and down into it
  const side = ShotSize('l844', 844, 390, side: 47, bottom: 21);
  const tablet = ShotSize('t1180', 1180, 820, dpr: 1, top: 24, bottom: 20);
  for (final style in ['apple', 'spotify']) {
    frames('queue-$style', 'player-$style', phone, thereAndBack('queue-$style', NowPlayingPanel.upNext));
    frames('side-$style', 'player-land-$style', side, thereAndBack('side-$style', NowPlayingPanel.lyrics), dark: true);
    frames('between-$style', 'player-$style', phone, (t) async {
      panel(t, NowPlayingPanel.lyrics);
      await t.pump();
      // The cover leaves with the second frame, and is there with the third
      for (var i = 0; i < 3; i++) {
        await t.pump(const Duration(seconds: 1));
      }
      rest = pops ? await drawScreen(t) : null;
      panel(t, NowPlayingPanel.upNext);
      await t.pump();
      await shoot(t, 'between-$style', 1, n);
      panel(t, NowPlayingPanel.lyrics);
      await t.pump();
      await shoot(t, 'between-$style', 1 + n, n);
    }, dark: true);
    frames('next-song-$style', 'player-$style', phone, (t) async {
      // One change before it: the cover on show was put there without motion, and would go without it
      backend.emit(StateEvent(busyRoom(index: 1)));
      await settleCovers(t);
      backend.emit(StateEvent(busyRoom(index: 2)));
      await t.pump();
      // The words are the other song's at once
      touched();
      await shoot(t, 'next-song-$style', 1, n);
    });
    for (final (where, size) in [('phone', phone), ('tablet', tablet)]) {
      final name = 'down-up-$style-$where';
      frames(name, where == 'phone' ? 'player-$style' : 'player-wide-$style', size, (t) async {
        final sheet = PlayerSheetScope.of(t.element(find.byType(CoverFlightLayer)));
        sheet.close();
        await t.pump();
        await shoot(t, name, 1, n);
        sheet.open();
        await t.pump();
        await shoot(t, name, 1 + n, n);
      });
    }
    // Pulled down by a finger and let go of: it comes back up
    frames('pull-$style', 'player-$style', phone, (t) async {
      final finger = await t.startGesture(const Offset(196, 200));
      for (var i = 0; i < 12; i++) {
        await finger.moveBy(const Offset(0, 8));
        await t.pump(const Duration(milliseconds: 16));
      }
      await t.pump(const Duration(milliseconds: 200));
      await finger.up();
      await t.pump();
      touched();
      await shoot(t, 'pull-$style', 1, n);
    });
  }

  // From a tab to another, and to the search
  frames('tabs', 'home-in-room', phone, (t) async {
    await t.tap(find.text(S.tabLibrary).last);
    await t.pump();
    touched();
    await shoot(t, 'tabs', 1, n);
    await t.tap(find.byTooltip(S.tabSearch).last);
    await t.pump();
    touched();
    await shoot(t, 'tabs', 1 + n, n);
  });

  // The lyrics opened from their card, with the page scrolled down to it
  frames('card-lyrics', 'player-spotify', phone, (t) async {
    await t.drag(find.byType(CustomScrollView).first, const Offset(0, -420));
    await t.pump(const Duration(seconds: 1));
    await settleCovers(t);
    rest = pops ? await drawScreen(t) : null;
    panel(t, NowPlayingPanel.lyrics);
    await t.pump();
    await shoot(t, 'card-lyrics', 1, n);
    panel(t, NowPlayingPanel.cover);
    await t.pump();
    await shoot(t, 'card-lyrics', 1 + n, n);
  }, dark: true);

  // The field of the search touched, which goes up in place of the title, and left again
  frames('search-field', 'search-idle', phone, (t) async {
    await t.tap(find.byType(TextField).first);
    await t.pump();
    await shoot(t, 'search-field', 1, n);
    await t.tap(find.byKey(const ValueKey('search-cancel')));
    await t.pump();
    await shoot(t, 'search-field', 1 + n, n);
  });

  // The chat, the profile of someone in the room's picker of reactions, and the sheet in the middle of a wide window
  frames('chat', 'room', phone, (t) async {
    showChatSheet(t.element(find.byType(HomeShell)));
    await t.pump();
    await shoot(t, 'chat', 1, n);
    await t.binding.handlePopRoute();
    await t.pump();
    await shoot(t, 'chat', 1 + n, n);
  });
  frames('card', 'player-wide-spotify', tablet, (t) async {
    showChatSheet(t.element(find.byType(HomeShell)));
    await t.pump();
    await shoot(t, 'card', 1, n);
    await t.binding.handlePopRoute();
    await t.pump();
    await shoot(t, 'card', 1 + n, n);
  });

  // An alert closed before it is all there goes from where it is
  frames('dialog-early', 'account-page', phone, (t) async {
    await t.tap(find.byKey(const ValueKey('account-sign-out-all')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 80));
    await t.binding.handlePopRoute();
    await t.pump();
    touched();
    await shoot(t, 'dialog-early', 1, n);
  });

  // A word at the foot of the page, and its going
  frames('toast', 'home-in-room', phone, (t) async {
    ScaffoldMessenger.of(t.element(find.byType(MiniPlayer))).showSnackBar(GlassSnackBar(content: const Text('Added to the queue')));
    await t.pump();
    await shoot(t, 'toast', 1, n);
    ScaffoldMessenger.of(t.element(find.byType(MiniPlayer))).hideCurrentSnackBar();
    await t.pump();
    await shoot(t, 'toast', 1 + n, n);
  });

  // Settings: a page further in, and Back
  frames('settings', 'settings', phone, (t) async {
    await t.tap(find.byKey(const ValueKey('settings-appearance')));
    await t.pump();
    await shoot(t, 'settings', 1, n);
    await t.binding.handlePopRoute();
    await t.pump();
    await shoot(t, 'settings', 1 + n, n);
  });

  // Songs picked in a list: the rings come, the tabs give their place to the button, and all goes back. On a phone with the
  // player at the foot, in a wide window, in Search (where the bar comes in the place of the scope), on the page of the queue
  // and in the queue of the player
  Future<void> picking(WidgetTester t, String name, Finder from) async {
    await t.tap(from);
    await t.pump();
    await shoot(t, name, 1, n);
    await t.tap(find.byKey(const ValueKey('select-close')).hitTestable().last);
    await t.pump();
    await shoot(t, name, 1 + n, n);
  }

  Future<void> fromMenu(WidgetTester t, String name) async {
    await t.tap(find.byType(TrackMenu).hitTestable().first);
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(seconds: 1));
    // The menu goes as the picking starts
    touched();
    await picking(t, name, find.byKey(const ValueKey('menu-select')));
  }

  frames('select-phone', 'liked', phone, (t) => fromMenu(t, 'select-phone'));
  frames('select-wide', 'liked', const ShotSize('t1280', 1280, 800, dpr: 1), (t) => fromMenu(t, 'select-wide'));
  frames('select-search', 'search', phone, (t) => fromMenu(t, 'select-search'));
  frames('select-listen', 'room', phone, (t) => picking(t, 'select-listen', find.byKey(const ValueKey('queue-select')).hitTestable().first));
  for (final style in ['apple', 'spotify']) {
    frames('select-queue-$style', 'player-$style', phone, (t) async {
      panel(t, NowPlayingPanel.upNext);
      await t.pump();
      for (var i = 0; i < 3; i++) {
        await t.pump(const Duration(seconds: 1));
      }
      rest = pops ? await drawScreen(t) : null;
      await picking(t, 'select-queue-$style', find.byKey(const ValueKey('queue-select')).hitTestable().first);
    }, dark: true);
  }
}
