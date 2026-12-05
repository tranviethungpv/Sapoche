import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../app_log.dart';
import '../app_settings.dart';
import '../models.dart';
import '../room_controller.dart';
import 'recap_story.dart';
import 'story_controller.dart';

/// What the music of the Story needs of the device: a player of its own for a stretch of a song, and the word on whether
/// the person's own music is in the way.
abstract interface class StoryMusicPort {
  /// Whether the device can play a stretch at all.
  bool get supported;

  /// Nothing else is in the way: the person is not in a room and none of their own music plays.
  bool get safe;

  /// Tells when [safe] may have changed.
  Listenable get changes;

  /// Starts [videoId] at [startMs]; whether it did.
  Future<bool> play(String videoId, int startMs);

  Future<void> stop();
}

/// The device of the app: the second player of the native side, steered through the room controller.
class RoomStoryMusicPort implements StoryMusicPort {
  RoomStoryMusicPort(this.room);

  final RoomController room;

  @override
  bool get supported => room.previewSupported;

  @override
  bool get safe => !room.snapshot.inRoom && !room.isPlaying;

  @override
  Listenable get changes => room;

  @override
  Future<bool> play(String videoId, int startMs) =>
      room.previewPlay(videoId, startMs);

  @override
  Future<void> stop() => room.previewStop();
}

/// The music of the Story: a stretch of the song of the card on show, from the middle of the song, while the person is not in a
/// room and nothing of their own plays. Songs on the cards and nothing else: the queue, the history and the room are not touched.
///
/// The song of a card is the one it shows; a card with none goes on with the last one shown (the top five go on with the best
/// song). A question is asked in silence, so that no song gives the answer away. The music stops with the Story, with the
/// screen going to the background, with the clock stopped by the person, with a screen reader (which has the speech) and the
/// moment the person's own music starts or a room is joined.
class StoryMusic extends ChangeNotifier {
  StoryMusic({
    required this.story,
    required this.port,
    required this.settings,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    _availableShown = available;
    story.addListener(_apply);
    port.changes.addListener(_apply);
  }

  final RecapStoryController story;
  final StoryMusicPort port;
  final AppSettings settings;
  final DateTime Function() _now;

  /// A stretch is played again after this long on the same song (a native stretch ends by itself after half a minute).
  static const refreshAfter = Duration(seconds: 24);

  /// The screen has not said yet that it wants the music: it does when it is up and nothing keeps it quiet.
  bool _wanted = false;
  bool _disposed = false;
  bool _availableShown = false;
  String? _song;
  DateTime? _since;
  int _generation = 0;

  /// The card a refusal came on: it is not asked again on the same card.
  int? _refusedAt;

  /// Whether the Story has music to offer on this device now: it can play, and nothing is in the way. The button of the
  /// Story shows then.
  bool get available => port.supported && port.safe;

  /// The person turned the music of the Story on (the choice is kept).
  bool get enabled => settings.storyMusic;

  /// A stretch is playing (or was asked for and is on its way).
  bool get playing => _song != null;

  /// Turns the music on or off, and keeps the choice.
  void setEnabled(bool on) {
    if (settings.storyMusic == on) return;
    settings.storyMusic = on;
    AppLog.k('recap', 'story music ${on ? 'on' : 'off'} by the person');
    _apply();
    _notify();
  }

  /// Whether the music is wanted just now by the screen: it is not while the Story is in the background, stopped by the person,
  /// or read by a screen reader.
  void setWanted(bool wanted) {
    if (_wanted == wanted) return;
    _wanted = wanted;
    _apply();
  }

  /// The song a card shows, or null for a card that has none.
  static Track? songOf(StoryCard card) => switch (card) {
    StoryFirstSong(:final song) => song.track,
    StoryTopSong(:final song) => song.track,
    _ => null,
  };

  /// The song that goes with the card at [index]: its own, or the last one shown before it; none for a question.
  static Track? songFor(List<StoryCard> cards, int index) {
    if (cards[index] is StoryQuestion) return null;
    for (var i = index; i >= 0; i--) {
      final song = songOf(cards[i]);
      if (song != null) return song;
    }
    return null;
  }

  /// Where in a song of [durMs] the stretch begins: a good way in, with half a minute left at least. Unknown length: 45 s.
  static int startFor(int durMs) {
    if (durMs <= 0) return 45000;
    if (durMs <= 40000) return 0;
    return min((durMs * 0.4).round(), durMs - 35000);
  }

  void _apply() {
    if (_disposed) return;
    _decide();
    // The button of the Story shows when there is music to turn off: it is told when that changes
    if (available != _availableShown) {
      _availableShown = available;
      _notify();
    }
  }

  void _decide() {
    final song = _enabledNow ? songFor(story.cards, story.index) : null;
    if (song == null) {
      _halt(!_enabledNow ? _whyNot : 'card');
      return;
    }
    if (!port.safe) {
      _halt('unsafe');
      return;
    }
    if (_refusedAt == story.index) return;
    final age = _since == null ? null : _now().difference(_since!);
    if (_song == song.videoId && age != null && age < refreshAfter) return;
    unawaited(_start(song));
  }

  bool get _enabledNow => settings.storyMusic && _wanted && port.supported;

  /// Why the music is not wanted just now, for the log.
  String get _whyNot => !port.supported ? 'unsupported' : !settings.storyMusic ? 'muted' : 'screen';

  Future<void> _start(Track song) async {
    final generation = ++_generation;
    final first = _song == null;
    _song = song.videoId;
    _since = _now();
    if (first) {
      AppLog.k('recap', 'story music started at card ${story.index + 1}/${story.cards.length}');
    }
    bool started;
    try {
      started = await port.play(song.videoId, startFor(song.durMs));
    } on Object catch (e) {
      AppLog.w('recap', 'story music could not start: ${e.runtimeType}');
      started = false;
    }
    if (_disposed || generation != _generation) return;
    if (!started) {
      AppLog.w(
        'recap',
        'story music refused: other sound is playing or the device cannot',
      );
      _song = null;
      _since = null;
      _refusedAt = story.index;
      _notify();
    }
  }

  void _halt(String reason) {
    if (_song == null) return;
    _generation++;
    _song = null;
    _since = null;
    AppLog.k('recap', 'story music stopped: $reason');
    unawaited(_stop());
  }

  Future<void> _stop() async {
    try {
      await port.stop();
    } on Object catch (e) {
      AppLog.w('recap', 'story music could not stop: ${e.runtimeType}');
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    story.removeListener(_apply);
    port.changes.removeListener(_apply);
    _halt('closed');
    _disposed = true;
    super.dispose();
  }
}
