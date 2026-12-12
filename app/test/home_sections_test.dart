import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/home_model.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/music_models.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/ui/home_sections.dart';
import 'package:sapoche/ui/widgets/artwork.dart';
import 'package:sapoche/ui/widgets/playlist_cover.dart';

import 'fake_backend.dart';
import 'home_page_test.dart' show openHome, song;

Finder get _scrollable => find
    .descendant(
      of: find.byType(RefreshIndicator),
      matching: find.byType(Scrollable),
    )
    .first;

Future<void> _scrollTo(WidgetTester tester, Finder finder) =>
    tester.scrollUntilVisible(finder, 300, scrollable: _scrollable);

MusicTrack _music(String id, String title, String artist, {String? artistId}) =>
    MusicTrack(
      videoId: id,
      title: title,
      artist: artist,
      artistId: artistId,
      durMs: 200000,
      isSong: true,
    );

/// A person with two tastes: mornings are Adele, Beck and Cher (four songs each), nights are Drake and Eminem.
void _twoTastes(FakeBackend b) {
  final now = DateTime.now();
  final listens = <HistoryEntry>[];
  for (var d = 1; d <= 8; d++) {
    final day = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(Duration(days: 2 * d));
    for (final (i, a) in ['Adele', 'Beck', 'Cher'].indexed) {
      listens.add(
        HistoryEntry(
          track: song('${a.toLowerCase()}${d % 4}aaaa', 'Song ${d % 4}', a),
          at: day.add(Duration(hours: 8, minutes: 4 * i)),
        ),
      );
    }
    for (final (i, a) in ['Drake', 'Eminem'].indexed) {
      listens.add(
        HistoryEntry(
          track: song('${a.toLowerCase()}${d % 4}aaaa', 'Song ${d % 4}', a),
          at: day.add(Duration(hours: 22, minutes: 4 * i)),
        ),
      );
    }
  }
  b.listenResults = listens;
  final byId = <String, HistoryEntry>{};
  for (final e in listens) {
    final kept = byId[e.track.videoId];
    byId[e.track.videoId] = HistoryEntry(
      track: e.track,
      at: kept == null || e.at.isAfter(kept.at) ? e.at : kept.at,
      plays: (kept?.plays ?? 0) + 1,
    );
  }
  b.recentSongs = byId.values.toList()..sort((a, b) => b.at.compareTo(a.at));
}

