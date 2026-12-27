import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Lets [child] through by the alpha of a gradient, as a [ShaderMask] with [BlendMode.dstIn] does, with no line at its
/// edges. A [ShaderMask] covers its box and no more, while the layer it masks is rounded out to whole device pixels: a
/// box that ends the least bit past a pixel row (a height floored to pixels is one, once it is divided and multiplied by
/// the pixel ratio) leaves that row unmasked, and it shows at full strength as a line across the picture. Impeller does
/// so, Skia does not. Here the mask goes over the box by [_over] on every side; the gradient stays where the box is and
/// its end colours carry on past it.
///
/// Use this and not a [ShaderMask] for anything that fades out.
class FadeMask extends SingleChildRenderObjectWidget {
  const FadeMask({super.key, required this.shaderCallback, required Widget super.child});

  /// Makes the mask for the box it is given, which does not start at zero: hand it to `createShader` as it is.
  final ShaderCallback shaderCallback;

  @override
  RenderFadeMask createRenderObject(BuildContext context) => RenderFadeMask(shaderCallback);

  @override
  void updateRenderObject(BuildContext context, RenderFadeMask renderObject) => renderObject.shaderCallback = shaderCallback;
}

class RenderFadeMask extends RenderProxyBox {
  RenderFadeMask(this._shaderCallback);

  /// More than one device pixel on any screen.
  static const _over = 2.0;

  ShaderCallback _shaderCallback;
  set shaderCallback(ShaderCallback value) {
    if (value == _shaderCallback) return;
    _shaderCallback = value;
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => child != null;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null || size.isEmpty) {
      layer = null;
      return;
    }
    layer = pushFadeMask(context, offset, size, _shaderCallback, super.paint, layer as ShaderMaskLayer?);
  }

  /// Paints what [painter] does under the mask, for a render object that is masked only some of the time.
  static ShaderMaskLayer pushFadeMask(
    PaintingContext context,
    Offset offset,
    Size size,
    ShaderCallback shaderCallback,
    PaintingContextCallback painter,
    ShaderMaskLayer? old,
  ) {
    final mask = (old ?? ShaderMaskLayer())
      // The shader's zero is the corner of the mask, not of the box
      ..shader = shaderCallback(const Offset(_over, _over) & size)
      ..maskRect = (offset & size).inflate(_over)
      ..blendMode = BlendMode.dstIn;
    context.pushLayer(mask, painter, offset);
    return mask;
  }
}
