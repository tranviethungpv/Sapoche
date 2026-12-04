/// Adds up the time a song is really playing, for the listening statistics (Recap): playing, not buffering, not paused. It is
/// told when the player starts or stops and hands over each stretch of playing as it ends, and for one that goes on, once a
/// minute, so that a closed tab loses a minute at most. How long the song is, whether it counted as heard and where it came
/// from are not its business.
///
/// Like `ListenTracker` it keeps no timer: the caller passes the monotonic time in and asks [msUntilCheckpoint] when to call
/// [checkpoint]. [wall] only says when a stretch ended, to place it in a day and an hour. Dart counterpart of `PlayClock.kt`
/// and `PlayClock.swift`; the three read the same cases (`native/sync/src/test/resources/recap_vectors.json`).
class PlayClock {
  PlayClock({required this.wall, this.room, this.log, required this.commit});

  /// The time of the clock on the wall, in ms since the epoch.
  final int Function() wall;

  /// Whether this device is in a room right now; asked when a stretch starts.
  final bool Function()? room;
  final void Function(String message)? log;

  /// A stretch of [ms] of the song with [id] that ended at [endAt] (wall clock).
  final void Function(String id, int endAt, int ms, bool room) commit;

  static const checkpointMs = 60000;
  static const maxStretchMs = 15 * 60000;

  String? _id;
  int? _since;
  bool _inRoom = false;

  /// A different song is now loaded, or with a null [songId] nothing is: what played of the one before is handed over.
  void begin(String? songId, int now) {
    _close(now);
    _id = songId;
  }

  void setPlaying(bool playing, int now) {
    if (_id == null) return;
    if (playing && _since == null) {
      _since = now;
      _inRoom = room?.call() ?? false;
    } else if (!playing) {
      _close(now);
    }
  }

  /// How long until [checkpoint] is due, or null while nothing plays.
  int? msUntilCheckpoint(int now) {
    final start = _since;
    if (start == null) return null;
    final left = checkpointMs - (now - start);
    return left < 0 ? 0 : left;
  }

  /// Hands over what played so far, and goes on from here.
  void checkpoint(int now) {
    if (_since == null) return;
    _close(now);
    setPlaying(true, now);
  }

  void _close(int now) {
    final start = _since;
    if (start == null) return;
    _since = null;
    final song = _id;
    if (song == null) return;
    final ms = now - start;
    if (ms <= 0) return;
    // A stretch this long means the clock stood still or jumped (a frozen tab, a sleep), not that the song played
    if (ms > maxStretchMs) {
      log?.call('play clock jumped ${ms}ms, ignored');
      return;
    }
    commit(song, wall(), ms, _inRoom);
  }
}

/// Which day and hour, by the clock on the wall of the person, a stretch of listening belongs to.
abstract final class RecapDays {
  static const _hour = 3600000;
  static const _day = 86400000;

  /// The day of the moment [at] where the offset from UTC at that moment is [offsetMs].
  static String dayOf(int at, int offsetMs) => _civil(_floorDiv(at + offsetMs, _day));

  /// The offset from UTC of the time zone of the browser at the moment [at].
  static int offsetAt(int at) => DateTime.fromMillisecondsSinceEpoch(at).timeZoneOffset.inMilliseconds;

  /// The stretch of [ms] that ended at [endAt] cut at every full hour of the local clock. [offsetOf] gives the offset from UTC
  /// at a moment; it is asked once, at the start, since a stretch is a few minutes long. Each slice is `(day, hour, ms)`.
  static List<(String, int, int)> slices(int endAt, int ms, int Function(int) offsetOf) {
    if (ms <= 0) return const [];
    final start = endAt - ms;
    var local = start + offsetOf(start);
    var left = ms;
    final out = <(String, int, int)>[];
    while (left > 0) {
      final toHour = _hour - local % _hour;
      final take = left < toHour ? left : toHour;
      out.add((_civil(_floorDiv(local, _day)), (local % _day) ~/ _hour, take));
      local += take;
      left -= take;
    }
    return out;
  }

  // Dart's % is never negative for a positive divisor, which is the floor modulo the others compute
  static int _floorDiv(int a, int b) => (a - a % b) ~/ b;

  /// `YYYY-MM-DD` of the day [days] days after 1970-01-01 (the proleptic Gregorian calendar).
  static String _civil(int days) {
    final z = days + 719468;
    final era = _floorDiv(z, 146097);
    final doe = z - era * 146097;
    final yoe = (doe - doe ~/ 1460 + doe ~/ 36524 - doe ~/ 146096) ~/ 365;
    final doy = doe - (365 * yoe + yoe ~/ 4 - yoe ~/ 100);
    final mp = (5 * doy + 2) ~/ 153;
    final d = doy - (153 * mp + 2) ~/ 5 + 1;
    final m = mp < 10 ? mp + 3 : mp - 9;
    final y = yoe + era * 400 + (m <= 2 ? 1 : 0);
    // Past the year 9999 or before 0 the text would not sort as dates do: stop there (see PlayClock.kt)
    if (y > 9999) return '9999-12-31';
    if (y < 0) return '0000-01-01';
    return '${y.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
  }
}
