import 'wire.dart';
import 'taste.dart';

/// What autoplay remembers of this listening session, in memory only and for [ttlMs] (G5): songs of autoplay the person took
/// off the queue or left do not come back, the artist of a song they left rests for a few batches, and a song of autoplay
/// they liked is a seed of the next batch. A song whose radio had nothing left is not asked again. Nothing is written to
/// the library: what lasts is [Taste]'s business.
/// Dart counterpart of `SessionMemory.kt`. It keeps no clock: the caller passes the time in.
class SessionMemory {
  SessionMemory({this.ttlMs = sessionMs});

  /// How long a session is remembered: as long as the songs heard count for autoplay's own seeds.
  static const sessionMs = 6 * 60 * 60 * 1000;

  /// The batches an artist rests for after a song of theirs was left.
  static const restBatches = 2;

  /// The songs liked that seed a batch: a few, the latest.
  static const maxLiked = 2;

  final int ttlMs;
  final _songs = <({String id, String key, int at})>[];
  final _artists = <String, int>{};
  final _liked = <({String id, int at})>[];
  final _dry = <String, int>{};

  /// A song of autoplay was taken off the queue or left. [rests] its artist for the next [restBatches] batches.
  void left(TrackRef track, int now, {required bool rests}) {
    _songs.add((id: track.videoId, key: Suggestions.songKey(track), at: now));
    final artist = Taste.artistKey(track.artist);
    if (rests && artist.isNotEmpty) _artists[artist] = restBatches;
  }

  /// A song of autoplay was liked: the next batch looks for songs like it.
  void liked(TrackRef track, int now) {
    _liked.removeWhere((e) => e.id == track.videoId);
    _liked.add((id: track.videoId, at: now));
    while (_liked.length > maxLiked) {
      _liked.removeAt(0);
    }
  }

  /// The ids of the songs that stay out, and their keys (other versions of them).
  ({Set<String> ids, Set<String> keys}) songsOut(int now) {
    _songs.removeWhere((e) => now - e.at > ttlMs);
    return (ids: {for (final e in _songs) e.id}, keys: {for (final e in _songs) e.key});
  }

  /// The artists resting now, except [except] (the song the person chose, or what the context is about).
  Set<String> resting(Set<String> except) => {
    for (final a in _artists.keys)
      if (!except.contains(a)) a,
  };

  /// The songs liked in this session, the latest first, that seed the next batch.
  List<String> likedSeeds(int now) {
    _liked.removeWhere((e) => now - e.at > ttlMs);
    return [for (final e in _liked.reversed) e.id];
  }

  /// The radio of the song [id] had nothing left to give.
  void ranDry(String id, int now) => _dry[id] = now;

  /// The songs whose radio had nothing left in this session.
  Set<String> drySeeds(int now) {
    _dry.removeWhere((_, at) => now - at > ttlMs);
    return _dry.keys.toSet();
  }

  /// A batch was made: the artists that rested through it come closer to the end of their rest.
  void batchDone() {
    for (final a in _artists.keys.toList()) {
      final left = _artists[a]!;
      if (left <= 1) {
        _artists.remove(a);
      } else {
        _artists[a] = left - 1;
      }
    }
  }

  /// Whether there is anything to say about it.
  bool isEmpty(int now) => songsOut(now).ids.isEmpty && _artists.isEmpty && likedSeeds(now).isEmpty;
}
