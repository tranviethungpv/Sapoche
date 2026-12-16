/// One stretch of listening in which autoplay chose the songs, told when it ends: how many songs were heard and skipped,
/// how long it lasted, and why it ended. It is the number that says whether autoplay keeps people listening (G13), and it
/// carries no song, name or search: only counts. The cases of AutoplayRunTest.kt.
///
/// A run starts with the first song autoplay put on the queue that plays. It ends when the person picks a song themselves
/// ([choice]), pauses or stops for longer than [idleMs] ([pause]), the player is let go of ([stop]), or the person is in a
/// room ([room]). It keeps no clock: the caller passes the time in, so it works the same for a test and a browser.
class AutoplayRun {
  /// [ended] is called once when a run ends: songs heard, songs skipped, whole minutes, and why.
  AutoplayRun(this.ended);

  static const choice = 'choice';
  static const pause = 'pause';
  static const stop = 'stop';
  static const room = 'room';

  /// This long without sound and the person has gone away from the music.
  static const idleMs = 30 * 60000;

  final void Function(int heard, int skipped, int minutes, String by) ended;
  int? _startedAt;
  var _heard = 0;
  var _skipped = 0;
  int? _pausedAt;

  /// A song started to play. [fromAutoplay] says whether autoplay chose it, [inRoom] whether it is the room's.
  void began({required bool fromAutoplay, required bool inRoom, required int now}) {
    playing(true, now);
    if (inRoom) {
      _end(now, room);
    } else if (!fromAutoplay) {
      _end(now, choice);
    } else if (_startedAt == null) {
      _startedAt = now;
      _heard = 0;
      _skipped = 0;
    }
  }

  /// A song of the run counted as heard.
  void heard() {
    if (_startedAt != null) _heard++;
  }

  /// A song of the run was left after a few seconds.
  void skipped() {
    if (_startedAt != null) _skipped++;
  }

  /// The sound started or stopped. A pause longer than [idleMs] ends the run, at the time it began.
  void playing(bool playing, int now) {
    if (_startedAt == null) return;
    final since = _pausedAt;
    if (playing) {
      _pausedAt = null;
      if (since != null && now - since > idleMs) _end(since, pause);
    } else if (since == null) {
      _pausedAt = now;
    }
  }

  /// The player is let go of: whatever ran is over.
  void end(int now) {
    final since = _pausedAt;
    if (since != null && now - since > idleMs) {
      _end(since, pause);
    } else {
      _end(now, stop);
    }
  }

  void _end(int at, String by) {
    final start = _startedAt;
    if (start == null) return;
    _startedAt = null;
    _pausedAt = null;
    ended(_heard, _skipped, (at - start).clamp(0, 1 << 62) ~/ 60000, by);
  }
}
