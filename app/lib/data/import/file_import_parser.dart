import 'dart:convert';

import '../app_log.dart';
import 'spotify_client.dart';

class ImportFilePlaylist {
  const ImportFilePlaylist({required this.name, required this.tracks});
  final String name;
  final List<ImportSeedTrack> tracks;
}

/// Parses playlist export files (B4): Exportify/TuneMyMusic CSV, Spotify "Download your data" JSON
/// (`Playlist1.json`, `YourLibrary.json`), and plain `Artist - Title` TXT.
abstract final class FileImportParser {
  /// Parses [content] (with optional [fileName] used only as fallback playlist name, never logged).
  static List<ImportFilePlaylist> parse(String content, {String fileName = ''}) {
    final trimmed = content.trim();
    if (trimmed.isEmpty) return const [];
    final fallbackName = _baseName(fileName);

    // 1. JSON (Spotify "Download your data" or generic JSON array)
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      final parsed = _parseJson(trimmed, fallbackName);
      if (parsed.isNotEmpty) {
        final total = parsed.fold<int>(0, (s, p) => s + p.tracks.length);
        AppLog.k('import', 'import file read: json, ${parsed.length} playlists, $total songs');
        return parsed;
      }
    }

    // 2. CSV (Exportify / TuneMyMusic)
    final csv = _parseCsv(trimmed, fallbackName);
    if (csv != null && csv.tracks.isNotEmpty) {
      AppLog.k('import', 'import file read: csv, 1 playlists, ${csv.tracks.length} songs');
      return [csv];
    }

    // 3. TXT ("Artist - Title" per line)
    final txt = _parseTxt(trimmed, fallbackName);
    if (txt.tracks.isNotEmpty) {
      AppLog.k('import', 'import file read: txt, 1 playlists, ${txt.tracks.length} songs');
      return [txt];
    }

