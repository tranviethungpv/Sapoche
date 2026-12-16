import '../app_log.dart';
import '../music_models.dart';
import 'spotify_client.dart';

enum MatchStatus { sure, review, missing }

class ScoredCandidate {
  const ScoredCandidate({required this.track, required this.score});
  final MusicTrack track;
  final double score;
}

class ImportMatchResult {
  const ImportMatchResult({
    required this.seed,
    required this.status,
    this.chosen,
    this.candidates = const [],
    this.bestScore = 0.0,
  });

  final ImportSeedTrack seed;
  final MatchStatus status;
  final MusicTrack? chosen;
  final List<ScoredCandidate> candidates;
  final double bestScore;

  ImportMatchResult copyWith({MatchStatus? status, MusicTrack? chosen, bool clearChosen = false}) => ImportMatchResult(
    seed: seed,
    status: status ?? this.status,
    chosen: clearChosen ? null : (chosen ?? this.chosen),
    candidates: candidates,
    bestScore: bestScore,
  );
}

typedef MusicSearchFn = Future<List<MusicTrack>> Function(String query, {required bool songs});

/// Matches imported track metadata (from Spotify embed or file) to YouTube Music tracks (B2).
abstract final class TrackMatcher {
  static const sureThreshold = 0.80;
  static const reviewThreshold = 0.60;

  static final _featParens = RegExp(r'\s*[\(\[【「『]\s*(?:feat\.?|ft\.?|with|from|live|remaster(?:ed)?|radio edit|version|official|vietsub|pinyin|lyrics?|動態歌詞)[^)\]】」』]*[\)\]】」』]', caseSensitive: false);
  static final _cjkQuotes = RegExp(r'[「『][^」』]*[」』]');
  static final _dashSuffix = RegExp(r'\s*[-–—]\s*(?:remaster(?:ed)?(?:\s+\d{4})?|radio edit|single version|album version|live(?:\s+at.*)?|bonus track).*$', caseSensitive: false);
  static final _featTail = RegExp(r'\s+(?:feat\.?|ft\.?)\s+.*$', caseSensitive: false);
  static final _nonWord = RegExp(r'[^\p{L}\p{N}]+', unicode: true);
  static final _cjk = RegExp(r'[\u3040-\u30FF\u3400-\u4DBF\u4E00-\u9FFF\uAC00-\uD7AF]');

  static const _variantWords = [
    'live',
    'remix',
    'cover',
    'karaoke',
    'instrumental',
    'sped up',
    'slowed',
    '8d',
    'acoustic',
    'nightcore',
  ];

  /// Normalizes a track title for search and comparison while preserving CJK characters.
  static String normalizeTitle(String title) {
    var s = title.trim();
    s = s.replaceAll(_cjkQuotes, ' ');
    s = s.replaceAll(_featParens, ' ');
    s = s.replaceAll(_dashSuffix, '');
    s = s.replaceAll(_featTail, '');
    s = s.toLowerCase().replaceAll(_nonWord, ' ').trim();
    return s;
  }

  static String normalizeArtist(String artist) => artist
      .toLowerCase()
      .replaceAll(RegExp(r'\s*(?:-\s*topic|vevo|official(?:\s+channel)?)$', caseSensitive: false), '')
      .replaceAll(_nonWord, ' ')
      .trim();

  static Set<String> _tokens(String normalized) {
    if (normalized.isEmpty) return const {};
    final out = <String>{};
    for (final word in normalized.split(' ')) {
      if (word.isEmpty) continue;
      if (_cjk.hasMatch(word)) {
        final runes = word.runes.toList();
        if (runes.length == 1) {
          out.add(String.fromCharCode(runes[0]));
        } else {
          for (var i = 0; i < runes.length - 1; i++) {
            out.add(String.fromCharCodes([runes[i], runes[i + 1]]));
          }
        }
      } else {
        out.add(word);
      }
    }
    return out;
  }

  /// Jaccard similarity on word tokens (and character bigrams for CJK segments).
  static double textSimilarity(String a, String b) {
    final na = a.trim();
    final nb = b.trim();
    if (na.isEmpty || nb.isEmpty) return 0.0;
    if (na == nb) return 1.0;
    final ta = _tokens(na);
    final tb = _tokens(nb);
    if (ta.isEmpty || tb.isEmpty) return 0.0;
    var inter = 0;
    for (final t in ta) {
      if (tb.contains(t)) inter++;
    }
    final union = ta.length + tb.length - inter;
    return union == 0 ? 0.0 : inter / union;
  }

  static double durationSimilarity(int seedMs, int candMs) {
    if (seedMs <= 0 || candMs <= 0) return 0.5;
    final diff = (seedMs - candMs).abs();
    if (diff <= 3000) return 1.0;
    if (diff >= 15000) return 0.0;
    return (15000 - diff) / 12000.0;
  }

  static double variantPenalty(String seedTitle, String candTitle) {
    final lowSeed = seedTitle.toLowerCase();
    final lowCand = candTitle.toLowerCase();
    for (final word in _variantWords) {
      final re = RegExp('(?:^|[^a-z0-9])${RegExp.escape(word)}(?:[^a-z0-9]|\$)');
      if (re.hasMatch(lowCand) && !re.hasMatch(lowSeed)) return 0.30;
    }
    return 0.0;
  }

