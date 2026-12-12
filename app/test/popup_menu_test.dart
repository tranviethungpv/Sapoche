import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/ui/widgets/player_bar.dart';

import 'fake_backend.dart';
import 'pump_app.dart';

/// A wide window with a song playing, on the list of liked songs: the player bar floats over the foot of the page. It is
/// taller than it is wide: a window on its side has the player beside the pages, with no bar.
Future<FakeBackend> _likedWithPlayer(WidgetTester tester, {required int songs}) async {
  final (backend, _) = await pumpApp(
    tester,
    listen: false,
    prepare: (b) => b.likedSongs = [
      for (var i = 0; i < songs; i++)
        Track(videoId: 'liked$i' 'xxxxx', title: 'Liked $i', artist: 'Artist $i', durMs: 180000),
    ],
  );
  // After pumpApp, which sets a window of its own
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = const Size(1400, 1500);
  backend.emit(StateEvent(sampleRoom()));
  backend.emit(const PositionEvent(PlayerPosition(playing: true, positionMs: 4000, durationMs: 200000)));
  backend.emit(const LibraryEvent());
  await tester.pumpAndSettle();
  await tester.tap(find.text(S.tabLibrary).last);
  await tester.pumpAndSettle();
  await tester.tap(find.text(S.likedSongs).last);
  await tester.pumpAndSettle();
  return backend;
}

void main() {
  group('the popup menu of a song on a wide window', () {
    testWidgets('anchors beside the song without repeating its head, with quick actions and grouped lines', (tester) async {
      await _likedWithPlayer(tester, songs: 3);
      await tester.tap(find.byIcon(CupertinoIcons.ellipsis).first);
      await tester.pumpAndSettle();
      expect(find.text(S.playNext), findsOneWidget);
      // Apple Music iOS 27: no song head in the floating menu (the row itself stays visible beside it)
      expect(find.text('Liked 0'), findsOneWidget);
      expect(find.byKey(const ValueKey('menu-like')), findsOneWidget);
      expect(find.byKey(const ValueKey('menu-share')), findsOneWidget);
    });

    testWidgets('opens above the button, clear of the player bar, when it would reach it', (tester) async {
      await _likedWithPlayer(tester, songs: 14);
      final bar = tester.getRect(find.byType(PlayerBar));
      final rows = find.byIcon(CupertinoIcons.ellipsis);
      // Exclude the AppBar's top-right More button (tooltip S.showMore) and pick the lowest track row above the bar
      final songDots = find.byTooltip(
        MaterialLocalizations.of(tester.element(find.byType(PlayerBar))).showMenuTooltip,
      );
      final lowest = [
        for (var i = 0; i < songDots.evaluate().length; i++) (i, tester.getCenter(songDots.at(i)).dy),
      ].where((r) => r.$2 < bar.top).reduce((a, b) => a.$2 > b.$2 ? a : b);
      await tester.tap(songDots.at(lowest.$1));
      await tester.pumpAndSettle();
      final menu = tester.getRect(find.byType(Material).last);
      expect(menu.bottom, lessThanOrEqualTo(bar.top), reason: 'the menu is above the bar: $menu against $bar');
      expect(find.text(S.playNext), findsOneWidget);
      expect(rows, findsWidgets);
    });

    testWidgets('closes, and nothing breaks, when the window turns into a phone while it is open', (tester) async {
      await _likedWithPlayer(tester, songs: 3);
      await tester.tap(find.byIcon(CupertinoIcons.ellipsis).at(1));
      await tester.pumpAndSettle();
      expect(find.text(S.playNext), findsOneWidget);
      // A tablet turned upright: the button the menu came from is made over as the one of a phone
      tester.view.physicalSize = const Size(420, 800);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(S.playNext), findsNothing);
      expect(find.byIcon(CupertinoIcons.ellipsis), findsWidgets);
    });

    testWidgets('closes when the window is turned between two wide layouts', (tester) async {
      await _likedWithPlayer(tester, songs: 3);
      await tester.tap(find.byIcon(CupertinoIcons.ellipsis).at(1));
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(700, 1000);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(S.playNext), findsNothing);
    });

    testWidgets('and the anchored menu of a phone closes cleanly when turned into a wide window', (tester) async {
      await _likedWithPlayer(tester, songs: 3);
      tester.view.physicalSize = const Size(420, 800);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(CupertinoIcons.ellipsis).first);
      await tester.pumpAndSettle();
      expect(find.text(S.playNext), findsOneWidget);
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(S.playNext), findsNothing);
    });

    testWidgets('the "+" of the library, a menu of its own, survives the window turning', (tester) async {
      await _likedWithPlayer(tester, songs: 1);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('library-add')));
      await tester.pumpAndSettle();
      expect(find.text(S.newFolder), findsOneWidget);
      tester.view.physicalSize = const Size(420, 800);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
