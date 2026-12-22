import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../data/app_log.dart';
import '../../data/calm.dart';
import '../widgets/artwork.dart';

/// How the full player moves between what it shows (a panel opened, the phone turned): the cover flying to its new
/// place and the columns gliding ([full]), a cross-fade alone ([fade]), or nothing ([none]).
/// `docs/plans/2026-12-22-player-motion.md`.
enum PlayerMotionLevel { full, fade, none }

abstract final class PlayerMotion {
  /// How long a change takes at [PlayerMotionLevel.full] and at [PlayerMotionLevel.fade].
  static const fullMs = 280;
  static const fadeMs = 180;

  /// The frames of a change slower than this are counted as slow: twice a frame of 60 Hz.
  static const slowFrame = Duration(milliseconds: 33);

  static bool _slowed = false;
  static String? _told;
  static PlayerMotionLevel? _last;

  /// The level in force for [context]: the effects level of Settings (or the one picked for a weak phone), the system's
  /// "reduce motion", a warm phone or battery saver, and whether this session found the changes too slow.
  static PlayerMotionLevel of(BuildContext context) {
    final (level, reason) = _resolve(context);
    _last = level;
    final line = 'player motion: level=${level.name} reason=$reason';
    if (line != _told) {
      _told = line;
      AppLog.k('ui', line);
    }
    return level;
  }

  static (PlayerMotionLevel, String) _resolve(BuildContext context) {
    if (Calm.minimal.value) return (PlayerMotionLevel.none, Calm.why);
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      return (PlayerMotionLevel.fade, 'reduce-motion');
    }
    if (Calm.light.value) return (PlayerMotionLevel.fade, Calm.why);
    if (Calm.on.value) return (PlayerMotionLevel.fade, 'warm');
    if (_slowed) return (PlayerMotionLevel.fade, 'slow-frames');
    return (PlayerMotionLevel.full, Calm.why);
  }

  /// What the exported log says of it: the last level the player was drawn at.
  static String get header => _last == null
      ? 'not drawn yet'
      : '${_last!.name}${_slowed ? ' (slowed this session)' : ''}';

  static Duration duration(PlayerMotionLevel level) => switch (level) {
    PlayerMotionLevel.full => const Duration(milliseconds: fullMs),
    PlayerMotionLevel.fade => const Duration(milliseconds: fadeMs),
    PlayerMotionLevel.none => Duration.zero,
  };

  /// Judges the gaps between the frames of one change at [PlayerMotionLevel.full]: when more than half of them (past the
  /// first two, which build the new layout) are [slowFrame] or longer, the rest of the session only cross-fades.
  static void judge(List<Duration> gaps, String what) {
    if (_slowed || gaps.length < 8) return;
    final counted = gaps.sublist(2);
    final slow = counted.where((g) => g >= slowFrame).length;
    if (slow * 2 <= counted.length) return;
    _slowed = true;
    final worst = counted.map((g) => g.inMilliseconds).reduce(math.max);
    AppLog.w(
      'ui',
      'player motion slowed: $slow/${counted.length} frames over ${slowFrame.inMilliseconds} ms '
          '(worst $worst ms) during $what, fade until restart',
    );
  }

  @visibleForTesting
  static void reset() {
    _slowed = false;
    _told = null;
    _last = null;
    _skipped.clear();
  }

  static final _skipped = <String>{};

  /// Says once a session why a cover did not fly where it would have.
  static void skipped(String why) {
    if (_skipped.add(why)) AppLog.w('ui', 'cover morph skipped: $why');
  }
}

/// Counts the gaps between the frames while [animation] runs and gives them to [PlayerMotion.judge] when it ends.
class FrameGapWatch {
  FrameGapWatch(this.animation, this.what) {
    animation.addListener(_tick);
    animation.addStatusListener(_status);
  }

  final Animation<double> animation;
  final String what;
  final _gaps = <Duration>[];
  Duration? _last;

  void _tick() {
    final now = SchedulerBinding.instance.currentFrameTimeStamp;
    final last = _last;
    if (last != null && now > last) _gaps.add(now - last);
    _last = now;
  }

  void _status(AnimationStatus status) {
    if (status == AnimationStatus.forward) {
      _gaps.clear();
      _last = null;
    } else if (status == AnimationStatus.completed) {
      PlayerMotion.judge(List.of(_gaps), what);
    }
  }

  void dispose() {
    animation.removeListener(_tick);
    animation.removeStatusListener(_status);
  }
}

/// What the full player changed to: a new [epoch] each time the panel opens or closes or the layout turns, which is
/// when its parts move (a window dragged to another size moves nothing: its parts follow at once).
class PlayerMotionScope extends InheritedWidget {
  const PlayerMotionScope({
    super.key,
    required this.epoch,
    required this.morph,
    required super.child,
  });