  /// Scores how well [candidate] matches [seed] in `0.0..1.0` (minus penalties).
  static double score(ImportSeedTrack seed, MusicTrack candidate) {
    final seedTitle = normalizeTitle(seed.title);
    final candTitle = normalizeTitle(candidate.title);
    var titleSim = textSimilarity(seedTitle, candTitle);

    // Handle long YouTube lyric video titles that contain the full seed title (or its main part before " - ")
    final mainPart = seed.title.contains(RegExp(r'\s*[-–—]\s*'))
        ? normalizeTitle(seed.title.split(RegExp(r'\s*[-–—]\s*')).first)
        : seedTitle;
    if (mainPart.isNotEmpty && candTitle.contains(mainPart)) {
      if (0.85 > titleSim) titleSim = 0.85;
    } else {
      final ta = _tokens(seedTitle);
      final tb = _tokens(candTitle);
      if (ta.isNotEmpty && tb.isNotEmpty) {
        var inter = 0;
        for (final t in ta) {
          if (tb.contains(t)) inter++;
        }
        final recall = inter / ta.length;
        if (0.75 * recall > titleSim) titleSim = 0.75 * recall;
      }
    }

    final candArtist = normalizeArtist(candidate.artist);
    var artistSim = 0.0;
    for (final a in seed.allArtists) {
      final sim = textSimilarity(normalizeArtist(a), candArtist);
      if (sim > artistSim) artistSim = sim;
    }
    // Also check if candidate's artist string contains any seed artist verbatim
    if (artistSim < 0.8 && candArtist.isNotEmpty) {
      for (final a in seed.allArtists) {
        final na = normalizeArtist(a);
        if (na.isNotEmpty && (candArtist.contains(na) || na.contains(candArtist))) {
          if (0.85 > artistSim) artistSim = 0.85;
        }
      }
    }
    // Lyric/re-upload videos put the channel name in `artist` and the real artist in `title`
    if (artistSim < 0.75 && candTitle.isNotEmpty) {
      for (final a in seed.allArtists) {
        final na = normalizeArtist(a);
        if (na.isNotEmpty && candTitle.contains(na)) {
          if (0.75 > artistSim) artistSim = 0.75;
        }
      }
    }

    final durSim = durationSimilarity(seed.durMs, candidate.durMs);
    final penalty = variantPenalty(seed.title, candidate.title) + (seed.explicit != candidate.explicit ? 0.05 : 0.0);
    return (0.45 * titleSim + 0.30 * artistSim + 0.25 * durSim - penalty).clamp(0.0, 1.0);
  }

  /// Searches YouTube Music for [seed] using Songs filter first, then alternate localized artist, then Videos filter.
  static Future<ImportMatchResult> matchOne(ImportSeedTrack seed, MusicSearchFn search) async {
    final cleanTitle = normalizeTitle(seed.title);
    final mainTitle = seed.title.contains(RegExp(r'\s*[-–—]\s*'))
        ? normalizeTitle(seed.title.split(RegExp(r'\s*[-–—]\s*')).first)
        : cleanTitle;
    final primaryArtist = seed.artists.isNotEmpty ? seed.artists.first : '';
    final queries = <(String query, bool songs)>[
      ('$cleanTitle $primaryArtist'.trim(), true),
      if (seed.altArtists.isNotEmpty) ('$cleanTitle ${seed.altArtists.first}'.trim(), true),
      ('$cleanTitle $primaryArtist'.trim(), false),
      if (mainTitle.isNotEmpty && mainTitle != cleanTitle) ('$mainTitle $primaryArtist'.trim(), false),
    ];

    final byId = <String, ScoredCandidate>{};
    for (final (q, songs) in queries) {
      if (q.isEmpty) continue;
      try {
        final results = await search(q, songs: songs);
        for (final cand in results.take(8)) {
          final s = score(seed, cand);
          final prev = byId[cand.videoId];
          if (prev == null || s > prev.score) {
            byId[cand.videoId] = ScoredCandidate(track: cand, score: s);
          }
        }
      } on Object catch (e) {
        AppLog.w('import', 'import search failed for one song: ${e.runtimeType}');
      }
      final bestNow = byId.values.fold<double>(0.0, (m, c) => c.score > m ? c.score : m);
      if (bestNow >= reviewThreshold) break;
    }

    final ranked = byId.values.toList()..sort((a, b) => b.score.compareTo(a.score));
    final top3 = ranked.take(3).toList();
    if (top3.isEmpty) {
      return ImportMatchResult(seed: seed, status: MatchStatus.missing);
    }
    final best = top3.first;
    final status = best.score >= sureThreshold
        ? MatchStatus.sure
        : (best.score >= reviewThreshold ? MatchStatus.review : MatchStatus.missing);
    return ImportMatchResult(
      seed: seed,
      status: status,
      chosen: status == MatchStatus.missing ? null : best.track,
      candidates: top3,
      bestScore: best.score,
    );
  }
}
