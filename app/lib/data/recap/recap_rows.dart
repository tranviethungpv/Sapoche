import '../models.dart';

/// One day of listening to one song: [plays] counted listens, [ms] of playing in all, [roomMs] of that in a room, and when
/// the first listen of the day counted ([firstAt], ms since the epoch). [day] is `YYYY-MM-DD` on the clock of the person.
class RecapDay {
  const RecapDay({required this.day, required this.videoId, required this.plays, required this.ms, required this.roomMs, this.firstAt});

  final String day;
  final String videoId;
  final int plays;
  final int ms;
  final int roomMs;
  final int? firstAt;

  factory RecapDay.fromRow(List<Object?> r) =>
      RecapDay(day: r[0] as String, videoId: r[1] as String, plays: _int(r[2]), ms: _int(r[3]), roomMs: _int(r[4]), firstAt: r[5] == null ? null : _int(r[5]));
}

/// [ms] of playing in [hour] (0 to 23) of [day].
class RecapHour {
  const RecapHour({required this.day, required this.hour, required this.ms});

  final String day;
  final int hour;
  final int ms;

  factory RecapHour.fromRow(List<Object?> r) => RecapHour(day: r[0] as String, hour: _int(r[1]), ms: _int(r[2]));
}

/// Time spent in a room with one member on one day, and the songs that member added. [roomKey] is a hash, never the room's id.
///
/// Three kinds of row share the shape: the row of a member ([memberId] is their public id, [ms] the time they were there
/// while this device played with them, [added] how many songs of theirs played here), the row of this person ([meId], only
/// [added]: the songs they put on the queue that played), and the row of the room itself ([roomId], whose [name] is the name of
/// the room when it was heard and whose [ms] is the time spent there with somebody else).
class RecapRoom {
  const RecapRoom({required this.day, required this.roomKey, required this.memberId, required this.name, required this.ms, required this.added});

  /// The [memberId] of the row about this person themself: ids of members are 16 hexadecimal digits, so it cannot be one.
  static const meId = 'me';

  /// The [memberId] of the row about the room itself.
  static const roomId = '';

  final String day;
  final String roomKey;
  final String memberId;
  final String name;
  final int ms;
  final int added;

  factory RecapRoom.fromRow(List<Object?> r) =>
      RecapRoom(day: r[0] as String, roomKey: r[1] as String, memberId: r[2] as String, name: r[3] as String, ms: _int(r[4]), added: _int(r[5]));
}

/// A listen from before the time was counted as it played: all that is known is which song and when.
class RecapBackfill {
  const RecapBackfill({required this.videoId, required this.playedAt});

  final String videoId;
  final int playedAt;

  factory RecapBackfill.fromRow(List<Object?> r) => RecapBackfill(videoId: r[0] as String, playedAt: _int(r[1]));
}

/// What the listening statistics hold for a stretch of time, as the native side keeps it (see `LibraryStore`): rows to be
/// worked on, not figures. [exactSince] is from when the time is counted as it plays, ms since the epoch; [recording] is the
/// switch "Record listening statistics". [devices] is how many devices the rows come from: one unless the statistics of other
/// devices were put with them (see `RecapDoc.rows`).
class RecapRows {
  const RecapRows({
    this.days = const [],
    this.hours = const [],
    this.rooms = const [],
    this.backfill = const [],
    this.tracks = const {},
    this.exactSince = 0,
    this.recording = true,
    this.devices = 1,
  });

  final List<RecapDay> days;
  final List<RecapHour> hours;
  final List<RecapRoom> rooms;
  final List<RecapBackfill> backfill;

  /// The songs the rows are about, by id.
  final Map<String, Track> tracks;
  final int exactSince;
  final bool recording;
  final int devices;

  factory RecapRows.fromMap(Map<Object?, Object?> m) {
    List<List<Object?>> rows(String key) => [for (final r in (m[key] as List<Object?>? ?? const [])) (r as List<Object?>)];
    final tracks = <String, Track>{
      for (final r in rows('tracks'))
        r[0] as String: Track(videoId: r[0] as String, title: r[1] as String, artist: r[2] as String, thumb: r[3] as String?, durMs: _int(r[4]), year: r[5] as String?),
    };
    return RecapRows(
      days: [for (final r in rows('days')) RecapDay.fromRow(r)],
      hours: [for (final r in rows('hours')) RecapHour.fromRow(r)],
      rooms: [for (final r in rows('rooms')) RecapRoom.fromRow(r)],
      backfill: [for (final r in rows('backfill')) RecapBackfill.fromRow(r)],
      tracks: tracks,
      exactSince: _int(m['exactSince']),
      recording: m['recording'] != false,
    );
  }
}

int _int(Object? v) => (v as num?)?.toInt() ?? 0;
