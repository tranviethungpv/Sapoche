import 'recap_import.dart' show ImportedHistory;
import 'recap_report.dart';

/// A number of this year beside the same number of the year before.
class RecapChange {
  const RecapChange(this.before, this.after);

  final int before;
  final int after;

  /// The change in percent (rounded), or null when there was nothing before to measure it against.
  int? get percent => before <= 0 ? null : (((after - before) / before) * 100).round();

  /// -1 down, 0 about the same (within a percent), 1 up.
  int get direction {
    final pct = percent;
    if (pct == null) return after > before ? 1 : 0;
    return pct > 0 ? 1 : (pct < 0 ? -1 : 0);
  }
}

/// How the listening of a year differs from that of the year before, for the "Time Machine" of the Recap page: each number
/// beside last year's, the artists that came into the top and left it, and how the label and the age of the music moved.
/// Null from [of] when there is nothing fair to say (the year before was not enough to tell a story, or this year is empty).
class RecapCompare {
  const RecapCompare({
    required this.year,
    required this.previousYear,
    required this.partial,
    required this.estimated,
    required this.time,
    required this.songs,
    required this.artists,
    required this.days,
    required this.entered,
    required this.left,
    required this.label,
    required this.previousLabel,
    required this.age,
    required this.previousAge,
  });

  /// How many artists of the top the lists of entered and left are drawn from.
  static const topSize = 5;

  final int year;
  final int previousYear;

  /// The year is not over: the year before is counted only up to the same day, so that the two stretches are as long.
  final bool partial;

  /// Some of the numbers (of either year) are an estimate from the history, from before the time was counted as it played.
  final bool estimated;
  final RecapChange time;
  final RecapChange songs;
  final RecapChange artists;
  final RecapChange days;

  /// In this year's top, not in last year's.
  final List<RecapArtist> entered;

  /// In last year's top, not in this year's.
  final List<RecapArtist> left;
  final RecapLabel? label;
  final RecapLabel? previousLabel;

  /// The age of the music (see [RecapAge.age]), this year and last, or null when the years of the songs were not known.
  final int? age;
  final int? previousAge;

  /// The label changed (both years have one and they differ).
  bool get labelChanged => label != null && previousLabel != null && label != previousLabel;

  static RecapCompare? of(RecapReport report, RecapReport previous, {required int year, required bool partial}) {
    if (report.totalMs <= 0 || !previous.enough || previous.totalMs <= 0) return null;
    bool inTop(List<RecapArtist> top, RecapArtist a) => top.take(topSize).any((b) => b.key == a.key);
    return RecapCompare(
      year: year,
      previousYear: year - 1,
      partial: partial,
      estimated: report.estimatedMs > 0 || previous.estimatedMs > 0,
      time: RecapChange(previous.totalMs, report.totalMs),
      songs: RecapChange(previous.songCount, report.songCount),
      artists: RecapChange(previous.artistCount, report.artistCount),
      days: RecapChange(previous.byDay.length, report.byDay.length),
      entered: [for (final a in report.topArtists.take(topSize)) if (!inTop(previous.topArtists, a)) a],
      left: [for (final a in previous.topArtists.take(topSize)) if (!inTop(report.topArtists, a)) a],
      label: report.personality?.label,
      previousLabel: previous.personality?.label,
      age: report.age?.age,
      previousAge: previous.age?.age,
    );
  }

  /// The range of the year before that is fair to set against [range] (a calendar year, [today] its last day when it is not over).
  static RecapRange previousRange(int year, DateTime today) {
    if (today.year != year) return RecapRange.year(year - 1);
    // 29 February has no day in a year that is not a leap year: it counts as the 28th
    final last = DateTime.utc(year - 1, today.month + 1, 0).day;
    final day = today.day > last ? last : today.day;
    String two(int n) => n.toString().padLeft(2, '0');
    return RecapRange(RecapRange.year(year - 1).from, '${(year - 1).toString().padLeft(4, '0')}-${two(today.month)}-${two(day)}');
  }

  /// [totals] with the years that were brought in from another service and that Sapoche has no listening of: (year, ms), the oldest
  /// first, the time of a brought-in year being an estimate (see `ImportedYear.estimatedMs`).
  static List<(int, int)> withImported(List<(int, int)> totals, ImportedHistory imported) {
    final have = {for (final (year, _) in totals) year};
    final all = [...totals, for (final y in imported.years) if (!have.contains(y.year) && y.plays > 0) (y.year, y.estimatedMs)];
    return all..sort((a, b) => a.$1.compareTo(b.$1));
  }

  /// The listening of each year with any, the oldest first: (year, ms). Read from the months of a report that spans years.
  static List<(int, int)> yearTotals(RecapReport report) {
    final byYear = <int, int>{};
    for (final month in report.byMonth) {
      final year = int.tryParse(month.key.length >= 4 ? month.key.substring(0, 4) : '');
      if (year != null) byYear[year] = (byYear[year] ?? 0) + month.ms;
    }
    return [for (final e in byYear.entries.toList()..sort((a, b) => a.key.compareTo(b.key))) (e.key, e.value)];
  }
}
