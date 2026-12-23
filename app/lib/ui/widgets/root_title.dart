import 'package:flutter/material.dart';

import '../../theme/theme.dart';
import '../home_shell.dart';
import 'motion.dart';

/// The first page of a tab, whose large title scrolls away with the page: its name comes back small, in the middle of the
/// top, as in Apple's apps. What scrolls under it fades into the page, with no strip of glass and no line there (a strip
/// was tried and looked heavy).
///
/// Under the tabs at the top of a tablet only the fade: the lit tab is the name there, but the clock over them is not to
/// stand on the pictures that scroll by.
class RootTitle extends StatefulWidget {
  const RootTitle({
    super.key,
    required this.title,
    this.end = 72,
    required this.child,
  });

  final String title;

  /// The room the buttons pinned at the right take: a name in the middle that would touch them stands left of it.
  final double end;

  /// The page: what scrolls, without the buttons pinned over it, which stay above the fade.
  final Widget child;

  /// How far the page has scrolled when its large title is gone under the top.
  static const after = 44.0;

  /// Height of the small title, under the status bar.
  static const height = 44.0;

  @override
  State<RootTitle> createState() => _RootTitleState();
}

class _RootTitleState extends State<RootTitle> {
  bool _past = false;

  bool _scrolled(ScrollNotification n) {
    // The rows of covers that scroll sideways inside the page are not the page
    if (n.depth == 0 && n.metrics.axis == Axis.vertical) {
      final past = n.metrics.pixels > RootTitle.after;
      if (past != _past) setState(() => _past = past);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final page = NotificationListener<ScrollNotification>(
      onNotification: _scrolled,
      child: widget.child,
    );
    final layout = HomeShell.layoutOf(context);
    if (layout == ShellLayout.rail) return page;
    final named = layout != ShellLayout.tabs;
    final p = context.palette;
    final top = MediaQuery.paddingOf(context).top;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        page,
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          // What the tabs take is in the padding of the page already
          height: named ? top + RootTitle.height : top,
          child: IgnorePointer(
            child: AnimatedSwitcher(
              duration: Motion.of(context, Motion.short),
              // Not there until it is wanted: the name is on the page once, for a screen reader too
              child: _past
                  ? DecoratedBox(
                      key: ValueKey(named ? 'small-title' : 'top-fade'),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: named ? const [0, 0.75, 1] : const [0, 0.35, 1],
                          colors: [
                            p.base,
                            p.base.withValues(alpha: 0.94),
                            p.base.withValues(alpha: 0),
                          ],
                        ),
                      ),
                      child: !named ? const SizedBox.expand() : Padding(
                        padding: EdgeInsets.only(top: top, left: 16),
                        child: NavigationToolbar(
                          middleSpacing: 12,
                          trailing: SizedBox(width: widget.end),
                          middle: MediaQuery.withClampedTextScaling(
                            maxScaleFactor: 1.3,
                            child: Text(
                              widget.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                        ),
                      ),
                    )
                  : const SizedBox.expand(),
            ),
          ),
        ),
      ],
    );
  }
}
