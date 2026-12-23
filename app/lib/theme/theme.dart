import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/calm.dart';
import 'palette.dart';

/// Palette and shapes for widgets that need more than Material's colour scheme offers.
@immutable
class SapocheTheme extends ThemeExtension<SapocheTheme> {
  const SapocheTheme(this.palette, {this.flat = false});

  final Palette palette;

  /// Minimal effects: nothing blurred, no shadows, flat backgrounds. A widget that reads it is built again when the
  /// level changes, because the theme is.
  final bool flat;

  static const cardRadius = 14.0;
  static const artworkRadius = 10.0;

  /// Groups of rows and the larger see-through panels on a page.
  static const groupRadius = 22.0;

  @override
  SapocheTheme copyWith({Palette? palette, bool? flat}) =>
      SapocheTheme(palette ?? this.palette, flat: flat ?? this.flat);

  @override
  SapocheTheme lerp(SapocheTheme? other, double t) =>
      t < 0.5 ? this : (other ?? this);
}

extension SapocheThemeContext on BuildContext {
  Palette get palette => Theme.of(this).extension<SapocheTheme>()!.palette;

  /// Whether the effects are at the minimum: no blur, no shadows, flat backgrounds.
  bool get flat => Theme.of(this).extension<SapocheTheme>()!.flat;

  /// [shadows], or none at the minimum: a soft shadow is a blur drawn under every frame that moves.
  List<BoxShadow> shadowsOf(List<BoxShadow> shadows) =>
      flat ? const [] : shadows;
}

const fontFamily = 'Inter';

/// On an iPhone the text is Apple's own (SF Pro), as in Apple Music; Inter, which is drawn after it, is bundled for
/// Android and the web, where SF may not be shipped. Read once: the platform does not change while the app runs.
final _systemFont =
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS);

/// The family a style of [size] is drawn in: SF Pro Display from 20 pt up and SF Pro Text below, as iOS picks them.
String familyFor(double size) => !_systemFont
    ? fontFamily
    : size >= 20
    ? 'CupertinoSystemDisplay'
    : 'CupertinoSystemText';

/// SF Pro's tracking for [size] from Apple's type tables, where Inter keeps the [inter] spacing it was tuned with.
double _tracking(double size, double inter) {
  if (!_systemFont) return inter;
  return switch (size) {
    11 => 0.06,
    13 => -0.08,
    15 => -0.23,
    16 => -0.31,
    17 => -0.43,
    20 => -0.45,
    22 => -0.26,
    28 => 0.38,
    34 => 0.40,
    40 => 0.37,
    _ => inter,
  };
}

