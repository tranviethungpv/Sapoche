import 'taste.dart';
import 'wire.dart';

/// Coarse music-region classifier (A2) and context profile builder (A4) for context-aware autoplay.
/// Pure, offline, deterministic — mirrors `MusicRegion.kt` and `MusicRegion.swift`.
class ContextProfile {
  const ContextProfile({
    required this.dominant,
    required this.dominantPct,
    required this.labelledCount,
    required this.totalCount,
    required this.pure,
    required this.shares,
  });

  final String dominant;
  final int dominantPct;
  final int labelledCount;
  final int totalCount;
  final bool pure;
  final Map<String, double> shares;

  bool get hasProfile => dominant != MusicRegion.unknown;

  /// How well a track of [region] fits this context: 1 for dominant, [unknownFit] for unknown, ratio for secondary, 0 for off-context.
  double fit(String region, {double unknownFit = 0.5}) {
    if (!hasProfile) return 1.0;
    if (region == dominant) return 1.0;
    if (region == MusicRegion.unknown) return unknownFit;
    final domShare = shares[dominant];
    final share = shares[region];
    if (domShare == null || share == null || domShare <= 0) return 0.0;
    return (share / domShare).clamp(0.0, 1.0);
  }

  static const empty = ContextProfile(
    dominant: MusicRegion.unknown,
    dominantPct: 0,
    labelledCount: 0,
    totalCount: 0,
    pure: false,
    shares: {},
  );
}

abstract final class MusicRegion {
  static const zh = 'zh';
  static const ja = 'ja';
  static const ko = 'ko';
  static const vi = 'vi';
  static const th = 'th';
  static const ind = 'in';
  static const es = 'es';
  static const west = 'west';
  static const other = 'other';
  static const unknown = '?';

  /// Pure-context threshold: dominant region >= 80% with at least 5 labelled tracks.
  static const pureMinPct = 80;
  static const pureMinLabelled = 5;

  /// Minimum certain script votes for an artist to carry a region for Latin-titled tracks.
  static const artistMinVotes = 2;

  static const _viUniqueStr =
      'đĐăĂơƠưƯ'
      'ảạằắẳẵặầấẩẫậ'
      'ẻẽẹềếểễệ'
      'ỉĩị'
      'ỏọồốổỗộờớởỡợ'
      'ủũụừứửữự'
      'ỳỷỹỵ'
      'ẢẠẰẮẲẴẶẦẤẨẪẬ'
      'ẺẼẸỀẾỂỄỆ'
      'ỈĨỊ'
      'ỎỌỒỐỔỖỘỜỚỞỠỢ'
      'ỦŨỤỪỨỬỮỰ'
      'ỲỶỸỴ';

  static final Set<int> _viUnique = {for (final r in _viUniqueStr.runes) r};

  static const _chipRules = <(String, List<String>)>[
    (zh, ['mandopop', 'cantopop', 'c-pop', 'cpop', 'chinese', 'taiwanese', 'hokkien', 'hong kong']),
    (ja, ['j-pop', 'jpop', 'j-rock', 'jrock', 'japanese', 'anison', 'anime', 'city pop', 'vocaloid', 'enka']),
    (ko, ['k-pop', 'kpop', 'korean', 'k-indie', 'k-r&b', 'k-hip', 'trot']),
    (vi, ['v-pop', 'vpop', 'vietnamese', 'bolero']),
    (th, ['thai', 't-pop', 'tpop', 'luk thung']),
    (ind, ['bollywood', 'punjabi', 'hindi', 'indian', 'tamil', 'telugu', 'desi']),
    (es, ['latin', 'reggaeton', 'hispanic', 'spanish', 'salsa', 'bachata', 'corridos', 'mexican', 'cumbia']),
  ];

  /// Maps a YouTube Music radio chip label (in English, `hl=en`) to a region code, or null for non-region chips.
  static String? fromChip(String label) {
    final low = label.toLowerCase().trim();
    if (low.isEmpty) return null;
    for (final (region, keywords) in _chipRules) {
      if (keywords.any(low.contains)) return region;
    }
    return null;
  }

  /// Classifies a track purely from the Unicode scripts of its [title], [artist] and optional [album].
  static ({String region, bool sure}) fromScript(String title, String artist, {String? album}) {
    var hasHan = false;
    var hasEs = false;
    ({String region, bool sure})? scan(String? text) {
      if (text == null || text.isEmpty) return null;
      for (final code in text.runes) {
        if ((code >= 0x3040 && code <= 0x30FF) || (code >= 0x31F0 && code <= 0x31FF)) return (region: ja, sure: true);
        if ((code >= 0xAC00 && code <= 0xD7AF) || (code >= 0x1100 && code <= 0x11FF) || (code >= 0x3130 && code <= 0x318F)) {
          return (region: ko, sure: true);
        }
        if (code >= 0x0E00 && code <= 0x0E7F) return (region: th, sure: true);
        if (code >= 0x0900 && code <= 0x0CFF) return (region: ind, sure: true);
        if (_viUnique.contains(code)) return (region: vi, sure: true);
        if ((code >= 0x4E00 && code <= 0x9FFF) || (code >= 0x3400 && code <= 0x4DBF)) hasHan = true;
        if (code == 0x00F1 || code == 0x00D1 || code == 0x00BF || code == 0x00A1) hasEs = true;
      }
      return null;
    }

    return scan(title) ??
        scan(artist) ??
        scan(album) ??
        (hasHan ? (region: zh, sure: false) : (hasEs ? (region: es, sure: true) : (region: unknown, sure: false)));
  }

