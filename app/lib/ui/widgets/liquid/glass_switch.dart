import 'package:flutter/material.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart' show LiquidGlassVisibility;
import 'package:motor/motor.dart' as motor;

import '../../../data/glass_config.dart';
import '../../../theme/palette.dart';
import '../../../theme/theme.dart';
import '../focus_nav.dart';
import '../glass.dart';
import '../motion.dart';

/// A switch as iOS 26/27 draws it: a capsule track and an elongated pill thumb that lifts into a clear refractive
/// liquid glass droplet while held or dragged, stretching organically with spring physics and snapping cleanly into
/// place when released.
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

  static const width = 62.0;
  static const height = 28.0;

  /// The thumb at rest, and lifted under a finger as an overhanging refractive glass droplet (matching iOS 26/27:
  /// taller and wider than the track so the shrunk track and chromatic rim show cleanly above and below).
  static const _rest = Size(38, 22);
  static const _held = Size(54, 38);
  static const _inset = 3.0;

  @override
  State<GlassSwitch> createState() => _GlassSwitchState();
}

class _GlassSwitchState extends State<GlassSwitch>
    with TickerProviderStateMixin {
  static const _follow = motor.Motion.interactiveSpring(snapToEnd: true);
  static const _snap = motor.Motion.bouncySpring(snapToEnd: true);
  static const _lift = motor.Motion.smoothSpring(
    duration: Duration(milliseconds: 240),
    snapToEnd: true,
  );

  late final _at = motor.SingleMotionController(
    motion: _snap,
    vsync: this,
    initialValue: widget.value ? 1 : 0,
  );
  late final _press = motor.SingleMotionController(
    motion: _lift,
    vsync: this,
    initialValue: 0,
  );
  bool _held = false;
  bool _dragged = false;
  double _stretch = 0;

  bool get _enabled => widget.onChanged != null;

  /// How far the thumb goes from one side to the other.
  static const _travel = 62.0 - 38.0 - 2 * 3.0;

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
    _press.dispose();
    super.dispose();
  }

  void _settle(bool on) {
    final target = on ? 1.0 : 0.0;
    if (Motion.reduced(context)) {
      _at.value = target;
    } else {
      _at.motion = _snap;
      _at.animateTo(target);
    }
  }

  void _toggle() {
    if (!_enabled) return;
    widget.onChanged!(!widget.value);
  }

  void _drag(DragUpdateDetails d) {
    if (!_enabled) return;
    _dragged = true;
    final next = (_at.value + d.delta.dx / _travel).clamp(0.0, 1.0);
    _stretch = (d.delta.dx.abs() * 0.45).clamp(0.0, 6.0);
    _at.motion = _follow;
    _at.value = next;
  }

  void _dragEnd() {
    if (!_dragged) return;
    _dragged = false;
    _stretch = 0;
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
    if (_held == held || !mounted) return;
    setState(() {
      _held = held;
      if (!held) _stretch = 0;
    });
    if (!Motion.reduced(context)) {
      _press.animateTo(held ? 1 : 0);
    } else {
      _press.value = 0;
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: GlassConfig.liquid,
    builder: (context, liquid, _) => liquid
        ? _glassBuild(context)
        : ExcludeFocus(
            excluding: !widget.focusable,
            child: Switch(value: widget.value, onChanged: widget.onChanged),
          ),
  );

  Widget _glassBuild(BuildContext context) {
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
                    listenable: GlassConfig.modeChanges,
                    builder: (context, _) => AnimatedBuilder(
                      animation: Listenable.merge([_at, _press]),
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
    final lift = _press.value.clamp(0.0, 1.0);
    final fade = _enabled ? 1.0 : 0.5;
    final track = Color.lerp(
      p.outlineSoft,
      p.primary,
      t,
    )!.withValues(alpha: fade);
    // The white thumb gives way to the droplet as the finger lifts it, and comes back the same way
    final glassy = _enabled && GlassConfig.mode != GlassMode.solid ? lift : 0.0;
    final w =
        GlassSwitch._rest.width +
        (GlassSwitch._held.width - GlassSwitch._rest.width) * lift +
        _stretch;
    final h =
        GlassSwitch._rest.height +
        (GlassSwitch._held.height - GlassSwitch._rest.height) * lift;
    final left =
        GlassSwitch._inset + _travel * t - (w - GlassSwitch._rest.width) / 2;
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
          Positioned(
            left: left,
            top: (GlassSwitch.height - h) / 2,
            width: w,
            height: h,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (glassy < 1)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: fade * (1 - glassy)),
                      borderRadius: BorderRadius.circular(h / 2),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.2 * (1 - glassy)),
                          blurRadius: 4,
                          offset: const Offset(0, 1.5),
                        ),
                      ],
                    ),
                  ),
                if (glassy > 0)
                  LiquidGlassVisibility(
                    visibility: glassy,
                    child: Glass(
                      alone: true,
                      clear: true,
                      clearSettings: Glass.switchLensSettings,
                      borderRadius: BorderRadius.circular(h / 2),
                      child: const SizedBox.expand(),
                    ),
                  ),
              ],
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
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: GlassConfig.liquid,
    builder: (context, liquid, _) => liquid ? _glassTile() : _classicTile(),
  );

  /// The row of 1.70, which the classic look keeps.
  Widget _classicTile() => SwitchListTile(
    value: value,
    onChanged: onChanged,
    title: title,
    subtitle: subtitle,
    secondary: secondary,
    contentPadding: contentPadding,
  );

  Widget _glassTile() => MergeSemantics(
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
