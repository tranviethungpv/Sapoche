import 'package:flutter/cupertino.dart' show CupertinoIcons;
import '../widgets/liquid/glass_field.dart';
import '../widgets/glass.dart';
import '../widgets/liquid/glass_surfaces.dart';
import 'package:flutter/material.dart';

import '../../data/recap/recap_compare.dart';
import '../../data/recap/recap_import.dart';
import '../../data/recap/recap_report.dart';
import '../../strings.dart';
import '../../theme/theme.dart';
import '../home_shell.dart';
import '../widgets/ambient_backdrop.dart';
import '../widgets/page_width.dart';
import '../widgets/play_row.dart' show RoundBackButton;
import 'recap_bars.dart';
import 'recap_time_machine.dart';
import '../widgets/spinner.dart';
import '../widgets/row_chevron.dart';

/// The chart of the years of the Recap, with the ones brought in from ListenBrainz in the years that Sapoche has nothing of. For the
/// page of "All time"; nothing when there are fewer than two years.
class RecapYearsSection extends StatelessWidget {
  const RecapYearsSection({super.key, required this.importer, required this.report, required this.heading});

  final RecapImporter importer;
  final RecapReport report;

  /// Draws the heading of a section: the page has its own.
  final Widget Function(String title) heading;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: importer,
    builder: (context, _) {
      final own = RecapCompare.yearTotals(report);
      final totals = RecapCompare.withImported(own, importer.history);
      if (totals.length < 2) return const SizedBox.shrink();
      final p = context.palette;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          heading(S.recapYears),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: RecapYearsChart(totals: totals)),
          if (totals.length > own.length)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
              child: Text(S.recapYearsNote, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: p.textSecondary)),
            ),
        ],
      );
    },
  );
}

/// The years brought in from ListenBrainz, and the way to bring listening in. At the foot of the page of "All time"; nothing where the
/// app cannot bring any in (a TV, a test).
class RecapEarlierSection extends StatefulWidget {
  const RecapEarlierSection({super.key, required this.importer, required this.heading});

  final RecapImporter importer;
  final Widget Function(String title) heading;

  @override
  State<RecapEarlierSection> createState() => _RecapEarlierSectionState();
}

class _RecapEarlierSectionState extends State<RecapEarlierSection> {
  @override
  void initState() {
    super.initState();
    widget.importer.load();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.importer,
    builder: (context, _) {
      final history = widget.importer.history;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          widget.heading(S.recapImportTitle),
          for (final year in history.years)
            _YearRow(
              key: ValueKey('recap-imported-${year.year}'),
              year: year,
              onTap: () => TabNavigation.push(context, MaterialPageRoute<void>(builder: (_) => ImportedYearScreen(year: year))),
            ),
          _Tile(
            key: const ValueKey('recap-import-open'),
            icon: CupertinoIcons.clock,
            title: history.isEmpty ? S.recapImportTile : S.recapImportTitle,
            subtitle: history.isEmpty ? S.recapImportTileHint : S.recapImportDone(history.plays, history.years.length),
            onTap: () => TabNavigation.push(context, MaterialPageRoute<void>(builder: (_) => RecapImportScreen(importer: widget.importer))),
          ),
        ],
      );
    },
  );
}

