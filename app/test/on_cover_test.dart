import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/theme/accents.dart';
import 'package:sapoche/theme/palette.dart';
import 'package:sapoche/ui/cover_glow.dart';
import 'package:sapoche/ui/widgets/glass.dart';

import 'cover_glow_test.dart' show painted, solid;

/// WCAG 2.x contrast of [fg] drawn over [bg] (a see-through [fg] is mixed with it first, as it is on screen).
double contrast(Color fg, Color bg) {
  final top = Color.alphaBlend(fg, bg);
  final a = top.computeLuminance(), b = bg.computeLuminance();
  final hi = a > b ? a : b, lo = a > b ? b : a;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  /// What the full player lays down behind everything, of covers from black to white and of every hue at full strength,
  /// in each theme: every pixel of the picture the full cover stands on ([CoverGlow.render]), or for the cards the one
  /// colour at their top ([CoverGlow.groundOf]), which only goes on to a deeper (paler) one.
  Future<List<Color>> grounds({required bool light, bool cards = false}) async {
    final covers = <ui.Image>[
      for (final rgb in const [
        [0, 0, 0],
        [255, 255, 255],
        [128, 128, 128],
        [255, 0, 0],
        [0, 255, 0],
        [0, 0, 255],
        [255, 255, 0],
        [0, 255, 255],
        [255, 0, 255],
        [255, 128, 0],
        [40, 40, 90],
      ])
        await solid(rgb[0], rgb[1], rgb[2]),
      // A cover of two halves: the glow is made of patches, and a bright one can sit next to a deep one
      await painted((x, y) => x < 24 ? [255, 255, 255] : [0, 0, 120]),
    ];
    final out = <Color>[];
    for (final cover in covers) {
      // The cards stand on the richer picture in the light theme only, as `FlatBackdrop` has it
      final glow = await CoverGlow.render(cover, light: light, vivid: light || !cards);
      if (cards) {
        out.add(await CoverGlow.groundOf(glow, light: light));
        continue;
      }
      final data = (await glow.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      for (var i = 0; i < data.lengthInBytes; i += 4 * 7) {
        out.add(
          Color.fromARGB(
            255,
            data.getUint8(i),
            data.getUint8(i + 1),
            data.getUint8(i + 2),
          ),
        );
      }
    }
    return out;
  }

  // The flat colour of the style of cards, taken from the top of the blurred cover: words keep their 4.5:1
  // on it, and on the card of the lyrics, a little deeper (dark theme: white words on the colour with the card at 45%
  // black; light: dark words on it with the card at 6% black)
  for (final light in [true, false]) {
    testWidgets(
      'on the flat colour of the cards, words keep 4.5:1 (${light ? 'light' : 'dark'})',
      (tester) async {
        await tester.runAsync(() async {
          final onCover = (light ? Palette.light : Palette.dark).onCover;
          var worst = double.infinity;
          for (final cover in [
            for (final rgb in const [
              [0, 0, 0],
              [255, 255, 255],
              [128, 128, 128],
              [255, 0, 0],
              [0, 255, 0],
              [0, 0, 255],
              [255, 255, 0],
              [0, 255, 255],
              [255, 0, 255],
              [255, 128, 0],
              [40, 40, 90],
            ])
              await solid(rgb[0], rgb[1], rgb[2]),
            await painted((x, y) => x < 24 ? [255, 255, 255] : [0, 0, 120]),
          ]) {
            final glow = await CoverGlow.render(
              cover,
              light: light,
              vivid: light,
            );
            final ground = await CoverGlow.groundOf(glow, light: light);
            final card = Color.lerp(ground, Colors.black, light ? 0.06 : 0.45)!;
            for (final g in [ground, card]) {
              final c = contrast(onCover.textSecondary, g);
              if (c < worst) worst = c;
            }
          }
          expect(worst, greaterThanOrEqualTo(4.5));
        });
      },
    );
  }

  // The ground of the full cover has no white or black veil over the controls in either theme: words still keep
  // 4.5:1 and icons 3:1 on every pixel of every cover
  for (final light in [true, false]) {
    final name = light ? 'light' : 'dark';
    testWidgets(
      'on the ground of the full cover, words keep 4.5:1 and icons 3:1 ($name)',
      (tester) async {
        await tester.runAsync(() async {
          final onCover = (light ? Palette.light : Palette.dark).onCover;
          var worstText = double.infinity;
          var worstIcon = double.infinity;
          for (final ground in await grounds(light: light)) {
            final t = contrast(onCover.textSecondary, ground);
            final i = contrast(onCover.textTertiary, ground);
            if (t < worstText) worstText = t;
            if (i < worstIcon) worstIcon = i;
          }
          expect(worstText, greaterThanOrEqualTo(4.5));
          expect(worstIcon, greaterThanOrEqualTo(3));
        });
      },
    );
  }

  for (final light in [true, false]) {
    final name = light ? 'light' : 'dark';
    final onCover = (light ? Palette.light : Palette.dark).onCover;

    testWidgets('on the colour of the cards, icons keep 3:1 ($name)', (
      tester,
    ) async {
      await tester.runAsync(() async {
        var worst = double.infinity;
        for (final ground in await grounds(light: light, cards: true)) {
          final c = contrast(onCover.textTertiary, ground);
          if (c < worst) worst = c;
        }
        expect(worst, greaterThanOrEqualTo(3));
      });
    });
  }

  // The "Clear" of the queue, the replies of the comments. Not so on the cards in the light theme, where the worst covers
  // leave the accents at 3.4:1
  for (final cards in [false, true]) {
    testWidgets('on the colours of a cover, a button of words keeps 4.5:1 (cards: $cards)', (tester) async {
      await tester.runAsync(() async {
        final under = await grounds(light: false, cards: cards);
        for (final (id, accent) in accentPresets) {
          final link = Palette.forAccent(accent, Brightness.dark).link;
          expect(under.map((g) => contrast(link, g)).reduce(math.min), greaterThanOrEqualTo(4.5), reason: id);
        }
      });
    });
  }

  // The seek bar and the volume, in every accent there is. In the dark theme: the full cover is always in it, and the
  // bar of the cards in the light one is in the colour of the words
  for (final cards in [false, true]) {
    testWidgets('on the colours of a cover, the part of a bar that is done keeps 3:1 (cards: $cards)', (tester) async {
      await tester.runAsync(() async {
        final under = await grounds(light: false, cards: cards);
        for (final (id, accent) in accentPresets) {
          final played = Palette.forAccent(accent, Brightness.dark).onCover.played;
          expect(under.map((g) => contrast(played, g)).reduce(math.min), greaterThanOrEqualTo(3), reason: id);
        }
      });
    });
  }

  test('the bar stays as pink as it was, and only on a cover is it moved at all', () {
    for (final p in [Palette.light, Palette.dark]) {
      expect(p.played, p.primary);
      final was = HSLColor.fromColor(p.primary), now = HSLColor.fromColor(p.onCover.played);
      expect(now.hue, closeTo(was.hue, 1));
      expect(now.lightness, closeTo(was.lightness, 0.09));
    }
  });

  test('on the glass of the bars over a black cover in the light theme, quiet words keep 4.5:1 and icons 3:1', () {
    const p = Palette.light;
    // What the glass is over black, measured on a tablet; the older look of it is a little darker
    for (final glass in [const Color(0xFFA1A0A1), Color.alphaBlend(Glass.tintOf(p), Colors.black)]) {
      expect(contrast(p.glassWords, glass), greaterThanOrEqualTo(4.5));
      expect(contrast(p.glassIcons, glass), greaterThanOrEqualTo(3));
    }
  });

  test('only the quiet colours change on a cover', () {
    final p = Palette.light;
    expect(p.onCover.text, p.text);
    expect(p.onCover.primary, p.primary);
    expect(p.onCover.base, p.base);
    expect(p.onCover.textSecondary, isNot(p.textSecondary));
  });
}