void main() {
  group('moods', () {
    MusicHome home() => const MusicHome(
      chips: [
        MoodChip(label: 'Relax', params: 'p-relax'),
        MoodChip(label: 'Workout', params: 'p-work'),
      ],
    );

    testWidgets('are pills on top of the page', (tester) async {
      await openHome(tester, prepare: (b) => b.homeResult = home());
      expect(find.text('Relax'), findsOneWidget);
      expect(find.text('Workout'), findsOneWidget);
    });

    testWidgets('are not there without a network', (tester) async {
      await openHome(tester, prepare: (b) => b.musicFailWith = StateError('x'));
      expect(find.text('Relax'), findsNothing);
    });

    testWidgets('a touch opens the playlists that suit the mood', (
      tester,
    ) async {
      final backend = await openHome(
        tester,
        prepare: (b) {
          b.homeResult = home();
          b.moodResults['p-relax'] = MusicHome(
            shelves: [
              MusicShelf(
                title: 'Chilled',
                playlists: [Release(id: 'PLchill', title: 'Slow Evening')],
              ),
            ],
          );
        },
      );
      await tester.tap(find.byKey(const ValueKey('mood-p-relax')));
      await tester.pumpAndSettle();
      expect(backend.calls, contains('musicHome p-relax'));
      expect(find.text('Chilled'), findsOneWidget);
      expect(find.text('Slow Evening'), findsOneWidget);
      // Back to the page it came from
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Relax'), findsOneWidget);
    });

    testWidgets(
      'are in the order of what the person opens at this time of day',
      (tester) async {
        final counts = jsonEncode({
          for (final part in ['morning', 'afternoon', 'evening', 'night'])
            part: {
              'mood:p-work': [40, 35],
              'mood:p-relax': [40, 0],
            },
        });
        await openHome(
          tester,
          prepare: (b) => b.homeResult = home(),
          prefs: {'shelf_stats': counts},
        );
        expect(
          tester.getTopLeft(find.text('Workout')).dx,
          lessThan(tester.getTopLeft(find.text('Relax')).dx),
        );
      },
    );

    testWidgets('a mood that is opened is counted for next time', (
      tester,
    ) async {
      await openHome(tester, prepare: (b) => b.homeResult = home());
      await tester.tap(find.byKey(const ValueKey('mood-p-work')));
      await tester.pumpAndSettle();
      final prefs = await SharedPreferences.getInstance();
      final stored = jsonDecode(prefs.getString('shelf_stats')!) as Map;
      final part = stored[dayPartOf(DateTime.now())] as Map;
      expect(part['mood:p-work'], [1, 1]);
      expect(part['mood:p-relax'], [1, 0]);
    });

    testWidgets('a mood that cannot be loaded says so and tries again', (
      tester,
    ) async {
      final backend = await openHome(
        tester,
        prepare: (b) => b.homeResult = home(),
      );
      backend.musicFailWith = StateError('offline');
      await tester.tap(find.byKey(const ValueKey('mood-p-work')));
      await tester.pumpAndSettle();
      expect(find.text('This mood could not be loaded.'), findsOneWidget);
      backend.musicFailWith = null;
      backend.moodResults['p-work'] = const MusicHome(
        shelves: [
          MusicShelf(
            title: 'Gym',
            playlists: [Release(id: 'PLgym', title: 'Heavy Lifting')],
          ),
        ],
      );
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Heavy Lifting'), findsOneWidget);
    });
  });

  group('the tiles at the top are the person\'s own things', () {
    Track liked() => song('likedaaaaaa', 'Liked One', 'Adele');

    List<HistoryEntry> heard() => [
      HistoryEntry(
        track: song('annaaaaaaaa', 'Hello', 'Adele'),
        at: DateTime.now(),
        plays: 5,
      ),
      HistoryEntry(
        track: song('beckaaaaaaa', 'Loser', 'Beck'),
        at: DateTime.now(),
        plays: 3,
      ),
    ];

    testWidgets('are the liked songs, a playlist and the artists played', (
      tester,
    ) async {
      await openHome(
        tester,
        prepare: (b) {
          b.recentSongs = heard();
          b.likedSongs = [liked()];
          b.playlistNames[1] = 'Road Trip';
          b.playlistSongs[1] = [song('rt1aaaaaaaa', 'On The Road', 'Kerouac')];
        },
      );
      expect(find.byKey(const ValueKey('quick-liked')), findsOneWidget);
      expect(find.byKey(const ValueKey('quick-playlist-1')), findsOneWidget);
      expect(find.text('Road Trip'), findsOneWidget);
      // The artists fill what is left
      expect(
        find.byKey(const ValueKey('quick-artist-annaaaaaaaa')),
        findsOneWidget,
      );
      // Nothing was downloaded
      expect(find.byKey(const ValueKey('quick-downloaded')), findsNothing);
    });

    testWidgets('are six at most', (tester) async {
      await openHome(
        tester,
        prepare: (b) {
          b.likedSongs = [liked()];
          b.downloadList.add(
            DownloadEntry(
              track: song('dl1aaaaaaaa', 'Saved', 'Cher'),
              state: DownloadState.done,
            ),
          );
          b.recentSongs = [
            for (var i = 0; i < 9; i++)
              HistoryEntry(
                track: song('song${i}aaaaaaa', 'Song $i', 'Artist $i'),
                at: DateTime.now().subtract(Duration(minutes: i)),
                plays: 9 - i,
              ),
          ];
        },
      );
      expect(find.byKey(const ValueKey('quick-liked')), findsOneWidget);
      expect(find.byKey(const ValueKey('quick-downloaded')), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey &&
              '${(w.key as ValueKey).value}'.startsWith('quick-'),
        ),
        findsNWidgets(6),
      );
    });

    testWidgets(
      'are not there for somebody with nothing yet, or with one thing',
      (tester) async {
        await openHome(tester, prepare: (b) => b.likedSongs = [liked()]);
        expect(find.byKey(const ValueKey('quick-liked')), findsNothing);
      },
    );

    testWidgets('the liked songs open the liked songs', (tester) async {
      await openHome(
        tester,
        prepare: (b) {
          b.recentSongs = heard();
          b.likedSongs = [liked()];
        },
      );
      await tester.tap(find.byKey(const ValueKey('quick-liked')));
      await tester.pumpAndSettle();
      expect(find.text('Liked One'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('quick-liked')), findsOneWidget);
    });

    testWidgets('a playlist opens, and an artist starts a mix of theirs', (
      tester,
    ) async {
      final backend = await openHome(
        tester,
        prepare: (b) {
          b.recentSongs = heard();
          b.likedSongs = [liked()];
          b.playlistNames[1] = 'Road Trip';
          b.playlistSongs[1] = [song('rt1aaaaaaaa', 'On The Road', 'Kerouac')];
        },
      );
      await tester.tap(find.byKey(const ValueKey('quick-playlist-1')));
      await tester.pumpAndSettle();
      expect(find.text('On The Road'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quick-artist-annaaaaaaaa')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(backend.calls, contains('musicNext annaaaaaaaa'));
    });
  });

  group('the mixes made for the person', () {
    testWidgets('are one for each taste, and a touch plays one', (
      tester,
    ) async {
      final backend = await openHome(tester, prepare: _twoTastes);
      expect(find.text('Made for you'), findsWidgets);
      expect(find.byKey(const ValueKey('mix-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('mix-2')), findsOneWidget);
      // Large portrait card (~70% screen width on phones, capped at 290)
      final screenWidth =
          tester.view.physicalSize.width / tester.view.devicePixelRatio;
      final mixSize = tester.getSize(find.byKey(const ValueKey('mix-1')));
      expect(mixSize.width, closeTo((screenWidth * 0.70).clamp(220.0, 290.0), 8));
      expect(mixSize.height, greaterThan(mixSize.width));
      // Named after the artists they are made of, not numbered; the rest of the artists or the songs below
      expect(find.text('Mix 1'), findsNothing);
      expect(
        find.textContaining(RegExp(r'^(Drake & Eminem|Eminem & Drake)$')),
        findsOneWidget,
      );
      expect(find.textContaining(RegExp(r'^With ')), findsOneWidget);
      expect(find.text(S.pickTaste.toUpperCase()), findsNWidgets(2));
      // The mixes of the artists are a row of radios further down, not the same thing twice
      expect(find.text('Mixed for you'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('mix-2')));
      await tester.pump();
      final added = backend.calls.firstWhere((c) => c.startsWith('playList'));
      expect(added, contains('drake'));
      expect(added, isNot(contains('adele')));
    });

    testWidgets('show one cover of their songs, and their drawn colour when the songs have none', (
      tester,
    ) async {
      Track pictured(Track t) => Track(
        videoId: t.videoId,
        title: t.title,
        artist: t.artist,
        durMs: t.durMs,
        thumb: 'https://i.ytimg.com/vi/${t.videoId}/hqdefault.jpg',
      );
      await openHome(
        tester,
        prepare: (b) {
          _twoTastes(b);
          b.listenResults = [
            for (final e in b.listenResults)
              HistoryEntry(track: pictured(e.track), at: e.at, plays: e.plays),
          ];
          b.recentSongs = [
            for (final e in b.recentSongs)
              HistoryEntry(track: pictured(e.track), at: e.at, plays: e.plays),
          ];
        },
      );
      final card = find.byKey(const ValueKey('mix-1'));
      expect(find.descendant(of: card, matching: find.byType(PlaylistCover)), findsOneWidget);
      // One picture, as Apple Music's cards have, not a grid of the covers of four songs
      expect(find.descendant(of: card, matching: find.byType(Artwork)), findsOneWidget);
      // The words stand on the band of colour under the covers, never on a cover
      final title = tester.getRect(find.descendant(of: card, matching: find.textContaining(' & ')));
      final covers = tester.getRect(find.descendant(of: card, matching: find.byType(PlaylistCover)));
      expect(title.top, greaterThanOrEqualTo(covers.bottom));
    });

    test('of one row show different covers where their songs allow', () {
      TopPick pick(String id, List<String> thumbs) => TopPick(
        id: id,
        kind: 'taste',
        kicker: '',
        title: id,
        subtitle: '',
        glyph: Icons.music_note,
        tracks: [for (final (i, t) in thumbs.indexed) Track(videoId: '$id$i', title: '', artist: '', durMs: 0, thumb: t)],
      );
      final covers = pickCovers([
        pick('a', ['x', 'y']),
        pick('b', ['x', 'z']),
        pick('c', ['x']),
        pick('d', []),
      ]);
      expect(covers, ['x', 'z', 'x', null]);
    });

    testWidgets('go on the queue in a room instead of taking its place', (
      tester,
    ) async {
      final backend = await openHome(tester, prepare: _twoTastes, inRoom: true);
      await tester.tap(find.byKey(const ValueKey('mix-1')));
      await tester.pump();
      expect(backend.calls, isNot(contains('clear')));
      expect(backend.calls.where((c) => c.startsWith('addMany')), isNotEmpty);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('are not there for somebody who has heard nothing', (
      tester,
    ) async {
      await openHome(tester);
      expect(find.text('Made for you'), findsNothing);
    });
  });

  group('the lists made from the person\'s own music', () {
    MusicHome moods() => const MusicHome(
      chips: [MoodChip(label: 'Relax', params: 'p-relax')],
    );

    void ownSongs(FakeBackend b) {
      b.likedSongs = [
        for (var i = 0; i < 3; i++) song('fav${i}aaaaaaaa', 'Old $i', 'Cher'),
      ];
      b.discoverSongs = [
        for (var i = 0; i < 3; i++)
          song('new${i}aaaaaaaa', 'New $i', 'Newcomer'),
      ];
    }

    testWidgets('are cards in the row of the mixes, not chips', (
      tester,
    ) async {
      await openHome(
        tester,
        prepare: (b) {
          _twoTastes(b);
          ownSongs(b);
          b.homeResult = moods();
        },
      );
      expect(find.text('Made for you'), findsWidgets);
      expect(find.byKey(const ValueKey('chip-forgotten')), findsNothing);
      final mix = tester.getRect(find.byKey(const ValueKey('mix-1')));
      final own = tester.getRect(find.byKey(const ValueKey('pick-forgotten')));
      expect(own.top, mix.top);
      expect(own.size, mix.size);
      // Right after the first mix, not after them all: no two cards of one kind side by side
      expect(own.left, mix.right + 14);
    });

    testWidgets('come above the moods', (tester) async {
      await openHome(
        tester,
        prepare: (b) {
          ownSongs(b);
          b.homeResult = moods();
        },
      );
      final own = tester
          .getTopLeft(find.byKey(const ValueKey('pick-forgotten')))
          .dy;
      final mood = tester
          .getTopLeft(find.byKey(const ValueKey('mood-p-relax')))
          .dy;
      expect(own, lessThan(mood));
    });

    testWidgets('are there when YouTube Music cannot be reached', (
      tester,
    ) async {
      await openHome(
        tester,
        prepare: (b) {
          ownSongs(b);
          b.musicFailWith = StateError('offline');
        },
      );
      expect(find.byKey(const ValueKey('pick-forgotten')), findsOneWidget);
    });

    testWidgets('a touch plays the list and is counted for next time', (
      tester,
    ) async {
      final backend = await openHome(tester, prepare: ownSongs);
      AppLog.attach(backend.note);
      addTearDown(() => AppLog.attach((_, {tag = '', level}) async {}));
      await tester.ensureVisible(find.byKey(const ValueKey('pick-new')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('pick-new')));
      await tester.pump();
      // The diary says what kind of list played and how long it was, not what is in it
      final line = backend.notes.singleWhere((n) => n.contains('home pick played'));
      expect(line, 'suggest: home pick played: kind=new songs=3');
      final added = backend.calls.firstWhere((c) => c.startsWith('playList'));
      expect(added, contains('new0aaaaaaaa'));
      final prefs = await SharedPreferences.getInstance();
      final stored = jsonDecode(prefs.getString('shelf_stats')!) as Map;
      final part = stored[dayPartOf(DateTime.now())] as Map;
      expect(part['me:new'], [1, 1]);
      expect(part['me:forgotten'], [1, 0]);
    });

    testWidgets('go on the queue in a room instead of taking its place', (
      tester,
    ) async {
      final backend = await openHome(tester, prepare: ownSongs, inRoom: true);
      await tester.tap(find.byKey(const ValueKey('pick-forgotten')));
      await tester.pump();
      expect(backend.calls, isNot(contains('clear')));
      expect(backend.calls.where((c) => c.startsWith('addMany')), isNotEmpty);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets(
      'the favourites not heard for long and the new songs are cards',
      (tester) async {
        await openHome(
          tester,
          prepare: (b) {
            b.likedSongs = [
              for (var i = 0; i < 3; i++)
                song('fav${i}aaaaaaaa', 'Old $i', 'Cher'),
            ];
            b.discoverSongs = [
              for (var i = 0; i < 3; i++)
                song('new${i}aaaaaaaa', 'New $i', 'Newcomer'),
            ];
          },
        );
        expect(find.text('Long unheard'), findsOneWidget);
        expect(find.text('Something new'), findsOneWidget);
      },
    );

    testWidgets('a list of fewer than three songs is not a card', (
      tester,
    ) async {
      await openHome(
        tester,
        prepare: (b) {
          b.likedSongs = [song('fav0aaaaaaaa', 'Old', 'Cher')];
          b.discoverSongs = [song('new0aaaaaaaa', 'New', 'Newcomer')];
        },
      );
      expect(find.text('Long unheard'), findsNothing);
      expect(find.text('Something new'), findsNothing);
    });

    testWidgets('the ones the person touches come first', (tester) async {
      final counts = jsonEncode({
        for (final part in ['morning', 'afternoon', 'evening', 'night'])
          part: {
            'me:new': [40, 35],
            'me:forgotten': [40, 0],
          },
      });
      await openHome(tester, prepare: ownSongs, prefs: {'shelf_stats': counts});
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('pick-new'))).dx,
        lessThan(
          tester.getTopLeft(find.byKey(const ValueKey('pick-forgotten'))).dx,
        ),
      );
    });
  });

  testWidgets('the latest release of an artist the person plays is a shelf', (
    tester,
  ) async {
    final year = DateTime.now().year;
    final anna = song('annaaaaaaaa', 'Hello', 'Adele');
    final backend = await openHome(
      tester,
      prepare: (b) {
        b.recentSongs = [
          HistoryEntry(track: anna, at: DateTime.now(), plays: 5),
          HistoryEntry(
            track: song('beckaaaaaaa', 'Loser', 'Beck'),
            at: DateTime.now(),
          ),
        ];
        b.radioResult = SongRadio(
          tracks: [_music(anna.videoId, 'Hello', 'Adele', artistId: 'UCadele')],
        );
        b.artistResult = ArtistPage(
          id: 'UCadele',
          name: 'Adele',
          singles: [
            Release(
              id: 'MPREnew',
              title: 'Brand New Single',
              subtitle: 'Single • $year',
            ),
          ],
        );
      },
    );
    await _scrollTo(tester, find.text('Latest from your artists'));
    expect(find.text('Brand New Single'), findsOneWidget);
    expect(find.text('Adele · $year'), findsOneWidget);
    expect(backend.calls, contains('musicArtist UCadele'));
  });

  testWidgets('the charts of the country are playlists and its top artists', (
    tester,
  ) async {
    await openHome(
      tester,
      prepare: (b) => b.chartsResult = [
        MusicShelf(
          title: 'Video charts',
          playlists: [Release(id: 'PLtop', title: 'Top 100 Vietnam')],
        ),
        MusicShelf(
          title: 'Top artists',
          artists: [ArtistCard(id: 'UC1', name: 'Number One')],
        ),
      ],
    );
    await _scrollTo(tester, find.text('Top 100 Vietnam'));
    expect(find.text('Charts'), findsOneWidget);
    await _scrollTo(tester, find.text('Number One'));
    expect(find.text('Top artists'), findsOneWidget);
  });

  testWidgets(
    'a playlist the charts row shows is not shown again as featured',
    (tester) async {
      await openHome(
        tester,
        prepare: (b) {
          b.chartsResult = [
            MusicShelf(
              title: 'Video charts',
              playlists: [Release(id: 'PLtop', title: 'Top 100 Vietnam')],
            ),
          ];
          b.trendingResult = [
            MusicShelf(
              title: 'Featured playlists for you',
              playlists: [
                Release(id: 'PLtop', title: 'Top 100 Vietnam'),
                Release(id: 'PLother', title: 'Something Else'),
              ],
            ),
            MusicShelf(
              title: 'Only charted',
              playlists: [Release(id: 'PLtop', title: 'Top 100 Vietnam')],
            ),
          ];
        },
      );
      await _scrollTo(tester, find.text('Something Else'));
      expect(find.text('Top 100 Vietnam'), findsOneWidget);
      expect(find.text('Featured playlists for you'), findsOneWidget);
      expect(find.text('Only charted'), findsNothing);
    },
  );

  group('the order of the rows learns what is touched', () {
    /// Counts for every part of the day, so the test does not depend on the hour it runs at.
    Map<String, Object> habit(Map<String, List<int>> counts) => {
      'shelf_stats': jsonEncode({
        for (final part in ['morning', 'afternoon', 'evening', 'night'])
          part: counts,
      }),
    };

    List<String> heardSongs(FakeBackend b) {
      b.recentSongs = [
        for (var i = 0; i < 12; i++)
          HistoryEntry(
            track: song('song${i}aaaaaaa', 'Song $i', 'Artist ${i % 3}'),
            at: DateTime.now().subtract(Duration(hours: i)),
          ),
      ];
      b.discoverSongs = [song('newaaaaaaaa', 'Unheard', 'Newcomer')];
      b.forYouSongs = [song('qpaaaaaaaaa', 'A Quick Pick', 'Someone')];
      return const [];
    }

    testWidgets(
      'a new person sees the rows in the order the page was made in',
      (tester) async {
        await openHome(tester, prepare: heardSongs);
        expect(
          tester.getTopLeft(find.text('Quick picks')).dy,
          lessThan(tester.getTopLeft(find.text('Try something new')).dy),
        );
      },
    );

    testWidgets('a row that is always touched comes before the rest', (
      tester,
    ) async {
      await openHome(
        tester,
        prepare: heardSongs,
        prefs: habit({
          'discover': [60, 50],
          'quick': [60, 0],
        }),
      );
      expect(
        tester.getTopLeft(find.text('Try something new')).dy,
        lessThan(tester.getTopLeft(find.text('Quick picks')).dy),
      );
    });

    testWidgets('rows that are seen and touched are counted, and kept', (
      tester,
    ) async {
      await openHome(tester, prepare: heardSongs);
      await tester.tap(find.text('A Quick Pick'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      final prefs = await SharedPreferences.getInstance();
      final stored = jsonDecode(prefs.getString('shelf_stats')!) as Map;
      final part = stored[dayPartOf(DateTime.now())] as Map;
      expect(part['quick'], [1, 1]);
      expect((part['discover'] as List).first, 1, reason: 'seen, not touched');
      expect((part['discover'] as List).last, 0);
    });

    testWidgets('a row is counted once however often it scrolls out of sight', (
      tester,
    ) async {
      await openHome(tester, prepare: heardSongs);
      await _scrollTo(tester, find.text('Try something new'));
      await tester.drag(_scrollable, const Offset(0, 900));
      await tester.pumpAndSettle();
      await _scrollTo(tester, find.text('Try something new'));
      final prefs = await SharedPreferences.getInstance();
      final stored = jsonDecode(prefs.getString('shelf_stats')!) as Map;
      final part = stored[dayPartOf(DateTime.now())] as Map;
      expect((part['discover'] as List).first, 1);
    });

    testWidgets('a drag along a row is not a touch', (tester) async {
      await openHome(tester, prepare: heardSongs);
      await tester.drag(find.text('A Quick Pick'), const Offset(-120, 0));
      await tester.pumpAndSettle();
      final prefs = await SharedPreferences.getInstance();
      final stored = jsonDecode(prefs.getString('shelf_stats')!) as Map;
      final part = stored[dayPartOf(DateTime.now())] as Map;
      expect((part['quick'] as List).last, 0);
    });
  });
}