    AppLog.w('import', 'import file could not be read: unsupported format');
    return const [];
  }

  static String _baseName(String fileName) {
    final clean = fileName.replaceAll('\\', '/').split('/').last;
    final dot = clean.lastIndexOf('.');
    final base = dot > 0 ? clean.substring(0, dot) : clean;
    return base.trim().isEmpty ? 'Imported playlist' : base.trim();
  }

  static List<ImportFilePlaylist> _parseJson(String raw, String fallbackName) {
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on Object {
      return const [];
    }
    if (decoded is! Map) return const [];

    // Spotify Playlist1.json: { "playlists": [ { "name": "...", "items": [ { "track": { "trackName", "artistName", "albumName", "trackUri" } } ] } ] }
    final playlists = decoded['playlists'];
    if (playlists is List) {
      final out = <ImportFilePlaylist>[];
      for (final pl in playlists) {
        if (pl is! Map) continue;
        final name = (pl['name'] as String? ?? '').trim();
        final items = pl['items'] as List? ?? const [];
        final tracks = <ImportSeedTrack>[];
        for (final item in items) {
          if (item is! Map) continue;
          final t = item['track'] is Map ? item['track'] as Map : item;
          final title = '${t['trackName'] ?? t['track'] ?? t['title'] ?? ''}'.trim();
          final artist = '${t['artistName'] ?? t['artist'] ?? ''}'.trim();
          if (title.isEmpty) continue;
          tracks.add(
            ImportSeedTrack(
              title: title,
              artists: artist.isEmpty ? const [] : _splitArtists(artist),
              album: (t['albumName'] ?? t['album']) as String?,
              uri: (t['trackUri'] ?? t['uri']) as String?,
            ),
          );
        }
        if (tracks.isNotEmpty) {
          out.add(ImportFilePlaylist(name: name.isEmpty ? fallbackName : name, tracks: tracks));
        }
      }
      if (out.isNotEmpty) return out;
    }

    // Spotify YourLibrary.json: { "tracks": [ { "artist": "...", "album": "...", "track": "...", "uri": "..." } ] }
    final libTracks = decoded['tracks'];
    if (libTracks is List) {
      final tracks = <ImportSeedTrack>[];
      for (final item in libTracks) {
        if (item is! Map) continue;
        final title = '${item['track'] ?? item['trackName'] ?? item['title'] ?? ''}'.trim();
        final artist = '${item['artist'] ?? item['artistName'] ?? ''}'.trim();
        if (title.isEmpty) continue;
        tracks.add(
          ImportSeedTrack(
            title: title,
            artists: artist.isEmpty ? const [] : _splitArtists(artist),
            album: (item['album'] ?? item['albumName']) as String?,
            uri: (item['uri'] ?? item['trackUri']) as String?,
          ),
        );
      }
      if (tracks.isNotEmpty) {
        return [ImportFilePlaylist(name: fallbackName, tracks: tracks)];
      }
    }

    return const [];
  }

  static ImportFilePlaylist? _parseCsv(String raw, String fallbackName) {
    final rows = _readCsvRows(raw);
    if (rows.length < 2) return null;
    final header = [for (final h in rows.first) h.replaceFirst('\uFEFF', '').trim().toLowerCase()];

    int colOf(List<String> names) {
      for (final n in names) {
        final idx = header.indexOf(n);
        if (idx >= 0) return idx;
      }
      return -1;
    }

    final titleCol = colOf(['track name', 'title', 'song', 'song name', 'name']);
    final artistCol = colOf(['artist name(s)', 'artist name', 'artists', 'artist']);
    if (titleCol < 0 || artistCol < 0) return null;

    final albumCol = colOf(['album name', 'album']);
    final durCol = colOf(['duration (ms)', 'duration_ms', 'duration ms', 'duration']);
    final isrcCol = colOf(['isrc']);
    final uriCol = colOf(['track uri', 'spotify uri', 'uri']);
    final explicitCol = colOf(['explicit']);

    final tracks = <ImportSeedTrack>[];
    for (var i = 1; i < rows.length; i++) {
      final row = rows[i];
      String cell(int idx) => idx >= 0 && idx < row.length ? row[idx].trim() : '';
      final title = cell(titleCol);
      final artistRaw = cell(artistCol);
      if (title.isEmpty) continue;
      final durRaw = cell(durCol);
      final durMs = _parseDurationMs(durRaw);
      final explicitRaw = cell(explicitCol).toLowerCase();
      tracks.add(
        ImportSeedTrack(
          title: title,
          artists: artistRaw.isEmpty ? const [] : _splitArtists(artistRaw),
          album: cell(albumCol).isEmpty ? null : cell(albumCol),
          durMs: durMs,
          isrc: cell(isrcCol).isEmpty ? null : cell(isrcCol),
          uri: cell(uriCol).isEmpty ? null : cell(uriCol),
          explicit: explicitRaw == 'true' || explicitRaw == '1' || explicitRaw == 'yes',
        ),
      );
    }
    return ImportFilePlaylist(name: fallbackName, tracks: tracks);
  }

  static ImportFilePlaylist _parseTxt(String raw, String fallbackName) {
    final tracks = <ImportSeedTrack>[];
    final sep = RegExp(r'\s+[-–—]\s+');
    for (final line in raw.split(RegExp(r'\r?\n'))) {
      final t = line.trim();
      if (t.isEmpty || t.startsWith('#')) continue;
      final m = sep.firstMatch(t);
      if (m != null) {
        final artist = t.substring(0, m.start).trim();
        final title = t.substring(m.end).trim();
        if (title.isNotEmpty) {
          tracks.add(ImportSeedTrack(title: title, artists: artist.isEmpty ? const [] : _splitArtists(artist)));
        }
      } else {
        tracks.add(ImportSeedTrack(title: t, artists: const []));
      }
    }
    return ImportFilePlaylist(name: fallbackName, tracks: tracks);
  }

  static List<String> _splitArtists(String raw) => [
    for (final part in raw.split(RegExp(r'\s*[,;]\s*')))
      if (part.trim().isNotEmpty) part.trim(),
  ];

  static int _parseDurationMs(String raw) {
    if (raw.isEmpty) return 0;
    final asInt = int.tryParse(raw);
    if (asInt != null && asInt > 0) return asInt > 1000 ? asInt : asInt * 1000;
    if (raw.contains(':')) {
      final parts = raw.split(':');
      var sec = 0;
      for (final p in parts) {
        final n = int.tryParse(p.trim());
        if (n == null) return 0;
        sec = sec * 60 + n;
      }
      return sec * 1000;
    }
    return 0;
  }

  static List<List<String>> _readCsvRows(String text) {
    final rows = <List<String>>[];
    var row = <String>[];
    final buf = StringBuffer();
    var inQuotes = false;
    var i = 0;
    while (i < text.length) {
      final ch = text[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            buf.write('"');
            i += 2;
            continue;
          }
          inQuotes = false;
        } else {
          buf.write(ch);
        }
      } else {
        if (ch == '"') {
          inQuotes = true;
        } else if (ch == ',') {
          row.add(buf.toString());
          buf.clear();
        } else if (ch == '\r' || ch == '\n') {
          if (ch == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
          row.add(buf.toString());
          buf.clear();
          if (row.any((c) => c.trim().isNotEmpty)) rows.add(row);
          row = <String>[];
        } else {
          buf.write(ch);
        }
      }
      i++;
    }
    if (buf.isNotEmpty || row.isNotEmpty) {
      row.add(buf.toString());
      if (row.any((c) => c.trim().isNotEmpty)) rows.add(row);
    }
    return rows;
  }
}
