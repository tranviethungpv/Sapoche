import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_log.dart';
import '../models.dart';
import '../music_models.dart';
import 'spotify_client.dart';
import 'track_matcher.dart';

enum ImportPhase { idle, reading, matching, review, saving, done, failed }

/// Manages a Spotify-to-YouTube Music playlist import session (B1–B3): runs sequentially in the background even if
/// the sheet is closed, caches matched `spotify:track:<id>` entries for 30 days, and lets the user review uncertain hits.
class PlaylistImportController extends ChangeNotifier {
  PlaylistImportController({
    required this.spotify,
    required this.search,
    required this.createPlaylist,
    this.seedTaste,
    this.gap = const Duration(milliseconds: 900),
    Future<void> Function(Duration)? wait,
    DateTime Function()? now,
  }) : _wait = wait ?? Future<void>.delayed,
       _now = now ?? DateTime.now;

  final SpotifyClient spotify;
  final MusicSearchFn search;
  final Future<int?> Function(String name, List<Track> tracks) createPlaylist;
  /// Optional B5 callback: seeds up to 30 imported tracks as `TasteMarks.starter`.
  final Future<void> Function(List<Track> tracks)? seedTaste;
  final Duration gap;
  final Future<void> Function(Duration) _wait;
  final DateTime Function() _now;

  static const _cacheKey = 'spotify_match_cache_v1';
  static const _cacheTtlMs = 30 * 24 * 60 * 60 * 1000;

  ImportPhase _phase = ImportPhase.idle;
  String _title = '';
  int _totalInSource = 0;
  int _moreUnreadable = 0;
  int _processed = 0;
  int _totalToMatch = 0;
  String? _error;
  int? _savedPlaylistId;
  List<ImportMatchResult> _results = const [];
  var _runToken = 0;

  ImportPhase get phase => _phase;
  String get title => _title;
  int get totalInSource => _totalInSource;
  int get moreUnreadable => _moreUnreadable;
  int get processed => _processed;
  int get totalToMatch => _totalToMatch;
  String? get error => _error;
  int? get savedPlaylistId => _savedPlaylistId;
  List<ImportMatchResult> get results => _results;

  int get sureCount => _results.where((r) => r.status == MatchStatus.sure && r.chosen != null).length;
  int get reviewCount => _results.where((r) => r.status == MatchStatus.review).length;
  int get missingCount => _results.where((r) => r.status == MatchStatus.missing && r.chosen == null).length;
  int get selectedCount => _results.where((r) => r.chosen != null).length;

  void reset() {
    _runToken++;
    _phase = ImportPhase.idle;
    _title = '';
    _totalInSource = 0;
    _moreUnreadable = 0;
    _processed = 0;
    _totalToMatch = 0;
    _error = null;
    _savedPlaylistId = null;
    _results = const [];
    notifyListeners();
  }

  /// Reads [link] from Spotify and sequentially matches its tracks against YouTube Music.
  Future<void> startSpotify(SpotifyLink link) async {
    final token = ++_runToken;
    _phase = ImportPhase.reading;
    _error = null;
    _savedPlaylistId = null;
    _results = const [];
    _processed = 0;
    _totalToMatch = 0;
    notifyListeners();

    final SpotifyCollection col;
    try {
      col = await spotify.read(link);
    } on Object catch (e) {
      if (token != _runToken) return;
      _phase = ImportPhase.failed;
      _error = e is SpotifyReadException ? e.reason : 'no data';
      notifyListeners();
      return;
    }
    if (token != _runToken) return;

    _title = col.title.isEmpty ? 'Spotify playlist' : col.title;
    _totalInSource = col.totalCount;
    _moreUnreadable = col.moreUnreadable;
    await _matchSeeds(token, col.tracks);
  }

  /// Matches an already-parsed list of tracks (e.g. from a CSV/JSON/TXT file in B4).
  Future<void> startTracks(String playlistName, List<ImportSeedTrack> tracks) async {
    final token = ++_runToken;
    _title = playlistName.trim().isEmpty ? 'Imported playlist' : playlistName.trim();
    _totalInSource = tracks.length;
    _moreUnreadable = 0;
    _error = null;
    _savedPlaylistId = null;
    _results = const [];
    _processed = 0;
    await _matchSeeds(token, tracks);
  }

