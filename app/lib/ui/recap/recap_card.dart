import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../data/app_log.dart';
import '../../data/recap/recap_controller.dart';
import '../../strings.dart';
import '../../theme/theme.dart';
import '../scope.dart';
import '../widgets/glass.dart';
import '../widgets/motion.dart';
import 'recap_page.dart';

/// The clock the card reads; a test sets it to a day.
@visibleForTesting
DateTime Function() recapCardNow = DateTime.now;

/// The card on the home page that offers the Recap: from 1 December to 15 January the year, and on the first three days of
/// every month the month before. Not there when the person has put it away for that moment, when nothing is being
/// recorded, or when there is not yet enough heard for a story: it would say that the year is ready after one song.
class RecapHomeCard extends StatefulWidget {
  const RecapHomeCard({super.key});

  @override
  State<RecapHomeCard> createState() => _RecapHomeCardState();
}

class _RecapHomeCardState extends State<RecapHomeCard> {
  /// The moment, the last listen and the clearings of the statistics that were looked at: only another one can change the answer.
  (String, DateTime?, int)? _looked;

  Future<void> _look(RecapMoment moment, DateTime today) async {
    final scope = AppScope.of(context);
    final (library, settings) = (scope.library, scope.settings);
    // Days that are over have all their listens
    final last = moment.year == today.year && moment.isYear ? library.recent.first.at : null;
    final look = (moment.key, last, library.recapClears);
    if (_looked == look) return;
    _looked = look;
    try {
      final enough = await recapEnough(await library.recapRows(), moment.range, blocked: library.blocked, thisYear: today.year);
      AppLog.d('recap', 'home card ${moment.key}: ${enough ? 'enough to offer it' : 'not enough heard yet'}');
      settings.setRecapCardReady(moment.key, enough);
    } on Object catch (e) {
      AppLog.w('recap', 'home card: could not tell whether there is enough: ${AppLog.describe(e)}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([scope.settings, scope.library]),
      builder: (context, _) {
        final today = recapCardNow();
        final moment = RecapMoment.at(today);
        if (moment == null) return const SizedBox.shrink();
        final offered = !scope.settings.recapCardHidden(moment.key) && scope.library.recapRecording && scope.library.recent.isNotEmpty;
        final ready = scope.settings.recapCardReady(moment.key);
        if (offered && (!ready || scope.library.recapClears > 0)) unawaited(_look(moment, today));
        final p = context.palette;
        final theme = Theme.of(context).textTheme;
        // From 1 January the numbers of the year are all there are: the card says it is the whole year
        final title = !moment.isYear
            ? S.recapCardTitleMonth(moment.year, moment.month!)
            : today.year > moment.year
            ? S.recapCardTitleFull(moment.year)
            : S.recapCardTitleYear;
        final card = Padding(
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
        return Reveal(shown: offered && ready, axis: Axis.vertical, onGlass: true, child: card);
      },
    );
  }
}
