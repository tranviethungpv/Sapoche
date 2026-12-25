import 'dart:async';

import '../models.dart';
import 'library_store.dart';
import 'music_parser.dart';
import 'music_region.dart';
import 'session_memory.dart';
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
    this.watchNext,
    this.watchNextChip,
    this.watchNextMore,
    int Function()? now,
    bool Function()? online,
    void Function(String line)? log,
  }) : _now = now ?? (() => DateTime.now().millisecondsSinceEpoch),
       _online = online ?? (() => true),
       _log = log ?? ((_) {});

  /// Whether the device reaches the internet: without it, the Familiar chip only offers songs that are downloaded (G10),
  /// and the web has none.
  final bool Function() _online;

  final LibraryStore store;

  /// The radio YouTube Music makes of a song: the songs to carry on with after it.
  final Future<List<TrackRef>> Function(String videoId) radio;
  final Future<WatchNext> Function(String videoId)? watchNext;
  final Future<WatchNext> Function(String playlistId, String? params)? watchNextChip;
  final Future<WatchNext> Function(String continuation)? watchNextMore;
  final int Function() _now;
  final void Function(String line) _log;

  // Session-level context feedback (A4/A7/C1)
  ContextProfile _lastProfile = ContextProfile.empty;
  Map<String, String> _lastArtistRegions = const {};
  Map<String, String> _lastTrackRegions = const {};
  List<RadioChip> _lastChips = const [];
  String? _activeChipLabel;

  /// The radio of the chip the person chose, kept for the next batches while the song it was chosen for stays (G6).
  _ChipHold? _chipHold;

  /// The song carrying on was from and the artist of the last song it gave, so the next batch does not start with that artist (G7).
  ({String anchor, String artist})? _lastBatch;

  static const discoveryAuto = 'auto';
  static const discoveryFamiliar = 'familiar';
  static const discoveryNew = 'new';

  /// How far autoplay goes from what the person knows, from Settings: `auto`, `familiar` or `new` (G12).
  String discovery = discoveryAuto;

  void setDiscovery(String level) {
    final next = level == discoveryFamiliar || level == discoveryNew ? level : discoveryAuto;
    if (next == discovery) return;
    discovery = next;
    _log('autoplay discovery set to $next');
  }

  /// The id of the chip of Sapoche's own, "Familiar": no YouTube radio stands behind it (G10).
  static const familiarId = 'sapoche:familiar';
  static const _maxReasons = 200;

  /// How much of the most loved artist's score an artist needs for "because you often listen to" to be true.
  static const _fondReasonMin = 0.4;

  /// Why autoplay chose each song it lined up, by video id: a code and what it is about, as `fond|Artist` (G10). Never logged.
  final _reasons = <String, String>{};

  void _noteReasons(Map<String, String> picked) {
    for (final e in picked.entries) {
      _reasons.remove(e.key);
      _reasons[e.key] = e.value;
    }
    while (_reasons.length > _maxReasons) {
      _reasons.remove(_reasons.keys.first);
    }
  }
  var _strictOffContextNext = false;
  var _contextRound = 0;

  /// Current autoplay context region and filter chips for the Up Next header (C1).
  AutoplayContextInfo contextInfo() => AutoplayContextInfo(
    region: _lastProfile.dominant,
    pure: _lastProfile.pure,
    chips: [for (final c in _lastChips) RadioChipInfo(label: c.label, playlistId: c.playlistId, params: c.params)],
    activeChip: _activeChipLabel,
    reasons: Map.of(_reasons),
  );

  /// The filter chips of the radio of [videoId], for the Up Next header when no round of autoplay in this run has given
  /// any: the app was just opened, or a long queue is still to be played, and the chips would not show until it ran out.
  Future<void> warmContext(String videoId) async {
    final wn = watchNext;
    if (_lastChips.isNotEmpty || wn == null) return;
    try {
      final chips = (await wn(videoId)).chips;
      if (_lastChips.isEmpty) _lastChips = chips;
    } on Object catch (e) {
      _log('no chips for the autoplay context: ${e.runtimeType}');
    }
  }

  /// Generates a radio directly from a playlist/album's [contextTracks] (C2).
  Future<List<TrackRef>> contextRadio(List<TrackRef> contextTracks, {int count = 20}) async {
    if (contextTracks.isEmpty) return const [];
    _strictOffContextNext = false;
    _activeChipLabel = null;
    _chipHold = null;
    final anchor = contextTracks.first.videoId;
    final artistRegions = MusicRegion.buildArtistRegions([
      ...contextTracks,
      for (final e in store.listens()) TrackRef.of(e.track),
      for (final e in store.likedEntries()) TrackRef.of(e.track),
    ]);
    final prelim = MusicRegion.profile(contextTracks, artistRegions: artistRegions);
    final reps = MusicRegion.representativeSeeds(contextTracks, anchor, prelim, artistRegions: artistRegions, round: 0, maxExtra: 2);
    final seeds = <String>[anchor, for (final r in reps) if (r != anchor) r];
    final weights = [for (var i = 0; i < seeds.length; i++) i == 0 ? 1.0 : 0.8];
    final picked = await afterMany(seeds, const {}, count, weights: weights, contextTracks: contextTracks, repCount: reps.length);
    _log('playlist radio: ${picked.length} songs from ${contextTracks.length} context tracks');
    return picked;
  }

  /// Fetches songs from a user-selected radio filter chip (C1). The chip is kept for [anchor], the song the person chose,
  /// so the next batches carry on from its radio too (G6).
  /// [previousArtist] is the artist of the song the chip's songs follow, so the first of them is not by the same artist (G7).
  Future<List<TrackRef>> filterByChip(
    String playlistId,
    String? params,
    String label,
    String? anchor,
    Set<String> exclude,
    int count, {
    String? previousArtist,
  }) async {
    if (playlistId == familiarId) return _familiarChip(label, anchor, exclude, count, previousArtist);
    if (playlistId.isEmpty || watchNextChip == null) {
      _activeChipLabel = null;
      _chipHold = null;
      return const [];
    }
    final res = await watchNextChip!(playlistId, params);
    final tracks = [for (final t in res.tracks) TrackRef.of(t)];
    if (tracks.isEmpty) {
      _log('the radio of the chosen chip gave no songs');
      return const [];
    }
    final hold = _ChipHold(label, anchor ?? '', tracks, res.continuation);
    _activeChipLabel = label.isEmpty ? null : label;
    _chipHold = anchor != null && label.isNotEmpty ? hold : null;
    final picked = _pickFromChip(hold, exclude, count, previousArtist);
    hold.given += picked.length;
    _noteBatchEnd(anchor, picked);
    _noteReasons({for (final t in picked) t.videoId: 'chip|$label'});
    _log('autoplay filtered by chip: ${picked.length} songs');
    return picked;
  }

  /// The chip of Sapoche's own, "Familiar" (G10): what the person loves, from this device, that suits the context. The
  /// songs liked and the ones heard often that were not heard in the last hour, and when they are few the radios of the two
  /// liked songs that suit best. Without the internet, only those that are downloaded: none on the web. Like any chip it is
  /// kept for the next batches.
  Future<List<TrackRef>> _familiarChip(String label, String? anchor, Set<String> exclude, int count, String? previousArtist) async {
    final taste = _taste();
    final block = _blocklist();
    final tired = store.heardSince(_now() - _tiredMs);
    final profile = _lastProfile;
    final likedIds = store.likedIds();
    // A song that is not on the device cannot play without the internet, and the web keeps none
    final offline = !_online();
    final pool = <String, TrackRef>{};
    for (final e in [if (!offline) ...store.likedEntries(), if (!offline) ...store.listens()]) {
      final t = TrackRef.of(e.track);
      final loved = likedIds.contains(t.videoId) || taste.songScore(t.videoId) >= Suggestions.familiarMin;
      if (!loved || pool.containsKey(t.videoId) || exclude.contains(t.videoId) || tired.contains(t.videoId) || !block.allows(t) || !Suggestions.isSong(t)) {
        continue;
      }
      if (profile.hasProfile && profile.fit(MusicRegion.classify(t, artistRegions: _lastArtistRegions, trackRegions: _lastTrackRegions)) < 0.5) continue;
      pool[t.videoId] = t;
    }
    double score(TrackRef t) => taste.songScore(t.videoId) + (likedIds.contains(t.videoId) ? 1.0 : 0.0);
    final loved = pool.values.toList()..sort((a, b) => score(b).compareTo(score(a)));
    final songs = [...loved];
    if (songs.length < count * 2 && loved.isNotEmpty) {
      // Not enough of them: the radios of the two that suit best bring songs alike
      for (final seed in loved.take(2)) {
        try {
          songs.addAll([
            for (final t in await radio(seed.videoId))
              if (!exclude.contains(t.videoId) && !pool.containsKey(t.videoId) && !tired.contains(t.videoId)) t,
          ]);
        } on Object catch (e) {
          _log('no radio for the familiar chip: ${e.runtimeType}');
        }
      }
    }
    if (songs.isEmpty) {
      _activeChipLabel = null;
      _chipHold = null;
      _log('familiar chip found nothing fitting the context');
      return const [];
    }
    final hold = _ChipHold(label, anchor ?? '', songs, null, isFamiliar: true);
    _activeChipLabel = label.isEmpty ? null : label;
    _chipHold = anchor != null && label.isNotEmpty ? hold : null;
    final picked = _pickFromChip(hold, exclude, count, previousArtist);
    hold.given += picked.length;
    _noteBatchEnd(anchor, picked);
    _noteReasons({for (final t in picked) t.videoId: 'familiar'});
    // There are no downloads on the web
    _log('familiar chip: ${picked.length} songs (0 from downloads)');
    return picked;
  }

  /// Up to [count] songs of the chip's radio that were not heard, queued or left, the way the first batch is made: at the
  /// discovery level chosen (G12), and none by [previousArtist] or by the artist of the song before it (G7).
  List<TrackRef> _pickFromChip(_ChipHold hold, Set<String> exclude, int count, String? previousArtist) {
    final taste = _taste();
    final block = _blocklist();
    final out = _session.songsOut(_now());
    final resting = _session.resting(const {});
    final pool = Suggestions.mix(
      [hold.tracks],
      {...exclude, ...out.ids},
      count * _poolFactor,
      (t) => Suggestions.welcome(t, taste, block) && (resting.isEmpty || !resting.contains(Taste.artistKey(t.artist))),
      null,
      out.keys,
    );
    final ranked = Suggestions.rank(pool, taste, const {}, const {}, _strangerAim, const {}, null, null, false, const {}, 0.5, 1, _affinityScale);
    final spread = Suggestions.keepApart(ranked, previousArtist, within: count);
    if (spread.moved > 0) _log('${spread.moved} songs moved apart so no artist plays twice in a row');
    return spread.list.take(count).toList();
  }

  /// One song in how many is by an artist new to the person: what Settings asks for, or what fits how they listen (G12).
  int get _strangerAim => discovery == discoveryFamiliar ? 8 : (discovery == discoveryNew ? 3 : _cachedAim.every);

  /// How much the fondness for an artist counts: half when the person asked for what is new (G12).
  double get _affinityScale => discovery == discoveryNew ? 0.5 : 1.0;

  /// The batch for [anchor] ended with the last of [picked]: the next one does not start with that artist (G7).
  void _noteBatchEnd(String? anchor, List<TrackRef> picked) {
    if (anchor != null && picked.isNotEmpty) _lastBatch = (anchor: anchor, artist: picked.last.artist);
  }

  /// The next batch from the chip kept for [anchor], from what its radio still has and then its next page. Null when no
  /// chip is kept for this song, or its radio ran out: autoplay then goes back to the radio of the song (G6).
  Future<List<TrackRef>?> _chipBatch(String anchor, Set<String> exclude, int count, String? previousArtist) async {
    // The person chose another song or list: the chip was for the one before
    final kept = _chipHold;
    if (kept != null && kept.anchor != anchor) {
      _chipHold = null;
      _activeChipLabel = null;
    }
    final hold = _chipHold;
    if (hold == null) return null;
    var picked = _pickFromChip(hold, exclude, count, previousArtist);
    final next = hold.continuation;
    if (picked.length < count && next != null && watchNextMore != null) {
      try {
        final page = await watchNextMore!(next);
        hold.tracks = [...hold.tracks, for (final t in page.tracks) TrackRef.of(t)];
        hold.continuation = page.continuation;
        picked = _pickFromChip(hold, exclude, count, previousArtist);
      } on Object catch (e) {
        _log('no next page for the chip radio: ${e.runtimeType}');
      }
    }
    if (picked.isEmpty) {
      _chipHold = null;
      _activeChipLabel = null;
      _log("the chip radio ran out after ${hold.given} songs: back to the song's radio");
      return null;
    }
    hold.given += picked.length;
    _session.batchDone();
    _noteReasons({for (final t in picked) t.videoId: hold.isFamiliar ? 'familiar' : 'chip|${hold.label}'});
    _log('autoplay keeps the chip ${hold.label} for ${picked.length} more songs');
    return picked;
  }

  /// Notes a song skipped during autoplay (A7): if off-context in a pure context, next batch drops the off-context slot.
  void noteSkipped(TrackRef track) {
    _session.left(track, _now(), rests: true);
    if (!_lastProfile.pure) return;
    final reg = MusicRegion.classify(track, artistRegions: _lastArtistRegions, trackRegions: _lastTrackRegions);
    if (_lastProfile.fit(reg) < 0.5) {
      _strictOffContextNext = true;
      _log('left a song off the context, next batch keeps to ${_lastProfile.dominant}');
    }
  }

  /// A song of autoplay was taken off the queue before it played: it does not come back in this session (G5).
  void noteRemoved(TrackRef track) => _session.left(track, _now(), rests: false);

  /// A song of autoplay was liked: the next batch looks for songs like it as well (G5).
  void noteLiked(TrackRef track) => _session.liked(track, _now());

  /// What this session left, took off or liked among autoplay's songs (G5); in memory only.
  final _session = SessionMemory();

  Future<bool>? _renewing;
  Taste? _cachedTaste;
  var _cachedAim = (every: 5, newHeardPct: 0, knownHeardPct: 0, total: 0, enough: false);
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
    final allListens = store.listens();
    final allSkipped = store.skipped();
    final built = Taste(
      heard: [
        // A song left before half of it counts for less than one heard further
        for (final e in allListens)
          Stamped(TrackRef.of(e.track), e.at.millisecondsSinceEpoch, ListenSource.weight(e.source) * Taste.share(e.playedPct)),
        // The songs a new person started with count as heard when they were chosen
        for (final m in marks)
          if (m.kind == TasteMarks.starter) ?_starter(m),
      ],
      liked: [for (final e in store.likedEntries()) Stamped(TrackRef.of(e.track), e.at.millisecondsSinceEpoch)],
      skipped: [
        for (final e in allSkipped) Stamped(TrackRef.of(e.track), e.at.millisecondsSinceEpoch, ListenSource.skipWeight(e.source)),
      ],
      now: at,
      quietSongs: {for (final m in marks) if (m.kind == TasteMarks.quietSong) m.key},
      quietArtists: {for (final m in marks) if (m.kind == TasteMarks.quietArtist) m.key},
    );
    final aim = Suggestions.newArtistAim(
      heard: [for (final e in allListens) (e.track.artist, e.at.millisecondsSinceEpoch, e.source)],
      skipped: [for (final e in allSkipped) (e.track.artist, e.at.millisecondsSinceEpoch, e.source)],
      now: at,
    );
    if (aim.enough) {
      _log('new artists aim at 1 in ${aim.every} (heard ${aim.newHeardPct}% of new, ${aim.knownHeardPct}% of known, ${aim.total} songs)');
    } else {
      _log('new artists keep default 1 in ${aim.every} (only ${aim.total} suggested songs in 30d)');
    }
    _cachedTaste = built;
    _cachedAim = aim;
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
    return Suggestions.compose(_kept(seeds), taste, block, _known(seeds), limit, excludeKeys: _knownKeys(), strangerEvery: _cachedAim.every);
  }

  /// Songs by artists the person does not know yet, from what is kept: something new to try.
  List<TrackRef> discover({int limit = discoverCount}) {
    final taste = _taste();
    final block = _blocklist();
    final seeds = taste.seeds(seedCount, block);
    return Suggestions.discover(_kept(seeds), taste, block, _known(seeds), limit, excludeKeys: _knownKeys());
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
    var fetched = 0;
    var keptFresh = 0;
    for (final seed in seeds) {
      final had = store.cachedSuggestions(seed);
      final wasFresh = !force && had != null && _now() - had.fetchedAt < freshMs;
      if (await _fetch(seed, force)) {
        fetched++;
      } else if (wasFresh) {
        keptFresh++;
      }
    }
    final takingTurns = (seeds.length - (seedCount + 1) ~/ 2).clamp(0, seeds.length);
    _log('suggestions renewed: ${seeds.length} seeds, $takingTurns taking turns, $fetched fetched, $keptFresh kept');
    // The lists behind the mixes for each time of day stay too, so they are there when that time comes
    store.keepSuggestionsFor([
      ...seeds,
      for (final bucket in Taste.buckets) for (final t in taste.contextSeeds(bucket, block)) t.videoId,
    ]);
    return fetched > 0;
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
  Future<List<TrackRef>> after(String videoId, Set<String> exclude, int count, {List<TrackRef> contextTracks = const []}) {
    _strictOffContextNext = false;
    _contextRound = 0;
    _chipHold = null;
    _activeChipLabel = null;
    return afterMany([videoId], exclude, count, contextTracks: contextTracks);
  }

  /// Up to [count] songs to carry the personal queue on with, other than [exclude]: from the radio of [anchor],
  /// representative songs of [contextTracks] (A4), and of the last song autoplay gave that they heard. Needs the network.
  Future<List<TrackRef>> carryOn(
    String anchor,
    List<String> played,
    Set<String> exclude,
    int count, {
    List<TrackRef> contextTracks = const [],
  }) async {
    // The song before this batch is the last one of the batch before it, or the chosen song when this is the first
    final previous = (_lastBatch?.anchor == anchor ? _lastBatch?.artist : null) ?? contextTracks.where((t) => t.videoId == anchor).firstOrNull?.artist;
    final kept = await _chipBatch(anchor, exclude, count, previous);
    if (kept != null) return kept;
    final heard = store.heardSince(_now() - _sessionMs);
    final streak = Suggestions.skipStreak(played, heard);
    final baseSeeds = Suggestions.carryOnSeeds(anchor, played, heard);
    // No chip is kept for this song (or its radio ran out): carrying on is from the song's own radio
    _activeChipLabel = null;
    if (played.isEmpty) {
      _strictOffContextNext = false;
      _contextRound = 0;
    }
    final round = _contextRound;
    final strict = _strictOffContextNext;
    _strictOffContextNext = false;
    _contextRound = round + 1;

    var repSeeds = const <String>[];
    if (contextTracks.length > 1) {
      final artistRegions = MusicRegion.buildArtistRegions([
        ...contextTracks,
        for (final e in store.listens()) TrackRef.of(e.track),
        for (final e in store.likedEntries()) TrackRef.of(e.track),
      ]);
      final prelim = MusicRegion.profile(contextTracks, artistRegions: artistRegions);
      repSeeds = MusicRegion.representativeSeeds(contextTracks, anchor, prelim, artistRegions: artistRegions, round: round, maxExtra: 2);
    }
    final seeds = <String>[anchor];
    final weights = <double>[1.0];
    for (final rep in repSeeds) {
      if (!seeds.contains(rep)) {
        seeds.add(rep);
        weights.add(0.8);
      }
    }
    if (baseSeeds.length > 1 && !seeds.contains(baseSeeds[1])) {
      seeds.add(baseSeeds[1]);
      weights.add(0.7);
    }
    // A song of autoplay that was liked says more than a guess does: the next songs are looked for like it too
    for (final id in _session.likedSeeds(_now())) {
      if (!seeds.contains(id)) {
        seeds.add(id);
        weights.add(1.0);
      }
    }
    _log(switch (streak) {
      _ when streak >= Suggestions.goBackAfterSkips => 'autoplay goes back to the chosen song after $streak songs left in a row',
      _ when baseSeeds.length > 1 => 'autoplay carries on from the chosen song and the last song heard',
      _ => 'autoplay carries on from the chosen song',
    });
    var batch = await afterMany(
      seeds,
      exclude,
      count,
      weights: weights,
      contextTracks: contextTracks,
      strictOffContext: strict,
      repCount: repSeeds.length,
      useSession: true,
      previousArtist: previous,
    );
    if (batch.isEmpty) batch = await _fromRecent(seeds, exclude, count, contextTracks, previous);
    _noteBatchEnd(anchor, batch);
    return batch;
  }

  /// Up to [count] songs like one the person heard lately, when the radios of [used] have nothing left: many songs left in a
  /// row use up the radio of the chosen song, and the music would stop. One song is tried at a time, and one that gives
  /// nothing is not asked again in this session.
  Future<List<TrackRef>> _fromRecent(
    List<String> used,
    Set<String> exclude,
    int count,
    List<TrackRef> contextTracks,
    String? previousArtist,
  ) async {
    final recent = _taste().recentSeeds({...used, ..._session.drySeeds(_now())}, block: _blocklist(), count: _recentTries);
    final failed = <String>[];
    void setAside() {
      for (final id in failed) {
        _session.ranDry(id, _now());
      }
    }

    for (final seed in recent) {
      final List<TrackRef> batch;
      try {
        batch = await afterMany(
          [seed.videoId],
          exclude,
          count,
          contextTracks: contextTracks,
          useSession: true,
          previousArtist: previousArtist,
          standIn: seed,
        );
      } on Object {
        failed.add(seed.videoId);
        continue;
      }
      if (batch.isEmpty) {
        _session.ranDry(seed.videoId, _now());
        continue;
      }
      // The network is there, so a radio that failed is that song's own trouble: the next round tries others
      setAside();
      _log("the chosen song's radio has nothing left: ${batch.length} songs like one heard lately");
      return batch;
    }
    if (failed.length < recent.length) setAside();
    _log('autoplay ran dry: nothing left like the chosen song or ${recent.length} heard lately, ${failed.length} radios failed');
    return const [];
  }

  /// Songs to put in place of autoplay's songs still to come, like [anchor] and [contextTracks], once they left
  /// [Suggestions.goBackAfterSkips] of autoplay's songs in a row ([played], the latest first). Needs the network.
  Future<List<TrackRef>> turnBack(
    String anchor,
    List<String> played,
    Set<String> exclude,
    int count, {
    List<TrackRef> contextTracks = const [],
  }) async {
    final streak = Suggestions.skipStreak(played, store.heardSince(_now() - _sessionMs));
    if (streak < Suggestions.goBackAfterSkips) return const [];
    _log("autoplay's next songs make way for songs like the chosen song after $streak songs left in a row");
    // Songs left in a row: the chip's songs were not liked either
    _chipHold = null;
    _activeChipLabel = null;
    final round = _contextRound++;
    var repSeeds = const <String>[];
    if (contextTracks.length > 1) {
      final artistRegions = MusicRegion.buildArtistRegions([
        ...contextTracks,
        for (final e in store.listens()) TrackRef.of(e.track),
        for (final e in store.likedEntries()) TrackRef.of(e.track),
      ]);
      final prelim = MusicRegion.profile(contextTracks, artistRegions: artistRegions);
      repSeeds = MusicRegion.representativeSeeds(contextTracks, anchor, prelim, artistRegions: artistRegions, round: round, maxExtra: 2);
    }
    final seeds = <String>[anchor, for (final r in repSeeds) if (r != anchor) r];
    final weights = [for (var i = 0; i < seeds.length; i++) i == 0 ? 1.0 : 0.8];
    return afterMany(seeds, exclude, count, weights: weights, contextTracks: contextTracks, repCount: repSeeds.length, useSession: true);
  }

  /// Up to [count] songs for a room that ran out, other than [exclude]: from the radios of [seeds] (the last song first),
  /// without the last song when the room left the last few of autoplay's songs ([played], the latest first; see
  /// [Suggestions.roomSeeds]). Needs the network.
  Future<List<TrackRef>> forRoom(
    List<String> seeds,
    List<String> played,
    Set<String> exclude,
    int count, {
    List<TrackRef> contextTracks = const [],
    // For each member, the artists of the songs they shared with the room: what the whole room likes counts for half in
    // the ranking, beside this device's own taste (G9).
    List<List<String>> members = const [],
  }) {
    final heard = store.heardSince(_now() - _sessionMs);
    final kept = Suggestions.roomSeeds(seeds, played, heard);
    if (kept.length < seeds.length) _log('room autoplay leaves the last song out after ${Suggestions.skipStreak(played, heard)} songs left in a row');
    final weights = [for (var i = 0; i < kept.length; i++) (1.0 - 0.15 * i).clamp(0.4, 1.0)];
    final group = Suggestions.groupTaste(members);
    if (group.isNotEmpty) _log('room autoplay ranks for ${members.where((m) => m.isNotEmpty).length} members, ${group.length} artists offered');
    return afterMany(kept, exclude, count, weights: weights, contextTracks: contextTracks, group: group);
  }

  Future<({List<TrackRef> tracks, List<RadioChip> chips, String? continuation})> _radioResultOf(String seed) async {
    final wn = watchNext;
    if (wn != null) {
      final res = await wn(seed);
      final regionChip = res.chips.where((c) => MusicRegion.fromChip(c.label) != null).firstOrNull?.label ?? 'none';
      _log('radio of a seed has ${res.chips.length} chips, region chip $regionChip');
      return (tracks: [for (final t in res.tracks) TrackRef.of(t)], chips: res.chips, continuation: res.continuation);
    }
    return (tracks: await radio(seed), chips: const <RadioChip>[], continuation: null);
  }

  /// Up to [count] songs to carry on with after the [seeds] together, as [after] does for one: the radio of each seed,
  /// taken in turns so no seed crowds out the others. A seed whose radio cannot be had is left out, so the others still
  /// count.
  Future<List<TrackRef>> afterMany(
    List<String> seeds,
    Set<String> exclude,
    int count, {
    List<double>? weights,
    List<TrackRef> contextTracks = const [],
    bool strictOffContext = false,
    int repCount = 0,
    // Leave out what this session left or took off, rest the artists it left, and count this as a batch (G5).
    bool useSession = false,
    // The artist of the song before the first one, so no artist plays twice in a row across two batches (G7).
    String? previousArtist,
    // What the room likes, from [Suggestions.groupTaste]: it takes half of how much an artist counts (G9).
    Map<String, double> group = const {},
    // The one seed when it is a song heard lately in place of the chosen one: the reasons name it, the chips stay.
    TrackRef? standIn,
  }) async {
    final taste = _taste();
    final block = _blocklist();
    final seedWeights = weights ?? [for (final _ in seeds) 1.0];
    final radios = <({List<TrackRef> tracks, List<RadioChip> chips, String? continuation})>[];
    final lists = <List<TrackRef>>[];
    final listWeights = <double>[];
    for (final (i, seed) in seeds.indexed) {
      try {
        final res = await _radioResultOf(seed);
        radios.add(res);
        lists.add(res.tracks);
        listWeights.add(i < seedWeights.length ? seedWeights[i] : 1.0);
      } on Object catch (e) {
        // The first seed is the one asked for: with nothing for it the caller says so
        if (i == 0 && seeds.length == 1) rethrow;
        _log('no radio for $seed: $e');
      }
    }
    // Songs heard this week are left out (including other versions of them), but for a few loved ones not heard for days
    final listens = store.listens();
    // Build in-memory artist-region table and context profile (A2/A4)
    final allKnown = <TrackRef>[
      for (final e in listens) TrackRef.of(e.track),
      for (final e in store.likedEntries()) TrackRef.of(e.track),
      ...contextTracks,
      for (final l in lists) ...l,
    ];
    final artistRegions = MusicRegion.buildArtistRegions(allKnown);
    final trackRegions = <String, String>{};
    final firstRadio = radios.firstOrNull;
    final firstRegionChip = firstRadio?.chips.where((c) => MusicRegion.fromChip(c.label) != null).firstOrNull;
    final singleSeedRegion = firstRegionChip != null ? MusicRegion.fromChip(firstRegionChip.label) : null;
    if (singleSeedRegion != null && seeds.isNotEmpty) {
      trackRegions[seeds.first] = singleSeedRegion;
    }
    final effectiveContext = contextTracks.isNotEmpty
        ? contextTracks
        : (seeds.isNotEmpty
            ? [?firstRadio?.tracks.where((t) => t.videoId == seeds.first).firstOrNull]
            : const <TrackRef>[]);
    final profile = MusicRegion.profile(
      effectiveContext,
      artistRegions: artistRegions,
      trackRegions: trackRegions,
      singleSeedRegion: effectiveContext.length <= 1 ? singleSeedRegion : null,
    );
    final contextArtists = {
      for (final t in effectiveContext)
        if (Taste.artistKey(t.artist).isNotEmpty) Taste.artistKey(t.artist),
    };
    // What the person chose and what the context is about is never rested: only what autoplay added on its own
    final out = useSession ? _session.songsOut(_now()) : (ids: <String>{}, keys: <String>{});
    final resting = useSession ? _session.resting(contextArtists) : <String>{};
    if (profile.totalCount > 0 || profile.hasProfile) {
      _log(
        'autoplay context: ${profile.totalCount} songs, ${profile.dominant} ${profile.dominantPct}% of ${profile.labelledCount} labelled, '
        '${profile.pure ? 'pure' : 'mixed'}, ${seeds.length} seeds ($repCount standing for it)',
      );
    }

    // A6: pure context with matching region chip -> fetch chip-filtered radio (weight 0.9)
    String? chipLabel;
    final chipIds = <String>{};
    if (profile.pure && firstRadio != null && watchNextChip != null) {
      final matchingChip = firstRadio.chips.where((c) => MusicRegion.fromChip(c.label) == profile.dominant).firstOrNull;
      if (matchingChip != null) {
        try {
          final chipRes = await watchNextChip!(matchingChip.playlistId, matchingChip.params);
          final chipTracks = [for (final t in chipRes.tracks) TrackRef.of(t)];
          if (chipTracks.isNotEmpty) {
            chipLabel = matchingChip.label;
            for (final t in chipTracks) {
              chipIds.add(t.videoId);
              trackRegions[t.videoId] = profile.dominant;
            }
            lists.add(chipTracks);
            listWeights.add(0.9);
          }
        } on Object catch (e) {
          _log('no ${matchingChip.label} radio: $e');
        }
      }
    }

    final recentCut = _now() - _recentMs;
    final weekListens = [for (final e in listens) if (e.at.millisecondsSinceEpoch >= recentCut) e];
    final thisWeek = {for (final e in weekListens) e.track.videoId};
    final familiar = discovery == discoveryNew ? <String>{} : Suggestions.familiar(thisWeek, store.heardSince(_now() - _familiarRestMs), taste);
    final familiarKeys = {for (final e in weekListens) if (familiar.contains(e.track.videoId)) Suggestions.songKey(TrackRef.of(e.track))};
    final weekKeys = {
      for (final e in weekListens)
        if (!familiar.contains(e.track.videoId)) Suggestions.songKey(TrackRef.of(e.track)),
    }..removeAll(familiarKeys);
    var versions = 0;
    var activeExclude = {...exclude, ...seeds, ...thisWeek.difference(familiar), ...out.ids};
    var activeExcludeKeys = {...weekKeys, ...out.keys};
    bool Function(TrackRef) activeAllow = (t) => Suggestions.welcome(t, taste, block) && (resting.isEmpty || !resting.contains(Taste.artistKey(t.artist)));
    var pool = Suggestions.mix(
      lists,
      activeExclude,
      count * _poolFactor,
      activeAllow,
      () => versions++,
      activeExcludeKeys,
    );

    // A6: if fitting candidates < 2 * count, fetch page 2 of the first seed's radio
    final page2Ids = <String>{};
    final fitCountBeforePage2 = profile.hasProfile
        ? pool.where((t) => profile.fit(MusicRegion.classify(t, artistRegions: artistRegions, trackRegions: trackRegions)) >= 0.5).length
        : pool.length;
    final contToken = firstRadio?.continuation;
    if (fitCountBeforePage2 < count * 2 && contToken != null && watchNextMore != null) {
      try {
        final page2Res = await watchNextMore!(contToken);
        final page2 = [for (final t in page2Res.tracks) TrackRef.of(t)];
        if (page2.isNotEmpty) {
          for (final t in page2) {
            page2Ids.add(t.videoId);
          }
          lists.add(page2);
          listWeights.add(0.85);
          versions = 0;
          pool = Suggestions.mix(
            lists,
            activeExclude,
            count * _poolFactor,
            activeAllow,
            () => versions++,
            activeExcludeKeys,
          );
        }
      } on Object catch (e) {
        _log('no second page for radio: $e');
      }
    }

    if (pool.isEmpty && lists.any((l) => l.isNotEmpty)) {
      // Radios that give nothing new this week would leave the music at a stop: what was not heard in the last hour
      // will do, by any artist but those the person blocked
      _log('nothing new in the radios of ${seeds.length} seeds, taking what was not heard in the last hour');
      final tiredCut = _now() - _tiredMs;
      final tiredListens = [for (final e in listens) if (e.at.millisecondsSinceEpoch >= tiredCut) e];
      activeExclude = {...exclude, ...seeds, for (final e in tiredListens) e.track.videoId, ...out.ids};
      activeExcludeKeys = {for (final e in tiredListens) Suggestions.songKey(TrackRef.of(e.track)), ...out.keys};
      activeAllow = (t) => Suggestions.isSong(t) && block.allows(t);
      versions = 0;
      pool = Suggestions.mix(
        lists,
        activeExclude,
        count * _poolFactor,
        activeAllow,
        () => versions++,
        activeExcludeKeys,
      );
    }
    // Combine votes and earliest radio positions, then rank with context profile (A1/A5)
    final (votes, radioCounts) = Suggestions.vote(
      lists,
      listWeights,
      exclude: activeExclude,
      excludeKeys: activeExcludeKeys,
      allow: activeAllow,
    );
    final bestPos = Suggestions.bestPositions(
      lists,
      exclude: activeExclude,
      excludeKeys: activeExcludeKeys,
      allow: activeAllow,
    );
    // What the person asked for in Settings: songs they know, or new ones (G12)
    final aim = _strangerAim;
    String regionFn(TrackRef t) => MusicRegion.classify(t, artistRegions: artistRegions, trackRegions: trackRegions);
    final activeProfile = profile.hasProfile ? profile : null;
    final unknownFit = profile.pure && chipIds.isNotEmpty ? 0.35 : 0.5;
    if (profile.pure) {
      final fittingPool = pool.where((t) => !taste.rejects(t.videoId) && profile.fit(regionFn(t), unknownFit: unknownFit) >= 0.5).length;
      if (fittingPool < count) {
        _log('context is pure ${profile.dominant} but only $fittingPool songs fit, taking others');
      }
    }
    final ranked = Suggestions.rank(
      pool,
      taste,
      familiar,
      votes,
      aim,
      bestPos,
      activeProfile,
      regionFn,
      strictOffContext,
      contextArtists,
      unknownFit,
      discovery == discoveryFamiliar ? 2 : 1,
      _affinityScale,
      group,
    );
    // The songs of one artist or one album's artist are meant to come together: only a mix is spread
    final oneArtist = contextArtists.length == 1 && profile.totalCount >= 2;
    final spread = oneArtist ? (list: ranked, moved: 0) : Suggestions.keepApart(ranked, previousArtist, within: count);
    final picked = spread.list.take(count).toList();
    // Why each song is there, for the line under it in Up Next; the codes are told, never logged (G10)
    final anchorTitle = standIn?.title ?? (contextTracks.length > 1 ? '' : (effectiveContext.firstOrNull?.title ?? ''));
    final strongest = taste.strongestArtist;
    _noteReasons({
      for (final t in picked)
        t.videoId: switch (t) {
          _ when chipIds.contains(t.videoId) => 'chip|$chipLabel',
          _ when familiar.contains(t.videoId) => 'familiar',
          _ when (group[Taste.artistKey(t.artist)] ?? 0.0) > 0.0 => 'group',
          _ when !taste.knows(t.artist) => 'new',
          _ when strongest > 0 && taste.artistScore(t.artist) / strongest >= _fondReasonMin => 'fond|${Taste.artistLabel(t.artist)}',
          _ => 'anchor|$anchorTitle',
        },
    });
    _lastProfile = profile;
    _lastArtistRegions = artistRegions;
    _lastTrackRegions = trackRegions;
    if (standIn == null && firstRadio != null && firstRadio.chips.isNotEmpty) {
      _lastChips = firstRadio.chips;
    }
    if (useSession) {
      final likedSeeds = _session.likedSeeds(_now()).where(seeds.contains).length;
      if (out.ids.isNotEmpty || resting.isNotEmpty || likedSeeds > 0) {
        _log('autoplay session memory: ${out.ids.length} songs and ${resting.length} artists left out, $likedSeeds liked songs as seeds');
      }
      _session.batchDone();
    }
    final rejected = pool.where((t) => taste.rejects(t.videoId)).length;
    final multiRadio = picked.where((t) => (radioCounts[Suggestions.songKey(t)] ?? 0) > 1).length;
    final offCount = profile.hasProfile ? picked.where((t) => profile.fit(regionFn(t), unknownFit: unknownFit) < 0.5).length : 0;
    final liftedCount = picked.where((t) => (bestPos[Suggestions.songKey(t)] ?? 0) >= Suggestions.affinityReachStart && taste.knows(t.artist)).length;
    final chipSuffix = chipLabel != null ? ', ${picked.where((t) => chipIds.contains(t.videoId)).length} from the $chipLabel radio' : '';
    final page2Suffix = page2Ids.isNotEmpty ? ", ${picked.where((t) => page2Ids.contains(t.videoId)).length} from the radio's second page" : '';
    _log(
      'picked ${picked.length} of ${pool.length} from ${lists.length} radios: '
      '${picked.where((t) => familiar.contains(t.videoId)).length} loved and heard this week, '
      '${picked.where((t) => !taste.knows(t.artist)).length} by new artists, $versions other versions left out, '
      '$rejected left more than heard, $multiRadio in more than one radio, aim $aim, '
      '$offCount off the context, $liftedCount lifted by fondness from far down$chipSuffix$page2Suffix',
    );
    if (spread.moved > 0) _log('${spread.moved} songs moved apart so no artist plays twice in a row');
    return picked;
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
      newArtistAim: _cachedAim.every,
    );
  }

  /// Songs not worth offering: the seeds themselves, those liked and those heard this week.
  Set<String> _known(List<String> seeds) => {...seeds, ...store.likedIds(), ...store.heardSince(_now() - _recentMs)};

  /// Song keys of liked songs and songs heard this week, so other versions of them are left out too.
  Set<String> _knownKeys() {
    final recentCut = _now() - _recentMs;
    return {
      for (final e in store.likedEntries()) Suggestions.songKey(TrackRef.of(e.track)),
      for (final e in store.listens())
        if (e.at.millisecondsSinceEpoch >= recentCut) Suggestions.songKey(TrackRef.of(e.track)),
    };
  }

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

  /// A loved song heard this week comes back in autoplay once it was not heard for this long.
  static const _familiarRestMs = 2 * 24 * 60 * 60 * 1000;

  /// Listens this recent tell which of autoplay's songs the person heard in this sitting.
  static const _sessionMs = 6 * 60 * 60 * 1000;
  /// When the radios hold nothing but songs heard this week, songs heard longer ago than this are given again.
  static const _tiredMs = 60 * 60 * 1000;

  /// The songs heard lately that one round tries when the chosen song's radio has nothing left.
  static const _recentTries = 3;
}

/// The radio of a chip, as far as it was read, and what was given from it (G6).
class _ChipHold {
  _ChipHold(this.label, this.anchor, this.tracks, this.continuation, {this.isFamiliar = false});
  final String label;

  /// The songs come from this device's library, not from a radio of YouTube (G10).
  final bool isFamiliar;
  final String anchor;
  List<TrackRef> tracks;
  String? continuation;
  var given = 0;
}
