import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/theme/accents.dart';
import 'package:sapoche/theme/palette.dart';

/// WCAG contrast ratio of two opaque colours.
double contrast(Color a, Color b) {
  final (light, dark) = a.computeLuminance() > b.computeLuminance()
      ? (a, b)
      : (b, a);
  return (light.computeLuminance() + 0.05) / (dark.computeLuminance() + 0.05);
}

void main() {
  /// What words stand on: the page, a card, and a group of rows or a chosen row, which are see-through over them.
  List<(String, Color)> grounds(Palette p) => [
    ('base', p.base),
    ('surface', p.surface),
    ('surfaceRaised', p.surfaceRaised),
    ('a veil on the page', Color.alphaBlend(p.veil, p.base)),
    ('a veil on a sheet', Color.alphaBlend(p.veil, p.sheet)),
  ];

  test('the grounds are those of iOS, and a veil on the page is its grouped grey', () {
    expect(Palette.light.base, const Color(0xFFFFFFFF));
    expect(Palette.dark.base, const Color(0xFF000000));
    Color on(Palette p, Color veil) => Color.alphaBlend(veil, p.base);
    expect(on(Palette.light, Palette.light.veil).toARGB32(), 0xFFF2F2F7);
    expect(on(Palette.light, Palette.light.veilStrong).toARGB32(), 0xFFE5E5EA);
    expect(on(Palette.dark, Palette.dark.veil).toARGB32(), 0xFF1C1C1E);
    expect(on(Palette.dark, Palette.dark.veilStrong).toARGB32(), 0xFF2C2C2E);
  });

  test('quiet words can be read on every ground, the chosen row too', () {
    for (final p in [Palette.light, Palette.dark]) {
      for (final (name, color) in [
        ('textSecondary', p.textSecondary),
        ('textTertiary', p.textTertiary),
        ('success', p.success),
        ('error', p.error),
      ]) {
        for (final (where, ground) in grounds(p)) {
          expect(
            contrast(color, ground),
            greaterThanOrEqualTo(4.5),
            reason: '$name on $where, ${p.brightness}',
          );
        }
      }
      expect(
        contrast(p.textSecondary, Color.alphaBlend(p.veilStrong, p.base)),
        greaterThanOrEqualTo(4.5),
      );
    }
  });

  test('pink, or no choice at all, is the palette the app was designed in', () {
    expect(Palette.forAccent(null, Brightness.light), same(Palette.light));
    expect(Palette.forAccent(null, Brightness.dark), same(Palette.dark));
    expect(
      Palette.forAccent(Palette.pinkAccent, Brightness.dark),
      same(Palette.dark),
    );
  });

  test('any colour picked keeps words readable in both themes', () {
    final picks = [
      // Pink is the palette as designed, which is not held to the same bar
      for (final (id, color) in accentPresets)
        if (id != 'pink') color,
      // The extremes a person can drag to: every hue at full strength, near white, near black and grey
      for (var h = 0; h < 360; h += 15)
        HSVColor.fromAHSV(1, h.toDouble(), 1, 1).toColor(),
      for (var h = 0; h < 360; h += 60) ...[
        HSVColor.fromAHSV(1, h.toDouble(), 0.1, 1).toColor(),
        HSVColor.fromAHSV(1, h.toDouble(), 1, 0.15).toColor(),
        HSVColor.fromAHSV(1, h.toDouble(), 0, 0.5).toColor(),
      ],
      const Color(0xFFFFFF00),
      const Color(0xFF000000),
      const Color(0xFFFFFFFF),
    ];
    for (final color in picks) {
      for (final brightness in Brightness.values) {
        final p = Palette.forAccent(color, brightness);
        final id = '${color.toARGB32().toRadixString(16)} $brightness';
        expect(p.accent, color);
        expect(
          contrast(p.primary, p.base),
          greaterThanOrEqualTo(4.5),
          reason: 'primary $id',
        );
        expect(
          contrast(p.onPrimary, p.primary),
          greaterThanOrEqualTo(4.5),
          reason: 'onPrimary $id',
        );
        expect(
          contrast(p.onPrimaryContainer, p.primaryContainer),
          greaterThanOrEqualTo(7),
          reason: 'onPrimaryContainer $id',
        );
        for (final (name, text) in [
          ('text', p.text),
          ('textSecondary', p.textSecondary),
          ('textTertiary', p.textTertiary),
        ]) {
          expect(
            contrast(text, p.base),
            greaterThanOrEqualTo(4.5),
            reason: '$name on base $id',
          );
        }
        expect(
          contrast(p.onSnack, p.snack),
          greaterThanOrEqualTo(7),
          reason: 'snack $id',
        );
      }
    }
  });

  test('a colour takes the hue of the pick in what is the accent\'s, and the greys stay grey', () {
    const pick = Color(0xFF2F6FDE);
    for (final brightness in Brightness.values) {
      final blue = Palette.forAccent(pick, brightness);
      final pink = brightness == Brightness.light ? Palette.light : Palette.dark;
      for (final color in [blue.primary, blue.primaryContainer, blue.link]) {
        expect(
          HSLColor.fromColor(color).hue,
          closeTo(HSLColor.fromColor(pick).hue, 3),
        );
      }
      for (final grey in <Color Function(Palette)>[
        (p) => p.base,
        (p) => p.surface,
        (p) => p.surfaceRaised,
        (p) => p.text,
        (p) => p.textSecondary,
        (p) => p.separator,
        (p) => p.veil,
        (p) => p.sheet,
      ]) {
        expect(grey(blue), grey(pink));
      }
    }
  });

  test('Apple Blue on black is the blue iOS has there', () {
    expect(
      Palette.forAccent(Palette.appleBlue, Brightness.dark).primary,
      const Color(0xFF0A84FF),
    );
  });
}
