import 'package:flutter/cupertino.dart' show CupertinoIcons;
import '../widgets/glass.dart';
import '../widgets/liquid/glass_chip.dart';
import '../widgets/liquid/glass_surfaces.dart';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/app_log.dart';
import '../../data/models.dart';
import '../../data/recap/recap_compare.dart';
import '../../data/recap/recap_controller.dart';
import '../../data/recap/country_names.dart';
import '../../data/recap/recap_info.dart' show RecapAlbum, RecapCountry, RecapGenre;
import '../../data/recap/recap_party.dart' show RecapParty;
import '../../data/recap/recap_report.dart';
import '../../data/recap/recap_story.dart' show continuousMonths;
import '../../data/tv_mode.dart';
import '../../strings.dart';
import '../../theme/palette.dart' show Palette;
import '../../theme/theme.dart';
import '../account_dialogs.dart';
import '../account_menu.dart';
import '../home_shell.dart';
import '../player/player_message.dart';
import '../scope.dart';
import '../widgets/ambient_backdrop.dart';
import '../widgets/artwork.dart';
import '../widgets/motion.dart';
import '../widgets/page_width.dart';
import '../widgets/play_actions.dart';
import '../widgets/root_title.dart';
import '../widgets/play_row.dart';
import '../widgets/queue_actions.dart';
import '../widgets/sheet_tile.dart';
import '../widgets/track_tile.dart';
import 'recap_bars.dart';
import 'recap_import_page.dart';
import 'recap_party_page.dart';
import 'recap_share_sheet.dart';
import 'recap_story_page.dart';
import 'recap_time_machine.dart';
import 'recap_top_page.dart';
import '../widgets/spinner.dart';

/// Opens the Recap in the tab that is showing, with a way back. [period] and [range] say which time it starts on.
Future<void> openRecap(BuildContext context, {RecapPeriod period = RecapPeriod.year, RecapRange? range}) {
  ScaffoldMessenger.of(context).removeCurrentSnackBar();
  return TabNavigation.push(
    context,
    MaterialPageRoute<void>(builder: (_) => RecapScreen(period: period, range: range)),
  );
}

/// Plays [tracks] outside a room as the queue, and in a room puts them on it, as every list of songs does.
Future<void> playRecapList(BuildContext context, List<Track> tracks, {required bool shuffle, required String label}) async {
  if (tracks.isEmpty) return;
  final room = AppScope.roomOf(context);
  final songs = shuffle ? ([...tracks]..shuffle()) : tracks;
  if (room.snapshot.inRoom) return queueTracks(context, songs);
  HapticFeedback.selectionClick();
  await room.playTracks(songs, label: label);
}

/// Opens the Story of [report] over the Recap, full screen; when the person asks there for the full list, opens it.
Future<void> openRecapStory(BuildContext context, {required RecapController controller, required RecapReport report, required String label}) async {
  final seeAll = await Navigator.of(context, rootNavigator: true).push<bool>(
    MaterialPageRoute<bool>(
      fullscreenDialog: true,
      builder: (_) => RecapStoryScreen(
        report: report,
        extras: controller.extras,
        onPlaySong: (track) => playRecapList(context, [track], shuffle: false, label: track.title),
        onPlayTop: () => playRecapList(context, controller.topTracks(), shuffle: false, label: S.recapTopName(label)),
      ),
    ),
  );
  if (seeAll == true && context.mounted) _openTop(context, controller, label);
}

void _openTop(BuildContext context, RecapController controller, String label) {
  TabNavigation.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => RecapTopScreen(period: controller.period, range: controller.range, label: label),
    ),
  );
}

/// What the person listened to over a stretch of time: how long, what, when, and what it says of them.
class RecapScreen extends StatefulWidget {
  const RecapScreen({super.key, this.period = RecapPeriod.year, this.range});

  final RecapPeriod period;
  final RecapRange? range;

  @override
  State<RecapScreen> createState() => _RecapScreenState();
}

