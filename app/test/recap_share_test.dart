import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/recap/recap_report.dart';
import 'package:sapoche/data/recap/recap_rows.dart';
import 'package:sapoche/data/recap/recap_share.dart';
import 'package:sapoche/data/recap/recap_story.dart';

import 'recap_story_fixture.dart';

/// The fixture with covers, as the songs that come from YouTube have them.
RecapReport _withCovers() {
  final rows = storyRows();
  final tracks = {
    for (final t in rows.tracks.values)
      t.videoId: Track(videoId: t.videoId, title: t.title, artist: t.artist, durMs: t.durMs, year: t.year, thumb: 'https://i.ytimg.com/vi/${t.videoId}/hqdefault.jpg'),
  };
  return storyReport(RecapRows(days: rows.days, hours: rows.hours, backfill: rows.backfill, tracks: tracks, exactSince: rows.exactSince));
}

void main() {
  final report = storyReport();

  group('the shapes', () {
    test('a tall picture is 1080 by 1920 and a square one 1080 by 1080', () {
      expect((ShareShape.story.pixelWidth, ShareShape.story.pixelHeight), (1080, 1920));
      expect((ShareShape.square.pixelWidth, ShareShape.square.pixelHeight), (1080, 1080));
    });

    test('a square picture has room for fewer lines than a tall one', () {
      expect(receiptRows(ShareShape.story), greaterThan(receiptRows(ShareShape.square)));
      expect(posterRows(ShareShape.story), greaterThan(posterRows(ShareShape.square)));
    });
  });

  group('what the lines say', () {
    test('a song that was heard is never nought minutes on a receipt', () {
      expect(receiptMinutes(1000), 1);
      expect(receiptMinutes(0), 1);
      expect(receiptMinutes(90 * 1000), 2);
      expect(receiptMinutes(600 * 1000), 10);
    });

    test('the names of a poster are set one, two, four, then the rest', () {
      expect(posterTiers(15), [
        [0],
        [1, 2],
        [3, 4, 5, 6],
        [7, 8, 9, 10, 11, 12, 13, 14],
      ]);
      expect(posterTiers(9).map((t) => t.length), [1, 2, 4, 2]);
      expect(posterTiers(5).map((t) => t.length), [1, 2, 2]);
      expect(posterTiers(1), [
        [0],
      ]);
      expect(posterTiers(0), isEmpty);
    });

    test('every artist of a poster is in exactly one row, in order', () {
      for (var n = 0; n <= 15; n++) {
        expect([for (final t in posterTiers(n)) ...t], [for (var i = 0; i < n; i++) i], reason: '$n artists');
      }
    });
  });

  group('what can be made', () {
    test('a report with enough in it offers all five kinds', () {
      expect(shareKindsOf(report), [ShareKind.summary, ShareKind.artist, ShareKind.receipt, ShareKind.poster, ShareKind.quiz]);
    });

    test('a report under the bar offers none', () {
      expect(shareKindsOf(storyReport(storyRows(songs: 12))), isEmpty);
      expect(shareKindsOf(RecapReport.empty(RecapRange.year(2026))), isEmpty);
    });

    test('the quiz is the question the Story asks, the same every time', () {
      final story = RecapStory.build(report).whereType<StoryGuessSong>().single;
      final quiz = quizOf(report)!;
      expect(quiz.tracks.map((t) => t.videoId), story.tracks.map((t) => t.videoId));
      expect(quiz.answer, story.answer);
      expect(quiz.tracks[quiz.answer].videoId, report.topSongs.first.track.videoId);
    });

    test('the song of an artist is the one of theirs heard longest', () {
      final artist = report.topArtists.first;
      final song = topSongOf(report, artist)!;
      expect(song.track.artist, artist.name);
      final theirs = report.topSongsByTime.where((s) => s.track.artist == artist.name).toList();
      expect(song, theirs.first);
    });

    test('an artist with no song in the list has no top song', () {
      const stranger = RecapArtist(key: 'nobody', name: 'Nobody', plays: 1, ms: 1, songs: 1, days: 1, firstDay: '2026-01-01');
      expect(topSongOf(report, stranger), isNull);
    });
  });

  group('the cards of the Story', () {
    final cards = RecapStory.build(report);
    StoryCard first<T extends StoryCard>() => cards.firstWhere((c) => c is T);

    test('a card that has a picture made for it is shared as that picture', () {
      expect(shareKindForCard(first<StoryGuessSong>()), ShareKind.quiz);
      expect(shareKindForCard(first<StoryTopArtist>()), ShareKind.artist);
      expect(shareKindForCard(first<StoryTopArtists>()), ShareKind.poster);
      expect(shareKindForCard(first<StoryTopSongs>()), ShareKind.receipt);
      expect(shareKindForCard(first<StorySummary>()), ShareKind.summary);
    });

    test('every other card is shared as itself', () {
      for (final card in cards) {
        if (card is StoryGuessSong || card is StoryTopArtist || card is StoryTopArtists || card is StoryTopSongs || card is StorySummary) continue;
        expect(shareKindForCard(card), ShareKind.card, reason: card.runtimeType.toString());
      }
    });

    test('a question that waits is shared as the quiz and the others are not shared before they are answered', () {
      expect(cardIsShareable(first<StoryGuessSong>(), waiting: true), isTrue);
      expect(cardIsShareable(first<StoryTopArtist>(), waiting: true), isTrue);
      expect(cardIsShareable(first<StoryGuessMinutes>(), waiting: true), isFalse);
      expect(cardIsShareable(first<StoryGuessMinutes>(), waiting: false), isTrue);
      expect(cardIsShareable(first<StoryIntro>(), waiting: false), isTrue);
    });

    test('the last card has nothing to share', () {
      expect(cardIsShareable(first<StoryEnd>(), waiting: false), isFalse);
    });
  });

  group('the covers and the file', () {
    test('the covers to fetch are each once, with no empty address', () {
      final urls = shareCoverUrls(_withCovers());
      expect(urls, isNotEmpty);
      expect(urls.toSet().length, urls.length);
      expect(urls.every((u) => u.startsWith('https://')), isTrue);
      expect(urls.length, lessThanOrEqualTo(30));
    });

    test('a report whose songs have no cover has none to fetch', () {
      expect(shareCoverUrls(report), isEmpty);
    });

    test('the name of a file says the kind, the year and the shape, and no one', () {
      expect(shareFileName(ShareKind.summary, ShareShape.story, year: 2026), 'sapoche-recap-2026-summary-9x16');
      expect(shareFileName(ShareKind.quiz, ShareShape.square, year: 2026, part: 'answer'), 'sapoche-recap-2026-quiz-answer-1x1');
      expect(shareFileName(ShareKind.poster, ShareShape.story), 'sapoche-recap-poster-9x16');
    });
  });
}
