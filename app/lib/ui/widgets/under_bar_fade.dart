import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'play_row.dart';
import 'title_on_scroll.dart';

/// Melts what scrolls up under the bar of a page away before it reaches the page's name and the clock, as the soft edge
/// of Apple's lists does. The bars of these pages have no ground of their own, so without it the rows are read through
/// the name. What is behind the list (the colours of the cover) shows through, with no veil of another colour on it.
///
/// Goes around the scrolling body of a [Scaffold]. Where the body goes up behind the bar, it is gone from the middle of
/// the bar up; where it ends below the bar, only the hard line it would be cut off with is softened. Nothing is masked,
/// and no layer is made, until the page has scrolled to where [TitleOnScroll] brings the name in.
class UnderBarFade extends StatefulWidget {
  const UnderBarFade({super.key, required this.child});

  final Widget child;

  /// How far before [TitleOnScroll.after] the fade begins to come in.
  static const _run = 60.0;

  @override
  State<UnderBarFade> createState() => _UnderBarFadeState();
}

class _UnderBarFadeState extends State<UnderBarFade> {
  final _strength = ValueNotifier(0.0);

  bool _scrolled(ScrollNotification n) {
    if (n.depth == 0 && n.metrics.axis == Axis.vertical) {
      const from = TitleOnScroll.after - UnderBarFade._run;
      _strength.value = ((n.metrics.pixels - from) / UnderBarFade._run).clamp(
        0.0,
        1.0,
      );
    }
    return false;
  }

  @override
  void dispose() {
    _strength.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Behind a bar the Scaffold tells its body how much of its top is under it
    final bar = MediaQuery.paddingOf(context).top;
    return NotificationListener<ScrollNotification>(
      onNotification: _scrolled,
      child: TopFade(
        strength: _strength,
        gone: bar > 0 ? bar - RoundBackButton.barHeight / 4 : 0,
        whole: bar + 16,
        child: widget.child,
      ),
    );
  }
}

/// [child] with its top melted away as far as [strength] says.
class TopFade extends SingleChildRenderObjectWidget {
  const TopFade({
    super.key,
    required this.strength,
    required this.gone,
    required this.whole,
    super.child,
  });

  final ValueNotifier<double> strength;

  /// Down to here nothing is left of the list, and from [whole] on it is all there.
  final double gone;
  final double whole;

  @override
  RenderUnderBarFade createRenderObject(BuildContext context) =>
      RenderUnderBarFade(strength, gone, whole);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderUnderBarFade renderObject,
  ) => renderObject
    ..gone = gone
    ..whole = whole;
}

/// Masks its child only while there is something to mask, and follows the scrolling without building anything again.
class RenderUnderBarFade extends RenderProxyBox {
  RenderUnderBarFade(this._strength, this._gone, this._whole);

  final ValueNotifier<double> _strength;
  bool _masks = false;

  double _gone;
  set gone(double value) {
    if (value == _gone) return;
    _gone = value;
    markNeedsPaint();
  }

  double _whole;
  set whole(double value) {
    if (value == _whole) return;
    _whole = value;
    markNeedsPaint();
  }

  /// How much is left of the list at [y] from its top, for tests.
  @visibleForTesting
  double leftAt(double y) =>
      1 -
      _strength.value * (1 - ((y - _gone) / (_whole - _gone)).clamp(0.0, 1.0));

  void _changed() {
    final masks = _strength.value > 0;
    if (masks != _masks) {
      _masks = masks;
      markNeedsCompositingBitsUpdate();
    }
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _strength.addListener(_changed);
    _masks = _strength.value > 0;
  }

  @override
  void detach() {
    _strength.removeListener(_changed);
    super.detach();
  }

  @override
  bool get alwaysNeedsCompositing => child != null && _masks;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_masks || child == null || size.isEmpty) {
      layer = null;
      super.paint(context, offset);
      return;
    }
    final top = Color.fromRGBO(255, 255, 255, 1 - _strength.value);
    final mask = (layer as ShaderMaskLayer?) ?? ShaderMaskLayer();
    layer = mask
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [top, top, Colors.white, Colors.white],
        stops: [
          0.0,
          (_gone / size.height).clamp(0.0, 1.0),
          (_whole / size.height).clamp(0.0, 1.0),
          1.0,
        ],
      ).createShader(Offset.zero & size)
      // A little over the sides, which may stand part-way through a pixel beside the sidebar
      ..maskRect = Rect.fromLTRB(
        offset.dx - 1,
        offset.dy,
        offset.dx + size.width + 1,
        offset.dy + size.height,
      )
      ..blendMode = BlendMode.dstIn;
    context.pushLayer(mask, super.paint, offset);
  }
}