class _RecapScreenState extends State<RecapScreen> {
  RecapController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller != null) return;
    final library = AppScope.of(context).library;
    _controller = RecapController(
      read: library.recapRows,
      blocked: () => library.blocked,
      period: widget.period,
      range: widget.range,
      info: library.recapInfo,
    )..load();
    // What the person's other devices sent since may have changed what the page shows
    library.recapOpened().then((news) {
      if (news && mounted) _controller?.reload();
    });
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _choose() async {
    final controller = _controller!;
    final picked = await showGlassSheet<Object>(
      useRootNavigator: true,
      context: context,
      isScrollControlled: true,
      sheetAnimationStyle: Motion.sheet(context),
      builder: (_) => _ChooseSheet(years: controller.years, current: controller.customYear),
    );
    if (!mounted || picked == null) return;
    if (picked is int) {
      await controller.select(RecapPeriod.custom, range: RecapRange.year(picked));
      return;
    }
    final now = DateTime.now();
    final dates = await showDateRangePicker(
      context: context,
      useRootNavigator: true,
      firstDate: DateTime(2020),
      lastDate: now,
      currentDate: now,
    );
    if (dates == null || !mounted) return;
    await controller.select(RecapPeriod.custom, range: RecapRange(RecapController.dayOf(dates.start), RecapController.dayOf(dates.end)));
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller!;
    return AmbientBackdrop(
      child: Padding(
        padding: SideInset.paddingOf(context),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(clipBehavior: Clip.none, toolbarHeight: RoundBackButton.barHeight, leadingWidth: RoundBackButton.barWidth, leading: const RoundBackButton()),
          extendBodyBehindAppBar: true,
          body: SideInset(
            left: 0,
            child: PageWidth(
              child: ListenableBuilder(
                listenable: controller,
                builder: (context, _) {
                  final report = controller.report;
                  if (controller.failed) {
                    return PlayerMessage(icon: CupertinoIcons.exclamationmark_circle, text: S.recapFailed, action: S.tryAgain, onAction: controller.load);
                  }
                  if (report == null) return const Center(child: Spinner());
                  return _Body(controller: controller, report: report, onChoose: _choose);
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.controller, required this.report, required this.onChoose});

  final RecapController controller;
  final RecapReport report;
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final p = context.palette;
    final empty = report.totalMs == 0 && report.topSongs.isEmpty;
    final label = _rangeLabel(controller);
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 720;
        // The page goes up behind the bar of its Back, whose height is in the padding then
        final bar = MediaQuery.paddingOf(context).top;
        final list = ListView(
          padding: EdgeInsets.only(top: bar, bottom: HomeShell.bottomInsetOf(context) + 12),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
              child: Text(S.recapTitle, style: theme.headlineLarge),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _Periods(controller: controller, onChoose: onChoose),
            ),
            if (!controller.recording) _Notice(icon: Icons.pause_circle_outline_rounded, text: S.recapOff),
            if (!empty && !Tv.on.value) const _KeepNotice(),
            if (report.devices > 1) _Notice(icon: Icons.devices_rounded, text: S.recapDevices(report.devices)),
            if (report.exactSince != null) _Notice(icon: CupertinoIcons.info_circle, text: S.recapEstimate(report.exactSince!)),
            if (report.exactSince == null && report.dataSince != null && !empty && controller.period != RecapPeriod.weeks4 && controller.period != RecapPeriod.month)
              _Notice(icon: CupertinoIcons.info_circle, text: S.recapSince(report.dataSince!)),
            if (empty)
              Padding(
                padding: const EdgeInsets.only(top: 36),
                child: _Empty(),
              )
            else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                child: Semantics(
                  container: true,
                  label: '${S.recapTotalLabel}: ${S.recapTime(report.totalMs)}. ${_summary(report)}',
                  child: ExcludeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(S.recapTotalLabel, style: theme.labelLarge?.copyWith(color: p.textSecondary)),
                        const SizedBox(height: 2),
                        Text(S.recapTime(report.totalMs), style: theme.displaySmall?.copyWith(color: p.primary), maxLines: 2, overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 2),
                        Text(_summary(report), style: theme.bodyMedium?.copyWith(color: p.textSecondary)),
                        if (controller.compare case final compare?) ...[const SizedBox(height: 2), RecapVsLine(compare: compare)],
                      ],
                    ),
                  ),
                ),
              ),
              if (!report.enough)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: _Notice(icon: Icons.lightbulb_outline_rounded, text: S.recapBelowBar),
                ),
              if (report.enough)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                  child: _StoryCard(onTap: () => openRecapStory(context, controller: controller, report: report, label: label)),
                ),
              if (report.enough && !Tv.on.value)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                  child: _ShareRow(onTap: () => showRecapShare(context, report: report)),
                ),
              if (report.topSongs.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                  child: PlayRow(
                    inline: wide,
                    onPlay: () => playRecapList(context, controller.topTracks(), shuffle: false, label: S.recapTopName(label)),
                    onShuffle: () => playRecapList(context, controller.topTracks(), shuffle: true, label: S.recapTopName(label)),
                  ),
                ),
              if (report.topSongs.isNotEmpty) _Section(title: S.recapTopSongs, action: report.topSongs.length > 5 ? S.recapSeeAll : null, onAction: () => _openTop(context, controller, label)),
              for (final (i, song) in report.topSongs.take(5).indexed)
                TrackTile(
                  track: song.track,
                  subtitle: S.recapSongMeta(song.plays, song.ms),
                  leading: RankedCover(url: song.track.thumb, rank: i + 1),
                  onTap: () => playFrom(context, [for (final s in report.topSongs) s.track], i, label: S.recapTopName(label)),
                ),
              if (report.topArtists.isNotEmpty) _Section(title: S.recapTopArtists),
              for (final (i, artist) in report.topArtists.take(5).indexed) _ArtistRow(artist: artist, rank: i + 1),
              if (controller.extras.hasAlbums) ...[
                _Section(title: S.recapTopAlbums),
                for (final (i, album) in controller.extras.albums.take(5).indexed) _AlbumRow(key: ValueKey('recap-album-${album.key}'), album: album, rank: i + 1),
              ],
              if (controller.extras.hasGenres) ...[
                _Section(title: S.recapGenres, hint: S.recapGenresHint),
                for (final genre in controller.extras.genres.take(5))
                  _GenreRow(key: ValueKey('recap-genre-${genre.name}'), genre: genre, top: controller.extras.genres.first.ms, total: controller.extras.genres.fold(0, (s, g) => s + g.ms)),
              ],
              if (controller.extras.hasPassport) ...[
                _Section(title: S.recapPassport, hint: S.recapPassportHint(controller.extras.countries.length)),
                for (final country in controller.extras.countries.take(6)) _CountryRow(key: ValueKey('recap-country-${country.code}'), country: country),
              ],
              if (_overTime(report) case final chart?) ...[_Section(title: S.recapOverTime), Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: chart)],
              if (controller.period == RecapPeriod.all && AppScope.of(context).library.recapImport != null)
                RecapYearsSection(importer: AppScope.of(context).library.recapImport!, report: report, heading: (title) => _Section(title: title))
              else if (controller.period == RecapPeriod.all && RecapCompare.yearTotals(report).length >= 2) ...[
                _Section(title: S.recapYears),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: RecapYearsChart(totals: RecapCompare.yearTotals(report))),
              ],
              if (report.hours.any((h) => h > 0)) ...[
                _Section(title: S.recapWhen, hint: report.peakHour == null ? null : S.recapPeakHour(report.peakHour!)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: RecapBars(
                    values: report.hours,
                    labels: const ['0', '6', '12', '18', '23'],
                    semanticsLabel: S.recapChartHours([for (final (h, ms) in report.hours.indexed) if (ms > 0) '${h}h ${S.recapTime(ms)}'].join(', ')),
                  ),
                ),
              ],
              _Section(title: S.recapHighlights),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: _Highlights(report: report, columns: wide ? 3 : 2)),
              if (report.personality != null) ...[
                _Section(title: S.recapYou),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: _PersonalityCard(personality: report.personality!)),
              ],
              if (report.age != null)
                Padding(padding: const EdgeInsets.fromLTRB(20, 12, 20, 0), child: _AgeCard(age: report.age!))
              else if (report.enough && report.totalMs > 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                  child: _AgeWaitingCard(coverage: report.ageCoverage, looking: controller.lookingUpYears),
                ),
              if (report.badges.isNotEmpty) ...[
                _Section(title: S.recapBadges),
                for (final badge in report.badges) _BadgeRow(badge: badge),
              ],
              if (controller.compare case final compare?) ...[
                _Section(title: S.recapTimeMachine),
                RecapTimeMachine(key: const ValueKey('recap-time-machine'), compare: compare, report: report),
              ],
              if (!Tv.on.value) _PartyBlock(controller: controller, report: report),
              if (report.together != null) ...[
                _Section(title: S.recapTogether),
                _TogetherBlock(key: const ValueKey('recap-together'), together: report.together!),
              ],
              // Bringing listening in is typed: not on a TV
              if (controller.period == RecapPeriod.all && !Tv.on.value && AppScope.of(context).library.recapImport != null)
                RecapEarlierSection(importer: AppScope.of(context).library.recapImport!, heading: (title) => _Section(title: title)),
            ],
          ],
        );
        return SmallTitle(
          title: S.recapTitle,
          top: bar - RoundBackButton.barHeight + 8,
          height: 48,
          after: 52,
          start: 48,
          end: 64,
          child: list,
        );
      },
    );
  }

  static String _summary(RecapReport r) => S.recapSummary(r.songCount, r.artistCount, r.byDay.length);

  static Widget? _overTime(RecapReport r) {
    if (r.byDay.isEmpty) return null;
    // Three months or more are drawn by the month, less by the day
    if (r.byMonth.length >= 3) {
      final months = continuousMonths(r.byMonth);
      return RecapBars(
        values: [for (final (_, ms) in months) ms],
        labels: [for (final (month, _) in months) S.recapMonthShort(month)],
        labelPerBar: true,
        semanticsLabel: S.recapChartMonths([for (final (m, ms) in months) '${S.recapMonthShort(m)} ${S.recapTime(ms)}'].join(', ')),
      );
    }
    final days = _continuousDays(r.byDay);
    return RecapBars(
      values: [for (final (_, ms) in days) ms],
      labels: [S.recapDate(days.first.$1), S.recapDate(days.last.$1)],
      semanticsLabel: S.recapChartDays([for (final (d, ms) in days) if (ms > 0) '${S.recapDate(d)} ${S.recapTime(ms)}'].join(', ')),
    );
  }

  /// The last 62 days from the first to the last that has listening, the ones with none as nothing: (day, ms).
  static List<(String, int)> _continuousDays(List<RecapBucket> days) {
    final byKey = {for (final d in days) d.key: d.ms};
    var at = DateTime.utc(int.parse(days.first.key.substring(0, 4)), int.parse(days.first.key.substring(5, 7)), int.parse(days.first.key.substring(8, 10)));
    final end = DateTime.utc(int.parse(days.last.key.substring(0, 4)), int.parse(days.last.key.substring(5, 7)), int.parse(days.last.key.substring(8, 10)));
    final out = <(String, int)>[];
    while (!at.isAfter(end)) {
      final key = RecapController.dayOf(at);
      out.add((key, byKey[key] ?? 0));
      at = at.add(const Duration(days: 1));
    }
    return out.length > 62 ? out.sublist(out.length - 62) : out;
  }
}

