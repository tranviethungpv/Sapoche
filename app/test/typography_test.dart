import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/app_settings.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/connect/connect_wire.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/music_models.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/theme/palette.dart';
import 'package:sapoche/theme/theme.dart';
import 'package:sapoche/ui/artist_page.dart';
import 'package:sapoche/ui/collection_screen.dart';
import 'package:sapoche/ui/connect_ui.dart';
import 'package:sapoche/ui/home_shell.dart';
import 'package:sapoche/ui/library_page.dart';
import 'package:sapoche/ui/player/apple_music_player.dart';
import 'package:sapoche/ui/player/parts.dart';
import 'package:sapoche/ui/player/track_section.dart';
import 'package:sapoche/ui/widgets/artwork.dart';
import 'package:sapoche/ui/widgets/track_columns.dart';
import 'package:sapoche/ui/widgets/track_tile.dart';

import 'pump_app.dart';

void main() {
  test('theme uses Inter with w700 large headings, 20 w700 section headings, and 17 w400 list body', () {
    for (final palette in [Palette.light, Palette.dark]) {
      final t = buildTheme(palette).textTheme;
      expect(t.displayLarge?.fontFamily, 'Inter');
      expect(t.displayLarge?.fontSize, 40);
      expect(t.displayLarge?.fontWeight, FontWeight.w700);
      expect(t.headlineLarge?.fontSize, 34);
      expect(t.headlineLarge?.fontWeight, FontWeight.w700);
      expect(t.titleLarge?.fontSize, 20);
      expect(t.titleLarge?.fontWeight, FontWeight.w700);
      expect(t.titleMedium?.fontSize, 17);
      expect(t.titleMedium?.fontWeight, FontWeight.w600);
      expect(t.bodyLarge?.fontSize, 17);
      expect(t.bodyLarge?.fontWeight, FontWeight.w400);
    }
  });

  testWidgets('SectionHeading uses 20 w700 titleLarge', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Palette.light),
        home: const Scaffold(body: SectionHeading('Top songs')),
      ),
    );
    final text = tester.widget<Text>(find.text('Top songs'));
    expect(text.style?.fontSize, 20);
    expect(text.style?.fontWeight, FontWeight.w700);
  });

  testWidgets(
    'TrackTile uses 17 w400 title, 48 dp artwork, and highlights by color not weight',
    (tester) async {
      const track = Track(
        videoId: 'v1aaaaaaaaa',
        title: 'Regular Song',
        artist: 'Some Artist',
        durMs: 180000,
      );
      const active = Track(
        videoId: 'v2aaaaaaaaa',
        title: 'Playing Song',
        artist: 'Some Artist',
        durMs: 180000,
      );
      final (backend, _) = await pumpApp(tester, listen: false);
      backend.emit(const StateEvent(RoomSnapshot()));
      backend.emit(const LibraryEvent());
      await tester.pumpAndSettle();
      final ctx = tester.element(find.byType(HomeShell));
      Navigator.of(ctx).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            body: ListView(
              children: const [
                TrackTile(track: track),
                TrackTile(track: active, highlight: true),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final regularText = tester.widget<Text>(find.text('Regular Song'));
      expect(regularText.style?.fontSize, 17);
      expect(regularText.style?.fontWeight, FontWeight.w400);
      expect(regularText.style?.color, Palette.light.text);

      final playingText = tester.widget<Text>(find.text('Playing Song'));
      expect(playingText.style?.fontSize, 17);
      expect(playingText.style?.fontWeight, FontWeight.w400);
      expect(playingText.style?.color, Palette.light.primary);

      final art = tester.widget<Artwork>(
        find.descendant(
          of: find.byType(TrackTile).first,
          matching: find.byType(Artwork),
        ),
      );
      expect(art.size, 48);
    },
  );

  testWidgets(
    'Full cover player uses 18 w600 title, 18 w400 artist and year, and 22 dp outlined toolbar icons',
    (tester) async {
      final (backend, _) = await pumpApp(
        tester,
        prefs: {'player_style': PlayerStyle.appleMusic.name},
      );
      backend.emit(
        StateEvent(
          RoomSnapshot(
            queue: const [
              QueueEntry(
                id: 'q1',
                videoId: 's1aaaaaaaaa',
                title: 'Full Cover Song',
                artist: 'Artist Name',
                durMs: 210000,
                addedBy: 'u1',
                year: '2026',
              ),
            ],
            index: 0,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      await tapMiniPlayer(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      final title = tester.widget<Text>(
        find
            .descendant(
              of: find.byType(AppleMusicPlayer),
              matching: find.text('Full Cover Song'),
            )
            .first,
      );
      expect(title.style?.fontSize, 18);
      expect(title.style?.fontWeight, FontWeight.w600);

      final artist = tester.widget<Text>(
        find
            .descendant(
              of: find.byType(AppleMusicPlayer),
              matching: find.text('Artist Name'),
            )
            .first,
      );
      expect(artist.style?.fontSize, 18);
      expect(artist.style?.fontWeight, FontWeight.w400);

      final playerPalette = tester
          .element(find.byType(AppleMusicPlayer))
          .palette;
      final yearTail = tester.widget<Text>(
        find
            .descendant(
              of: find.byType(AppleMusicPlayer),
              matching: find.text(' · 2026'),
            )
            .first,
      );
      expect(yearTail.style?.fontSize, 18);
      expect(yearTail.style?.fontWeight, FontWeight.w400);
      expect(yearTail.style?.color, playerPalette.textSecondary);

      final queueIcon = tester.widget<Icon>(
        find.descendant(
          of: find.byType(PlayerToolbar),
          matching: find.byIcon(CupertinoIcons.list_bullet),
        ),
      );
      expect(queueIcon.size, 22);
    },
  );

  testWidgets(
    '320 dp narrow Vietnamese screen with Liquid Glass off and large text has no overflow',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      S.current = 'vi';
      addTearDown(() {
        tester.view.reset();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        S.current = 'en';
      });

      final (backend, _) = await pumpApp(
        tester,
        listen: false,
        prefs: {'liquid_glass': false},
      );
      backend.artistResult = ArtistPage(
        id: 'UCnarrow',
        name: 'Sơn Tùng M-TP',
        subscribers: '9.2M subscribers',
        topSongs: const [
          MusicTrack(
            videoId: 'n1aaaaaaaaa',
            title: 'Chúng Ta Của Hiện Tại (Phiên Bản Đặc Biệt)',
            artist: 'Sơn Tùng M-TP',
            durMs: 240000,
            isSong: true,
          ),
        ],
        topSongsId: 'VLtop',
        description:
            'Giới thiệu nghệ sĩ rất dài để thử tràn chữ trên màn hình 320 dp.',
      );
      backend.collectionResult = CollectionPage(
        id: 'MPREnarrow',
        title: 'Album Có Tiêu Đề Khá Dài',
        owner: 'Sơn Tùng M-TP',
        ownerId: 'UCnarrow',
        kind: 'Album',
        year: '2026',
        tracks: const [
          MusicTrack(
            videoId: 'n2aaaaaaaaa',
            title: 'Bài Hát Thứ Nhất Trong Album',
            artist: 'Sơn Tùng M-TP',
            durMs: 200000,
            isSong: true,
          ),
        ],
      );
      backend.emit(const StateEvent(RoomSnapshot()));
      backend.emit(const LibraryEvent());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Open Artist page on 320 dp with Liquid Glass off
      openArtist(tester.element(find.byType(HomeShell)), 'UCnarrow');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Open Album page on 320 dp with Liquid Glass off
      openCollection(
        tester.element(find.byType(HomeShell)),
        id: 'MPREnarrow',
        title: 'Album Có Tiêu Đề Khá Dài',
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'TrackColumnsHeader aligns Title, Album, and length columns with TrackTile in sidebar layout',
    (tester) async {
      const track = MusicTrack(
        videoId: 'c1aaaaaaaaa',
        title: 'Aligned Song',
        artist: 'Some Artist',
        album: 'Aligned Album',
        albumId: 'MPREaligned',
        durMs: 215000,
        isSong: true,
      );
      final (backend, _) = await pumpApp(tester);
      backend.searchPageResult = const SearchResults(
        items: [
          SearchItem(
            kind: 'song',
            id: 'c1aaaaaaaaa',
            title: 'Aligned Song',
            track: track,
          ),
          SearchItem(
            kind: 'album',
            id: 'MPREother',
            title: 'Aligned Non-Track Result',
            subtitle: 'Some Artist',
          ),
        ],
      );
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      backend.emit(const StateEvent(RoomSnapshot()));
      backend.emit(const LibraryEvent());
      await tester.pump(const Duration(milliseconds: 500));

      final searchButton = find.byTooltip(S.tabSearch);
      await tester.tap(
        searchButton.evaluate().isNotEmpty
            ? searchButton
            : find.text(S.tabSearch).first,
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'aligned');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(find.byType(TrackColumnsHeader), findsOneWidget);

      final headerTitleLeft = tester.getTopLeft(find.text(S.sortTitle)).dx;
      final rowTitleLeft = tester.getTopLeft(find.text('Aligned Song')).dx;
      expect((headerTitleLeft - rowTitleLeft).abs(), lessThanOrEqualTo(1.0));

      final otherResultLeft = tester
          .getTopLeft(find.text('Aligned Non-Track Result'))
          .dx;
      expect((headerTitleLeft - otherResultLeft).abs(), lessThanOrEqualTo(1.0));

      final headerAlbumLeft = tester.getTopLeft(find.text(S.infoAlbum)).dx;
      final rowAlbumLeft = tester.getTopLeft(find.text('Aligned Album')).dx;
      expect((headerAlbumLeft - rowAlbumLeft).abs(), lessThanOrEqualTo(1.0));

      final headerLengthRight = tester
          // (The sidebar has a clock of its own, on the row of what was played)
          .getTopRight(
            find.descendant(
              of: find.byType(TrackColumnsHeader),
              matching: find.byIcon(CupertinoIcons.clock),
            ),
          )
          .dx;
      final rowLengthRight = tester.getTopRight(find.text('3:35')).dx;
      expect(
        (headerLengthRight - rowLengthRight).abs(),
        lessThanOrEqualTo(1.0),
      );
    },
  );

  testWidgets(
    'Collection artist subtitle uses 20 w400 p.text when linked and p.textSecondary otherwise',
    (tester) async {
      final (backend, _) = await pumpApp(tester, listen: false);
      backend.collectionResult = const CollectionPage(
        id: 'MPRElinked',
        title: 'Linked Album',
        owner: 'Linked Artist',
        ownerId: 'UClinked',
        kind: 'Album',
        year: '2026',
        tracks: [
          MusicTrack(
            videoId: 'a1aaaaaaaaa',
            title: 'Song One',
            artist: 'Linked Artist',
            durMs: 180000,
          ),
        ],
      );
      backend.emit(const StateEvent(RoomSnapshot()));
      backend.emit(const LibraryEvent());
      await tester.pumpAndSettle();

      openCollection(
        tester.element(find.byType(HomeShell)),
        id: 'MPRElinked',
        title: 'Linked Album',
      );
      await tester.pumpAndSettle();

      final linked = tester.widget<Text>(find.text('Linked Artist').first);
      expect(linked.style?.fontSize, 20);
      expect(linked.style?.fontWeight, FontWeight.w400);
      expect(linked.style?.color, Palette.light.text);

      // Unlinked collection owner stays p.textSecondary
      backend.collectionResult = const CollectionPage(
        id: 'MPREunlinked',
        title: 'Plain Playlist',
        owner: 'Curator Name',
        kind: 'Playlist',
        tracks: [
          MusicTrack(
            videoId: 'a2aaaaaaaaa',
            title: 'Song Two',
            artist: 'Someone',
            durMs: 180000,
          ),
        ],
      );
      openCollection(
        tester.element(find.byType(HomeShell)),
        id: 'MPREunlinked',
        title: 'Plain Playlist',
      );
      await tester.pumpAndSettle();

      final unlinked = tester.widget<Text>(find.text('Curator Name').first);
      expect(unlinked.style?.fontSize, 20);
      expect(unlinked.style?.fontWeight, FontWeight.w400);
      expect(unlinked.style?.color, Palette.light.textSecondary);
    },
  );

  testWidgets(
    'Library navigation rows use Proposal A outlined 22 dp icons, in the pink accent',
    (tester) async {
      final (backend, _) = await pumpApp(tester, listen: false);
      backend.localState = const LocalStatus(
        enabled: true,
        access: LocalAccess.granted,
        count: 3,
      );
      backend.emit(const StateEvent(RoomSnapshot()));
      backend.emit(const LibraryEvent());
      await tester.pumpAndSettle();

      // Switch to Library tab on phone layout
      await tester.tap(find.text(S.tabLibrary).first);
      await tester.pumpAndSettle();

      final expected = <IconData>[
        CupertinoIcons.heart,
        CupertinoIcons.clock,
        Icons.insights_outlined,
        Icons.emoji_events_outlined,
        CupertinoIcons.arrow_down_circle,
        CupertinoIcons.device_phone_portrait,
      ];
      // Where Apple Music's rows are black, Sapoche's are its pink (owner, 2026-12-12)
      final pink = tester.element(find.byType(LibraryPage)).palette.primary;
      for (final iconData in expected) {
        final icon = tester.widget<Icon>(
          find.descendant(
            of: find.byType(LibraryPage),
            matching: find.byIcon(iconData),
          ),
        );
        expect(icon.size, 22, reason: 'expected 22 dp for $iconData');
        expect(icon.color, pink, reason: 'expected the accent for $iconData');
      }
    },
  );

  test('connect_ui outlined icons cover devices and audio outputs', () {
    expect(deviceIcon(DeviceKind.phone, outlined: true), Icons.smartphone_outlined);
    expect(deviceIcon(DeviceKind.tablet, outlined: true), Icons.tablet_android_outlined);
    expect(deviceIcon(DeviceKind.tv, outlined: true), Icons.tv_outlined);
    expect(deviceIcon(DeviceKind.computer, outlined: true), Icons.laptop_outlined);
    expect(deviceIcon(DeviceKind.web, outlined: true), Icons.language_outlined);
    expect(deviceIcon(DeviceKind.iphone, outlined: true), Icons.phone_iphone_outlined);
    expect(deviceIcon(DeviceKind.ipad, outlined: true), Icons.tablet_mac_outlined);
    // Non-outlined callers keep rounded icons
    expect(deviceIcon(DeviceKind.phone), CupertinoIcons.device_phone_portrait);
  });
}
