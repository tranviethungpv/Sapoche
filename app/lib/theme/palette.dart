import 'package:flutter/material.dart';

/// Colour tokens. Grounds, surfaces, lines and words are Apple's greys on plain white (light) and black (dark); what is
/// the app's own is its accent, the pink, on everything that is chosen, on, or can be touched
/// (`docs/systems/ui-apple.md`).
class Palette {
  const Palette._({
    required this.brightness,
    required this.base,
    required this.surface,
    required this.surfaceRaised,
    required this.primary,
    required this.onPrimary,
    required this.primaryContainer,
    required this.onPrimaryContainer,
    required this.text,
    required this.textSecondary,
    required this.textTertiary,
    required this.outline,
    required this.outlineSoft,
    required this.separator,
    required this.veil,
    required this.veilStrong,
    required this.error,
    required this.success,
    required this.menu,
    required this.dialog,
    required this.sheet,
    required this.snack,
    required this.onSnack,
    this.accent,
    this.overCover = false,
  });

  final Brightness brightness;

  /// The background of every page: white or black.
  final Color base;

  final Color surface;
  final Color surfaceRaised;
  final Color primary;
  final Color onPrimary;
  final Color primaryContainer;
  final Color onPrimaryContainer;
  final Color text;
  final Color textSecondary;
  final Color textTertiary;
  final Color outline;
  final Color outlineSoft;

  /// The hairline between two rows, see-through so that it is as quiet on a card as on the page.
  final Color separator;
  final Color error;
  final Color success;

  /// Pop-up menus, dialogs, bottom sheets and the snack bar sit on their own tinted ground.
  final Color menu;
  final Color dialog;
  final Color sheet;
  final Color snack;
  final Color onSnack;

  /// The colour the person picked this palette from; null for the pink the app was designed with.
  final Color? accent;

  /// Whether this is [onCover], for what is drawn on the colours of a cover.
  final bool overCover;

  /// The see-through fill of what sits on a page (groups of settings, the search field, filters, round buttons): iOS's
  /// grouped grey, `#F2F2F7` on white and `#1C1C1E` on black, thinned so that the colours of a cover show through it.
  final Color veil;

  /// The same, stronger: what is chosen among things on a veil (`#E5E5EA`, `#2C2C2E`).
  final Color veilStrong;

  /// The row that is chosen among those on glass (the sidebar, the rail): in the dark theme [veil], since the glass is
  /// lighter than the page already and the accent on [veilStrong] over it was 4.3:1.
  Color get chosen => brightness == Brightness.light ? veilStrong : veil;

  /// The empty part of a bar that fills as it goes (the seek bar, the volume): at least 3:1 on the plain background in
  /// both themes and in every colour that can be picked, where [outline] was 1.5:1 and the bar read as no bar until it
  /// had filled (`test/wide_lists_test.dart`). The quiet-words colour, thinned as far as that allows.
  ///
  /// On the colours of a cover it is the text colour thinned, as Apple Music's is: a grey mixed for the plain background
  /// was a muddy band on a pink cover.
  Color get track {
    if (overCover) return text.withValues(alpha: 0.3);
    for (var alpha = 0.5; alpha < 1; alpha += 0.05) {
      final mixed = Color.alphaBlend(textTertiary.withValues(alpha: alpha), base);
      if (_contrast(mixed, base) >= 3) return mixed;
    }
    return textTertiary;
  }

  /// A name that opens a page, on the colours of a cover: the deep shade of the accent in the light theme, where the
  /// accent itself is 2.8:1 on a peach cover. In the dark one the pale shade of it was near white and read as no link
  /// at all; this pink has as much colour as keeps 4.5:1 on every ground (`test/on_cover_test.dart`).
  /// In another accent it is as deep (as pale, in the dark theme) as the pink one is, which is what those grounds ask.
  Color get link {
    final pink = brightness == Brightness.light
        ? light.onPrimaryContainer
        : _pinkLink;
    if (accent == null) return pink;
    final ground = brightness == Brightness.light
        ? const Color(0xFFFFFFFF)
        : const Color(0xFF000000);
    return _readable(
      _hued(pink, HSLColor.fromColor(accent!)),
      ground,
      _contrast(pink, ground),
    );
  }

  static const _pinkLink = Color(0xFFFFCFDD);

