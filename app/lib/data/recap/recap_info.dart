import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_log.dart';
import '../chat_extra.dart';
import '../music_models.dart';
import '../song_key.dart';
import 'musicbrainz.dart' show ArtistInfo;
import 'recap_report.dart';

/// What YouTube Music says of a song that the listening rows do not: the album it is on and the year it came out. [album] and
/// [albumId] are both null when it was asked and there is none (a video that is not a release); [year] is null when it says
/// none (four digits otherwise).
class SongInfo {
  const SongInfo({this.album, this.albumId, this.year, required this.day, this.yearAsked = true});

  final String? album;
  final String? albumId;
  final String? year;

  /// Whether the year was asked too. Answers kept by an older version were not: a song with an album is asked once more when
  /// its year is wanted.
  final bool yearAsked;

  /// The day it was asked, counted in days since 1970-01-01.
  final int day;

  bool get hasAlbum => albumId != null && (album ?? '').isNotEmpty;
}

/// An album, by the listening of the songs of it that are in the best-heard list.
class RecapAlbum {
  const RecapAlbum({required this.key, required this.name, required this.artist, required this.ms, required this.plays, required this.songs, this.thumb});

  /// What YouTube Music calls the album: the same on every device.
  final String key;
  final String name;

  /// The first artist of the song of it that was heard the longest.
  final String artist;
  final int ms;
  final int plays;

  /// How many of its songs are in the list.
  final int songs;

  /// The cover of the song of it that was heard the longest.
  final String? thumb;
}

/// A kind of music, by the listening of the artists that are of it.
class RecapGenre {
  const RecapGenre({required this.name, required this.ms, required this.artists});

  /// As MusicBrainz names it, in lower case.
  final String name;

  /// The time of the artists of it, each shared between their genres.
  final int ms;

  /// How many of the artists are of it.
  final int artists;
}

/// A country that artists are from, by the listening of them.
class RecapCountry {
  const RecapCountry({required this.code, required this.ms, required this.artists, required this.top});

  /// The ISO 3166-1 code (`VN`).
  final String code;
  final int ms;
  final int artists;

  /// The artist of it that was heard the longest.
  final String top;
}

/// What the Recap says that needs more than the rows: the albums, and the genres and countries of the artists (see [RecapInfo]).
class RecapExtras {
  const RecapExtras({
    this.albums = const [],
    this.albumCoverage = 0,
    this.genres = const [],
    this.genreCoverage = 0,
    this.countries = const [],
    this.countryCoverage = 0,
  });

  static const none = RecapExtras();

  /// The most heard first.
  final List<RecapAlbum> albums;

  /// The share of the best-heard songs' time that an album is known for, 0 to 1.
  final double albumCoverage;

  /// The most heard first.
  final List<RecapGenre> genres;

  /// The share of the best-heard artists' time that a genre is known for, 0 to 1.
  final double genreCoverage;
  final List<RecapCountry> countries;

  /// The share of the best-heard artists' time that a country is known for, 0 to 1.
  final double countryCoverage;

  /// Under these a list says nothing: one or two entries are not one, and a few songs or artists among many that are not known
  /// would be a guess.
  static const minAlbums = 3;
  static const albumBar = 0.4;
  static const minGenres = 3;
  static const genreBar = 0.5;
  static const minCountries = 2;
  static const countryBar = 0.5;

  bool get hasAlbums => albums.length >= minAlbums && albumCoverage >= albumBar;
  bool get hasGenres => genres.length >= minGenres && genreCoverage >= genreBar;

  /// The music passport: the countries the artists are from, when they are two at least.
  bool get hasPassport => countries.length >= minCountries && countryCoverage >= countryBar;

  /// The artists whose genres and countries are asked for: the best heard of [report].
  static List<ArtistToAsk> artistsOf(RecapReport report) => [for (final a in report.topArtists.take(RecapInfo.maxArtistAsks)) (key: a.key, name: a.name)];

