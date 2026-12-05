import 'dart:async';

import '../models.dart';
import 'library_store.dart';
import 'taste.dart';
import 'wire.dart';

/// What to offer to play. YouTube lists related songs beside any song, so suggestions come from a few songs the person
/// loves most (the seeds, chosen by [Taste] from what they heard, liked and left after a few seconds). The lists are kept
/// for [freshMs], so opening the app shows them at once, even offline, and the network is only used to renew them.
/// Dart counterpart of `SuggestionFeed.kt`.
class SuggestionFeed {
  SuggestionFeed({
    required this.store,
    required this.radio,
    int Function()? now,
    void Function(String line)? log,
  }) : _now = now ?? (() => DateTime.now().millisecondsSinceEpoch),
       _log = log ?? ((_) {});

  final LibraryStore store;

  /// The radio YouTube Music makes of a song: the songs to carry on with after it.
  final Future<List<TrackRef>> Function(String videoId) radio;
  final int Function() _now;
  final void Function(String line) _log;

  Future<bool>? _renewing;
  Taste? _cachedTaste;
  var _cachedRevision = -1;
  var _cachedAt = 0;
  static const _tasteTtlMs = 60 * 1000;

  /// What the library says about the person, as of now.
  /// The song a starter mark stands for, heard when it was chosen; null when the mark holds no song.
  static Stamped? _starter(TasteMark mark) {
    final track = TasteMarks.starterTrack(mark.label);
    return track == null ? null : Stamped(TrackRef.of(track), mark.at);
  }

  Taste _taste() {
    final rev = store.tasteRevision;
    final at = _now();
    final kept = _cachedTaste;
    if (kept != null && _cachedRevision == rev && (at - _cachedAt).abs() < _tasteTtlMs) {
      return kept;
    }
    final marks = store.tasteMarks();
    final built = Taste(
      heard: [
        for (final e in store.listens()) Stamped(TrackRef.of(e.track), e.at.millisecondsSinceEpoch, ListenSource.weight(e.source)),
        // The songs a new person started with count as heard when they were chosen
        for (final m in marks)
          if (m.kind == TasteMarks.starter) ?_starter(m),
      ],
      liked: [for (final e in store.likedEntries()) Stamped(TrackRef.of(e.track), e.at.millisecondsSinceEpoch)],
      skipped: [
        for (final e in store.skipped()) Stamped(TrackRef.of(e.track), e.at.millisecondsSinceEpoch, ListenSource.weight(e.source)),
      ],
      now: at,
      quietSongs: {for (final m in marks) if (m.kind == TasteMarks.quietSong) m.key},
      quietArtists: {for (final m in marks) if (m.kind == TasteMarks.quietArtist) m.key},
    );
    _cachedTaste = built;
    _cachedRevision = rev;
    _cachedAt = at;
    return built;
  }

  Blocklist _blocklist() {
    final blocked = store.blocked();
    return Blocklist(
      songs: {for (final b in blocked) if (b.kind == song) b.key},
      artists: {for (final b in blocked) if (b.kind == artist) b.key},
    );
  }

  /// How the songs of each source fared in the last [statsMs]: heard, and left after a few seconds.
  List<SourceStats> sourceStats() => store.sourceStats(_now() - statsMs);

  /// The lists kept for [seeds], the best loved seed first; a seed without a list is left out.
  List<List<TrackRef>> _kept(List<String> seeds) => [
    for (final seed in seeds)
      if (store.cachedSuggestions(seed) case final kept?) kept.tracks,
  ];

  /// Songs to offer, from what is kept; nothing until there are seeds and their lists were fetched once.
  List<TrackRef> forYou({int limit = forYouCount}) {
    final taste = _taste();
    final block = _blocklist();
    final seeds = taste.seeds(seedCount, block);
    return Suggestions.compose(_kept(seeds), taste, block, _known(seeds), limit);
  }

  /// Songs by artists the person does not know yet, from what is kept: something new to try.
  List<TrackRef> discover({int limit = discoverCount}) {
    final taste = _taste();
    final block = _blocklist();
    final seeds = taste.seeds(seedCount, block);
    return Suggestions.discover(_kept(seeds), taste, block, _known(seeds), limit);
  }

  /// Fetches again the lists of the seeds whose list is missing or older than [freshMs], or all of them with [force].
  /// One failed seed does not stop the others; what was kept for it stays. Returns whether anything changed.
  Future<bool> renew({required bool force}) {
    // One renewal at a time: a second ask waits for the first and then looks again
    final running = _renewing ?? Future.value(false);
    late final Future<bool> tracked;
    tracked = running.then((_) => _renew(force)).whenComplete(() {
      if (identical(_renewing, tracked)) _renewing = null;
    });
    return _renewing = tracked;
  }

  Future<bool> _renew(bool force) async {
    final taste = _taste();
    final block = _blocklist();
    final seeds = taste.seeds(seedCount, block);
    var changed = false;
    for (final seed in seeds) {
      if (await _fetch(seed, force)) changed = true;
    }
    // The lists behind the mixes for each time of day stay too, so they are there when that time comes
    store.keepSuggestionsFor([
      ...seeds,
      for (final bucket in Taste.buckets) for (final t in taste.contextSeeds(bucket, block)) t.videoId,
    ]);
    return changed;
  }

