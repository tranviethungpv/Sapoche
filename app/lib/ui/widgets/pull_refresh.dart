import 'package:flutter/cupertino.dart';

/// Pull the page down to load it again, as in Apple's apps: the page gives way under the finger and the spinner of iOS
/// comes in the gap. The first sliver of a page; [top] is the room the page leaves at its top (the status bar), which
/// the spinner stays clear of.
class PullRefresh extends StatelessWidget {
  const PullRefresh({super.key, required this.onRefresh, this.top = 0});

  final Future<void> Function() onRefresh;
  final double top;

  /// How far the page has to give way. More than Flutter's 100, which a page flung hard to its top bounces past
  /// (up to 120 at the speed a bounce takes over), and that is no pull.
  static const _trigger = 125.0;

  @override
  Widget build(BuildContext context) => CupertinoSliverRefreshControl(
    onRefresh: onRefresh,
    refreshTriggerPullDistance: _trigger,
    builder: (context, state, pulled, trigger, extent) => Transform.translate(
      offset: Offset(0, top),
      child: CupertinoSliverRefreshControl.buildRefreshIndicator(
        context,
        state,
        pulled,
        trigger,
        extent,
      ),
    ),
  );
}