  final int epoch;
  final CoverMorph morph;

  static PlayerMotionScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PlayerMotionScope>();

  @override
  bool updateShouldNotify(PlayerMotionScope old) =>
      epoch != old.epoch || morph != old.morph;
}

/// The places a cover stands in the full player, and the one cover that flies between two of them when the player
/// changes: from where the cover was to where it is now, its corners going from the one to the other.
class CoverMorph extends ChangeNotifier {
  CoverMorph(TickerProvider vsync)
    : anim = AnimationController(
        vsync: vsync,
        duration: const Duration(milliseconds: PlayerMotion.fullMs),
      ) {
    anim.addListener(notifyListeners);
    anim.addStatusListener((s) {
      if (s == AnimationStatus.completed) {
        _flight = null;
        notifyListeners();
      }
    });
  }

  final AnimationController anim;
  final _slots = <MorphSlotState>[];
  int _stamp = 0;
  CoverFlight? _flight;
  CoverFlight? _pending;

  /// Where the cover is drawn now while it flies, in the space of [root].
  CoverFlight? get flight => _flight;

  /// When the cover goes from flying to standing: the place it lands in shows from here, and the flying one fades.
  static const landAt = 0.7;

  double get t => Curves.easeInOutCubic.transform(anim.value);

  int _register(MorphSlotState slot) {
    _slots.add(slot);
    return ++_stamp;
  }

  void _unregister(MorphSlotState slot) => _slots.remove(slot);

  /// The place shown last: the one made most recently that is still on the screen.
  MorphSlotState? _newest() {
    MorphSlotState? best;
    for (final s in _slots) {
      if (!s.mounted || s.box == null) continue;
      if (best == null || s.stamp > best.stamp) best = s;
    }
    return best;
  }

  /// How [slot] shows: hidden while a cover flies, except the place it lands in near the end.
  double opacityOf(MorphSlotState slot) {
    final f = _flight;
    if (f == null) return 1;
    return identical(slot, f.target) && anim.value >= landAt ? 1 : 0;
  }

  /// Before the player is laid out anew: where the cover stands now (or where it is in its flight), in [root]'s space.
  /// [from] and [to] are the window's sizes when the phone turned, so that the place is carried over in proportion.
  void capture(RenderBox root, {Size? from, Size? to}) {
    var start = _flight == null
        ? null
        : Rect.lerp(_flight!.from, _flight!.to, t);
    var radius = _flight?.radiusAt(t);
    final current = _flight?.target ?? _newest();
    if (start == null) {
      final box = current?.box;
      if (box == null || !box.attached || !box.hasSize) {
        _pending = null;
        return;
      }
      start = MatrixUtils.transformRect(
        box.getTransformTo(root),
        Offset.zero & box.size,
      );
      radius = current!.widget.radius;
    }
    if (from != null && to != null && from != to) {
      // The window turned: the place in proportion to the window, its shape kept
      final k = math.min(to.width / from.width, to.height / from.height);
      final c = start.center;
      start = Rect.fromCenter(
        center: Offset(
          c.dx / from.width * to.width,
          c.dy / from.height * to.height,
        ),
        width: start.width * k,
        height: start.height * k,
      );
    }
    _pending = CoverFlight(
      from: start,
      fromRadius: radius ?? 0,
      to: start,
      toRadius: radius ?? 0,
      url: current?.widget.url,
      natural: current?.widget.natural ?? start.longestSide,
      target: null,
    );
    // Standing where it was until the new layout is laid out, so that the frame between the two is not without it
    _flight = _pending;
    anim.value = 0;
    notifyListeners();
  }

  /// No flight after all: the places show again.
  void _stop() {
    anim.stop();
    _flight = null;
    notifyListeners();
  }

  /// After the player was laid out anew: flies from the place [capture] kept to where the cover is now.
  void land(RenderBox root) {
    final p = _pending;
    _pending = null;
    if (p == null) return;
    final target = _newest();
    final box = target?.box;
    if (target == null || box == null || !box.attached || !box.hasSize) {
      // A picture (the video) or no cover at all where the player went
      _stop();
      return;
    }
    final end = MatrixUtils.transformRect(
      box.getTransformTo(root),
      Offset.zero & box.size,
    );
    final moved =
        (end.center - p.from.center).distance > 2 ||
        (end.width - p.from.width).abs() > 2 ||
        (end.height - p.from.height).abs() > 2;
    if (!moved) {
      _stop();
      return;
    }
    if (target.widget.url != p.url) {
      PlayerMotion.skipped('another song in the new place');
      _stop();
      return;
    }
    _flight = CoverFlight(
      from: p.from,
      fromRadius: p.fromRadius,
      to: end,
      toRadius: target.widget.radius,
      url: target.widget.url,
      natural: target.widget.natural,
      target: target,
    );
    anim.forward(from: 0);
    notifyListeners();
  }

