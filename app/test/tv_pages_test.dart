import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/app_settings.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/music_models.dart';
import 'package:sapoche/data/recap/recap_rows.dart';
import 'package:sapoche/ui/player_sheet.dart';
import 'package:sapoche/ui/artist_page.dart';
import 'package:sapoche/ui/collection_screen.dart';
import 'package:sapoche/ui/home_shell.dart';
import 'package:sapoche/ui/recap/recap_story_page.dart' show RecapStoryScreen;

import 'tv_test.dart' show pumpTv, press, unreachable;

MusicTrack song(int i) => MusicTrack(
  videoId: 'v${i.toString().padLeft(10, '0')}',
  title: 'Song $i',
  artist: 'Zen',
  durMs: 200000,
  isSong: true,
  stats: '${i}M plays',
);

bool _alive(FocusNode node) {
  try {
    node.rect;
    return true;
  } catch (_) {
    return false;
  }
}

/// Presses OK on each control of what is on the screen and, whatever opens (a page, a sheet, a dialog), walks that with
/// the arrows too, then goes back. Returns what was not reached, with where it was. [skip] is for controls that
/// would leave the screen for good.
Future<List<String>> openEverything(
  WidgetTester tester, {
  Set<String> skip = const {},
}) async {
  final problems = <String>[];
  final walked = <String>{};
  final here = FocusManager.instance.rootScope.descendants
      .where(
        (n) =>
            n is! FocusScopeNode &&
            n.canRequestFocus &&
            !n.skipTraversal &&
            (n.context?.mounted ?? false) &&
            _alive(n) &&
            // The page, not the rail or the bar of the player (their own tests walk them)
            n.rect.left > 200 &&
            n.rect.top < 900 &&
            // Not what lies under a page that another covers
            !n.ancestors.any(
              (a) =>
                  a is FocusScopeNode &&
                  a.skipTraversal &&
                  (a.debugLabel?.contains('_ModalScopeState') ?? false),
            ),
      )
      .toList();
  for (final node in here) {
    if (!(node.context?.mounted ?? false) || !node.canRequestFocus) continue;
    final route = ModalRoute.of(node.context!);
    Rect where;
    try {
      where = node.rect;
    } catch (_) {
      continue; // gone with the page an earlier OK closed
    }
    node.requestFocus();
    await tester.pump(const Duration(milliseconds: 100));
    await press(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 600));
    // What went away is gone before what is there is counted
    try {
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 3),
      );
    } catch (_) {}
    final now = FocusManager.instance.primaryFocus?.context;
    final opened = now != null && now.mounted ? ModalRoute.of(now) : null;
    if (opened != null && !identical(opened, route)) {
      final scope = FocusManager.instance.primaryFocus?.nearestScope;
      final kids = scope?.traversalDescendants.length ?? 0;
      final signature = '${opened.runtimeType} $kids';
      if (kids > 0 && walked.add(signature)) {
        // Of what the new page holds (the rail and the bar beside it are walked by the tests of the screens)
        final route = FocusManager.instance.primaryFocus?.nearestScope;
        for (final lost in await unreachable(
          tester,
          only: (n) => route != null && n.ancestors.contains(route),
        )) {
          problems.add('after OK on $where: $lost');
        }
      }
      for (var i = 0; i < 4 && (route != null && !route.isCurrent); i++) {
        await tester.binding.handlePopRoute();
        await tester.pump(const Duration(milliseconds: 600));
      }
    }
  }
  return problems;
}

