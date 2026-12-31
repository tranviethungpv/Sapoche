import 'package:flutter/material.dart';

import '../home_shell.dart';
import 'motion.dart';
import 'under_bar_fade.dart';

/// The first page of a tab, whose large title scrolls away with the page: its name comes back small, in the middle of the
/// top, as in Apple's apps. What scrolls under it melts away ([TopFade]) with no strip of glass and no line there (a
/// strip was tried and looked heavy), so that the glow behind the page ([AmbientBackdrop]) stays whole.
///
/// Under the tabs at the top of a tablet only the fade: the lit tab is the name there, but the clock over them is not to
/// stand on the pictures that scroll by.
class RootTitle extends StatelessWidget {
  const RootTitle({
    super.key,
    required this.title,
    this.end = 72,
    this.away = false,
    required this.child,
  });

  /// Whether the small title makes way for what else is in its place.
  final bool away;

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
  Widget build(BuildContext context) {
    final layout = HomeShell.layoutOf(context);
    return SmallTitle(
      // Kept beside the sidebar too, so that a page turned while it is scrolled knows that it is
      shown: layout != ShellLayout.rail,
      title: layout == ShellLayout.tabs ? null : title,
      top: MediaQuery.paddingOf(context).top,
      after: after,
      height: height,
      end: end,
      away: away,
      child: child,
    );
  }
}

/// A page whose large title scrolls away with it ([child], which scrolls): the [title] comes back small in the middle of
/// the top once it has gone [after] so far, and what scrolls under it melts away. With no [title] only the melting.
class SmallTitle extends StatefulWidget {
  const SmallTitle({
    super.key,
    required this.title,
    required this.top,
    required this.after,
    required this.height,
    this.start = 0,
    this.end = 0,
    this.shown = true,
    this.away = false,
    required this.child,
  });

  /// See [RootTitle.away].
  final bool away;

  /// False to only follow the page.
  final bool shown;

  final String? title;

  /// What the status bar takes at the top of the page, which goes up under it.
  final double top;
  final double after;

  /// Height of the small title, under the status bar.
  final double height;

  /// The room that buttons pinned at the left and the right of the title take.
  final double start;
  final double end;

  final Widget child;

  @override
  State<SmallTitle> createState() => _SmallTitleState();
}

class _SmallTitleState extends State<SmallTitle> {
  bool _past = false;
  final _strength = ValueNotifier(0.0);

  /// How far before [SmallTitle.after] what is under the top begins to melt.
  static const _run = 32.0;

  @override
  void dispose() {
    _strength.dispose();
    super.dispose();
  }

  bool _scrolled(ScrollNotification n) {
    // The rows of covers that scroll sideways inside the page are not the page
    if (n.depth == 0 && n.metrics.axis == Axis.vertical) {
      _strength.value = ((n.metrics.pixels - widget.after + _run) / _run)
          .clamp(0.0, 1.0);
      final past = n.metrics.pixels > widget.after;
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
    if (!widget.shown) return page;
    final title = widget.title;
    final top = widget.top;
    final height = title == null ? top : top + widget.height;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        TopFade(
          strength: _strength,
          // Gone where the words of the name end, and whole only a little below the bar: a row was read through the name
          gone: height * (title == null ? 0.5 : 0.86),
          whole: height + (title == null ? 16 : 20),
          child: page,
        ),
        if (title != null)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: height,
            child: IgnorePointer(
              child: AnimatedSwitcher(
                duration: Motion.of(context, Motion.short),
                // Not there until it is wanted: the name is on the page once, for a screen reader too
                child: _past && !widget.away
                    ? Padding(
                        key: const ValueKey('small-title'),
                        padding: EdgeInsets.only(top: top, left: 16),
                        child: NavigationToolbar(
                          middleSpacing: 12,
                          leading: widget.start == 0
                              ? null
                              : SizedBox(width: widget.start),
                          trailing: SizedBox(width: widget.end),
                          middle: MediaQuery.withClampedTextScaling(
                            maxScaleFactor: 1.3,
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleMedium,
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
