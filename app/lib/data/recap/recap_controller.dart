import 'dart:async';

import 'package:flutter/foundation.dart';

import '../app_log.dart';
import '../models.dart';
import '../music_models.dart' show BlockedItem;
import '../song_key.dart';
import 'recap_compare.dart';
import 'recap_engine.dart';
import 'recap_info.dart';
import 'recap_report.dart';
import 'recap_rows.dart';

/// Which stretch of time the Recap page shows.
enum RecapPeriod { weeks4, month, year, all, custom }

/// What [RecapEngine.compute] is asked for, in a form that can be sent to an isolate (no closures).
class RecapJob {
  const RecapJob(this.rows, this.range, this.blockedSongs, this.blockedArtists, this.thisYear, [this.years = const {}]);

  final RecapRows rows;
  final RecapRange range;
  final Set<String> blockedSongs;
  final Set<String> blockedArtists;
  final int thisYear;

  /// The years of the songs that the rows leave out, by the id of the song (see `RecapInfo.years`).
  final Map<String, String> years;
}

RecapReport recapWork(RecapJob job) => RecapEngine.compute(
  job.rows,
  job.range,
  thisYear: job.thisYear,
  years: job.years,
  hidden: (t) => job.blockedSongs.contains(t.videoId) || job.blockedArtists.contains(mainArtist(t.artist)),
);

/// The Recap page's state: the rows the native side keeps, read once when the page opens, and the report of the period
/// that is chosen. Works the report out in an isolate for all but the first days of listening (never in a browser, which has
/// none), so that the page does not stop while it does.
class RecapController extends ChangeNotifier {
  RecapController({
    required this._read,
    required this._blocked,
    DateTime Function()? now,
    this._period = RecapPeriod.year,
    RecapRange? range,
    this._info,
  }) : _now = now ?? DateTime.now,
       _custom = range {
    _info?.addListener(_infoMoved);
  }

  /// More rows than this are worked in an isolate. The first report has every song and artist name to take apart: on a fast
  /// phone 1000 rows held the page for 70 ms while it slid in, and 3000 for 143 ms, where the isolate holds it for under 3 ms
  /// and is done as soon. 100 rows take 13 ms, less than a frame at 60 Hz.
  static const isolateRows = 100;

  final Future<RecapRows> Function() _read;
  final List<BlockedItem> Function() _blocked;
  final DateTime Function() _now;

  final RecapInfo? _info;
  RecapExtras? _extras;
  RecapPeriod _period;
  RecapRange? _custom;
  RecapRows _rows = const RecapRows();
  RecapReport? _report;
  RecapCompare? _compare;
  bool _loading = true;
  bool _failed = false;
  bool _disposed = false;
  int _generation = 0;

  /// How many years of songs the report that is shown was worked out with.
  int _yearsUsed = 0;

  RecapPeriod get period => _period;

  /// The days the report is about.
  RecapRange get range => _rangeOf(_period, _now(), _custom);

  /// Null until the first report is worked out.
  RecapReport? get report => _report;

  /// What the report says that needs more than its rows (the albums), from what was found out of the songs so far.
  RecapExtras get extras {
    final report = _report;
    final info = _info;
    if (report == null || info == null) return RecapExtras.none;
    return _extras ??= RecapExtras.of(report, info);
  }

  void _infoMoved() {
    _extras = null;
    _notify();
    // A run of questions that found years the report was not worked out with: work it out again, without the page waiting
    final info = _info;
    if (info != null && !info.askingSongs && !_loading && _report != null && info.years.length != _yearsUsed) {
      AppLog.d('recap', 'years of songs came in: ${info.years.length} (was $_yearsUsed), the report is worked out again');
      unawaited(_compute(Stopwatch()..start(), quiet: true));
    }
  }

  /// Whether the years of the songs are being looked up, which the age of the music waits for.
  bool get lookingUpYears => _info?.askingSongs ?? false;

  /// The shown year beside the year before, or null when the period is not a year or there is nothing fair to say.
  RecapCompare? get compare => _compare;
  bool get loading => _loading;

