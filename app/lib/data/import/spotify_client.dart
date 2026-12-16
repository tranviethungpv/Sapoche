import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;

import '../app_log.dart';

/// A parsed Spotify link (`open.spotify.com`, `spotify:...`, or a short `spotify.link` URL).
class SpotifyLink {
  const SpotifyLink({required this.type, required this.id, this.shortUrl});

  /// `playlist`, `album`, `track`, `artist`, or `short` (for `spotify.link/...`).
  final String type;
  final String id;
  final String? shortUrl;

  bool get needsResolve => shortUrl != null;

  static final _webUrl = RegExp(
    r'https?://open\.spotify\.com/(?:embed/)?(?:intl-[a-z0-9-]+/)?(playlist|album|track|artist)/([A-Za-z0-9]{22})\b',
    caseSensitive: false,
  );
  static final _uri = RegExp(
    r'spotify:(playlist|album|track|artist):([A-Za-z0-9]{22})\b',
    caseSensitive: false,
  );
  static final _short = RegExp(r'https?://spotify\.link/[A-Za-z0-9_-]+', caseSensitive: false);

  /// Parses a Spotify link anywhere in [text], or returns null when [text] is not a Spotify link.
  static SpotifyLink? parse(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;
    final web = _webUrl.firstMatch(trimmed);
    if (web != null) return SpotifyLink(type: web.group(1)!.toLowerCase(), id: web.group(2)!);
    final u = _uri.firstMatch(trimmed);
    if (u != null) return SpotifyLink(type: u.group(1)!.toLowerCase(), id: u.group(2)!);
    final s = _short.firstMatch(trimmed);
    if (s != null) return SpotifyLink(type: 'short', id: '', shortUrl: s.group(0)!);
    return null;
  }
}

/// Common input track for playlist import (from Spotify embed B1 or file import B4).
class ImportSeedTrack {
  const ImportSeedTrack({
    required this.title,
    required this.artists,
    this.altArtists = const [],
    this.album,
    this.durMs = 0,
    this.isrc,
    this.explicit = false,
    this.uri,
  });

  final String title;
  final List<String> artists;

  /// Alternative localized artist names (e.g. "周杰倫" beside "Jay Chou").
  final List<String> altArtists;
  final String? album;
  final int durMs;
  final String? isrc;
  final bool explicit;
  final String? uri;

  List<String> get allArtists => [
    ...artists,
    for (final a in altArtists) if (!artists.contains(a)) a,
  ];

  Map<String, Object?> toJson() => {
    'title': title,
    'artists': artists,
    if (altArtists.isNotEmpty) 'altArtists': altArtists,
    if (album != null) 'album': album,
    'durMs': durMs,
    if (isrc != null) 'isrc': isrc,
    if (explicit) 'explicit': true,
    if (uri != null) 'uri': uri,
  };

  factory ImportSeedTrack.fromJson(Map<String, Object?> j) => ImportSeedTrack(
    title: j['title'] as String? ?? '',
    artists: [for (final a in (j['artists'] as List? ?? const [])) '$a'],
    altArtists: [for (final a in (j['altArtists'] as List? ?? const [])) '$a'],
    album: j['album'] as String?,
    durMs: (j['durMs'] as num?)?.toInt() ?? 0,
    isrc: j['isrc'] as String?,
    explicit: j['explicit'] == true,
    uri: j['uri'] as String?,
  );
}

class SpotifyCollection {
  const SpotifyCollection({
    required this.type,
    required this.title,
    required this.totalCount,
    required this.tracks,
  });

  final String type;
  final String title;
  final int totalCount;
  final List<ImportSeedTrack> tracks;

  int get moreUnreadable => totalCount > tracks.length ? totalCount - tracks.length : 0;
}

class SpotifyReadException implements Exception {
  const SpotifyReadException(this.reason);
  final String reason;
  @override
  String toString() => 'SpotifyReadException($reason)';
}