/// The thin line round a card on this page: the grey of the text, so that the page is not pink at every edge.
Color _line(Palette p) => p.text.withValues(alpha: 0.14);

/// In a room: puts the Recap of the year in the room's chat, and opens the Recap of the friends who did. Nothing outside a room.
class _PartyBlock extends StatelessWidget {
  const _PartyBlock({required this.controller, required this.report});

  final RecapController controller;
  final RecapReport report;

  @override
  Widget build(BuildContext context) {
    final room = AppScope.roomOf(context);
    final theme = Theme.of(context).textTheme;
    final p = context.palette;
    return ListenableBuilder(
      listenable: Listenable.merge([room, room.chat]),
      builder: (context, _) {
        if (!room.snapshot.inRoom || !room.hasChat) return const SizedBox.shrink();
        final year = recapPartyYear(DateTime.now());
        final party = RecapParty.from(room.chat.value, me: room.snapshot.you);
        return Column(
          key: const ValueKey('recap-party'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Section(title: S.recapParty),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Text(S.recapPartyAddSub(year), style: theme.bodyMedium?.copyWith(color: p.text))),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    key: const ValueKey('recap-party-add'),
                    onPressed: () => contributeRecap(context, year: year, report: controller.shownYear == year ? report : null),
                    icon: const Icon(Icons.add_chart_rounded),
                    label: Text(S.recapPartyAdd(year)),
                  ),
                  if (party != null)
                    OutlinedButton.icon(
                      key: const ValueKey('recap-party-open'),
                      style: OutlinedButton.styleFrom(foregroundColor: p.text, side: BorderSide(color: _line(p))),
                      onPressed: () => openRecapParty(context),
                      icon: const Icon(CupertinoIcons.person_3_fill),
                      label: Text(S.recapPartyOpen),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The way into the Story of the time that is shown.
class _StoryCard extends StatelessWidget {
  const _StoryCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return Glass(
      alone: true,
      borderRadius: BorderRadius.circular(SapocheTheme.artworkRadius),
      child: InkWell(
        key: const ValueKey('recap-story'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(Icons.auto_stories_rounded, size: 28, color: p.primary),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      S.storyOpen,
                      style: theme.titleMedium?.copyWith(color: p.text),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      S.storyOpenHint,
                      style: theme.bodyMedium?.copyWith(color: p.text),
                    ),
                  ],
                ),
              ),
              Icon(CupertinoIcons.chevron_right, color: p.text),
            ],
          ),
        ),
      ),
    );
  }
}

