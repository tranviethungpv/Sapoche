import 'package:flutter/cupertino.dart' show CupertinoIcons;
import '../widgets/glass.dart';
import 'package:flutter/material.dart';

import '../../data/recap/recap_controller.dart';
import '../../strings.dart';
import '../../theme/theme.dart';
import '../scope.dart';
import 'recap_page.dart';

/// The clock the card reads; a test sets it to a day.
@visibleForTesting
DateTime Function() recapCardNow = DateTime.now;

/// The card on the home page that offers the Recap: from 1 December to 15 January the year, and on the first three days of
/// every month the month before. Not there when the person has put it away for that moment, when nothing is being
/// recorded, or when there is not yet a song heard.
class RecapHomeCard extends StatelessWidget {
  const RecapHomeCard({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([scope.settings, scope.library]),
      builder: (context, _) {
        final today = recapCardNow();
        final moment = RecapMoment.at(today);
        if (moment == null || scope.settings.recapCardHidden(moment.key) || !scope.library.recapRecording || scope.library.recent.isEmpty) {
          return const SizedBox.shrink();
        }
        final p = context.palette;
        final theme = Theme.of(context).textTheme;
        // From 1 January the numbers of the year are all there are: the card says it is the whole year
        final title = !moment.isYear
            ? S.recapCardTitleMonth(moment.year, moment.month!)
            : today.year > moment.year
            ? S.recapCardTitleFull(moment.year)
            : S.recapCardTitleYear;
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
          child: Glass(
            alone: true,
            tint: p.primaryContainer,
            borderRadius: BorderRadius.circular(SapocheTheme.artworkRadius),
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    key: const ValueKey('recap-card'),
                    onTap: () => moment.isYear && moment.year == today.year
                        ? openRecap(context)
                        : openRecap(
                            context,
                            period: RecapPeriod.custom,
                            range: moment.range,
                          ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 4, 14),
                      child: Row(
                        children: [
                          Icon(
                            Icons.insights_rounded,
                            size: 28,
                            color: p.primary,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.titleMedium?.copyWith(
                                    color: p.onPrimaryContainer,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  S.recapCardBody,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.bodyMedium?.copyWith(
                                    color: p.onPrimaryContainer,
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
                IconButton(
                  key: const ValueKey('recap-card-hide'),
                  tooltip: S.recapCardDismiss,
                  icon: Icon(CupertinoIcons.xmark, color: p.onPrimaryContainer),
                  onPressed: () => scope.settings.hideRecapCard(moment.key),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