  /// The rows could not be read; the page says so and offers to try again.
  bool get failed => _failed;

  /// The switch "Record listening statistics" as the native side has it.
  bool get recording => _rows.recording;

  /// The years that have anything in them, the latest first, for the person to pick one.
  List<int> get years {
    final found = <int>{
      for (final d in _rows.days) ?int.tryParse(d.day.substring(0, 4)),
      for (final b in _rows.backfill) DateTime.fromMillisecondsSinceEpoch(b.playedAt).year,
    };
    return found.toList()..sort((a, b) => b.compareTo(a));
  }

  /// The calendar year the period is, when it is exactly one (this year, or a year picked), else null.
  int? get shownYear => _period == RecapPeriod.year ? _now().year : customYear;

  /// The year of a custom range that is exactly one calendar year, or null.
  int? get customYear {
    final r = _custom;
    if (_period != RecapPeriod.custom || r == null) return null;
    final year = int.tryParse(r.from.substring(0, 4));
    return year != null && r.from == RecapRange.year(year).from && r.to == RecapRange.year(year).to ? year : null;
  }

  static RecapRange _rangeOf(RecapPeriod period, DateTime now, RecapRange? custom) => switch (period) {
    RecapPeriod.weeks4 => RecapRange(_day(now.subtract(const Duration(days: 27))), _day(now)),
    RecapPeriod.month => RecapRange(_day(DateTime(now.year, now.month)), _day(now)),
    RecapPeriod.year => RecapRange.year(now.year),
    RecapPeriod.all => const RecapRange.all(),
    RecapPeriod.custom => custom ?? RecapRange.year(now.year),
  };

  static String _day(DateTime t) => '${t.year.toString().padLeft(4, '0')}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

  /// The days of a calendar date as the range wants them.
  static String dayOf(DateTime t) => _day(t);

  /// Reads the rows and works out the report of the period; also what the "try again" does.
  Future<void> load() async {
    final watch = Stopwatch()..start();
    _loading = true;
    _failed = false;
    _notify();
    try {
      _rows = await _read();
    } on Object catch (e) {
      _failed = true;
      _loading = false;
      AppLog.e('recap', 'could not read the listening rows: ${AppLog.describe(e)}');
      _notify();
      return;
    }
    await _compute(watch);
  }

  /// Shows another period; [range] is for [RecapPeriod.custom].
  Future<void> select(RecapPeriod period, {RecapRange? range}) async {
    if (period == RecapPeriod.custom && range == null) return;
    _period = period;
    _custom = period == RecapPeriod.custom ? range : _custom;
    _loading = true;
    _notify();
    await _compute(Stopwatch()..start());
  }

  /// Reads again, after the statistics were cleared or the switch was changed elsewhere.
  Future<void> reload() => load();

  /// Works the report out. [quiet] is for a report that is worked out again behind the one that is shown: the page does not
  /// wait, and a failure leaves the one that is shown as it is.
  Future<void> _compute(Stopwatch watch, {bool quiet = false}) async {
    final generation = ++_generation;
    // What was kept about the songs on an earlier day is in the report from the first one
    await _info?.load();
    final years = {...?_info?.years};
    final job = RecapJob(_rows, range, _blockedSongs(), _blockedArtists(), _now().year, years);
    RecapReport report;
    try {
      final size = _rows.days.length + _rows.backfill.length;
      report = size > isolateRows && !kIsWeb ? await compute(recapWork, job) : recapWork(job);
    } on Object catch (e) {
      if (generation != _generation) return;
      AppLog.e('recap', 'could not work out the report: ${AppLog.describe(e)}');
      if (quiet) return;
      _failed = true;
      _loading = false;
      _notify();
      return;
    }
    // A year is set beside the year before; a failure there only leaves the comparison out
    final compare = await _compareWith(report, job);
    // A newer pick came while this was being worked: its report is the one to keep
    if (generation != _generation) return;
    _report = report;
    _extras = null;
    _compare = compare;
    _loading = false;
    _failed = false;
    _yearsUsed = years.length;
    AppLog.k(
      'recap',
      '${quiet ? 'refreshed' : 'opened'} range=${_period.name} rows=${_rows.days.length} in ${watch.elapsedMilliseconds}ms, '
          'age ${report.age == null ? 'none' : 'told'} coverage=${(report.ageCoverage * 100).round()}% years=${years.length}',
    );
    if (!report.enough && report.totalMs > 0) {
      AppLog.w('recap', 'below the bar: songs=${report.songCount} artists=${report.artistCount}');
    }
    _notify();
    // What the rows do not say (the album of a song) is asked in the background and comes in as it is found
    // The songs with no year come after the best-heard ones: their year is what tells the age of the music
    unawaited(_info?.fill([for (final s in report.topSongsByTime) s.track.videoId], yearOf: report.noYear));
    // The genres and countries of the artists are asked of MusicBrainz, when the person lets it
    unawaited(_info?.fillArtists(RecapExtras.artistsOf(report)));
  }

