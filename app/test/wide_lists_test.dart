import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/music_models.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/theme/palette.dart';
import 'package:sapoche/ui/collection_screen.dart' show CollectionCover, WideHead, openCollection;
import 'package:sapoche/ui/home_shell.dart';
import 'package:sapoche/ui/room_page.dart' show RoomPage;
import 'package:sapoche/ui/scope.dart';
import 'package:sapoche/ui/settings_page.dart' show SettingsScreen;
import 'package:sapoche/ui/player/lyrics_view.dart';
import 'package:sapoche/ui/player/up_next_view.dart';
import 'package:sapoche/ui/widgets/explicit_badge.dart';
import 'package:sapoche/ui/widgets/glass.dart';
import 'package:sapoche/ui/widgets/page_width.dart';
import 'package:sapoche/ui/widgets/player_bar.dart';
import 'package:sapoche/ui/widgets/track_columns.dart';
import 'package:sapoche/ui/widgets/track_tile.dart';

import 'adaptive_test.dart' show pumpAt;
import 'fake_backend.dart';
import 'landscape_test.dart' show resize;
import 'pump_app.dart';
import 'package:sapoche/ui/widgets/track_menu.dart';
import 'package:sapoche/ui/widgets/queue_handle.dart';

/// `docs/plans/2026-11-12-ui-fixed-yardstick.md` group C (K8 to K12): the lists, the sidebar and the player in a wide window.
double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  tearDown(() => S.current = 'en');

  group('the empty part of the seek bar', () {
    test('is 3:1 on the page, in both themes and in the colours that can be picked', () {
      for (final brightness in Brightness.values) {
        for (final accent in [null, const Color(0xFF2E7D32), const Color(0xFFFFD600), const Color(0xFF1565C0)]) {
          final p = Palette.forAccent(accent, brightness);
          expect(_contrast(p.track, p.base), greaterThanOrEqualTo(3.0), reason: '$accent $brightness');
        }
      }
    });
  });

  group('songs in columns', () {
    const withAlbum = MusicTrack(
      videoId: 'with000000',
      title: 'With An Album',
      artist: 'Ann',
      durMs: 200000,
      album: 'The Album',
      albumId: 'MPREb_x',
      isSong: true,
    );
    const without = MusicTrack(videoId: 'without0000', title: 'Without', artist: 'Ben', durMs: 180000, isSong: true);

    Future<void> search(WidgetTester tester, double width, List<MusicTrack> songs, {MusicTrack? top}) async {
      final (backend, _) = await pumpApp(tester);
      backend.searchPageResult = SearchResults(
        top: top == null ? null : SearchItem(kind: 'video', id: top.videoId, title: top.title, track: top),
        items: [for (final t in songs) SearchItem(kind: 'song', id: t.videoId, title: t.title, track: t)],
      );
      await resize(tester, width, 800);
      backend.emit(const StateEvent(RoomSnapshot()));
      await tester.pump(const Duration(milliseconds: 500));
      final button = find.byTooltip(S.tabSearch);
      await tester.tap(button.evaluate().isNotEmpty ? button : find.text(S.tabSearch).first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'a');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
    }

    testWidgets('a wide list has the names of the columns and the album of each song', (tester) async {
      await search(tester, 1280, [withAlbum, without]);
      expect(find.byType(TrackColumnsHeader), findsOneWidget);
      expect(find.text(S.infoAlbum), findsOneWidget, reason: 'the head of the column');
      expect(find.text('The Album'), findsOneWidget);
      expect(find.byTooltip(S.infoLength), findsOneWidget);
    });

    testWidgets('has no album column when no song has an album', (tester) async {
      await search(tester, 1280, [without]);
      expect(find.text(S.infoAlbum), findsNothing);
    });

    testWidgets('songs with no length and no album have no head, and the top result has no length either', (tester) async {
      const bare = MusicTrack(videoId: 'bare0000000', title: 'Bare', artist: 'Cy', durMs: 0, isSong: true);
      const video = MusicTrack(videoId: 'video000000', title: 'The Video', artist: 'Di', durMs: 258000);
      await search(tester, 1400, [bare], top: video);
      expect(find.byType(TrackColumnsHeader), findsOneWidget);
      expect(find.text(S.sortTitle), findsNothing);
      expect(find.byTooltip(S.infoLength), findsNothing);
      expect(find.text('4:18'), findsNothing);
      // Both rows end where the page does (the rows of an album or a podcast run so far, and the songs with them), not at
      // the edge of the window
      final ends = <double>[];
      for (final row in find.byType(TrackTile).evaluate()) {
        final rect = tester.getRect(find.byWidget(row.widget));
        final menu = tester.getRect(find.descendant(of: find.byWidget(row.widget), matching: find.byType(IconButton)).last);
        expect(menu.right - rect.left, lessThanOrEqualTo(TrackColumns.maxContent(album: true) + 40));
        ends.add(menu.right);
      }
      expect(ends, hasLength(2));
      expect(ends.first, closeTo(ends.last, 0.5), reason: 'the menus of the rows stand in one line');
    });

    testWidgets('with nothing typed, the songs of For you run as wide as the recent searches above them', (tester) async {
      final backend = await pumpAt(tester, 1280, 800);
      backend.forYouSongs = [without, withAlbum];
      backend.emit(const StateEvent(RoomSnapshot()));
      backend.emit(const LibraryEvent());
      await tester.pumpAndSettle();
      final button = find.byTooltip(S.tabSearch);
      await tester.tap(button.evaluate().isNotEmpty ? button : find.text(S.tabSearch).first);
      await tester.pumpAndSettle();
      AppScope.of(tester.element(find.byType(HomeShell))).searches.add('the fat rat');
      await tester.pumpAndSettle();
      // The cross of a recent search is at the end of the page; so is the menu of a song, not a third of the way
      final cross = tester.getRect(find.byTooltip(S.remove));
      final menu = tester.getRect(
        find.descendant(of: find.byType(TrackTile).first, matching: find.byType(IconButton)).last,
      );
      expect(menu.right, closeTo(cross.right, 12));
    });

    testWidgets('a phone has no columns, and no head for them', (tester) async {
      await search(tester, 400, [withAlbum, without]);
      expect(find.text(S.infoAlbum), findsNothing);
      expect(find.text('The Album'), findsNothing);
    });

    testWidgets('a row without an album is not stretched across the window', (tester) async {
      // Taller than it is wide: a window on its side gives the pages less, with the player beside them
      final backend = await pumpAt(tester, 1400, 1500);
      backend.emit(StateEvent(sampleRoom(songs: 3)));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.tabRoom).first);
      await tester.pumpAndSettle();
      final row = tester.getRect(find.byType(TrackTile).first);
      // What ends the row: the song's "…", or the grip of a row of the queue
      final heart = tester.getRect(
        find
            .descendant(
              of: find.byType(TrackTile).first,
              matching: find.byWidgetPredicate((w) => w is TrackMenu || w is QueueHandle),
            )
            .first,
      );
      // The Listen row is wide enough to align with the wide search rows.
      expect(heart.right - row.left, greaterThan(TrackColumns.maxContent(album: false) + 40));
      expect(heart.right - row.left, lessThanOrEqualTo(TrackColumns.maxContent(album: true) + 40));
    });
  });

  group('the pages of the library in a wide window', () {
    testWidgets('a playlist and a folder have the cover beside the name and the rows across the page, with lines', (
      tester,
    ) async {
      final backend = await pumpAt(tester, 1280, 800);
      backend
        ..playlistNames[1] = 'Trip'
        ..playlistSongs[1] = const [
          Track(videoId: 'one00000000', title: 'One', artist: 'A', durMs: 60000),
          Track(videoId: 'two00000000', title: 'Two', artist: 'B', durMs: 60000),
        ]
        ..folderNames[1] = 'Mixes'
        ..playlistNames[2] = 'Gym'
        ..playlistSongs[2] = const [Track(videoId: 'one00000000', title: 'One', artist: 'A', durMs: 60000)]
        ..playlistFolders[2] = 1;
      backend.emit(const LibraryEvent());
      await tester.pumpAndSettle();
      for (final (name, first) in [('Trip', 'One'), ('Mixes', 'Gym')]) {
        // The playlists that are in no folder are in the sidebar, a folder is in the library
        if (name == 'Trip') {
          await tester.tap(find.descendant(of: find.byType(Glass), matching: find.text(name)).first);
        } else {
          await tester.tap(find.descendant(of: find.byType(Glass), matching: find.text(S.tabLibrary)).first);
          await tester.pumpAndSettle();
          await tester.tap(find.text(name).hitTestable().last);
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final cover = tester.getRect(find.byType(CollectionCover).hitTestable());
        expect(cover.width, WidePage.cover(1000), reason: name);
        final head = find.descendant(of: find.byType(WideHead), matching: find.text(name));
        expect(tester.getRect(head).left, cover.right + 32, reason: name);
        final row = tester.getRect(
          find.ancestor(of: find.text(first), matching: find.byType(RowLine)).last,
        );
        expect(row.top, greaterThan(cover.bottom), reason: name);
        expect(row.left + RowLine.inset, cover.left, reason: name);
        expect(row.left - 280, closeTo(1280 - row.right, 0.5), reason: name);
        // The songs of a playlist still go where they are dragged, line and all
        if (name == 'Trip') expect(find.byType(ReorderableDelayedDragStartListener), findsNWidgets(2));
      }
    });
  });

  testWidgets('a playlist has the artist in a column of its own in a wide window, and under the title in a narrow one', (tester) async {
    final backend = await pumpAt(tester, 1280, 800);
    backend
      ..playlistNames[1] = 'Trip'
      ..playlistSongs[1] = const [
        MusicTrack(videoId: 'one00000000', title: 'One', artist: 'Adele', durMs: 60000, album: '25', explicit: true),
        Track(videoId: 'two00000000', title: 'Two', artist: 'Ben', durMs: 60000),
      ];
    backend.emit(const LibraryEvent());
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(Glass), matching: find.text('Trip')).first);
    await tester.pumpAndSettle();
    final header = find.byType(TrackColumnsHeader);
    Rect head(String name) => tester.getRect(find.descendant(of: header, matching: find.text(name)));
    // Title, artist, album, each over what it names
    expect(tester.getRect(find.text('Adele')).left, closeTo(head(S.infoArtist).left, 1));
    expect(tester.getRect(find.text('Ben')).left, closeTo(head(S.infoArtist).left, 1));
    expect(tester.getRect(find.text('25')).left, closeTo(head(S.infoAlbum).left, 1));
    expect(head(S.sortTitle).left, lessThan(head(S.infoArtist).left));
    expect(head(S.infoArtist).left, lessThan(head(S.infoAlbum).left));
    // The title is alone in its row, level with the artist, its "E" right after it
    expect(tester.getCenter(find.text('One')).dy, closeTo(tester.getCenter(find.text('Adele')).dy, 1.5));
    expect(tester.getRect(find.byType(ExplicitBadge)).left - tester.getRect(find.text('One')).right, inInclusiveRange(4, 10));
    // Too narrow for columns: under the title again
    await resize(tester, 420, 800);
    await tester.pumpAndSettle();
    expect(find.text(S.infoArtist), findsNothing);
    expect(tester.getRect(find.text('Adele').last).top, greaterThan(tester.getRect(find.text('One').last).bottom - 4));
    expect(tester.takeException(), isNull);
  });

  group('the sidebar lights one row', () {
    Future<void> open(WidgetTester tester) async {
      final backend = await pumpAt(tester, 1280, 800);
      backend.likedSongs = const [Track(videoId: 'liked000000', title: 'Liked', artist: 'A', durMs: 1000)];
      backend.emit(const LibraryEvent());
      await tester.pumpAndSettle();
    }

    /// Whether the row with [label] in the sidebar is the lit one: it has a veil under it, the others none.
    bool lit(WidgetTester tester, String label) {
      final text = find.descendant(of: find.byType(Glass), matching: find.text(label)).first;
      final row = tester.widget<Material>(find.ancestor(of: text, matching: find.byType(Material)).first);
      return row.color != Colors.transparent;
    }

    testWidgets('Settings, when it is open, and not Home', (tester) async {
      await open(tester);
      expect(lit(tester, S.tabHome), isTrue);
      final gear = find.byKey(const ValueKey('sidebar-settings'));
      expect(tester.widget<IconButton>(gear).isSelected, isFalse);
      await tester.tap(gear);
      await tester.pumpAndSettle();
      expect(tester.widget<IconButton>(gear).isSelected, isTrue);
      expect(lit(tester, S.tabHome), isFalse);
    });

    testWidgets('a list of the library from the sidebar, and not Library', (tester) async {
      await open(tester);
      await tester.tap(find.text(S.likedSongs).first);
      await tester.pumpAndSettle();
      expect(lit(tester, S.likedSongs), isTrue);
      expect(lit(tester, S.tabLibrary), isFalse);
    });

    testWidgets('and the gear opens Settings once, however often it is touched', (tester) async {
      await open(tester);
      final gear = find.byKey(const ValueKey('sidebar-settings'));
      await tester.tap(gear);
      await tester.pumpAndSettle();
      await tester.tap(gear);
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
      // Back is then the page under it, not a second Settings
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsNothing);
    });

    testWidgets('and the account is at its foot, not on Home', (tester) async {
      await open(tester);
      final account = tester.getRect(find.byKey(const ValueKey('account-button')));
      expect(account.right, lessThan(280));
      expect(account.top, greaterThan(700));
    });

    testWidgets('the library and the playlists fold shut under their headings', (tester) async {
      await open(tester);
      final row = find.text(S.likedSongs);
      expect(row, findsOneWidget);
      await tester.tap(find.byTooltip(S.groupFold(S.tabLibrary)));
      await tester.pumpAndSettle();
      expect(row, findsNothing);
      await tester.tap(find.byTooltip(S.groupOpen(S.tabLibrary)));
      await tester.pumpAndSettle();
      expect(row, findsOneWidget);
      // The words of the heading open the library itself
      await tester.tap(find.text(S.tabLibrary).first);
      await tester.pumpAndSettle();
      expect(lit(tester, S.tabLibrary), isTrue);
    });
  });

  group('the player in a wide window', () {
    testWidgets('opens from the player bar, with the lyrics when asked, and the queue when asked', (tester) async {
      await pumpAt(tester, 1280, 800);
      await tapPlayerBar(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(S.lyrics));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(LyricsView), findsOneWidget);
      expect(find.byType(UpNextView), findsNothing);
      await tester.tap(find.byTooltip(S.upNext));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(UpNextView), findsOneWidget);
      expect(find.byType(LyricsView), findsNothing);
      // The same button again goes back to the cover
      await tester.tap(find.byTooltip(S.upNext));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(UpNextView), findsNothing);
    });
  });

  testWidgets('the last row of a long list, scrolled to the end, is above the player bar in a wide window', (tester) async {
    final (backend, _) = await pumpApp(tester);
    await resize(tester, 1400, 1500);
    backend.emit(StateEvent(sampleRoom(songs: 16)));
    backend.emit(const PositionEvent(PlayerPosition(playing: true, positionMs: 4000, durationMs: 200000)));
    await tester.pumpAndSettle();
    final list = find.descendant(of: find.byType(RoomPage), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.text('Song 15'), 300, scrollable: list);
    await tester.fling(list, const Offset(0, -3000), 4000);
    await tester.pumpAndSettle();
    final bar = tester.getRect(find.byType(PlayerBar));
    expect(tester.getRect(find.text('Song 15')).bottom, lessThanOrEqualTo(bar.top));
  });

  testWidgets('the songs of autoplay run as wide as the song that plays, on the page of the queue', (tester) async {
    final (backend, _) = await pumpApp(tester);
    await resize(tester, 1280, 800);
    const lined = QueueEntry(id: 'auto', videoId: 'autoxxxxxxx', title: 'Lined up', artist: 'A', durMs: 200000, addedBy: '', auto: true);
    backend.emit(StateEvent(sampleRoom(local: true, queue: [...sampleRoom(local: true, songs: 1).queue, lined])));
    await tester.pumpAndSettle();
    Rect row(String title) =>
        tester.getRect(find.ancestor(of: find.descendant(of: find.byType(RoomPage), matching: find.text(title)), matching: find.byType(TrackTile)).first);
    expect(row('Lined up').right, row('Song 0').right);
  });

  testWidgets('a song already played is dimmed in its picture, and its words keep 4.5:1', (tester) async {
    final (backend, _) = await pumpApp(tester);
    backend.emit(StateEvent(sampleRoom(index: 1)));
    await tester.pumpAndSettle();
    final row = find.widgetWithText(TrackTile, 'Song 0');
    expect(row, findsOneWidget);
    final faded = find.byWidgetPredicate((w) => w is Opacity && w.opacity < 1);
    // The picture is faded, and nothing that holds the words is
    expect(find.descendant(of: row, matching: faded), findsOneWidget);
    expect(find.ancestor(of: find.text('Song 0'), matching: faded), findsNothing);
    final title = tester.widget<Text>(find.descendant(of: row, matching: find.text('Song 0')));
    final base = Palette.light.base;
    expect(_contrast(Color.alphaBlend(title.style!.color!, base), base), greaterThanOrEqualTo(4.5));
  });

  testWidgets('a row of an album is never lower than 52 dp', (tester) async {
    final (backend, _) = await pumpApp(tester, listen: false);
    backend.emit(const StateEvent(RoomSnapshot()));
    backend.collectionResult = const CollectionPage(
      id: 'MPREb_a',
      title: 'An Album',
      kind: 'Album',
      owner: 'Zen',
      tracks: [MusicTrack(videoId: 'albumsong01', title: 'One', artist: 'Zen', durMs: 200000, isSong: true)],
    );
    await tester.pumpAndSettle();
    openCollection(tester.element(find.byType(HomeShell)), id: 'MPREb_a', title: 'An Album');
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(TrackTile).first).height, greaterThanOrEqualTo(52));
  });
}
