import 'dart:async';
import 'dart:convert';

import '../app_log.dart';
import '../models.dart';
import '../music_models.dart';
import '../recap/recap_rows.dart';
import 'play_clock.dart';
import 'together.dart';
import 'wire.dart';

/// Where the library is kept between visits: one document, read when the app starts and written after a change.
abstract interface class LibraryDisk {
  Future<String?> read();
  Future<void> write(String json);
}

/// Optional split storage so a browser only JSON-encodes and writes the parts that actually changed (`core`, `history`, `recap`)
/// instead of serializing the whole library (including thousands of Recap rows) on every like or playlist edit.
abstract interface class PartedLibraryDisk implements LibraryDisk {
  Future<Map<String, String>> readParts(List<String> parts);
  Future<void> writeParts(Map<String, String> parts, {bool dropLegacy = false});
}

/// What a person keeps in the app: songs they liked, what they listened to and their playlists, in memory with the
/// changed parts saved to [disk] a moment after each change. Dart counterpart of `LibraryStore.kt` and `LibraryStore.swift`
/// for the parts a browser has (no downloads and no files on the device).
///
/// [tracks] holds the details of every song something points to, so lists can be shown without the network; a song
/// nothing points to any more is dropped.
class LibraryStore {
  static const partCore = 'core';
  static const partHistory = 'history';
  static const partRecap = 'recap';
  static const allParts = [partCore, partHistory, partRecap];

