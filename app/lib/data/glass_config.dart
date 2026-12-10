import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';

import 'app_log.dart';
import 'calm.dart';

/// How a piece of glass is drawn: bent, with refraction ([full]); blurred and veiled without it ([fake]: the web, a
/// phone on Skia, a bar with no layer above it); or a solid veil ([solid]: the effects are lightened, the phone is warm,
/// or the system asks for less transparency).
enum GlassMode { full, fake, solid }

/// What decides how glass is drawn, for the whole app: how much of a veil the person wants (Settings > Appearance >
/// Liquid Glass), whether the system asks for less transparency, and whether this device can bend what is behind.
abstract final class GlassConfig {
  /// The middle of the slider: the glass of iOS 27's "Default".
  static const defaultTint = 0.5;

  /// The slider's position, 0 (clear) to 1 (tinted).
  static final ValueNotifier<double> tint = ValueNotifier(defaultTint);

  /// Whether the app is drawn as Liquid Glass (glass bars, the tab bar's lens, the switches, sliders, segments and chips of
  /// 2.0) or as the classic look of 1.70 (flat bars, Material controls); true until [chooseLiquid] or a weak phone says
  /// otherwise. Classic costs the least: no glass is read, bent or blurred anywhere ([mode] is solid).
  static final ValueNotifier<bool> liquid = ValueNotifier(true);

  static bool get classic => !liquid.value;

  static bool? _liquidChoice;
  static bool _liquidWatched = false;

  /// The person's choice in Settings (null: none, so the phone decides: classic where the effects are lightened for a
  /// weak phone, Liquid Glass otherwise).
  static void chooseLiquid(bool? value) {
    _liquidChoice = value;
    if (!_liquidWatched) {
      _liquidWatched = true;
      Calm.light.addListener(_syncLiquid);
    }
    _syncLiquid();
  }

  /// Whether Liquid Glass is what the phone would pick if the person had not chosen: yes while the effects are Full (a weak
  /// phone is given Light or Minimal until the person chooses).
  static bool get liquidByDefault => !Calm.light.value;

  static void _syncLiquid() {
    final now = _liquidChoice ?? liquidByDefault;
    if (now == liquid.value) return;
    liquid.value = now;
    AppLog.k(
      'glass',
      'liquid=${now ? 'on' : 'off'} reason=${_liquidChoice == null ? 'default' : 'chosen'}',
    );
  }

  /// The system's "reduce transparency" (iOS, a browser), which turns glass solid.
  static final ValueNotifier<bool> reduceTransparency = ValueNotifier(false);

  /// Whether this device can draw refraction: Impeller with its shader filters, not the web. Without it a layer draws
  /// [GlassMode.fake]. Said once, when the app opens ([prepare]).
  static bool refracts = false;

  static String _reason = 'unknown';

  /// Why the mode is what it is, for the log: `impeller`, `skia`, `web`, `gpu-unavailable`, `precache-timeout`.
  static String get reason => _reason;

  static Future<void>? _prepared;

  /// Loads the glass shaders before the first frame, for as long as [limit]; a device that cannot, or is too slow, draws
  /// [GlassMode.fake] and says why in the log. Safe to call twice.
  static Future<void> prepare({
    Duration limit = const Duration(milliseconds: 1500),
  }) => _prepared ??= _prepare(limit);

  static Future<void> _prepare(Duration limit) async {
    if (kIsWeb) {
      _reason = 'web';
      _announce();
      return;
    }
    if (!ui.ImageFilter.isShaderFilterSupported) {
      _reason = 'skia';
      _announce();
      return;
    }
    try {
      await LiquidGlass.precache().timeout(limit);
      refracts = true;
      _reason = 'impeller';
    } on TimeoutException {
      _reason = 'precache-timeout';
      AppLog.w(
        'glass',
        'precache took more than ${limit.inMilliseconds} ms, glass drawn without refraction',
      );
    } on Object catch (error) {
      _reason = 'gpu-unavailable';
      AppLog.w('glass', 'precache failed: ${error.runtimeType}');
    }
    _announce();
  }

  static void _announce() =>
      AppLog.k('glass', 'mode=${refracts ? 'full' : 'fake'} reason=$_reason');

  /// The mode of glass that is inside a layer ([GlassLayer]): solid when the effects are lightened or the system asks
  /// for less transparency, else [GlassMode.full] if this device bends, [GlassMode.fake] if not.
  static GlassMode get mode => Calm.on.value || reduceTransparency.value || classic
      ? GlassMode.solid
      : refracts
      ? GlassMode.full
      : GlassMode.fake;

  /// Why glass is solid, for the log: `calm`, `minimal`, `classic` or `reduce-transparency`.
  static String get solidReason => reduceTransparency.value
      ? 'reduce-transparency'
      : Calm.minimal.value
      ? 'minimal'
      : Calm.on.value
      ? 'calm'
      : 'classic';

  /// Everything that can change [mode] (without the tint slider, so content surfaces and clear lenses do not rebuild
  /// on every pixel of the tint slider).
  static Listenable get modeChanges =>
      Listenable.merge([Calm.on, reduceTransparency, liquid]);

  /// Everything that can change [mode] or the veil.
  static Listenable get changes =>
      Listenable.merge([Calm.on, reduceTransparency, liquid, tint]);

  /// The slider, saved or moved.
  static void setTint(double value) => tint.value = value.clamp(0.0, 1.0);

  /// Log the mode after it changed; not every frame of a slider, only when it settles.
  static void logTint() =>
      AppLog.k('glass', 'tint=${tint.value.toStringAsFixed(2)}');

  static GlassMode? _last;

  /// Logs the mode when it changes (the effects level, the system's setting).
  static void watch() {
    _last = mode;
    void check() {
      final now = mode;
      if (now == _last) return;
      _last = now;
      AppLog.k(
        'glass',
        now == GlassMode.solid
            ? 'mode=solid reason=$solidReason'
            : 'mode=${now.name} reason=$_reason',
      );
    }

    Calm.on.addListener(check);
    reduceTransparency.addListener(check);
    liquid.addListener(check);
  }
}
