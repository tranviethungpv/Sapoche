import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;

import '../app_log.dart';
import '../song_key.dart';

/// What MusicBrainz says of an artist: the genres (the curated ones, the most voted first) and the country. [matched] is false
/// when it knows nobody of that name for certain; the answer is kept all the same, so that it is not asked again at once.
class ArtistInfo {
  const ArtistInfo({
    this.genres = const [],
    this.country,
    this.matched = false,
    required this.day,
  });

  final List<String> genres;

  /// The ISO 3166-1 code of the country (`VN`), or null.
  final String? country;
  final bool matched;

  /// The day it was asked, in days since 1970-01-01.
  final int day;
}

/// MusicBrainz did not answer, or answered with something that is no answer: the ask is not kept and is made again later.
class MusicBrainzException implements Exception {
  const MusicBrainzException(this.reason);

  final String reason;

  @override
  String toString() => reason;
}

/// Asks MusicBrainz (musicbrainz.org, open data) for the genres and the country of an artist, by the name. Only the name goes
/// out, from this device. It asks no faster than the rules of the service allow (one a second, on one address) and waits when
/// it says it is busy.
///
/// An artist is taken only when the name is the same (in plain letters, the aliases too) and it is certain which one: two
/// artists of the one name where neither is clearly the better known are not guessed between.
class MusicBrainz {
  MusicBrainz({
    required this.userAgent,
    http.Client? client,
    this.gap = const Duration(milliseconds: 1100),
    Future<void> Function(Duration)? wait,
    DateTime Function()? now,
    this.host = 'musicbrainz.org',
  }) : _client = client ?? http.Client(),
       _wait = wait ?? Future<void>.delayed,
       _now = now ?? DateTime.now;

  /// `Sapoche/<version> (<the public page of the project>)`, as the service asks of every program.
  final String userAgent;
  final Duration gap;
  final String host;
  final http.Client _client;
  final Future<void> Function(Duration) _wait;
  final DateTime Function() _now;

  /// How many times a busy answer is waited out before giving up, and the longest wait for one.
  static const retries = 2;
  static const longestWait = Duration(seconds: 10);

  /// A name must be this much the better known of two to be taken; the score of the search must be at least [minScore].
  static const minScore = 90;
  static const clearlyBetter = 3;

  DateTime? _lastAt;
  DateTime? _toldBusyAt;
  Future<void> _turn = Future.value();

