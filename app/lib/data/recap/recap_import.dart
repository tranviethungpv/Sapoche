import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show ChangeNotifier, kIsWeb;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../app_log.dart';
import '../song_key.dart';

/// A song heard in a year of the imported listening: by name only, there is no video behind it (so it cannot be played).
class ImportedSong {
  const ImportedSong({required this.artist, required this.title, required this.plays});

  final String artist;
  final String title;
  final int plays;
}

class ImportedArtist {
  const ImportedArtist({required this.name, required this.plays});

  final String name;
  final int plays;
}

/// One year of the listening brought in from another service: how many plays, in which months, and the songs and artists heard most.
class ImportedYear {
  const ImportedYear({required this.year, required this.plays, required this.byMonth, required this.songs, required this.artists});

  final int year;
  final int plays;

  /// The plays of each month, January first (12 numbers).
  final List<int> byMonth;

  /// The most played first; at most [RecapImporter.keepSongs] and [RecapImporter.keepArtists].
  final List<ImportedSong> songs;
  final List<ImportedArtist> artists;

  /// The time this is taken to come to: a play counts as [RecapImporter.playMs], as a listen from before the time was counted does.
  int get estimatedMs => plays * RecapImporter.playMs;

  Map<String, Object?> toJson() => {
    'y': year,
    'p': plays,
    'm': byMonth,
    's': [for (final s in songs) [s.artist, s.title, s.plays]],
    'a': [for (final a in artists) [a.name, a.plays]],
  };

  factory ImportedYear.fromJson(Map<String, Object?> j) => ImportedYear(
    year: (j['y']! as num).toInt(),
    plays: (j['p']! as num).toInt(),
    byMonth: [for (final v in j['m']! as List<Object?>) (v! as num).toInt()],
    songs: [
      for (final s in j['s']! as List<Object?>) _song(s! as List<Object?>),
    ],
    artists: [
      for (final a in j['a']! as List<Object?>) _artist(a! as List<Object?>),
    ],
  );
}

ImportedSong _song(List<Object?> s) => ImportedSong(artist: s[0]! as String, title: s[1]! as String, plays: (s[2]! as num).toInt());

ImportedArtist _artist(List<Object?> a) => ImportedArtist(name: a[0]! as String, plays: (a[1]! as num).toInt());

/// The listening brought in from another service, by year, as it was when it was brought in.
class ImportedHistory {
  const ImportedHistory({this.years = const [], this.day = 0});

  /// The latest year first.
  final List<ImportedYear> years;

  /// When it was brought in, in days since 1970-01-01.
  final int day;

  bool get isEmpty => years.isEmpty;
  int get plays => years.fold(0, (a, y) => a + y.plays);

  ImportedYear? of(int year) => years.where((y) => y.year == year).firstOrNull;

  String toJsonText() => jsonEncode({'d': day, 'y': [for (final y in years) y.toJson()]});

  static ImportedHistory fromJsonText(String text) {
    final j = jsonDecode(text) as Map<String, Object?>;
    return ImportedHistory(day: (j['d']! as num).toInt(), years: [for (final y in j['y']! as List<Object?>) ImportedYear.fromJson(y! as Map<String, Object?>)]);
  }
}

/// A play as the service tells it: when (ms since 1970), by whom, which song.
class ListenRow {
  const ListenRow(this.at, this.artist, this.title);

  final int at;
  final String artist;
  final String title;
}

/// What a page of ListenBrainz said.
class ListenPage {
  const ListenPage(this.rows);

  /// The newest first, as the service gives them; empty when there are no more.
  final List<ListenRow> rows;
}

/// Why the listening could not be brought in.
enum ImportFailure { notFound, offline, tooOften, server }

class ImportException implements Exception {
  const ImportException(this.failure, [this.detail]);

  final ImportFailure failure;
  final String? detail;

  @override
  String toString() => 'ImportException(${failure.name}${detail == null ? '' : ', $detail'})';
}

/// Reads the public listens of a ListenBrainz user (api.listenbrainz.org), a page at a time, back from now. Only the name of the
/// user goes out, from this device; nothing of Sapoche's server is involved.
class ListenBrainzReader {
  ListenBrainzReader({required this.userAgent, http.Client? client, Future<void> Function(Duration)? wait, this.host = 'api.listenbrainz.org'})
    : _client = client ?? http.Client(),
      _wait = wait ?? Future<void>.delayed;

  final String userAgent;
  final String host;
  final http.Client _client;
  final Future<void> Function(Duration) _wait;

  /// How many listens a page asks for (the most the service gives), how many times a "too often" is waited out, and the longest wait.
  static const pageSize = 1000;
  static const retries = 5;
  static const longestWait = Duration(seconds: 30);