  /// The albums of the best-heard songs of [report] and the genres and countries of its best-heard artists, from what [info] knows.
  static RecapExtras of(RecapReport report, RecapInfo info) {
    var all = 0;
    var known = 0;
    final byAlbum = <String, _Album>{};
    for (final song in report.topSongsByTime) {
      all += song.ms;
      final found = info.songs[song.track.videoId];
      if (found == null || !found.hasAlbum) continue;
      known += song.ms;
      byAlbum.putIfAbsent(found.albumId!, () => _Album(found.album!)).add(song);
    }
    final albums = [for (final e in byAlbum.entries) e.value.toAlbum(e.key)]
      ..sort((a, b) {
        if (a.ms != b.ms) return b.ms.compareTo(a.ms);
        if (a.plays != b.plays) return b.plays.compareTo(a.plays);
        return a.key.compareTo(b.key);
      });

    var artistMs = 0;
    var genreKnownMs = 0;
    var countryKnownMs = 0;
    final byGenre = <String, (int, int)>{};
    final byCountry = <String, (int, int, RecapArtist)>{};
    for (final artist in report.topArtists.take(RecapInfo.maxArtistAsks)) {
      artistMs += artist.ms;
      final found = info.artists[artist.key];
      if (found == null || !found.matched) continue;
      if (found.genres.isNotEmpty) {
        genreKnownMs += artist.ms;
        // The time is shared by the genres, what does not divide going to the first, so that the sum stays what was heard
        final n = found.genres.length;
        final part = artist.ms ~/ n;
        for (final (i, g) in found.genres.indexed) {
          final before = byGenre[g] ?? (0, 0);
          byGenre[g] = (before.$1 + (i == 0 ? artist.ms - part * (n - 1) : part), before.$2 + 1);
        }
      }
      final country = found.country;
      if (country != null) {
        countryKnownMs += artist.ms;
        final before = byCountry[country];
        // The artists come longest first, so the first of a country is the one that was heard the longest
        byCountry[country] = (((before?.$1 ?? 0) + artist.ms), (before?.$2 ?? 0) + 1, before?.$3 ?? artist);
      }
    }
    final genres = [for (final e in byGenre.entries) RecapGenre(name: e.key, ms: e.value.$1, artists: e.value.$2)]
      ..sort((a, b) => a.ms != b.ms ? b.ms.compareTo(a.ms) : a.name.compareTo(b.name));
    final countries = [for (final e in byCountry.entries) RecapCountry(code: e.key, ms: e.value.$1, artists: e.value.$2, top: e.value.$3.name)]
      ..sort((a, b) => a.ms != b.ms ? b.ms.compareTo(a.ms) : a.code.compareTo(b.code));
    return RecapExtras(
      albums: albums,
      albumCoverage: all <= 0 ? 0 : known / all,
      genres: genres,
      genreCoverage: artistMs <= 0 ? 0 : genreKnownMs / artistMs,
      countries: countries,
      countryCoverage: artistMs <= 0 ? 0 : countryKnownMs / artistMs,
    );
  }
}

class _Album {
  _Album(this.name);

  final String name;
  int ms = 0;
  int plays = 0;
  int songs = 0;
  RecapSong? best;

  void add(RecapSong song) {
    ms += song.ms;
    plays += song.plays;
    songs++;
    if (best == null || song.ms > best!.ms) best = song;
  }

  RecapAlbum toAlbum(String key) => RecapAlbum(
    key: key,
    name: name,
    artist: artistCredits(best!.track.artist).firstOrNull?.name ?? '',
    ms: ms,
    plays: plays,
    songs: songs,
    thumb: best!.track.thumb,
  );
}

/// Asks YouTube Music for one song, null when it says nothing of it.
typedef SongLookup = Future<MusicTrack?> Function(String videoId);

/// Asks for what is known of an artist by the name; throws when it cannot be asked.
typedef ArtistLookup = Future<ArtistInfo> Function(String name);

/// An artist to look up: [key] tells it from the others, [name] is what is asked.
typedef ArtistToAsk = ({String key, String name});

/// What is known of the songs and artists of the Recap beyond their rows, asked once and kept on this device (not synced: each
/// device asks for itself). It asks for a few at a time in the background and tells those who listen as the answers come in.
///
/// The songs are asked of YouTube Music (the album). The artists are asked of MusicBrainz (genres, country) only while
/// [genresOn] says the person lets it: the names of the top artists go out, nothing else.
class RecapInfo extends ChangeNotifier {
  RecapInfo({required this._songLookup, this._artistLookup, bool Function()? genresOn, DateTime Function()? now})
    : _genresOn = genresOn ?? (() => true),
      _now = now ?? DateTime.now;

  static const _songsKey = 'recapSongInfo';
  static const _artistsKey = 'recapArtistInfo';

  /// How many songs and artists are asked in one go, how many are kept, and when an answer is asked again (days): a song that
  /// had no album, an artist nobody was sure of, and an artist that was found.
  static const maxAsks = 100;

  /// How many more songs are asked for their year, those whose year the listening does not say.
  static const maxYearAsks = 100;
  static const maxArtistAsks = 50;
  static const maxKept = 1500;
  static const askAgainDays = 30;
  static const refreshArtistDays = 90;

  /// How many songs are asked at once, and how many failures in a row stop the run (no network, YouTube says no).
  static const parallel = 2;
  static const failuresStop = 5;

  final SongLookup _songLookup;
  final ArtistLookup? _artistLookup;
  final bool Function() _genresOn;
  final DateTime Function() _now;

  final Map<String, SongInfo> songs = {};

  /// The year of each song that YouTube Music gave one for, by the id of the song.
  Map<String, String> get years => {
    for (final e in songs.entries)
      if (e.value.year != null) e.key: e.value.year!,
  };

