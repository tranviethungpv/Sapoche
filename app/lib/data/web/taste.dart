import 'dart:collection' show Queue;
import 'dart:math';

import '../models.dart';
import 'music_region.dart';
import 'wire.dart';

/// A song with the moment something happened to it: it was heard, liked or left after a few seconds. [weight] is how
/// much it counts (see [ListenSource.weight]).
class Stamped {
  const Stamped(this.track, this.at, [this.weight = 1.0]);

  final TrackRef track;
  final int at;
  final double weight;
}

/// Remembers which songs of the queue were put there by autoplay or from a shelf, so a listen can say where it came
/// from. A song put on the queue by hand is forgotten here, because [ListenSource.chosen] is what is left. Only the
/// latest [keep] songs are kept. Dart counterpart of `ListenSources` in `ListenSource.kt`.
class ListenSources {
  ListenSources({this.keep = 400});

  final int keep;
  // Insertion order is the order they were marked in
  final _marked = <String, String>{};

  /// Called after [mark] changes the table.
  void Function()? onChange;

  void mark(Iterable<String> ids, String source) {
    var changed = false;
    for (final id in ids) {
      final removed = _marked.remove(id);
      if (source != ListenSource.chosen) {
        _marked[id] = source;
        changed = true;
      } else if (removed != null) {
        changed = true;
      }
    }
    while (_marked.length > keep) {
      _marked.remove(_marked.keys.first);
      changed = true;
    }
    if (changed) onChange?.call();
  }

  /// Encodes the table as `videoId\tsource` lines, oldest first, for lightweight persistence across restarts.
  String encode() => [for (final e in _marked.entries) '${e.key}\t${e.value}'].join('\n');

  /// Restores entries encoded by [encode]; ignores malformed lines and keeps at most [keep]. Returns how many were restored.
  int restore(String text) {
    for (final line in text.split('\n')) {
      final tab = line.indexOf('\t');
      if (tab <= 0 || tab >= line.length - 1) continue;
      final id = line.substring(0, tab).trim();
      final source = line.substring(tab + 1).trim();
      if (id.isEmpty || source.isEmpty || source == ListenSource.chosen) continue;
      _marked.remove(id);
      _marked[id] = source;
    }
    while (_marked.length > keep) {
      _marked.remove(_marked.keys.first);
    }
    return _marked.length;
  }

  /// The source of [videoId]. In a room, [item] is the queue item playing and [you] this device's public id: what
  /// autoplay put there and what others put there say so themselves.
  String of(String videoId, {QueueEntry? item, String? you}) {
    if (item != null) {
      if (item.auto) return ListenSource.auto;
      if (you != null && item.addedBy != you) return ListenSource.roomOther;
    }
    return _marked[videoId] ?? ListenSource.chosen;
  }
}

/// How much an artist is loved: [key] is [Taste.artistKey], [label] the name as it is written.
class ArtistScore {
  const ArtistScore(this.key, this.label, this.score);

  final String key;
  final String label;
  final double score;
}

/// Songs and artists the person asked not to be offered, by video id and by [Taste.artistKey].
class Blocklist {
  const Blocklist({this.songs = const {}, this.artists = const {}});

  final Set<String> songs;
  final Set<String> artists;

  bool allows(TrackRef track) => !songs.contains(track.videoId) && !artists.contains(Taste.artistKey(track.artist));
}

/// What the listening says about a person's taste: how much each song and each artist is loved, from what was heard (a
/// point each), liked (more) and left after a few seconds (less than nothing), all counting for less as they get older.
/// Nothing leaves the browser and nothing needs the network; it only reads what the library keeps. Dart counterpart of
/// `Taste.kt` and `Taste.swift`.
class Taste {
  Taste({
    required List<Stamped> heard,
    required List<Stamped> liked,
    required List<Stamped> skipped,
    required this.now,
    int Function(int at)? hourOf,
    this.quietSongs = const {},
    this.quietArtists = const {},
  }) : _heard = heard,
       _hourOf = hourOf ?? _localHour {
    // What each song was heard, all listens together: an artist gets less for each listen of the same song
    final heardOf = <String, double>{};
    final others = <(TrackRef, double)>[];
    void add(List<Stamped> list, double weight, int halfLifeMs, {required bool listens}) {
      for (final s in list) {
        if (quietSongs.contains(s.track.videoId)) continue;
        final value = weight * s.weight * _decay(now - s.at, halfLifeMs);
        _songs.update(s.track.videoId, (v) => v + value, ifAbsent: () => value);
        _tracks.putIfAbsent(s.track.videoId, () => s.track);
        _labels.putIfAbsent(artistKey(s.track.artist), () => artistLabel(s.track.artist));
        if (listens) {
          heardOf.update(s.track.videoId, (v) => v + value, ifAbsent: () => value);
        } else {
          others.add((s.track, value));
        }
      }
    }

    add(heard, _heardWeight, _playHalfLifeMs, listens: true);
    add(liked, _likedWeight, _likeHalfLifeMs, listens: false);
    add(skipped, _skippedWeight, _playHalfLifeMs, listens: false);
    for (final s in skipped) {
      if (quietSongs.contains(s.track.videoId)) continue;
      _skippedSongsPerArtist.putIfAbsent(artistKey(s.track.artist), () => {}).add(s.track.videoId);
    }
    // A guest of a song counts for a share of it, only when the person also hears them as the first artist: a word of a
    // band's name ("Mumford & Sons") is never taken for an artist
    final firsts = _labels.keys.toSet();
    void credit(TrackRef track, double value) {
      final keys = artistKeys(track.artist);
      _artists.update(keys.first, (v) => v + value, ifAbsent: () => value);
      for (final key in keys.skip(1)) {
        if (firsts.contains(key)) _artists.update(key, (v) => v + value * featured, ifAbsent: () => value * featured);
      }
    }

    for (final MapEntry(:key, :value) in heardOf.entries) {
      credit(_tracks[key]!, diminished(value));
    }
    for (final (track, value) in others) {
      credit(track, value);
    }
    for (final key in quietArtists) {
      if (_artists.containsKey(key)) _artists[key] = 0.0;
    }
  }