/// Reads public Spotify playlists/albums/tracks/artists via Spotify's embed page (direct on mobile, via Worker on web).
class SpotifyClient {
  SpotifyClient({
    http.Client? client,
    this.serverUrl,
    this.roomKey,
    bool? useProxy,
  }) : _client = client ?? http.Client(),
       _useProxy = useProxy ?? kIsWeb;

  final http.Client _client;
  final String? serverUrl;
  final String? roomKey;
  final bool _useProxy;

  static const _userAgent = 'Mozilla/5.0 (Windows NT 10.0; rv:128.0) Gecko/20100101 Firefox/128.0';
  static final _nextData = RegExp(r'<script\s+id="__NEXT_DATA__"[^>]*>([\s\S]*?)</script>');
  static final _songCount1 = RegExp(r'name="music:song_count"\s+content="(\d+)"', caseSensitive: false);
  static final _songCount2 = RegExp(r'content="(\d+)"\s+name="music:song_count"', caseSensitive: false);

  /// Reads [link] and returns its [SpotifyCollection]. Logs milestone/warning under tag `import` (rule 10).
  Future<SpotifyCollection> read(SpotifyLink link) async {
    final sw = Stopwatch()..start();
    var target = link;
    if (target.needsResolve) {
      target = await _resolveShort(target.shortUrl!);
    }

    final base = await _fetchEmbed(target.type, target.id, lang: 'en');
    var tracks = base.tracks;

    // B1: when titles contain Han/kana/Hangul, read a second time with matching Accept-Language for localized artist names
    final cjkLang = detectSecondaryLang(tracks);
    if (cjkLang != null) {
      try {
        final localized = await _fetchEmbed(target.type, target.id, lang: cjkLang);
        tracks = mergeLocalizedArtists(tracks, localized.tracks);
      } on Object {
        // Best-effort secondary language read
      }
    }

    var totalCount = base.totalCount;
    if (!_useProxy && target.type == 'playlist' && tracks.length >= 100) {
      final count = await _fetchPlaylistTotalCount(target.id);
      if (count != null && count > totalCount) totalCount = count;
    }

    final result = SpotifyCollection(
      type: base.type,
      title: base.title,
      totalCount: totalCount < tracks.length ? tracks.length : totalCount,
      tracks: tracks,
    );
    sw.stop();
    AppLog.k(
      'import',
      'spotify ${result.type} read: ${result.tracks.length} songs (${result.moreUnreadable} more not readable), ${sw.elapsedMilliseconds} ms',
    );
    return result;
  }

  Future<SpotifyLink> _resolveShort(String shortUrl) async {
    try {
      if (_useProxy) {
        final base = _proxyBase();
        final uri = Uri.parse('$base/spotify/resolve').replace(queryParameters: {'url': shortUrl});
        final res = await _client.get(uri, headers: _proxyHeaders()).timeout(const Duration(seconds: 12));
        if (res.statusCode < 200 || res.statusCode >= 300) {
          throw SpotifyReadException('HTTP ${res.statusCode}');
        }
        final decoded = jsonDecode(res.body) as Map<String, Object?>;
        final resolved = SpotifyLink.parse('${decoded['url'] ?? ''}');
        if (resolved == null || resolved.needsResolve) throw const SpotifyReadException('no data');
        return resolved;
      }
      final req = http.Request('GET', Uri.parse(shortUrl))
        ..followRedirects = true
        ..headers['User-Agent'] = _userAgent;
      final streamed = await _client.send(req).timeout(const Duration(seconds: 12));
      await streamed.stream.drain<void>();
      final finalUrl = streamed.request?.url.toString() ?? '';
      final parsed = SpotifyLink.parse(finalUrl);
      if (parsed == null || parsed.needsResolve) throw const SpotifyReadException('no data');
      return parsed;
    } on SpotifyReadException catch (e) {
      AppLog.w('import', 'spotify page could not be read: ${e.reason}');
      rethrow;
    } on Object {
      AppLog.w('import', 'spotify page could not be read: no data');
      throw const SpotifyReadException('no data');
    }
  }

