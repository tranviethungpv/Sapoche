import 'package:flutter/material.dart';

/// Clips [child] to its own box with the height cut down to a whole number of device pixels, and [trim] pixels more. A
/// mask over a box that ends part-way through a pixel row (a tablet whose pixel ratio is not a whole number, or a box
/// that stands at a half pixel) leaves that row partly unmasked, and what is under the mask shows in it as a thin line
/// across the box; with nothing drawn in the last rows there is no line. With [axis] horizontal it is the width that is
/// cut, for a mask that melts away at the box's right edge; with [sides] its left and right edges lose [trim] pixels too,
/// for one that melts at its foot and both sides.
class WholePixelClip extends StatelessWidget {
  const WholePixelClip({
    super.key,
    required this.child,
    this.trim = 2,
    this.axis = Axis.vertical,
    this.sides = false,
  });

  final Widget child;

  /// How many device pixels are left undrawn at the foot (or the right edge), over the one a part row can cost.
  final int trim;

  final Axis axis;
  final bool sides;

  @override
  Widget build(BuildContext context) => ClipRect(
    clipper: _Whole(MediaQuery.devicePixelRatioOf(context), trim, axis, sides),
    child: child,
  );
}

class _Whole extends CustomClipper<Rect> {
  const _Whole(this.scale, this.trim, this.axis, this.sides);

  final double scale;
  final int trim;
  final Axis axis;
  final bool sides;

  double _cut(double extent) =>
      (((extent * scale).floor() - trim) / scale).clamp(0.0, extent);

  @override
  Rect getClip(Size size) => axis == Axis.vertical
      ? Rect.fromLTRB(
          sides ? trim / scale : 0,
          0,
          sides ? _cut(size.width) : size.width,
          _cut(size.height),
        )
      : Rect.fromLTWH(0, 0, _cut(size.width), size.height);

  @override
  bool shouldReclip(_Whole old) =>
      old.scale != scale ||
      old.trim != trim ||
      old.axis != axis ||
      old.sides != sides;
}
