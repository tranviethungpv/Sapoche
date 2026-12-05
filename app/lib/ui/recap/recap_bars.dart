import 'package:flutter/material.dart';

import '../../theme/theme.dart';

/// A row of bars, one per value, as tall as the value is next to the largest. The chart has no touch to give: it says
/// what it shows in [semanticsLabel] (the numbers, which a screen reader reads in one go) and the bars are left out of the
/// tree of semantics.
class RecapBars extends StatelessWidget {
  const RecapBars({
    super.key,
    required this.values,
    required this.labels,
    required this.semanticsLabel,
    this.labelPerBar = false,
    this.height = 112,
    this.barColor,
    this.textColor,
    this.lineColor,
  });

  final List<int> values;

  /// What is written under the bars: one for each bar when [labelPerBar], otherwise a few, spread along the foot.
  final List<String> labels;
  final String semanticsLabel;
  final bool labelPerBar;
  final double height;

  /// Colours for a chart on a ground of its own (the Story's); the page's own colours when null.
  final Color? barColor;
  final Color? textColor;
  final Color? lineColor;

  /// The gap between two bars.
  static const _gap = 3.0;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final style = Theme.of(context).textTheme.labelMedium?.copyWith(color: textColor ?? p.textSecondary);
    final top = values.fold(0, (a, b) => b > a ? b : a);
    return Semantics(
      container: true,
      label: semanticsLabel,
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: height,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final (i, v) in values.indexed) ...[
                    if (i > 0) const SizedBox(width: _gap),
                    Expanded(
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: FractionallySizedBox(
                          heightFactor: top == 0 ? 0 : (v / top).clamp(v > 0 ? 0.03 : 0.0, 1.0),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: barColor ?? p.primary,
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                            ),
                            child: const SizedBox(width: double.infinity),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            // A baseline, so that a bar of nothing still has a place
            Container(height: 1.5, margin: const EdgeInsets.only(top: 2), color: lineColor ?? p.outline),
            const SizedBox(height: 4),
            if (labelPerBar)
              Row(
                children: [
                  for (final (i, text) in labels.indexed) ...[
                    if (i > 0) const SizedBox(width: _gap),
                    Expanded(child: FittedBox(fit: BoxFit.scaleDown, child: Text(text, style: style, maxLines: 1))),
                  ],
                ],
              )
            else
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                // The dates of a chart of days are long words in some languages: on a narrow phone with big text they shrink
                children: [
                  for (final text in labels) Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(text, style: style, maxLines: 1))),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