/// Pages that a person is taken to from the home screens, walked by a remote as the others are: every control on them
/// has to be reached with the four arrows.
void main() {
  group('a remote reaches every control on', () {
    testWidgets('an album', (tester) async {
      final backend = await pumpTv(tester);
      backend.collectionResult = CollectionPage(
        id: 'MPREb_album',
        title: 'The Album',
        kind: 'Album',
        year: '2017',
        owner: 'Zen',
        ownerId: 'UCzen',
        description: 'Made in a hurry. ' * 8,
        stats: const ['6 songs', '20 minutes'],
        tracks: [for (var i = 1; i <= 6; i++) song(i)],
        shelves: const [
          MusicShelf(
            title: 'More by Zen',
            albums: [
              Release(id: 'MPREb_other', title: 'Other Album'),
              Release(id: 'MPREb_third', title: 'Third Album'),
            ],
          ),
        ],
      );
      final context = tester.element(find.byType(HomeShell));
      openCollection(context, id: 'MPREb_album', title: 'The Album');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Song 3'), findsOneWidget);
      // The focus went to the page that opened, not on staying with what is under it
      final on = FocusManager.instance.primaryFocus;
      expect(on, isNot(isA<FocusScopeNode>()));
      expect(ModalRoute.of(on!.context!)?.isCurrent, isTrue);
      expect(await unreachable(tester), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a playlist with a long list of songs', (tester) async {
      final backend = await pumpTv(tester);
      backend.collectionResult = CollectionPage(
        id: 'VLPL1',
        title: 'The Playlist',
        kind: 'Playlist',
        owner: 'Zen',
        ownerId: 'UCzen',
        stats: const ['40 songs'],
        tracks: [for (var i = 1; i <= 40; i++) song(i)],
      );
      final context = tester.element(find.byType(HomeShell));
      openCollection(context, id: 'VLPL1', title: 'The Playlist');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Song 1'), findsOneWidget);
      // Page Down and Channel + scroll the page by most of a screen, and back up again
      double offset() => [
        for (final e
            in find
                .descendant(
                  of: find.byType(CollectionScreen),
                  matching: find.byType(Scrollable),
                )
                .evaluate())
          ((e as StatefulElement).state as ScrollableState).position,
      ].firstWhere((p) => p.maxScrollExtent > 0).pixels;
      expect(offset(), 0);
      await press(tester, LogicalKeyboardKey.pageDown);
      await tester.pump(const Duration(milliseconds: 600));
      final down = offset();
      expect(down, greaterThan(300));
      await press(tester, LogicalKeyboardKey.channelUp);
      await tester.pump(const Duration(milliseconds: 600));
      expect(offset(), lessThan(down));
      expect(await unreachable(tester), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an artist', (tester) async {
      final backend = await pumpTv(tester);
      backend.artistResult = ArtistPage(
        id: 'UCzen',
        name: 'Zen',
        description: 'Makes music. ' * 10,
        subscribers: '1.2M subscribers',
        topSongs: [for (var i = 1; i <= 5; i++) song(i)],
        albums: const [
          Release(id: 'MPREb_a1', title: 'First Album'),
          Release(id: 'MPREb_a2', title: 'Second Album'),
        ],
        singles: const [Release(id: 'MPREb_s1', title: 'A Single')],
        similar: const [
          ArtistCard(id: 'UCone', name: 'One'),
          ArtistCard(id: 'UCtwo', name: 'Two'),
        ],
      );
      final context = tester.element(find.byType(HomeShell));
      unawaited(openArtist(context, 'UCzen'));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Zen'), findsWidgets);
      expect(await unreachable(tester), isEmpty);
      expect(tester.takeException(), isNull);
    });
  });

  group('whatever opens from', () {
    testWidgets('the settings is reached by the arrows', (tester) async {
      await pumpTv(tester);
      await tester.tap(find.byIcon(CupertinoIcons.gear).first);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      expect(await openEverything(tester), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the library is reached by the arrows', (tester) async {
      await pumpTv(tester);
      await tester.tap(find.byIcon(CupertinoIcons.music_albums_fill).first);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      expect(await openEverything(tester), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the Recap and the Top 100 are reached by the arrows', (tester) async {
      final year = DateTime.now().year;
      final tracks = [for (var i = 0; i < 40; i++) Track(videoId: 'r${i.toString().padLeft(10, '0')}', title: 'Tune $i', artist: 'Artist ${i % 8}', durMs: 200000, year: '${1995 + i}')];
      final rows = RecapRows(
        days: [for (var i = 0; i < 40; i++) RecapDay(day: '$year-01-${(i % 28 + 1).toString().padLeft(2, '0')}', videoId: tracks[i].videoId, plays: 1 + i % 5, ms: (200 + i * 10) * 1000, roomMs: 0, firstAt: 1000 + i)],
        hours: [for (var h = 0; h < 24; h++) RecapHour(day: '$year-01-02', hour: h, ms: 300000)],
        tracks: {for (final t in tracks) t.videoId: t},
        exactSince: 1,
      );
      await pumpTv(tester, prepare: (b) => b.recap = rows);
      await tester.tap(find.byIcon(CupertinoIcons.music_albums_fill).first);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      // Each row opens its page, and the page is walked: the chips, Play, Shuffle, a song, the sheet of other times
      expect(find.byKey(const ValueKey('recap-row')), findsOneWidget);
      expect(await openEverything(tester), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the story is reached by the arrows, card by card, and its end opens the Top 100', (tester) async {
      final year = DateTime.now().year;
      final tracks = [for (var i = 0; i < 40; i++) Track(videoId: 'r${i.toString().padLeft(10, '0')}', title: 'Tune $i', artist: 'Artist ${i % 8}', durMs: 200000, year: '${1995 + i}')];
      final rows = RecapRows(
        days: [for (var i = 0; i < 40; i++) RecapDay(day: '$year-${(i % 3 + 1).toString().padLeft(2, '0')}-${(i % 28 + 1).toString().padLeft(2, '0')}', videoId: tracks[i].videoId, plays: 1 + i % 5, ms: (200 + i * 10) * 1000, roomMs: 0, firstAt: 1000 + i)],
        hours: [for (var h = 0; h < 24; h++) RecapHour(day: '$year-01-02', hour: h, ms: 300000)],
        tracks: {for (final t in tracks) t.videoId: t},
        exactSince: 1,
      );
      await pumpTv(tester, prepare: (b) => b.recap = rows);
      await tester.tap(find.byIcon(CupertinoIcons.music_albums_fill).first);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.byKey(const ValueKey('recap-row')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('recap-share')), findsNothing, reason: 'a TV has nowhere to send a picture to');
      await tester.tap(find.byKey(const ValueKey('recap-story')));
      await tester.pumpAndSettle();
      expect(find.byType(RecapStoryScreen), findsOneWidget);
      // On a TV the story does not run by itself: every card waits for the arrows, and every control on it is reached by them
      var seen = 0;
      for (var i = 0; i < 40 && find.byKey(const ValueKey('story-see-top')).evaluate().isEmpty; i++) {
        expect(await unreachable(tester), isEmpty, reason: 'card ${i + 1}');
        expect(tester.takeException(), isNull, reason: 'card ${i + 1}');
        seen++;
        await tester.tap(find.byKey(const ValueKey('story-next')));
        await tester.pumpAndSettle();
      }
      expect(seen, greaterThan(10));
      expect(await unreachable(tester), isEmpty, reason: 'the last card');
      // "See the full list" leaves for the list
      final see = find.byKey(const ValueKey('story-see-top'));
      await tester.tap(see);
      await tester.pumpAndSettle();
      expect(find.byType(RecapStoryScreen), findsNothing);
      expect(find.byKey(const ValueKey('recap-by-plays')), findsOneWidget);
    });

    testWidgets('the search is reached by the arrows', (tester) async {
      await pumpTv(tester);
      await tester.tap(find.byIcon(CupertinoIcons.search).first);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      expect(await openEverything(tester), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the listen page is reached by the arrows', (tester) async {
      await pumpTv(tester);
      await tester.tap(find.byIcon(CupertinoIcons.waveform).first);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      expect(await openEverything(tester), isEmpty);
      expect(tester.takeException(), isNull);
    });

    for (final style in PlayerStyle.values) {
      testWidgets('the player of the $style is reached by the arrows', (
        tester,
      ) async {
        await pumpTv(tester, style: style);
        PlayerSheetScope.of(tester.element(find.byType(PlayerSheetScope)))
            .open();
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump(const Duration(milliseconds: 600));
        expect(await openEverything(tester), isEmpty);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the home is reached by the arrows', (tester) async {
      await pumpTv(tester);
      expect(await openEverything(tester), isEmpty);
      expect(tester.takeException(), isNull);
    });
  });
}