  /// The listens of [user] older than [before] (ms since 1970; the newest there are when null).
  Future<ListenPage> page(String user, {int? before}) async {
    // The name is one segment of the path, whatever is in it
    final uri = Uri(scheme: 'https', host: host, pathSegments: ['1', 'user', user, 'listens'], queryParameters: {'count': '$pageSize', if (before != null) 'max_ts': '${before ~/ 1000}'});
    for (var attempt = 0; ; attempt++) {
      http.Response response;
      try {
        response = await _client.get(uri, headers: {if (!kIsWeb) 'User-Agent': userAgent, 'Accept': 'application/json'}).timeout(const Duration(seconds: 30));
      } on TimeoutException {
        throw const ImportException(ImportFailure.offline, 'timed out');
      } on Object catch (e) {
        throw ImportException(ImportFailure.offline, e.runtimeType.toString());
      }
      if (response.statusCode == 429 && attempt < retries) {
        final seconds = int.tryParse(response.headers['retry-after'] ?? response.headers['x-ratelimit-reset-in'] ?? '') ?? 5;
        await _wait(Duration(seconds: seconds.clamp(1, longestWait.inSeconds)));
        continue;
      }
      if (response.statusCode == 404) throw const ImportException(ImportFailure.notFound);
      if (response.statusCode == 429) throw const ImportException(ImportFailure.tooOften);
      if (response.statusCode != 200) throw ImportException(ImportFailure.server, 'status ${response.statusCode}');
      return ListenPage(parse(response.bodyBytes));
    }
  }

  /// The plays of an answer; what is not a play (no time, no artist, no song) is left out.
  static List<ListenRow> parse(List<int> body) {
    Object? json;
    try {
      json = jsonDecode(utf8.decode(body));
    } on FormatException {
      throw const ImportException(ImportFailure.server, 'answer is not JSON');
    }
    final payload = json is Map<String, Object?> ? json['payload'] : null;
    final listens = payload is Map<String, Object?> ? payload['listens'] : null;
    if (listens is! List<Object?>) throw const ImportException(ImportFailure.server, 'no listens in the answer');
    final out = <ListenRow>[];
    for (final l in listens) {
      if (l is! Map<String, Object?>) continue;
      final at = l['listened_at'];
      final meta = l['track_metadata'];
      if (at is! num || meta is! Map<String, Object?>) continue;
      final artist = meta['artist_name'];
      final title = meta['track_name'];
      if (artist is! String || title is! String || artist.trim().isEmpty || title.trim().isEmpty) continue;
      out.add(ListenRow(at.toInt() * 1000, artist.trim(), title.trim()));
    }
    return out;
  }
}

enum ImportPhase { idle, running, done, stopped, failed }

/// Brings the listening of a ListenBrainz user in, by year, for the Recap ("All time" and the years before Sapoche), keeps it on
/// this device (not synced) and tells those who listen how far it is. It aggregates as it reads, so that what it keeps is small:
/// by year, the plays, the plays of each month and the songs and artists heard most.
class RecapImporter extends ChangeNotifier {
  /// [history] is what it starts with, for a test or a picture: what was kept is read in its place when it is null.
  RecapImporter({required this.reader, DateTime Function()? now, ImportedHistory? history})
    : _now = now ?? DateTime.now,
      _history = history ?? const ImportedHistory(),
      _loaded = history != null;

  static const _key = 'recapImported';

  /// How many songs and artists of a year are kept, and how many pages are read at most (a safety, not a limit anyone meets).
  static const keepSongs = 200;
  static const keepArtists = 100;
  static const maxPages = 2000;

  /// A play counts as this much time, when the service does not say (as a listen from before the time was counted does).
  static const playMs = 3 * 60000;

  final ListenBrainzReader reader;
  final DateTime Function() _now;

  ImportPhase _phase = ImportPhase.idle;
  ImportFailure? _failure;
  ImportedHistory _history;
  bool _loaded;
  int _fetched = 0;
  int? _reachedYear;
  int _run = 0;
  bool _disposed = false;

  ImportPhase get phase => _phase;
  ImportFailure? get failure => _failure;

  /// What was brought in last time, or nothing.
  ImportedHistory get history => _history;

