import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/ui/home_page.dart';
import 'package:sapoche/ui/home_shell.dart';
import 'package:sapoche/ui/player_sheet.dart';
import 'package:sapoche/ui/now_playing_page.dart';
import 'package:sapoche/ui/player/lyrics_view.dart';
import 'package:sapoche/ui/widgets/mini_player.dart';
import 'package:sapoche/ui/widgets/player_bar.dart';
import 'package:sapoche/ui/widgets/track_menu.dart';

import 'fake_backend.dart';
import 'landscape_test.dart' show resize;
import 'pump_app.dart';

/// Opens the app at [width] x [height] dp with a song playing, on the home page.
Future<FakeBackend> pumpAt(
  WidgetTester tester,
  double width,
  double height,
) async {
  final (backend, _) = await pumpApp(tester, listen: false);
  backend.emit(StateEvent(sampleRoom()));
  backend.emit(
    const PositionEvent(
      PlayerPosition(playing: true, positionMs: 4000, durationMs: 200000),
    ),
  );
  await resize(tester, width, height);
  await tester.pump(const Duration(milliseconds: 600));
  expect(tester.takeException(), isNull);
  return backend;
}

const songA = Track(
  videoId: 'aaaaaaaaaaa',
  title: 'Alpha',
  artist: 'Ann',
  durMs: 200000,
);
const songB = Track(
  videoId: 'bbbbbbbbbbb',
  title: 'Beta',
  artist: 'Ben',
  durMs: 180000,
);

/// The layout as the pages see it: from inside the home screen, where the window and the player beside the pages are known.
ShellLayout layoutOf(WidgetTester tester) =>
    HomeShell.layoutOf(tester.element(find.byType(PlayerSheetScope)));