  /// Fetches the radio of [seed] and keeps it, unless a fresh one is kept (and not [force]d). False when nothing changed.
  Future<bool> _fetch(String seed, bool force) async {
    final kept = store.cachedSuggestions(seed);
    if (!force && kept != null && _now() - kept.fetchedAt < freshMs) return false;
    try {
      store.putSuggestions(seed, [for (final t in await radio(seed)) if (Suggestions.isSong(t)) t], _now());
      return true;
    } on Object catch (e) {
      _log('could not fetch suggestions for $seed: $e');
      return false;
    }
  }

  /// The songs kept for each seed, for the screens that say "because you listened to".
  List<(String, List<TrackRef>)> seedLists() {
    final seeds = _taste().seeds(seedCount, _blocklist());
    return [
      for (final seed in seeds)
        if (store.cachedSuggestions(seed) case final kept?) (seed, kept.tracks),
    ];
  }

  /// A mix for this time of day: the songs the person plays at this hour, then what YouTube lists beside them. The part
  /// of the day and the songs, empty until enough was heard at this hour to say anything. A list that was not kept yet
  /// is fetched, so this may need the network.
  Future<(String, List<TrackRef>)> contextMix({int limit = contextCount}) async {
    final taste = _taste();
    final block = _blocklist();
    final bucket = Taste.bucketOf(DateTime.fromMillisecondsSinceEpoch(_now()).hour);
    final seeds = taste.contextSeeds(bucket, block);
    if (seeds.isEmpty) return (bucket, const <TrackRef>[]);
    for (final seed in seeds) {
      await _fetch(seed.videoId, false);
    }
    final ids = seeds.map((t) => t.videoId).toList();
    final songs = [...seeds, ...Suggestions.compose(_kept(ids), taste, block, ids.toSet(), limit)];
    return (bucket, songs.take(limit).toList());
  }

  /// Up to [count] songs to carry on with after [videoId], other than [exclude], what was heard lately and what the
  /// person does not want: the radio YouTube Music makes of the song. Needs the network.
  Future<List<TrackRef>> after(String videoId, Set<String> exclude, int count) => afterMany([videoId], exclude, count);

  /// Up to [count] songs to carry on with after the [seeds] together, as [after] does for one: the radio of each seed,
  /// taken in turns so no seed crowds out the others. A seed whose radio cannot be had is left out, so the others still
  /// count.
  Future<List<TrackRef>> afterMany(List<String> seeds, Set<String> exclude, int count) async {
    final taste = _taste();
    final block = _blocklist();
    final lists = <List<TrackRef>>[];
    for (final (i, seed) in seeds.indexed) {
      try {
        lists.add(await radio(seed));
      } on Object catch (e) {
        // The first seed is the one asked for: with nothing for it the caller says so
        if (i == 0 && seeds.length == 1) rethrow;
        _log('no radio for $seed: $e');
      }
    }
    var pool = Suggestions.mix(
      lists,
      {...exclude, ...seeds, ...store.heardSince(_now() - _recentMs)},
      count * _poolFactor,
      (t) => Suggestions.welcome(t, taste, block),
    );
    if (pool.isEmpty && lists.any((l) => l.isNotEmpty)) {
      // Radios that give nothing new this week would leave the music at a stop: what was not heard in the last hour
      // will do, by any artist but those the person blocked
      _log('nothing new in the radios of ${seeds.length} seeds, taking what was not heard in the last hour');
      pool = Suggestions.mix(
        lists,
        {...exclude, ...seeds, ...store.heardSince(_now() - _tiredMs)},
        count * _poolFactor,
        (t) => Suggestions.isSong(t) && block.allows(t),
      );
    }
    // YouTube's order, put in the order that suits this person
    return Suggestions.rank(pool, taste).take(count).toList();
  }

  /// The songs this person offers a room's autoplay to start from; never a song of a file, of an artist they asked for less
  /// of, or a song they asked not to count.
  List<TrackRef> offer() => _taste().offer(offerCount, _blocklist());

  /// What the listening says about the person: how much each artist and each song is loved, and how each source fared.
  TasteProfile profile() {
    final taste = _taste();
    return TasteProfile(
      artists: [for (final a in taste.artistScores()) ArtistRank(key: a.key, label: a.label, score: a.score)],
      songs: taste.songScores(),
      marks: store.tasteMarks(),
      stats: sourceStats(),
    );
  }

  /// Songs not worth offering: the seeds themselves, those liked and those heard this week.
  Set<String> _known(List<String> seeds) => {...seeds, ...store.likedIds(), ...store.heardSince(_now() - _recentMs)};

  static const offerCount = 5;
  static const forYouCount = 30;
  static const discoverCount = 20;
  static const contextCount = 20;
  static const seedCount = 8;
  static const freshMs = 12 * 60 * 60 * 1000;
  /// Songs looked at for each one that is given, so ranking has a choice.
  static const _poolFactor = 4;
  static const statsMs = 30 * 24 * 60 * 60 * 1000;
  static const song = 'song';
  static const artist = 'artist';
  static const _recentMs = 7 * 24 * 60 * 60 * 1000;
  /// When the radios hold nothing but songs heard this week, songs heard longer ago than this are given again.
  static const _tiredMs = 60 * 60 * 1000;
}
