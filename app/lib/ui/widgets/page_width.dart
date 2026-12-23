import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/theme.dart';

/// How far from the left edge of the window the pages of a tab begin: the width of the rail or the sidebar, which the
/// pages are drawn beside, and the notch or the system's bar at that side. A page with a backdrop of its own (an
/// album's) paints it across the whole window, under the sidebar's glass and under the notch, and keeps its content
/// clear of this inset. [right] is the same for the other side, where there is only a notch or a bar.
class SideInset extends InheritedWidget {
  const SideInset({
    super.key,
    required this.left,
    this.right = 0,
    this.gap = 0,
    required super.child,
  });

  final double left;
  final double right;

  /// What a page of cards and lists leaves empty beside a sidebar, over its own padding. A page whose picture begins at
  /// the edge of the sidebar (an artist's) does without ([flushOf]).
  final double gap;

  static SideInset? _of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SideInset>();

  static double of(BuildContext context) => _of(context)?.left ?? 0;

  /// What a page pads itself by at the two sides, to leave the rail and the notch clear.
  static EdgeInsets paddingOf(BuildContext context) =>
      flushOf(context) + EdgeInsets.only(left: _of(context)?.gap ?? 0);

  /// The same, right up to them.
  static EdgeInsets flushOf(BuildContext context) {
    final inset = _of(context);
    return EdgeInsets.only(left: inset?.left ?? 0, right: inset?.right ?? 0);
  }

  @override
  bool updateShouldNotify(SideInset old) =>
      left != old.left || right != old.right || gap != old.gap;
}

/// Keeps the first page of a tab to a readable width in a big window, in the middle of what the sidebar leaves, so that
/// a list of songs is not stretched across a screen of 1600 dp. The backdrop behind it still fills the window.
class PageWidth extends StatelessWidget {
  const PageWidth({super.key, required this.child});

  final Widget child;

  static const max = 1180.0;

  @override
  Widget build(BuildContext context) => Padding(
    padding: SideInset.paddingOf(context),
    child: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: max),
        child: child,
      ),
    ),
  );
}

/// How a page with a cover and a list of songs is laid out in a wide window, as Apple Music's web page is: one row at
/// the top with the cover and what is said of it, and the list across the whole page under it, with a line between its
/// rows.
abstract final class WidePage {
  /// From this width; narrower, the page is one column.
  static const least = 720.0;

  /// From this width the cover is larger and the page keeps a little clear of its edges.
  static const large = 880.0;

  /// The page does not get wider than this, in the middle of a wider window.
  static const max = 1500.0;

  static bool fits(double width) => width >= least;

  /// What is left empty at each side of a page [width] wide, besides the padding its rows have.
  static double gutter(double width) =>
      width < large ? 0 : math.max(12, (width - max) / 2);

  static double cover(double width) => width < large ? 232 : 270;
}

/// A row of a list with the thin line under it that the lists of a wide page have; [child] alone when not [on].
class RowLine extends StatelessWidget {
  const RowLine({super.key, required this.on, required this.child});

  final bool on;
  final Widget child;

  /// The line over the first row.
  static Widget top(BuildContext context) => Divider(
    height: 1,
    thickness: 1,
    indent: inset,
    endIndent: inset,
    color: context.palette.separator,
  );

  /// Where the rows begin, and so the lines.
  static const inset = 20.0;

  @override
  Widget build(BuildContext context) => on
      ? CustomPaint(
          foregroundPainter: _LinePainter(context.palette.separator),
          child: child,
        )
      : child;
}

class _LinePainter extends CustomPainter {
  const _LinePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRect(
    Rect.fromLTRB(
      RowLine.inset,
      size.height - 1,
      size.width - RowLine.inset,
      size.height,
    ),
    Paint()..color = color,
  );

  @override
  bool shouldRepaint(_LinePainter old) => color != old.color;
}