  /// Songs the person asked not to count: whatever happened to them is left out.
  final Set<String> quietSongs;

  /// Artists (by [artistKey]) the person wants fewer suggestions of: their score is nothing, and they are never a seed or
  /// offered to a room.
  final Set<String> quietArtists;

  /// The person asked for fewer suggestions of this artist.
  bool isQuiet(String artist) => quietArtists.contains(artistKey(artist));

  final List<Stamped> _heard;
  final int now;
  final int Function(int at) _hourOf;
  final _songs = <String, double>{};
  final _artists = <String, double>{};
  final _skippedSongsPerArtist = <String, Set<String>>{};
  final _tracks = <String, TrackRef>{};
  final _labels = <String, String>{};

  /// How much the song is loved: below nothing when it was left more than it was heard; 0 for a song never met.
  double songScore(String videoId) => _songs[videoId] ?? 0.0;

  /// How much the artist is loved, as [songScore] is for a song.
  double artistScore(String artist) => _artists[artistKey(artist)] ?? 0.0;

  /// The most an artist is loved; 0 or less when no artist is loved.
  double get strongestArtist => _artists.values.fold(0.0, (m, v) => v > m ? v : m);

  /// The [limit] artists with the highest score, the highest first.
  List<ArtistScore> artistScores({int limit = maxArtists}) {
    final all = _artists.entries.toList()
      ..sort((a, b) {
        final byValue = b.value.compareTo(a.value);
        return byValue != 0 ? byValue : a.key.compareTo(b.key);
      });
    return [for (final e in all.take(limit)) ArtistScore(e.key, _labels[e.key] ?? '', e.value)];
  }

  /// The scores of the [limit] songs that count most, either way: what is loved and what is left again and again.
  Map<String, double> songScores({int limit = maxSongs}) {
    final all = _songs.entries.toList()
      ..sort((a, b) {
        final byValue = b.value.abs().compareTo(a.value.abs());
        return byValue != 0 ? byValue : a.key.compareTo(b.key);
      });
    return {for (final e in all.take(limit)) e.key: e.value};
  }

  /// The artist has been listened to, or liked, enough to be known.
  bool knows(String artist) => (_artists[artistKey(artist)] ?? 0.0) >= known;

  /// The artist's songs were left lately more than they were heard, across at least two distinct songs.
  bool dislikes(String artist) {
    final key = artistKey(artist);
    return (_artists[key] ?? 0.0) <= disliked && (_skippedSongsPerArtist[key]?.length ?? 0) >= 2;
  }

  /// The song was left enough lately that it should not be offered.
  bool rejects(String videoId) => songScore(videoId) < dropBelow;

  /// The songs suggestions are built from, up to [count]: the best loved, one per artist where there are enough artists,
  /// so the mix is not all one voice. A song of an artist that is disliked or blocked is never one. The better half are
  /// always the best loved; the rest take turns, a few more each day, among the next best loved, so the suggestions do
  /// not stay the same day after day. In the order of how much they are loved.
  List<String> seeds(int count, [Blocklist block = const Blocklist()]) {
    final ranked = offer(count * seedPool, block);
    if (ranked.length <= count) return [for (final t in ranked) t.videoId];
    final kept = (count + 1) ~/ 2;
    final rest = ranked.sublist(kept);
    final turning = count - kept;
    // `%` of Dart is never negative; the day is counted from the epoch like `floorDiv`
    final start = (dayOf(now, DateTime.fromMillisecondsSinceEpoch(now).timeZoneOffset.inMilliseconds) * turning) % rest.length;
    final turned = [for (var i = 0; i < turning; i++) (start + i) % rest.length]..sort();
    return [for (final t in ranked.take(kept)) t.videoId, for (final i in turned) rest[i].videoId];
  }

