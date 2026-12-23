import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/ui/home_page.dart';
import 'package:sapoche/ui/home_shell.dart';
import 'package:sapoche/ui/player_sheet.dart';
import 'package:sapoche/ui/now_playing_page.dart';
import 'package:sapoche/ui/player/lyrics_view.dart';
import 'package:sapoche/ui/player/up_next_view.dart' show RepeatButton;
import 'package:sapoche/ui/widgets/liquid/liquid_tab_bar.dart';
import 'package:sapoche/ui/widgets/mini_player.dart';
import 'package:sapoche/ui/widgets/playback_bar.dart';
import 'package:sapoche/ui/widgets/transport.dart';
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
      // A browser on a phone on its side is laid out as upright, in a column in the middle
      (844.0, 390.0, ShellLayout.bars),
      (667.0, 375.0, ShellLayout.bars),
      (599.0, 900.0, ShellLayout.bars),
      (540.0, 360.0, ShellLayout.bars),
      (600.0, 900.0, ShellLayout.tabs),
      (820.0, 1180.0, ShellLayout.tabs),
      (839.0, 480.0, ShellLayout.tabs),
      (840.0, 480.0, ShellLayout.sidebar),
      (915.0, 412.0, ShellLayout.bars),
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
      await tapPlayerBar(tester);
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

  group('under the tabs at the top', () {
    testWidgets('the tabs are in one row at the top and open pages', (
      tester,
    ) async {
      await pumpAt(tester, 820, 1180);
      final bar = tester.getRect(find.byType(LiquidTabBar));
      expect(bar.center.dx, closeTo(410, 0.5));
      expect(bar.bottom, lessThan(70));
      for (final name in [S.tabHome, S.tabLibrary, S.tabRoom, S.tabSearch]) {
        expect(
          find.descendant(
            of: find.byType(LiquidTabBar),
            matching: find.text(name),
          ),
          findsOneWidget,
        );
      }
      // The page starts under them, and its account is on it
      expect(
        tester.getRect(find.byKey(const ValueKey('account-button'))).top,
        greaterThanOrEqualTo(bar.bottom),
      );
      await tester.tap(find.text(S.tabRoom).first);
      await tester.pumpAndSettle();
      expect(find.text('Song 0'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    for (final width in [600.0, 744.0, 820.0]) {
      testWidgets('the player bar floats in the middle, within $width', (
        tester,
      ) async {
        await pumpAt(tester, width, 1180);
        expect(find.byType(MiniPlayer), findsNothing);
        final bar = tester.getRect(find.byType(PlayerBar));
        expect(bar.left, greaterThanOrEqualTo(12));
        expect(bar.center.dx, closeTo(width / 2, 0.5));
        expect(bar.bottom, lessThanOrEqualTo(1180 - 12));
        // Shuffle and repeat are left to the queue where the song would have no room for its name
        expect(
          find.byType(RepeatButton),
          width < 724 ? findsNothing : findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the button at the left slides the sidebar in, and a choice, a touch beside it or Back puts it away', (
      tester,
    ) async {
      await pumpAt(tester, 820, 1180);
      final open = find.byKey(const ValueKey('sidebar-open'));
      final shade = find.byKey(const ValueKey('sidebar-shade'));
      expect(shade, findsNothing);
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(shade, findsOneWidget);
      await tester.tap(find.text(S.likedSongs));
      await tester.pumpAndSettle();
      expect(shade, findsNothing);
      expect(find.text(S.likedSongs), findsOneWidget, reason: 'the list');

      await tester.tap(open);
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(700, 600));
      await tester.pumpAndSettle();
      expect(shade, findsNothing);

      await tester.tap(open);
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(shade, findsNothing);
      expect(find.text(S.likedSongs), findsOneWidget, reason: 'the list under it stays');
    });

    testWidgets('turning the tablet changes the tabs for the sidebar, and the diary is told', (
      tester,
    ) async {
      final backend = await pumpAt(tester, 820, 1180);
      AppLog.attach(backend.note);
      await resize(tester, 1180, 820);
      await resize(tester, 1190, 820);
      await resize(tester, 820, 1180);
      expect(
        backend.notes.where((n) => n.startsWith('shell:')),
        ['shell: sidebar 1180x820', 'shell: tabs-top 820x1180'],
      );
    });
  });

  for (final (width, height, bar) in [(393.0, 852.0, MiniPlayer), (820.0, 1180.0, PlayerBar), (1180.0, 820.0, PlayerBar)]) {
    testWidgets('${width}x$height: next and previous beside the song are the double triangles of Apple Music', (tester) async {
      await pumpAt(tester, width, height);
      Finder glyph(IconData icon) => find.descendant(of: find.byType(bar), matching: find.byIcon(icon));
      expect(glyph(CupertinoIcons.forward_fill), findsOneWidget);
      expect(glyph(CupertinoIcons.backward_fill), bar == PlayerBar ? findsOneWidget : findsNothing);
      expect(glyph(CupertinoIcons.forward_end_fill), findsNothing);
      expect(glyph(CupertinoIcons.backward_end_fill), findsNothing);
    });
  }

  testWidgets('a turned window has Home where a window opened that way has it', (tester) async {
    for (final (first, then) in const [(Size(1180, 820), Size(820, 1180)), (Size(820, 1180), Size(1180, 820))]) {
      await pumpAt(tester, first.width, first.height);
      double top() => tester.getTopLeft(find.descendant(of: find.byKey(const ValueKey('home-list')), matching: find.text(S.tabHome)).first).dy;
      await resize(tester, then.width, then.height);
      await tester.pump(const Duration(milliseconds: 600));
      final turned = top();
      await tester.pumpWidget(const SizedBox());
      await pumpAt(tester, then.width, then.height);
      expect(turned, top());
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('beside the sidebar of the smallest window, the song still has room for its name', (
    tester,
  ) async {
    await pumpAt(tester, 840, 700);
    final bar = find.byType(PlayerBar);
    final line = find.descendant(of: bar, matching: find.byType(PlaybackBar));
    expect(tester.getSize(line).width, greaterThanOrEqualTo(160));
    // The way back is left to the full player there, and is in the bar of a wider one
    Finder back() => find.descendant(of: bar, matching: find.byWidgetPredicate((w) => w is SkipButton && !w.forward));
    expect(back(), findsNothing);
    await resize(tester, 1024, 768);
    expect(back(), findsOneWidget);
    expect(tester.takeException(), isNull);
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
        await tester.tap(find.byKey(const ValueKey('sidebar-settings')));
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
      // The gear is at the foot of the sidebar, beside the account
      await tester.tap(find.byKey(const ValueKey('sidebar-settings')));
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
