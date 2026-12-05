import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/app_settings.dart';
import 'package:sapoche/data/log_line.dart';
import 'package:sapoche/data/models.dart' show Track;
import 'package:sapoche/data/recap/recap_report.dart' show RecapRange, RecapSong;
import 'package:sapoche/data/recap/recap_story.dart';
import 'package:sapoche/data/recap/story_controller.dart';
import 'package:sapoche/data/recap/story_music.dart';

import 'recap_story_fixture.dart';

/// A device that plays a stretch of a song, as far as the story can tell.
class _Port implements StoryMusicPort {
  @override
  bool supported = true;
  @override
  bool safe = true;
  final changed = ChangeNotifier();
  final played = <({String videoId, int startMs})>[];
  int stops = 0;
  bool refuse = false;
  bool throwOnPlay = false;
  bool throwOnStop = false;

  @override
  Listenable get changes => changed;

  @override
  Future<bool> play(String videoId, int startMs) async {
    if (throwOnPlay) throw StateError('no player');
    if (refuse) return false;
    played.add((videoId: videoId, startMs: startMs));
    return true;
  }

  @override
  Future<void> stop() async {
    if (throwOnStop) throw StateError('no player');
    stops++;
  }

  /// Something changed in what may play.
  void tell() => changed.notifyListeners();
}

late AppSettings _settings;
late RecapStoryController _story;
late _Port _port;
StoryMusic? _music;
var _clock = DateTime(2026, 12, 5, 10);

Future<void> _open({int index = 0, bool wanted = true, Map<String, Object> prefs = const {}}) async {
  SharedPreferences.setMockInitialValues(prefs);
  _settings = await AppSettings.load();
  _story = RecapStoryController(RecapStory.build(storyReport()), index: index);
  _port = _Port();
  _clock = DateTime(2026, 12, 5, 10);
  _music = StoryMusic(story: _story, port: _port, settings: _settings, now: () => _clock);
  if (wanted) _music!.setWanted(true);
  await Future<void>.delayed(Duration.zero);
}

final _cards = RecapStory.build(storyReport());

/// Where in the story a kind of card is.
int _at<T extends StoryCard>() => _cards.indexWhere((c) => c is T);

/// Goes to the card [index], card by card, as a thumb does.
Future<void> _goTo(int index) async {
  while (_story.index < index) {
    _story.next();
  }
  while (_story.index > index) {
    _story.previous();
  }
  await Future<void>.delayed(Duration.zero);
}

