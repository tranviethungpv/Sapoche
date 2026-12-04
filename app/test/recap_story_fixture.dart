import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/recap/recap_engine.dart';
import 'package:sapoche/data/recap/recap_report.dart';
import 'package:sapoche/data/recap/recap_rows.dart';

/// 40 songs by 8 artists, with their years, over days of every month of 2026 up to November: past the bar, with hours, a
/// streak, a song played many times in a day, and an artist first heard in the year (there is a day of 2025 for the first
/// five only). Worked by [RecapEngine] with the clock of the person at UTC.
List<Track> storyTracks() => [
  for (var i = 0; i < 40; i++) Track(videoId: 'v${i.toString().padLeft(10, '0')}', title: 'Tune $i', artist: 'Artist ${i % 8}', durMs: 200000, year: '${1990 + i}'),
];

RecapRows storyRows({int months = 11, int songs = 40, bool hours = true, bool earlier = true, List<RecapBackfill> backfill = const [], int exactSince = 1}) {
  final tracks = storyTracks().take(songs).toList();
  String day(int month, int d) => '2026-${month.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
  final days = <RecapDay>[
    for (var i = 0; i < songs; i++) RecapDay(day: day(1 + i % months, 1 + i % 27), videoId: tracks[i].videoId, plays: 1 + i % 5, ms: (200 + i * 12) * 1000, roomMs: i % 4 == 0 ? 60000 : 0, firstAt: 1000 + i),
    // Song 0 is the one played most: four days in a row of many plays, in February (a month that every range of two months has)
    for (var d = 1; d <= 4; d++) RecapDay(day: day(2, d), videoId: tracks[0].videoId, plays: 30, ms: 1800 * 1000, roomMs: 0, firstAt: 5000 + d),
    if (earlier)
      for (var i = 0; i < 5; i++) RecapDay(day: '2025-06-${(i + 1).toString().padLeft(2, '0')}', videoId: tracks[i].videoId, plays: 1, ms: 200 * 1000, roomMs: 0, firstAt: 10 + i),
  ];
  return RecapRows(
    days: days,
    hours: hours ? [for (var h = 0; h < 24; h++) RecapHour(day: day(3, 1 + h % 20), hour: h, ms: (h == 21 ? 70 : 6) * 60000)] : const [],
    backfill: backfill,
    tracks: {for (final t in tracks) t.videoId: t},
    exactSince: exactSince,
  );
}

/// The report of the whole of 2026 over [rows].
RecapReport storyReport([RecapRows? rows, RecapRange? range]) =>
    RecapEngine.compute(rows ?? storyRows(), range ?? RecapRange.year(2026), thisYear: 2026, offsetOf: (_) => 0);