  /// By the key of the artist (see `artistCredits`).
  final Map<String, ArtistInfo> artists = {};
  Future<void>? _reading;
  bool _disposed = false;
  int _songRun = 0;
  int _artistRun = 0;

  /// How many songs and artists are still being asked, for the page to say so; 0 when nothing is.
  int get asking => _asking + _askingArtists;

  /// Whether songs are still being asked: the years of them are what the age of the music waits for.
  bool get askingSongs => _asking > 0;
  int _asking = 0;
  int _askingArtists = 0;

  /// Whether there is a way to ask MusicBrainz at all (not where the app has none, as in a test).
  bool get hasArtistLookup => _artistLookup != null;

  /// Whether the artists are asked of MusicBrainz now: it can be asked, and the person lets it.
  bool get artistsOn => _artistLookup != null && _genresOn();

  int get _today => _now().toUtc().millisecondsSinceEpoch ~/ 86400000;

  /// Reads what was kept; harmless to call again, and a second call waits for the first to be done.
  Future<void> load() => _reading ??= _read();

  Future<void> _read() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final songText = prefs.getString(_songsKey);
      if (songText != null) {
        final map = jsonDecode(songText) as Map<String, Object?>;
        for (final e in map.entries) {
          final v = e.value as List<Object?>;
          // Answers kept before the year was asked have three parts; the year is the fourth
          songs[e.key] = SongInfo(album: v[0] as String?, albumId: v[1] as String?, day: (v[2] as num).toInt(), year: v.length > 3 ? v[3] as String? : null, yearAsked: v.length > 3);
        }
      }
      final artistText = prefs.getString(_artistsKey);
      if (artistText != null) {
        final map = jsonDecode(artistText) as Map<String, Object?>;
        for (final e in map.entries) {
          final v = e.value as List<Object?>;
          artists[e.key] = ArtistInfo(genres: [for (final g in v[0] as List<Object?>) g as String], country: v[1] as String?, matched: v[2] == 1, day: (v[3] as num).toInt());
        }
      }
    } on Object catch (e) {
      songs.clear();
      artists.clear();
      AppLog.w('recap', 'could not read what was kept about the songs: ${AppLog.describe(e)}');
    }
  }

  /// Which of [videoIds] are still to be asked, at most [maxAsks], the earlier ones first, and then which of [yearOf] (the
  /// songs whose year the listening does not say), at most [maxYearAsks] more.
  List<String> missing(Iterable<String> videoIds, {Iterable<String> yearOf = const []}) {
    final out = <String>[];
    final wantYear = yearOf.toSet();
    for (final id in videoIds) {
      if (out.length >= maxAsks) break;
      if (!SongExtra.isVideoId(id) || out.contains(id)) continue;
      final known = songs[id];
      if (known != null && (known.hasAlbum || _today - known.day < askAgainDays) && !(wantYear.contains(id) && !known.yearAsked)) continue;
      out.add(id);
    }
    var yearAsks = 0;
    for (final id in wantYear) {
      if (yearAsks >= maxYearAsks) break;
      if (!SongExtra.isVideoId(id) || out.contains(id)) continue;
      final known = songs[id];
      if (known != null && known.yearAsked && _today - known.day < askAgainDays) continue;
      out.add(id);
      yearAsks++;
    }
    return out;
  }

  /// Which of [wanted] are still to be asked, at most [maxArtistAsks], the earlier ones first.
  List<ArtistToAsk> missingArtists(Iterable<ArtistToAsk> wanted) {
    final out = <ArtistToAsk>[];
    for (final a in wanted) {
      if (out.length >= maxArtistAsks) break;
      if (a.key.isEmpty || a.name.trim().isEmpty || out.any((o) => o.key == a.key)) continue;
      final known = artists[a.key];
      if (known != null && _today - known.day < (known.matched ? refreshArtistDays : askAgainDays)) continue;
      out.add(a);
    }
    return out;
  }

  /// Asks for the songs of [videoIds] that are not known yet. Asking again while a run goes on starts a new one in its place.
  Future<void> fill(Iterable<String> videoIds, {Iterable<String> yearOf = const []}) async {
    await load();
    final todo = missing(videoIds, yearOf: yearOf);
    final run = ++_songRun;
    if (todo.isEmpty) {
      _asking = 0;
      return;
    }
    final watch = Stopwatch()..start();
    _asking = todo.length;
    _notify();
    var found = 0;
    var yearsFound = 0;
    final asked = await _ask<String>(
      todo: todo,
      parallelAsks: parallel,
      current: () => run == _songRun,
      one: (id) async {
        final song = await _songLookup(id);
        if (run != _songRun || _disposed) return;
        final info = SongInfo(album: song?.album, albumId: song?.albumId, year: _yearOf(song?.year), day: _today);
        songs[id] = info;
        if (info.hasAlbum) found++;
        if (info.year != null) yearsFound++;
      },
      left: (n) => _asking = n,
      what: 'song info',
    );
    if (run != _songRun || _disposed) return;
    _asking = 0;
    if (asked > 0) {
      await _save();
      AppLog.k('recap', 'song info asked=$asked found=$found years=$yearsFound in ${watch.elapsedMilliseconds}ms');
    }
    _notify();
  }

  /// Asks MusicBrainz for the artists of [wanted] that are not known yet, one at a time (the service allows no more), when
  /// the person lets it.
  Future<void> fillArtists(Iterable<ArtistToAsk> wanted) async {
    await load();
    final lookup = _artistLookup;
    if (lookup == null || !_genresOn()) return;
    final todo = missingArtists(wanted);
    final run = ++_artistRun;
    if (todo.isEmpty) {
      _askingArtists = 0;
      return;
    }
    final watch = Stopwatch()..start();
    _askingArtists = todo.length;
    _notify();
    var matched = 0;
    final byKey = {for (final a in todo) a.key: a};
    final asked = await _ask<String>(
      todo: [for (final a in todo) a.key],
      parallelAsks: 1,
      // The person may turn it off while it goes on
      current: () => run == _artistRun && _genresOn(),
      one: (key) async {
        final info = await lookup(byKey[key]!.name);
        if (run != _artistRun || _disposed) return;
        // The day is the one this side counts by, whatever the one that asked put
        artists[key] = ArtistInfo(genres: info.genres, country: info.country, matched: info.matched, day: _today);
        if (info.matched) matched++;
      },
      left: (n) => _askingArtists = n,
      what: 'artist info',
    );
    if (run != _artistRun || _disposed) return;
    _askingArtists = 0;
    if (asked > 0) {
      await _save();
      AppLog.k('recap', 'artist info fetched $asked/${todo.length}, matched $matched in ${watch.elapsedMilliseconds}ms');
    }
    _notify();
  }

  /// Runs [one] for each of [todo], [parallelAsks] at a time, while [current]; five failures in a row stop it. Returns how
  /// many were answered.
  Future<int> _ask<T>({
    required List<String> todo,
    required int parallelAsks,
    required bool Function() current,
    required Future<void> Function(String id) one,
    required void Function(int left) left,
    required String what,
  }) async {
    var asked = 0;
    var failures = 0;
    var next = 0;
    Future<void> worker() async {
      while (current() && !_disposed && failures < failuresStop) {
        if (next >= todo.length) return;
        final id = todo[next++];
        try {
          await one(id);
          if (!current() || _disposed) return;
          failures = 0;
          asked++;
        } on Object catch (e) {
          failures++;
          if (failures == failuresStop) AppLog.w('recap', '$what stopped after $failuresStop failures in a row: ${AppLog.describe(e)}');
        }
        left(todo.length - asked);
        if (asked % 5 == 0) _notify();
      }
    }

    await Future.wait([for (var i = 0; i < parallelAsks; i++) worker()]);
    return asked;
  }

  /// The year as four digits, or null when YouTube Music said none or something else.
  static String? _yearOf(String? text) => text != null && RegExp(r'^\d{4}$').hasMatch(text) ? text : null;

  Future<void> _save() async {
    try {
      // The oldest answers go first, so that a person who listens to new songs does not keep asking about old ones
      if (songs.length > maxKept) {
        final old = songs.entries.toList()..sort((a, b) => a.value.day.compareTo(b.value.day));
        for (final e in old.take(songs.length - maxKept)) {
          songs.remove(e.key);
        }
      }
      if (artists.length > maxKept) {
        final old = artists.entries.toList()..sort((a, b) => a.value.day.compareTo(b.value.day));
        for (final e in old.take(artists.length - maxKept)) {
          artists.remove(e.key);
        }
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_songsKey, jsonEncode({for (final e in songs.entries) e.key: [e.value.album, e.value.albumId, e.value.day, e.value.year]}));
      await prefs.setString(
        _artistsKey,
        jsonEncode({for (final e in artists.entries) e.key: [e.value.genres, e.value.country, e.value.matched ? 1 : 0, e.value.day]}),
      );
    } on Object catch (e) {
      AppLog.w('recap', 'could not keep what was found about the songs: ${AppLog.describe(e)}');
    }
  }

  /// Forgets everything that was kept, and stops a run that is going.
  Future<void> clear() async {
    _songRun++;
    _artistRun++;
    songs.clear();
    artists.clear();
    _asking = 0;
    _askingArtists = 0;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_songsKey);
      await prefs.remove(_artistsKey);
    } on Object catch (e) {
      AppLog.w('recap', 'could not forget what was found about the songs: ${AppLog.describe(e)}');
    }
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
