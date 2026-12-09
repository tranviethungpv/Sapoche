import 'package:flutter/material.dart';

import '../../../data/glass_config.dart';
import '../../../theme/palette.dart';
import '../../../theme/theme.dart';
import '../focus_nav.dart';
import '../glass.dart';
import '../motion.dart';

/// A segmented control as iOS 27 draws it: a capsule of glass with a platter under the segment that is chosen. Held,
/// the platter lifts into a clear lens that follows the finger across the segments and settles on the nearest one when
/// it is let go; touched, the platter goes to that segment. In place of [SegmentedButton], with the parts of it that the
/// app uses: one segment is chosen, always.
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
    with SingleTickerProviderStateMixin {
  /// Where the platter is, in segments from the first (a fraction while it is dragged or on its way).
  late final AnimationController _at = AnimationController(
    vsync: this,
    value: _index.toDouble(),
    lowerBound: 0,
    upperBound: (widget.segments.length - 1).clamp(0, 1 << 20).toDouble(),
    duration: const Duration(milliseconds: 260),
  );
  bool _held = false;
  bool _dragged = false;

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
    super.dispose();
  }

  void _settle() {
    final to = _index.toDouble();
    if (_at.value == to) return;
    if (Motion.reduced(context)) {
      _at.value = to;
    } else {
      _at.animateTo(to, curve: Curves.easeOutBack);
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

  void _hold(bool held) {
    if (_held != held && mounted) setState(() => _held = held);
  }

  void _dragTo(double dx, double each) {
    if (GlassConfig.mode == GlassMode.solid || Motion.reduced(context)) return;
    _dragged = true;
    _at.value = (dx / each - 0.5).clamp(0.0, _at.upperBound);
  }

  void _dragEnd() {
    if (!_dragged) return;
    _dragged = false;
    _choose(_at.value.round());
    _settle();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final n = widget.segments.length;
    final enabled = widget.onSelectionChanged != null;
    return Semantics(
      container: true,
      child: SizedBox(
        height: GlassSegmented.height,
        child: Glass(
          alone: true,
          borderRadius: BorderRadius.circular(GlassSegmented.height / 2),
          child: LayoutBuilder(
            builder: (context, box) {
              final each = box.maxWidth / n;
              return Listener(
                onPointerDown: (_) => _hold(true),
                onPointerUp: (_) => _hold(false),
                onPointerCancel: (_) => _hold(false),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragUpdate: enabled
                      ? (d) => _dragTo(d.localPosition.dx, each)
                      : null,
                  onHorizontalDragEnd: (_) => _dragEnd(),
                  onHorizontalDragCancel: _dragEnd,
                  child: ListenableBuilder(
                    listenable: GlassConfig.changes,
                    builder: (context, _) => AnimatedBuilder(
                      animation: _at,
                      builder: (context, _) {
                        final lens =
                            _held &&
                            enabled &&
                            GlassConfig.mode != GlassMode.solid;
                        return Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Positioned(
                              left: _at.value * each + 4,
                              top: 4,
                              width: each - 8,
                              height: GlassSegmented.height - 8,
                              child: lens
                                  ? Glass(
                                      alone: true,
                                      clear: true,
                                      borderRadius: BorderRadius.circular(
                                        GlassSegmented.height,
                                      ),
                                      child: const SizedBox.expand(),
                                    )
                                  : DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: p.text.withValues(alpha: 0.14),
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
                          ],
                        );
                      },
                    ),
                  ),
                ),
              );
            },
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
        if (s.label != null) Flexible(child: s.label!),
      ],
    );
    label = DefaultTextStyle.merge(
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
        color: (near || on ? p.text : p.textSecondary).withValues(
          alpha: usable ? 1 : 0.5,
        ),
        fontWeight: near || on ? FontWeight.w600 : FontWeight.w500,
      ),
      child: IconTheme.merge(
        data: IconThemeData(color: near || on ? p.text : p.textSecondary),
        child: label,
      ),
    );
    return Semantics(
      button: true,
      selected: on,
      enabled: usable,
      inMutuallyExclusiveGroup: true,
      tooltip: s.tooltip,
      onTap: usable ? () => _choose(i) : null,
      child: ExcludeSemantics(
        child: FocusTap(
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
