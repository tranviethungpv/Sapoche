import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/calm.dart';
import 'glass.dart' show GlassFadeTransition;

/// How long things take to move, and when they do not move at all. Every motion of the interface that is not the
/// person's finger asks here (`test/motion_coverage_test.dart` finds a time written by hand), and none runs while the
/// system's "reduce motion" is on or the phone is warm, in battery saver or set to "Light effects" ([Calm]).
///
/// As on iOS, what moves or changes size does it on a spring ([smooth], [snappy], [bouncy], for [spring] milliseconds),
/// and what only changes colour or fades does it on an easing curve for one of the short times.
abstract final class Motion {
  /// A press, a small thing that goes away.
  static const quick = 140;
  static const short = 180;
  static const medium = 240;
  static const long = 300;

  /// The colours of a cover giving way to those of the next, behind everything.
  static const tint = 900;

  /// How long the three springs run: 300 ms as Apple counts it (the time to all but arrive), and the rest to come to
  /// rest.
  static const spring = 480;

  static const curve = Curves.easeOutCubic;

  /// Apple's springs, by how far they go past their place: not at all, by a hair, and so that it is seen. For what
  /// slides or grows; for what is chosen or pressed; for what pops in.
  static const smooth = SpringCurve(0);
  static const snappy = SpringCurve(0.15);
  static const bouncy = SpringCurve(0.3);

  /// [smooth] for what a finger lets go of, which goes on at the finger's speed.
  static final release = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 350),
  );

  /// Whether motion is to be left out: the system's setting, or the phone being asked to do less.
  static bool reduced(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context) || Calm.on.value;

  /// Whether page, player and bar transitions should jump straight to their end: the system's "reduce motion" setting
  /// or the Minimal effects level ([Calm.minimal]).
  static bool still(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context) || Calm.minimal.value;

  /// [ms] milliseconds, or nothing while [reduced].
  static Duration of(BuildContext context, int ms) =>
      reduced(context) ? Duration.zero : Duration(milliseconds: ms);

  /// How a sheet rises and goes: the same for all of them.
  static AnimationStyle sheet(BuildContext context) => reduced(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(
          duration: Duration(milliseconds: spring),
          reverseDuration: Duration(milliseconds: long),
          curve: smooth,
          reverseCurve: FlippedCurve(smooth),
        );

  /// How what floats over a page (an alert, a menu, a sheet) comes and goes. "Reduce motion" is not no motion: as on iOS,
  /// what would slide or grow fades instead.
  static MotionPace pace(BuildContext context) => Calm.minimal.value
      ? MotionPace.none
      : MediaQuery.disableAnimationsOf(context)
      ? MotionPace.fade
      : Calm.on.value
      ? MotionPace.none
      : MotionPace.full;
}

/// Springs, a fade alone, or at once ([Motion.pace]).
enum MotionPace {
  none,
  fade,
  full;

  /// [ms] milliseconds on the springs; a fade is short, whatever it stands in for.
  Duration of(int ms) => switch (this) {
    none => Duration.zero,
    fade => const Duration(milliseconds: Motion.short),
    full => Duration(milliseconds: ms),
  };

  /// How see-through it is on the way: with the springs it is all there in the first third, so that its words are not
  /// read through the page's.
  Animatable<double> get opacity => CurveTween(
    curve: this == full
        ? const Interval(0, 0.3, curve: Curves.easeOut)
        : Curves.linear,
  );
}

/// The way of a spring of Apple's, `spring(duration:bounce:)`, over the whole time it runs: 1.6 times the duration it
/// is named by, when it is within a thousandth of its place whatever the bounce.
class SpringCurve extends Curve {
  const SpringCurve(this.bounce);

  /// 0 stops at its place, 0.3 goes 5% past it and back.
  final double bounce;

  @override
  double transformInternal(double t) {
    final x = 2 * math.pi * 1.6 * t;
    final z = 1 - bounce;
    if (z >= 1) return 1 - (1 + x) * math.exp(-x);
    final wd = math.sqrt(1 - z * z);
    return 1 -
        math.exp(-z * x) * (math.cos(wd * x) + z / wd * math.sin(wd * x));
  }
}

