import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/library_search.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/music_models.dart';
import 'package:sapoche/data/tv_mode.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/ui/mood_page.dart';
import 'package:sapoche/ui/widgets/glass.dart';

import 'fake_backend.dart';
import 'landscape_test.dart' show resize;
import 'pump_app.dart';

Track _song(String id, String title, String artist) =>
    Track(videoId: id, title: title, artist: artist, durMs: 200000);

/// The app draws its tabs once the native side has told the state of the room.
Future<void> _ready(WidgetTester tester, FakeBackend backend) async {
  AppLog.attach(backend.note);
  addTearDown(() => AppLog.attach((_, {tag = '', level}) async {}));
  backend.emit(const StateEvent(RoomSnapshot()));
  backend.emit(const LibraryEvent());
  await tester.pumpAndSettle();
}

Future<void> _openLibrary(WidgetTester tester) async {
  final word = find.text(S.tabLibrary);
  await tester.tap(
    word.evaluate().isNotEmpty ? word.first : find.byTooltip(S.tabLibrary).first,
  );
  await tester.pumpAndSettle();
}

Future<void> _openSearch(WidgetTester tester) async {
  await tester.tap(find.byTooltip(S.tabSearch).first);
  await tester.pumpAndSettle();
}

void main() {
  test('marks are left out, so plain letters find Vietnamese names', () {
    expect(foldMarks('  Sơn   Tùng M-TP '), 'son tung m-tp');
    expect(foldMarks('Đen Vâu'), 'den vau');
    expect(foldMarks('Beyoncé'), 'beyonce');
  });

  group('Edit Library', () {
    testWidgets('New playlist and Edit stay at the top as live glass while the page scrolls under them', (tester) async {
      final (backend, _) = await pumpApp(
        tester,
        listen: false,
        prepare: (b) {
          for (var i = 1; i <= 12; i++) {
            b.playlistNames[i] = 'List $i';
            b.playlistSongs[i] = [_song('pl${i.toString().padLeft(2, '0')}aaaaaaa', 'Song $i', 'Artist')];
          }
        },
      );
      await _ready(tester, backend);
      await _openLibrary(tester);
      final capsule = find.ancestor(
        of: find.byKey(const ValueKey('library-edit')),
        matching: find.byWidgetPredicate((w) => w is Glass && w.alone && w.live),
      );
      expect(capsule, findsOneWidget);
      final page = find.ancestor(of: find.byKey(const ValueKey('recap-row')), matching: find.byType(ListView));
      final title = find.descendant(of: page, matching: find.text(S.tabLibrary));
      final pinned = tester.getRect(capsule);
      final titleTop = tester.getTopLeft(title).dy;
      // At rest the large title stops before the buttons
      expect(tester.getRect(title).right, lessThanOrEqualTo(pinned.left));

      await tester.drag(page, const Offset(0, -200));
      await tester.pumpAndSettle();
      // The title scrolls away (out of the list altogether, or well up)
      expect(title.evaluate().isEmpty || tester.getTopLeft(title).dy < titleTop - 100, isTrue);
      expect(tester.getRect(capsule), pinned, reason: 'the buttons stay where they are');
    });

    testWidgets('a row hidden there leaves the Library, and the change is written in the diary', (tester) async {
      final (backend, _) = await pumpApp(tester, listen: false);
      await _ready(tester, backend);
      await _openLibrary(tester);
      expect(find.byKey(const ValueKey('recap-row')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('library-edit')));
      await tester.pumpAndSettle();
      expect(find.text(S.editLibrary), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('edit-row-recap')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.done));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('recap-row')), findsNothing);
      expect(find.text(S.likedSongs), findsOneWidget);
      expect(
        backend.notes,
        contains(startsWith('library: rows edited: liked,recent,-recap,top')),
      );
    });

    testWidgets('a row dragged up by its handle comes first', (tester) async {
      final (backend, _) = await pumpApp(tester, listen: false);
      await _ready(tester, backend);
      await _openLibrary(tester);
      await tester.tap(find.byKey(const ValueKey('library-edit')));
      await tester.pumpAndSettle();

      final handle = find.descendant(
        of: find.byKey(const ValueKey('edit-row-top')),
        matching: find.byIcon(CupertinoIcons.line_horizontal_3),
      );
      // Beside its lines: all of its place takes the touch
      final gesture = await tester.startGesture(tester.getTopLeft(handle) + const Offset(6, 6));
      await tester.pump(const Duration(milliseconds: 50));
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(0, -30));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.done));
      await tester.pumpAndSettle();

      final top = tester.getTopLeft(find.byKey(const ValueKey('recap-top-row')));
      final liked = tester.getTopLeft(find.text(S.likedSongs));
      expect(top.dy, lessThan(liked.dy));
    });

    testWidgets('on a TV, where nothing drags, Move up puts a row higher', (tester) async {
      final (backend, _) = await pumpApp(tester, listen: false, prefs: {'tv_mode': 'on'});
      await resize(tester, 1920, 1080);
      await _ready(tester, backend);
      addTearDown(() {
        Tv.mode = TvMode.auto;
        Tv.device = false;
      });
      await _openLibrary(tester);
      await tester.tap(find.byKey(const ValueKey('library-edit')));
      await tester.pumpAndSettle();
      expect(find.byIcon(CupertinoIcons.line_horizontal_3), findsNothing);

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('edit-row-recent')),
          matching: find.byTooltip(S.moveUp),
        ),
      );
      await tester.pumpAndSettle();
      final recent = tester.getTopLeft(find.byKey(const ValueKey('edit-row-recent')));
      final liked = tester.getTopLeft(find.byKey(const ValueKey('edit-row-liked')));
      expect(recent.dy, lessThan(liked.dy));
    });
  });

  group('Search', () {
    testWidgets('while nothing is typed the moods are tiles, and one opens its page', (tester) async {
      final (backend, _) = await pumpApp(
        tester,
        listen: false,
        prepare: (backend) => backend.homeResult = const MusicHome(
          chips: [
            MoodChip(label: 'Relax', params: 'relax'),
            MoodChip(label: 'Workout', params: 'workout'),
          ],
        ),
      );
      await _ready(tester, backend);
      await _openSearch(tester);
      expect(find.text(S.browseMoods), findsOneWidget);

      await tester.tap(find.text('Workout'));
      await tester.pumpAndSettle();
      expect(find.byType(MoodScreen), findsOneWidget);
      expect(backend.notes, contains('search: mood opened from the grid'));
    });

    testWidgets('moods that cannot be had leave no tiles, and say why in the diary', (tester) async {
      final (backend, _) = await pumpApp(
        tester,
        listen: false,
        prepare: (backend) => backend.musicFailWith = Exception('offline'),
      );
      await _ready(tester, backend);
      await _openSearch(tester);
      expect(find.text(S.browseMoods), findsNothing);
      expect(backend.notes, contains(startsWith('search: moods could not be had')));
    });

    testWidgets('searching the library finds a liked song without its marks, and the cross leaves the search', (tester) async {
      final (backend, _) = await pumpApp(
        tester,
        listen: false,
        prepare: (backend) => backend.likedSongs = [
          _song('a', 'Hãy Trao Cho Anh', 'Sơn Tùng M-TP'),
          _song('b', 'Hello', 'Adele'),
        ],
      );
      await _ready(tester, backend);
      await _openSearch(tester);
      expect(find.byKey(const ValueKey('search-cancel')), findsNothing);

      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('search-cancel')), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('search-scope')),
          matching: find.text(S.tabLibrary),
        ),
      );
      await tester.pumpAndSettle();
      final asked = backend.calls.length;
      await tester.enterText(find.byType(TextField), 'son tung');
      await tester.pumpAndSettle();

      expect(find.text('Hãy Trao Cho Anh'), findsOneWidget);
      expect(find.text('Hello'), findsNothing);
      // Nothing went to YouTube Music for these words
      expect(
        backend.calls.skip(asked).where((c) => c.contains('son tung')),
        isEmpty,
      );
      expect(backend.notes, contains('search: scope library'));

      await tester.tap(find.byKey(const ValueKey('search-cancel')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('search-cancel')), findsNothing);
      expect(find.byKey(const ValueKey('search-scope')), findsNothing);
      expect(find.text(S.tabSearch), findsWidgets);
    });

    testWidgets('words the library does not have offer to search YouTube Music', (tester) async {
      final (backend, _) = await pumpApp(tester, listen: false);
      await _ready(tester, backend);
      await _openSearch(tester);
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('search-scope')),
          matching: find.text(S.tabLibrary),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'nothing like this');
      await tester.pumpAndSettle();
      expect(find.text(S.searchLibraryEmpty), findsOneWidget);

      await tester.tap(find.text(S.searchLibraryEmptyAction));
      await tester.pumpAndSettle();
      expect(find.text(S.searchLibraryEmpty), findsNothing);
    });
  });
}