/// The way to make pictures of the Recap to send on.
class _ShareRow extends StatelessWidget {
  const _ShareRow({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return Material(
      color: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(SapocheTheme.artworkRadius), side: BorderSide(color: _line(p))),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const ValueKey('recap-share'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Icon(CupertinoIcons.share, size: 24, color: p.primary),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(S.recapShare, style: theme.titleSmall),
                    Text(S.recapShareHint, style: theme.bodySmall?.copyWith(color: p.textSecondary)),
                  ],
                ),
              ),
              Icon(CupertinoIcons.chevron_right, color: p.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}

/// What the range is called where a name is needed (the name of a saved playlist): the year, the month, or the dates.
String _rangeLabel(RecapController controller) {
  final range = controller.range;
  return switch (controller.period) {
    RecapPeriod.year => range.from.substring(0, 4),
    RecapPeriod.all => S.recapAllTime,
    RecapPeriod.month => S.recapMonthLong(int.parse(range.from.substring(0, 4)), int.parse(range.from.substring(5, 7))),
    _ => controller.customYear?.toString() ?? _monthLabel(range) ?? S.recapRange(range.from, range.to),
  };
}

/// "December 2026" when [range] is exactly one calendar month, otherwise null.
String? _monthLabel(RecapRange range) {
  final year = int.tryParse(range.from.substring(0, 4));
  final month = int.tryParse(range.from.substring(5, 7));
  if (year == null || month == null) return null;
  final whole = RecapRange.month(year, month);
  return range.from == whole.from && range.to == whole.to ? S.recapMonthLong(year, month) : null;
}

/// The choices of time, as chips; the last one opens the sheet for any other.
class _Periods extends StatelessWidget {
  const _Periods({required this.controller, required this.onChoose});

