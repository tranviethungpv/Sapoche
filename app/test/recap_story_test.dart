import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/log_line.dart';
import 'package:sapoche/data/recap/recap_info.dart';
import 'package:sapoche/data/recap/recap_report.dart';
import 'package:sapoche/data/recap/recap_rows.dart';
import 'package:sapoche/data/recap/recap_story.dart';
import 'package:sapoche/data/recap/story_controller.dart';

import 'recap_story_fixture.dart';

T _one<T extends StoryCard>(List<StoryCard> cards) => cards.whereType<T>().single;

void main() {
  group('the cards of a story', () {
    test('a year with everything in it is told in this order', () {
      final cards = RecapStory.build(storyReport());
      expect(cards.map((c) => c.runtimeType.toString()).toList(), [
        'StoryIntro',
        'StoryFirstSong',
        'StoryGuessSong',
        'StoryTopSong',
        'StoryTopSongs',
        'StoryTopArtist',
        'StoryTopArtists',
        'StoryGuessMinutes',
        'StoryMinutes',
        'StoryMonths',
        'StoryHours',
        'StoryHabits',
        'StoryDiscovery',
        'StoryGuessAge',
        'StoryAge',
        'StoryBadges',
        'StoryPersonality',
        'StorySummary',
        'StoryEnd',
      ]);
    });

    test('the albums come after the artists when they are known, and are not there when they are not', () {
      RecapAlbum album(int i) => RecapAlbum(key: 'MPRE$i', name: 'Album $i', artist: 'Hana', ms: (10 - i) * 600000, plays: 10, songs: 3);
      final known = RecapExtras(albums: [for (var i = 0; i < 6; i++) album(i)], albumCoverage: 0.8);
      final cards = RecapStory.build(storyReport(), extras: known);
      final at = cards.indexWhere((c) => c is StoryTopAlbums);
      expect(at, greaterThan(0));
      expect(cards[at - 1], isA<StoryTopArtists>());
      expect(cards[at + 1], isNot(isA<StoryTopAlbums>()));
      expect((cards[at] as StoryTopAlbums).albums.map((a) => a.key), ['MPRE0', 'MPRE1', 'MPRE2', 'MPRE3', 'MPRE4'], reason: 'five at most');
      // Two albums, or albums known for little of the time, are not a card
      expect(RecapStory.build(storyReport(), extras: RecapExtras(albums: [album(0), album(1)], albumCoverage: 0.9)).whereType<StoryTopAlbums>(), isEmpty);
      expect(RecapStory.build(storyReport(), extras: RecapExtras(albums: [for (var i = 0; i < 4; i++) album(i)], albumCoverage: 0.2)).whereType<StoryTopAlbums>(), isEmpty);
      expect(RecapStory.build(storyReport()).whereType<StoryTopAlbums>(), isEmpty);
    });

    test('the genres and the passport come after the albums, each only when it has enough to say', () {
      RecapGenre genre(String n, int h) => RecapGenre(name: n, ms: h * 3600000, artists: 2);
      RecapCountry country(String c, int h) => RecapCountry(code: c, ms: h * 3600000, artists: 2, top: 'Hana');
      final both = RecapExtras(
        genres: [genre('rock', 5), genre('pop', 4), genre('soul', 3), genre('jazz', 2), genre('folk', 1), genre('punk', 1)],
        genreCoverage: 0.8,
        countries: [for (final c in ['VN', 'US', 'GB', 'FR', 'JP', 'KR', 'DE']) country(c, 1)],
        countryCoverage: 0.8,
      );
      final cards = RecapStory.build(storyReport(), extras: both);
      final at = cards.indexWhere((c) => c is StoryGenres);
      expect(cards[at - 1], isA<StoryTopArtists>(), reason: 'no albums here');
      expect(cards[at + 1], isA<StoryPassport>());
      expect((cards[at] as StoryGenres).genres, hasLength(5));
      expect((cards[at + 1] as StoryPassport).countries, hasLength(6));
      expect((cards[at] as StoryGenres).coverage, 0.8);
      // Two genres, one country, or little of the time known: not told
      final thin = RecapExtras(genres: [genre('rock', 5), genre('pop', 4)], genreCoverage: 0.9, countries: [country('VN', 5)], countryCoverage: 0.9);
      expect(RecapStory.build(storyReport(), extras: thin).whereType<StoryGenres>(), isEmpty);
      expect(RecapStory.build(storyReport(), extras: thin).whereType<StoryPassport>(), isEmpty);
      final little = RecapExtras(genres: both.genres, genreCoverage: 0.3, countries: both.countries, countryCoverage: 0.3);
      expect(RecapStory.build(storyReport(), extras: little).whereType<StoryGenres>(), isEmpty);
      expect(RecapStory.build(storyReport(), extras: little).whereType<StoryPassport>(), isEmpty);
    });

    test('under the bar there is no story: the numbers show on the page and the story stays shut', () {
      expect(RecapStory.build(storyReport(storyRows(songs: 12))), isEmpty);
      expect(RecapStory.build(storyReport(storyRows(), const RecapRange('2030-01-01', '2030-01-31'))), isEmpty);
    });

    test('a card with nothing to say is left out', () {
      final noHours = RecapStory.build(storyReport(storyRows(hours: false)));
      expect(noHours.whereType<StoryHours>(), isEmpty);
      expect(noHours.whereType<StoryMonths>(), isNotEmpty);

      // Two months are not a chart of months
      final twoMonths = RecapStory.build(storyReport(storyRows(months: 2)));
      expect(twoMonths.whereType<StoryMonths>(), isEmpty);

      // Nothing before the range, so nothing in it is new
      final nothingBefore = RecapStory.build(storyReport(storyRows(earlier: false)));
      expect(nothingBefore.whereType<StoryDiscovery>(), isEmpty);
    });

    test('the first card names the year only when the range is the whole year', () {
      expect(_one<StoryIntro>(RecapStory.build(storyReport())).year, 2026);
      final march = RecapStory.build(storyReport(null, RecapRange.month(2026, 3)));
      // March alone is under the bar here, so go by a range that holds 30 songs but is not a calendar year
      expect(march, isEmpty);
      final part = RecapStory.build(storyReport(null, const RecapRange('2026-01-01', '2026-11-30')));
      expect(_one<StoryIntro>(part).year, isNull);
    });

    test('the intro says how the time was counted: from when, when the days before are an estimate', () {
      // Nothing is estimated and the data starts with the range: nothing to say
      final plain = _one<StoryIntro>(RecapStory.build(storyReport()));
      expect((plain.exactSince, plain.dataSince), (null, null));

      // Listens from before the counting began are an estimate, from the day it began
      final since = DateTime.utc(2026, 6, 1).millisecondsSinceEpoch;
      final backfill = [for (var i = 0; i < 10; i++) RecapBackfill(videoId: storyTracks()[i].videoId, playedAt: DateTime.utc(2026, 3, 1 + i).millisecondsSinceEpoch)];
      final estimated = _one<StoryIntro>(RecapStory.build(storyReport(storyRows(backfill: backfill, exactSince: since))));
      expect(estimated.exactSince, '2026-06-01');
      expect(estimated.dataSince, isNull);

      // A range that opens before anything was kept says from when there is something
      final wide = storyReport(storyRows(earlier: false), const RecapRange('2025-01-01', '2026-12-31'));
      final later = _one<StoryIntro>(RecapStory.build(wide));
      expect(later.dataSince, wide.dataSince);
      expect(later.dataSince, isNotNull);
      expect(later.exactSince, isNull);
    });

    test('the top song of the story is the first of the report, with the question that asked for it', () {
      final report = storyReport();
      final cards = RecapStory.build(report);
      final guess = _one<StoryGuessSong>(cards);
      final top = _one<StoryTopSong>(cards);
      expect(top.song.track.videoId, report.topSongs.first.track.videoId);
      expect(identical(top.guess, guess), isTrue);
      expect(guess.tracks, hasLength(4));
      expect(guess.tracks[guess.answer].videoId, report.topSongs.first.track.videoId);
      expect({for (final t in guess.tracks) t.videoId}, hasLength(4));
      // The others are songs of the person's own first ten
      final ten = {for (final s in report.topSongs.take(10)) s.track.videoId};
      expect(guess.tracks.every((t) => ten.contains(t.videoId)), isTrue);
    });

    test('the same report asks the same questions, a different one may ask them in another order', () {
      List<int> answers(int months) {
        final cards = RecapStory.build(storyReport(storyRows(months: months)));
        return [_one<StoryGuessSong>(cards).answer, _one<StoryGuessMinutes>(cards).answer, _one<StoryGuessAge>(cards).answer];
      }

      expect(answers(11), answers(11));
      // Over a few reports the place of the right answer is not always the same
      final places = {for (var m = 3; m <= 11; m++) ...answers(m)};
      expect(places.length, greaterThan(1));
    });

    test('the minutes are told in three stretches, one of which holds the real number, for any number from ten on', () {
      final seen = <int>{};
      for (var minutes = 10; minutes <= 40000; minutes += minutes < 200 ? 1 : 37) {
        // The same number of minutes at every place the answer can be in: the seed is the report's, so try many reports
        final report = _reportWithMinutes(minutes);
        final guess = RecapStory.build(report).whereType<StoryGuessMinutes>().firstOrNull;
        if (guess == null) continue;
        expect(guess.ranges, hasLength(3), reason: '$minutes');
        final holding = [for (final (i, r) in guess.ranges.indexed) if (r.contains(guess.minutes)) i];
        expect(holding, [guess.answer], reason: '$minutes min');
        final a = guess.ranges[0].to!, b = guess.ranges[1].to!;
        expect(a, lessThan(b), reason: '$minutes min');
        expect(a % 5, 0, reason: '$minutes min');
        expect(b % 5, 0, reason: '$minutes min');
        expect(guess.ranges[1].from, a);
        expect(guess.ranges[2].from, b);
        expect(guess.minutes, (report.totalMs / 60000).round());
        seen.add(guess.answer);
      }
      // All three places come up
      expect(seen, {0, 1, 2});
    });

    test('the age has four choices, all grown, the real one among them', () {
      final report = storyReport();
      final cards = RecapStory.build(report);
      final guess = _one<StoryGuessAge>(cards);
      expect(guess.ages, hasLength(4));
      expect({...guess.ages}, hasLength(4));
      expect(guess.ages[guess.answer], report.age!.age);
      expect(guess.ages.every((a) => a >= 10 && a <= 99), isTrue);
      expect(guess.ages, [...guess.ages]..sort());
      expect(identical(_one<StoryAge>(cards).guess, guess), isTrue);
    });

    test('the habits card holds what the report has, and no more', () {
      final report = storyReport();
      final habits = _one<StoryHabits>(RecapStory.build(report));
      expect(habits.streak, same(report.streak));
      expect(habits.busiestDay, same(report.busiestDay));
      expect(habits.dayFavourite, same(report.dayFavourite));
    });

    test('listening together has a card of its own, after the habits, only when there was time with others', () {
      final names = RecapStory.build(storyReport(storyRows(rooms: togetherRooms()))).map((c) => c.runtimeType.toString()).toList();
      expect(names.indexOf('StoryTogether'), names.indexOf('StoryHabits') + 1);
      expect(names, hasLength(20));
      // A few minutes in a room are a visit, and the story is as it was
      final visit = [const RecapRoom(day: '2026-03-05', roomKey: 'r1', memberId: RecapRoom.roomId, name: 'Family', ms: 5 * 60000, added: 0)];
      expect(RecapStory.build(storyReport(storyRows(rooms: visit))).whereType<StoryTogether>(), isEmpty);
      expect(RecapStory.build(storyReport()).whereType<StoryTogether>(), isEmpty);
    });

    test('the card of listening together holds what the report has', () {
      final card = _one<StoryTogether>(RecapStory.build(storyReport(storyRows(rooms: togetherRooms()))));
      // Family 3 h and 1 h, the room with no name half an hour
      expect(card.together.totalMs, 4 * 3600000 + 30 * 60000);
      expect(card.together.people.map((p) => p.name), ['Ann', 'Binh', 'Chi']);
    });

    test('the end counts the songs of the list', () {
      final report = storyReport();
      expect(_one<StoryEnd>(RecapStory.build(report)).songs, report.topSongs.length);
    });
  });

  group('the months in a row', () {
    test('a month with nothing in it is a month of nothing, across the turn of a year', () {
      final months = continuousMonths([const RecapBucket('2025-11', 60000), const RecapBucket('2026-02', 120000)]);
      expect(months, [(11, 60000), (12, 0), (1, 0), (2, 120000)]);
    });

    test('at most the last twelve are shown', () {
      final months = continuousMonths([const RecapBucket('2024-01', 1), const RecapBucket('2026-03', 2)]);
      expect(months, hasLength(12));
      expect(months.last, (3, 2));
      expect(months.first, (4, 0));
    });

    test('nothing is nothing', () => expect(continuousMonths(const []), isEmpty));
  });

  group('the place the story is at', () {
    RecapStoryController story() => RecapStoryController(RecapStory.build(storyReport()));

    test('it goes on and back, and stops at the ends', () {
      final s = story();
      expect(s.isFirst, isTrue);
      expect(s.previous(), isFalse);
      expect(s.next(), isTrue);
      expect(s.index, 1);
      while (s.next()) {}
      expect(s.isLast, isTrue);
      expect(s.next(), isFalse);
      expect(s.index, s.cards.length - 1);
      expect(s.previous(), isTrue);
    });

    test('it opens on the card it is asked for, or the nearest there is', () {
      final cards = RecapStory.build(storyReport());
      expect(RecapStoryController(cards, index: 5).index, 5);
      expect(RecapStoryController(cards, index: 999).index, cards.length - 1);
      expect(RecapStoryController(cards, index: -4).index, 0);
      expect(RecapStoryController(const []).index, 0);
    });

    test('a question waits for its answer, then holds a little to show whether it was right', () {
      final s = story();
      final cards = s.cards;
      final guess = _one<StoryGuessSong>(cards);
      while (s.card != guess) {
        s.next();
      }
      expect(s.hold, isNull);
      expect(s.waiting, isTrue);
      expect(s.rightOf(guess), isNull);
      final wrong = (guess.answer + 1) % guess.options;
      s.answer(guess, wrong);
      expect(s.hold, RecapStoryController.answeredHold);
      expect(s.waiting, isFalse);
      expect(s.rightOf(guess), isFalse);
      expect(s.answerOf(guess), wrong);
    });

    test('the first answer counts: a question is not asked twice', () {
      final s = story();
      final guess = _one<StoryGuessSong>(s.cards);
      s.answer(guess, guess.answer);
      s.answer(guess, (guess.answer + 1) % guess.options);
      expect(s.answerOf(guess), guess.answer);
      expect(s.rightOf(guess), isTrue);
    });

    test('a choice that is not one of the choices is not taken', () {
      final s = story();
      final guess = _one<StoryGuessSong>(s.cards);
      s.answer(guess, -1);
      s.answer(guess, guess.options);
      expect(s.answerOf(guess), isNull);
    });

    test('the artist waits for the scratch, then stays a while', () {
      final s = story();
      final artist = _one<StoryTopArtist>(s.cards);
      while (s.card != artist) {
        s.next();
      }
      expect(s.hold, isNull);
      expect(s.isRevealed(artist), isFalse);
      s.reveal(artist);
      expect(s.isRevealed(artist), isTrue);
      expect(s.hold, RecapStoryController.revealedHold);
    });

    test('a card that tells moves on by itself, the intro sooner than the rest', () {
      final s = story();
      expect(s.hold, const Duration(seconds: 6));
      s.next();
      expect(s.hold, const Duration(seconds: 7));
    });

    test('the last card does not wait: it stays', () {
      final s = story();
      while (s.next()) {}
      expect(s.hold, isNull);
      expect(s.waiting, isFalse);
    });

    test('a change is told, once, and not after it is let go', () {
      final s = story();
      var told = 0;
      s.addListener(() => told++);
      s.next();
      s.next();
      s.previous();
      expect(told, 3);
      final artist = _one<StoryTopArtist>(s.cards);
      s.reveal(artist);
      s.reveal(artist);
      expect(told, 4);
      s.dispose();
      expect(s.next, returnsNormally);
    });

    test('the log says how many cards and where it stopped, and nothing of what was in them', () {
      final lines = <String>[];
      AppLog.attach((line, {String tag = '', LogLevel? level}) async => lines.add('${level?.name ?? ''} $tag $line'));
      final s = story();
      s.logStarted(music: false);
      s.next();
      s.next();
      s.logClosed();
      expect(lines, hasLength(2));
      expect(lines[0], contains('story started cards=${s.cards.length} music=off'));
      expect(lines[1], contains('story closed at 3/${s.cards.length}'));
      final names = [for (final c in s.cards.whereType<StoryTopSong>()) c.song.track.title, for (final c in s.cards.whereType<StoryTopArtist>()) c.artist.name];
      for (final line in lines) {
        for (final name in names) {
          expect(line, isNot(contains(name)));
        }
      }
    });
  });
}

/// A report that has about [minutes] of listening, over 40 songs spread over months (the seed of its questions follows the total).
RecapReport _reportWithMinutes(int minutes) {
  final rows = storyRows();
  final base = storyReport(rows).totalMs;
  final want = minutes * 60000;
  // Fewer than the rows hold: the time of every day is scaled down (a day is never under the 30 seconds of a listen that
  // counts); more: one more day of the first song makes up the rest
  final days = want <= base
      ? [for (final d in rows.days) RecapDay(day: d.day, videoId: d.videoId, plays: d.plays, ms: (d.ms * want / base).round().clamp(31000, 1 << 40), roomMs: 0, firstAt: d.firstAt)]
      : [...rows.days, RecapDay(day: '2026-05-05', videoId: rows.days.first.videoId, plays: 1, ms: want - base, roomMs: 0, firstAt: 9000)];
  return storyReport(RecapRows(days: days, hours: rows.hours, tracks: rows.tracks, exactSince: rows.exactSince));
}