class _Tile extends StatelessWidget {
  const _Tile({super.key, required this.icon, required this.title, required this.subtitle, required this.onTap});

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: '$title. $subtitle',
      child: ExcludeSemantics(
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            child: Row(
              children: [
                Glass(
                  alone: true,
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Icon(icon, color: p.primary),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.titleMedium),
                      const SizedBox(height: 2),
                      Text(subtitle, maxLines: 3, overflow: TextOverflow.ellipsis, style: theme.bodyMedium?.copyWith(color: p.textSecondary)),
                    ],
                  ),
                ),
                const RowChevron(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _YearRow extends StatelessWidget {
  const _YearRow({super.key, required this.year, required this.onTap});

  final ImportedYear year;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final meta = S.recapImportYearMeta(year.plays, year.estimatedMs);
    return Semantics(
      button: true,
      label: '${year.year}, $meta',
      child: ExcludeSemantics(
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Row(
              children: [
                SizedBox(
                  // As wide as large text makes it: in a fixed width the year broke in two
                  width: MediaQuery.textScalerOf(context).scale(64),
                  child: Text('${year.year}', maxLines: 1, softWrap: false, style: theme.titleLarge),
                ),
                Expanded(child: Text(meta, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.bodyMedium?.copyWith(color: p.textSecondary))),
                const RowChevron(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The ListenBrainz username, the button that brings the listening in, how far it is, and the way to forget it.
class RecapImportScreen extends StatefulWidget {
  const RecapImportScreen({super.key, required this.importer});

  final RecapImporter importer;

  @override
  State<RecapImportScreen> createState() => _RecapImportScreenState();
}

class _RecapImportScreenState extends State<RecapImportScreen> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    final ok = await showGlassDialog<bool>(
      context: context,
      builder: (context) => GlassAlertDialog.asking(
        S.recapImportDeleteQuestion,
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(S.cancel)),
          DestructiveAction(child: TextButton(onPressed: () => Navigator.pop(context, true), child: Text(S.delete))),
        ],
      ),
    );
    if (ok == true) await widget.importer.clear();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return AmbientBackdrop(
      child: Padding(
        padding: SideInset.paddingOf(context),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(clipBehavior: Clip.none, toolbarHeight: RoundBackButton.barHeight, leadingWidth: RoundBackButton.barWidth, leading: const RoundBackButton(), title: Text(S.recapImportTitle, maxLines: 1, overflow: TextOverflow.ellipsis)),
          body: SideInset(
            left: 0,
            child: PageWidth(
              child: ListenableBuilder(
                listenable: widget.importer,
                builder: (context, _) {
                  final importer = widget.importer;
                  final running = importer.phase == ImportPhase.running;
                  final history = importer.history;
                  return ListView(
                    padding: EdgeInsets.fromLTRB(20, 4, 20, HomeShell.bottomInsetOf(context) + 12),
                    children: [
                      Text(S.recapImportBody, style: theme.bodyMedium?.copyWith(color: p.textSecondary)),
                      const SizedBox(height: 16),
                      GlassField(radius: 14, child: TextField(
                        key: const ValueKey('recap-import-user'),
                        controller: _name,
                        enabled: !running,
                        autocorrect: false,
                        enableSuggestions: false,
                        textInputAction: TextInputAction.go,
                        decoration: InputDecoration(labelText: S.recapImportUser),
                        onSubmitted: (_) => importer.start(_name.text),
                      )),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          if (running)
                            FilledButton.tonal(key: const ValueKey('recap-import-stop'), onPressed: importer.stop, child: Text(S.recapImportStop))
                          else
                            FilledButton(key: const ValueKey('recap-import-start'), onPressed: () => importer.start(_name.text), child: Text(S.recapImportStart)),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Semantics(
                        liveRegion: true,
                        container: true,
                        child: switch (importer.phase) {
                          ImportPhase.running => Row(
                            key: const ValueKey('recap-import-progress'),
                            children: [
                              const SizedBox(width: 18, height: 18, child: Spinner()),
                              const SizedBox(width: 12),
                              Expanded(child: Text(S.recapImportReading(importer.fetched, importer.reachedYear), style: theme.bodyMedium)),
                            ],
                          ),
                          ImportPhase.done => Text(S.recapImportDone(history.plays, history.years.length), key: const ValueKey('recap-import-done'), style: theme.bodyMedium),
                          ImportPhase.stopped => Text(S.recapImportStopped, key: const ValueKey('recap-import-stopped'), style: theme.bodyMedium),
                          ImportPhase.failed => Text(
                            S.recapImportFailure(importer.failure?.name ?? ''),
                            key: const ValueKey('recap-import-failed'),
                            style: theme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.error),
                          ),
                          ImportPhase.idle => const SizedBox.shrink(),
                        },
                      ),
                      if (!history.isEmpty) ...[
                        Padding(padding: const EdgeInsets.only(top: 20, bottom: 4), child: Text(S.recapImportYears, style: theme.titleLarge)),
                        for (final year in history.years)
                          _YearRow(
                            key: ValueKey('recap-imported-${year.year}'),
                            year: year,
                            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ImportedYearScreen(year: year))),
                          ),
                        const SizedBox(height: 8),
                        TextButton.icon(
                          key: const ValueKey('recap-import-delete'),
                          onPressed: running ? null : _delete,
                          icon: const Icon(CupertinoIcons.delete),
                          label: Text(S.recapImportDelete),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One year that was brought in: its plays by month and the artists and songs heard most. The songs are names, not songs that can be
/// played.
class ImportedYearScreen extends StatelessWidget {
  const ImportedYearScreen({super.key, required this.year});

  final ImportedYear year;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final title = S.recapImportedYearTitle(year.year);
    Widget heading(String text) => Padding(padding: const EdgeInsets.fromLTRB(20, 22, 20, 6), child: Semantics(header: true, child: Text(text, style: theme.titleLarge)));
    return AmbientBackdrop(
      child: Padding(
        padding: SideInset.paddingOf(context),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(clipBehavior: Clip.none, toolbarHeight: RoundBackButton.barHeight, leadingWidth: RoundBackButton.barWidth, leading: const RoundBackButton(), title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis)),
          body: SideInset(
            left: 0,
            child: PageWidth(
              child: ListView(
                padding: EdgeInsets.only(bottom: HomeShell.bottomInsetOf(context) + 12),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                    child: Text(S.recapImportYearMeta(year.plays, year.estimatedMs), style: theme.headlineSmall?.copyWith(color: p.primary)),
                  ),
                  heading(S.recapImportedMonths),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: RecapBars(
                      values: year.byMonth,
                      labels: [for (var m = 1; m <= 12; m++) S.recapMonthShort(m)],
                      labelPerBar: true,
                      semanticsLabel: S.recapChartMonthsPlays([for (final (i, n) in year.byMonth.indexed) if (n > 0) '${S.recapMonthShort(i + 1)} $n'].join(', ')),
                    ),
                  ),
                  if (year.artists.isNotEmpty) heading(S.recapImportedArtists),
                  for (final (i, a) in year.artists.take(10).indexed)
                    _Line(key: ValueKey('imported-artist-$i'), rank: i + 1, title: a.name, meta: S.recapPlays(a.plays)),
                  if (year.songs.isNotEmpty) heading(S.recapImportedSongs),
                  for (final (i, s) in year.songs.take(20).indexed)
                    _Line(key: ValueKey('imported-song-$i'), rank: i + 1, title: s.title, meta: '${s.artist} · ${S.recapPlays(s.plays)}'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({super.key, required this.rank, required this.title, required this.meta});

  final int rank;
  final String title;
  final String meta;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      label: '$rank. $title, $meta',
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
          child: Row(
            children: [
              SizedBox(width: 36, child: Text('$rank', style: theme.bodyLarge?.copyWith(color: p.textTertiary))),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.bodyLarge),
                    Text(meta, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.bodyMedium?.copyWith(color: p.textSecondary)),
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
