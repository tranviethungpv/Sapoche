import 'dart:async';
import 'dart:ui' show CheckedState, SemanticsAction;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/library_controller.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/music_models.dart';
import 'package:sapoche/data/room_controller.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/ui/collection_screen.dart';
import 'package:sapoche/ui/home_shell.dart';
import 'package:sapoche/ui/player/up_next_view.dart';
import 'package:sapoche/ui/widgets/liquid/liquid_tab_bar.dart';
import 'package:sapoche/ui/widgets/mini_player.dart';
import 'package:sapoche/ui/widgets/track_menu.dart';
import 'package:sapoche/ui/widgets/track_tile.dart';

import 'fake_backend.dart';
import 'landscape_test.dart' show resize;
import 'pump_app.dart';
import 'tv_test.dart' show focused, press, pumpTv, unreachable;

/// Songs picked in a list and put into a playlist together (`docs/plans/2026-12-31-select-many-songs.md`).
MusicTrack song(int i, {String? title}) => MusicTrack(
  videoId: 's${'$i'.padLeft(10, '0')}',
  title: title ?? 'Track $i',
  artist: 'Zen',
  durMs: 200000,
  isSong: true,
);

final action = find.byKey(const ValueKey('select-add'));
final close = find.byKey(const ValueKey('select-close'));
final all = find.byKey(const ValueKey('select-all'));
final rings = find.byIcon(CupertinoIcons.circle);
final checks = find.byIcon(CupertinoIcons.checkmark_circle_fill);

/// What the app wrote into the diary about it.
List<String> diary(FakeBackend b) => [
  for (final line in b.notes)
    if (line.contains('select: ')) line.substring(line.indexOf('select: ')),
];

Future<(FakeBackend, RoomController)> start(
  WidgetTester tester, {
  RoomSnapshot state = const RoomSnapshot(),
  void Function(FakeBackend b)? prepare,
  bool listen = false,
}) async {
  final (backend, room) = await pumpApp(
    tester,
    listen: listen,
    prepare: (b) {
      b.playlistNames[1] = 'Mix';
      b.playlistSongs[1] = [];
      prepare?.call(b);
    },
  );
  AppLog.attach(backend.note);
  addTearDown(() => AppLog.attach((_, {tag = '', level}) async {}));
  backend.emit(StateEvent(state));
  backend.emit(const LibraryEvent());
  await tester.pumpAndSettle();
  return (backend, room);
}

/// Liked songs, with [n] of them.
Future<(FakeBackend, RoomController)> liked(WidgetTester tester, {int n = 5, RoomSnapshot state = const RoomSnapshot()}) async {
  final found = await start(tester, state: state, prepare: (b) => b.likedSongs = [for (var i = 0; i < n; i++) song(i)]);
  await tester.tap(find.text(S.tabLibrary));
  await tester.pumpAndSettle();
  await tester.tap(find.text(S.likedSongs));
  await tester.pumpAndSettle();
  return found;
}

Future<void> fromPage(WidgetTester tester) async {
  await tester.tap(find.byTooltip(S.showMore).last);
  await tester.pumpAndSettle();
  await tester.tap(find.text(S.selectSongs).last);
  await tester.pumpAndSettle();
}

Future<void> fromSong(WidgetTester tester, Finder row) async {
  await tester.tap(find.descendant(of: row, matching: find.byType(TrackMenu)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('menu-select')));
  await tester.pumpAndSettle();
}

Finder row(int i) => find.ancestor(of: find.text('Track $i'), matching: find.byType(TrackTile));