/// Waits that are not motion: how long until something is done or taken away.
abstract final class Waits {
  /// Nothing more was typed for this long: what is typed is searched for, or completed.
  static const typed = Duration(milliseconds: 450);
  static const typing = Duration(milliseconds: 250);

  /// How long a word about what was just done stays, and one with something to press.
  static const word = Duration(milliseconds: 1400);
  static const offer = Duration(milliseconds: 4000);

  /// How often what follows the song (the seek bar, the lyrics) looks where it is.
  static const beat = Duration(milliseconds: 200);
}

/// An [AnimatedSize] that is left out while motion is [Motion.reduced]: the size changes at once. Not an
/// [AnimatedSize] with no duration, which starts its animation in the middle of layout and fails there.
class MotionSize extends StatelessWidget {
  const MotionSize({super.key, required this.alignment, required this.child});

  final AlignmentGeometry alignment;
  final Widget child;

  @override
  Widget build(BuildContext context) => Motion.reduced(context)
      ? child
      : AnimatedSize(
          duration: const Duration(milliseconds: Motion.spring),
          curve: Motion.smooth,
          alignment: alignment,
          child: child,
        );
}

/// Comes in and goes with room being made for it along [axis], and a fade: in place of an `if` in a row or a column, which
/// moves what is beside it, and has it there, in one frame. What was shown last is drawn until it is gone.
class Reveal extends StatefulWidget {
  const Reveal({
    super.key,
    required this.shown,
    required this.axis,
    required this.child,
    this.onGlass = false,
  });

  final bool shown;
  final Axis axis;

  /// Whether [child] is glass that reads the page ([GlassFadeTransition]).
  final bool onGlass;
  final Widget child;

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  late final _anim = AnimationController(
    vsync: this,
    value: widget.shown ? 1 : 0,
    duration: const Duration(milliseconds: Motion.spring),
  )..addStatusListener((_) => setState(() {}));
  late final _room = CurvedAnimation(
    parent: _anim,
    curve: Motion.smooth,
    reverseCurve: Motion.smooth.flipped,
  );

  @override
  void didUpdateWidget(Reveal old) {
    super.didUpdateWidget(old);
    if (old.shown == widget.shown) return;
    if (Motion.reduced(context)) {
      _anim.value = widget.shown ? 1 : 0;
    } else {
      widget.shown ? _anim.forward() : _anim.reverse();
    }
  }

  @override
  void dispose() {
    _room.dispose();
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_anim.isDismissed) return const SizedBox.shrink();
    final across = widget.axis == Axis.horizontal;
    return IgnorePointer(
      ignoring: !widget.shown,
      child: AnimatedBuilder(
        animation: _room,
        builder: (context, child) => ClipRect(
          clipBehavior: _anim.isAnimating ? Clip.hardEdge : Clip.none,
          child: Align(
            alignment: AlignmentDirectional.topStart,
            widthFactor: across ? _room.value.clamp(0.0, 1.0) : null,
            heightFactor: across ? 1 : _room.value.clamp(0.0, 1.0),
            child: child,
          ),
        ),
        child: widget.onGlass
            ? GlassFadeTransition(opacity: _anim, child: widget.child)
            : FadeTransition(opacity: _anim, child: widget.child),
      ),
    );
  }
}

/// Pops its child in, small to full size with a fade, when it is first built after the page was: someone who just came
/// into the room. With [animate] false, or with motion [Motion.reduced], it is there at once.
class Pop extends StatefulWidget {
  const Pop({super.key, required this.animate, required this.child});

  final bool animate;
  final Widget child;

  @override
  State<Pop> createState() => _PopState();
}

class _PopState extends State<Pop> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: Motion.spring),
    value: widget.animate ? 0 : 1,
  );
  late final Animation<double> _scale = CurvedAnimation(
    parent: _controller,
    curve: Motion.bouncy,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started || !widget.animate) return;
    _started = true;
    if (Motion.reduced(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: CurvedAnimation(parent: _controller, curve: Curves.easeOut),
    child: ScaleTransition(
      scale: Tween(begin: 0.6, end: 1.0).animate(_scale),
      child: widget.child,
    ),
  );
}