  Future<SpotifyCollection> _fetchEmbed(String type, String id, {required String lang}) async {
    try {
      if (_useProxy) {
        final base = _proxyBase();
        final uri = Uri.parse('$base/spotify/embed/$type/$id').replace(queryParameters: {'lang': lang});
        final res = await _client.get(uri, headers: _proxyHeaders()).timeout(const Duration(seconds: 15));
        if (res.statusCode < 200 || res.statusCode >= 300) {
          throw SpotifyReadException('HTTP ${res.statusCode}');
        }
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is! Map<String, Object?>) throw const SpotifyReadException('layout changed');
        final rawTracks = decoded['tracks'] as List? ?? const [];
        final tracks = [
          for (final item in rawTracks)
            if (item is Map)
              ImportSeedTrack(
                title: '${item['title'] ?? ''}',
                artists: [for (final a in (item['artists'] as List? ?? const [])) '$a'],
                durMs: (item['durationMs'] as num?)?.toInt() ?? 0,
                explicit: item['explicit'] == true,
                uri: item['uri'] as String?,
              ),
        ];
        return SpotifyCollection(
          type: '${decoded['type'] ?? type}',
          title: '${decoded['title'] ?? ''}',
          totalCount: (decoded['totalCount'] as num?)?.toInt() ?? tracks.length,
          tracks: tracks,
        );
      }

      final uri = Uri.parse('https://open.spotify.com/embed/$type/$id');
      final res = await _client
          .get(uri, headers: {'User-Agent': _userAgent, 'Accept-Language': lang})
          .timeout(const Duration(seconds: 15));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw SpotifyReadException('HTTP ${res.statusCode}');
      }
      final parsed = parseEmbedHtml(utf8.decode(res.bodyBytes), fallbackType: type);
      if (parsed == null) throw const SpotifyReadException('layout changed');
      return parsed;
    } on SpotifyReadException catch (e) {
      AppLog.w('import', 'spotify page could not be read: ${e.reason}');
      rethrow;
    } on Object {
      AppLog.w('import', 'spotify page could not be read: no data');
      throw const SpotifyReadException('no data');
    }
  }

  Future<int?> _fetchPlaylistTotalCount(String id) async {
    try {
      final res = await _client
          .get(Uri.parse('https://open.spotify.com/playlist/$id'), headers: {'User-Agent': _userAgent, 'Accept-Language': 'en'})
          .timeout(const Duration(seconds: 8));
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      return parseSongCount(utf8.decode(res.bodyBytes));
    } on Object {
      return null;
    }
  }

  String _proxyBase() {
    final s = (serverUrl ?? '').trim();
    if (s.isEmpty) throw const SpotifyReadException('no data');
    return s.endsWith('/') ? s.substring(0, s.length - 1) : s;
  }

  Map<String, String> _proxyHeaders() => {
    if (roomKey != null && roomKey!.isNotEmpty) 'X-Room-Key': roomKey!,
  };

  /// Parses Spotify's embed HTML (`__NEXT_DATA__`), shared by mobile and unit tests.
  static SpotifyCollection? parseEmbedHtml(String html, {String fallbackType = 'playlist'}) {
    final m = _nextData.firstMatch(html);
    if (m == null) return null;
    Object? decoded;
    try {
      decoded = jsonDecode(m.group(1)!);
    } on Object {
      return null;
    }
    if (decoded is! Map) return null;
    final entity = _at(decoded, ['props', 'pageProps', 'state', 'data', 'entity']);
    if (entity is! Map) return null;
    final type = (entity['type'] as String?) ?? fallbackType;
    final title = (entity['name'] as String?) ?? (entity['title'] as String?) ?? '';
    final tracks = <ImportSeedTrack>[];

    final trackList = entity['trackList'];
    if (trackList is List) {
      for (final item in trackList) {
        if (item is! Map) continue;
        final tTitle = (item['title'] as String? ?? '').trim();
        if (tTitle.isEmpty) continue;
        final subtitle = (item['subtitle'] as String? ?? '').replaceAll('\u00A0', ' ').trim();
        final artists = subtitle.isEmpty
            ? const <String>[]
            : [for (final p in subtitle.split(RegExp(r'\s*,\s*'))) if (p.trim().isNotEmpty) p.trim()];
        tracks.add(
          ImportSeedTrack(
            title: tTitle,
            artists: artists,
            durMs: (item['duration'] as num?)?.round() ?? 0,
            explicit: item['isExplicit'] == true,
            uri: item['uri'] as String?,
          ),
        );
      }
    } else if (type == 'track' && title.isNotEmpty) {
      final rawArtists = entity['artists'] as List? ?? const [];
      final artists = [
        for (final a in rawArtists)
          if (a is Map && a['name'] is String && (a['name'] as String).trim().isNotEmpty) (a['name'] as String).trim(),
      ];
      tracks.add(
        ImportSeedTrack(
          title: title,
          artists: artists,
          durMs: (entity['duration'] as num?)?.round() ?? 0,
          explicit: entity['isExplicit'] == true,
          uri: entity['uri'] as String?,
        ),
      );
    }

    return SpotifyCollection(type: type, title: title, totalCount: tracks.length, tracks: tracks);
  }

  static int? parseSongCount(String html) {
    final m = _songCount1.firstMatch(html) ?? _songCount2.firstMatch(html);
    if (m == null) return null;
    final n = int.tryParse(m.group(1)!);
    return n != null && n > 0 ? n : null;
  }

  /// Detects if tracks contain kana (`ja`), Hangul (`ko`), or Han (`zh-TW`) so a second localized read adds native artist names.
  static String? detectSecondaryLang(List<ImportSeedTrack> tracks) {
    var hasJa = false;
    var hasKo = false;
    var hasZh = false;
    for (final t in tracks) {
      for (final code in t.title.runes) {
        if ((code >= 0x3040 && code <= 0x30FF) || (code >= 0x31F0 && code <= 0x31FF)) hasJa = true;
        if ((code >= 0xAC00 && code <= 0xD7AF) || (code >= 0x1100 && code <= 0x11FF)) hasKo = true;
        if ((code >= 0x4E00 && code <= 0x9FFF) || (code >= 0x3400 && code <= 0x4DBF)) hasZh = true;
      }
    }
    if (hasJa) return 'ja';
    if (hasKo) return 'ko';
    if (hasZh) return 'zh-TW';
    return null;
  }

  /// Merges localized artist names from [localized] into [primary] by URI or index.
  static List<ImportSeedTrack> mergeLocalizedArtists(List<ImportSeedTrack> primary, List<ImportSeedTrack> localized) {
    final byUri = <String, List<String>>{};
    for (final t in localized) {
      if (t.uri != null && t.uri!.isNotEmpty) byUri[t.uri!] = t.artists;
    }
    return [
      for (var i = 0; i < primary.length; i++)
        () {
          final p = primary[i];
          final loc = (p.uri != null ? byUri[p.uri!] : null) ?? (i < localized.length ? localized[i].artists : const <String>[]);
          final extra = [for (final a in loc) if (!p.artists.contains(a)) a];
          if (extra.isEmpty) return p;
          return ImportSeedTrack(
            title: p.title,
            artists: p.artists,
            altArtists: extra,
            album: p.album,
            durMs: p.durMs,
            isrc: p.isrc,
            explicit: p.explicit,
            uri: p.uri,
          );
        }(),
    ];
  }

  static Object? _at(Object? node, List<String> path) {
    var cur = node;
    for (final step in path) {
      if (cur is Map && cur.containsKey(step)) {
        cur = cur[step];
      } else {
        return null;
      }
    }
    return cur;
  }
}