Future<void> addTo(WidgetTester tester, String playlist) async {
  await tester.tap(action);
  await tester.pumpAndSettle();
  await tester.tap(find.text(playlist).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('from the menu of a song it is picked, others are touched, and all go in the order of the list', (tester) async {
    final (backend, _) = await liked(tester);
    await fromSong(tester, row(2));
    expect(find.text(S.selectedCount(1)), findsOneWidget);
    expect(checks, findsOneWidget);
    expect(rings, findsNWidgets(4));

    // The words and the cover stay where they are, and a touch plays nothing
    await tester.tap(find.text('Track 4'), warnIfMissed: false);
    await tester.tap(find.text('Track 0'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text(S.selectedCount(3)), findsOneWidget);
    expect(backend.calls.where((c) => c.startsWith('play') && c != 'playlists'), isEmpty);

    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.text(S.addSongCount(3)), findsOneWidget);
    await tester.tap(find.text('Mix').last);
    await tester.pumpAndSettle();
    expect(backend.calls, contains('addToPlaylist 1 s0000000000,s0000000002,s0000000004'));
    expect(find.text('Added 3 songs to Mix'), findsOneWidget);

    // Done: the page and the tabs are as they were
    expect(action, findsNothing);
    expect(rings, findsNothing);
    expect(find.byType(LiquidTabBar).hitTestable(), findsOneWidget);
    expect(diary(backend), [
      'select: on from=song list=liked',
      'select: added n=3 skipped=0 full=no new=no',
      'select: off reason=done',
    ]);
  });

  testWidgets('the row does not move as picking starts and ends', (tester) async {
    await liked(tester);
    Rect at(String text) => tester.getRect(find.text(text));
    final before = [at('Track 0'), at('Track 3'), tester.getRect(row(1))];
    await fromPage(tester);
    expect([at('Track 0'), at('Track 3'), tester.getRect(row(1))], before);
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect([at('Track 0'), at('Track 3'), tester.getRect(row(1))], before);
  });

  testWidgets('from the menu of the page nothing is picked yet, and the button waits for a song', (tester) async {
    final (backend, _) = await liked(tester);
    await fromPage(tester);
    expect(checks, findsNothing);
    expect(find.text(S.selectSongs), findsOneWidget);
    expect(find.byType(LiquidTabBar).hitTestable(), findsNothing, reason: 'the button is in the place of the tabs');
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.text(S.newPlaylist), findsNothing);

    await tester.tap(find.text('Track 1'), warnIfMissed: false);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Track 1'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(checks, findsNothing, reason: 'a second touch lets go of it');
    expect(diary(backend), ['select: on from=page list=liked']);
  });

  testWidgets('all are picked at once, and let go of at once', (tester) async {
    final (backend, _) = await liked(tester, n: 40);
    await fromPage(tester);
    await tester.tap(all);
    await tester.pumpAndSettle();
    expect(find.text(S.selectedCount(40)), findsOneWidget, reason: 'the ones out of sight too');
    expect(find.text(S.selectNone), findsOneWidget);
    await tester.tap(all);
    await tester.pumpAndSettle();
    expect(checks, findsNothing);
    await tester.tap(all);
    await tester.pumpAndSettle();
    await addTo(tester, 'Mix');
    expect(backend.playlistSongs[1], hasLength(40));
  });

  testWidgets('the bars stay open under a finger that scrolls, with the button where it was', (tester) async {
    await liked(tester, n: 40);
    await fromPage(tester);
    final before = tester.getRect(action);
    await tester.drag(find.byType(TrackTile).first, const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(tester.getRect(action), before);
    // The last row can be scrolled clear of the button
    await tester.scrollUntilVisible(row(39), 400, scrollable: find.ancestor(of: find.byType(TrackTile).last, matching: find.byType(Scrollable)).first);
    await tester.drag(find.byType(TrackTile).last, const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(tester.getRect(row(39)).bottom, lessThan(before.top));
  });

  testWidgets('from a page scrolled down, with the bars folded, they open for the button', (tester) async {
    await liked(tester, n: 40, state: sampleRoom(local: true));
    await tester.drag(find.byType(TrackTile).first, const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(find.byType(LiquidTabBar).hitTestable(), findsNothing, reason: 'folded');
    await fromSong(tester, find.byType(TrackTile).at(3));
    expect(action.hitTestable(), findsOneWidget);
    expect(tester.getRect(find.byType(MiniPlayer)).bottom, lessThan(tester.getRect(action).top));
  });

  group('what is said', () {
    Future<FakeBackend> add(WidgetTester tester, {required List<Track> there, int picked = 3}) async {
      final (backend, _) = await liked(tester);
      backend.playlistSongs[1] = there;
      await fromPage(tester);
      for (var i = 0; i < picked; i++) {
        await tester.tap(find.text('Track $i'), warnIfMissed: false);
      }
      await tester.pumpAndSettle();
      await addTo(tester, 'Mix');
      return backend;
    }

    testWidgets('one song', (tester) async {
      await add(tester, there: [], picked: 1);
      expect(find.text('Added to Mix'), findsOneWidget);
    });

    testWidgets('some were there already', (tester) async {
      final backend = await add(tester, there: [song(0), song(2)]);
      expect(find.text('Added 1 song, 2 already in Mix'), findsOneWidget);
      expect(diary(backend), contains('select: added n=1 skipped=2 full=no new=no'));
      expect(action, findsNothing);
    });

    testWidgets('all were there already', (tester) async {
      await add(tester, there: [song(0), song(1), song(2)]);
      expect(find.text('Already in Mix'), findsOneWidget);
      expect(action, findsNothing);
    });

    testWidgets('the playlist fills up on the way', (tester) async {
      final backend = await add(tester, there: [for (var i = 0; i < LibraryController.maxPlaylist - 2; i++) song(1000 + i)]);
      expect(find.text('Added 2 songs, Mix is full (500 songs)'), findsOneWidget);
      expect(diary(backend), contains('select: added n=2 skipped=0 full=yes new=no'));
    });

    testWidgets('the playlist is full: nothing went in, and the songs stay picked', (tester) async {
      await add(tester, there: [for (var i = 0; i < LibraryController.maxPlaylist; i++) song(1000 + i)]);
      expect(find.text('Mix is full (500 songs)'), findsOneWidget);
      expect(find.text(S.selectedCount(3)), findsOneWidget);
      expect(action, findsOneWidget);
    });

    testWidgets('the library cannot be written: that is said, not that they are there', (tester) async {
      final (backend, _) = await liked(tester);
      await fromPage(tester);
      await tester.tap(find.text('Track 0'), warnIfMissed: false);
      await tester.pumpAndSettle();
      backend.addFails = true;
      await addTo(tester, 'Mix');
      expect(find.text('Already in Mix'), findsNothing);
      expect(find.text(S.selectedCount(1)), findsOneWidget);
    });

    test('in both languages', () {
      addTearDown(() => S.current = 'en');
      S.current = 'vi';
      expect(S.addedSongs(5, 'Mix'), 'Đã thêm 5 bài vào Mix');
      expect(S.addedSomeTo(3, 2, 'Mix'), 'Đã thêm 3 bài, 2 bài đã có trong Mix');
      expect(S.addedUntilFull(3, 'Mix'), 'Đã thêm 3 bài, Mix đã đủ 500 bài');
      expect(S.addSongCount(5), 'Thêm 5 bài');
    });
  });

  testWidgets('a new playlist is made with them', (tester) async {
    final (backend, _) = await liked(tester);
    await fromPage(tester);
    await tester.tap(find.text('Track 3'), warnIfMissed: false);
    await tester.tap(find.text('Track 1'), warnIfMissed: false);
    await tester.pumpAndSettle();
    await addTo(tester, S.newPlaylist);
    await tester.enterText(find.byType(TextField).last, 'Trip');
    await tester.tap(find.text(S.save));
    await tester.pumpAndSettle();
    expect(backend.calls, contains('createPlaylist Trip s0000000001,s0000000003'));
    expect(find.text('Added 2 songs to Trip'), findsOneWidget);
    expect(diary(backend), contains('select: added n=2 skipped=0 full=no new=yes'));
  });

  testWidgets('a sheet that is closed keeps the songs picked', (tester) async {
    await liked(tester);
    await fromPage(tester);
    await tester.tap(find.text('Track 1'), warnIfMissed: false);
    await tester.pumpAndSettle();
    await tester.tap(action);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(S.selectedCount(1)), findsOneWidget);
  });

  group('the way out', () {
    testWidgets('Back ends the picking first, then leaves the page', (tester) async {
      final (backend, _) = await liked(tester);
      await fromPage(tester);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(action, findsNothing);
      expect(row(1), findsOneWidget, reason: 'still on the page');
      expect(diary(backend).last, 'select: off reason=closed');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(row(1), findsNothing);
    });

    testWidgets('so does Escape', (tester) async {
      await liked(tester);
      await fromPage(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(action, findsNothing);
      expect(row(1), findsOneWidget);
    });

    testWidgets('an iPhone does not swipe the page away meanwhile', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await liked(tester);
        await fromPage(tester);
        await tester.dragFrom(const Offset(2, 500), const Offset(400, 0));
        await tester.pumpAndSettle();
        expect(row(1), findsOneWidget);
        expect(action, findsOneWidget);
        // The timer the shell has on an iPhone
        await tester.pump(const Duration(seconds: 21));
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('a page left behind on another tab keeps its songs, and the tab in front has the tabs', (tester) async {
      await liked(tester);
      await resize(tester, 1280, 900);
      await fromPage(tester);
      await tester.tap(find.text('Track 1'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(action, findsOneWidget);
      await tester.tap(find.text(S.tabHome).first);
      await tester.pumpAndSettle();
      expect(action, findsNothing);
      await tester.tap(find.text(S.likedSongs).first);
      await tester.pumpAndSettle();
      expect(find.text(S.selectedCount(1)), findsOneWidget);
      expect(action, findsOneWidget);
    });
  });

  testWidgets('a song that leaves the list is no longer picked, and an empty list ends it', (tester) async {
    final (backend, _) = await liked(tester);
    await fromPage(tester);
    await tester.tap(find.text('Track 1'), warnIfMissed: false);
    await tester.tap(find.text('Track 2'), warnIfMissed: false);
    await tester.pumpAndSettle();
    backend.likedSongs = [song(2), song(3)];
    backend.emit(const LibraryEvent());
    await tester.pumpAndSettle();
    expect(find.text(S.selectedCount(1)), findsOneWidget);
    backend.likedSongs = [];
    backend.emit(const LibraryEvent());
    await tester.pumpAndSettle();
    expect(action, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('in an own playlist nothing is swiped away or dragged meanwhile', (tester) async {
    final (backend, _) = await start(tester, prepare: (b) => b.playlistSongs[1] = [for (var i = 0; i < 4; i++) song(i)]);
    await tester.tap(find.text(S.tabLibrary));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mix').first);
    await tester.pumpAndSettle();
    await fromPage(tester);
    await tester.drag(row(1), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(row(1), findsOneWidget);
    final hold = await tester.startGesture(tester.getCenter(find.text('Track 1')));
    await tester.pump(const Duration(seconds: 1));
    await hold.moveBy(const Offset(0, 200));
    await tester.pumpAndSettle();
    await hold.up();
    await tester.pumpAndSettle();
    expect(backend.calls.where((c) => c.startsWith('removeFromPlaylist') || c.startsWith('movePlaylistItem')), isEmpty);
    // And they are again afterwards
    await tester.tap(close);
    await tester.pumpAndSettle();
    await tester.drag(row(1), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(backend.calls, contains('removeFromPlaylist 1 s0000000001'));
  });

  testWidgets('a screen reader hears which songs are picked, and how many', (tester) async {
    final handle = tester.ensureSemantics();
    await liked(tester);
    await fromPage(tester);
    await tester.tap(find.text('Track 1'), warnIfMissed: false);
    await tester.pumpAndSettle();
    final picked = tester.getSemantics(find.text('Track 1')).getSemanticsData();
    final other = tester.getSemantics(find.text('Track 2')).getSemanticsData();
    expect(picked.flagsCollection.isChecked, CheckedState.isTrue);
    expect(other.flagsCollection.isChecked, CheckedState.isFalse);
    expect(picked.hasAction(SemanticsAction.tap), isTrue);
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(tester.getSemantics(find.text('Track 1')).getSemanticsData().flagsCollection.isChecked, CheckedState.none);
    handle.dispose();
  });

  group('a list of YouTube', () {
    CollectionPage page({String? more}) => CollectionPage(
      id: 'VLPLbig',
      title: 'Big list',
      kind: 'Playlist',
      tracks: [for (var i = 0; i < 6; i++) song(i)],
      more: more,
    );

    Future<FakeBackend> open(WidgetTester tester, {bool rest = true}) async {
      final (backend, _) = await start(tester, prepare: (b) {
        b.collectionResult = page(more: 'p2');
        if (rest) {
          b.moreResults['p2'] = MoreTracks(tracks: [for (var i = 6; i < 10; i++) song(i)], more: 'p3');
          b.moreResults['p3'] = MoreTracks(tracks: [song(10), song(11)]);
        }
      });
      openCollection(tester.element(find.byType(HomeShell)), id: 'VLPLbig', title: 'Big list');
      await tester.pumpAndSettle();
      return backend;
    }

    testWidgets('all of it is picked, with the pages that were not here yet', (tester) async {
      final backend = await open(tester);
      await fromPage(tester);
      await tester.tap(all);
      await tester.pumpAndSettle();
      expect(find.text(S.selectedCount(12)), findsOneWidget);
      expect(find.text(S.selectNone), findsOneWidget);
      await addTo(tester, 'Mix');
      expect(backend.playlistSongs[1], hasLength(12));
      expect(diary(backend).first, 'select: on from=page list=youtube-playlist');
    });

    testWidgets('a page that is on its way from the scrolling is waited for, not asked for twice', (tester) async {
      final backend = await open(tester);
      final gate = backend.musicGate = Completer<void>();
      await fromPage(tester);
      await tester.drag(find.byType(TrackTile).first, const Offset(0, -2000));
      await tester.pump(const Duration(milliseconds: 600));
      final wide = tester.getSize(all);
      await tester.tap(all);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.getSize(all), wide, reason: 'the button does not shrink round its wheel');
      expect(backend.calls.where((c) => c == 'musicMore p2'), hasLength(1));
      gate.complete();
      await tester.pumpAndSettle();
      expect(backend.calls.where((c) => c.startsWith('musicMore')), ['musicMore p2', 'musicMore p3']);
      expect(find.text(S.selectedCount(12)), findsOneWidget);
    });

    testWidgets('without the rest the songs that are here are picked, and that is said', (tester) async {
      final backend = await open(tester);
      backend.musicFailWith = BackendException('network', 'no');
      await fromPage(tester);
      final here = tester.widgetList<TrackTile>(find.byType(TrackTile)).length;
      await tester.tap(all);
      await tester.pumpAndSettle();
      expect(find.textContaining('could be loaded'), findsOneWidget);
      expect(checks, findsNWidgets(here));
      expect(diary(backend).where((l) => l.contains('the rest of the list could not be had')), hasLength(1));
      expect(find.text(S.selectAll), findsOneWidget, reason: 'to try once more');
    });
  });

  testWidgets('in Search songs are gathered over several searches', (tester) async {
    SearchItem item(int i) => SearchItem(kind: 'song', id: song(i).videoId, title: 'Track $i', track: song(i));
    final (backend, _) = await start(tester, prepare: (b) {
      b.searchPageResult = SearchResults(items: [
        item(0),
        item(1),
        const SearchItem(kind: 'album', id: 'MPREb', title: 'An album', label: 'Album'),
      ]);
    });
    Future<void> look(String words) async {
      await tester.enterText(find.byType(TextField).first, words);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
    }

    await tester.tap(find.byTooltip(S.tabSearch));
    await tester.pumpAndSettle();
    await look('one');
    await fromSong(tester, row(1));
    // An album is no song: it steps back and opens nothing
    await tester.tap(find.text('An album'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(CollectionScreen), findsNothing);

    backend.searchPageResult = SearchResults(items: [item(7), item(8)]);
    await look('two');
    expect(find.text(S.selectedCount(1)), findsOneWidget, reason: 'still picked');
    await tester.tap(find.text('Track 8'), warnIfMissed: false);
    await tester.pumpAndSettle();
    await addTo(tester, 'Mix');
    expect(backend.calls, contains('addToPlaylist 1 s0000000001,s0000000008'));
    // Nothing that was typed is in the diary
    expect(diary(backend).join(), isNot(matches(RegExp(r'\bone\b|\btwo\b|Mix|Track|s0000'))));
  });

  testWidgets('Back in Search ends the picking before it clears the words', (tester) async {
    await start(tester, prepare: (b) {
      b.searchPageResult = SearchResults(items: [SearchItem(kind: 'song', id: 'x', title: 'Track 0', track: song(0))]);
    });
    await tester.tap(find.byTooltip(S.tabSearch));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'words');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await fromSong(tester, row(0));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(action, findsNothing);
    expect(row(0), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(row(0), findsNothing);
  });

  group('the queue', () {
    testWidgets('of the player: its songs are picked, and Back ends that before it leaves the queue', (tester) async {
      final (backend, _) = await start(tester, state: sampleRoom(local: true, songs: 5));
      await tapMiniPlayer(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(S.upNext));
      await tester.pumpAndSettle();
      final queue = find.byType(UpNextView);
      Finder inQueue(Finder f) => find.descendant(of: queue, matching: f);
      await tester.tap(inQueue(find.byKey(const ValueKey('queue-select'))));
      await tester.pumpAndSettle();
      expect(inQueue(rings), findsNWidgets(4));

      await tester.tap(inQueue(find.text('Song 3')), warnIfMissed: false);
      await tester.tap(inQueue(find.text('Song 1')), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(backend.calls.where((c) => c.startsWith('jump')), isEmpty);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(queue, findsOneWidget);
      expect(inQueue(rings), findsNothing);

      await tester.tap(inQueue(find.byKey(const ValueKey('queue-select'))));
      await tester.pumpAndSettle();
      await tester.tap(inQueue(all));
      await tester.pumpAndSettle();
      await addTo(tester, 'Mix');
      expect(backend.playlistSongs[1], hasLength(4));
      expect(diary(backend).first, 'select: on from=page list=queue');
      expect(diary(backend).last, 'select: off reason=done');
    });

    testWidgets('a song that starts to play stays picked', (tester) async {
      final (backend, _) = await start(tester, state: sampleRoom(local: true, songs: 5));
      await tapMiniPlayer(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(S.upNext));
      await tester.pumpAndSettle();
      final queue = find.byType(UpNextView);
      await tester.tap(find.descendant(of: queue, matching: find.byKey(const ValueKey('queue-select'))));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: queue, matching: find.text('Song 1')), warnIfMissed: false);
      await tester.pumpAndSettle();
      backend.emit(StateEvent(sampleRoom(local: true, songs: 5, index: 1)));
      await tester.pumpAndSettle();
      expect(find.text(S.selectedCount(1)), findsOneWidget);
    });

    testWidgets('of the page Listen', (tester) async {
      final (backend, _) = await start(tester, listen: true, state: sampleRoom(local: true, songs: 4));
      await tester.tap(find.byKey(const ValueKey('queue-select')).hitTestable());
      await tester.pumpAndSettle();
      expect(rings.hitTestable(), findsNothing, reason: 'the row takes the touch, not the ring');
      await tester.tap(all.hitTestable());
      await tester.pumpAndSettle();
      expect(find.text(S.selectedCount(4)), findsOneWidget);
      await addTo(tester, 'Mix');
      expect(backend.playlistSongs[1], hasLength(4));
      expect(find.text(S.tabListen), findsWidgets);
    });
  });

  group('with the remote of a TV', () {
    Future<void> settle(WidgetTester tester) async {
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
    }

    /// The row the focus is in, or null.
    TrackTile? tile() => FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TrackTile>();

    Future<void> openLiked(WidgetTester tester) async {
      await pumpTv(tester, prepare: (b) {
        b.playlistNames[1] = 'Mix';
        b.playlistSongs[1] = [];
        b.likedSongs = [for (var i = 0; i < 4; i++) song(i)];
      });
      await tester.tap(find.byIcon(CupertinoIcons.music_albums_fill).first);
      await settle(tester);
      await tester.tap(find.text(S.likedSongs).last);
      await settle(tester);
    }

    testWidgets('a song is picked with the middle button, and the button that adds them is reached', (tester) async {
      await openLiked(tester);
      // To the menu of the second song, by keys
      for (var i = 0; i < 40 && tile()?.track.title != 'Track 1'; i++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(tile()?.track.title, 'Track 1');
      for (var i = 0; i < 6 && FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TrackMenu>() == null; i++) {
        await press(tester, LogicalKeyboardKey.arrowRight);
      }
      await press(tester, LogicalKeyboardKey.select);
      await settle(tester);
      final line = find.byKey(const ValueKey('menu-select'));
      expect(line, findsOneWidget);
      bool onLine() => tester.getRect(line).contains(focused()!.center);
      for (var i = 0; i < 30 && !onLine(); i++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      await press(tester, LogicalKeyboardKey.select);
      await settle(tester);
      expect(find.text(S.selectedCount(1)), findsOneWidget);
      expect(tile()?.track.title, 'Track 1', reason: 'the focus stays on the song');

      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.select);
      expect(find.text(S.selectedCount(2)), findsOneWidget);
      expect(await unreachable(tester), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('every control of the queue is reached while its songs are picked', (tester) async {
      await pumpTv(tester);
      await tester.tap(find.byIcon(CupertinoIcons.waveform).first);
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('queue-select')).hitTestable().first);
      await settle(tester);
      expect(all.hitTestable(), findsOneWidget);
      expect(await unreachable(tester), isEmpty);
      expect(tester.takeException(), isNull);
    });
  });
}