  /// The songs the person offers a room's autoplay to start from: [seeds] as they are (songs of files, and of artists
  /// disliked or blocked, are never one).
  List<TrackRef> offer(int count, [Blocklist block = const Blocklist()]) {
    final ranked = <(TrackRef, double)>[];
    for (final e in _songs.entries) {
      // A song from a file on the device has no radio to ask for: it tells what is liked, but is never a seed
      if (e.value < minSeed || e.key.startsWith(Track.localPrefix)) continue;
      final track = _tracks[e.key];
      if (track != null && block.allows(track) && !dislikes(track.artist) && !isQuiet(track.artist)) ranked.add((track, e.value));
    }
    ranked.sort((a, b) {
      final byValue = b.$2.compareTo(a.$2);
      return byValue != 0 ? byValue : a.$1.videoId.compareTo(b.$1.videoId);
    });
    final picked = <String, TrackRef>{};
    final perArtist = <String, int>{};
    for (var cap = 1; cap <= 2; cap++) {
      for (final (track, _) in ranked) {
        if (picked.length >= count) break;
        final key = artistKey(track.artist);
        if (picked.containsKey(track.videoId) || (perArtist[key] ?? 0) >= cap) continue;
        picked[track.videoId] = track;
        perArtist.update(key, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    return picked.values.toList();
  }

  /// The songs the person plays at this time of day ([bucket], see [bucketOf]), most played first, up to [count], one per
  /// artist; empty until enough was heard at that time for it to mean something.
  List<TrackRef> contextSeeds(String bucket, [Blocklist block = const Blocklist(), int count = 2]) {
    final since = now - _contextWindowMs;
    final inBucket = _heard.where((s) => s.at >= since && !quietSongs.contains(s.track.videoId) && bucketOf(_hourOf(s.at)) == bucket).toList();
    if (inBucket.length < minContext) return const [];
    final plays = <String, double>{};
    final seen = <String, TrackRef>{};
    for (final s in inBucket) {
      final value = _decay(now - s.at, _playHalfLifeMs);
      plays.update(s.track.videoId, (v) => v + value, ifAbsent: () => value);
      seen.putIfAbsent(s.track.videoId, () => s.track);
    }
    final ids = plays.keys.toList()
      ..sort((a, b) {
        final byPlays = plays[b]!.compareTo(plays[a]!);
        return byPlays != 0 ? byPlays : a.compareTo(b);
      });
    final picked = <TrackRef>[];
    final artistsTaken = <String>{};
    for (final id in ids) {
      final track = seen[id]!;
      if (picked.length >= count) break;
      if (id.startsWith(Track.localPrefix) ||
          !block.allows(track) ||
          isQuiet(track.artist) ||
          rejects(id) ||
          !artistsTaken.add(artistKey(track.artist))) {
        continue;
      }
      picked.add(track);
    }
    return picked;
  }

  /// The songs heard last, the latest first, one per artist, up to [count]: what autoplay starts from once the radio of the
  /// chosen song has nothing left. Not those of [skip], nor a song left more than heard, asked not to count or blocked.
  List<TrackRef> recentSeeds(Set<String> skip, {Blocklist block = const Blocklist(), required int count}) {
    final picked = <TrackRef>[];
    final artistsTaken = <String>{};
    for (final s in _heard.toList()..sort((a, b) => b.at.compareTo(a.at))) {
      if (picked.length >= count) break;
      final track = s.track;
      if (skip.contains(track.videoId) ||
          track.videoId.startsWith(Track.localPrefix) ||
          songScore(track.videoId) <= 0 ||
          !block.allows(track) ||
          dislikes(track.artist) ||
          isQuiet(track.artist) ||
          !artistsTaken.add(artistKey(track.artist))) {
        continue;
      }
      picked.add(track);
    }
    return picked;
  }

  static const _heardWeight = 1.0;
  static const _likedWeight = 2.5;
  static const _skippedWeight = -1.2;
  static const _playHalfLifeMs = 21 * 24 * 60 * 60 * 1000;
  static const _likeHalfLifeMs = 90 * 24 * 60 * 60 * 1000;
  static const known = 0.5;
  static const disliked = -2.0;
  /// A song below this score is left out of suggestions; a single old skip decays past it.
  static const dropBelow = -0.8;
  static const minSeed = 0.5;
  static const _contextWindowMs = 60 * 24 * 60 * 60 * 1000;
  static const minContext = 5;
  static const maxArtists = 60;
  static const maxSongs = 800;

  /// The share of a song a guest artist of it gets ("A feat. B": B).
  static const featured = 0.5;

  /// What a listen left before [half] percent of the song counts for, against one heard further.
  static const partial = 0.5;
  static const half = 50;

  /// What a listen counts for by how much of the song played ([playedPct]): [partial] when it was left before half of it,
  /// whole when it went further or that is not known (it still plays, or it was heard before this was kept).
  static double share(int? playedPct) => playedPct != null && playedPct < half ? partial : 1.0;

  /// The share of a song of [durationMs] that [playedMs] of it make, in percent up to 100; null when its length is not
  /// known.
  static int? playedPct(int playedMs, int durationMs) => durationMs <= 0 ? null : (playedMs * 100 ~/ durationMs).clamp(0, 100);

  /// The seeds take turns among this many times as many songs.
  static const seedPool = 3;
  static const _dayMs = 24 * 60 * 60 * 1000;

  /// The day [at] falls on, counted from the epoch on a clock [offsetMs] ahead of UTC: a new one begins at the person's
  /// midnight.
  static int dayOf(int at, int offsetMs) => ((at + offsetMs) / _dayMs).floor();

  /// What the listens of one song add to its artist: each listen after the first adds less, so one song played over and
  /// over does not make the artist the person's favourite.
  static double diminished(double heard) => heard <= 1.0 ? heard : 1.0 + log(heard);

  /// The parts of a day, for the mix that suits the time: morning, afternoon, evening and night.
  static const buckets = ['morning', 'afternoon', 'evening', 'night'];

  static String bucketOf(int hour) => switch (hour) {
    >= 5 && <= 10 => 'morning',
    >= 11 && <= 16 => 'afternoon',
    >= 17 && <= 21 => 'evening',
    _ => 'night',
  };

  static double _decay(int ageMs, int halfLifeMs) => pow(0.5, max(ageMs, 0) / halfLifeMs).toDouble();

  static int _localHour(int at) => DateTime.fromMillisecondsSinceEpoch(at).hour;

  static final _channelSuffix = RegExp(r'\s*(?:-\s*topic|vevo|official(?:\s+channel)?)$', caseSensitive: false);
  // `\b` knows only ASCII letters in a browser, so "và" is told by the spaces around it instead
  static final _artistSplit = RegExp(r'\s*(?:,|&|\bx\b|\bfeat\.?|\bft\.?|\s+và\s+|\band\b)\s*', caseSensitive: false);
  static final _punctuation = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

  /// The first artist of a credit like "A, B & C" as it is written, without "- Topic", "VEVO" or "Official".
  static String artistLabel(String credit) {
    final text = credit.trim().replaceAll(_channelSuffix, '');
    final split = _artistSplit.firstMatch(text);
    final first = split == null ? text : text.substring(0, split.start);
    return first.replaceAll(_channelSuffix, '').trim();
  }

  /// What tells one artist from another: the first artist of a credit in plain lower-case letters (as the UI does).
  static String artistKey(String credit) => _keyOf(artistLabel(credit));

  /// Every artist of a credit like "A feat. B & C" as [artistKey] gives them, the first ([artistKey]) first, each once.
  static List<String> artistKeys(String credit) {
    final keys = [artistKey(credit)];
    for (final part in credit.trim().replaceAll(_channelSuffix, '').split(_artistSplit).skip(1)) {
      final key = _keyOf(part.replaceAll(_channelSuffix, '').trim());
      if (key.isNotEmpty && !keys.contains(key)) keys.add(key);
    }
    return keys;
  }

  static String _keyOf(String label) => label.toLowerCase().replaceAll(_punctuation, ' ').trim();
}

/// Turns the songs YouTube lists beside a few seed songs into one list worth offering. YouTube's related lists hold
/// hour-long mixes and full albums beside songs, and songs the person already knows.
abstract final class Suggestions {
  /// Songs shorter or longer than this are left out: what is left is mostly music.
  static const minMs = 60000;
  static const maxMs = 600000;

  static bool isSong(TrackRef track) => track.durMs >= minMs && track.durMs <= maxMs;

  /// One list from several [lists], taking a song from each in turn so no seed crowds out the others. Songs in
  /// [exclude], other versions of them and of songs taken already (see [songKey]), repeats, non-songs and what [allow]
  /// refuses are dropped; [version] hears of each other version left out. At most [limit] come back.
  static List<TrackRef> mix(
    List<List<TrackRef>> lists,
    Set<String> exclude,
    int limit, [
    bool Function(TrackRef track)? allow,
    void Function()? version,
    Set<String> excludeKeys = const {},
  ]) {
    final seen = {...exclude};
    final keys = {..._keysOf(lists, exclude), ...excludeKeys};
    final result = <TrackRef>[];
    final queues = [
      for (final list in lists) list.where((t) => isSong(t) && (allow?.call(t) ?? true)).toList(),
    ];
    final at = List.filled(queues.length, 0);
    bool anyLeft() {
      for (var i = 0; i < queues.length; i++) {
        if (at[i] < queues[i].length) return true;
      }
      return false;
    }

    while (result.length < limit && anyLeft()) {
      for (var i = 0; i < queues.length; i++) {
        while (at[i] < queues[i].length) {
          final track = queues[i][at[i]++];
          if (!seen.add(track.videoId)) continue;
          if (!keys.add(songKey(track))) {
            version?.call();
            continue;
          }
          result.add(track);
          break;
        }
        if (result.length >= limit) break;
      }
    }
    return result;
  }

  /// At most this many songs of one artist in a list of suggestions.
  static const maxPerArtist = 2;

  /// Of every ten songs, these come from artists the person does not know yet (the rest from ones they do).
  static const _newArtistSlots = {2, 5, 8};

  /// Of every five songs, the last is for an artist the person does not know yet.
  static const _strangerEvery = 5;
  static const _aimMinSongs = 20;

  /// Position counts for less the further down the radio's list a song stands: half as much at the eighth place.
  static const _positionSpan = 8.0;

  /// How much knowing the artist adds to a song's score, as a share of the artist loved most.
  static const _affinityWeight = 0.35;

  /// How much fitting the listening context's music region adds to a song's score (A5).
  static const contextWeight = 0.45;

  /// Bonus for songs by an artist present in the current listening context (seed / playlist).
  static const contextArtistWeight = 0.20;

  /// Radio positions before this get full artist affinity; from [affinityReachEnd] onward, none (A1).
  static const affinityReachStart = 16;
  static const affinityReachEnd = 28;

  /// Weight of artist affinity by radio position: 1 before [affinityReachStart], tapering linearly to 0 at [affinityReachEnd].
  static double affinityReach(int pos) {
    if (pos < affinityReachStart) return 1.0;
    if (pos >= affinityReachEnd) return 0.0;
    return (affinityReachEnd - pos) / (affinityReachEnd - affinityReachStart);
  }

  /// Of every five songs autoplay gives, at most one is a song the person heard this week ([familiar]), and never the first.
  static const _familiarEvery = 5;

  /// How much a song heard this week must be loved (a like, or a few listens) to be given again by autoplay.
  static const familiarMin = 2.0;

  /// The songs of [heardThisWeek] autoplay may give again: loved at least [familiarMin] and not heard in [heardLately], so
  /// a radio holds a few songs the person knows and loves, as YouTube Music's and Spotify's do.
  static Set<String> familiar(Set<String> heardThisWeek, Set<String> heardLately, Taste taste) =>
      {for (final id in heardThisWeek) if (!heardLately.contains(id) && taste.songScore(id) >= familiarMin) id};

  /// Songs autoplay gave that were left before they counted, in a row, after which it goes back to the song the person chose.
  static const goBackAfterSkips = 2;

  /// How many of [played] (autoplay's songs, the latest first) were left before they counted, in a row from the latest.
  static int skipStreak(List<String> played, Set<String> heard) => played.takeWhile((id) => !heard.contains(id)).length;

  /// The songs personal autoplay carries on from: [anchor], the song the person chose, and the latest of [played]
  /// (autoplay's songs after it, the latest first) that was [heard], so the music does not drift away a little more with
  /// each round. After [goBackAfterSkips] songs left in a row, [anchor] alone: that way was not to the person's taste.
  static List<String> carryOnSeeds(String anchor, List<String> played, Set<String> heard) {
    if (skipStreak(played, heard) >= goBackAfterSkips) return [anchor];
    final last = played.where(heard.contains).firstOrNull;
    return [anchor, if (last != null && last != anchor) last];
  }

  /// The seeds of a room's autoplay ([seeds], the last song first, see `Queues.seeds` and `Queues.blend`) without the last
  /// song when it is one of autoplay's and the room left [goBackAfterSkips] of autoplay's songs in a row ([played], the
  /// latest first, were not [heard] on this device): the other seeds lead back to what the members chose and offered. The
  /// seeds as they are when none would be left.
  static List<String> roomSeeds(List<String> seeds, List<String> played, Set<String> heard) =>
      seeds.length > 1 && played.isNotEmpty && seeds.first == played.first && skipStreak(played, heard) >= goBackAfterSkips
          ? seeds.sublist(1)
          : seeds;

  /// Votes for each song (by [songKey]) across several radio [lists] weighted by [weights]: each radio adds
  /// `w / (1 + pos / _positionSpan)` for the song's first appearance in that radio. For a single radio with weight 1.0,
  /// the vote of each song equals `1 / (1 + index / _positionSpan)`.
  static (Map<String, double>, Map<String, int>) vote(
    List<List<TrackRef>> lists,
    List<double> weights, {
    Set<String> exclude = const {},
    Set<String> excludeKeys = const {},
    bool Function(TrackRef track)? allow,
  }) {
    final blockedKeys = {..._keysOf(lists, exclude), ...excludeKeys};
    final votes = <String, double>{};
    final counts = <String, int>{};
    for (var r = 0; r < lists.length; r++) {
      final w = r < weights.length ? weights[r] : 1.0;
      final seenInRadio = <String>{};
      var pos = 0;
      for (final track in lists[r]) {
        if (!isSong(track) || !(allow?.call(track) ?? true) || exclude.contains(track.videoId)) continue;
        final key = songKey(track);
        if (blockedKeys.contains(key) || !seenInRadio.add(key)) continue;
        votes.update(key, (v) => v + w / (1 + pos / _positionSpan), ifAbsent: () => w / (1 + pos / _positionSpan));
        counts.update(key, (c) => c + 1, ifAbsent: () => 1);
        pos++;
      }
    }
    return (votes, counts);
  }

  /// The earliest position of each song (by [songKey]) across [lists], for position-capped affinity (A1).
  static Map<String, int> bestPositions(
    List<List<TrackRef>> lists, {
    Set<String> exclude = const {},
    Set<String> excludeKeys = const {},
    bool Function(TrackRef track)? allow,
  }) {
    final blockedKeys = {..._keysOf(lists, exclude), ...excludeKeys};
    final best = <String, int>{};
    for (final list in lists) {
      final seenInRadio = <String>{};
      var pos = 0;
      for (final track in list) {
        if (!isSong(track) || !(allow?.call(track) ?? true) || exclude.contains(track.videoId)) continue;
        final key = songKey(track);
        if (blockedKeys.contains(key) || !seenInRadio.add(key)) continue;
        final prev = best[key];
        if (prev == null || pos < prev) best[key] = pos;
        pos++;
      }
    }
    return best;
  }

  /// [list], a radio's songs in the order YouTube gives them, put in the order that suits this person: the nearer the top
  /// the better (or the combined [votes] across several radios), plus a little for songs by artists they love. A song
  /// below [Taste.dropBelow] is dropped, every fifth place is kept for an artist they do not know yet if the list has
  /// one, no artist comes more than [maxPerArtist] times, and no more than one of five songs is one of [familiar].
  /// The order is the same whenever the same list and the same taste are given.
  /// Adaptive new-artist target (1 in `every`, clamped 3..8) derived from 30d auto/shelf listen vs skip rates.
  static ({int every, int newHeardPct, int knownHeardPct, int total, bool enough}) newArtistAim({
    required List<(String artist, int at, String? source)> heard,
    required List<(String artist, int at, String? source)> skipped,
    required int now,
  }) {
    final since = now - 30 * 24 * 60 * 60 * 1000;
    final firstSeen = <String, int>{};
    for (final (artist, at, _) in heard) {
      final key = Taste.artistKey(artist);
      final prev = firstSeen[key];
      if (prev == null || at < prev) firstSeen[key] = at;
    }
    var newHeard = 0, newSkipped = 0, knownHeard = 0, knownSkipped = 0;
    for (final (artist, at, source) in heard) {
      if (at < since || (source != ListenSource.auto && source != ListenSource.shelf)) continue;
      final first = firstSeen[Taste.artistKey(artist)];
      if (first == at) {
        newHeard++;
      } else {
        knownHeard++;
      }
    }
    for (final (artist, at, source) in skipped) {
      if (at < since || (source != ListenSource.auto && source != ListenSource.shelf)) continue;
      final first = firstSeen[Taste.artistKey(artist)];
      if (first == null || first >= at) {
        newSkipped++;
      } else {
        knownSkipped++;
      }
    }
    final total = newHeard + newSkipped + knownHeard + knownSkipped;
    final newDen = newHeard + newSkipped;
    final knownDen = knownHeard + knownSkipped;
    final newPct = newDen == 0 ? 0 : (newHeard * 100.0 / newDen).truncate();
    final knownPct = knownDen == 0 ? 0 : (knownHeard * 100.0 / knownDen).truncate();
    if (total < _aimMinSongs) {
      return (every: _strangerEvery, newHeardPct: newPct, knownHeardPct: knownPct, total: total, enough: false);
    }
    final pNew = (newHeard + 2.0) / (newDen + 4.0);
    final pKnown = (knownHeard + 2.0) / (knownDen + 4.0);
    final share = (0.20 * (pNew / pKnown)).clamp(1.0 / 8.0, 1.0 / 3.0);
    final every = (1.0 / share).round().clamp(3, 8);
    return (every: every, newHeardPct: newPct, knownHeardPct: knownPct, total: total, enough: true);
  }

  /// How much of a room's taste counts beside this device's own when it ranks songs for the room (G9).
  static const groupShare = 0.5;

  /// How much of the room likes each artist, from the artists of the songs each member shared ([members], one list per
  /// member): the share of members who offered it, scaled so the most shared artist is 1. Every member weighs the same,
  /// however many songs they shared. Empty when nobody shared anything.
  static Map<String, double> groupTaste(List<List<String>> members) {
    final counts = <String, int>{};
    for (final artists in members) {
      for (final key in {for (final a in artists) Taste.artistKey(a)}) {
        if (key.isNotEmpty) counts[key] = (counts[key] ?? 0) + 1;
      }
    }
    if (counts.isEmpty) return const {};
    final most = counts.values.reduce((a, b) => a > b ? a : b);
    return {for (final e in counts.entries) e.key: e.value / most};
  }

  static List<TrackRef> rank(
    List<TrackRef> list,
    Taste taste, [
    Set<String> familiar = const {},
    Map<String, double> votes = const {},
    int strangerEvery = _strangerEvery,
    Map<String, int> bestPos = const {},
    ContextProfile? context,
    String Function(TrackRef track)? regionOf,
    bool strictOffContext = false,
    Set<String> contextArtists = const {},
    double unknownFit = 0.5,
    // How many songs of [familiar] may come in each [_familiarEvery]: more when the person asked for what they know (G12).
    int familiarShare = 1,
    // How much the fondness for an artist counts: half when the person asked for what is new (G12).
    double affinityScale = 1.0,
    // What the room likes ([groupTaste]): half of how much an artist counts, the other half being this device's own taste (G9).
    Map<String, double> group = const {},
  ]) {
    final strongest = taste.strongestArtist;
    final hasContext = context != null && context.hasProfile && regionOf != null;
    final isPure = hasContext && context.pure;
    double own(TrackRef t) => strongest <= 0 ? 0.0 : (taste.artistScore(t.artist) / strongest).clamp(0.0, 1.0);
    double affinity(TrackRef t) =>
        group.isEmpty ? own(t) : (1 - groupShare) * own(t) + groupShare * (group[Taste.artistKey(t.artist)] ?? 0.0);
    double base(int i, TrackRef t) => votes[songKey(t)] ?? (1 / (1 + i / _positionSpan));
    int posOf(int i, TrackRef t) => bestPos[songKey(t)] ?? i;
    double fitOf(TrackRef t) => hasContext ? context.fit(regionOf(t), unknownFit: unknownFit) : 1.0;
    double contextArtistBonus(TrackRef t) =>
        contextArtists.isNotEmpty && contextArtists.contains(Taste.artistKey(t.artist)) ? contextArtistWeight : 0.0;
    final ordered = [
      for (final (i, t) in list.indexed)
        if (!taste.rejects(t.videoId))
          () {
            final reach = affinityReach(posOf(i, t));
            final fit = fitOf(t);
            final aff = affinity(t);
            final artistBoost = contextArtistBonus(t);
            final score = hasContext
                ? base(i, t) + contextWeight * fit + _affinityWeight * affinityScale * aff * fit * reach + artistBoost
                : base(i, t) + _affinityWeight * affinityScale * aff * reach + artistBoost;
            return (index: i, track: t, score: score, reach: reach, fit: fit);
          }(),
    ]..sort((a, b) {
        final byScore = b.score.compareTo(a.score);
        return byScore != 0 ? byScore : a.index.compareTo(b.index);
      });
    final taken = <String>{};
    final perArtist = <String, int>{};
    final result = <TrackRef>[];
    var familiarTaken = 0;
    var strangersTaken = 0;
    var offTaken = 0;
    // Past the share of familiar songs only when nothing else is left: a few songs are better than none
    bool fits(TrackRef t, {bool capped = true}) =>
        !taken.contains(t.videoId) &&
        (perArtist[Taste.artistKey(t.artist)] ?? 0) < maxPerArtist &&
        (!capped || !familiar.contains(t.videoId) || familiarTaken < familiarShare * ((result.length + _familiarEvery - 1) ~/ _familiarEvery));
    bool fitsContext(({int index, TrackRef track, double score, double reach, double fit}) c) {
      if (!fits(c.track)) return false;
      if (!isPure || c.fit >= 0.5) return true;
      if (strictOffContext || result.length < 3) return false;
      return offTaken < (result.length + 1) ~/ 10;
    }

    while (true) {
      final wantStranger = result.length % strangerEvery == strangerEvery - 1;
      final overStranger = strongest > 0 && strangersTaken * strangerEvery > result.length + 1;
      var next = (overStranger ? ordered.where((e) => fitsContext(e) && taste.knows(e.track.artist) && e.reach >= 1.0 && (!isPure || e.fit >= 0.5)).firstOrNull : null) ??
          (wantStranger ? ordered.where((e) => fitsContext(e) && !taste.knows(e.track.artist) && !taste.isQuiet(e.track.artist) && (!isPure || e.fit >= 0.5)).firstOrNull : null);
      next ??= ordered.where(fitsContext).firstOrNull;
      if (isPure) next ??= ordered.where((e) => fits(e.track, capped: false) && e.fit >= 0.5).firstOrNull;
      next ??= ordered.where((e) => fits(e.track, capped: true)).firstOrNull;
      next ??= ordered.where((e) => fits(e.track, capped: false)).firstOrNull;
      if (next == null) break;
      taken.add(next.track.videoId);
      perArtist.update(Taste.artistKey(next.track.artist), (n) => n + 1, ifAbsent: () => 1);
      if (familiar.contains(next.track.videoId)) familiarTaken++;
      if (!taste.knows(next.track.artist)) strangersTaken++;
      if (isPure && next.fit < 0.5) offTaken++;
      result.add(next.track);
    }
    return result;
  }

  /// What the person should be offered, or nothing from artists they asked not to hear or left again and again.
  static bool welcome(TrackRef track, Taste taste, Blocklist block) =>
      isSong(track) && block.allows(track) && !taste.dislikes(track.artist);

  /// The suggestions of the seeds ([lists], best loved seed first) as one list: songs by artists the person knows, with a
  /// few by artists they do not know in between, so the list is mostly what they like and a little of what they might.
  /// Songs in [exclude] and what is not [welcome] are left out, and no artist comes more than [maxPerArtist] times. At
  /// most [limit] come back.
  static List<TrackRef> compose(
    List<List<TrackRef>> lists,
    Taste taste,
    Blocklist block,
    Set<String> exclude,
    int limit, {
    Set<String> excludeKeys = const {},
    int? strangerEvery,
  }) {
    final welcomed = [for (final list in lists) list.where((t) => welcome(t, taste, block)).toList()];
    final known = Queue.of(_turns([for (final list in welcomed) list.where((t) => taste.knows(t.artist)).toList()]));
    final fresh = Queue.of(_turns([for (final list in welcomed) list.where((t) => !taste.knows(t.artist) && !taste.isQuiet(t.artist)).toList()]));
    final seen = {...exclude};
    final keys = {..._keysOf(lists, exclude), ...excludeKeys};
    final perArtist = <String, int>{};
    TrackRef? take(Queue<TrackRef> queue) {
      while (queue.isNotEmpty) {
        final track = queue.removeFirst();
        final artist = Taste.artistKey(track.artist);
        if (seen.contains(track.videoId) || keys.contains(songKey(track)) || (perArtist[artist] ?? 0) >= maxPerArtist) continue;
        seen.add(track.videoId);
        keys.add(songKey(track));
        perArtist.update(artist, (n) => n + 1, ifAbsent: () => 1);
        return track;
      }
      return null;
    }

    final result = <TrackRef>[];
    while (result.length < limit) {
      final wantFresh = strangerEvery != null
          ? result.length % strangerEvery == strangerEvery - 1
          : _newArtistSlots.contains(result.length % 10);
      final track = wantFresh ? take(fresh) ?? take(known) : take(known) ?? take(fresh);
      if (track == null) break;
      result.add(track);
    }
    return result;
  }

  /// Only the songs by artists the person does not know yet, a few of each artist: something new to try.
  static List<TrackRef> discover(
    List<List<TrackRef>> lists,
    Taste taste,
    Blocklist block,
    Set<String> exclude,
    int limit, {
    Set<String> excludeKeys = const {},
    int? strangerEvery,
  }) {
    final fresh = [
      for (final list in lists) list.where((t) => welcome(t, taste, block) && !taste.knows(t.artist) && !taste.isQuiet(t.artist)).toList(),
    ];
    final seen = {...exclude};
    final keys = {..._keysOf(lists, exclude), ...excludeKeys};
    final artists = <String>{};
    return _turns(fresh)
        .where((t) => seen.add(t.videoId) && !keys.contains(songKey(t)) && artists.add(Taste.artistKey(t.artist)))
        .take(limit)
        .toList();
  }

  static final _brackets = RegExp(r'\s*(?:\([^)]*\)|\[[^\]]*\]|【[^】]*】)');
  static final _afterBar = RegExp(r'\s+[|｜]\s+.*$');
  static final _featuring = RegExp(r'\s+(?:feat\.?|ft\.)\s.*$', caseSensitive: false);
  static final _dash = RegExp(r'\s+[-–—]\s+');

  /// What tells a song from other versions of it on YouTube (the video, the audio, the lyrics, a live take): its first
  /// artist and its title without what is in brackets, after a bar or a "feat.", and without the artist's name before or
  /// after a dash. A song whose title says nothing once that is gone is only itself.
  static String songKey(TrackRef track) {
    var title = track.title.replaceAll(_brackets, ' ').replaceAll(_afterBar, '').replaceAll(_featuring, '').trim();
    final dash = _dash.firstMatch(title);
    if (dash != null) {
      final before = title.substring(0, dash.start), after = title.substring(dash.end);
      final artists = Taste.artistKeys(track.artist);
      if (artists.contains(Taste.artistKey(before))) {
        title = after;
      } else if (artists.contains(Taste.artistKey(after))) {
        title = before;
      }
    }
    final name = Taste._keyOf(title);
    return name.isEmpty ? track.videoId : '${Taste.artistKey(track.artist)}|$name';
  }

  /// [list] with its songs moved so that no two songs by the same artist play in a row, when another song can take the
  /// place; [previousArtist] is the artist of the song before the first one. The order is kept as far as it can be: a
  /// song is only moved ahead of those that were before it when the next song is by the artist of the one before.
  /// Gives the new list and how many songs it moved to a place within the first [within] songs (G7).
  static ({List<TrackRef> list, int moved}) keepApart(List<TrackRef> list, String? previousArtist, {int within = 1 << 30}) {
    final rest = [...list];
    final out = <TrackRef>[];
    var before = previousArtist == null ? '' : Taste.artistKey(previousArtist);
    var moved = 0;
    while (rest.isNotEmpty) {
      var at = 0;
      if (before.isNotEmpty && Taste.artistKey(rest[0].artist) == before) {
        final other = rest.indexWhere((t) => Taste.artistKey(t.artist) != before);
        if (other > 0) {
          at = other;
          if (out.length < within) moved++;
        }
      }
      final next = rest.removeAt(at);
      before = Taste.artistKey(next.artist);
      out.add(next);
    }
    return (list: out, moved: moved);
  }

  /// The [songKey]s of the songs of [lists] that [exclude] holds, so another version of one is left out too.
  static Set<String> _keysOf(List<List<TrackRef>> lists, Set<String> exclude) =>
      {for (final list in lists) for (final t in list) if (exclude.contains(t.videoId)) songKey(t)};

  /// The lists read in turns, one song from each at a time.
  static List<TrackRef> _turns(List<List<TrackRef>> lists) {
    final result = <TrackRef>[];
    for (var i = 0; lists.any((l) => i < l.length); i++) {
      for (final list in lists) {
        if (i < list.length) result.add(list[i]);
      }
    }
    return result;
  }
}
