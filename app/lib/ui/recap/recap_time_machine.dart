import '../widgets/glass.dart';
import 'package:flutter/material.dart';

import '../../data/recap/recap_compare.dart';
import '../../data/recap/recap_report.dart';
import '../../strings.dart';
import '../../theme/theme.dart';
import 'recap_bars.dart';

/// The time of the year in one line, beside the same of the year before: "▲ 12% vs 2025".
class RecapVsLine extends StatelessWidget {
  const RecapVsLine({super.key, required this.compare});

  final RecapCompare compare;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = '${S.recapChange(compare.time.percent, compare.time.direction)} ${S.recapVsYear(compare.previousYear, partial: compare.partial)}';
    return Semantics(
      container: true,
      label: '${S.recapChangeSay(S.recapTotalLabel, compare.time.percent, compare.time.direction)}, ${S.recapVsYear(compare.previousYear, partial: compare.partial)}',
      child: ExcludeSemantics(child: Text(text, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: p.text))),
    );
  }
}

/// The year beside the year before: each number with its change, the artists that came into the top 5 and left it, and how
/// the label and the age of the music moved. Drawn only when there is something fair to say (see [RecapCompare.of]).
class RecapTimeMachine extends StatelessWidget {
  const RecapTimeMachine({super.key, required this.compare, required this.report});

  final RecapCompare compare;
  final RecapReport report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final p = context.palette;
    final c = compare;
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
      child: Semantics(header: true, child: Text(text, style: theme.titleSmall?.copyWith(color: p.textSecondary))),
    );
    Widget line(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
      child: Text(text, style: theme.bodyMedium?.copyWith(color: p.text)),
    );
    String names(List<RecapArtist> artists) => artists.map((a) => a.name).join(', ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
          child: Text(S.recapVsYear(c.previousYear, partial: c.partial), style: theme.bodyMedium?.copyWith(color: p.textSecondary)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: LayoutBuilder(
            builder: (context, box) {
              const gap = 12.0;
              final columns = box.maxWidth >= 560 ? 4 : 2;
              final width = (box.maxWidth - gap * (columns - 1)) / columns;
              Widget card(String label, String value, RecapChange change) => SizedBox(
                width: width,
                child: _ChangeCard(label: label, value: value, change: change),
              );
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  card(S.recapTotalLabel, S.recapTime(report.totalMs), c.time),
                  card(S.recapSongs, '${report.songCount}', c.songs),
                  card(S.recapArtists, '${report.artistCount}', c.artists),
                  card(S.recapDaysListened, '${report.byDay.length}', c.days),
                ],
              );
            },
          ),
        ),
        if (c.entered.isNotEmpty) ...[heading(S.recapEntered), line(names(c.entered))],
        if (c.left.isNotEmpty) ...[heading(S.recapLeft), line(names(c.left))],
        if (c.labelChanged || (c.age != null && c.previousAge != null)) heading(S.recapTasteShift),
        if (c.labelChanged) line(S.recapLabelShift(S.recapLabel(c.previousLabel!.name), S.recapLabel(c.label!.name), c.previousYear)),
        if (c.age != null && c.previousAge != null) line(S.recapAgeShift(c.age!, c.previousAge!, c.previousYear)),
        if (c.estimated)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Text(S.recapCompareEstimate, style: theme.bodySmall?.copyWith(color: p.text)),
          ),
      ],
    );
  }
}

class _ChangeCard extends StatelessWidget {
  const _ChangeCard({required this.label, required this.value, required this.change});

  final String label;
  final String value;
  final RecapChange change;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final shown = S.recapChange(change.percent, change.direction);
    return Semantics(
      container: true,
      label: '$value, ${S.recapChangeSay(label, change.percent, change.direction)}',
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
                const SizedBox(height: 2),
                Text(
                  shown,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.bodySmall?.copyWith(color: p.text),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The listening of each year, a bar per year (for "All time", when there is more than one year).
class RecapYearsChart extends StatelessWidget {
  const RecapYearsChart({super.key, required this.totals});

  /// (year, ms), the oldest first.
  final List<(int, int)> totals;

  @override
  Widget build(BuildContext context) {
    return RecapBars(
      values: [for (final (_, ms) in totals) ms],
      labels: [for (final (year, _) in totals) '$year'],
      labelPerBar: true,
      semanticsLabel: S.recapChartYears([for (final (y, ms) in totals) '$y ${S.recapTime(ms)}'].join(', ')),
    );
  }
}
