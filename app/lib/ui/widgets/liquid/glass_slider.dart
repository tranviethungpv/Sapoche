import 'package:flutter/material.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart' show LiquidGlassVisibility;

import '../../../data/glass_config.dart';
import '../glass.dart';
import '../motion.dart';

/// A slider as iOS 27 draws it: the thumb, while a finger is on it, turns into a bigger pill of clear glass that shows
/// the track under it and bends it where the device can; let go, it is the plain thumb again. In place of [Slider],
/// with the parts of it that the app uses.
///
/// The glass is mounted only while the finger is down, so a slider at rest costs nothing. Where the thumb is comes from
/// the shapes this gives the slider: the track starts and ends [_edge] in from the sides, where the thumb's centre
/// rests at 0 and at 1.
class GlassSlider extends StatefulWidget {
  const GlassSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.onChangeStart,
    this.onChangeEnd,
    this.min = 0,
    this.max = 1,
    this.divisions,
    this.label,
    this.semanticFormatterCallback,
    this.activeColor,
    this.inactiveColor,
  });

  final double value;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeStart;
  final ValueChanged<double>? onChangeEnd;
  final double min;
  final double max;
  final int? divisions;
  final String? label;
  final SemanticFormatterCallback? semanticFormatterCallback;
  final Color? activeColor;
  final Color? inactiveColor;

  /// The thumb's radius at rest, and the reach of the halo round it: what the track is inset by is the larger.
  static const _thumb = 10.0;
  static const _halo = 20.0;
  static const _edge = _halo;

  /// The pill of glass under a finger.
  static const _lens = Size(60, 38);

  @override
  State<GlassSlider> createState() => _GlassSliderState();
}

class _GlassSliderState extends State<GlassSlider> {
  bool _held = false;

  void _hold(bool held) {
    if (_held != held && mounted) setState(() => _held = held);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: GlassConfig.liquid,
    builder: (context, liquid, _) => liquid
        ? _glassBuild(context)
        : Slider(
            value: widget.value,
            onChanged: widget.onChanged,
            onChangeStart: widget.onChangeStart,
            onChangeEnd: widget.onChangeEnd,
            min: widget.min,
            max: widget.max,
            divisions: widget.divisions,
            label: widget.label,
            semanticFormatterCallback: widget.semanticFormatterCallback,
            activeColor: widget.activeColor,
            inactiveColor: widget.inactiveColor,
          ),
  );

  Widget _glassBuild(BuildContext context) {
    final theme = SliderTheme.of(context);
    final enabled = widget.onChanged != null;
    final span = widget.max - widget.min;
    final t = span <= 0
        ? 0.0
        : ((widget.value - widget.min) / span).clamp(0.0, 1.0);
    return LayoutBuilder(
      // The thumb gives way to the lens as the finger comes down, and comes back the same way
      builder: (context, box) => TweenAnimationBuilder<double>(
        duration: Motion.of(context, Motion.quick),
        tween: Tween(end: _held && enabled ? 1 : 0),
        builder: (context, lens, _) {
          final width = box.maxWidth.isFinite ? box.maxWidth : 0.0;
          final x = GlassSlider._edge + t * (width - 2 * GlassSlider._edge);
          return Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              SliderTheme(
                data: theme.copyWith(
                  thumbShape: lens == 1
                      ? SliderComponentShape.noThumb
                      : RoundSliderThumbShape(
                          enabledThumbRadius: GlassSlider._thumb * (1 - lens),
                        ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: GlassSlider._halo,
                  ),
                  trackShape: const RoundedRectSliderTrackShape(),
                ),
                child: Listener(
                  onPointerDown: (_) => _hold(true),
                  onPointerUp: (_) => _hold(false),
                  onPointerCancel: (_) => _hold(false),
                  child: Slider(
                    value: widget.value,
                    onChanged: widget.onChanged,
                    onChangeStart: widget.onChangeStart,
                    onChangeEnd: widget.onChangeEnd,
                    min: widget.min,
                    max: widget.max,
                    divisions: widget.divisions,
                    label: widget.label,
                    semanticFormatterCallback: widget.semanticFormatterCallback,
                    activeColor: widget.activeColor,
                    inactiveColor: widget.inactiveColor,
                  ),
                ),
              ),
              if (lens > 0)
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  child: Transform.translate(
                    offset: Offset(x - GlassSlider._lens.width / 2, 0),
                    child: IgnorePointer(
                      child: Center(
                        child: SizedBox.fromSize(
                          size: GlassSlider._lens,
                          child: LiquidGlassVisibility(
                            visibility: lens,
                            child: Glass(
                              alone: true,
                              clear: true,
                              borderRadius: BorderRadius.circular(
                                GlassSlider._lens.height / 2,
                              ),
                              child: const SizedBox.expand(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