  @override
  void dispose() {
    anim.dispose();
    super.dispose();
  }
}

/// One flight of the cover: from a place to another, with the corners of each.
@immutable
class CoverFlight {
  const CoverFlight({
    required this.from,
    required this.fromRadius,
    required this.to,
    required this.toRadius,
    required this.url,
    required this.natural,
    required this.target,
  });

  final Rect from;
  final double fromRadius;
  final Rect to;
  final double toRadius;
  final String? url;

  /// The size the picture is decoded at where it lands, so that the flying one is that very picture.
  final double natural;
  final MorphSlotState? target;

  /// The place at [t], on whole pixels of a screen of [ratio]: a box between two pixels leaves a line under a mask.
  Rect rectAt(double t, double ratio) {
    final r = Rect.lerp(from, to, t)!;
    double s(double v) => (v * ratio).roundToDouble() / ratio;
    return Rect.fromLTRB(s(r.left), s(r.top), s(r.right), s(r.bottom));
  }

  double radiusAt(double t) => fromRadius + (toRadius - fromRadius) * t;
}

/// A place a cover stands in: hidden while a cover flies to it or from it, so that the two are never seen at once.
/// [url], [radius] and [natural] are what the flying cover is drawn with.
class MorphSlot extends StatefulWidget {
  const MorphSlot({
    super.key,
    required this.url,
    required this.radius,
    required this.natural,
    required this.child,
  });

  final String? url;
  final double radius;
  final double natural;
  final Widget child;

  @override
  State<MorphSlot> createState() => MorphSlotState();
}

class MorphSlotState extends State<MorphSlot> {
  CoverMorph? _morph;
  int stamp = 0;
  final _key = GlobalKey();

  RenderBox? get box {
    final b = _key.currentContext?.findRenderObject();
    return b is RenderBox && b.attached && b.hasSize ? b : null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final morph = PlayerMotionScope.maybeOf(context)?.morph;
    if (morph != _morph) {
      _morph?._unregister(this);
      _morph = morph;
      if (morph != null) stamp = morph._register(this);
    }
  }

  @override
  void dispose() {
    _morph?._unregister(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final morph = _morph;
    final child = KeyedSubtree(key: _key, child: widget.child);
    if (morph == null) return child;
    return ListenableBuilder(
      listenable: morph,
      child: child,
      builder: (context, child) =>
          Opacity(opacity: morph.opacityOf(this), child: child),
    );
  }
}

/// The cover while it flies, drawn over the whole player.
class CoverFlightLayer extends StatelessWidget {
  const CoverFlightLayer({super.key, required this.morph});

  final CoverMorph morph;