  Future<void> _matchSeeds(int token, List<ImportSeedTrack> tracks) async {
    _totalToMatch = tracks.length;
    if (tracks.isEmpty) {
      _phase = ImportPhase.failed;
      _error = 'empty';
      notifyListeners();
      return;
    }

    _phase = ImportPhase.matching;
    notifyListeners();

    final sw = Stopwatch()..start();
    final cache = await _loadCache();
    final matched = <ImportMatchResult>[];
    var cacheDirty = false;

    for (var i = 0; i < tracks.length; i++) {
      if (token != _runToken) return;
      final seed = tracks[i];
      final cached = seed.uri != null ? cache[seed.uri!] : null;
      if (cached != null) {
        matched.add(
          ImportMatchResult(
            seed: seed,
            status: MatchStatus.sure,
            chosen: cached,
            candidates: [ScoredCandidate(track: cached, score: 1.0)],
            bestScore: 1.0,
          ),
        );
      } else {
        if (i > 0 && gap > Duration.zero) await _wait(gap);
        if (token != _runToken) return;
        final res = await TrackMatcher.matchOne(seed, search);
        matched.add(res);
        if (res.status == MatchStatus.sure && res.chosen != null && seed.uri != null) {
          cache[seed.uri!] = res.chosen!;
          cacheDirty = true;
        }
      }
      _processed = i + 1;
      _results = List.unmodifiable(matched);
      notifyListeners();
    }

    if (cacheDirty) await _saveCache(cache);
    sw.stop();
    if (token != _runToken) return;

    final sure = matched.where((r) => r.status == MatchStatus.sure).length;
    final review = matched.where((r) => r.status == MatchStatus.review).length;
    final missing = matched.where((r) => r.status == MatchStatus.missing).length;
    AppLog.k(
      'import',
      'import matched ${sure + review} of ${matched.length}: $sure sure, $review to check, $missing not found, ${sw.elapsedMilliseconds} ms',
    );
    _phase = ImportPhase.review;
    notifyListeners();
  }

  /// Replaces the chosen match for row [index] (or clears it when [track] is null).
  void pickCandidate(int index, MusicTrack? track) {
    if (index < 0 || index >= _results.length) return;
    final list = List<ImportMatchResult>.of(_results);
    final cur = list[index];
    list[index] = cur.copyWith(
      chosen: track,
      clearChosen: track == null,
      status: track != null ? MatchStatus.sure : MatchStatus.missing,
    );
    _results = List.unmodifiable(list);
    notifyListeners();
  }

  /// Saves all chosen tracks (preserving original order, deduplicating by videoId) into a new playlist.
  Future<int?> savePlaylist([String? customName]) async {
    if (_phase != ImportPhase.review) return null;
    final name = (customName ?? _title).trim();
    if (name.isEmpty) return null;
    final seen = <String>{};
    final tracks = <Track>[];
    for (final r in _results) {
      final t = r.chosen;
      if (t == null || !seen.add(t.videoId)) continue;
      tracks.add(
        Track(
          videoId: t.videoId,
          title: t.title,
          artist: t.artist,
          thumb: t.thumb,
          durMs: t.durMs,
          explicit: t.explicit,
          year: t.year,
        ),
      );
    }
    if (tracks.isEmpty) return null;

    _phase = ImportPhase.saving;
    notifyListeners();
    final id = await createPlaylist(name, tracks);
    if (id != null) {
      AppLog.k('import', 'import saved a playlist of ${tracks.length} songs');
      if (seedTaste != null && tracks.isNotEmpty) {
        final toSeed = tracks.take(30).toList();
        try {
          await seedTaste!(toSeed);
          AppLog.k('import', 'import seeded taste with ${toSeed.length} songs');
        } on Object {
          // Best-effort taste seeding
        }
      }
      _savedPlaylistId = id;
      _phase = ImportPhase.done;
    } else {
      _phase = ImportPhase.review;
    }
    notifyListeners();
    return id;
  }

  Future<Map<String, MusicTrack>> _loadCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey);
      if (raw == null || raw.isEmpty) return {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final cutoff = _now().millisecondsSinceEpoch - _cacheTtlMs;
      final out = <String, MusicTrack>{};
      for (final entry in decoded.entries) {
        final v = entry.value;
        if (v is! Map) continue;
        final at = (v['at'] as num?)?.toInt() ?? 0;
        if (at < cutoff) continue;
        final vid = v['videoId'] as String?;
        if (vid == null || vid.isEmpty) continue;
        out['${entry.key}'] = MusicTrack(
          videoId: vid,
          title: v['title'] as String? ?? '',
          artist: v['artist'] as String? ?? '',
          thumb: v['thumb'] as String?,
          durMs: (v['durMs'] as num?)?.toInt() ?? 0,
          isSong: true,
          explicit: v['explicit'] == true,
          year: v['year'] as String?,
        );
      }
      return out;
    } on Object {
      return {};
    }
  }

  Future<void> _saveCache(Map<String, MusicTrack> cache) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final nowMs = _now().millisecondsSinceEpoch;
      final map = <String, Object?>{};
      for (final entry in cache.entries) {
        final t = entry.value;
        map[entry.key] = {
          'at': nowMs,
          'videoId': t.videoId,
          'title': t.title,
          'artist': t.artist,
          if (t.thumb != null) 'thumb': t.thumb,
          'durMs': t.durMs,
          if (t.explicit) 'explicit': true,
          if (t.year != null) 'year': t.year,
        };
      }
      await prefs.setString(_cacheKey, jsonEncode(map));
    } on Object {
      // Cache persistence is best-effort
    }
  }
}