  /// How many plays were read so far in this run, and the year the reading has come to.
  int get fetched => _fetched;
  int? get reachedYear => _reachedYear;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final text = (await SharedPreferences.getInstance()).getString(_key);
      if (text != null) _history = ImportedHistory.fromJsonText(text);
    } on Object catch (e) {
      _history = const ImportedHistory();
      AppLog.w('recap', 'could not read the imported listening: ${AppLog.describe(e)}');
    }
    _notify();
  }

  /// Reads all the listens of [user], and keeps them when it is done (the person's stop, or a failure, keeps what was there
  /// before). Returns when it is over.
  Future<void> start(String user) async {
    await load();
    final name = user.trim();
    if (name.isEmpty || _phase == ImportPhase.running) return;
    final run = ++_run;
    _phase = ImportPhase.running;
    _failure = null;
    _fetched = 0;
    _reachedYear = null;
    _notify();
    AppLog.k('recap', 'import started from listenbrainz');
    final watch = Stopwatch()..start();
    final years = <int, _Year>{};
    int? before;
    // The plays of the second the last page ended in: the next page starts in that second too, so that none is lost between
    // pages, and these are the ones it gives twice
    var boundary = <String>{};
    var pages = 0;
    try {
      while (pages < maxPages) {
        if (run != _run) return;
        final page = await reader.page(name, before: before);
        if (run != _run) return;
        pages++;
        final fresh = [for (final r in page.rows) if (!boundary.contains(_id(r))) r];
        // Nothing more, or nothing that was not read: the end
        if (fresh.isEmpty) break;
        for (final r in fresh) {
          final when = DateTime.fromMillisecondsSinceEpoch(r.at);
          years.putIfAbsent(when.year, _Year.new).add(when.month, r.artist, r.title);
        }
        _fetched += fresh.length;
        final oldest = page.rows.map((r) => r.at).reduce((a, b) => a < b ? a : b);
        _reachedYear = DateTime.fromMillisecondsSinceEpoch(oldest).year;
        if (pages % 10 == 1) AppLog.k('recap', 'import page $pages got ${fresh.length}');
        boundary = {for (final r in page.rows) if (r.at ~/ 1000 == oldest ~/ 1000) _id(r)};
        before = (oldest ~/ 1000 + 1) * 1000;
        _notify();
      }
    } on ImportException catch (e) {
      if (run != _run) return;
      _phase = ImportPhase.failed;
      _failure = e.failure;
      AppLog.w('recap', 'import stopped: ${e.failure.name}${e.detail == null ? '' : ' (${e.detail})'}');
      _notify();
      return;
    } on Object catch (e) {
      if (run != _run) return;
      _phase = ImportPhase.failed;
      _failure = ImportFailure.server;
      AppLog.w('recap', 'import stopped: ${AppLog.describe(e)}');
      _notify();
      return;
    }
    if (run != _run) return;
    if (_fetched == 0) {
      // A user with nothing public is not an import: what was brought in before stays
      _phase = ImportPhase.failed;
      _failure = ImportFailure.notFound;
      AppLog.w('recap', 'import stopped: no listens');
      _notify();
      return;
    }
    _history = ImportedHistory(
      day: _now().toUtc().millisecondsSinceEpoch ~/ 86400000,
      years: [for (final y in years.keys.toList()..sort((a, b) => b.compareTo(a))) years[y]!.toYear(y)],
    );
    await _save();
    _phase = ImportPhase.done;
    AppLog.k('recap', 'import done $_fetched listens in ${watch.elapsedMilliseconds}ms, years=${_history.years.length}');
    _notify();
  }

  /// Stops the reading that goes on; what was brought in before stays.
  void stop() {
    if (_phase != ImportPhase.running) return;
    _run++;
    _phase = ImportPhase.stopped;
    AppLog.w('recap', 'import stopped: by the person, after $_fetched listens');
    _notify();
  }

  /// Forgets what was brought in, and stops a reading that goes on.
  Future<void> clear() async {
    _run++;
    _history = const ImportedHistory();
    _phase = ImportPhase.idle;
    _failure = null;
    _fetched = 0;
    try {
      await (await SharedPreferences.getInstance()).remove(_key);
    } on Object catch (e) {
      AppLog.w('recap', 'could not forget the imported listening: ${AppLog.describe(e)}');
    }
    AppLog.k('recap', 'imported listening deleted');
    _notify();
  }

  Future<void> _save() async {
    try {
      await (await SharedPreferences.getInstance()).setString(_key, _history.toJsonText());
    } on Object catch (e) {
      AppLog.w('recap', 'could not keep the imported listening: ${AppLog.describe(e)}');
    }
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

String _id(ListenRow r) => '${r.at}|${r.artist}|${r.title}';

/// The plays of one year while they are being counted: songs and artists by their plain names, shown as first written.
class _Year {
  int plays = 0;
  final byMonth = List.filled(12, 0);
  final _songs = <String, (String, String, int)>{};
  final _artists = <String, (String, int)>{};

  void add(int month, String artist, String title) {
    plays++;
    byMonth[month - 1]++;
    final songKey = '${plainName(artist)}|${plainName(title)}';
    final song = _songs[songKey];
    _songs[songKey] = (song?.$1 ?? artist, song?.$2 ?? title, (song?.$3 ?? 0) + 1);
    // The first artist of a credit, as a listener thinks of it ("A, B" is A's)
    final first = artistCredits(artist).firstOrNull;
    final artistKey = first?.key ?? plainName(artist);
    final seen = _artists[artistKey];
    _artists[artistKey] = (seen?.$1 ?? first?.name ?? artist, (seen?.$2 ?? 0) + 1);
  }

  ImportedYear toYear(int year) {
    final songs = _songs.entries.toList()
      ..sort((a, b) => a.value.$3 != b.value.$3 ? b.value.$3.compareTo(a.value.$3) : a.key.compareTo(b.key));
    final artists = _artists.entries.toList()
      ..sort((a, b) => a.value.$2 != b.value.$2 ? b.value.$2.compareTo(a.value.$2) : a.key.compareTo(b.key));
    return ImportedYear(
      year: year,
      plays: plays,
      byMonth: byMonth,
      songs: [for (final e in songs.take(RecapImporter.keepSongs)) ImportedSong(artist: e.value.$1, title: e.value.$2, plays: e.value.$3)],
      artists: [for (final e in artists.take(RecapImporter.keepArtists)) ImportedArtist(name: e.value.$1, plays: e.value.$2)],
    );
  }
}
