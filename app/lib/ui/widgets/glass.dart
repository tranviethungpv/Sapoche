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
///
/// Glass is glass from the first frame it is seen to the last, whatever moves it (owner 2026-12-13 for pages, 2026-12-23
/// for all): one that is drawn flat on the way and turns to glass once it stands shows as a hitch. What fades does so by
/// its glass ([GlassFade], [GlassFadeTransition]), never by an `Opacity` round it, in which a blur has nothing to read.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    required this.borderRadius,
    this.alone = false,
    this.live = false,
    this.lifted = false,
    this.squish = false,
    this.clear = false,
    this.pinned = false,
    this.tint,
    this.clearSettings,
  });

  final Widget child;
  final BorderRadius borderRadius;

  /// A piece of glass on the content layer (cards, grouped settings, chips, fields, round buttons inside scrollables),
  /// drawn as a lightweight surface with no backdrop readback so scrolling and overscroll stay at 120 Hz without
  /// coordinate lag. Combine with [live] (or [clear]) for stationary floating overlays and dragging lenses that should
  /// refract what is behind them in a layer of their own. Under a [GlassLayer], it shares the layer as usual.
  final bool alone;

  /// When [alone] is true, render live refraction/blur over the backdrop (reserved for stationary floating overlays:
  /// sheets, dialogs, popup menus, snack bars, pinned top buttons, and the chat tray). Never set on scrolling content.
  final bool live;

  /// Raised a little and brighter, as the glass of iOS 27 is while a finger is on it.
  final bool lifted;

  /// Gel-like squash and stretch while a finger holds and drags on the glass (iOS 26/27 floating circular buttons).
  /// Omitted while motion is reduced.
  final bool squish;

  /// A colour over the glass, for the one that is chosen (a chip that is on): the glass still shows at its rim.
  final Color? tint;

  /// Clear glass, with almost no veil: a thumb or lens that is held, which bends what is behind it.
  final bool clear;

  /// Optional lens override when [clear] is true (e.g. a switch droplet that shrinks the track strongly inside the face).
  final LiquidGlassSettings? clearSettings;

  /// Glass pinned on a page (Back, ⋯, the Library's capsule): all of one page's share one reading of it ([_backdropOf])
  /// instead of reading the whole screen back once each, every frame.
  final bool pinned;

  /// The reading of a page that its pinned glass shares, one per route: never shared with another page, which may be
  /// drawn between them while one slides over the other.
  static final _routeBackdrops = Expando<BackdropKey>('pinned glass');

  static BackdropKey? _backdropOf(BuildContext context) {
    final route = ModalRoute.of(context);
    return route == null ? null : _routeBackdrops[route] ??= BackdropKey();
  }

  /// Strong refractive clear lens settings shared by dragging thumbs and lenses (tab bar, segmented, slider).
  static const lensSettings = LiquidGlassSettings(
    refractionHeight: 14,
    refractionAmount: 14,
    refractionFitsShape: false,
    dispersion: -.3,
    frost: 0,
    contourStrength: .3,
    backdropShrink: 0.18,
  );

  /// iOS 26/27 switch droplet lens: strongly shrinks the track inside the flat center face while a thin, high-index
  /// outer bevel folds the track edge into a crisp chromatic rim.
  static const switchLensSettings = LiquidGlassSettings(
    refractionHeight: 9,
    refractionAmount: 22,
    refractionFitsShape: false,
    dispersion: -.45,
    frost: 0,
    contourStrength: .35,
    backdropShrink: 0.42,
  );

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
    // Touches ripple on the glass (and above any tint veil), not under it
    final inner = Material(type: MaterialType.transparency, child: child);
    final tinted = tint == null
        ? inner
        : DecoratedBox(
            decoration: BoxDecoration(color: tint),
            position: DecorationPosition.background,
            child: inner,
          );
    // A content surface does not depend on the tint slider: skip rebuilding it on every pixel of it
    final listenable = (alone && !live) ? GlassConfig.modeChanges : GlassConfig.changes;
    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        final mode = GlassConfig.mode;
        final shape = LiquidRoundedSuperellipse(
          borderRadius: borderRadius.topLeft.x,
        );
        if (mode != GlassMode.solid && layered) {
          final bends = mode == GlassMode.full || clear;
          final glass = LiquidGlass(
            shape: shape,
            clipBehavior: Clip.antiAlias,
            child: bends ? tinted : _edged(context, p, tinted),
          );
          return _raised(
            context,
            bends || p.brightness != Brightness.light
                ? glass
                : GlassShadow(
                    borderRadius: borderRadius,
                    shadows: const [
                      BoxShadow(
                        color: Color(0x1F000000),
                        blurRadius: 16,
                        offset: Offset(0, 4),
                        // Only round the glass: under it the blur would take it in and darken
                        blurStyle: BlurStyle.outer,
                      ),
                    ],
                    child: glass,
                  ),
          );
        }
        if (alone && !live && !clear) return _raised(context, _surface(p, content: tinted));
        if (mode == GlassMode.full && alone && (live || clear)) {
          final brightness = p.brightness;
          return _raised(
            context,
            LiquidGlass.withOwnLayer(
              settings: clear
                  ? (clearSettings ?? lensSettings)
                  : GlassLayer.settingsOf(brightness),
              backdropKey: pinned && !clear ? _backdropOf(context) : null,
              appearance: clear
                  ? const LiquidGlassAppearance.ios27Clear()
                  : LiquidGlassAppearance.ios27Regular(brightness: brightness),
              shape: shape,
              clipBehavior: Clip.antiAlias,
              child: tinted,
            ),
          );
        }
        if (mode != GlassMode.solid && !layered && !alone && kDebugMode) {
          AppLog.w('glass', 'no layer above, drawn fake');
        }
        final solid = mode == GlassMode.solid;
        final seen = LiquidGlassVisibility.of(context);
        final veil = tintOf(p, calm: solid, tint: GlassConfig.tint.value);
        return _raised(
          context,
          ClipRRect(
            borderRadius: borderRadius,
            // A piece of glass that stands alone has no group to read the backdrop with
            child: (alone ? BackdropFilter.new : BackdropFilter.grouped)(
              enabled: !solid && seen > 0,
              filter: seen == 1
                  ? _blur
                  : ui.ImageFilter.blur(sigmaX: sigma * seen, sigmaY: sigma * seen),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: veil.withValues(alpha: (clear && !solid ? 0.12 : veil.a) * seen),
                  borderRadius: borderRadius,
                  border: Border.all(color: p.text.withValues(alpha: 0.09 * seen)),
                ),
                child: Opacity(opacity: seen, child: tinted),
              ),
            ),
          ),
        );
      },
    );
  }

  /// What glass that bends light has from its rim: a thin line, and in the light theme a soft shadow outside of it. A
  /// bar over a white page had no edge at all without them where the glass is only a blur (a browser).
  Widget _edged(BuildContext context, Palette p, Widget content) {
    final seen = LiquidGlassVisibility.of(context);
    final light = p.brightness == Brightness.light;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        border: Border.all(
          color: p.text.withValues(alpha: (light ? 0.12 : 0.10) * seen),
        ),
      ),
      child: content,
    );
  }

  /// A surface of the content layer (cards, grouped settings, chips, fields, buttons in a list). As in iOS 26 Settings and
  /// Apple Music this is not glass: Apple keeps Liquid Glass for the layer of controls and navigation that floats above
  /// the content, and draws the content itself flat. A thin see-through veil of the text colour (as the cards of 1.65
  /// were), so the pink of the page shows through it and a card sits in the page instead of on it: no border, no
  /// backdrop, no blur, no saveLayer, so lists scroll at 120 Hz without coordinate lag. [tint] (a chip that is chosen,
  /// a notice) goes over it.
  Widget _surface(Palette p, {required Widget content}) {
    return ClipRRect(
      borderRadius: borderRadius,
      child: DecoratedBox(
        decoration: BoxDecoration(color: contentFill(p), borderRadius: borderRadius),
        child: content,
      ),
    );
  }

  /// The colour of a content surface: the text colour at a few percent, over whatever the page has there. Follows the
  /// accent the person picked, as the page does.
  static Color contentFill(Palette p) => p.veil;

  /// A finger on the glass lifts it (or stretches it like gel when [squish] is set), and lets it spring back when it
  /// goes. Not while motion is reduced.
  Widget _raised(BuildContext context, Widget glass) {
    if (squish && !Motion.reduced(context) && GlassConfig.liquid.value) {
      return LiquidStretch(
        interactionScale: 1.1,
        stretch: 0.5,
        resistance: 0.08,
        child: glass,
      );
    }
    return AnimatedScale(
      scale: lifted ? 1.1 : 1,
      duration: Motion.of(context, Motion.spring),
      curve: Motion.bouncy,
      child: glass,
    );
  }
}

