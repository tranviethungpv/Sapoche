import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/ui/widgets/cover_tone.dart';

/// A [width] x [height] picture, [top] above its last [bottomRows] rows and [bottom] in them.
Uint8List picture(int width, int height, Color top, Color bottom, {int bottomRows = 2}) {
  final rgba = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    final c = y >= height - bottomRows ? bottom : top;
    for (var x = 0; x < width; x++) {
      final i = (y * width + x) * 4;
      rgba[i] = (c.r * 255).round();
      rgba[i + 1] = (c.g * 255).round();
      rgba[i + 2] = (c.b * 255).round();
      rgba[i + 3] = (c.a * 255).round();
    }
  }
  return rgba;
}

double contrastWithWhite(Color c) => 1.05 / (c.computeLuminance() + 0.05);

void main() {
  group('The tone of a cover', () {
    test('is the colour of its bottom edge, not of the rest of it', () {
      final rgba = picture(16, 16, const Color(0xFF00FF00), const Color(0xFF2040A0));
      expect(CoverTone.edgeOf(rgba, 16, 16), const Color(0xFF2040A0));
    });

    test('of a wide picture is read in the square the cover shows of it', () {
      // 32 x 18: the left and right sevenths are red, the middle square is blue
      final rgba = picture(32, 18, const Color(0xFF2040A0), const Color(0xFF2040A0), bottomRows: 0);
      for (var y = 0; y < 18; y++) {
        for (final x in [0, 1, 2, 3, 4, 5, 6, 25, 26, 27, 28, 29, 30, 31]) {
          final i = (y * 32 + x) * 4;
          rgba
            ..[i] = 255
            ..[i + 1] = 0
            ..[i + 2] = 0;
        }
      }
      expect(CoverTone.edgeOf(rgba, 32, 18), const Color(0xFF2040A0));
    });

    test('is nothing when the picture is see-through', () {
      final rgba = picture(8, 8, const Color(0x00000000), const Color(0x00000000));
      expect(CoverTone.edgeOf(rgba, 8, 8), isNull);
    });

    test('is deepened until white words read on it, and its hue is kept', () {
      for (final colour in const [Color(0xFFFFE4EC), Color(0xFFF2C14E), Color(0xFFFFFFFF), Color(0xFF7FB3FF)]) {
        final deep = CoverTone.deepForWhite(colour);
        expect(contrastWithWhite(deep), greaterThanOrEqualTo(4.5), reason: '$colour');
        if (HSLColor.fromColor(colour).saturation > 0) {
          expect(HSLColor.fromColor(deep).hue, closeTo(HSLColor.fromColor(colour).hue, 2));
        }
      }
    });

    test('of a cover already deep enough is left as it is', () {
      expect(CoverTone.deepForWhite(const Color(0xFF1A2440)), const Color(0xFF1A2440));
    });
  });
}
