import 'dart:math';

import 'models.dart';
import 'music_models.dart';
import 'song_key.dart';
import 'taste_clusters.dart';

/// The songs of one artist the person listens to, as a mix to start: it begins with [seed], the song of that
/// artist heard most.
class ArtistMix {
  const ArtistMix({required this.artist, required this.seed});

  final String artist;
  final Track seed;
}

/// A mix of one taste of the person's: songs of the artists they play together, some they know and some they do not.
/// It is made again every day from the same material, so the same morning does not bring the same list.
class DailyMix {
  const DailyMix({
    required this.number,
    required this.artists,
    required this.tracks,
  });

  /// Which mix it is, from 1: the one for the taste the person plays most.
  final int number;

  /// The artists it is made of, as they are written, the best loved first.
  final List<String> artists;
  final List<Track> tracks;

  /// Up to four different pictures to show together as its cover.
  List<String> get covers {
    final seen = <String>{};
    return [
      for (final t in tracks)
        if (t.thumb != null && seen.add(t.thumb!)) t.thumb!,
    ].take(4).toList();
  }
}

/// A row of songs that YouTube Music lists beside a song the person listened to.
class BecauseOf {
  const BecauseOf({required this.seed, required this.tracks});

  final Track seed;
  final List<Track> tracks;
}

/// What the home page shows, worked out from what the person listened to. Every list is ready to draw: nothing
/// here needs the network.
class HomeShelves {
  const HomeShelves({
    this.quickPicks = const [],
    this.listenAgain = const [],
    this.mixes = const [],
    this.dailyMixes = const [],
    this.forgotten = const [],
    this.becauseOf = const [],
    this.discover = const [],
    this.context = const [],
    this.contextBucket = '',
    this.topSeed,
    this.missingMixSeeds = const [],
  });

  /// Songs to try, from the suggestions kept for the person's favourite songs.
  final List<Track> quickPicks;

  /// Songs heard lately, the latest first.
  final List<Track> listenAgain;
  final List<ArtistMix> mixes;
  final List<DailyMix> dailyMixes;

  /// Liked songs that have not been heard for a long while.
  final List<Track> forgotten;
  final List<BecauseOf> becauseOf;

  /// Songs by artists the person does not know yet.
  final List<Track> discover;

  /// What the person plays at this time of day and songs like it, with the part of the day it is for.
  final List<Track> context;
  final String contextBucket;

  /// The song the person plays most, which the rows that need a song to start from use.
  final Track? topSeed;

  /// Daily Mix clusters (`(mixIndex, topSongVideoId)`) that had no seed in `seedLists` and need a radio fetched.
  final List<(int, String)> missingMixSeeds;

  /// Nothing known about the person yet: only what is the same for everybody can be shown.
  bool get isEmpty =>
      quickPicks.isEmpty &&
      listenAgain.isEmpty &&
      mixes.isEmpty &&
      dailyMixes.isEmpty &&
      forgotten.isEmpty &&
      becauseOf.isEmpty &&
      discover.isEmpty &&
      context.isEmpty;
}

/// The part of the day an hour is in, as the native side tells them apart: `morning`, `afternoon`, `evening` or `night`.
String dayPartOf(DateTime time) => switch (time.hour) {
  >= 5 && <= 10 => 'morning',
  >= 11 && <= 16 => 'afternoon',
  >= 17 && <= 21 => 'evening',
  _ => 'night',
};

const _forgottenAfter = Duration(days: 30);
const _forgottenMinPlays = 2;

/// A song below this score is left out of home rows (matches `Taste.DROP_BELOW` / `Taste.dropBelow`).
const songDropBelow = -0.8;

