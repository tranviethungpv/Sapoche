import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/ui/widgets/fade_mask.dart';

void main() {
  // Owner 2026-12-27: a line one pixel high across the full cover, where the blur under the status bar ends. Only Impeller
  // draws it, so `tool/check.sh dart` runs this file on it as well (`--enable-impeller`)
  testWidgets('no pixel row past the end of a fade is left unmasked, whatever the pixel ratio', (tester) async {
    addTearDown(tester.view.reset);
    for (final ratio in [1.7125, 2.0, 2.625, 2.8125, 3.0, 3.5, 3.75, 4.0]) {
      // The second at 3.5 is the owner's phone: a status bar of 102 pixels
      for (final top in [24.0, 102 / ratio, 131 / ratio]) {
        for (final shift in [0.0, 0.3]) {
          tester.view.devicePixelRatio = ratio;
          tester.view.physicalSize = const Size(200, 700);
          final key = GlobalKey();
          final height = ((top + 40) * ratio).floor() / ratio;
          await tester.pumpWidget(
            RepaintBoundary(
              key: key,
              child: ColoredBox(
                color: Colors.black,
                child: Stack(
                  textDirection: TextDirection.ltr,
                  children: [
                    Positioned(
                      left: 0,
                      right: 0,
                      top: shift,
                      height: height,
                      child: FadeMask(
                        shaderCallback: const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0xFF000000), Color(0x00000000)],
                        ).createShader,
                        child: ClipRect(
                          child: OverflowBox(
                            alignment: Alignment.topCenter,
                            minHeight: 170,
                            maxHeight: 170,
                            child: ImageFiltered(
                              imageFilter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12, tileMode: TileMode.clamp),
                              child: const ColoredBox(color: Colors.white, child: SizedBox.expand()),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
          final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          await tester.runAsync(() async {
            final picture = await boundary.toImage(pixelRatio: ratio);
            final bytes = (await picture.toByteData())!;
            int at(int y) => bytes.getUint8((y * picture.width + 20) * 4);
            final end = ((shift + height) * ratio).round();
            expect(at((end / 2).round()), closeTo(128, 6), reason: 'half way at $ratio, $top, $shift');
            for (var y = end - 1; y < end + 4; y++) {
              expect(at(y), lessThan(8), reason: 'row $y of $end at $ratio, $top, $shift');
            }
            picture.dispose();
          });
        }
      }
    }
  });

  // Any mask of Flutter's own can leave the line. The one in the shimmer only tints, over the same shapes
  test('every mask in the app is a FadeMask', () {
    const tints = 'lib/ui/widgets/shimmer.dart';
    const own = 'lib/ui/widgets/fade_mask.dart';
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final path = file.path.replaceAll(r'\', '/');
      if (!path.endsWith('.dart') || path == tints || path == own) continue;
      expect(
        RegExp(r'\bShaderMask(Layer)?\(|\bRenderShaderMask\b').hasMatch(file.readAsStringSync()),
        isFalse,
        reason: '$path: use FadeMask, which leaves no line at its edges',
      );
    }
  });
}