  LibraryStore({
    this.disk,
    String? stored,
    Map<String, String>? storedParts,
    int Function()? nowMs,
    this.saveAfter = const Duration(milliseconds: 400),
    this.offsetOf = RecapDays.offsetAt,
  }) : _now = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch) {
    _exactSince = _now();
    if (storedParts != null && storedParts.containsKey(partCore)) {
      _hasCoreOnDisk = true;
      try {
        _loadParts(storedParts);
      } on Object {
        // A document that cannot be read is an empty library, as a database that cannot be opened would be
      }
    } else if (stored != null) {
      try {
        _load(jsonDecode(stored) as Map<String, Object?>);
        // Legacy single-document upgrade: write all three parted keys on the first flush when backed by PartedLibraryDisk
        if (disk is PartedLibraryDisk) {
          _dirtyCore = true;
          _dirtyHistory = true;
          _dirtyRecap = true;
          _hadLegacyOnDisk = true;
        }
      } on Object {
        // A document that cannot be read is an empty library, as a database that cannot be opened would be
      }
    }
  }

  /// The offset from UTC of the person's clock at a moment, for the day and the hour of the listening statistics.
  final int Function(int at) offsetOf;

  final LibraryDisk? disk;
  final Duration saveAfter;
  final int Function() _now;

  /// Called after every change, so a screen that shows the library can refresh.
  void Function()? onChanged;

  static const recentLimit = 100;
  static const historyKeep = 2000;
  static const skipsKeep = 300;
  static const maxPlaylist = 500;
  static const maxName = 60;
  static const coverParts = 4;

  final _tracks = <String, Track>{};
  // Liked songs by id, with the time they were liked
  final _likes = <String, int>{};
  // One entry per listen, oldest first: the song, when it counted, where it came from, how much of it played (percent)
  final _history = <(String, int, String?, int?)>[];
  // Songs left after a few seconds, oldest first
  final _skips = <(String, int, String?)>[];
  // What was asked not to be offered, the latest last
  final _blocked = <_Blocked>[];
  // What the person told the taste (see TasteMarks), the latest last
  final _marks = <_Blocked>[];
  // What YouTube listed beside a seed song, by the seed's id
  final _suggestions = <String, _Cached>{};
  final _playlists = <_Playlist>[];
  final _folders = <_Folder>[];

  // The listening statistics (Recap): plays and time by day and song, time by hour, time in a room by day and member, and a
  // frozen copy of the listens from before the time was counted. Days are `YYYY-MM-DD` on the clock of the person.
  final _days = <String, _ListenDay>{};
  final _hours = <String, List<Object>>{};
  final _rooms = <String, RecapRoom>{};
  final _backfill = <(String, int)>[];
  var _exactSince = 0;
  var _recording = true;
  String? _upgradeNote;
  var _nextId = 1;
  Timer? _saving;
  var _dirty = false;
  var _dirtyCore = false;
  var _dirtyHistory = false;
  var _dirtyRecap = false;
  var _hasCoreOnDisk = false;
  var _hadLegacyOnDisk = false;
  var _tasteRevision = 0;

  /// Monotonic counter incremented when likes, listens, skips, or taste marks change (mirrors Android/iOS `tasteVersion`).
  int get tasteRevision => _tasteRevision;

  /// The name given to a playlist or folder that has none; the app sets it to the language of the screen.
  String Function() unnamed = () => 'Untitled';

  // ------------------------------------------------------------------ likes

  /// Liked songs, the most recently liked first.
  List<Track> liked() {
    final ids = _likes.keys.toList()
      ..sort((a, b) {
        final byTime = _likes[b]!.compareTo(_likes[a]!);
        return byTime != 0 ? byTime : a.compareTo(b);
      });
    return [for (final id in ids) _tracks[id]!];
  }

  /// Liked songs with the time each was liked, the latest first: what the taste is worked out from.
  List<HistoryEntry> likedEntries() => [
    for (final t in liked())
      HistoryEntry(track: t, at: DateTime.fromMillisecondsSinceEpoch(_likes[t.videoId]!), plays: 1),
  ];

  /// Ids of the liked songs.
  Set<String> likedIds() => _likes.keys.toSet();

  void setLiked(Track track, bool liked) {
    if (liked) {
      _remember(track);
      // Liking a song that is already liked keeps the time it was first liked
      _likes.putIfAbsent(track.videoId, _now);
    } else {
      _likes.remove(track.videoId);
      _dropUnused();
    }
    _tasteRevision++;
    _changed(core: true);
  }

  // ------------------------------------------------------------------ history

  /// Songs heard, once each, the one heard last first.
  List<HistoryEntry> recent({int limit = recentLimit}) {
    final last = <String, int>{};
    final plays = <String, int>{};
    for (final (id, at, _, _) in _history) {
      if (at >= (last[id] ?? 0)) last[id] = at;
      plays[id] = (plays[id] ?? 0) + 1;
    }
    final ids = last.keys.toList()
      ..sort((a, b) {
        final byTime = last[b]!.compareTo(last[a]!);
        return byTime != 0 ? byTime : a.compareTo(b);
      });
    return [
      for (final id in ids.take(limit))
        HistoryEntry(track: _tracks[id]!, at: DateTime.fromMillisecondsSinceEpoch(last[id]!), plays: plays[id]!),
    ];
  }

  /// [track] was heard. Only the last [historyKeep] listens are kept.
  void recordListen(Track track, {String? source}) {
    var coreChanged = _remember(track);
    final at = _now();
    _history.add((track.videoId, at, source, null));
    if (_recording) _countPlay(track.videoId, at);
    if (_history.length > historyKeep) _history.removeRange(0, _history.length - historyKeep);
    if (_dropUnused()) coreChanged = true;
    _tasteRevision++;
    _changed(core: coreChanged, history: true, recap: _recording);
  }

  /// The latest listen of [videoId] was left after [pct] percent of the song played. Whether there was one to mark.
  bool recordPlayed(String videoId, int pct) {
    final at = _history.lastIndexWhere((h) => h.$1 == videoId);
    if (at < 0) return false;
    final (id, heardAt, source, _) = _history[at];
    _history[at] = (id, heardAt, source, pct);
    _tasteRevision++;
    _save(history: true);
    return true;
  }

  /// Every listen, the latest first, each with its own time: what the taste is worked out from.
  List<HistoryEntry> listens({int limit = historyKeep}) => [
    for (final (id, at, source, pct) in _history.reversed.take(limit))
      HistoryEntry(track: _tracks[id]!, at: DateTime.fromMillisecondsSinceEpoch(at), plays: 1, source: source, playedPct: pct),
  ];

  /// Ids of the songs heard since [since] (ms since the epoch).
  Set<String> heardSince(int since) => {
    for (final (id, at, _, _) in _history)
      if (at >= since) id,
  };

  /// [track] was left after a few seconds. Only the last [skipsKeep] are kept. It is not announced: nothing shows it.
  void recordSkip(Track track, {String? source}) {
    var coreChanged = _remember(track);
    _skips.add((track.videoId, _now(), source));
    if (_skips.length > skipsKeep) _skips.removeRange(0, _skips.length - skipsKeep);
    if (_dropUnused()) coreChanged = true;
    _tasteRevision++;
    _save(core: coreChanged, history: true);
  }

  /// Songs left after a few seconds, the latest first, each time one entry.
  List<HistoryEntry> skipped() => [
    for (final (id, at, source) in _skips.reversed)
      HistoryEntry(track: _tracks[id]!, at: DateTime.fromMillisecondsSinceEpoch(at), plays: 1, source: source),
  ];

  /// For each source, the songs heard and the songs left after a few seconds since [since] (ms since the epoch); a row
  /// from before sources is [ListenSource.chosen].
  List<SourceStats> sourceStats(int since) {
    final heard = <String, int>{};
    final skipped = <String, int>{};
    for (final (_, at, source, _) in _history) {
      if (at >= since) heard.update(source ?? ListenSource.chosen, (n) => n + 1, ifAbsent: () => 1);
    }
    for (final (_, at, source) in _skips) {
      if (at >= since) skipped.update(source ?? ListenSource.chosen, (n) => n + 1, ifAbsent: () => 1);
    }
    return [
      for (final source in {...heard.keys, ...skipped.keys}.toList()..sort())
        SourceStats(source: source, heard: heard[source] ?? 0, skipped: skipped[source] ?? 0),
    ];
  }

  /// A listen of the song was counted on the day of [at]; the first listen of a day is also when the song first counted.
  void _countPlay(String videoId, int at) {
    final row = _days.putIfAbsent('${RecapDays.dayOf(at, offsetOf(at))}|$videoId', _ListenDay.new);
    row.plays++;
    if (row.firstAt == null || row.firstAt! > at) row.firstAt = at;
  }

  // ------------------------------------------------------------------ recap

  /// What was said about the statistics when the document was brought up to date (once), for the log.
  String? takeUpgradeNote() {
    final note = _upgradeNote;
    _upgradeNote = null;
    return note;
  }

  /// [ms] of [track] played, ending at [endAt]: added to the day and the hour it was played in (a stretch over the turn of an
  /// hour or a day is cut there), and to the time in a room when [inRoom]. Not announced: nothing shows it at once.
  void addListenTime(Track track, int endAt, int ms, bool inRoom) {
    if (ms <= 0 || !_recording) return;
    final coreChanged = _remember(track);
    for (final (day, hour, part) in RecapDays.slices(endAt, ms, offsetOf)) {
      final row = _days.putIfAbsent('$day|${track.videoId}', _ListenDay.new);
      row.ms += part;
      if (inRoom) row.roomMs += part;
      final h = _hours.putIfAbsent('$day|$hour', () => [day, hour, 0]);
      h[2] = (h[2] as int) + part;
    }
    _save(core: coreChanged, recap: true);
  }

  /// [ms] of listening that ended at [endAt] were spent in the room [here] with somebody else listening along: added, on the
  /// day (or days) it was, to the room and to each of them. Nothing when nobody else was there. Not announced, like
  /// [addListenTime].
  void addRoomTime(TogetherHere here, int endAt, int ms) {
    if (ms <= 0 || here.others.isEmpty || !_recording) return;
    final perDay = <String, int>{};
    for (final (day, _, part) in RecapDays.slices(endAt, ms, offsetOf)) {
      perDay.update(day, (v) => v + part, ifAbsent: () => part);
    }
    for (final e in perDay.entries) {
      _roomRow(e.key, here.key, Together.room, here.roomName, e.value, 0);
      for (final person in here.others) {
        _roomRow(e.key, here.key, person.id, person.name, e.value, 0);
      }
    }
    _save(recap: true);
  }

  /// A song that [adder] put on the queue of the room with the key [roomKey] was heard, at [at]: one more of theirs.
  void addRoomAdded(String roomKey, TogetherPerson adder, int at) {
    if (!_recording) return;
    _roomRow(RecapDays.dayOf(at, offsetOf(at)), roomKey, adder.id, adder.name, 0, 1);
    _save(recap: true);
  }

  /// One row of the rooms, made when it is not there; a name that is not empty replaces the one the row had.
  void _roomRow(String day, String roomKey, String memberId, String name, int ms, int added) {
    final key = '$day|$roomKey|$memberId';
    final was = _rooms[key];
    _rooms[key] = RecapRoom(
      day: day,
      roomKey: roomKey,
      memberId: memberId,
      name: name.isEmpty ? was?.name ?? '' : name,
      ms: (was?.ms ?? 0) + ms,
      added: (was?.added ?? 0) + added,
    );
  }

  /// The rows of the statistics for the moments from [from] to [to] (ms since the epoch, both included), by day on the
  /// person's clock.
  RecapRows recapRows(int from, int to) {
    final a = RecapDays.dayOf(from, offsetOf(from));
    final b = RecapDays.dayOf(to, offsetOf(to));
    bool within(String day) => day.compareTo(a) >= 0 && day.compareTo(b) <= 0;
    final days = [
      for (final e in _days.entries)
        if (within(e.key.substring(0, 10)))
          RecapDay(day: e.key.substring(0, 10), videoId: e.key.substring(11), plays: e.value.plays, ms: e.value.ms, roomMs: e.value.roomMs, firstAt: e.value.firstAt),
    ]..sort((x, y) => x.day != y.day ? x.day.compareTo(y.day) : x.videoId.compareTo(y.videoId));
    final backfill = [
      for (final (id, at) in _backfill)
        if (at >= from && at <= to) RecapBackfill(videoId: id, playedAt: at),
    ]..sort((x, y) => x.playedAt != y.playedAt ? x.playedAt.compareTo(y.playedAt) : x.videoId.compareTo(y.videoId));
    final hours = [
      for (final h in _hours.values)
        if (within(h[0] as String)) RecapHour(day: h[0] as String, hour: h[1] as int, ms: h[2] as int),
    ]..sort((x, y) => x.day != y.day ? x.day.compareTo(y.day) : x.hour.compareTo(y.hour));
    final rooms = [
      for (final r in _rooms.values)
        if (within(r.day)) r,
    ]..sort((x, y) => x.day != y.day ? x.day.compareTo(y.day) : x.roomKey != y.roomKey ? x.roomKey.compareTo(y.roomKey) : x.memberId.compareTo(y.memberId));
    final ids = {for (final d in days) d.videoId, for (final f in backfill) f.videoId};
    return RecapRows(
      days: days,
      hours: hours,
      rooms: rooms,
      backfill: backfill,
      tracks: {for (final id in ids) if (_tracks[id] != null) id: _tracks[id]!},
      exactSince: _exactSince,
      recording: _recording,
    );
  }

  /// Switches the writing of the statistics on or off. What is there stays.
  void setRecapRecording(bool on) {
    _recording = on;
    _save(recap: true);
  }

  /// Forgets every statistic, and begins counting again from now. The history of listens is not touched.
  void recapClear() {
    _days.clear();
    _hours.clear();
    _rooms.clear();
    _backfill.clear();
    _exactSince = _now();
    final coreChanged = _dropUnused();
    _changed(core: coreChanged, recap: true);
  }

  void clearHistory() {
    _history.clear();
    // What was left is part of the listening a person asked to forget
    _skips.clear();
    final coreChanged = _dropUnused();
    _tasteRevision++;
    _changed(core: coreChanged, history: true);
  }

  // ------------------------------------------------------------------ blocked

  /// Blocks a `song` (key: video id) or an `artist` (key: `Taste.artistKey`); blocking again changes the label.
  void block(String kind, String key, String label) {
    _blocked.removeWhere((b) => b.kind == kind && b.key == key);
    _blocked.add(_Blocked(kind, key, label, _now()));
    _changed();
  }

  void unblock(String kind, String key) {
    _blocked.removeWhere((b) => b.kind == kind && b.key == key);
    _changed();
  }

  /// What was blocked, the latest first.
  List<BlockedItem> blocked() => [
    for (final b in _blocked.reversed) BlockedItem(kind: b.kind, key: b.key, label: b.label),
  ];

  // ------------------------------------------------------------------ taste marks

  /// What the person told the taste (see [TasteMarks]), the latest first.
  List<TasteMark> tasteMarks() => [
    for (final m in _marks.reversed) TasteMark(kind: m.kind, key: m.key, label: m.label, at: m.at),
  ];

  /// Puts a mark on the taste ([on]), or takes it off. A mark of the same kind and key is replaced.
  void setTasteMark(String kind, String key, String label, {required bool on}) {
    _marks.removeWhere((m) => m.kind == kind && m.key == key);
    if (on) _marks.add(_Blocked(kind, key, label, _now()));
    _tasteRevision++;
    _changed();
  }

  // ------------------------------------------------------------------ suggestions

  /// What was kept for [seed], or null.
  ({List<TrackRef> tracks, int fetchedAt})? cachedSuggestions(String seed) {
    final kept = _suggestions[seed];
    return kept == null ? null : (tracks: kept.tracks, fetchedAt: kept.fetchedAt);
  }

  void putSuggestions(String seed, List<TrackRef> tracks, int at) {
    _suggestions[seed] = _Cached(tracks, at);
    _changed();
  }

  /// Forgets what was kept for every seed but [seeds].
  void keepSuggestionsFor(Iterable<String> seeds) {
    final keep = seeds.toSet();
    if (_suggestions.keys.every(keep.contains)) return;
    _suggestions.removeWhere((seed, _) => !keep.contains(seed));
    _save();
  }

  // ------------------------------------------------------------------ playlists

  /// Playlists, the one changed last first.
  List<SavedPlaylist> playlists() {
    final sorted = [..._playlists]..sort((a, b) {
      final byTime = b.updatedAt.compareTo(a.updatedAt);
      return byTime != 0 ? byTime : b.id.compareTo(a.id);
    });
    return [
      for (final p in sorted)
        SavedPlaylist(
          id: p.id,
          name: p.name,
          count: p.items.length,
          thumbs: _coverThumbs(p),
          folderId: p.folderId,
        ),
    ];
  }

  /// The pictures of the first songs, each once: what the cover of a playlist is made of.
  List<String> _coverThumbs(_Playlist p) {
    final thumbs = <String>[];
    for (final id in p.items) {
      final thumb = _tracks[id]?.thumb;
      if (thumb != null && !thumbs.contains(thumb)) thumbs.add(thumb);
      if (thumbs.length == coverParts) break;
    }
    return thumbs;
  }

  /// The songs of a playlist in order; empty when there is no such playlist.
  List<Track> playlistTracks(int id) => [
    for (final songId in _playlist(id)?.items ?? const <String>[]) _tracks[songId]!,
  ];

  /// Makes a playlist, with [tracks] in it if given, and returns its id.
  int createPlaylist(String name, List<Track> tracks) {
    final at = _now();
    final playlist = _Playlist(_nextId++, _cleanName(name), at, at);
    _playlists.add(playlist);
    _append(playlist, tracks);
    _changed();
    return playlist.id;
  }

  void renamePlaylist(int id, String name) => _change(id, (p) => p.name = _cleanName(name));

  /// Deletes the playlist; the songs stay wherever else they are kept.
  void deletePlaylist(int id) {
    _playlists.removeWhere((p) => p.id == id);
    _dropUnused();
    _changed();
  }

  /// Adds songs at the end; those already in the playlist are left where they are. Returns how many were added.
  int addToPlaylist(int id, List<Track> tracks) {
    var added = 0;
    _change(id, (p) => added = _append(p, tracks));
    return added;
  }

  void removeFromPlaylist(int id, String videoId) => _change(id, (p) {
    p.items.remove(videoId);
    _dropUnused();
  });

  /// Puts a song at place [toIndex] (0 is the top) of the playlist.
  void movePlaylistItem(int id, String videoId, int toIndex) => _change(id, (p) {
    if (!p.items.remove(videoId)) return;
    p.items.insert(toIndex.clamp(0, p.items.length), videoId);
  });

  int _append(_Playlist p, List<Track> tracks) {
    var added = 0;
    for (final track in tracks) {
      if (p.items.length >= maxPlaylist) break;
      if (p.items.contains(track.videoId)) continue;
      _remember(track);
      p.items.add(track.videoId);
      added++;
    }
    return added;
  }

  /// Runs [change] on one playlist, stamps it as changed and announces it.
  void _change(int id, void Function(_Playlist p) change) {
    final playlist = _playlist(id);
    if (playlist == null) return;
    change(playlist);
    playlist.updatedAt = _now();
    _changed();
  }

  _Playlist? _playlist(int id) {
    for (final p in _playlists) {
      if (p.id == id) return p;
    }
    return null;
  }

  // ------------------------------------------------------------------ folders

  /// Folders, the one changed last first.
  List<PlaylistFolder> folders() {
    final sorted = [..._folders]..sort((a, b) {
      final byTime = b.updatedAt.compareTo(a.updatedAt);
      return byTime != 0 ? byTime : b.id.compareTo(a.id);
    });
    return [for (final f in sorted) PlaylistFolder(id: f.id, name: f.name)];
  }

  /// Makes a folder and returns its id.
  int createFolder(String name) {
    final at = _now();
    final folder = _Folder(_nextId++, _cleanName(name), at);
    _folders.add(folder);
    _changed();
    return folder.id;
  }

  void renameFolder(int id, String name) {
    final folder = _folder(id);
    if (folder == null) return;
    folder
      ..name = _cleanName(name)
      ..updatedAt = _now();
    _changed();
  }

  /// Deletes the folder; its playlists stay, out of any folder.
  void deleteFolder(int id) {
    for (final p in _playlists) {
      if (p.folderId == id) p.folderId = null;
    }
    _folders.removeWhere((f) => f.id == id);
    _changed();
  }

  /// Puts the playlist in the folder, or out of any with a null [folderId]. The playlist is not counted as changed, but
  /// the folder is.
  void setPlaylistFolder(int id, int? folderId) {
    final playlist = _playlist(id);
    if (playlist == null) return;
    final at = _now();
    for (final folder in {playlist.folderId, folderId}) {
      if (folder != null) _folder(folder)?.updatedAt = at;
    }
    playlist.folderId = folderId;
    _changed();
  }

  _Folder? _folder(int id) {
    for (final f in _folders) {
      if (f.id == id) return f;
    }
    return null;
  }

  // ------------------------------------------------------------------ keeping

  String _cleanName(String name) {
    final clean = name.trim();
    if (clean.isEmpty) return unnamed();
    return clean.length > maxName ? clean.substring(0, maxName) : clean;
  }

  bool _remember(Track track) {
    final prev = _tracks[track.videoId];
    final next = Track(
      videoId: track.videoId,
      title: track.title,
      artist: track.artist,
      thumb: track.thumb,
      durMs: track.durMs > 0 ? track.durMs : (prev?.durMs ?? 0),
      explicit: track.explicit || (prev?.explicit ?? false),
      year: track.year ?? prev?.year,
    );
    if (prev != null &&
        prev.title == next.title &&
        prev.artist == next.artist &&
        prev.thumb == next.thumb &&
        prev.durMs == next.durMs &&
        prev.explicit == next.explicit &&
        prev.year == next.year) {
      return false;
    }
    _tracks[track.videoId] = next;
    return true;
  }

  bool _dropUnused() {
    final before = _tracks.length;
    final used = {
      ..._likes.keys,
      for (final (id, _, _, _) in _history) id,
      for (final (id, _, _) in _skips) id,
      for (final key in _days.keys) key.substring(11),
      for (final (id, _) in _backfill) id,
      for (final p in _playlists) ...p.items,
    };
    _tracks.removeWhere((id, _) => !used.contains(id));
    return _tracks.length != before;
  }

  void _changed({bool core = false, bool history = false, bool recap = false}) {
    onChanged?.call();
    // Callers that did not name a part (playlists, folders, blocks, marks, suggestions) modify core
    final any = core || history || recap;
    _save(core: any ? core : true, history: history, recap: recap);
  }

  /// Writes the changed parts of the library after the pause, without telling the screens: nothing they show changed.
  void _save({bool core = false, bool history = false, bool recap = false}) {
    if (disk == null) return;
    final any = core || history || recap;
    if (!any) {
      _dirtyCore = true;
    } else {
      if (core) _dirtyCore = true;
      if (history) _dirtyHistory = true;
      if (recap) _dirtyRecap = true;
    }
    _dirty = true;
    _saving?.cancel();
    _saving = Timer(saveAfter, flush);
  }

  // ------------------------------------------------------------------ sync

  /// The library as the sync engine reads it (see `Backend.librarySnapshot`): songs once each, then likes, playlists and
  /// folders with their ids here, listens, blocks and marks.
  String snapshot() {
    final used = {
      ..._likes.keys,
      for (final p in _playlists) ...p.items,
      for (final h in _history) h.$1,
      for (final s in _skips) s.$1,
    };
    return jsonEncode({
      'songs': {
        for (final id in used)
          if (_tracks[id] case final t? when !t.isLocal) id: _songJson(t),
      },
      'liked': [for (final e in _likes.entries) {'id': e.key, 'at': e.value}],
      'playlists': [
        for (final p in _playlists)
          {
            'id': p.id,
            'name': p.name,
            'folderId': p.folderId,
            'createdAt': p.createdAt,
            'updatedAt': p.updatedAt,
            'songs': p.items,
          },
      ],
      'folders': [
        for (final f in _folders) {'id': f.id, 'name': f.name, 'createdAt': f.updatedAt, 'updatedAt': f.updatedAt},
      ],
      'history': [
        for (final (id, at, source, pct) in _history)
          {'id': id, 'at': at, if (source != null) 'source': source, if (pct != null) 'pct': pct},
      ],
      'skips': [
        for (final (id, at, source) in _skips) {'id': id, 'at': at, if (source != null) 'source': source},
      ],
      'blocked': [for (final b in _blocked) {'kind': b.kind, 'key': b.key, 'label': b.label, 'at': b.at}],
      'marks': [for (final m in _marks) {'kind': m.kind, 'key': m.key, 'label': m.label, 'at': m.at}],
    });
  }

  static Map<String, Object?> _songJson(Track t) => {
    'title': t.title,
    'artist': t.artist,
    'thumb': t.thumb,
    'durMs': t.durMs,
    if (t.explicit) 'explicit': true,
    if (t.year != null) 'year': t.year,
  };

  /// Adds what [json] holds (`songs`, `liked`, `history`, `blocked`, `marks`) with the times it gives; what is here stays.
  /// Listens beyond the limit go by time, the oldest first.
  void merge(String json) {
    final root = (jsonDecode(json) as Map).cast<String, Object?>();
    final songs = (root['songs'] as Map? ?? const {}).cast<String, Object?>();
    Track? song(String id) {
      final m = (songs[id] as Map?)?.cast<String, Object?>();
      final title = m?['title'] as String?;
      if (m == null || title == null || title.trim().isEmpty || id.isEmpty || id.length > 32) return null;
      return Track(
        videoId: id,
        title: title,
        artist: m['artist'] as String? ?? '',
        thumb: m['thumb'] as String?,
        durMs: (m['durMs'] as num?)?.toInt() ?? 0,
        explicit: m['explicit'] == true,
        year: m['year'] as String?,
      );
    }

    for (final item in root['liked'] as List? ?? const []) {
      final like = (item as Map).cast<String, Object?>();
      final track = song(like['id'] as String);
      if (track == null) continue;
      _remember(track);
      _likes.putIfAbsent(track.videoId, () => (like['at'] as num).toInt());
    }
    final seenIndex = <(String, int), int>{
      for (var i = 0; i < _history.length; i++) (_history[i].$1, _history[i].$2): i,
    };
    for (final item in root['history'] as List? ?? const []) {
      final listen = (item as Map).cast<String, Object?>();
      final track = song(listen['id'] as String);
      final at = (listen['at'] as num).toInt();
      final rawSource = listen['source'] as String?;
      final source = rawSource != null && rawSource.trim().isNotEmpty ? rawSource.substring(0, rawSource.length > 32 ? 32 : rawSource.length) : null;
      final rawPct = (listen['pct'] as num?)?.toInt();
      final pct = rawPct != null && rawPct >= 0 && rawPct <= 100 ? rawPct : null;
      if (track == null) continue;
      final existing = seenIndex[(track.videoId, at)];
      if (existing != null) {
        final cur = _history[existing];
        if ((cur.$3 == null && source != null) || (cur.$4 == null && pct != null)) {
          _history[existing] = (cur.$1, cur.$2, cur.$3 ?? source, cur.$4 ?? pct);
        }
        continue;
      }
      _remember(track);
      seenIndex[(track.videoId, at)] = _history.length;
      _history.add((track.videoId, at, source, pct));
    }
    _history.sort((a, b) => a.$2.compareTo(b.$2));
    if (_history.length > historyKeep) _history.removeRange(0, _history.length - historyKeep);
    final seenSkip = <(String, int), int>{
      for (var i = 0; i < _skips.length; i++) (_skips[i].$1, _skips[i].$2): i,
    };
    for (final item in root['skips'] as List? ?? const []) {
      final skip = (item as Map).cast<String, Object?>();
      final id = skip['id'] as String? ?? '';
      if (id.trim().isEmpty) {
        AppLog.w('library', 'backup skip left out: missing id');
        continue;
      }
      final track = song(id);
      if (track == null) {
        AppLog.w('library', 'backup skip left out: unknown song');
        continue;
      }
      final at = (skip['at'] as num?)?.toInt() ?? 0;
      final rawSource = skip['source'] as String?;
      final source = rawSource != null && rawSource.trim().isNotEmpty ? rawSource.substring(0, rawSource.length > 32 ? 32 : rawSource.length) : null;
      final existing = seenSkip[(track.videoId, at)];
      if (existing != null) {
        final cur = _skips[existing];
        if (cur.$3 == null && source != null) _skips[existing] = (cur.$1, cur.$2, source);
        continue;
      }
      _remember(track);
      seenSkip[(track.videoId, at)] = _skips.length;
      _skips.add((track.videoId, at, source));
    }
    _skips.sort((a, b) => a.$2.compareTo(b.$2));
    if (_skips.length > skipsKeep) _skips.removeRange(0, _skips.length - skipsKeep);
    for (final item in root['blocked'] as List? ?? const []) {
      final b = (item as Map).cast<String, Object?>();
      if (!_blocked.any((o) => o.kind == b['kind'] && o.key == b['key'])) {
        _blocked.add(_Blocked(b['kind'] as String, b['key'] as String, b['label'] as String? ?? '', (b['at'] as num?)?.toInt() ?? 0));
      }
    }
    for (final item in root['marks'] as List? ?? const []) {
      final m = (item as Map).cast<String, Object?>();
      if (!_marks.any((o) => o.kind == m['kind'] && o.key == m['key'])) {
        _marks.add(_Blocked(m['kind'] as String, m['key'] as String, m['label'] as String? ?? '', (m['at'] as num?)?.toInt() ?? 0));
      }
    }
    _dropUnused();
    _tasteRevision++;
    _changed(core: true, history: true);
  }

  /// Writes what changed now rather than after the pause, for a page that is going away.
  Future<void> flush() async {
    if (!_dirty) return;
    _dirty = false;
    _saving?.cancel();
    final target = disk;
    if (target == null) return;
    if (target is PartedLibraryDisk) {
      if (!_hasCoreOnDisk) {
        _dirtyCore = true;
      }
      final parts = <String, String>{};
      if (_dirtyCore) {
        _dirtyCore = false;
        parts[partCore] = jsonEncode(_coreJson());
      }
      if (_dirtyHistory) {
        _dirtyHistory = false;
        parts[partHistory] = jsonEncode(_historyJson());
      }
      if (_dirtyRecap) {
        _dirtyRecap = false;
        parts[partRecap] = jsonEncode(_recapJson());
      }
      if (parts.isNotEmpty) {
        final dropLegacy =
            _hadLegacyOnDisk &&
            parts.containsKey(partCore) &&
            parts.containsKey(partHistory) &&
            parts.containsKey(partRecap);
        await target.writeParts(parts, dropLegacy: dropLegacy);
        if (parts.containsKey(partCore)) _hasCoreOnDisk = true;
        if (dropLegacy) _hadLegacyOnDisk = false;
      }
      return;
    }
    _dirtyCore = false;
    _dirtyHistory = false;
    _dirtyRecap = false;
    await target.write(jsonEncode(_toJson()));
  }

  Map<String, Object?> _coreJson() => {
    'v': 4,
    'next': _nextId,
    'tracks': [
      for (final t in _tracks.values)
        [t.videoId, t.title, t.artist, t.thumb, t.durMs, if (t.explicit || t.year != null) ...[t.explicit, t.year]],
    ],
    'likes': [for (final e in _likes.entries) [e.key, e.value]],
    'blocked': [
      for (final b in _blocked) [b.kind, b.key, b.label, b.at],
    ],
    'marks': [
      for (final m in _marks) [m.kind, m.key, m.label, m.at],
    ],
    'suggestions': {
      for (final e in _suggestions.entries)
        e.key: {
          'at': e.value.fetchedAt,
          'tracks': [
            for (final t in e.value.tracks)
              [t.videoId, t.title, t.artist, t.thumb, t.durMs, if (t.explicit || t.year != null) ...[t.explicit, t.year]],
          ],
        },
    },
    'playlists': [
      for (final p in _playlists)
        {'id': p.id, 'name': p.name, 'created': p.createdAt, 'updated': p.updatedAt, 'folder': p.folderId, 'items': p.items},
    ],
    'folders': [
      for (final f in _folders) {'id': f.id, 'name': f.name, 'updated': f.updatedAt},
    ],
  };

  Map<String, Object?> _historyJson() => {
    'history': [for (final (id, at, source, pct) in _history) [id, at, source, ?pct]],
    'skips': [for (final (id, at, source) in _skips) [id, at, source]],
  };

  Map<String, Object?> _recapJson() => {
    'since': _exactSince,
    'rec': _recording,
    'days': [
      for (final e in _days.entries) [e.key.substring(0, 10), e.key.substring(11), e.value.plays, e.value.ms, e.value.roomMs, e.value.firstAt],
    ],
    'hours': [for (final h in _hours.values) h],
    'rooms': [
      for (final r in _rooms.values) [r.day, r.roomKey, r.memberId, r.name, r.ms, r.added],
    ],
    'backfill': [for (final (id, at) in _backfill) [id, at]],
  };

  Map<String, Object?> _toJson() => {
    ..._coreJson(),
    ..._historyJson(),
    'recap': _recapJson(),
  };

  void _loadParts(Map<String, String> parts) {
    final core = jsonDecode(parts[partCore]!) as Map<String, Object?>;
    final history = parts[partHistory] == null ? const <String, Object?>{} : jsonDecode(parts[partHistory]!) as Map<String, Object?>;
    final recap = parts[partRecap] == null ? null : jsonDecode(parts[partRecap]!) as Map<String, Object?>;
    _load({
      ...core,
      'history': history['history'] ?? const [],
      'skips': history['skips'] ?? const [],
      'recap': ?recap,
    });
  }

  void _load(Map<String, Object?> json) {
    for (final row in json['tracks'] as List) {
      final t = row as List;
      _tracks[t[0] as String] = Track(
        videoId: t[0] as String,
        title: t[1] as String,
        artist: t[2] as String,
        thumb: t[3] as String?,
        durMs: (t[4] as num).toInt(),
        explicit: t.length > 5 && t[5] == true,
        year: t.length > 6 ? t[6] as String? : null,
      );
    }
    for (final row in json['likes'] as List) {
      final l = row as List;
      _likes[l[0] as String] = (l[1] as num).toInt();
    }
    for (final row in json['history'] as List) {
      final h = row as List;
      // A row written before version 3 has no source, and one before the share played was kept no share
      _history.add((h[0] as String, (h[1] as num).toInt(), h.length > 2 ? h[2] as String? : null, h.length > 3 ? (h[3] as num).toInt() : null));
    }
    // A document written before the taste had none of these
    for (final row in json['skips'] as List? ?? const []) {
      final h = row as List;
      _skips.add((h[0] as String, (h[1] as num).toInt(), h.length > 2 ? h[2] as String? : null));
    }
    for (final row in json['blocked'] as List? ?? const []) {
      final b = row as List;
      _blocked.add(_Blocked(b[0] as String, b[1] as String, b[2] as String, (b[3] as num).toInt()));
    }
    for (final row in json['marks'] as List? ?? const []) {
      final m = row as List;
      _marks.add(_Blocked(m[0] as String, m[1] as String, m[2] as String, (m[3] as num).toInt()));
    }
    (json['suggestions'] as Map<String, Object?>? ?? const {}).forEach((seed, value) {
      final m = value as Map<String, Object?>;
      _suggestions[seed] = _Cached([
        for (final row in m['tracks'] as List)
          TrackRef(
            (row as List)[0] as String,
            row[1] as String,
            row[2] as String,
            row[3] as String?,
            (row[4] as num).toInt(),
            explicit: row.length > 5 && row[5] == true,
            year: row.length > 6 ? row[6] as String? : null,
          ),
      ], (m['at'] as num).toInt());
    });
    for (final p in json['playlists'] as List) {
      final m = p as Map<String, Object?>;
      _playlists.add(
        _Playlist(
          (m['id'] as num).toInt(),
          m['name'] as String,
          (m['created'] as num).toInt(),
          (m['updated'] as num).toInt(),
        )
          ..folderId = (m['folder'] as num?)?.toInt()
          ..items.addAll((m['items'] as List).cast<String>()),
      );
    }
    for (final f in json['folders'] as List) {
      final m = f as Map<String, Object?>;
      _folders.add(_Folder((m['id'] as num).toInt(), m['name'] as String, (m['updated'] as num).toInt()));
    }
    _nextId = (json['next'] as num).toInt();
    final recap = json['recap'] as Map<String, Object?>?;
    if (recap == null) {
      // A document from before the statistics: the listens it has are copied once and left alone (they have no time of
      // playing), and the time is counted as it plays from now
      for (final (id, at, _, _) in _history) {
        _backfill.add((id, at));
      }
      _upgradeNote = 'recap tables ready (v4), backfilled ${_backfill.length} listens from '
          '${_backfill.isEmpty ? '-' : RecapDays.dayOf(_backfill.map((f) => f.$2).reduce((a, b) => a < b ? a : b), offsetOf(_backfill.map((f) => f.$2).reduce((a, b) => a < b ? a : b))).substring(0, 7)}';
      _save(core: true, history: true, recap: true);
      return;
    }
    _exactSince = (recap['since'] as num).toInt();
    _recording = recap['rec'] != false;
    for (final row in recap['days'] as List) {
      final d = row as List;
      _days['${d[0]}|${d[1]}'] = _ListenDay()
        ..plays = (d[2] as num).toInt()
        ..ms = (d[3] as num).toInt()
        ..roomMs = (d[4] as num).toInt()
        ..firstAt = (d[5] as num?)?.toInt();
    }
    for (final row in recap['hours'] as List) {
      final h = row as List;
      _hours['${h[0]}|${h[1]}'] = [h[0] as String, (h[1] as num).toInt(), (h[2] as num).toInt()];
    }
    for (final row in recap['rooms'] as List) {
      final r = RecapRoom.fromRow((row as List).cast<Object?>());
      _rooms['${r.day}|${r.roomKey}|${r.memberId}'] = r;
    }
    for (final row in recap['backfill'] as List) {
      final f = row as List;
      _backfill.add((f[0] as String, (f[1] as num).toInt()));
    }
  }
}

class _Playlist {
  _Playlist(this.id, this.name, this.createdAt, this.updatedAt);

  final int id;
  String name;
  final int createdAt;
  int updatedAt;
  int? folderId;
  final items = <String>[];
}

class _Folder {
  _Folder(this.id, this.name, this.updatedAt);

  final int id;
  String name;
  int updatedAt;
}

class _ListenDay {
  int plays = 0;
  int ms = 0;
  int roomMs = 0;
  int? firstAt;
}

class _Blocked {
  _Blocked(this.kind, this.key, this.label, this.at);

  final String kind;
  final String key;
  final String label;
  final int at;
}

class _Cached {
  _Cached(this.tracks, this.fetchedAt);

  final List<TrackRef> tracks;
  final int fetchedAt;
}
