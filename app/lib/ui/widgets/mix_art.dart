import 'package:flutter/material.dart';

import '../../theme/theme.dart';

/// The colour of a card of "Made for you", drawn on the phone from nothing but its place in the row (Apple Music iOS 27
/// draws its own mixes this way): soft patches of colour run into one another on a deep ground, one of them always the
/// accent of the app. Under the covers of the card it is the band its words stand on; where the songs have no picture
/// it is the whole card, with the sign of the kind of list ([glyph]) large and faint.
///
/// Every colour is kept deep enough for white words to read on it ([colorsFor]).
class MixArt extends StatelessWidget {
  const MixArt({super.key, required this.seed, this.glyph});

  /// Which colours: a different ground for each place in the row (they come round after six).
  final int seed;
  final IconData? glyph;

  /// The hues of the grounds, one after the other, the pink of the app first: jewel colours only, no orange or amber,
  /// which go brown when they are made deep enough for white words.
  static const _hues = [338.0, 274.0, 212.0, 166.0, 8.0, 300.0];

  /// Where the three patches sit, as fractions of the width and height; one of three, so that cards side by side do
  /// not look stamped from one mould.
  static const _layouts = [
    [Offset(0.95, 0.05), Offset(0.10, 0.45), Offset(0.70, 0.85)],
    [Offset(0.15, 0.10), Offset(0.90, 0.50), Offset(0.30, 0.95)],
    [Offset(0.55, 0.00), Offset(0.00, 0.80), Offset(1.00, 0.75)],
  ];

  /// The ground and the three patches for [seed], the first patch from [accent]. Each is as deep as white words need
  /// to read on it at 4.5:1, so that no place on the card is too light, whatever accent the person chose. The second
  /// patch leans 40 degrees off the ground, the other way when that would be an orange or a yellow (they go brown and olive when deepened).
  static List<Color> colorsFor(int seed, Color accent) {
    final hue = _hues[(seed - 1) % _hues.length];
    var lean = (hue + 40) % 360;
    if (lean > 10 && lean < 100) lean = (hue - 40) % 360;
    Color readable(HSLColor c, double lightness) {
      final vivid = c.withSaturation(c.saturation.clamp(0.6, 0.85));
      var l = lightness;
      var color = vivid.withLightness(l).toColor();
      while (1.05 / (color.computeLuminance() + 0.05) < 4.5 && l > 0.1) {
        l -= 0.02;
        color = vivid.withLightness(l).toColor();
      }
      return color;
    }

    HSLColor of(double h) => HSLColor.fromAHSL(1, h, 0.7, 0.3);
    return [
      readable(of(hue), 0.24),
      readable(HSLColor.fromColor(accent), 0.42),
      readable(of(lean), 0.38),
      readable(of(hue), 0.36),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colors = colorsFor(seed, context.palette.primary);
    return CustomPaint(
      painter: _Mesh(
        ground: colors.first,
        patches: colors.sublist(1),
        at: _layouts[(seed - 1) % _layouts.length],
        glyph: glyph,
      ),
    );
  }
}

class _Mesh extends CustomPainter {
  const _Mesh({
    required this.ground,
    required this.patches,
    required this.at,
    required this.glyph,
  });

  final Color ground;
  final List<Color> patches;
  final List<Offset> at;
  final IconData? glyph;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = ground);
    final reach = size.longestSide * 0.62;
    for (final (i, color) in patches.indexed) {
      final centre = Offset(at[i].dx * size.width, at[i].dy * size.height);
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = RadialGradient(
            colors: [color, color.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: centre, radius: reach)),
      );
    }
    final glyph = this.glyph;
    if (glyph == null) return;
    // The sign is part of the picture, not words: painted, so that nothing reads it or counts it as text
    final side = size.shortestSide;
    final sign = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(glyph.codePoint),
        style: TextStyle(
          fontFamily: glyph.fontFamily,
          package: glyph.fontPackage,
          fontSize: side * 0.86,
          height: 1,
          color: Colors.white.withValues(alpha: 0.18),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    sign.paint(canvas, Offset(size.width + side * 0.14 - sign.width, -side * 0.06));
    sign.dispose();
  }

  @override
  bool shouldRepaint(_Mesh old) =>
      old.ground != ground ||
      old.at != at ||
      old.glyph != glyph ||
      !_same(old.patches, patches);

  static bool _same(List<Color> a, List<Color> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