void main() {
  tearDown(() {
    _music?.dispose();
    _music = null;
    _story.dispose();
  });

  group('which song goes with a card', () {
    final cards = _cards;
    setUp(() => _story = RecapStoryController(cards));

    test('the cards that show a song have it, the first song before the best one', () {
      final first = cards.indexWhere((c) => c is StoryFirstSong);
      final top = cards.indexWhere((c) => c is StoryTopSong);
      expect(StoryMusic.songFor(cards, first), (cards[first] as StoryFirstSong).song.track);
      expect(StoryMusic.songFor(cards, top), (cards[top] as StoryTopSong).song.track);
    });

    test('the card before any song has none, and a card with none goes on with the last song shown', () {
      expect(StoryMusic.songFor(cards, 0), isNull);
      final top = cards.indexWhere((c) => c is StoryTopSong);
      final topFive = cards.indexWhere((c) => c is StoryTopSongs);
      expect(StoryMusic.songFor(cards, topFive), StoryMusic.songFor(cards, top));
      expect(StoryMusic.songFor(cards, cards.length - 1), StoryMusic.songFor(cards, top));
    });

    test('a question is asked in silence, and the song comes back after it', () {
      for (var i = 0; i < cards.length; i++) {
        if (cards[i] is StoryQuestion) expect(StoryMusic.songFor(cards, i), isNull, reason: 'card $i');
      }
      final minutes = cards.indexWhere((c) => c is StoryGuessMinutes);
      expect(StoryMusic.songFor(cards, minutes + 1), isNotNull);
    });

    test('the stretch begins a good way in, with half a minute left at least', () {
      expect(StoryMusic.startFor(200000), 80000);
      expect(StoryMusic.startFor(60000), 24000);
      expect(StoryMusic.startFor(50000), 15000);
      expect(StoryMusic.startFor(40000), 0);
      expect(StoryMusic.startFor(20000), 0);
      expect(StoryMusic.startFor(0), 45000);
      expect(StoryMusic.startFor(-1), 45000);
      for (final dur in [41000, 55000, 90000, 180000, 600000, 7200000]) {
        final start = StoryMusic.startFor(dur);
        expect(start, inInclusiveRange(0, dur - 25000), reason: '$dur: at least 25 s of song after the start');
      }
    });
  });

  group('the music of a story', () {
    test('it is silent on the cards before a song and plays the song when its card comes', () async {
      await _open();
      expect(_port.played, isEmpty);
      await _goTo(_at<StoryFirstSong>());
      final song = (_story.card as StoryFirstSong).song.track;
      expect(_port.played.single.videoId, song.videoId);
      expect(_port.played.single.startMs, StoryMusic.startFor(song.durMs));
      expect(_music!.playing, isTrue);
    });

    test('it opens on a card that has a song and plays it at once', () async {
      await _open(index: 1);
      expect(_port.played, hasLength(1));
    });

    test('it is not asked twice for the song it is on, when the card goes on with it', () async {
      await _open(index: _at<StoryTopSong>());
      expect(_port.played, hasLength(1));
      _story.next();
      await Future<void>.delayed(Duration.zero);
      expect(_port.played, hasLength(1), reason: 'the top five go on with the best song');
      expect(_port.stops, 0);
    });

    test('the same song on two cards goes on, and another song is played when its card comes', () async {
      final one = (_cards[_at<StoryFirstSong>()] as StoryFirstSong).song;
      final other = RecapSong(
        track: const Track(videoId: 'other-song', title: 'Other', artist: 'A', durMs: 100000),
        plays: 1, ms: 1, days: 1, firstDay: one.firstDay,
      );
      SharedPreferences.setMockInitialValues({});
      _settings = await AppSettings.load();
      _clock = DateTime(2026, 12, 5, 10);
      _port = _Port();
      _story = RecapStoryController([StoryFirstSong(one), StoryTopSong(one), StoryTopSong(other)]);
      _music = StoryMusic(story: _story, port: _port, settings: _settings, now: () => _clock)..setWanted(true);
      expect(_port.played.single.videoId, one.track.videoId);
      _story.next();
      await Future<void>.delayed(Duration.zero);
      expect(_port.played, hasLength(1), reason: 'the same song is not started again');
      expect(_port.stops, 0);
      _story.next();
      await Future<void>.delayed(Duration.zero);
      expect(_port.played.last, (videoId: 'other-song', startMs: 40000));
    });

    test('a question is silent and the song goes on after it', () async {
      await _open(index: _at<StoryFirstSong>());
      _story.next();
      await Future<void>.delayed(Duration.zero);
      expect(_story.card, isA<StoryGuessSong>());
      expect(_port.stops, 1);
      expect(_music!.playing, isFalse);
      _story.next();
      await Future<void>.delayed(Duration.zero);
      expect(_port.played, hasLength(2), reason: 'the best song, its card');
    });

    test('a stretch that has run its half minute is played again on the next card', () async {
      await _open(index: _at<StoryTopSong>());
      expect(_port.played, hasLength(1));
      _clock = _clock.add(const Duration(seconds: 10));
      _story.next();
      await Future<void>.delayed(Duration.zero);
      expect(_port.played, hasLength(1));
      _clock = _clock.add(const Duration(seconds: 20));
      _story.next();
      await Future<void>.delayed(Duration.zero);
      expect(_port.played, hasLength(2));
      expect(_port.played.last.videoId, _port.played.first.videoId);
    });

    test('it waits for the screen to want it, and stops when the screen does not', () async {
      await _open(index: _at<StoryTopSong>(), wanted: false);
      expect(_port.played, isEmpty);
      _music!.setWanted(true);
      expect(_port.played, hasLength(1));
      _music!.setWanted(false);
      await Future<void>.delayed(Duration.zero);
      expect(_port.stops, 1);
      expect(_music!.playing, isFalse);
      _music!.setWanted(true);
      expect(_port.played, hasLength(2), reason: 'back in the foreground it begins again');
    });

    test('it does not play when the person turned it off, and the choice is kept', () async {
      await _open(index: _at<StoryTopSong>(), prefs: {'storyMusic': false});
      expect(_music!.enabled, isFalse);
      expect(_port.played, isEmpty);
      _music!.setEnabled(true);
      expect(_port.played, hasLength(1));
      expect(_settings.storyMusic, isTrue);
      _music!.setEnabled(false);
      await Future<void>.delayed(Duration.zero);
      expect(_port.stops, 1);
      expect((await AppSettings.load()).storyMusic, isFalse);
    });

    test('it is on until the person says otherwise', () async {
      await _open();
      expect(_music!.enabled, isTrue);
    });

    test('it does not start while a room or the music of the person is in the way, and says there is none to offer', () async {
      await _open(index: _at<StoryTopSong>(), wanted: false);
      _port.safe = false;
      var told = 0;
      _music!.addListener(() => told++);
      _music!.setWanted(true);
      expect(_port.played, isEmpty);
      expect(_music!.available, isFalse);
      expect(told, 1, reason: 'the button hides');
    });

    test('it stops the moment the music of the person starts, and comes back when the story moves on once it has stopped', () async {
      await _open(index: _at<StoryTopSong>());
      expect(_music!.playing, isTrue);
      _port.safe = false;
      _port.tell();
      await Future<void>.delayed(Duration.zero);
      expect(_port.stops, 1);
      expect(_music!.playing, isFalse);
      expect(_music!.available, isFalse);
      _port.safe = true;
      _port.tell();
      expect(_port.played, hasLength(2), reason: 'it is quiet again, so the song of the card comes');
    });

    test('a device that cannot play a stretch has no music and no button', () async {
      await _open(wanted: false);
      _port.supported = false;
      _music!.setWanted(true);
      await _goTo(_at<StoryTopSong>());
      expect(_port.played, isEmpty);
      expect(_music!.available, isFalse);
    });

    test('a refusal is not asked again on the same card, and the next card asks anew', () async {
      await _open(index: _at<StoryFirstSong>(), wanted: false);
      _port.refuse = true;
      _music!.setWanted(true);
      await Future<void>.delayed(Duration.zero);
      expect(_music!.playing, isFalse);
      _port.tell();
      _story.next();
      await Future<void>.delayed(Duration.zero);
      _port.refuse = false;
      _story.next();
      await Future<void>.delayed(Duration.zero);
      expect(_port.played, hasLength(1));
    });

    test('a player that fails is silence, not a crash, on starting and on stopping', () async {
      await _open(index: _at<StoryFirstSong>(), wanted: false);
      _port.throwOnPlay = true;
      _port.throwOnStop = true;
      _music!.setWanted(true);
      await Future<void>.delayed(Duration.zero);
      expect(_music!.playing, isFalse);
      _port.throwOnPlay = false;
      await _goTo(_at<StoryTopSong>());
      expect(_music!.playing, isTrue);
      _music!.setWanted(false);
      await Future<void>.delayed(Duration.zero);
      expect(_music!.playing, isFalse);
    });

    test('going back to a card plays its song again', () async {
      await _open(index: _at<StoryTopSong>());
      final top = _port.played.single.videoId;
      _story.previous();
      await Future<void>.delayed(Duration.zero);
      expect(_story.card, isA<StoryGuessSong>());
      expect(_port.stops, 1);
      _story.next();
      await Future<void>.delayed(Duration.zero);
      expect(_port.played.last.videoId, top);
    });

    test('closing the story stops the music and nothing is started after', () async {
      await _open(index: _at<StoryTopSong>());
      _music!.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(_port.stops, 1);
      _story.next();
      _port.tell();
      await Future<void>.delayed(Duration.zero);
      expect(_port.played, hasLength(1));
      expect(_music!.dispose, returnsNormally);
    });

    test('a story with no song at all is silent', () async {
      SharedPreferences.setMockInitialValues({});
      _settings = await AppSettings.load();
      _port = _Port();
      _story = RecapStoryController([const StoryIntro(range: RecapRange.all(), year: null), const StoryEnd(0)]);
      _music = StoryMusic(story: _story, port: _port, settings: _settings)..setWanted(true);
      _story.next();
      await Future<void>.delayed(Duration.zero);
      expect(_port.played, isEmpty);
    });
  });

  group('the log of the music', () {
    test('says where it began and why it stopped, and nothing of the songs', () async {
      final lines = <String>[];
      AppLog.attach((line, {String tag = '', LogLevel? level}) async => lines.add('${level?.name ?? ''} $tag $line'));
      await _open(index: _at<StoryTopSong>());
      _port.safe = false;
      _port.tell();
      _music!.setEnabled(false);
      expect(lines.where((l) => l.contains('story music started')), hasLength(1));
      expect(lines.where((l) => l.contains('story music stopped: unsafe')), hasLength(1));
      expect(lines.where((l) => l.contains('story music off by the person')), hasLength(1));
      final names = [for (final c in _story.cards.whereType<StoryTopSong>()) c.song.track.title, for (final c in _story.cards.whereType<StoryFirstSong>()) c.song.track.title];
      for (final line in lines) {
        for (final name in names) {
          expect(line, isNot(contains(name)));
        }
        expect(line, isNot(contains('v0000')));
      }
    });

    test('a refusal and a failure are warnings with their reason', () async {
      final lines = <String>[];
      AppLog.attach((line, {String tag = '', LogLevel? level}) async => lines.add('${level?.name ?? ''} $tag $line'));
      await _open(index: _at<StoryFirstSong>(), wanted: false);
      _port.refuse = true;
      _music!.setWanted(true);
      await Future<void>.delayed(Duration.zero);
      expect(lines.any((l) => l.contains('story music refused')), isTrue);
      _port.refuse = false;
      _port.throwOnPlay = true;
      _story.next();
      _story.next();
      await Future<void>.delayed(Duration.zero);
      expect(lines.any((l) => l.contains('story music could not start: StateError')), isTrue);
    });
  });
}
