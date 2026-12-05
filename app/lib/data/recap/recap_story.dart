import 'dart:math';

import '../models.dart';
import 'recap_info.dart';
import 'recap_report.dart';

/// One card of the Story. The cards are made from a [RecapReport] by [RecapStory.build]; a card that has nothing to say
/// (no hours, no new artists) is not made.
sealed class StoryCard {
  const StoryCard();

  /// How long it stays before the next one comes; null for a card that waits for the person.
  Duration? get hold => const Duration(seconds: 7);
}

/// A card with a question. Its answer is one of [options] choices, counted from 0.
sealed class StoryQuestion extends StoryCard {
  const StoryQuestion();

  int get answer;
  int get options;

  /// What a question that is waiting for an answer holds for once it has one: long enough to see whether it was right.
  @override
  Duration? get hold => null;
}

/// The first card: what time the Story is about, and how much of it is counted rather than estimated.
final class StoryIntro extends StoryCard {
  const StoryIntro({required this.range, required this.year, this.exactSince, this.dataSince, this.devices = 1});

  final RecapRange range;

  /// The year, when the range is exactly one calendar year.
  final int? year;

  /// The day the time began to be counted as it played, when the days before are an estimate.
  final String? exactSince;

  /// The first day anything was kept for, when it is after the start of the range.
  final String? dataSince;

  /// How many of the person's devices the numbers come from.
  final int devices;

  @override
  Duration? get hold => const Duration(seconds: 6);
}

final class StoryFirstSong extends StoryCard {
  const StoryFirstSong(this.song);

  final RecapSong song;
}

/// "Which song did you play most?": [options] are four songs of the person's own list, the first of the report among them.
final class StoryGuessSong extends StoryQuestion {
  const StoryGuessSong(this.tracks, this.answer);

  final List<Track> tracks;
  @override
  final int answer;
  @override
  int get options => tracks.length;
}

final class StoryTopSong extends StoryCard {
  const StoryTopSong(this.song, {this.guess});

  final RecapSong song;
  final StoryGuessSong? guess;
}

final class StoryTopSongs extends StoryCard {
  const StoryTopSongs(this.songs);

  final List<RecapSong> songs;
}

/// The artist heard most, behind a card that is scratched away. Waits until it is.
final class StoryTopArtist extends StoryCard {
  const StoryTopArtist(this.artist);

  final RecapArtist artist;

  @override
  Duration? get hold => null;
}

final class StoryTopArtists extends StoryCard {
  const StoryTopArtists(this.artists);

  final List<RecapArtist> artists;
}

/// The albums heard most, from what YouTube Music says of the songs. Made only when the albums are known for enough of the time
/// (see [RecapExtras.hasAlbums]).
final class StoryTopAlbums extends StoryCard {
  const StoryTopAlbums(this.albums);

  final List<RecapAlbum> albums;
}

/// The kinds of music heard most, from what MusicBrainz says of the best-heard artists. Made only when [RecapExtras.hasGenres].
final class StoryGenres extends StoryCard {
  const StoryGenres(this.genres, this.coverage);

  /// Up to five, the most heard first.
  final List<RecapGenre> genres;

  /// The share of the best-heard artists' time that a genre is known for, 0 to 1.
  final double coverage;
}

/// The countries the artists are from. Made only when [RecapExtras.hasPassport].
final class StoryPassport extends StoryCard {
  const StoryPassport(this.countries);

  /// Up to six, the most heard first.
  final List<RecapCountry> countries;
}

/// A stretch of minutes that an answer can be: [from] up to [to] (not included); null for no lower or no upper end.
class StoryMinutesRange {
  const StoryMinutesRange(this.from, this.to);

  final int? from;
  final int? to;

  bool contains(int minutes) => (from == null || minutes >= from!) && (to == null || minutes < to!);
}

/// "How long did you listen?": three stretches, one of which holds [minutes].
final class StoryGuessMinutes extends StoryQuestion {
  const StoryGuessMinutes(this.ranges, this.answer, this.minutes);

  final List<StoryMinutesRange> ranges;
  @override
  final int answer;
  final int minutes;
  @override
  int get options => ranges.length;
}

final class StoryMinutes extends StoryCard {
  const StoryMinutes({required this.totalMs, required this.estimatedMs, this.guess});

  final int totalMs;
  final int estimatedMs;
  final StoryGuessMinutes? guess;
}

/// The months in a row, the last twelve at most, as (month 1 to 12, ms), with the one heard most.
final class StoryMonths extends StoryCard {
  const StoryMonths({required this.months, required this.busiest});

  final List<(int, int)> months;
  final RecapBucket busiest;
}

final class StoryHours extends StoryCard {
  const StoryHours({required this.hours, required this.peak});