  /// Builds an in-memory `artistKey -> region` table from [tracks] using certain script votes (>= [artistMinVotes]).
  static Map<String, String> buildArtistRegions(Iterable<TrackRef> tracks) {
    final votes = <String, Map<String, int>>{};
    for (final track in tracks) {
      final res = fromScript(track.title, track.artist);
      if (!res.sure || res.region == unknown) continue;
      final key = Taste.artistKey(track.artist);
      if (key.isEmpty) continue;
      final counts = votes.putIfAbsent(key, () => {});
      counts[res.region] = (counts[res.region] ?? 0) + 1;
    }
    final out = <String, String>{};
    for (final entry in votes.entries) {
      MapEntry<String, int>? best;
      for (final c in entry.value.entries) {
        if (best == null || c.value > best.value || (c.value == best.value && c.key.compareTo(best.key) > 0)) {
          best = c;
        }
      }
      if (best != null && best.value >= artistMinVotes) out[entry.key] = best.key;
    }
    return out;
  }

  /// Classifies [track] using explicit [trackRegions] (e.g. from chip radios), script, then [artistRegions].
  static String classify(
    TrackRef track, {
    Map<String, String> artistRegions = const {},
    Map<String, String> trackRegions = const {},
    String? album,
  }) {
    final explicit = trackRegions[track.videoId];
    if (explicit != null && explicit != unknown) return explicit;
    final script = fromScript(track.title, track.artist, album: album);
    if (script.sure) return script.region;
    final artistReg = artistRegions[Taste.artistKey(track.artist)];
    if (artistReg != null && artistReg != unknown) return artistReg;
    if (script.region == zh) return zh;
    return unknown;
  }

  /// Computes the [ContextProfile] of [contextTracks].
  static ContextProfile profile(
    List<TrackRef> contextTracks, {
    Map<String, String> artistRegions = const {},
    Map<String, String> trackRegions = const {},
    String? singleSeedRegion,
  }) {
    if (contextTracks.isEmpty) {
      if (singleSeedRegion != null && singleSeedRegion != unknown) {
        return ContextProfile(
          dominant: singleSeedRegion,
          dominantPct: 100,
          labelledCount: 1,
          totalCount: 1,
          pure: true,
          shares: {singleSeedRegion: 1.0},
        );
      }
      return ContextProfile.empty;
    }
    final counts = <String, int>{};
    var labelled = 0;
    for (final track in contextTracks) {
      final reg = classify(track, artistRegions: artistRegions, trackRegions: trackRegions);
      if (reg != unknown) {
        counts[reg] = (counts[reg] ?? 0) + 1;
        labelled++;
      }
    }
    if (labelled == 0) {
      if (contextTracks.length == 1 && singleSeedRegion != null && singleSeedRegion != unknown) {
        return ContextProfile(
          dominant: singleSeedRegion,
          dominantPct: 100,
          labelledCount: 1,
          totalCount: 1,
          pure: true,
          shares: {singleSeedRegion: 1.0},
        );
      }
      return ContextProfile(
        dominant: unknown,
        dominantPct: 0,
        labelledCount: 0,
        totalCount: contextTracks.length,
        pure: false,
        shares: const {},
      );
    }
    late MapEntry<String, int> top;
    var first = true;
    for (final c in counts.entries) {
      if (first || c.value > top.value || (c.value == top.value && c.key.compareTo(top.key) > 0)) {
        top = c;
        first = false;
      }
    }
    final dominant = top.key;
    final pct = (top.value * 100) ~/ labelled;
    final shares = {for (final e in counts.entries) e.key: e.value / labelled};
    final pure = (labelled >= pureMinLabelled && pct >= pureMinPct) ||
        (contextTracks.length == 1 && singleSeedRegion != null && singleSeedRegion == dominant);
    return ContextProfile(
      dominant: dominant,
      dominantPct: pct,
      labelledCount: labelled,
      totalCount: contextTracks.length,
      pure: pure,
      shares: shares,
    );
  }

  /// Picks up to [maxExtra] representative seed videoIds from [contextTracks] (excluding [anchor]).
  static List<String> representativeSeeds(
    List<TrackRef> contextTracks,
    String anchor,
    ContextProfile profile, {
    Map<String, String> artistRegions = const {},
    Map<String, String> trackRegions = const {},
    int round = 0,
    int maxExtra = 2,
  }) {
    if (contextTracks.length <= 1 || maxExtra <= 0) return const [];
    final artistFreq = <String, int>{};
    for (final track in contextTracks) {
      final key = Taste.artistKey(track.artist);
      if (key.isNotEmpty) artistFreq[key] = (artistFreq[key] ?? 0) + 1;
    }
    var candidates = [
      for (final t in contextTracks)
        if (t.videoId != anchor && (!profile.hasProfile || classify(t, artistRegions: artistRegions, trackRegions: trackRegions) == profile.dominant)) t,
    ];
    if (candidates.isEmpty) {
      candidates = [for (final t in contextTracks) if (t.videoId != anchor) t];
    }
    if (candidates.isEmpty) return const [];

    final byArtist = <String, List<TrackRef>>{};
    for (final track in candidates) {
      byArtist.putIfAbsent(Taste.artistKey(track.artist), () => []).add(track);
    }
    final artists = byArtist.keys.toList()
      ..sort((a, b) {
        final byFreq = (artistFreq[b] ?? 0).compareTo(artistFreq[a] ?? 0);
        return byFreq != 0 ? byFreq : a.compareTo(b);
      });
    final picked = <String>[];
    final start = round % artists.length;
    for (var i = 0; i < artists.length; i++) {
      if (picked.length >= maxExtra) break;
      final list = byArtist[artists[(start + i) % artists.length]]!;
      final vid = list[round % list.length].videoId;
      if (!picked.contains(vid)) picked.add(vid);
    }
    return picked;
  }
}