/// Picks the rows of the home page from the person's history, likes and the suggestions kept for them. How much each
/// song and each artist is loved is not worked out here: [taste] is what the native side says (the same score that
/// the suggestions use), so a song the person keeps skipping is in no row.
HomeShelves buildHome({
  required TasteProfile taste,
  required List<HistoryEntry> recent,
  required List<Track> liked,
  required List<Track> forYou,
  required List<SeedList> seedLists,
  required DateTime now,
  List<Track> discover = const [],
  ContextMix context = const ContextMix(),
  List<BlockedItem> blocked = const [],

  /// Every listen with its own time (see [clusterTaste]); without them there are no mixes of a taste.
  List<HistoryEntry> listens = const [],
  void Function(String line)? log,
}) {
  // What the person asked not to be offered shows nowhere, whatever was kept before they asked
  final blockedSongs = {
    for (final b in blocked)
      if (!b.isArtist) b.key,
  };
  final blockedArtists = {
    for (final b in blocked)
      if (b.isArtist) b.key,
  };
  // Artists the person asked for fewer suggestions of: their songs are not offered, though they still play
  final quietArtists = {for (final m in taste.marksOf(TasteMarks.quietArtist)) m.key};
  // A song the person left more than they heard is in no row either
  bool allowed(Track t) =>
      !blockedSongs.contains(t.videoId) &&
      !blockedArtists.contains(mainArtist(t.artist)) &&
      !quietArtists.contains(mainArtist(t.artist)) &&
      (taste.songs[t.videoId] ?? 0) >= songDropBelow;

  // How much each song, and each artist, is loved: the songs that count are the ones the person has met
  final scores = <Track, double>{};
  for (final t in [...recent.map((e) => e.track), ...liked]) {
    final score = taste.songs[t.videoId];
    if (score != null && score > 0) scores[t] = score;
  }
  final ranked = scores.keys.where(allowed).toList()
    ..sort((a, b) => scores[b]!.compareTo(scores[a]!));

  final byArtist = <String, List<Track>>{};
  for (final t in ranked) {
    final artist = mainArtist(t.artist);
    if (artist.isEmpty) continue;
    byArtist.putIfAbsent(artist, () => []).add(t);
  }
  final artistScore = {
    for (final a in taste.artists)
      if (a.score > 0 && byArtist.containsKey(a.key)) a.key: a.score,
  };
  // An artist the score gives nothing (left again and again, or asked for less) has no mix
  final topArtists = artistScore.keys.toList()
    ..sort((a, b) => artistScore[b]!.compareTo(artistScore[a]!));
  // A mix of an artist begins with a radio, which a song from a file on the phone has none of
  final mixes = topArtists.length < 2
      ? <ArtistMix>[]
      : [
          for (final artist in topArtists)
            if (byArtist[artist]!.where((t) => !t.isLocal).firstOrNull
                case final seed?)
              ArtistMix(artist: displayArtist(seed.artist), seed: seed),
        ].take(6).toList();

  // Liked songs and songs played often that the person has not been near for a month.
  final playCounts = <String, int>{};
  final latestByKey = <String, DateTime>{};
  final trackByKey = <String, Track>{};
  final heardByKey = <String, List<HistoryEntry>>{};
  for (final e in listens) {
    final k = songKey(e.track.title, e.track.artist);
    playCounts[k] = (playCounts[k] ?? 0) + 1;
    final prev = latestByKey[k];
    if (prev == null || e.at.isAfter(prev)) {
      latestByKey[k] = e.at;
      trackByKey[k] = e.track;
    }
    heardByKey.putIfAbsent(k, () => []).add(e);
  }
  for (final e in recent) {
    final k = songKey(e.track.title, e.track.artist);
    if ((playCounts[k] ?? 0) < e.plays) playCounts[k] = e.plays;
    final prev = latestByKey[k];
    if (prev == null || e.at.isAfter(prev)) {
      latestByKey[k] = e.at;
      trackByKey[k] = e.track;
    }
    heardByKey.putIfAbsent(k, () => []).add(e);
  }
  bool forgottenSong(Track t) {
    final heard = [
      for (final e
          in heardByKey[songKey(t.title, t.artist)] ?? const <HistoryEntry>[])
        if (sameSong(e.track, t)) e.at,
    ];
    return heard.isEmpty ||
        now.difference(heard.reduce((a, b) => a.isAfter(b) ? a : b)) >
            _forgottenAfter;
  }
  final likedForgottenList = uniqueSongs(
    liked.where((t) => allowed(t) && forgottenSong(t)),
  );
  final likedForgottenKeys = {
    for (final t in likedForgottenList) songKey(t.title, t.artist),
  };
  final oftenCandidates = [
    for (final entry in playCounts.entries)
      if (entry.value >= _forgottenMinPlays &&
          !likedForgottenKeys.contains(entry.key) &&
          now.difference(latestByKey[entry.key]!) > _forgottenAfter &&
          allowed(trackByKey[entry.key]!))
        (trackByKey[entry.key]!, entry.value),
  ]..sort((a, b) => b.$2.compareTo(a.$2));
  final forgotten = uniqueSongs([
    ...likedForgottenList,
    for (final (t, _) in oftenCandidates) t,
  ]).take(12).toList();
  final likedForgottenCount = forgotten.where((t) => likedForgottenKeys.contains(songKey(t.title, t.artist))).length;
  final oftenForgottenCount = forgotten.length - likedForgottenCount;
  log?.call('forgotten: ${forgotten.length} songs ($likedForgottenCount liked, $oftenForgottenCount played often)');

  // "Because you listened to": the suggestions of the songs the person knows, leaving out what they know
  final known = [...recent.map((e) => e.track), ...liked];
  final knownByKey = <String, List<Track>>{};
  for (final t in known) {
    knownByKey.putIfAbsent(songKey(t.title, t.artist), () => []).add(t);
  }
  bool isKnown(Track t) =>
      knownByKey[songKey(t.title, t.artist)]?.any((k) => sameSong(k, t)) ??
      false;
  Track? titled(String videoId) {
    for (final t in known) {
      if (t.videoId == videoId) return t;
    }
    return null;
  }

  final because = <BecauseOf>[];
  for (final list in seedLists) {
    final seed = titled(list.seed);
    if (seed == null || !allowed(seed)) continue;
    final tracks = uniqueSongs(
      list.tracks.where((t) => allowed(t) && !isKnown(t)),
    ).take(15).toList();
    if (tracks.length >= 3) because.add(BecauseOf(seed: seed, tracks: tracks));
    if (because.length == 2) break;
  }

  final lastHeard = {for (final e in recent) e.track.videoId: e.at};
  final weekCutoff = now.subtract(const Duration(days: 7));
  final excludedWeekTracks = <Track>[
    for (final e in recent)
      if (e.at.isAfter(weekCutoff)) e.track,
    for (final e in listens)
      if (e.at.isAfter(weekCutoff)) e.track,
  ];
  final excludedIds = {
    for (final l in liked) l.videoId,
    for (final t in excludedWeekTracks) t.videoId,
  };
  final excludedByKey = <String, List<Track>>{};
  for (final t in [...liked, ...excludedWeekTracks]) {
    excludedByKey.putIfAbsent(songKey(t.title, t.artist), () => []).add(t);
  }
  final otherVersionsExcluded = <String>{};
  bool isExcludedPick(Track t) {
    if (excludedIds.contains(t.videoId)) return true;
    final matches = excludedByKey[songKey(t.title, t.artist)];
    if (matches != null && matches.any((k) => sameSong(k, t))) {
      otherVersionsExcluded.add(t.videoId);
      return true;
    }
    return false;
  }

  final picks = seedLists.isEmpty
      ? uniqueSongs(forYou.where((t) => allowed(t) && !isExcludedPick(t))).take(20).toList()
      : _rankPicks(
          seedLists: seedLists,
          forYou: forYou,
          scores: scores,
          artistScore: artistScore,
          allowed: allowed,
          excluded: isExcludedPick,
          newArtistAim: taste.newArtistAim,
        );
  log?.call(
    'quick picks left out ${otherVersionsExcluded.length} other versions of songs heard this week',
  );

  final missingMixSeeds = <(int, String)>[];
  final dailyMixes = _dailyMixes(
    clusters: clusterTaste(listens: listens, weights: artistScore),
    ranked: ranked,
    lastHeard: lastHeard,
    seedLists: seedLists,
    titled: titled,
    isKnown: isKnown,
    allowed: allowed,
    now: now,
    missingSeeds: missingMixSeeds,
  );
  return HomeShelves(
    quickPicks: picks,
    listenAgain: [for (final e in recent.take(12)) e.track],
    mixes: mixes,
    dailyMixes: dailyMixes,
    forgotten: forgotten,
    becauseOf: because,
    discover: uniqueSongs(discover.where(allowed)).take(20).toList(),
    context: uniqueSongs(context.tracks.where(allowed)).take(20).toList(),
    contextBucket: context.bucket,
    topSeed: ranked.isEmpty ? null : ranked.first,
    missingMixSeeds: missingMixSeeds,
  );
}