/// The one backdrop that the [Glass] and the glass of the tabs below it share. It goes after what it floats over in
/// paint order (a bar is a sibling after the pages, not their parent). Solid glass has no layer: nothing is read of the
/// page behind.
class GlassLayer extends StatelessWidget {
  const GlassLayer({
    super.key,
    required this.child,
    this.useBackdropGroup = false,
    this.backdropKey,
  });

  final Widget child;

  /// Share one backdrop readback with sibling [GlassLayer]s inside a [BackdropGroup] so small distant glass islands
  /// (e.g. a sheet's header pill and bottom composer) do not allocate one giant full-screen matte texture.
  final bool useBackdropGroup;

  /// Shared by layers that sit side by side over the same page with nothing drawn between them (a rail and the mini
  /// player beside it): the page is read back once for all of them instead of once each. On Impeller every reading is
  /// of the whole screen, every frame something under the glass moves. Not for glass inside a page: what the page
  /// draws after it would be missing from the layers that come later.
  final BackdropKey? backdropKey;

  /// What the layer draws with: iOS 27's regular glass at the person's slider (quantized to 2% steps to avoid
  /// reallocating native shader filters on sub-pixel slider jitter).
  static LiquidGlassSettings settingsOf(Brightness brightness) =>
      LiquidGlassSettings.ios27Regular(
        brightness: brightness,
        tintAmount: (GlassConfig.tint.value * 50).round() / 50,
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
          useBackdropGroup: useBackdropGroup,
          backdropKey: backdropKey,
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

/// Fades what stands on glass of its own (a menu, an alert, a toast) or on the glass of a bar in and out by [opacity],
/// glass and all: in place of a [FadeTransition], in which the glass would have only its own fading picture to blur, and
/// jump to what is really behind it at the end. A shadow round the glass is a [GlassShadow].
class GlassFadeTransition extends StatelessWidget {
  const GlassFadeTransition({super.key, required this.opacity, required this.child});

  final Animation<double> opacity;

  /// Glass, whose own [Glass] sees to the fade: anything else is not faded.
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: opacity,
    child: child,
    builder: (context, child) => LiquidGlassVisibility(visibility: opacity.value, child: child!),
  );
}

/// The shadow that lifts a piece of glass off the page, as faint as the glass is while that fades.
class GlassShadow extends StatelessWidget {
  const GlassShadow({super.key, required this.borderRadius, required this.shadows, required this.child});

  final BorderRadius borderRadius;
  final List<BoxShadow> shadows;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final seen = LiquidGlassVisibility.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: [
          for (final shadow in shadows)
            shadow.copyWith(color: shadow.color.withValues(alpha: shadow.color.a * seen)),
        ],
      ),
      child: child,
    );
  }
}
