import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';

import '../../data/app_log.dart';
import '../../theme/palette.dart';
import '../../theme/theme.dart';
import '../../data/glass_config.dart';
import 'motion.dart';

/// Liquid Glass for the bars that float over the pages (the tabs, the mini player, the rails): what is behind is bent at
/// the rim and blurred under a thin veil, so a bar takes the colours of the page it is over, as the glass of iOS 27 does.
///
/// The glass is drawn by `liquid_glass_renderer`, and in one of three ways ([GlassMode]), chosen for the whole app by
/// [GlassConfig]: with refraction where this device can ([GlassMode.full], Impeller), with a blur and a veil where it
/// cannot (the web, Skia: [GlassMode.fake]), or solid while the effects are lightened, the phone is warm or the system
/// asks for less transparency, as iOS turns its glass solid in Low Power Mode.
///
/// Glass samples what is behind it once for every layer, which is what costs: so the glass of a bar sits under one
/// [GlassLayer], which every [Glass] below it shares. A [Glass] with no layer above it draws the blur and veil of
/// [GlassMode.fake] with a backdrop of its own, and says so in a debug build.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    required this.borderRadius,
    this.alone = false,
    this.lifted = false,
    this.clear = false,
    this.tint,
  });

  final Widget child;
  final BorderRadius borderRadius;

  /// A piece of glass that stands by itself on a page (a round button, a thumb, a snack bar, a sheet), with no
  /// [GlassLayer] above it: it reads what is behind it with a layer of its own, which is small because the glass is.
  /// Under a layer it is no different from any other [Glass].
  final bool alone;

  /// Raised a little and brighter, as the glass of iOS 27 is while a finger is on it.
  final bool lifted;

  /// A colour over the glass, for the one that is chosen (a chip that is on): the glass still shows at its rim.
  final Color? tint;

  /// Clear glass, with almost no veil: a thumb that is held, which shows what it is over.
  final bool clear;

  /// How strongly what is behind is blurred when there is no layer to do it.
  static const sigma = 20.0;

  static final _blur = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma);

  /// The veil over the blur; with [calm], the veil without one. [tint] is the person's slider: more of it is more of a
  /// veil, 0.5 is what the glass was before there was a slider.
  static Color tintOf(
    Palette p, {
    bool calm = false,
    double tint = GlassConfig.defaultTint,
  }) {
    final light = p.brightness == Brightness.light;
    final more = (tint - GlassConfig.defaultTint) * 0.5;
    return Color.alphaBlend(
      p.text.withValues(alpha: light ? 0.06 : 0.08),
      p.base.withValues(
        alpha: calm ? 1 : ((light ? 0.55 : 0.40) + more).clamp(0.0, 1.0),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final layered = GlassLayerScope.of(context);
    // Touches ripple on the glass, not under it
    final content = Material(
      type: MaterialType.transparency,
      child: tint == null ? child : DecoratedBox(decoration: BoxDecoration(color: tint), position: DecorationPosition.background, child: child),
    );
    return ListenableBuilder(
      listenable: GlassConfig.changes,
      builder: (context, _) {
        final mode = GlassConfig.mode;
        final shape = LiquidRoundedSuperellipse(
          borderRadius: borderRadius.topLeft.x,
        );
        if (mode != GlassMode.solid && layered) {
          return _raised(
            context,
            LiquidGlass(
              shape: shape,
              clipBehavior: Clip.antiAlias,
              child: content,
            ),
          );
        }
        if (mode == GlassMode.full && alone) {
          final brightness = p.brightness;
          return _raised(
            context,
            LiquidGlass.withOwnLayer(
              settings: clear
                  ? LiquidGlassSettings.ios27Clear()
                  : GlassLayer.settingsOf(brightness),
              appearance: clear
                  ? const LiquidGlassAppearance.ios27Clear()
                  : LiquidGlassAppearance.ios27Regular(brightness: brightness),
              shape: shape,
              clipBehavior: Clip.antiAlias,
              child: content,
            ),
          );
        }
        if (mode != GlassMode.solid && !layered && !alone && kDebugMode) {
          AppLog.w('glass', 'no layer above, drawn fake');
        }
        final solid = mode == GlassMode.solid;
        return _raised(
          context,
          ClipRRect(
            borderRadius: borderRadius,
            // A piece of glass that stands alone has no group to read the backdrop with
            child: (alone ? BackdropFilter.new : BackdropFilter.grouped)(
              enabled: !solid,
              filter: _blur,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: tintOf(
                    p,
                    calm: solid,
                    tint: GlassConfig.tint.value,
                  ).withValues(alpha: clear && !solid ? 0.12 : null),
                  borderRadius: borderRadius,
                  border: Border.all(color: p.text.withValues(alpha: 0.09)),
                ),
                child: content,
              ),
            ),
          ),
        );
      },
    );
  }

  /// A finger on the glass lifts it, and lets it down when it goes. Not while motion is reduced.
  Widget _raised(BuildContext context, Widget glass) => AnimatedScale(
    scale: lifted ? 1.1 : 1,
    duration: Motion.of(context, 220),
    curve: Curves.easeOutBack,
    child: glass,
  );
}

/// The one backdrop that the [Glass] and the glass of the tabs below it share. It goes after what it floats over in
/// paint order (a bar is a sibling after the pages, not their parent). Solid glass has no layer: nothing is read of the
/// page behind.
class GlassLayer extends StatelessWidget {
  const GlassLayer({super.key, required this.child});

  final Widget child;

  /// What the layer draws with: iOS 27's regular glass at the person's slider.
  static LiquidGlassSettings settingsOf(Brightness brightness) =>
      LiquidGlassSettings.ios27Regular(
        brightness: brightness,
        tintAmount: GlassConfig.tint.value,
      );

  @override
  Widget build(BuildContext context) {
    final brightness = context.palette.brightness;
    return ListenableBuilder(
      listenable: GlassConfig.changes,
      builder: (context, _) {
        if (GlassConfig.mode == GlassMode.solid) {
          return GlassLayerScope(layered: false, child: child);
        }
        return LiquidGlassLayer(
          settings: settingsOf(brightness),
          defaultAppearance: LiquidGlassAppearance.ios27Regular(
            brightness: brightness,
          ),
          // Not a "fake" layer where the device cannot refract: the layer works that out and says so itself
          fake: !GlassConfig.refracts,
          child: GlassLayerScope(layered: true, child: child),
        );
      },
    );
  }
}

/// Tells a [Glass] below whether a [GlassLayer] stands above it.
class GlassLayerScope extends InheritedWidget {
  const GlassLayerScope({
    super.key,
    required this.layered,
    required super.child,
  });

  final bool layered;

  /// Whether the glass at [context] has a layer to share.
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GlassLayerScope>()?.layered ??
      false;

  @override
  bool updateShouldNotify(GlassLayerScope oldWidget) =>
      layered != oldWidget.layered;
}

/// Fades what is over a [GlassLayer], glass and all: the glass dissolves ([LiquidGlassVisibility]) where there is a layer,
/// since an `Opacity` between a layer and its glass fades only what is written on the glass. Solid and blurred glass with
/// no layer fade as any widget does.
class GlassFade extends StatelessWidget {
  const GlassFade({super.key, required this.visibility, required this.child});

  /// 0, gone, to 1, all there. Not animated here.
  final double visibility;
  final Widget child;

  @override
  Widget build(BuildContext context) => GlassLayerScope.of(context)
      ? LiquidGlassVisibility(visibility: visibility, child: child)
      : Opacity(opacity: visibility.clamp(0.0, 1.0), child: child);
}