  @override
  Widget build(BuildContext context) {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    return ListenableBuilder(
      listenable: morph,
      builder: (context, _) {
        final f = morph.flight;
        if (f == null) return const SizedBox.shrink();
        final t = morph.t;
        final rect = f.rectAt(t, ratio);
        final v = morph.anim.value;
        final fade = v < CoverMorph.landAt
            ? 1.0
            : 1 - (v - CoverMorph.landAt) / (1 - CoverMorph.landAt);
        return Stack(
          children: [
            Positioned.fromRect(
              rect: rect,
              child: IgnorePointer(
                child: Opacity(
                  opacity: fade.clamp(0.0, 1.0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(f.radiusAt(t)),
                    // The picture decoded at the size it lands at, cut to the place as the full cover cuts it
                    child: FittedBox(
                      fit: BoxFit.cover,
                      clipBehavior: Clip.hardEdge,
                      child: Artwork(
                        url: f.url,
                        size: f.natural,
                        radius: 0,
                        sharp: true,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Changes what a place of the player shows: at [PlayerMotionLevel.full] the old fades out quickly and the new fades in
/// rising 8 dp (Material's "fade through"); at [PlayerMotionLevel.fade] a plain cross-fade; at none, at once. The child
/// must have a key that differs for each thing it shows. One that is still fading out when it is shown again comes back
/// from where it is, as the same widget: an [AnimatedSwitcher] would put in a second one beside it, and the cover's
/// [GlobalKey] would then be in the tree twice.
class PlayerSwitcher extends StatefulWidget {
  const PlayerSwitcher({super.key, required this.child});

  final Widget child;

  @override
  State<PlayerSwitcher> createState() => _PlayerSwitcherState();
}

class _Shown {
  _Shown(this.child, this.anim);

  Widget child;
  final AnimationController anim;

  Key? get key => child.key;
}

class _PlayerSwitcherState extends State<PlayerSwitcher>
    with TickerProviderStateMixin {
  late _Shown _current;
  final _leaving = <_Shown>[];
  var _level = PlayerMotionLevel.full;
  var _started = false;

  _Shown _make(Widget child, double value) {
    final shown = _Shown(
      child,
      AnimationController(
        vsync: this,
        value: value,
        duration: PlayerMotion.duration(_level),
      ),
    );
    shown.anim.addStatusListener((status) {
      if (status == AnimationStatus.dismissed) _drop(shown);
    });
    return shown;
  }

  /// Takes out one that has faded out, after the frame when it faded out while this was being built.
  void _drop(_Shown shown) {
    if (identical(shown, _current) || !_leaving.contains(shown)) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => _drop(shown));
      return;
    }
    if (!mounted) return;
    setState(() => _leaving.remove(shown));
    shown.anim.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _level = PlayerMotion.of(context);
    if (!_started) {
      _started = true;
      _current = _make(widget.child, 1);
    }
  }

  @override
  void didUpdateWidget(PlayerSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    final child = widget.child;
    if (child.key == _current.key) {
      _current.child = child;
      return;
    }
    final duration = PlayerMotion.duration(_level);
    if (_level == PlayerMotionLevel.none) {
      for (final s in [..._leaving, _current]) {
        s.anim.dispose();
      }
      _leaving.clear();
      _current = _make(child, 1);
      return;
    }
    final before = _current;
    _leaving.add(before);
    // One still fading out comes back from where it is
    final back = _leaving.where((s) => s.key == child.key).firstOrNull;
    if (back != null) {
      _leaving.remove(back);
      back.child = child;
      _current = back;
    } else {
      _current = _make(child, 0);
    }
    for (final s in [before, _current]) {
      s.anim.duration = duration;
    }
    before.anim.reverse();
    _current.anim.forward();
  }

  @override
  void dispose() {
    for (final s in [..._leaving, _current]) {
      s.anim.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        for (final s in [..._leaving, _current])
          KeyedSubtree(
            key: ObjectKey(s),
            child: switch (_level) {
              PlayerMotionLevel.full => _FadeThrough(
                animation: s.anim,
                ratio: ratio,
                child: s.child,
              ),
              PlayerMotionLevel.fade => FadeTransition(
                opacity: s.anim,
                child: s.child,
              ),
              PlayerMotionLevel.none => s.child,
            },
          ),
      ],
    );
  }
}

class _FadeThrough extends AnimatedWidget {
  const _FadeThrough({
    required Animation<double> animation,
    required this.ratio,
    required this.child,
  }) : super(listenable: animation);

  final double ratio;
  final Widget child;

  /// The old one is gone in the first third; the new one comes in the last two.
  static const _split = 0.32;

  @override
  Widget build(BuildContext context) {
    final a = listenable as Animation<double>;
    final v = a.value;
    final leaving = a.status == AnimationStatus.reverse;
    final double opacity;
    double rise = 0;
    if (leaving) {
      opacity = ((v - (1 - _split)) / _split).clamp(0.0, 1.0);
    } else {
      final k = Curves.easeOutCubic.transform(
        ((v - _split) / (1 - _split)).clamp(0.0, 1.0),
      );
      opacity = k;
      rise = 8 * (1 - k);
    }
    return Opacity(
      opacity: opacity,
      child: Transform.translate(
        offset: Offset(0, (rise * ratio).roundToDouble() / ratio),
        child: child,
      ),
    );
  }
}

/// Fades its child in when it is first built with [animate]: the player laid out anew when the phone turned, under the
/// cover flying to its new place.
class EntranceFade extends StatefulWidget {
  const EntranceFade({super.key, required this.animate, required this.child});

  final bool animate;
  final Widget child;

  @override
  State<EntranceFade> createState() => _EntranceFadeState();
}

class _EntranceFadeState extends State<EntranceFade>
    with SingleTickerProviderStateMixin {
  AnimationController? _anim;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_anim != null || !widget.animate) return;
    final level = PlayerMotion.of(context);
    if (level == PlayerMotionLevel.none) return;
    _anim = AnimationController(
      vsync: this,
      duration: PlayerMotion.duration(level),
    )..forward();
  }

  @override
  void dispose() {
    _anim?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = _anim;
    if (a == null) return widget.child;
    return FadeTransition(opacity: a, child: widget.child);
  }
}