/// The songs YouTube Music lists beside the songs the person loves, best first.
///
/// A song listed beside several of the songs they love is likelier to suit them than one listed beside a single
/// song, so every list votes for the songs in it: the more the seed is loved and the nearer the top the song stands,
/// the more the vote counts. An artist the person plays adds to the score. Then the list is made to be varied: no
/// artist comes more than twice, and three places in ten are kept for artists the person does not play yet, so
/// that what they like is not all they are offered.
List<Track> _rankPicks({
  required List<SeedList> seedLists,
  required List<Track> forYou,
  required Map<Track, double> scores,
  required Map<String, double> artistScore,
  required bool Function(Track) allowed,
  required bool Function(Track) excluded,
  int? newArtistAim,
  int limit = 24,
}) {
  final scoreOf = {for (final e in scores.entries) e.key.videoId: e.value};
  final seedScores = [for (final list in seedLists) scoreOf[list.seed] ?? 0.0];
  final strongest = seedScores.fold(0.0, (m, v) => v > m ? v : m);
  final votes = <String, double>{};
  final lists = <String, int>{};
  final byId = <String, Track>{};
  void vote(Track t, double weight) {
    byId.putIfAbsent(t.videoId, () => t);
    votes[t.videoId] = (votes[t.videoId] ?? 0) + weight;
  }

  for (final (i, list) in seedLists.indexed) {
    // A seed that is loved less counts for less, but never for nothing
    final weight = strongest <= 0
        ? 1.0
        : (0.3 + 0.7 * seedScores[i] / strongest);
    for (final (position, t) in list.tracks.indexed) {
      if (!allowed(t) || excluded(t) || t.videoId == list.seed) continue;
      vote(t, weight / (1 + position / 8));
      lists[t.videoId] = (lists[t.videoId] ?? 0) + 1;
    }
  }
  // What the native side composed already is a vote too, a small one
  for (final t in forYou) {
    if (allowed(t) && !excluded(t)) vote(t, 0.1);
  }

  final topArtist = artistScore.values.fold(0.0, (m, v) => v > m ? v : m);
  double affinity(Track t) =>
      topArtist <= 0 ? 0 : (artistScore[mainArtist(t.artist)] ?? 0) / topArtist;
  double score(Track t) =>
      votes[t.videoId]! +
      0.35 * affinity(t) +
      // Beside two or more loved songs, by somebody new: the likeliest discovery
      (affinity(t) <= 0 && (lists[t.videoId] ?? 0) >= 2 ? 0.1 : 0);

  final ordered = uniqueSongs(
    byId.values.toList()..sort((a, b) => score(b).compareTo(score(a))),
  );
  final chosen = <Track>[];
  final perArtist = <String, int>{};
  final taken = <String>{};
  bool fits(Track t) =>
      !taken.contains(t.videoId) && (perArtist[mainArtist(t.artist)] ?? 0) < 2;
  void take(Track t) {
    taken.add(t.videoId);
    perArtist.update(mainArtist(t.artist), (n) => n + 1, ifAbsent: () => 1);
    chosen.add(t);
  }

  var newTaken = 0;
  final aim = newArtistAim != null && newArtistAim >= 3 && newArtistAim <= 8 ? newArtistAim : null;
  while (chosen.length < limit) {
    // Places 3, 6 and 9 of every ten by default, or 1 in `aim` with both floor and ceiling when adaptive aim is set.
    final wantNew = aim != null ? chosen.length % aim == aim - 1 : const {2, 5, 8}.contains(chosen.length % 10);
    final overNew = aim != null && topArtist > 0 && newTaken * aim >= chosen.length + 1;
    Track? next;
    if (overNew) {
      next = ordered.where((t) => fits(t) && affinity(t) > 0.05).firstOrNull;
    } else if (wantNew) {
      next = ordered.where((t) => fits(t) && affinity(t) <= 0.05).firstOrNull;
    }
    next ??= ordered.where(fits).firstOrNull;
    if (next == null) break;
    if (affinity(next) <= 0.05) newTaken++;
    take(next);
  }
  return chosen;
}