  /// The part of a bar that is done (the seek bar, the volume). On the colours of a cover it is the accent, moved just
  /// as far as 3:1 asks on the ground nearest to it that a cover can make (`test/on_cover_test.dart`): it was 2.7:1 on a
  /// pink, a peach and a white one.
  Color get played => overCover
      ? _readable(
          primary,
          brightness == Brightness.light
              ? const Color(0xFFB6B6B6)
              : const Color(0xFF616161),
          3,
        )
      : primary;

  /// Quiet words and icons on the glass of the bars, which lets a dark cover through as a middle grey: a grey of its own
  /// was 2.5:1 there. Thinned text, as in [onCover].
  Color get glassWords => overCover ? textSecondary : _quietWords;
  Color get glassIcons => overCover ? textSecondary : _quietIcons;

  Color get _quietWords =>
      text.withValues(alpha: brightness == Brightness.light ? 0.88 : 0.9);
  Color get _quietIcons =>
      text.withValues(alpha: brightness == Brightness.light ? 0.68 : 0.72);

  /// The words of a button that deletes or signs out (an alert's `DestructiveAction`): in the light theme a deeper red
  /// than [error], which measured 3.3:1 on the grey capsule of an alert over a dimmed page (4.9:1 for this one).
  Color get destructive =>
      brightness == Brightness.light ? const Color(0xFF96202F) : error;

  /// This palette for what stands straight on the colours of a cover, as in the full player: the quiet words and
  /// icons are the text colour a little see-through instead of a grey. A grey was picked for a plain ground and fell to
  /// 1.4:1 to 3:1 on the colours of a cover; the text colour over a cover keeps what it has over any ground the cover
  /// can make (see `test/on_cover_test.dart`: words 4.5:1, icons 3:1).
  Palette get onCover {
    return Palette._(
      brightness: brightness,
      base: base,
      surface: surface,
      surfaceRaised: surfaceRaised,
      primary: primary,
      onPrimary: onPrimary,
      primaryContainer: primaryContainer,
      onPrimaryContainer: onPrimaryContainer,
      text: text,
      textSecondary: _quietWords,
      textTertiary: _quietIcons,
      outline: outline,
      outlineSoft: outlineSoft,
      separator: separator,
      veil: veil,
      veilStrong: veilStrong,
      error: error,
      success: success,
      menu: menu,
      dialog: dialog,
      sheet: sheet,
      snack: snack,
      onSnack: onSnack,
      accent: accent,
      overCover: true,
    );
  }

