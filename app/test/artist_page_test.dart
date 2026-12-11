import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/music_models.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/ui/artist_page.dart';
import 'package:sapoche/ui/home_shell.dart';

import 'fake_backend.dart';
import 'pump_app.dart';

MusicTrack _track(String id, String title) => MusicTrack(
  videoId: id,
  title: title,
  artist: 'Sơn Tùng M-TP',
  durMs: 210000,
  isSong: true,
);

Future<FakeBackend> _openArtist(WidgetTester tester, ArtistPage page) async {
  final (backend, _) = await pumpApp(tester, listen: false);
  backend.artistResult = page;
  backend.emit(const StateEvent(RoomSnapshot()));
  backend.emit(const LibraryEvent());
  await tester.pumpAndSettle();
  openArtist(tester.element(find.byType(HomeShell)), page.id);
  await tester.pumpAndSettle();
  return backend;
}

void main() {
  testWidgets('centers artist name, shows large round Play, and Latest release card when releases exist', (
    tester,
  ) async {
    final backend = await _openArtist(
      tester,
      ArtistPage(
        id: 'UCsontung',
        name: 'Sơn Tùng M-TP',
        subscribers: '9.2M subscribers',
        topSongs: [_track('t1aaaaaaaaa', 'Hit One')],
        albums: const [
          Release(id: 'MPREold', title: 'Old Album', subtitle: 'Album · 2019'),
        ],
        singles: const [
          Release(
            id: 'MPREnew',
            title: 'Fresh Single',
            subtitle: 'Single · 2026',
          ),
        ],
      ),
    );
    backend.collectionResult = CollectionPage(
      id: 'MPREnew',
      title: 'Fresh Single',
      tracks: [_track('n1aaaaaaaaa', 'Fresh Single')],
    );

    // Centered artist name (center.dx near screen center)
    final screenCenter =
        tester.view.physicalSize.width / tester.view.devicePixelRatio / 2;
    final nameRect = tester.getRect(find.text('Sơn Tùng M\u2011TP'));
    expect((nameRect.center.dx - screenCenter).abs(), lessThan(8));

    // Large round Play button (70x70) centered between Shuffle and More
    final playButton = find.byTooltip(S.play).first;
    final playSize = tester.getSize(playButton);
    expect(playSize.width, 70);
    expect(playSize.height, 70);
    expect(find.byTooltip(S.shuffle), findsOneWidget);
    expect(find.byTooltip(S.showMore), findsWidgets);

    // Latest release card picks the newest release (2026 single over 2019 album)
    final card = find.byKey(const ValueKey('artist-latest-release'));
    expect(card, findsOneWidget);
    expect(
      find.descendant(of: card, matching: find.text(S.newest)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.text('Fresh Single')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.text('Single · 2026')),
      findsOneWidget,
    );

    // Tapping Play on the Latest release card fetches and plays that release
    await tester.tap(find.byKey(const ValueKey('latest-release-play')));
    await tester.pumpAndSettle();
    expect(backend.calls, contains('musicCollection MPREnew'));
    expect(
      backend.calls.any((c) => c.startsWith('playList n1aaaaaaaaa')),
      isTrue,
    );
  });

  testWidgets('hides Latest release card when the artist has no singles or albums', (
    tester,
  ) async {
    await _openArtist(
      tester,
      ArtistPage(
        id: 'UCempty',
        name: 'Newcomer',
        topSongs: [_track('t1aaaaaaaaa', 'First Song')],
      ),
    );
    expect(find.byKey(const ValueKey('artist-latest-release')), findsNothing);
    expect(find.text(S.newest), findsNothing);
  });
}