/// A mix for every taste of the person's (see [clusterTaste]): two songs they know for every one they do not, in an
/// order that changes each day.
List<DailyMix> _dailyMixes({
  required List<TasteCluster> clusters,
  required List<Track> ranked,
  required Map<String, DateTime> lastHeard,
  required List<SeedList> seedLists,
  required Track? Function(String) titled,
  required bool Function(Track) isKnown,
  required bool Function(Track) allowed,
  required DateTime now,
  List<(int, String)>? missingSeeds,
}) {
  final day = now.year * 10000 + now.month * 100 + now.day;
  final everyTaste = {for (final c in clusters) ...c.artists};
  final mixes = <DailyMix>[];
  for (final (i, cluster) in clusters.indexed) {
    final members = cluster.artists.toSet();
    bool inTaste(Track t) => members.contains(mainArtist(t.artist));

    // What they know: the songs of the group they love most, leaving out the last two days
    // Counted in whole days, so that the mix does not change as the day goes on
    final recentCut = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(const Duration(days: 2));
    var known = ranked.where(inTaste).toList();
    final rested = known
        .where((t) => !(lastHeard[t.videoId]?.isAfter(recentCut) ?? false))
        .toList();
    if (rested.length >= 6) known = rested;

    // What they do not: beside the songs of this group in the lists YouTube Music kept, or by its artists; not by
    // an artist of another group, whose songs belong to another mix
    final fresh = <Track>[];
    var hasSeedInCluster = false;
    for (final list in seedLists) {
      final seed = titled(list.seed);
      final fromTaste = seed != null && inTaste(seed);
      if (fromTaste) hasSeedInCluster = true;
      for (final t in list.tracks) {
        final artist = mainArtist(t.artist);
        final elsewhere =
            everyTaste.contains(artist) && !members.contains(artist);
        if (allowed(t) &&
            !isKnown(t) &&
            !elsewhere &&
            (fromTaste || inTaste(t))) {
          fresh.add(t);
        }
      }
    }
    if (!hasSeedInCluster && missingSeeds != null) {
      final topSong = known.where((t) => !t.isLocal).firstOrNull;
      if (topSong != null) missingSeeds.add((i + 1, topSong.videoId));
    }

    final random = Random(day * 31 + i);
    final familiar = _dailyPick(known.take(24), random, 16);
    final unknown = _dailyPick(uniqueSongs(fresh).take(16), random, 8);
    final tracks = <Track>[];
    final perArtist = <String, int>{};
    void add(Track? t) {
      if (t == null) return;
      final artist = mainArtist(t.artist);
      if ((perArtist[artist] ?? 0) >= 4 ||
          tracks.any((k) => k.videoId == t.videoId)) {
        return;
      }
      perArtist[artist] = (perArtist[artist] ?? 0) + 1;
      tracks.add(t);
    }

    // Two they know, then one they do not
    var knownAt = 0;
    var unknownAt = 0;
    while (knownAt < familiar.length || unknownAt < unknown.length) {
      for (var k = 0; k < 2 && knownAt < familiar.length; k++) {
        add(familiar[knownAt++]);
      }
      if (unknownAt < unknown.length) add(unknown[unknownAt++]);
    }
    if (tracks.length < 6) continue;
    mixes.add(
      DailyMix(
        number: mixes.length + 1,
        artists: [
          for (final key in cluster.artists)
            displayArtist(
              ranked.firstWhere((t) => mainArtist(t.artist) == key).artist,
            ),
        ],
        tracks: tracks,
      ),
    );
  }
  return mixes;
}

/// [count] of the songs of [pool], mixed in an order that is the same all day: the pool is put in a fixed order first,
/// so that the order it came in does not matter.
List<Track> _dailyPick(Iterable<Track> pool, Random random, int count) =>
    (pool.toList()
          ..sort((a, b) => a.videoId.compareTo(b.videoId))
          ..shuffle(random))
        .take(count)
        .toList();