ThemeData buildTheme(
  Palette p, {
  EffectsLevel effects = EffectsLevel.full,
  bool fadedTransitions = false,
}) {
  final scheme = ColorScheme(
    brightness: p.brightness,
    primary: p.primary,
    onPrimary: p.onPrimary,
    primaryContainer: p.primaryContainer,
    onPrimaryContainer: p.onPrimaryContainer,
    secondary: p.primary,
    onSecondary: p.onPrimary,
    secondaryContainer: p.primaryContainer,
    onSecondaryContainer: p.onPrimaryContainer,
    error: p.error,
    onError: p.base,
    surface: p.surface,
    onSurface: p.text,
    onSurfaceVariant: p.textSecondary,
    outline: p.outline,
    outlineVariant: p.outlineSoft,
    surfaceContainerHighest: p.surfaceRaised,
    surfaceContainerHigh: p.surfaceRaised,
    surfaceContainer: p.surfaceRaised,
    surfaceContainerLow: p.surface,
    surfaceContainerLowest: p.surface,
    surfaceTint: Colors.transparent,
    shadow: Colors.black,
  );

  // Large, tight, bold titles and calm body text in the style of Apple's apps
  final text = Typography.material2021().black
      .apply(fontFamily: familyFor(17))
      .copyWith(
        displayLarge: _style(40, FontWeight.w700, -0.8, p.text),
        headlineLarge: _style(34, FontWeight.w700, -0.6, p.text),
        headlineMedium: _style(28, FontWeight.w700, -0.6, p.text),
        headlineSmall: _style(22, FontWeight.w700, -0.4, p.text),
        titleLarge: _style(20, FontWeight.w700, -0.3, p.text),
        titleMedium: _style(17, FontWeight.w600, -0.2, p.text),
        titleSmall: _style(15, FontWeight.w600, -0.1, p.text),
        bodyLarge: _style(17, FontWeight.w400, -0.2, p.text),
        bodyMedium: _style(15, FontWeight.w400, -0.1, p.text),
        bodySmall: _style(13, FontWeight.w400, 0, p.textSecondary),
        labelLarge: _style(16, FontWeight.w600, -0.1, p.text),
        labelMedium: _style(13, FontWeight.w600, 0, p.textSecondary),
        labelSmall: _style(11, FontWeight.w600, 0.2, p.textTertiary),
      );

  final buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(14),
  );

  return ThemeData(
    useMaterial3: true,
    fontFamily: familyFor(17),
    brightness: p.brightness,
    colorScheme: scheme,
    textTheme: text,
    scaffoldBackgroundColor: Colors.transparent,
    canvasColor: p.base,
    // A press dims what is under the finger, as on iOS, with no ripple spreading from it
    splashFactory: NoSplash.splashFactory,
    highlightColor: p.text.withValues(alpha: 0.08),
    // A mouse lights the row it is over, and a remote's or a keyboard's focus is clearly seen
    hoverColor: p.text.withValues(alpha: 0.06),
    focusColor: p.primary.withValues(alpha: 0.24),
    dividerColor: p.separator,
    // One device pixel, as iOS draws the line between two rows
    dividerTheme: DividerThemeData(color: p.separator, thickness: 0),
    extensions: [SapocheTheme(p, flat: effects == EffectsLevel.minimal)],
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      foregroundColor: p.text,
      // The bar has no colour of its own, so Material would guess the icons from black: white ones on a white page
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: p.brightness == Brightness.dark
            ? Brightness.light
            : Brightness.dark,
        statusBarBrightness: p.brightness,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: p.primary,
        foregroundColor: p.onPrimary,
        minimumSize: const Size(64, 52),
        shape: buttonShape,
        textStyle: text.labelLarge,
        elevation: 0,
      ),
    ),
    // The quieter button: pink tint with pink text
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: p.primaryContainer,
        foregroundColor: p.onPrimaryContainer,
        minimumSize: const Size(64, 52),
        shape: buttonShape,
        textStyle: text.labelLarge,
        elevation: 0,
        shadowColor: Colors.transparent,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        // The link colour, like the text buttons: the accent measured 3.6:1 on the grey of a glass sheet
        foregroundColor: p.link,
        minimumSize: const Size(64, 52),
        shape: buttonShape,
        side: BorderSide(color: p.outline),
        textStyle: text.labelLarge,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: p.link,
        textStyle: text.labelLarge,
        shape: buttonShape,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: p.text),
    ),
    // Back is the same chevron everywhere, as on the round Back of an album page
    actionIconTheme: ActionIconThemeData(
      backButtonIconBuilder: (context) =>
          const Icon(CupertinoIcons.chevron_back, size: 18),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.dialog,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      titleTextStyle: text.titleLarge,
      // The message of an alert is in the colour of its title, as on iOS: a grey was under 4.5:1 on the glass
      contentTextStyle: text.bodyMedium,
    ),
    // The ground of a menu is glass, drawn by `glassMenu`; the menu itself has none
    popupMenuTheme: const PopupMenuThemeData(
      color: Colors.transparent,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(24)),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.sheet,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: p.outline,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      // Every field sits in a GlassField, which is its ground and edge. InputBorder.none keeps floating labels inside
      // the field (instead of straddling the top edge, where Glass's clip cuts them) and avoids a second border on focus
      filled: false,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      hintStyle: text.bodyLarge?.copyWith(color: p.textTertiary),
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      errorBorder: InputBorder.none,
      focusedErrorBorder: InputBorder.none,
      disabledBorder: InputBorder.none,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: p.snack,
      contentTextStyle: text.bodyMedium?.copyWith(color: p.text),
      actionTextColor: p.primary,
      // Rounded as the floating glass of iOS 27, not as Material's toast
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: p.primary,
      inactiveTrackColor: p.track,
      thumbColor: p.primary,
      overlayColor: p.primary.withValues(alpha: 0.12),
      trackHeight: 4,
    ),
    switchTheme: SwitchThemeData(
      // A switch that cannot be turned (the chat's encryption, once it is on) is drawn faded, so it does not read as
      // one that can
      thumbColor: WidgetStateProperty.resolveWith((s) {
        final on = s.contains(WidgetState.selected);
        final color = on ? p.onPrimary : p.textTertiary;
        return s.contains(WidgetState.disabled)
            ? color.withValues(alpha: 0.7)
            : color;
      }),
      trackColor: WidgetStateProperty.resolveWith((s) {
        final on = s.contains(WidgetState.selected);
        final color = on ? p.primary : p.outlineSoft;
        return s.contains(WidgetState.disabled)
            ? color.withValues(alpha: on ? 0.38 : 0.5)
            : color;
      }),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: p.primary,
      linearTrackColor: p.outline,
    ),
    // Minimal: at once. The system's "reduce motion": a page fades in where it stands instead of sliding (Apple's HIG)
    pageTransitionsTheme: effects == EffectsLevel.minimal
        ? const PageTransitionsTheme(
            builders: {
              TargetPlatform.android: _InstantTransitionsBuilder(),
              TargetPlatform.iOS: _InstantTransitionsBuilder(),
              TargetPlatform.linux: _InstantTransitionsBuilder(),
              TargetPlatform.macOS: _InstantTransitionsBuilder(),
              TargetPlatform.windows: _InstantTransitionsBuilder(),
              TargetPlatform.fuchsia: _InstantTransitionsBuilder(),
            },
          )
        : fadedTransitions
        ? const PageTransitionsTheme(
            builders: {
              TargetPlatform.android: _FadedTransitionsBuilder(),
              TargetPlatform.iOS: _FadedTransitionsBuilder(),
              TargetPlatform.linux: _FadedTransitionsBuilder(),
              TargetPlatform.macOS: _FadedTransitionsBuilder(),
              TargetPlatform.windows: _FadedTransitionsBuilder(),
              TargetPlatform.fuchsia: _FadedTransitionsBuilder(),
            },
          )
        // A page slides in from the side everywhere, the web on Windows and Linux included, as on iOS
        : const PageTransitionsTheme(
            builders: {
              TargetPlatform.android: CupertinoPageTransitionsBuilder(),
              TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
              TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
              TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
              TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
              TargetPlatform.fuchsia: CupertinoPageTransitionsBuilder(),
            },
          ),
  );
}

class _FadedTransitionsBuilder extends PageTransitionsBuilder {
  const _FadedTransitionsBuilder();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 180);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => FadeTransition(opacity: animation, child: child);
}

class _InstantTransitionsBuilder extends PageTransitionsBuilder {
  const _InstantTransitionsBuilder();

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Duration get reverseTransitionDuration => Duration.zero;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

TextStyle _style(double size, FontWeight weight, double spacing, Color color) =>
    TextStyle(
      fontFamily: familyFor(size),
      fontSize: size,
      fontWeight: weight,
      letterSpacing: _tracking(size, spacing),
      color: color,
      height: 1.25,
    );