  final List<int> hours;
  final int peak;
}

/// The streak, the busiest day and the song played most in one day: whichever of them there is.
final class StoryHabits extends StoryCard {
  const StoryHabits({this.streak, this.busiestDay, this.dayFavourite});

  final RecapStreak? streak;
  final RecapBucket? busiestDay;
  final RecapDayFavourite? dayFavourite;
}

/// The time spent listening with others in rooms, with whom and where. Made only when there was enough of it to say.
final class StoryTogether extends StoryCard {
  const StoryTogether(this.together);

  final RecapTogether together;
}

final class StoryDiscovery extends StoryCard {
  const StoryDiscovery(this.artists);

  /// The new artists, the longest heard first; the card names a few and counts them all.
  final List<RecapArtist> artists;
}

/// "How old is your music?": four ages, one of which is the age of the report.
final class StoryGuessAge extends StoryQuestion {
  const StoryGuessAge(this.ages, this.answer);

  final List<int> ages;
  @override
  final int answer;
  @override
  int get options => ages.length;
}

final class StoryAge extends StoryCard {
  const StoryAge(this.age, {this.guess});

  final RecapAge age;
  final StoryGuessAge? guess;
}

final class StoryBadges extends StoryCard {
  const StoryBadges(this.badges);

  final List<RecapBadge> badges;
}

final class StoryPersonality extends StoryCard {
  const StoryPersonality(this.personality);

  final RecapPersonality personality;
}

/// All of it in a few lines.
final class StorySummary extends StoryCard {
  const StorySummary({required this.song, required this.artist, required this.totalMs, this.personality});

  final RecapSong song;
  final RecapArtist artist;
  final int totalMs;
  final RecapPersonality? personality;
}

/// The last card: the way on to the full list and to playing it.
final class StoryEnd extends StoryCard {
  const StoryEnd(this.songs);

  /// How many songs the list has.
  final int songs;

  @override
  Duration? get hold => null;
}

/// Makes the cards of a Story.
abstract final class RecapStory {
  /// The cards of [report], in the order they are shown. None when the report is under the bar ([RecapReport.enough]): the
  /// numbers show on the page, and the Story stays shut.
  ///
  /// The questions are made the same way every time for the same report, so that a Story that is opened twice asks the
  /// same: the choices are mixed by a number that comes from the report.
  static List<StoryCard> build(RecapReport report, {RecapExtras extras = RecapExtras.none}) {
    if (!report.enough || report.topSongs.isEmpty || report.topArtists.isEmpty) return const [];
    final random = Random(_seed(report));
    final year = yearOf(report.range);

    final guessSong = _guessSong(report, random);
    final guessMinutes = _guessMinutes(report.totalMs, random);
    final guessAge = report.age == null ? null : _guessAge(report.age!, random);
    final months = continuousMonths(report.byMonth);
    final peak = report.peakHour;
    final hasHours = report.hours.any((h) => h > 0) && peak != null;

    return [
      StoryIntro(
        range: report.range,
        year: year,
        exactSince: report.exactSince,
        devices: report.devices,
        dataSince: report.exactSince == null && report.dataSince != null && report.dataSince!.compareTo(report.range.from) > 0 ? report.dataSince : null,
      ),
      if (report.firstSong != null) StoryFirstSong(report.firstSong!),
      ?guessSong,
      StoryTopSong(report.topSongs.first, guess: guessSong),
      StoryTopSongs(report.topSongs.take(5).toList()),
      StoryTopArtist(report.topArtists.first),
      StoryTopArtists(report.topArtists.take(5).toList()),
      if (extras.hasAlbums) StoryTopAlbums(extras.albums.take(5).toList()),
      if (extras.hasGenres) StoryGenres(extras.genres.take(5).toList(), extras.genreCoverage),
      if (extras.hasPassport) StoryPassport(extras.countries.take(6).toList()),
      ?guessMinutes,
      StoryMinutes(totalMs: report.totalMs, estimatedMs: report.estimatedMs, guess: guessMinutes),
      if (report.byMonth.length >= 3) StoryMonths(months: months, busiest: report.byMonth.reduce((a, b) => b.ms > a.ms ? b : a)),
      if (hasHours) StoryHours(hours: report.hours, peak: peak),
      if (report.streak != null || report.busiestDay != null || report.dayFavourite != null)
        StoryHabits(streak: report.streak, busiestDay: report.busiestDay, dayFavourite: report.dayFavourite),
      if (report.together != null) StoryTogether(report.together!),
      if (report.discoveryKnown && report.newArtists.isNotEmpty) StoryDiscovery(report.newArtists),
      ?guessAge,
      if (report.age != null) StoryAge(report.age!, guess: guessAge),
      if (report.badges.isNotEmpty) StoryBadges(report.badges.take(4).toList()),
      if (report.personality != null) StoryPersonality(report.personality!),
      StorySummary(song: report.topSongs.first, artist: report.topArtists.first, totalMs: report.totalMs, personality: report.personality),
      StoryEnd(report.topSongs.length),
    ];
  }