  Future<RecapCompare?> _compareWith(RecapReport report, RecapJob job) async {
    final year = shownYear;
    if (year == null || !years.contains(year - 1)) return null;
    try {
      final now = _now();
      final range = RecapCompare.previousRange(year, now);
      final before = RecapJob(job.rows, range, job.blockedSongs, job.blockedArtists, job.thisYear, job.years);
      final size = job.rows.days.length + job.rows.backfill.length;
      final previous = size > isolateRows && !kIsWeb ? await compute(recapWork, before) : recapWork(before);
      final compare = RecapCompare.of(report, previous, year: year, partial: now.year == year);
      if (compare != null) AppLog.k('recap', 'time machine: $year beside ${year - 1}${compare.partial ? ' up to the same day' : ''}');
      return compare;
    } on Object catch (e) {
      AppLog.w('recap', 'could not set the year beside the year before: ${AppLog.describe(e)}');
      return null;
    }
  }

  Set<String> _blockedSongs() => {
    for (final b in _blocked())
      if (!b.isArtist) b.key,
  };

  Set<String> _blockedArtists() => {
    for (final b in _blocked())
      if (b.isArtist) b.key,
  };

  /// The songs of the best-heard list of the period, as tracks to play, at most [count].
  List<Track> topTracks([int count = 100]) => [for (final s in (_report?.topSongs ?? const <RecapSong>[]).take(count)) s.track];

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _info?.removeListener(_infoMoved);
    super.dispose();
  }
}

/// Whether [rows] hold enough over [range] to tell a story ([RecapReport.enough]), as the Recap page counts it.
Future<bool> recapEnough(RecapRows rows, RecapRange range, {required List<BlockedItem> blocked, required int thisYear}) async {
  final job = RecapJob(
    rows,
    range,
    {for (final b in blocked) if (!b.isArtist) b.key},
    {for (final b in blocked) if (b.isArtist) b.key},
    thisYear,
  );
  final size = rows.days.length + rows.backfill.length;
  final report = size > RecapController.isolateRows && !kIsWeb ? await compute(recapWork, job) : recapWork(job);
  return report.enough;
}

/// When the Home page offers the Recap, and what it offers.
class RecapMoment {
  const RecapMoment({required this.year, this.month});

  /// The year of the story, or of the month.
  final int year;

  /// The month of "Your November", or null for the year.
  final int? month;

  bool get isYear => month == null;

  /// The range of days it opens the page on.
  RecapRange get range => month == null ? RecapRange.year(year) : RecapRange.month(year, month!);

  /// A key that stays the same for the one moment, to remember that it was put away.
  String get key => month == null ? 'y$year' : 'm$year-$month';

  /// From 1 December to 15 January the year (the January days are the year before's), and on the first three days of every
  /// other month the month before; otherwise null.
  static RecapMoment? at(DateTime now) {
    if (now.month == 12) return RecapMoment(year: now.year);
    if (now.month == 1 && now.day <= 15) return RecapMoment(year: now.year - 1);
    if (now.day <= 3) {
      final before = DateTime(now.year, now.month - 1);
      return RecapMoment(year: before.year, month: before.month);
    }
    return null;
  }
}