  static const light = Palette._(
    brightness: Brightness.light,
    base: Color(0xFFFFFFFF),
    surface: Color(0xFFFFFFFF),
    surfaceRaised: Color(0xFFF2F2F7),
    primary: Color(0xFFC4456B),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFFBE0E8),
    onPrimaryContainer: Color(0xFF7A1F3D),
    text: Color(0xFF000000),
    // iOS's own quiet words (#3C3C43 at 60%) are 3.4:1 on white; these are the same grey, deep enough for 4.5:1 on the
    // grouped grey as well
    textSecondary: Color(0xFF5E5E63),
    textTertiary: Color(0xFF69696E),
    outline: Color(0xFFC6C6C8),
    outlineSoft: Color(0xFFE5E5EA),
    separator: Color(0x4A3C3C43),
    veil: Color(0x0D000062),
    veilStrong: Color(0x1A000031),
    error: Color(0xFFB83A4B),
    success: Color(0xFF3F745C),
    menu: Color(0xFFFFFFFF),
    dialog: Color(0xFFFFFFFF),
    sheet: Color(0xFFFFFFFF),
    snack: Color(0xFF2C2C2E),
    onSnack: Color(0xFFFFFFFF),
  );

  static const dark = Palette._(
    brightness: Brightness.dark,
    base: Color(0xFF000000),
    surface: Color(0xFF1C1C1E),
    surfaceRaised: Color(0xFF2C2C2E),
    primary: Color(0xFFF291AC),
    onPrimary: Color(0xFF3E0F20),
    primaryContainer: Color(0xFF4A2432),
    onPrimaryContainer: Color(0xFFFFD8E3),
    text: Color(0xFFFFFFFF),
    textSecondary: Color(0xFFAEAEB2),
    textTertiary: Color(0xFF9F9FA4),
    outline: Color(0xFF48484A),
    outlineSoft: Color(0xFF3A3A3C),
    separator: Color(0xA6545458),
    veil: Color(0x1EEEEEFF),
    veilStrong: Color(0x2EF4F4FF),
    error: Color(0xFFFF8FA0),
    success: Color(0xFF8FCBAE),
    menu: Color(0xFF2C2C2E),
    dialog: Color(0xFF1C1C1E),
    sheet: Color(0xFF1C1C1E),
    snack: Color(0xFFF2F2F7),
    onSnack: Color(0xFF1C1C1E),
  );

  /// The palette for [brightness] in the colour [accent] the person picked; the pink one while it is null.
  ///
  /// The greys stay as they are. The tints of the accent keep the lightness they have in pink and take the hue of
  /// [accent]; what is read against a ground is then darkened or lightened until it passes WCAG, whatever the colour.
  static Palette forAccent(Color? accent, Brightness brightness) {
    final pink = brightness == Brightness.light ? light : dark;
    if (accent == null || accent.toARGB32() == pinkAccent.toARGB32()) {
      return pink;
    }
    final seed = HSLColor.fromColor(accent);
    final isLight = brightness == Brightness.light;
    final primaryContainer = _hued(pink.primaryContainer, seed);
    final Color primary;
    if (isLight) {
      primary = _readable(
        seed.withLightness(seed.lightness.clamp(0.2, 0.6)).toColor(),
        pink.surfaceRaised,
        4.5,
      );
    } else if (accent.toARGB32() == appleBlue.toARGB32()) {
      primary = _appleBlueDark;
    } else {
      primary = _readable(
        seed
            .withSaturation((seed.saturation * 1.5).clamp(0.0, 0.9))
            .withLightness(seed.lightness.clamp(0.75, 0.85))
            .toColor(),
        pink.surface,
        4.5,
      );
    }
    return Palette._(
      brightness: brightness,
      base: pink.base,
      surface: pink.surface,
      surfaceRaised: pink.surfaceRaised,
      primary: primary,
      onPrimary: isLight
          ? pink.onPrimary
          : _readable(_hued(pink.onPrimary, seed), primary, 4.5),
      primaryContainer: primaryContainer,
      onPrimaryContainer: _readable(
        _hued(pink.onPrimaryContainer, seed),
        primaryContainer,
        7,
      ),
      text: pink.text,
      textSecondary: pink.textSecondary,
      textTertiary: pink.textTertiary,
      outline: pink.outline,
      outlineSoft: pink.outlineSoft,
      separator: pink.separator,
      veil: pink.veil,
      veilStrong: pink.veilStrong,
      error: pink.error,
      success: pink.success,
      menu: pink.menu,
      dialog: pink.dialog,
      sheet: pink.sheet,
      snack: pink.snack,
      onSnack: pink.onSnack,
      accent: accent,
    );
  }

  /// [c], a tint of the pink, in the hue of [seed]: as tinted as the pink was, less for a pale or grey pick.
  static Color _hued(Color c, HSLColor seed) {
    final hsl = HSLColor.fromColor(c);
    final tint = (seed.saturation / pinkSaturation).clamp(0.0, 1.0);
    return hsl
        .withHue(seed.hue)
        .withSaturation((hsl.saturation * tint).clamp(0.0, 1.0))
        .toColor();
  }

  /// The blue of iOS, and the one it has on black.
  static const appleBlue = Color(0xFF007AFF);
  static const _appleBlueDark = Color(0xFF0A84FF);

  /// The pink the app was designed in: the accent that gives back [light] and [dark] as they are.
  static const pinkAccent = Color(0xFFC4456B);

  /// Saturation of [pinkAccent] in HSL.
  static const pinkSaturation = 0.52;

  /// [color] with its lightness moved away from [ground] (darker on a light one, lighter on a dark one) until the
  /// two have the contrast [ratio].
  static Color _readable(Color color, Color ground, double ratio) {
    // Not by which of the two is darker now: a yellow is paler than the grouped grey and would be made white
    final darker = ground.computeLuminance() > 0.18;
    var hsl = HSLColor.fromColor(color);
    for (var i = 0; i < 100 && _contrast(hsl.toColor(), ground) < ratio; i++) {
      final next = hsl.lightness + (darker ? -0.01 : 0.01);
      if (next < 0 || next > 1) break;
      hsl = hsl.withLightness(next);
    }
    return hsl.toColor();
  }

  static double _contrast(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    return (la > lb ? la + 0.05 : lb + 0.05) /
        (la > lb ? lb + 0.05 : la + 0.05);
  }
}