  /// The year of [range] when it is one whole calendar year, otherwise null.
  static int? yearOf(RecapRange range) {
    final year = int.tryParse(range.from.substring(0, 4));
    if (year == null) return null;
    final whole = RecapRange.year(year);
    return range.from == whole.from && range.to == whole.to ? year : null;
  }

  /// A number from what the report is about, the same on every run (not `hashCode`, which differs between runs).
  static int _seed(RecapReport report) {
    var h = 17;
    for (final unit in '${report.range.from}${report.range.to}${report.topSongs.first.track.videoId}${report.totalMs}'.codeUnits) {
      h = (h * 31 + unit) & 0x7fffffff;
    }
    return h;
  }

  static StoryGuessSong? _guessSong(RecapReport report, Random random) {
    // The others come from the next nine of the person's own list: songs that could have been the one
    final others = report.topSongs.skip(1).take(9).map((s) => s.track).toList();
    if (others.length < 3) return null;
    final options = [report.topSongs.first.track, ...(others..shuffle(random)).take(3)]..shuffle(random);
    return StoryGuessSong(options, options.indexWhere((t) => t.videoId == report.topSongs.first.track.videoId));
  }

  /// Three stretches of minutes, the true one in a place that changes from report to report. Null when there are too few
  /// minutes for stretches that mean anything.
  static StoryGuessMinutes? _guessMinutes(int totalMs, Random random) {
    final minutes = (totalMs / 60000).round();
    if (minutes < 10) return null;
    final first = random.nextInt(3);
    // The place asked for, then the middle one, which every number of minutes from 10 on has
    for (final place in [first, 1]) {
      final cuts = _cuts(minutes, place);
      if (cuts == null) continue;
      final ranges = [StoryMinutesRange(null, cuts.$1), StoryMinutesRange(cuts.$1, cuts.$2), StoryMinutesRange(cuts.$2, null)];
      final answer = ranges.indexWhere((r) => r.contains(minutes));
      if (answer == place) return StoryGuessMinutes(ranges, answer, minutes);
    }
    return null;
  }

  /// The two numbers that divide the minutes in three, so that [minutes] falls in the stretch [place]; null when they
  /// cannot be told apart.
  static (int, int)? _cuts(int minutes, int place) {
    final (int a, int b) = switch (place) {
      0 => () {
        final a = _up(minutes * 1.25);
        return (a, _up(a * 1.8));
      }(),
      1 => (_down(minutes * 0.7), _up(minutes * 1.4)),
      _ => () {
        final b = _down(minutes * 0.8);
        return (_down(b * 0.5), b);
      }(),
    };
    return a >= 1 && b > a ? (a, b) : null;
  }

  /// The size of a step for a number: 5, 50, 500, ... so that the cuts read as round numbers.
  static int _step(num x) {
    var step = 5;
    while (x >= step * 20) {
      step *= 10;
    }
    return step;
  }

  static int _down(num x) => (x ~/ _step(x)) * _step(x);

  static int _up(num x) {
    final step = _step(x);
    return ((x + step - 1) ~/ step) * step;
  }

  /// Four ages, the true one among three that are near it.
  static StoryGuessAge _guessAge(RecapAge age, Random random) {
    final near = [for (final d in const [-9, -5, -3, 3, 5, 9]) age.age + d].where((a) => a >= 10 && a <= 99).toList()..shuffle(random);
    final ages = [age.age, ...near.take(3)]..sort();
    return StoryGuessAge(ages, ages.indexOf(age.age));
  }
}

/// The last twelve months from the first to the last that has any listening, the ones with none as nothing: (month 1 to 12,
/// ms). [months] are in order, as the report has them.
List<(int, int)> continuousMonths(List<RecapBucket> months) {
  if (months.isEmpty) return const [];
  final byKey = {for (final m in months) m.key: m.ms};
  var year = int.parse(months.first.key.substring(0, 4));
  var month = int.parse(months.first.key.substring(5, 7));
  final lastYear = int.parse(months.last.key.substring(0, 4));
  final lastMonth = int.parse(months.last.key.substring(5, 7));
  final out = <(int, int)>[];
  while (year < lastYear || (year == lastYear && month <= lastMonth)) {
    final key = '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';
    out.add((month, byKey[key] ?? 0));
    month++;
    if (month > 12) {
      month = 1;
      year++;
    }
  }
  return out.length > 12 ? out.sublist(out.length - 12) : out;
}