  /// What is known of the artist [name]. An artist nobody knows for certain is an [ArtistInfo] with `matched` false, not an
  /// error. Throws [MusicBrainzException] when the service cannot be asked.
  Future<ArtistInfo> artist(String name) async {
    final day = _now().toUtc().millisecondsSinceEpoch ~/ 86400000;
    final found = await _json('/ws/2/artist/', {
      'query': 'artist:"${name.replaceAll(RegExp(r'["\\]'), ' ')}"',
      'fmt': 'json',
      'limit': '5',
    });
    final pick = choose(found, name);
    if (pick == null) return ArtistInfo(day: day);
    final id = _text(pick['id']);
    final country = _text(pick['country']);
    // XW is "worldwide", XE "Europe", XU "unknown": not countries
    final iso = country != null && RegExp(r'^[A-WYZ][A-Z]$').hasMatch(country)
        ? country
        : null;
    if (id == null) return ArtistInfo(country: iso, matched: true, day: day);
    final detail = await _json('/ws/2/artist/$id', {
      'inc': 'genres',
      'fmt': 'json',
    });
    return ArtistInfo(
      genres: genresOf(detail),
      country: iso,
      matched: true,
      day: day,
    );
  }

  /// The artist of a search answer that [name] is, or null when none is, or two are and none is clearly the one.
  static Map<String, Object?>? choose(
    Map<String, Object?> answer,
    String name,
  ) {
    final want = plainName(name);
    if (want.isEmpty) return null;
    final fits = <Map<String, Object?>>[];
    for (final a in _list(answer['artists'])) {
      if (a is! Map<String, Object?>) continue;
      final score = _int(a['score']);
      if (score < minScore) continue;
      final names = <String>[
        _text(a['name']) ?? '',
        for (final alias in _list(a['aliases']))
          if (alias is Map<String, Object?> && alias['type'] != 'Search hint')
            _text(alias['name']) ?? '',
      ];
      if (names.any((n) => plainName(n) == want)) fits.add(a);
    }
    if (fits.isEmpty) return null;
    if (fits.length == 1) return fits.first;
    // Several of the name: the one with a far larger following of votes is the one that is meant
    int votes(Map<String, Object?> a) => [
      for (final t in _list(a['tags']))
        if (t is Map<String, Object?>) _int(t['count']),
    ].fold(0, (x, y) => x + y);
    fits.sort((a, b) => votes(b).compareTo(votes(a)));
    final first = votes(fits[0]);
    final second = votes(fits[1]);
    return first > 0 && first >= second * clearlyBetter ? fits.first : null;
  }

  /// Up to three genres of a lookup answer, the most voted first, none that nobody voted for.
  static List<String> genresOf(Map<String, Object?> detail) {
    final all = <(String, int)>[
      for (final g in _list(detail['genres']))
        if (g is Map<String, Object?> &&
            g['name'] is String &&
            _int(g['count']) > 0)
          (g['name']! as String, _int(g['count'])),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    final out = <String>[];
    for (final (name, _) in all) {
      final clean = name.trim().toLowerCase();
      if (clean.isEmpty || clean.length > 40 || out.contains(clean)) continue;
      out.add(clean);
      if (out.length == 3) break;
    }
    return out;
  }

  static List<Object?> _list(Object? v) => v is List<Object?> ? v : const [];
  static String? _text(Object? v) => v is String ? v : null;
  static int _int(Object? v) => v is num ? v.toInt() : 0;

  Future<Map<String, Object?>> _json(
    String path,
    Map<String, String> query,
  ) async {
    final uri = Uri.https(host, path, query);
    for (var attempt = 0; ; attempt++) {
      await _turnToAsk();
      http.Response response;
      try {
        response = await _client
            .get(
              uri,
              headers: {
                // A browser sets its own, and does not let a page change it
                if (!kIsWeb) 'User-Agent': userAgent,
                'Accept': 'application/json',
              },
            )
            .timeout(const Duration(seconds: 20));
      } on TimeoutException {
        throw const MusicBrainzException('timed out');
      } on Object catch (e) {
        throw MusicBrainzException('no answer (${e.runtimeType})');
      }
      if (response.statusCode == 200) {
        try {
          final body = jsonDecode(utf8.decode(response.bodyBytes));
          if (body is Map<String, Object?>) return body;
        } on FormatException {
          // Falls to the error below
        }
        throw const MusicBrainzException('answer is not JSON');
      }
      // Busy or asked too fast: the service says how long to wait
      if ((response.statusCode == 503 || response.statusCode == 429) &&
          attempt < retries) {
        final seconds =
            int.tryParse(response.headers['retry-after'] ?? '') ?? 2;
        final waitFor = Duration(
          seconds: seconds.clamp(1, longestWait.inSeconds),
        );
        // It says busy often when many ask at once: the diary hears of it once in a while, not at every wait
        final at = _now();
        if (_toldBusyAt == null || at.difference(_toldBusyAt!) >= const Duration(seconds: 30)) {
          _toldBusyAt = at;
          AppLog.w('recap', 'artist info rate limited, waiting ${waitFor.inMilliseconds}ms');
        }
        await _wait(waitFor);
        continue;
      }
      throw MusicBrainzException('status ${response.statusCode}');
    }
  }

  /// One ask at a time, [gap] apart.
  Future<void> _turnToAsk() {
    final mine = _turn.then((_) async {
      final last = _lastAt;
      if (last != null) {
        final left = gap - _now().difference(last);
        if (left > Duration.zero) await _wait(left);
      }
      _lastAt = _now();
    });
    _turn = mine.catchError((_) {});
    return mine;
  }
}