  final RecapController controller;
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) {
    final period = controller.period;
    // Grey on grey, not the pink of the accent: the chosen one is the darker, and has its tick
    Widget chip(String label, bool selected, VoidCallback onTap, {Key? key}) => GlassChip(
      key: key,
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
    );
    // One row that scrolls, as every row of chips of the app is
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
      spacing: 8,
      children: [
        chip(S.recapWeeks4, period == RecapPeriod.weeks4, () => controller.select(RecapPeriod.weeks4), key: const ValueKey('recap-weeks4')),
        chip(S.recapMonth, period == RecapPeriod.month, () => controller.select(RecapPeriod.month), key: const ValueKey('recap-month')),
        chip(S.recapYear, period == RecapPeriod.year, () => controller.select(RecapPeriod.year), key: const ValueKey('recap-year')),
        chip(S.recapAllTime, period == RecapPeriod.all, () => controller.select(RecapPeriod.all), key: const ValueKey('recap-all')),
        chip(period == RecapPeriod.custom ? _rangeLabel(controller) : S.recapChoose, period == RecapPeriod.custom, onChoose, key: const ValueKey('recap-choose')),
      ],
      ),
    );
  }
}

class _ChooseSheet extends StatelessWidget {
  const _ChooseSheet({required this.years, required this.current});

