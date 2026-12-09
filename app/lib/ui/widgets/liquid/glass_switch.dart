import 'package:flutter/material.dart';

import '../../../data/glass_config.dart';
import '../../../theme/palette.dart';
import '../../../theme/theme.dart';
import '../focus_nav.dart';
import '../glass.dart';
import '../motion.dart';

/// A switch as iOS 27 draws it: a capsule track and a pill for a thumb, which turns into clear glass, a little bigger,
/// while a finger holds it, so the track shows through (and, held on a device that bends, is bent). Dragged, the thumb
/// follows the finger and lands on the nearer side; touched, it goes to the other side.
///
/// Like the [Switch] it stands in for: a switch with no [onChanged] is faded and cannot be turned, it is reached with
/// the arrow keys and turned with OK, and a screen reader hears it as a toggle.
class GlassSwitch extends StatefulWidget {
  const GlassSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.focusable = true,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;

  /// False in a row that takes the focus itself, so that the arrows do not stop twice on the same spot.
  final bool focusable;

  static const width = 60.0;
  static const height = 32.0;

  /// The thumb at rest, and under a finger.
  static const _rest = Size(36, 26);
  static const _held = Size(46, 30);
  static const _inset = 3.0;

  @override
  State<GlassSwitch> createState() => _GlassSwitchState();
}

class _GlassSwitchState extends State<GlassSwitch>
    with SingleTickerProviderStateMixin {
  late final AnimationController _at = AnimationController(
    vsync: this,
    value: widget.value ? 1 : 0,
    duration: const Duration(milliseconds: 220),
  );
  bool _held = false;
  bool _dragged = false;

  bool get _enabled => widget.onChanged != null;

  /// How far the thumb goes from one side to the other.
  static const _travel = 60.0 - 36.0 - 2 * 3.0;

  @override
  void didUpdateWidget(GlassSwitch old) {
    super.didUpdateWidget(old);
    if (widget.value != old.value && !_dragged) {
      _settle(widget.value);
    }
  }

  @override
  void dispose() {
    _at.dispose();
    super.dispose();
  }

  void _settle(bool on) {
    if (Motion.reduced(context)) {
      _at.value = on ? 1 : 0;
    } else {
      _at.animateTo(on ? 1 : 0, curve: Curves.easeOutBack);
    }
  }

  void _toggle() {
    if (!_enabled) return;
    widget.onChanged!(!widget.value);
  }

  void _drag(DragUpdateDetails d) {
    if (!_enabled) return;
    _dragged = true;
    _at.value = (_at.value + d.delta.dx / _travel).clamp(0.0, 1.0);
  }

  void _dragEnd() {
    if (!_dragged) return;
    _dragged = false;
    final on = _at.value > 0.5;
    if (on != widget.value) {
      widget.onChanged?.call(on);
    }
    // The parent may not take the new value: the thumb goes to where the value is
    _settle(on);
    Future.microtask(() {
      if (mounted) _settle(widget.value);
    });
  }

  void _hold(bool held) {
    if (_held != held && mounted) setState(() => _held = held);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      toggled: widget.value,
      enabled: _enabled,
      onTap: _enabled ? _toggle : null,
      child: ExcludeSemantics(
        child: FocusTap(
          onTap: _enabled ? _toggle : null,
          semantic: false,
          focusable: widget.focusable,
          child: Listener(
            onPointerDown: (_) => _hold(true),
            onPointerUp: (_) => _hold(false),
            onPointerCancel: (_) => _hold(false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragUpdate: _drag,
              onHorizontalDragEnd: (_) => _dragEnd(),
              onHorizontalDragCancel: _dragEnd,
              child: SizedBox(
                width: GlassSwitch.width,
                // 48 high to be touched, the track is drawn in the middle
                height: 48,
                child: Center(
                  child: ListenableBuilder(
                    listenable: GlassConfig.changes,
                    builder: (context, _) => AnimatedBuilder(
                      animation: _at,
                      builder: (context, _) => _draw(p),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _draw(Palette p) {
    final t = _at.value.clamp(0.0, 1.0);
    final fade = _enabled ? 1.0 : 0.5;
    final track = Color.lerp(
      p.outlineSoft,
      p.primary,
      t,
    )!.withValues(alpha: fade);
    final thumb = Color.lerp(p.textTertiary, p.onPrimary, t)!;
    final glassy = _held && _enabled && GlassConfig.mode != GlassMode.solid;
    final size = _held && _enabled ? GlassSwitch._held : GlassSwitch._rest;
    final left =
        GlassSwitch._inset +
        _travel * t -
        (size.width - GlassSwitch._rest.width) / 2;
    return SizedBox(
      width: GlassSwitch.width,
      height: GlassSwitch.height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: track,
                borderRadius: BorderRadius.circular(GlassSwitch.height / 2),
              ),
            ),
          ),
          AnimatedPositioned(
            duration: _dragged ? Duration.zero : Motion.of(context, 140),
            curve: Curves.easeOut,
            left: left,
            top: (GlassSwitch.height - size.height) / 2,
            width: size.width,
            height: size.height,
            child: glassy
                ? Glass(
                    alone: true,
                    clear: true,
                    borderRadius: BorderRadius.circular(size.height / 2),
                    child: const SizedBox.expand(),
                  )
                : DecoratedBox(
                    decoration: BoxDecoration(
                      color: thumb.withValues(alpha: fade),
                      borderRadius: BorderRadius.circular(size.height / 2),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// A row with a [GlassSwitch] at its end, in place of a `SwitchListTile`: touching the row turns the switch.
class GlassSwitchTile extends StatelessWidget {
  const GlassSwitchTile({
    super.key,
    required this.value,
    required this.onChanged,
    required this.title,
    this.subtitle,
    this.secondary,
    this.contentPadding,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final Widget title;
  final Widget? subtitle;
  final Widget? secondary;
  final EdgeInsetsGeometry? contentPadding;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: ListTile(
      title: title,
      subtitle: subtitle,
      leading: secondary,
      contentPadding: contentPadding,
      enabled: onChanged != null,
      onTap: onChanged == null ? null : () => onChanged!(!value),
      trailing: GlassSwitch(
        value: value,
        onChanged: onChanged,
        focusable: false,
      ),
    ),
  );
}
