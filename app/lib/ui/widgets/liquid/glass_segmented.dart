import 'package:flutter/material.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart' show LiquidGlassVisibility;
import 'package:motor/motor.dart' as motor;

import '../../../data/glass_config.dart';
import '../../../theme/palette.dart';
import '../../../theme/theme.dart';
import '../focus_nav.dart';
import '../glass.dart';
import '../motion.dart';

/// A segmented control as iOS 27 draws it: a capsule of glass with a platter under the segment that is chosen. Held,
/// the capsule swells subtly and the platter lifts into a clear refractive lens that follows the finger with spring
/// physics (matching [LiquidTabBar]) and settles on the nearest segment when let go. In place of [SegmentedButton],
/// with the parts of it that the app uses: one segment is chosen, always.
///
/// Where glass is lightened (the effects, the system's reduced transparency) there is no lens: the platter moves to the
/// segment that is touched. Each segment is reached with the arrow keys and chosen with OK, and a screen reader hears a
/// group of buttons of which one is chosen.
class GlassSegmented<T> extends StatefulWidget {
  const GlassSegmented({
    super.key,
    required this.segments,
    required this.selected,
    required this.onSelectionChanged,
  });

  final List<ButtonSegment<T>> segments;

  /// The one segment that is chosen (a set, as [SegmentedButton] has it).
  final Set<T> selected;
  final ValueChanged<Set<T>>? onSelectionChanged;

  static const height = 48.0;

  @override
  State<GlassSegmented<T>> createState() => _GlassSegmentedState<T>();
}