  final List<int> years;
  final int? current;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(S.recapChooseTitle, style: theme.headlineSmall),
            const SizedBox(height: 8),
            for (final year in years)
              SheetTile(
                key: ValueKey('recap-year-$year'),
                icon: current == year ? CupertinoIcons.checkmark : Icons.calendar_today_rounded,
                title: '$year',
                onTap: () => Navigator.pop(context, year),
              ),
            SheetTile(
              key: const ValueKey('recap-dates'),
              icon: Icons.date_range_rounded,
              title: S.recapChooseDates,
              chevron: true,
              onTap: () => Navigator.pop(context, 'dates'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
      child: Glass(
        alone: true,
        borderRadius: BorderRadius.circular(SapocheTheme.artworkRadius),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: p.text),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  text,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: p.text),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// For a person who is neither signed in nor syncing: the Recap lives on this phone alone and goes with it. Sign in (the sync key
/// is then the account's) and it follows them. Put away for 30 days with the cross.
class _KeepNotice extends StatefulWidget {
  const _KeepNotice();

  @override
  State<_KeepNotice> createState() => _KeepNoticeState();
}

class _KeepNoticeState extends State<_KeepNotice> {
  var _told = false;

  @override
  Widget build(BuildContext context) {
    final model = AppScope.of(context);
    final account = model.account;
    final sync = model.sync;
    if (account == null || sync == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge([account, sync, model.settings, model.room]),
      builder: (context, _) {
        if (account.signedIn || sync.enabled || !model.room.profile.configured || model.settings.recapKeepHidden(DateTime.now())) return const SizedBox.shrink();
        if (!_told) {
          _told = true;
          AppLog.k('recap', 'keep-recap nudge shown');
        }
        final p = context.palette;
        final theme = Theme.of(context).textTheme;
        return Padding(
          key: const ValueKey('recap-keep'),
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
          child: Glass(
            alone: true,
            borderRadius: BorderRadius.circular(SapocheTheme.artworkRadius),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 4, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Icon(
                          Icons.cloud_done_outlined,
                          size: 20,
                          color: p.text,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Text(
                            S.recapKeep(web: kIsWeb),
                            style: theme.bodyMedium?.copyWith(color: p.text),
                          ),
                        ),
                      ),
                      IconButton(
                        key: const ValueKey('recap-keep-hide'),
                        tooltip: S.recapKeepHide,
                        icon: Icon(CupertinoIcons.xmark, color: p.text),
                        onPressed: () {
                          AppLog.k('recap', 'keep-recap nudge dismissed');
                          model.settings.hideRecapKeep(DateTime.now());
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: SignInControl(
                      account: account,
                      onPressed: () {
                        AppLog.k('recap', 'keep-recap nudge tapped');
                        signInWithGoogle(context, account);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Nothing counted in the time that is shown: a line to say so and a way to find songs.
class _Empty extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        children: [
          Icon(Icons.insights_rounded, size: 44, color: p.textTertiary),
          const SizedBox(height: 12),
          Text(S.recapEmptyTitle, style: theme.titleMedium, textAlign: TextAlign.center),
          const SizedBox(height: 4),
          Text(S.recapEmptyBody, style: theme.bodyMedium?.copyWith(color: p.textSecondary), textAlign: TextAlign.center),
          const SizedBox(height: 8),
          FilledButton(
            key: const ValueKey('recap-find'),
            onPressed: () {
              Navigator.of(context).popUntil((route) => route.isFirst);
              TabNavigation.search();
            },
            child: Text(S.recapEmptyAction),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, this.hint, this.action, this.onAction});

  final String title;
  final String? hint;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 22, 12, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text.rich(
                TextSpan(
                  text: title,
                  style: theme.titleLarge,
                  children: [if (hint != null) TextSpan(text: '  $hint', style: theme.bodyMedium?.copyWith(color: p.textSecondary))],
                ),
              ),
            ),
          ),
          if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
        ],
      ),
    );
  }
}

/// A cover with its place in the list on the corner.
class RankedCover extends StatelessWidget {
  const RankedCover({super.key, required this.url, required this.rank, this.round = false});

  final String? url;
  final int rank;

  /// The picture of an artist: a disc, with its place on a mark that stands clear of the edge.
  final bool round;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Artwork(url: url, size: 54, radius: round ? 27 : SapocheTheme.artworkRadius),
        Positioned(
          left: 0,
          top: 0,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.72),
              borderRadius: round
                  ? BorderRadius.circular(9)
                  : const BorderRadius.only(
                      topLeft: Radius.circular(SapocheTheme.artworkRadius),
                      bottomRight: Radius.circular(8),
                    ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              child: Text(
                '$rank',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ArtistRow extends StatelessWidget {
  const _ArtistRow({required this.artist, required this.rank});

  final RecapArtist artist;
  final int rank;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      label: '$rank. ${artist.name}, ${S.recapArtistMeta(artist.songs, artist.ms)}',
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Row(
            children: [
              RankedCover(url: artist.thumb, rank: rank, round: true),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(artist.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyLarge),
                    const SizedBox(height: 2),
                    Text(S.recapArtistMeta(artist.songs, artist.ms), maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyMedium?.copyWith(color: p.textSecondary)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The first letter of [text] in capitals: the genres come in lower case.
String _sentence(String text) => text.isEmpty ? text : '${text[0].toUpperCase()}${text.substring(1)}';

class _GenreRow extends StatelessWidget {
  const _GenreRow({super.key, required this.genre, required this.top, required this.total});

  final RecapGenre genre;

  /// The time of the genre heard most, for the bar, and of all of them, for the share.
  final int top;
  final int total;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final share = total <= 0 ? 0 : (genre.ms * 100 / total).round();
    final name = _sentence(genre.name);
    return Semantics(
      container: true,
      label: '$name, ${S.recapGenreShare(share)}',
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyLarge)),
                  Text(S.recapGenreShare(share), style: theme.bodyLarge?.copyWith(color: p.textSecondary)),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(value: top <= 0 ? 0 : genre.ms / top, minHeight: 6, color: p.primary, backgroundColor: p.textTertiary.withValues(alpha: 0.18)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CountryRow extends StatelessWidget {
  const _CountryRow({super.key, required this.country});

  final RecapCountry country;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final name = countryName(country.code);
    final meta = S.recapCountryMeta(country.top, country.artists);
    return Semantics(
      container: true,
      label: '$name, $meta',
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
          child: Row(
            children: [
              SizedBox(width: 44, child: Text(countryFlag(country.code), style: const TextStyle(fontSize: 28))),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyLarge),
                    const SizedBox(height: 2),
                    Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyMedium?.copyWith(color: p.textSecondary)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AlbumRow extends StatelessWidget {
  const _AlbumRow({super.key, required this.album, required this.rank});

  final RecapAlbum album;
  final int rank;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final meta = S.recapAlbumMeta(album.artist, album.songs, album.ms);
    return Semantics(
      container: true,
      label: '$rank. ${album.name}, $meta',
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Row(
            children: [
              RankedCover(url: album.thumb, rank: rank),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(album.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyLarge),
                    const SizedBox(height: 2),
                    Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyMedium?.copyWith(color: p.textSecondary)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Highlights extends StatelessWidget {
  const _Highlights({required this.report, required this.columns});

  final RecapReport report;
  final int columns;

  @override
  Widget build(BuildContext context) {
    // Numbers are short and sit side by side; a song has a cover and a long name, and takes the width of the page
    final numbers = <(String, String, String?)>[
      if (report.streak != null)
        (
          S.recapStreak,
          S.recapDays(report.streak!.length),
          S.recapRange(report.streak!.from, report.streak!.to),
        ),
      if (report.busiestDay != null) (S.recapBusiestDay, S.recapTime(report.busiestDay!.ms), S.recapDate(report.busiestDay!.key)),
      if (report.discoveryKnown && report.newArtists.isNotEmpty) (S.recapNewArtists, S.recapNewArtistsValue(report.newArtists.length), report.newArtists.first.name),
      if (report.roomShare > 0) (S.recapRoom, S.recapPercent(report.roomShare), null),
    ];
    final songs = <(String, Track, String)>[
      if (report.firstSong != null) (S.recapFirstSong, report.firstSong!.track, S.recapDate(report.firstSong!.firstDay)),
      if (report.dayFavourite != null) (S.recapDayFavourite, report.dayFavourite!.track, S.recapDayFavouriteValue(report.dayFavourite!.plays, report.dayFavourite!.day)),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        const gap = 12.0;
        final width = (box.maxWidth - gap * (columns - 1)) / columns;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [for (final (label, value, detail) in numbers) SizedBox(width: width, child: _StatCard(label: label, value: value, detail: detail))],
            ),
            for (final (label, track, detail) in songs) Padding(padding: const EdgeInsets.only(top: gap), child: _SongCard(label: label, track: track, detail: detail)),
          ],
        );
      },
    );
  }
}

/// A song that stands out (the first of the time, the one heard most in a day), with its cover.
class _SongCard extends StatelessWidget {
  const _SongCard({required this.label, required this.track, required this.detail});

  final String label;
  final Track track;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      label: '$label: ${track.title}, ${track.artist}, $detail',
      child: ExcludeSemantics(
        child: Glass(
          alone: true,
          borderRadius: BorderRadius.circular(SapocheTheme.artworkRadius),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Artwork(url: track.thumb, size: 54),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.labelMedium?.copyWith(
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        track.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.titleMedium,
                      ),
                      Text(
                        track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.bodySmall?.copyWith(
                          color: p.textSecondary,
                        ),
                      ),
                      Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.bodySmall?.copyWith(
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({required this.label, required this.value, this.detail});

  final String label;
  final String value;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      label: '$label: $value${detail == null ? '' : ', $detail'}',
      child: ExcludeSemantics(
        child: Glass(
          alone: true,
          borderRadius: BorderRadius.circular(SapocheTheme.artworkRadius),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.labelMedium?.copyWith(color: p.textSecondary),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.titleMedium,
                ),
                if (detail != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    detail!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.bodySmall?.copyWith(color: p.textSecondary),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The time spent with others in rooms: how much, with whom, where, and the songs that were put on. Names are of people and
/// rooms the person chose to be with, on their own screen.
class _TogetherBlock extends StatelessWidget {
  const _TogetherBlock({super.key, required this.together});

  final RecapTogether together;

  @override
  Widget build(BuildContext context) {
    final t = together;
    final theme = Theme.of(context).textTheme;
    final p = context.palette;
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
      child: Semantics(header: true, child: Text(text, style: theme.titleSmall?.copyWith(color: p.textSecondary))),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: LayoutBuilder(
            builder: (context, box) {
              const gap = 12.0;
              final columns = box.maxWidth >= 560 ? 3 : 2;
              final width = (box.maxWidth - gap * (columns - 1)) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  SizedBox(width: width, child: _StatCard(label: S.recapTogetherTime, value: S.recapTime(t.totalMs), detail: S.recapTogetherPeople(t.peopleCount))),
                  if (t.addedByMe > 0)
                    SizedBox(
                      width: width,
                      child: _StatCard(
                        label: S.recapTogetherAdded,
                        value: S.recapTogetherSongs(t.addedByMe),
                        detail: t.topAdder == null ? null : S.recapTogetherAdder(t.topAdder!.name.isEmpty ? S.recapTogetherSomeone : t.topAdder!.name, t.topAdder!.added),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        if (t.people.isNotEmpty) ...[
          heading(S.recapTogetherWho),
          for (final person in t.people) _TogetherRow(icon: CupertinoIcons.person_fill, title: person.name.isEmpty ? S.recapTogetherSomeone : person.name, detail: S.recapTime(person.ms)),
        ],
        if (t.places.isNotEmpty) ...[
          heading(S.recapTogetherRooms),
          for (final place in t.places)
            _TogetherRow(icon: Icons.meeting_room_rounded, title: place.name.isEmpty ? S.recapTogetherNoName : place.name, detail: '${S.recapTime(place.ms)} · ${S.recapDays(place.days)}'),
        ],
        if (t.topSong != null)
          Padding(padding: const EdgeInsets.fromLTRB(20, 16, 20, 0), child: _SongCard(label: S.recapTogetherTopSong, track: t.topSong!.track, detail: S.recapTime(t.topSongMs))),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: Semantics(container: true, label: S.recapTogetherNote, child: ExcludeSemantics(child: Text(S.recapTogetherNote, style: theme.bodySmall?.copyWith(color: p.text)))),
        ),
        // Room under the last line, so that it does not end against the buttons at the bottom of the page
        const SizedBox(height: 48),
      ],
    );
  }
}

class _TogetherRow extends StatelessWidget {
  const _TogetherRow({required this.icon, required this.title, required this.detail});

  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      label: '$title, $detail',
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
          child: Row(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(color: p.veilStrong, shape: BoxShape.circle),
                child: Padding(padding: const EdgeInsets.all(10), child: Icon(icon, size: 22, color: p.primary)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.titleSmall),
                    Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodySmall?.copyWith(color: p.textSecondary)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PersonalityCard extends StatelessWidget {
  const _PersonalityCard({required this.personality});

  final RecapPersonality personality;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final name = personality.label.name;
    return Semantics(
      container: true,
      label: '${S.recapLabel(name)}. ${S.recapLabelWhy(name, personality.value)}',
      child: ExcludeSemantics(
        child: Glass(
          alone: true,
          borderRadius: BorderRadius.circular(SapocheTheme.artworkRadius),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  S.recapLabel(name),
                  style: theme.headlineSmall?.copyWith(color: p.text),
                ),
                const SizedBox(height: 4),
                Text(
                  S.recapLabelWhy(name, personality.value),
                  style: theme.bodyMedium?.copyWith(color: p.text),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AgeCard extends StatelessWidget {
  const _AgeCard({required this.age});

  final RecapAge age;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      label: '${S.recapAge}: ${age.age}. ${S.recapAgeWhy(age.medianYear, age.decade)}${age.partial ? ' ${S.recapAgePartial((age.coverage * 100).round())}' : ''}',
      child: ExcludeSemantics(
        child: Glass(
          alone: true,
          borderRadius: BorderRadius.circular(SapocheTheme.artworkRadius),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  S.recapAge,
                  style: theme.labelMedium?.copyWith(color: p.textSecondary),
                ),
                const SizedBox(height: 2),
                Text(
                  '${age.age}',
                  style: theme.displaySmall?.copyWith(color: p.primary),
                ),
                const SizedBox(height: 4),
                Text(
                  S.recapAgeWhy(age.medianYear, age.decade),
                  style: theme.bodySmall?.copyWith(color: p.textSecondary),
                ),
                if (age.partial) ...[
                  const SizedBox(height: 6),
                  Text(
                    S.recapAgePartial((age.coverage * 100).round()),
                    key: const ValueKey('recap-age-partial'),
                    style: theme.bodySmall?.copyWith(color: p.textSecondary),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What stands where the age of the music will be when too few of the songs have a year: why it is not there, and that the
/// years are being looked up, so that the place is never an empty one.
class _AgeWaitingCard extends StatelessWidget {
  const _AgeWaitingCard({required this.coverage, required this.looking});

  final double coverage;
  final bool looking;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final title = looking ? S.recapAgeWorking : S.recapAgeNotYet;
    final why = looking ? S.recapAgeLooking : S.recapAgeShort((coverage * 100).floor(), (RecapAge.bar * 100).round());
    return Semantics(
      container: true,
      label: '${S.recapAge}: $title. $why',
      child: ExcludeSemantics(
        child: Glass(
          key: const ValueKey('recap-age-waiting'),
          alone: true,
          borderRadius: BorderRadius.circular(SapocheTheme.artworkRadius),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        S.recapAge,
                        style: theme.labelMedium?.copyWith(
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        title,
                        style: theme.titleMedium?.copyWith(color: p.text),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        why,
                        style: theme.bodySmall?.copyWith(
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (looking) ...[
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: Spinner(color: p.textSecondary),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BadgeRow extends StatelessWidget {
  const _BadgeRow({required this.badge});

  final RecapBadge badge;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final (icon, text) = switch (badge.kind) {
      RecapBadgeKind.artistHours => (CupertinoIcons.person_fill, S.recapBadgeArtist(badge.subject ?? '', badge.level)),
      RecapBadgeKind.songPlays => (CupertinoIcons.repeat, S.recapBadgeSong(badge.subject ?? '', badge.level)),
      RecapBadgeKind.streak => (Icons.local_fire_department_rounded, S.recapBadgeStreak(badge.level)),
      RecapBadgeKind.monthMinutes => (Icons.calendar_month_rounded, S.recapBadgeMonth(badge.subject ?? '', badge.level)),
    };
    return Semantics(
      container: true,
      label: text,
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
          child: Row(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(color: p.veilStrong, shape: BoxShape.circle),
                child: Padding(padding: const EdgeInsets.all(10), child: Icon(icon, size: 22, color: p.primary)),
              ),
              const SizedBox(width: 14),
              Expanded(child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.titleSmall)),
            ],
          ),
        ),
      ),
    );
  }
}
