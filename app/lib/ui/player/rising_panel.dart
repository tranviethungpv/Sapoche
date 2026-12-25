import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';

import 'player_motion.dart';

/// A page that comes up from the foot of the player over its face, which stays as it is under it, and goes back down the
/// way it came: a touch on its way out, or a finger pulling it down, also from the top of a list in it. Out of sight it
/// is not built. At the lighter levels of motion it fades in its place, and follows a finger all the same.
class RisingPanel extends StatefulWidget {
  const RisingPanel({
    super.key,
    required this.open,
    required this.onClose,
    required this.child,
    this.gap = 0,
  });

  final bool open;
  final VoidCallback onClose;
  final Widget child;

  /// How much of the face stays in view over it, darkened; a touch there closes the page.
  final double gap;

  @override
  State<RisingPanel> createState() => _RisingPanelState();
}

class _RisingPanelState extends State<RisingPanel>
    with SingleTickerProviderStateMixin {
  /// How far up it is, 0 out of sight to 1 in its place.
  late final _at = AnimationController(
    vsync: this,
    value: widget.open ? 1 : 0,
  );

  /// Whether a finger moves it, and whether it still goes on from where a finger left it: it then slides at any level.
  bool _pulling = false, _pulled = false;

  /// Whether that finger is on a list in the page. The lyrics also scroll by themselves, whatever a finger does elsewhere.
  bool _byList = false;
  double _height = 1;

  late final _physics = PullPhysics(blocked: () => _byList);

  @override
  void didUpdateWidget(RisingPanel old) {
    super.didUpdateWidget(old);
    if (widget.open != old.open) _settle();
  }

  @override
  void dispose() {
    _at.dispose();
    super.dispose();
  }

  void _settle() {
    final level = PlayerMotion.of(context);
    final slides = level == PlayerMotionLevel.full || _pulled;
    final time = level == PlayerMotionLevel.none
        ? Duration.zero
        : slides
        ? const Duration(milliseconds: PlayerMotion.coverMs)
        : const Duration(milliseconds: PlayerMotion.fadeMs);
    _at
        .animateTo(
          widget.open ? 1 : 0,
          duration: time,
          curve: slides ? const CoverSpring() : Curves.linear,
        )
        .whenComplete(() => _pulled = false);
  }

  void _begin() {
    _at.stop();
    _pulling = _pulled = true;
  }

  void _drag(double dy) => _at.value -= dy / _height;

  void _end(double velocity) {
    if (!_pulling) return;
    _pulling = _byList = false;
    if (velocity > 700 || velocity > -300 && _at.value < 0.75) {
      widget.onClose();
    } else {
      _settle();
    }
  }

  /// What a drag down still asks for at the top of a list is the page's own movement.
  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    if (n is OverscrollNotification &&
        n.dragDetails != null &&
        (n.overscroll < 0 || _byList)) {
      if (!_byList) _begin();
      _byList = true;
      _drag(-n.overscroll);
      // All the way up again and the finger still going up: the list is its own again
      if (n.overscroll > 0 && _at.value >= 1) _end(0);
    } else if (n is ScrollEndNotification && _byList) {
      _end(n.dragDetails?.primaryVelocity ?? 0);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final page = RepaintBoundary(
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(
          context,
        ).copyWith(physics: _physics, overscroll: false),
        child: NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: GestureDetector(
            dragStartBehavior: DragStartBehavior.down,
            onVerticalDragStart: (_) => _begin(),
            onVerticalDragUpdate: (d) => _drag(d.delta.dy),
            onVerticalDragEnd: (d) => _end(d.primaryVelocity ?? 0),
            onVerticalDragCancel: () => _end(0),
            child: widget.child,
          ),
        ),
      ),
    );
    final slides = PlayerMotion.of(context) == PlayerMotionLevel.full;
    return LayoutBuilder(
      builder: (context, box) {
        _height = box.maxHeight - widget.gap;
        return AnimatedBuilder(
          animation: _at,
          child: page,
          builder: (context, page) {
            final at = _at.value;
            if (at == 0 && !widget.open) return const SizedBox.shrink();
            final moves = slides || _pulled;
            return IgnorePointer(
              ignoring: !widget.open,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // What is under it is not for a screen reader while it is open
                  if (widget.open) const BlockSemantics(child: SizedBox.expand()),
                  if (widget.gap > 0)
                    ExcludeSemantics(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: widget.onClose,
                        child: ColoredBox(
                          color: Colors.black.withValues(alpha: 0.5 * at),
                        ),
                      ),
                    ),
                  Positioned(
                    top: widget.gap,
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Transform.translate(
                      offset: Offset(0, moves ? (1 - at) * _height : 0),
                      child: Opacity(opacity: moves ? 1 : at, child: page),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

/// Scrolling that clamps at both ends, and that while the page it is in is being pulled down refuses every movement: it
/// all comes back as overscroll, which the page turns into its own movement.
class PullPhysics extends ClampingScrollPhysics {
  const PullPhysics({required this.blocked, super.parent});

  final bool Function() blocked;

  @override
  PullPhysics applyTo(ScrollPhysics? ancestor) =>
      PullPhysics(blocked: blocked, parent: buildParent(ancestor));

  @override
  double applyBoundaryConditions(ScrollMetrics position, double value) =>
      blocked()
      ? value - position.pixels
      : super.applyBoundaryConditions(position, value);
}
