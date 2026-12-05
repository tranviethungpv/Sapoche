import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/log_line.dart' show LogLevel;
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/music_models.dart';
import 'package:sapoche/data/recap/musicbrainz.dart';
import 'package:sapoche/data/recap/recap_engine.dart';
import 'package:sapoche/data/recap/recap_info.dart';
import 'package:sapoche/data/recap/recap_report.dart';
import 'package:sapoche/data/recap/recap_rows.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A video id of 11 characters, as YouTube makes them.
String _id(int n) => 'v${n.toString().padLeft(10, '0')}';

MusicTrack _song(String id, {String? album, String? albumId, String? year}) =>
    MusicTrack(videoId: id, title: 'Song $id', artist: 'Artist', durMs: 200000, album: album, albumId: albumId, year: year);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('asking', () {
    test('asks for the songs it does not know, once, and keeps the answers for the next time', () async {
      final asked = <String>[];
      final info = RecapInfo(
        songLookup: (id) async {
          asked.add(id);
          return _song(id, album: 'Album of $id', albumId: 'MPRE$id');
        },
      );
      await info.fill([_id(1), _id(2), _id(3)]);
      expect(asked.toSet(), {_id(1), _id(2), _id(3)});
      expect(info.songs[_id(2)]!.album, 'Album of ${_id(2)}');
      expect(info.songs[_id(2)]!.hasAlbum, isTrue);

      await info.fill([_id(1), _id(2), _id(3)]);
      expect(asked, hasLength(3), reason: 'known songs are not asked again');

      final later = RecapInfo(songLookup: (id) async => fail('asked $id again after a restart'));
      await later.fill([_id(1), _id(2)]);
      expect(later.songs[_id(1)]!.albumId, 'MPRE${_id(1)}');
    });

    test('a song with no album is asked again only after a month', () async {
      var day = DateTime.utc(2026, 12, 1);
      var asked = 0;
      final info = RecapInfo(
        songLookup: (id) async {
          asked++;
          return _song(id);
        },
        now: () => day,
      );
      await info.fill([_id(1)]);
      expect(info.songs[_id(1)]!.hasAlbum, isFalse);
      day = day.add(const Duration(days: 29));
      await info.fill([_id(1)]);
      expect(asked, 1);
      day = day.add(const Duration(days: 2));
      await info.fill([_id(1)]);
      expect(asked, 2);
    });

    test('a song of a file on the phone is not asked for, and no more than a hundred are asked in one go', () async {
      final asked = <String>[];
      final info = RecapInfo(
        songLookup: (id) async {
          asked.add(id);
          return null;
        },
      );
      expect(info.missing(['local:abc', 'not an id', _id(1)]), [_id(1)]);
      await info.fill([for (var i = 0; i < 250; i++) _id(i)]);
      expect(asked, hasLength(RecapInfo.maxAsks));
      // The next run goes on with the rest
      await info.fill([for (var i = 0; i < 250; i++) _id(i)]);
      expect(asked, hasLength(200));
    });

    test('a failure leaves nothing kept for the song, and five in a row stop the run', () async {
      final lines = <String>[];
      AppLog.attach((line, {String tag = '', LogLevel? level}) async => lines.add('$tag $line'));
      var asked = 0;
      final info = RecapInfo(
        songLookup: (id) async {
          asked++;
          throw StateError('no network');
        },
      );
      await info.fill([for (var i = 0; i < 30; i++) _id(i)]);
      expect(info.songs, isEmpty);
      expect(asked, lessThan(30));
      expect(asked, greaterThanOrEqualTo(RecapInfo.failuresStop));
      expect(lines.where((l) => l.contains('song info stopped')), hasLength(1));
      expect(lines.join('\n'), isNot(contains('Artist')));
    });

    test('one failure among answers does not stop it', () async {
      final info = RecapInfo(
        songLookup: (id) async {
          if (id == _id(2)) throw StateError('once');
          return _song(id, album: 'A', albumId: 'MPRE1');
        },
      );
      await info.fill([for (var i = 1; i <= 6; i++) _id(i)]);
      expect(info.songs.keys.toSet(), {_id(1), _id(3), _id(4), _id(5), _id(6)});
    });

    test('a new run replaces the one that goes on, and a run is told as it goes', () async {
      final gate = Completer<void>();
      final answered = <String>[];
      final info = RecapInfo(
        songLookup: (id) async {
          await gate.future;
          answered.add(id);
          return _song(id, album: 'A', albumId: 'MPRE1');
        },
      );
      var told = 0;
      info.addListener(() => told++);
      final first = info.fill([_id(1), _id(2), _id(3), _id(4)]);
      await Future<void>.delayed(Duration.zero);
      expect(info.asking, 4);
      final second = info.fill([_id(9)]);
      gate.complete();
      await Future.wait([first, second]);
      expect(info.songs.containsKey(_id(9)), isTrue);
      expect(info.asking, 0);
      expect(told, greaterThan(0));
    });

    test('the diary says how many were asked and found, and names no song or album', () async {
      final lines = <String>[];
      AppLog.attach((line, {String tag = '', LogLevel? level}) async => lines.add('$tag $line'));
      final info = RecapInfo(songLookup: (id) async => _song(id, album: 'Secret Album', albumId: 'MPRExyz'));
      await info.fill([_id(1), _id(2)]);
      final line = lines.singleWhere((l) => l.contains('song info asked'));
      expect(line, contains('asked=2 found=2'));
      expect(lines.join('\n'), isNot(contains('Secret')));
      expect(lines.join('\n'), isNot(contains('Song ')));
    });

    test('the oldest answers go when too many are kept, and clear forgets all of them, kept or not', () async {
      var day = DateTime.utc(2026, 1, 1);
      final info = RecapInfo(songLookup: (id) async => _song(id, album: 'A', albumId: 'MPRE1'), now: () => day);
      for (var i = 0; i < RecapInfo.maxKept + 20; i += RecapInfo.maxAsks) {
        day = day.add(const Duration(days: 1));
        await info.fill([for (var j = i; j < i + RecapInfo.maxAsks; j++) _id(j)]);
      }
      final again = RecapInfo(songLookup: (id) async => null);
      await again.load();
      expect(again.songs.length, lessThanOrEqualTo(RecapInfo.maxKept));
      expect(again.songs.containsKey(_id(0)), isFalse, reason: 'the first answers are the oldest');
      await again.clear();
      final empty = RecapInfo(songLookup: (id) async => null);
      await empty.load();
      expect(empty.songs, isEmpty);
    });

    test('what cannot be read is forgotten and noted, not thrown', () async {
      SharedPreferences.setMockInitialValues({'recapSongInfo': 'not json'});
      final lines = <String>[];
      AppLog.attach((line, {String tag = '', LogLevel? level}) async => lines.add('$tag $line'));
      final info = RecapInfo(songLookup: (id) async => null);
      await info.load();
      expect(info.songs, isEmpty);
      expect(lines.where((l) => l.contains('could not read what was kept')), hasLength(1));
    });
  });

  group('the years', () {
    test('the year of a song is kept with its answer, and only when it is four digits', () async {
      final info = RecapInfo(
        songLookup: (id) async => _song(id, album: 'A', albumId: 'MPRE1', year: id == _id(2) ? 'soon' : (id == _id(3) ? '99' : '1987')),
      );
      await info.fill([_id(1), _id(2), _id(3)]);
      expect(info.years, {_id(1): '1987'});
      final later = RecapInfo(songLookup: (id) async => fail('asked $id again after a restart'));
      await later.fill([_id(1)]);
      expect(later.years, {_id(1): '1987'}, reason: 'the year is there after a restart');
    });

    test('two calls to load at once both wait for what was kept', () async {
      final first = RecapInfo(songLookup: (id) async => _song(id, album: 'A', albumId: 'MPRE1', year: '1990'));
      await first.fill([_id(1), _id(2)]);
      final later = RecapInfo(songLookup: (id) async => fail('asked $id again'));
      final one = later.load();
      final two = later.load();
      await two;
      expect(later.years, hasLength(2), reason: 'the second call is not done before the first');
      await one;
      await later.fill([_id(1), _id(2)]);
    });

    test('the songs with no year are asked after the others, with a count of their own', () async {
      final asked = <String>[];
      final info = RecapInfo(songLookup: (id) async {
        asked.add(id);
        return _song(id, year: '2001');
      });
      final top = [for (var i = 0; i < 250; i++) _id(i)];
      final noYear = [for (var i = 1000; i < 1250; i++) _id(i)];
      await info.fill(top, yearOf: noYear);
      expect(asked, hasLength(RecapInfo.maxAsks + RecapInfo.maxYearAsks));
      expect(asked.take(RecapInfo.maxAsks), top.take(RecapInfo.maxAsks), reason: 'the best heard come first');
      expect(asked.skip(RecapInfo.maxAsks), noYear.take(RecapInfo.maxYearAsks));
      expect(info.years, hasLength(200));
      // The next run goes on with the rest of both
      await info.fill(top, yearOf: noYear);
      expect(asked, hasLength(2 * (RecapInfo.maxAsks + RecapInfo.maxYearAsks)));
    });

    test('a song asked for its year that has none is asked again only after a month', () async {
      var day = DateTime.utc(2026, 12, 1);
      var asked = 0;
      final info = RecapInfo(
        songLookup: (id) async {
          asked++;
          return _song(id, album: 'A', albumId: 'MPRE1');
        },
        now: () => day,
      );
      await info.fill([], yearOf: [_id(1)]);
      expect(asked, 1);
      expect(info.songs[_id(1)]!.yearAsked, isTrue);
      expect(info.years, isEmpty);
      day = day.add(const Duration(days: 29));
      await info.fill([], yearOf: [_id(1)]);
      expect(asked, 1);
      day = day.add(const Duration(days: 2));
      await info.fill([], yearOf: [_id(1)]);
      expect(asked, 2);
    });

    test('an answer kept before the year was asked is asked once more when its year is wanted, not otherwise', () async {
      SharedPreferences.setMockInitialValues({
        'recapSongInfo': '{"${_id(1)}":["A","MPRE1",${DateTime.now().toUtc().millisecondsSinceEpoch ~/ 86400000}]}',
      });
      final asked = <String>[];
      final info = RecapInfo(songLookup: (id) async {
        asked.add(id);
        return _song(id, album: 'A', albumId: 'MPRE1', year: '1999');
      });
      await info.fill([_id(1)]);
      expect(asked, isEmpty, reason: 'it has its album, and nobody wants its year');
      expect(info.songs[_id(1)]!.yearAsked, isFalse);
      await info.fill([_id(1)], yearOf: [_id(1)]);
      expect(asked, [_id(1)]);
      expect(info.years, {_id(1): '1999'});
      await info.fill([_id(1)], yearOf: [_id(1)]);
      expect(asked, [_id(1)], reason: 'and only once');
    });

    test('a song that is not a video id or is on the phone is not asked for its year', () {
      final info = RecapInfo(songLookup: (id) async => null);
      expect(info.missing([], yearOf: ['local:abc', 'not an id', _id(1)]), [_id(1)]);
    });

    test('the songs are said to be asked while it goes on, not after, and the years are there when it is over', () async {
      final gate = Completer<void>();
      final info = RecapInfo(songLookup: (id) async {
        await gate.future;
        return _song(id, year: '2005');
      });
      final states = <(bool, int)>[];
      info.addListener(() => states.add((info.askingSongs, info.years.length)));
      final run = info.fill([], yearOf: [_id(1), _id(2)]);
      await Future<void>.delayed(Duration.zero);
      expect(info.askingSongs, isTrue);
      gate.complete();
      await run;
      expect(info.askingSongs, isFalse);
      expect(states.last, (false, 2), reason: 'the last thing said is that it is over, with both years in');
    });

    test('the diary counts the years and names no song', () async {
      final lines = <String>[];
      AppLog.attach((line, {String tag = '', LogLevel? level}) async => lines.add('$tag $line'));
      final info = RecapInfo(songLookup: (id) async => _song(id, year: id == _id(1) ? '2001' : null));
      await info.fill([], yearOf: [_id(1), _id(2)]);
      final line = lines.singleWhere((l) => l.contains('song info asked'));
      expect(line, contains('asked=2'));
      expect(line, contains('years=1'));
      expect(lines.join('\n'), isNot(contains('Song ')));
    });

    test('clear forgets the years too', () async {
      final info = RecapInfo(songLookup: (id) async => _song(id, year: '2001'));
      await info.fill([], yearOf: [_id(1)]);
      await info.clear();
      expect(info.years, isEmpty);
      final later = RecapInfo(songLookup: (id) async => null);
      await later.load();
      expect(later.years, isEmpty);
    });
  });

  group('the artists', () {
    ArtistToAsk who(String key) => (key: key, name: 'Name of $key');
    ArtistInfo found(int day, {bool matched = true}) => ArtistInfo(genres: const ['rock'], country: 'GB', matched: matched, day: day);

    test('are asked of MusicBrainz one at a time, by the name, and kept for the next time', () async {
      final asked = <String>[];
      var inFlight = 0;
      var most = 0;
      final info = RecapInfo(
        songLookup: (id) async => null,
        artistLookup: (name) async {
          inFlight++;
          most = most < inFlight ? inFlight : most;
          await Future<void>.delayed(Duration.zero);
          inFlight--;
          asked.add(name);
          return const ArtistInfo(genres: ['indie pop', 'rock'], country: 'VN', matched: true, day: 1);
        },
      );
      await info.fillArtists([who('a'), who('b'), who('c')]);
      expect(asked, ['Name of a', 'Name of b', 'Name of c']);
      expect(most, 1, reason: 'the service allows one at a time');
      expect(info.artists['b']!.genres, ['indie pop', 'rock']);
      expect(info.artists['b']!.country, 'VN');

      final later = RecapInfo(songLookup: (id) async => null, artistLookup: (name) async => fail('asked $name again after a restart'));
      await later.fillArtists([who('a'), who('c')]);
      expect(later.artists['a']!.matched, isTrue);
      expect(later.artists['a']!.genres, ['indie pop', 'rock']);
    });

    test('are asked again after three months when they were found, and after one when nobody was sure', () async {
      var day = DateTime.utc(2026, 12, 1);
      var asked = 0;
      final info = RecapInfo(
        songLookup: (id) async => null,
        artistLookup: (name) async {
          asked++;
          return ArtistInfo(matched: name == 'Name of found', day: 0);
        },
        now: () => day,
      );
      await info.fillArtists([who('found'), who('nobody')]);
      expect(asked, 2);
      day = day.add(const Duration(days: 29));
      await info.fillArtists([who('found'), who('nobody')]);
      expect(asked, 2);
      day = day.add(const Duration(days: 2));
      await info.fillArtists([who('found'), who('nobody')]);
      expect(asked, 3, reason: 'the one nobody was sure of, after a month');
      day = day.add(const Duration(days: 60));
      await info.fillArtists([who('found'), who('nobody')]);
      expect(asked, 5, reason: 'a month on both were due: after three months the found one is asked again');
    });

    test('are not asked when the person does not allow it, nor when there is no way to ask, and a switch turned off stops a run', () async {
      var allowed = false;
      var asked = 0;
      final info = RecapInfo(songLookup: (id) async => null, artistLookup: (name) async { asked++; return found(1); }, genresOn: () => allowed);
      expect(info.artistsOn, isFalse);
      await info.fillArtists([who('a')]);
      expect(asked, 0);
      final none = RecapInfo(songLookup: (id) async => null);
      expect(none.artistsOn, isFalse);
      await none.fillArtists([who('a')]);
      expect(none.artists, isEmpty);

      allowed = true;
      expect(info.artistsOn, isTrue);
      final stopping = RecapInfo(
        songLookup: (id) async => null,
        artistLookup: (name) async {
          asked++;
          if (asked == 2) allowed = false;
          return found(1);
        },
        genresOn: () => allowed,
      );
      asked = 0;
      await stopping.fillArtists([who('a'), who('b'), who('c'), who('d')]);
      expect(asked, 2, reason: 'turned off during the second: nothing is asked after it');
    });

    test('an ask that fails leaves nothing, and five in a row stop the run, with the reason and no name in the diary', () async {
      final lines = <String>[];
      AppLog.attach((line, {String tag = '', LogLevel? level}) async => lines.add('$tag $line'));
      var asked = 0;
      final info = RecapInfo(songLookup: (id) async => null, artistLookup: (name) async { asked++; throw const MusicBrainzException('status 500'); });
      await info.fillArtists([for (var i = 0; i < 20; i++) who('k$i')]);
      expect(info.artists, isEmpty);
      expect(asked, RecapInfo.failuresStop);
      expect(lines.where((l) => l.contains('artist info stopped after 5 failures in a row: ')), hasLength(1));
      expect(lines.join('\n'), isNot(contains('Name of')));
    });

    test('the diary says how many were fetched and found, and names nobody', () async {
      final lines = <String>[];
      AppLog.attach((line, {String tag = '', LogLevel? level}) async => lines.add('$tag $line'));
      final info = RecapInfo(songLookup: (id) async => null, artistLookup: (name) async => ArtistInfo(matched: name.endsWith('a') || name.endsWith('b'), day: 1));
      await info.fillArtists([who('a'), who('b'), who('c')]);
      final line = lines.singleWhere((l) => l.contains('artist info fetched'));
      expect(line, contains('fetched 3/3, matched 2'));
      expect(lines.join('\n'), isNot(contains('Name of')));
    });

    test('no more than fifty are asked in one go, none twice, none without a name', () {
      final info = RecapInfo(songLookup: (id) async => null, artistLookup: (name) async => found(1));
      final todo = info.missingArtists([for (var i = 0; i < 80; i++) who('k$i'), who('k0'), (key: '', name: 'No key'), (key: 'blank', name: '  ')]);
      expect(todo, hasLength(RecapInfo.maxArtistAsks));
      expect(todo.map((a) => a.key).toSet(), hasLength(RecapInfo.maxArtistAsks));
      expect(info.missingArtists([(key: '', name: 'No key'), (key: 'blank', name: '  ')]), isEmpty);
    });

    test('clear forgets the songs and the artists, and stops a run that goes on', () async {
      final gate = Completer<void>();
      final info = RecapInfo(songLookup: (id) async => _song(id, album: 'A', albumId: 'MPRE1'), artistLookup: (name) async { await gate.future; return found(1); });
      await info.fill([_id(1)]);
      final run = info.fillArtists([who('a')]);
      await Future<void>.delayed(Duration.zero);
      await info.clear();
      gate.complete();
      await run;
      expect(info.songs, isEmpty);
      expect(info.artists, isEmpty, reason: 'an answer that comes after the clearing is not put back');
      final empty = RecapInfo(songLookup: (id) async => null);
      await empty.load();
      expect(empty.songs, isEmpty);
      expect(empty.artists, isEmpty);
    });
  });

  group('albums', () {
    // Twelve songs in four albums (3, 3, 3 and 2 songs) and one with none, heard for (13 - n) minutes each
    RecapReport report() {
      final tracks = [for (var i = 1; i <= 13; i++) Track(videoId: _id(i), title: 'Song $i', artist: 'Singer $i, Guest', durMs: 200000, thumb: 'cover$i')];
      final rows = RecapRows(
        days: [for (var i = 1; i <= 13; i++) RecapDay(day: '2026-12-01', videoId: _id(i), plays: 14 - i, ms: (14 - i) * 60000, roomMs: 0, firstAt: i)],
        tracks: {for (final t in tracks) t.videoId: t},
        exactSince: 1,
      );
      return RecapEngine.compute(rows, RecapRange.year(2026), thisYear: 2026, offsetOf: (_) => 0);
    }

    RecapInfo infoWith(Map<int, (String, String)> albums) {
      final info = RecapInfo(songLookup: (id) async => null);
      albums.forEach((n, a) => info.songs[_id(n)] = SongInfo(album: a.$1, albumId: a.$2, day: 1));
      return info;
    }

    test('are the songs that share an album put together, the longest heard first', () {
      final extras = RecapExtras.of(
        report(),
        infoWith({
          1: ('First', 'MPRE1'),
          4: ('First', 'MPRE1'),
          7: ('First', 'MPRE1'),
          2: ('Second', 'MPRE2'),
          3: ('Second', 'MPRE2'),
          9: ('Second', 'MPRE2'),
          5: ('Third', 'MPRE3'),
          6: ('Third', 'MPRE3'),
          10: ('Third', 'MPRE3'),
        }),
      );
      // Song n was heard for (14 - n) minutes: First 13 + 10 + 7 = 30, Second 12 + 11 + 5 = 28, Third 9 + 8 + 4 = 21
      expect([for (final a in extras.albums) (a.name, a.songs, a.ms ~/ 60000)], [('First', 3, 30), ('Second', 3, 28), ('Third', 3, 21)]);
      expect(extras.albums.first.artist, 'Singer 1', reason: 'the first artist of the song of it that was heard the longest');
      expect(extras.albums.first.thumb, 'cover1');
      expect(extras.albums.first.plays, 13 + 10 + 7);
      expect(extras.hasAlbums, isTrue);
    });

    test('are told only for three albums at least, and when enough of the time is known', () {
      // Two albums are not a list
      expect(RecapExtras.of(report(), infoWith({1: ('A', 'MPRE1'), 2: ('B', 'MPRE2'), 3: ('B', 'MPRE2')})).hasAlbums, isFalse);
      // Three albums, but of three songs of thirteen: 13 + 12 + 11 = 36 of 91 minutes is under four tenths
      final few = RecapExtras.of(report(), infoWith({1: ('A', 'MPRE1'), 2: ('B', 'MPRE2'), 3: ('C', 'MPRE3')}));
      expect(few.albums, hasLength(3));
      expect(few.albumCoverage, closeTo(36 / 91, 1e-9));
      expect(few.hasAlbums, isFalse);
      // Add the next three songs: 36 + 10 + 9 + 8 = 63 of 91
      final more = RecapExtras.of(report(), infoWith({1: ('A', 'MPRE1'), 2: ('B', 'MPRE2'), 3: ('C', 'MPRE3'), 4: ('C', 'MPRE3'), 5: ('C', 'MPRE3'), 6: ('C', 'MPRE3')}));
      expect(more.albumCoverage, closeTo((13 + 12 + 11 + 10 + 9 + 8) / 91, 1e-9));
      expect(more.hasAlbums, isTrue);
    });

    test('a song with no album, and an empty answer, are left out; an empty list says nothing', () {
      final info = RecapInfo(songLookup: (id) async => null);
      info.songs[_id(1)] = const SongInfo(day: 1);
      info.songs[_id(2)] = const SongInfo(album: '', albumId: 'MPRE2', day: 1);
      final extras = RecapExtras.of(report(), info);
      expect(extras.albums, isEmpty);
      expect(extras.hasAlbums, isFalse);
      expect(RecapExtras.of(RecapReport.empty(RecapRange.year(2026)), info).albumCoverage, 0);
    });
  });

  group('genres and countries', () {
    // Eight artists heard (9 - n) hours each: Artist 1 the longest
    RecapReport report() {
      final tracks = [for (var i = 1; i <= 8; i++) Track(videoId: _id(i), title: 'Song $i', artist: 'Artist $i', durMs: 200000)];
      final rows = RecapRows(
        days: [for (var i = 1; i <= 8; i++) RecapDay(day: '2026-12-01', videoId: _id(i), plays: 5, ms: (9 - i) * 3600000, roomMs: 0, firstAt: i)],
        tracks: {for (final t in tracks) t.videoId: t},
        exactSince: 1,
      );
      return RecapEngine.compute(rows, RecapRange.year(2026), thisYear: 2026, offsetOf: (_) => 0);
    }

    RecapInfo infoWith(Map<int, ArtistInfo> by) {
      final info = RecapInfo(songLookup: (id) async => null);
      by.forEach((n, a) => info.artists['artist $n'] = a);
      return info;
    }

    ArtistInfo artist(List<String> genres, String? country, {bool matched = true}) => ArtistInfo(genres: genres, country: country, matched: matched, day: 1);

    test('the time of an artist is shared between their genres, and the genres come longest first', () {
      final extras = RecapExtras.of(
        report(),
        infoWith({
          1: artist(['rock', 'indie'], 'GB'), // 8 h: 4 and 4
          2: artist(['rock'], 'GB'), // 7 h
          3: artist(['pop', 'rock', 'soul'], 'US'), // 6 h: 2 each
          4: artist(['pop'], 'VN'), // 5 h
        }),
      );
      expect([for (final g in extras.genres) (g.name, g.ms ~/ 3600000, g.artists)], [('rock', 13, 3), ('pop', 7, 2), ('indie', 4, 1), ('soul', 2, 1)]);
      expect(extras.genres.fold(0, (sum, g) => sum + g.ms), (8 + 7 + 6 + 5) * 3600000, reason: 'nothing is made or lost by the sharing');
      expect([for (final c in extras.countries) (c.code, c.ms ~/ 3600000, c.artists, c.top)], [('GB', 15, 2, 'Artist 1'), ('US', 6, 1, 'Artist 3'), ('VN', 5, 1, 'Artist 4')]);
    });

    test('an hour that does not divide goes to the first genre', () {
      final one = Track(videoId: _id(1), title: 'S', artist: 'Artist 1', durMs: 1);
      final rows = RecapRows(days: [RecapDay(day: '2026-12-01', videoId: _id(1), plays: 1, ms: 100, roomMs: 0, firstAt: 1)], tracks: {_id(1): one}, exactSince: 1);
      final r = RecapEngine.compute(rows, RecapRange.year(2026), thisYear: 2026, offsetOf: (_) => 0);
      final extras = RecapExtras.of(r, infoWith({1: artist(['a', 'b', 'c'], null)}));
      expect(extras.genres.map((g) => (g.name, g.ms)), [('a', 34), ('b', 33), ('c', 33)]);
    });

    test('an artist nobody was sure of, or with no genre, counts for the coverage and for nothing else', () {
      final extras = RecapExtras.of(
        report(),
        infoWith({1: artist(['rock'], 'GB'), 2: artist(const [], 'GB'), 3: artist(const ['pop'], 'VN', matched: false)}),
      );
      expect(extras.genres.map((g) => g.name), ['rock']);
      // 8 h of the 36 h of the eight
      expect(extras.genreCoverage, closeTo(8 / 36, 1e-9));
      expect(extras.countryCoverage, closeTo(15 / 36, 1e-9));
      expect(extras.countries.map((c) => c.code), ['GB']);
    });

    test('are told only from three genres and half of the time of the artists, and the passport from two countries', () {
      // All eight known, in three genres and two countries
      final all = infoWith({
        1: artist(['rock'], 'GB'),
        2: artist(['pop'], 'GB'),
        3: artist(['soul'], 'US'),
        for (var n = 4; n <= 8; n++) n: artist(['rock'], 'US'),
      });
      final extras = RecapExtras.of(report(), all);
      expect(extras.genreCoverage, 1);
      expect(extras.hasGenres, isTrue);
      expect(extras.hasPassport, isTrue);
      // Two genres are not a list
      expect(RecapExtras.of(report(), infoWith({for (var n = 1; n <= 8; n++) n: artist([n.isEven ? 'rock' : 'pop'], 'GB')})).hasGenres, isFalse);
      // One country is not a passport
      expect(RecapExtras.of(report(), infoWith({for (var n = 1; n <= 8; n++) n: artist(['g$n'], 'VN')})).hasPassport, isFalse);
      // Three genres, but of the artists that were heard the least: 2 + 1 + 0... of 36 hours
      final little = RecapExtras.of(report(), infoWith({6: artist(['a'], 'GB'), 7: artist(['b'], 'US'), 8: artist(['c'], 'FR')}));
      expect(little.genreCoverage, closeTo(6 / 36, 1e-9));
      expect(little.hasGenres, isFalse);
      expect(little.hasPassport, isFalse);
    });

    test('with nothing known, nothing is told', () {
      final extras = RecapExtras.of(report(), RecapInfo(songLookup: (id) async => null));
      expect(extras.hasGenres, isFalse);
      expect(extras.hasPassport, isFalse);
      expect(extras.genres, isEmpty);
      expect(RecapExtras.none.hasAlbums, isFalse);
    });

    test('the artists that are asked about are the fifty best heard, by the name as written', () {
      final asked = RecapExtras.artistsOf(report());
      expect(asked, hasLength(8));
      expect(asked.first, (key: 'artist 1', name: 'Artist 1'));
    });
  });
}