void main() {
  group('the layout follows the width of the window', () {
    for (final (width, height, layout) in [
      (390.0, 844.0, ShellLayout.bars),
      // A phone on its side keeps its tabs up the side
      (844.0, 390.0, ShellLayout.rail),
      (667.0, 375.0, ShellLayout.rail),
      (599.0, 900.0, ShellLayout.bars),
      (540.0, 360.0, ShellLayout.bars),
      (820.0, 1180.0, ShellLayout.rail),
      (915.0, 412.0, ShellLayout.rail),
      (1024.0, 768.0, ShellLayout.sidebar),
      (1180.0, 820.0, ShellLayout.sidebar),
      (1280.0, 800.0, ShellLayout.sidebar),
      (1440.0, 900.0, ShellLayout.sidebar),
      (1920.0, 1080.0, ShellLayout.sidebar),
      (1180.0, 1500.0, ShellLayout.sidebar),
    ]) {
      testWidgets('${width}x$height is $layout', (tester) async {
        await pumpAt(tester, width, height);
        expect(layoutOf(tester), layout);
        expect(tester.takeException(), isNull);
      });
    }
  });

  // A song tapped in a list replaces the queue: the native side reports it empty, then full, a moment apart
  for (final (width, height) in [(390.0, 844.0), (1280.0, 800.0)]) {
    testWidgets(
      'at ${width}x$height a queue that empties and fills at once keeps the player bar whole',
      (tester) async {
        final backend = await pumpAt(tester, width, height);
        for (var i = 0; i < 3; i++) {
          backend.emit(
            StateEvent(sampleRoom(local: true, songs: 0, phase: 'idle')),
          );
          // One frame apart: the capsule that leaves is still in the tree when the next one comes
          await tester.pump();
          backend.emit(
            StateEvent(sampleRoom(local: true, phase: 'paused', loading: true)),
          );
          await tester.pump();
        }
        await tester.pump(const Duration(milliseconds: 600));
        expect(tester.takeException(), isNull);
        expect(find.text('Song 0'), findsWidgets);
      },
    );
  }

  group('a window on its side with a song playing', () {
    // No player beside the pages: they have the whole window, and the song is in the mini player or the player bar
    for (final (width, height, bar) in [
      (844.0, 390.0, false),
      (1024.0, 768.0, true),
      (1180.0, 820.0, true),
      (1280.0, 800.0, true),
      (1440.0, 900.0, true),
    ]) {
      testWidgets('${width}x$height: the pages have the window, the song is in the ${bar ? 'player bar' : 'mini player'}', (
        tester,
      ) async {
        await pumpAt(tester, width, height);
        expect(find.byType(NowPlayingPage), findsNothing);
        expect(find.byType(bar ? PlayerBar : MiniPlayer), findsOneWidget);
        final page = tester.element(find.byType(HomePage).first);
        expect(MediaQuery.sizeOf(page), Size(width, height));
        expect(HomeShell.windowOf(page), Size(width, height));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the player opens over the whole window, and Back and Escape close it', (tester) async {
      await pumpAt(tester, 1280, 800);
      await tester.tapAt(tester.getTopLeft(find.byType(PlayerBar)) + const Offset(40, 30));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(NowPlayingPage)), const Rect.fromLTWH(0, 0, 1280, 800));
      await tester.tap(find.byTooltip(S.lyrics));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(LyricsView), findsOneWidget);
      // Back closes the panel first, then the player
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(LyricsView), findsNothing);
      expect(find.byType(NowPlayingPage), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(PlayerBar), findsOneWidget);
      expect(find.byType(NowPlayingPage), findsNothing);
    });
  });

  group('beside a rail', () {
    testWidgets('the tabs are in a column on the left and open pages', (
      tester,
    ) async {
      await pumpAt(tester, 820, 1180);
      final home = tester.getRect(find.text(S.tabHome).last);
      final listen = tester.getRect(find.text(S.tabRoom));
      expect(home.left, lessThan(100));
      expect(listen.top, greaterThan(home.top));
      expect(find.byType(MiniPlayer), findsOneWidget);
      await tester.tap(find.text(S.tabRoom));
      await tester.pumpAndSettle();
      expect(find.text('Song 0'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the mini player floats clear of the rail, within the screen', (
      tester,
    ) async {
      await pumpAt(tester, 820, 1180);
      final mini = tester.getRect(find.byType(MiniPlayer));
      expect(mini.left, greaterThan(100));
      expect(mini.right, lessThanOrEqualTo(820));
      expect(mini.bottom, lessThanOrEqualTo(1180));
      expect(mini.width, lessThanOrEqualTo(520));
    });
  });

  // A window that is taller than it is wide has no player beside the pages, so the bar runs along the bottom
  group('beside a sidebar', () {
    testWidgets('has the search field, the tabs and the playlists', (
      tester,
    ) async {
      await pumpAt(tester, 1400, 1500);
      expect(find.text(S.tabSearch), findsWidgets);
      expect(find.text(S.tabLibrary), findsWidgets);
      expect(find.text(S.likedSongs), findsOneWidget);
      expect(find.text(S.downloadedSongs), findsOneWidget);
      expect(find.byType(PlayerBar), findsOneWidget);
      expect(find.byType(MiniPlayer), findsNothing);
    });

    testWidgets('a liked-songs row opens that list of the library', (
      tester,
    ) async {
      await pumpAt(tester, 1400, 1500);
      await tester.tap(find.text(S.likedSongs));
      await tester.pumpAndSettle();
      // Its title, and the row of the sidebar that opened it
      expect(find.text(S.likedSongs), findsNWidgets(2));
      expect(find.byTooltip(S.downloadAll), findsNothing);
    });

    testWidgets('the music on the phone has a row, which opens its list', (
      tester,
    ) async {
      await pumpAt(tester, 1400, 1500);
      expect(find.text(S.localMusic), findsOneWidget);
      await tester.tap(find.text(S.localMusic));
      await tester.pumpAndSettle();
      // The page that opened, and the row of the sidebar
      expect(find.text(S.localMusic), findsNWidgets(2));
    });

    testWidgets(
      'tapping an already-open library list in the sidebar does not reopen it',
      (tester) async {
        final backend = await pumpAt(tester, 1400, 1500);
        await backend.createPlaylist('Road trip', [songA]);
        await backend.createPlaylist('Late night', [songB]);
        backend.emit(const LibraryEvent());
        await tester.pumpAndSettle();

        // Liked songs: tapping again leaves the exact same route in place
        await tester.tap(find.text(S.likedSongs));
        await tester.pumpAndSettle();
        final likedRoute = ModalRoute.of(tester.element(find.text(S.likedSongs).last));
        await tester.tap(find.text(S.likedSongs).first);
        await tester.pumpAndSettle();
        expect(
          ModalRoute.of(tester.element(find.text(S.likedSongs).last)),
          same(likedRoute),
        );

        // Saved playlist: tapping again does not recreate the route or reload its tracks
        await tester.tap(find.text('Road trip'));
        await tester.pumpAndSettle();
        final playlistRoute = ModalRoute.of(tester.element(find.text('Road trip').last));
        backend.calls.clear();
        await tester.tap(find.text('Road trip').first);
        await tester.pumpAndSettle();
        expect(
          ModalRoute.of(tester.element(find.text('Road trip').last)),
          same(playlistRoute),
        );
        expect(backend.calls.where((c) => c.startsWith('playlistTracks')), isEmpty);

        // Switching to Home and back to the same playlist keeps the existing route
        await tester.tap(find.text(S.tabHome).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Road trip').first);
        await tester.pumpAndSettle();
        expect(
          ModalRoute.of(tester.element(find.text('Road trip').last)),
          same(playlistRoute),
        );
        expect(backend.calls.where((c) => c.startsWith('playlistTracks')), isEmpty);

        // Opening Settings on top of the playlist, then tapping the playlist pops back to it
        await tester.tap(find.text(S.settingsTitle).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Road trip').first);
        await tester.pumpAndSettle();
        expect(
          ModalRoute.of(tester.element(find.text('Road trip').last)),
          same(playlistRoute),
        );

        // Tapping a different playlist switches to it normally
        await tester.tap(find.text('Late night').first);
        await tester.pumpAndSettle();
        expect(find.text('Late night'), findsNWidgets(2));
        expect(find.text('Beta'), findsOneWidget);
      },
    );

    testWidgets('the player bar runs along the bottom, right of the sidebar', (
      tester,
    ) async {
      await pumpAt(tester, 1400, 1500);
      final bar = tester.getRect(find.byType(PlayerBar));
      expect(bar.left, greaterThan(250));
      expect(bar.right, lessThanOrEqualTo(1400));
      expect(bar.bottom, lessThanOrEqualTo(1500));
      expect(bar.height, PlayerBar.height);
    });

    testWidgets('the bar opens the player, and its lyrics button the lyrics', (
      tester,
    ) async {
      await pumpAt(tester, 1400, 1500);
      await tester.tap(find.byTooltip(S.lyrics));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.byType(LyricsView), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('tapping the bar opens the player on the cover', (
      tester,
    ) async {
      await pumpAt(tester, 1400, 1500);
      await tester.tap(
        find.descendant(
          of: find.byType(PlayerBar),
          matching: find.text('Song 0'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.byType(LyricsView), findsNothing);
      expect(find.byType(NowPlayingPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Escape closes the player', (tester) async {
      await pumpAt(tester, 1400, 1500);
      await tester.tap(
        find.descendant(
          of: find.byType(PlayerBar),
          matching: find.text('Song 0'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.byType(NowPlayingPage), findsNothing);
    });

    testWidgets('settings show a topic beside the list', (tester) async {
      await pumpAt(tester, 1400, 1500);
      // Beside a sidebar there is no gear at the top of Home: Settings is a row of the sidebar
      expect(find.byTooltip(S.settingsTitle), findsNothing);
      await tester.tap(find.text(S.settingsTitle).last);
      await tester.pumpAndSettle();
      // The list, and the topic that is open beside it
      expect(find.byKey(const ValueKey('settings-appearance')), findsOneWidget);
      expect(find.byKey(const ValueKey('theme-system')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('settings-language')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('language-vi')), findsOneWidget);
      expect(find.byKey(const ValueKey('theme-system')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('keys', () {
    testWidgets('Space plays or pauses', (tester) async {
      final backend = await pumpAt(tester, 1280, 800);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(backend.calls, contains('pause'));
    });

    testWidgets('the slash key opens Search with the cursor in the field', (
      tester,
    ) async {
      await pumpAt(tester, 1280, 800);
      await tester.sendKeyEvent(LogicalKeyboardKey.slash);
      await tester.pumpAndSettle();
      final field = tester.widget<EditableText>(find.byType(EditableText));
      expect(field.focusNode.hasFocus, isTrue);
    });
  });

  group('a mouse and a remote', () {
    testWidgets('a right click on a song opens its menu', (tester) async {
      final (backend, _) = await pumpApp(tester, listen: false);
      backend.likedSongs = [songA, songB];
      backend.emit(const StateEvent(RoomSnapshot()));
      await resize(tester, 1280, 800);
      await tester.tap(find.text(S.likedSongs));
      await tester.pumpAndSettle();
      backend.emit(const LibraryEvent());
      await tester.pumpAndSettle();
      // The sidebar row and the list's own title both read this; the list's rows are what the menu is for
      expect(find.byType(TrackMenu), findsWidgets);
      await tester.tap(find.text('Alpha'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(find.text(S.playNext), findsOneWidget);
      expect(find.text(S.addToQueue), findsOneWidget);
    });

    testWidgets('the arrows of a remote move the focus from row to row', (
      tester,
    ) async {
      await pumpAt(tester, 1280, 800);
      // Tab goes through the buttons at the top of the page (the Room chip, the gear), then to the sidebar's first row;
      // the arrows then walk down its column
      for (var i = 0; i < 6; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        if ((FocusManager.instance.primaryFocus?.rect.left ?? 999) < 300) break;
      }
      expect(FocusManager.instance.primaryFocus?.rect.left, lessThan(300));
      final seen = <FocusNode?>{FocusManager.instance.primaryFocus};
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        seen.add(FocusManager.instance.primaryFocus);
      }
      // The sidebar's rows are in a column: the arrows go down it, one row at a time
      expect(seen.whereType<FocusNode>().length, greaterThan(1));
      expect(tester.takeException(), isNull);
    });
  });

  group('the pages in a big window', () {
    testWidgets('1920x1080: every tab opens without an overflow', (
      tester,
    ) async {
      await pumpAt(tester, 1920, 1080);
      for (final tab in [S.tabLibrary, S.tabRoom, S.tabHome]) {
        await tester.tap(find.text(tab).first);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: tab);
      }
    });

    testWidgets('home keeps to a readable width in the middle', (tester) async {
      await pumpAt(tester, 1920, 2000);
      await tester.tap(find.text(S.tabHome).first);
      await tester.pumpAndSettle();
      final title = tester.getRect(
        find.descendant(
          of: find.byType(HomePage),
          matching: find.text(S.tabHome),
        ),
      );
      // The page is 1180 wide in the middle of what is left of the sidebar: its title is not at the sidebar's edge
      expect(title.left, greaterThan(300));
    });
  });
}