class _GlassSegmentedState<T> extends State<GlassSegmented<T>>
    with TickerProviderStateMixin {
  static const _follow = motor.Motion.interactiveSpring(snapToEnd: true);
  static const _settleMotion = motor.Motion.bouncySpring(snapToEnd: true);
  static const _pressMotion = motor.Motion.smoothSpring(
    duration: Duration(milliseconds: 280),
    snapToEnd: true,
  );

  /// Where the platter is, in segments from the first (a fraction while it is dragged or on its way).
  late final _at = motor.SingleMotionController(
    motion: _settleMotion,
    vsync: this,
    initialValue: _index.toDouble(),
  );
  late final _press = motor.SingleMotionController(
    motion: _pressMotion,
    vsync: this,
    initialValue: 0,
  );
  bool _held = false;
  bool _dragged = false;

  double get _maxIndex =>
      (widget.segments.length - 1).clamp(0, 1 << 20).toDouble();

  int get _index {
    final i = widget.segments.indexWhere(
      (s) => widget.selected.contains(s.value),
    );
    return i < 0 ? 0 : i;
  }

  @override
  void didUpdateWidget(GlassSegmented<T> old) {
    super.didUpdateWidget(old);
    if (!_dragged) _settle();
  }

  @override
  void dispose() {
    _at.dispose();
    _press.dispose();
    super.dispose();
  }

  void _settle() {
    final to = _index.toDouble();
    if (_at.value == to) return;
    if (Motion.reduced(context)) {
      _at.value = to;
    } else {
      _at.motion = _settleMotion;
      _at.animateTo(to);
    }
  }

  void _choose(int i) {
    final segment = widget.segments[i];
    if (widget.onSelectionChanged == null || !segment.enabled) return;
    if (!widget.selected.contains(segment.value)) {
      widget.onSelectionChanged!({segment.value});
    }
    _settle();
  }

  void _setHeld(bool held) {
    if (_held == held || !mounted) return;
    setState(() => _held = held);
    if (!Motion.reduced(context)) {
      _press.animateTo(held ? 1 : 0);
    } else {
      _press.value = 0;
    }
  }

  void _dragStart(double dx, double each) {
    if (GlassConfig.mode == GlassMode.solid || Motion.reduced(context)) return;
    _dragged = true;
    _setHeld(true);
    _at.motion = _follow;
    _at.value = (dx / each - 0.5).clamp(-0.08, _maxIndex + 0.08);
  }

  void _dragTo(double dx, double each) {
    if (!_dragged) {
      _dragStart(dx, each);
      return;
    }
    _at.value = (dx / each - 0.5).clamp(-0.08, _maxIndex + 0.08);
  }

  void _dragEnd() {
    if (!_dragged) {
      _setHeld(false);
      return;
    }
    _dragged = false;
    _setHeld(false);
    final chosen = _at.value.round().clamp(0, widget.segments.length - 1);
    _choose(chosen);
    _settle();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: GlassConfig.liquid,
    builder: (context, liquid, _) => liquid ? _glassBuild(context) : _classicBuild(context),
  );

  /// The segmented button of 1.70, which the classic look keeps.
  Widget _classicBuild(BuildContext context) {
    final p = context.palette;
    return SegmentedButton<T>(
      showSelectedIcon: false,
      expandedInsets: EdgeInsets.zero,
      style: SegmentedButton.styleFrom(
        backgroundColor: Colors.transparent,
        selectedBackgroundColor: p.primaryContainer,
        selectedForegroundColor: p.onPrimaryContainer,
        foregroundColor: p.textSecondary,
        side: BorderSide(color: p.outline),
      ),
      segments: widget.segments,
      selected: widget.selected,
      onSelectionChanged: widget.onSelectionChanged,
    );
  }

  Widget _glassBuild(BuildContext context) {
    final p = context.palette;
    final n = widget.segments.length;
    final enabled = widget.onSelectionChanged != null;
    return Semantics(
      container: true,
      child: AnimatedBuilder(
        animation: _press,
        builder: (context, child) => Transform.scale(
          scale: 1 + 0.036 * _press.value,
          child: child,
        ),
        child: SizedBox(
          height: GlassSegmented.height,
          child: Glass(
            alone: true,
            borderRadius: BorderRadius.circular(GlassSegmented.height / 2),
            child: LayoutBuilder(
              builder: (context, box) {
                final each = box.maxWidth / n;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  // The segments carry the semantics (name, selected, tap); this one is only the finger's
                  excludeFromSemantics: true,
                  onTapUp: enabled
                      ? (d) => _choose(
                          (d.localPosition.dx / each).floor().clamp(0, n - 1),
                        )
                      : null,
                  onLongPressStart: enabled
                      ? (d) => _dragStart(d.localPosition.dx, each)
                      : null,
                  onLongPressMoveUpdate: enabled
                      ? (d) => _dragTo(d.localPosition.dx, each)
                      : null,
                  onLongPressEnd: enabled ? (_) => _dragEnd() : null,
                  onLongPressCancel: enabled ? _dragEnd : null,
                  onHorizontalDragStart: enabled
                      ? (d) => _dragStart(d.localPosition.dx, each)
                      : null,
                  onHorizontalDragUpdate: enabled
                      ? (d) => _dragTo(d.localPosition.dx, each)
                      : null,
                  onHorizontalDragEnd: enabled ? (_) => _dragEnd() : null,
                  onHorizontalDragCancel: enabled ? _dragEnd : null,
                  child: ListenableBuilder(
                    listenable: GlassConfig.modeChanges,
                    builder: (context, _) => AnimatedBuilder(
                      animation: Listenable.merge([_at, _press]),
                      builder: (context, _) {
                        // The platter gives way to the lens as the finger lifts it, and comes back the same way
                        final lens = enabled && GlassConfig.mode != GlassMode.solid
                            ? _press.value.clamp(0.0, 1.0)
                            : 0.0;
                        final grow = 5.0 * _press.value;
                        final platterLeft = _at.value * each + 4 - grow;
                        final platterWidth = each - 8 + 2 * grow;
                        final platterHeight =
                            GlassSegmented.height - 8 + 2 * grow;
                        return Stack(
                          clipBehavior: Clip.none,
                          children: [
                            if (lens < 1)
                              Positioned(
                                left: _at.value * each + 4,
                                top: 4,
                                width: each - 8,
                                height: GlassSegmented.height - 8,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: p.text.withValues(alpha: 0.14 * (1 - lens)),
                                    borderRadius: BorderRadius.circular(
                                      GlassSegmented.height,
                                    ),
                                  ),
                                ),
                              ),
                            Row(
                              children: [
                                for (var i = 0; i < n; i++)
                                  Expanded(
                                    child: _segment(
                                      p,
                                      i,
                                      (_at.value - i).abs() < 0.5,
                                    ),
                                  ),
                              ],
                            ),
                            // Mounted above the labels while held/dragged so the clear lens refracts & magnifies them,
                            // matching LiquidTabBar without interfering with single taps.
                            if (lens > 0)
                              Positioned(
                                left: platterLeft,
                                top: 4 - grow,
                                width: platterWidth,
                                height: platterHeight,
                                child: IgnorePointer(
                                  child: LiquidGlassVisibility(
                                    visibility: lens,
                                    child: Glass(
                                      alone: true,
                                      clear: true,
                                      borderRadius: BorderRadius.circular(
                                        platterHeight / 2,
                                      ),
                                      child: const SizedBox.expand(),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _segment(Palette p, int i, bool near) {
    final s = widget.segments[i];
    final on = widget.selected.contains(s.value);
    final usable = widget.onSelectionChanged != null && s.enabled;
    Widget label = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (s.icon != null)
          IconTheme.merge(data: const IconThemeData(size: 18), child: s.icon!),
        if (s.icon != null && s.label != null) const SizedBox(width: 6),
        // On one line: wrapped, large text was cut by the edge of the capsule. It grows a little with the text of the phone
        // and stops there, for all the segments to be of one size, and is drawn smaller still if one does not fit
        if (s.label != null)
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.15,
                child: DefaultTextStyle.merge(maxLines: 1, softWrap: false, child: s.label!),
              ),
            ),
          ),
      ],
    );
    // The unchosen words are the page's ink a little lightened, not textSecondary: on tinted glass that measured 3.3:1
    final ink = near || on ? p.text : p.text.withValues(alpha: 0.86);
    label = DefaultTextStyle.merge(
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
        color: ink.withValues(alpha: usable ? ink.a : 0.5),
        fontWeight: near || on ? FontWeight.w600 : FontWeight.w500,
      ),
      child: IconTheme.merge(
        data: IconThemeData(color: ink),
        child: label,
      ),
    );
    // MergeSemantics: the words of the segment are its name for a screen reader (the node has no label of its own)
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: on,
        enabled: usable,
        inMutuallyExclusiveGroup: true,
        tooltip: s.tooltip,
        onTap: usable ? () => _choose(i) : null,
        child: FocusTap(
          touch: false,
          onTap: usable ? () => _choose(i) : null,
          semantic: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Center(child: label),
          ),
        ),
      ),
    );
  }
}
