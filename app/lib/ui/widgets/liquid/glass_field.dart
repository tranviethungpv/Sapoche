import 'package:flutter/material.dart';

import '../../../data/glass_config.dart';
import '../../../theme/theme.dart';
import '../glass.dart';

/// A text field on glass: the [child] [TextField] draws no fill of its own; this provides a soft recessed translucent
/// surface that harmonizes with both light and dark sheets without glaring white in Light Mode.
class GlassField extends StatelessWidget {
  const GlassField({super.key, required this.child, this.radius = 14});

  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final light = p.brightness == Brightness.light;
    final borderRadius = BorderRadius.circular(radius);
    return ListenableBuilder(
      listenable: GlassConfig.modeChanges,
      builder: (context, _) {
        if (GlassConfig.classic) return _ClassicField(radius: radius, child: child);
        final solid = GlassConfig.mode == GlassMode.solid;
        final fill = solid
            ? Glass.tintOf(p, calm: true)
            : p.text.withValues(alpha: light ? 0.065 : 0.08);
        return ClipRRect(
          borderRadius: borderRadius,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: fill,
              borderRadius: borderRadius,
              border: Border.all(
                color: p.text.withValues(alpha: light ? 0.11 : 0.12),
              ),
            ),
            child: Material(type: MaterialType.transparency, child: child),
          ),
        );
      },
    );
  }
}

/// The field of 1.70, which the classic look keeps: a raised fill, and the accent round it while it has the focus.
class _ClassicField extends StatefulWidget {
  const _ClassicField({required this.child, required this.radius});

  final Widget child;
  final double radius;

  @override
  State<_ClassicField> createState() => _ClassicFieldState();
}

class _ClassicFieldState extends State<_ClassicField> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: p.surfaceRaised,
          borderRadius: BorderRadius.circular(widget.radius),
          border: _focused ? Border.all(color: p.primary, width: 1.5) : null,
        ),
        child: Material(type: MaterialType.transparency, child: widget.child),
      ),
    );
  }
}
