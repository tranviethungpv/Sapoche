import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/home_model.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/music_models.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/ui/home_sections.dart';
import 'package:sapoche/theme/palette.dart';
import 'package:sapoche/theme/theme.dart';
import 'package:sapoche/ui/widgets/cover_hue.dart';
import 'package:sapoche/ui/widgets/pick_art.dart';
import 'package:sapoche/ui/widgets/playlist_cover.dart';

import 'fake_backend.dart';
import 'home_page_test.dart' show openHome, song;

Finder get _scrollable => find
    .descendant(
      of: find.byKey(const ValueKey('home-list')),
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
  testWidgets('the top of the page has no mood chips and no tiles, which the owner found took the page over', (
    tester,
  ) async {
    await openHome(
      tester,
      prepare: (b) {
        b.homeResult = const MusicHome(chips: [MoodChip(label: 'Relax', params: 'p-relax')]);
        b.likedSongs = [song('likedaaaaaa', 'Liked One', 'Adele')];
      },
    );
    expect(find.byKey(const ValueKey('mood-p-relax')), findsNothing);
    expect(find.byKey(const ValueKey('quick-liked')), findsNothing);
  });

  group('the mixes made for the person', () {
    testWidgets('are one for each taste, and a touch plays one', (
      tester,
    ) async {
      final backend = await openHome(tester, prepare: _twoTastes);
      expect(find.text('Made for you'), findsWidgets);
      expect(find.byKey(const ValueKey('mix-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('mix-2')), findsOneWidget);
      // Portrait card, four fifths of Apple Music's (~56% of the screen wide on phones, at most 232)
      final screenWidth =
          tester.view.physicalSize.width / tester.view.devicePixelRatio;
      final mixSize = tester.getSize(find.byKey(const ValueKey('mix-1')));
      expect(mixSize.width, closeTo((screenWidth * 0.56).clamp(176.0, 232.0), 8));
      expect(mixSize.height, closeTo(mixSize.width * 4 / 3, 0.5));
      // Named after the artists they are made of, not numbered; the rest of the artists or the songs below
      expect(find.text('Mix 1'), findsNothing);
      expect(find.bySemanticsLabel(RegExp(r'^Your taste, (Drake & Eminem|Eminem & Drake), ')), findsOneWidget);
      expect(find.textContaining(RegExp(r'^With ')), findsOneWidget);
      expect(find.text(S.pickTaste), findsNWidgets(2));
      // The mixes of the artists are a row of radios further down, not the same thing twice
      expect(find.text('Mixed for you'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('mix-2')));
      await tester.pump();
      final added = backend.calls.firstWhere((c) => c.startsWith('playList'));
      expect(added, contains('drake'));
      expect(added, isNot(contains('adele')));
    });

    testWidgets('carry their artists\' names on their own colour, once, and what else is said at their foot', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await openHome(tester, prepare: _twoTastes);
      final art = find.byType(TypeArt).first;
      // The names are part of the picture, drawn on the mix's colour, not a cover with words over it
      expect(find.descendant(of: art, matching: find.byType(PlaylistCover)), findsNothing);
      expect(find.textContaining(' & '), findsNothing);
      final card = tester.getRect(find.byKey(const ValueKey('mix-1')));
      expect(tester.getRect(art), card);
      final kicker = tester.getRect(find.descendant(of: art, matching: find.text(S.pickTaste)));
      final line = tester.getRect(find.descendant(of: art, matching: find.textContaining(RegExp(r'^With '))));
      expect(kicker.top, greaterThan(card.center.dy));
      expect(line.top, greaterThanOrEqualTo(kicker.bottom));
      expect(line.bottom, lessThan(card.bottom));
      // One button to a screen reader, with all of it, the name in the picture too
      final said = tester.getSemantics(find.bySemanticsLabel(RegExp(r'^Your taste, .* & .*, With '))).getSemanticsData();
      expect(said.flagsCollection.isButton, isTrue);
      expect(said.hasAction(SemanticsAction.tap), isTrue);
      semantics.dispose();
    });

    testWidgets('keep their words clear of their names at the largest text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await openHome(tester, prepare: _twoTastes);
      expect(tester.takeException(), isNull);
      final art = find.byType(TypeArt).first;
      final names = tester.getRect(find.descendant(of: art, matching: find.byType(FittedBox)).last);
      expect(tester.getRect(find.descendant(of: art, matching: find.text(S.pickTaste))).top, greaterThan(names.bottom));
    });

    testWidgets('of each kind have a picture of their own: the sky of the hour, old records, stars', (tester) async {
      Track pictured(String id) =>
          Track(videoId: id, title: id, artist: 'A', durMs: 1, thumb: 'https://i.ytimg.com/vi/$id/hqdefault.jpg');
      TopPick pick(String kind, {String part = ''}) => TopPick(
        id: kind,
        kind: kind,
        kicker: '',
        title: kind,
        subtitle: '',
        glyph: Icons.music_note,
        tracks: [for (var i = 0; i < 4; i++) pictured('$kind${i}aaaaaaa')],
        number: 2,
        names: const ['Adele', 'Drake'],
        part: part,
      );
      for (final (kind, look) in [
        ('taste', TypeArt),
        ('context', SkyArt),
        ('forgotten', RecordsArt),
        ('new', StarsArt),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(extensions: const [SapocheTheme(Palette.dark)]),
            home: PickArt(pick: pick(kind, part: 'evening'), size: 200),
          ),
        );
        expect(find.byType(look), findsOneWidget, reason: kind);
        // The picture says nothing to a screen reader: the card does
        expect(find.bySemanticsLabel(kind), findsNothing, reason: kind);
      }
      // The covers of the songs are in all but the mix of a taste
      expect(find.byType(PlaylistCover), findsWidgets);
      // Given a cover, each draws it as its ground, printed in the colour read from it
      const cover = 'https://i.ytimg.com/vi/x/hqdefault.jpg';
      CoverHue.remember(cover, const Color(0xFFC62828));
      addTearDown(CoverHue.reset);
      for (final kind in ['taste', 'context', 'forgotten', 'new']) {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(extensions: const [SapocheTheme(Palette.dark)]),
            home: PickArt(pick: pick(kind, part: 'night'), cover: cover, size: 200),
          ),
        );
        final duotone = tester.widget<Duotone>(find.byType(Duotone));
        if (kind != 'forgotten') expect(duotone.dark, CoverHue.inks(const Color(0xFFC62828)).$1, reason: kind);
      }
    });

    testWidgets('a cover whose colour cannot be read is printed in the colour of its card, and none while it is read', (
      tester,
    ) async {
      addTearDown(CoverHue.reset);
      Widget card(String cover) => MaterialApp(
        home: CoverHueBuilder(
          url: cover,
          fallback: const Color(0xFF1565C0),
          builder: (context, hue) => Text(hue == null ? 'reading' : '${hue.toARGB32()}'),
        ),
      );
      CoverHue.remember('grey', null);
      await tester.pumpWidget(card('grey'));
      expect(find.text('${const Color(0xFF1565C0).toARGB32()}'), findsOneWidget);
      // Not yet read: nothing is printed until its colour is there, so the drawn ground shows alone
      await tester.pumpWidget(card('https://i.ytimg.com/vi/unread/hqdefault.jpg'));
      expect(find.text('reading'), findsOneWidget);
    });

    test('the colour of a cover is the one it is mostly of, and a grey cover has none', () async {
      Uint8List picture(List<(int, int)> parts) => Uint8List.fromList([
        for (final (argb, n) in parts)
          for (var i = 0; i < n; i++) ...[argb >> 16 & 0xFF, argb >> 8 & 0xFF, argb & 0xFF, 0xFF],
      ]);
      final red = await CoverHue.pick(picture([(0xC62828, 700), (0x808080, 300), (0x1565C0, 60)]));
      expect(red, isNotNull);
      expect(HSLColor.fromColor(red!).hue, anyOf(lessThan(20), greaterThan(340)));
      expect(await CoverHue.pick(picture([(0x808080, 500), (0x101010, 300), (0xF0F0F0, 200)])), isNull);
    });

    test('a cover is printed in one hue at two depths, the deep one dark enough for white words', () {
      for (final hue in const [Color(0xFFC62828), Color(0xFF1565C0), Color(0xFFF9A825), Color(0xFF2E7D32)]) {
        final (dark, light) = CoverHue.inks(hue);
        final want = HSLColor.fromColor(hue).hue;
        for (final ink in [dark, light]) {
          final got = HSLColor.fromColor(ink).hue;
          expect(math.min((got - want).abs(), 360 - (got - want).abs()), lessThan(25), reason: '$hue $ink');
        }
        expect(1.05 / (dark.computeLuminance() + 0.05), greaterThan(7), reason: '$hue');
        expect(light.computeLuminance(), greaterThan(dark.computeLuminance() + 0.3), reason: '$hue');
      }
    });

    test('a two-colour cover is its dark colour in black and its light colour in white', () {
      const dark = Color(0xFF102030), light = Color(0xFFC0A080);
      List<double> apply(List<double> rgb) {
        final f = Duotone.filterMatrix(dark, light);
        return [for (var r = 0; r < 3; r++) f[r * 5] * rgb[0] + f[r * 5 + 1] * rgb[1] + f[r * 5 + 2] * rgb[2] + f[r * 5 + 4]];
      }

      expect(apply([0, 0, 0]).map((v) => v.round()), [0x10, 0x20, 0x30]);
      expect(apply([255, 255, 255]).map((v) => v.round()), [0xC0, 0xA0, 0x80]);
      // Some of its own colour kept: a pure red keeps that much of its red
      final kept = Duotone.filterMatrix(dark, light, keep: 0.35);
      final red = [for (var r = 0; r < 3; r++) kept[r * 5] * 255 + kept[r * 5 + 4]];
      final inked = apply([255, 0, 0]);
      expect(red[0], closeTo(inked[0] * 0.65 + 255 * 0.35, 0.01));
      expect(red[1], closeTo(inked[1] * 0.65, 0.01));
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
        expect(find.byKey(const ValueKey('pick-forgotten')), findsOneWidget);
        expect(find.byKey(const ValueKey('pick-new')), findsOneWidget);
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

    testWidgets('a quick pick that is held opens its menu, and does not play', (tester) async {
      final backend = await openHome(tester, prepare: heardSongs);
      final before = backend.calls.length;
      await tester.longPress(find.text('A Quick Pick'));
      await tester.pumpAndSettle();
      expect(find.text(S.playNext), findsOneWidget);
      expect(find.text(S.notInterested), findsOneWidget);
      expect(backend.calls.skip(before).where((c) => c.startsWith('play')), isEmpty);
    });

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
      // Back to the top without a pull past it, which would load the page again
      tester.state<ScrollableState>(_scrollable).position.jumpTo(0);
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
