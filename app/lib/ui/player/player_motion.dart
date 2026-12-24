import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../data/app_log.dart';
import '../../data/calm.dart';
import '../widgets/artwork.dart';

/// How the full player moves between what it shows (a panel opened, the phone turned): the cover flying to its new
/// place on a spring and the parts fading out where they stand and in rising ([full]), a cross-fade alone ([fade]), or
/// nothing ([none]).
/// `docs/plans/2026-12-22-player-motion.md`.
enum PlayerMotionLevel { full, fade, none }

abstract final class PlayerMotion {
  /// How long a change of what a place shows takes at [PlayerMotionLevel.full] (the old gone in [outMs], the new in
  /// after [inDelayMs]) and at [PlayerMotionLevel.fade]. Taken from Apple Music (owner's recording, 2026-12-22).
  static const fullMs = 400;
  static const outMs = 140;
  static const inDelayMs = 100;
  static const fadeMs = 180;

  /// How long the cover's flight takes: a spring that is 98% there after about 290 ms; the rest only lets it rest
  /// exactly ([CoverSpring]).
  static const coverMs = 500;

  /// How far a new part rises as it comes in.
  static const rise = 16.0;

  /// How far a panel comes in from the right as it opens on a player on its side, and what it takes the place of goes
  /// to the left (and back as it closes), on the spring the cover moves on ([PlayerSwitcher.depth]).
  static const slide = 72.0;

  /// The same upright, where it goes up and down with the cover: a panel comes from under the cover that shrinks to the
  /// top, and the song goes up with it; back, the panel goes down as the cover grows. Of the height of its place, at most
  /// [liftMost].
  static const lift = 0.4;
  static const liftMost = 200.0;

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

/// A spring through [PlayerMotion.coverMs] that stops at its place without going past it, as Apple Music's covers do
/// when a panel opens or closes. Fitted to the owner's recording frame by frame (30 a second, 2026-12-22): 15, 41, 62,
/// 77, 86, 92, 96, 98% of the way. Only a cover that begins to play goes past its size and back.
class CoverSpring extends Curve {
  const CoverSpring();

  static const _w = 20.0;

  @override
  double transformInternal(double t) {
    final x = _w * t * PlayerMotion.coverMs / 1000;
    return 1 - (1 + x) * math.exp(-x);
  }
}

/// Where a cover melts into the colours behind it: from [footSolid] of its height down to [footClear] it fades out, and
/// from [rightSolid] of its width to [rightClear]. 1 and 1 is no melt on that edge. [footShade] is how much of its light
/// the picture has lost by the time its foot is gone: words stand over the last of it, and a white cover would drown them.
@immutable
class CoverMelt {
  const CoverMelt({
    this.footSolid = 1,
    this.footClear = 1,
    this.footShade = 0,
    this.rightSolid = 1,
    this.rightClear = 1,
  });

  static const none = CoverMelt();

  final double footSolid, footClear, footShade, rightSolid, rightClear;

  bool get melts => footSolid < 0.999 || rightSolid < 0.999;

  static CoverMelt lerp(CoverMelt a, CoverMelt b, double t) {
    double l(double x, double y) => (x + (y - x) * t).clamp(0.0, 1.0);
    return CoverMelt(
      footSolid: l(a.footSolid, b.footSolid),
      footClear: l(a.footClear, b.footClear),
      footShade: l(a.footShade, b.footShade),
      rightSolid: l(a.rightSolid, b.rightSolid),
      rightClear: l(a.rightClear, b.rightClear),
    );
  }

  /// The mask of one edge, for a [ShaderMask] with [BlendMode.dstIn].
  static Shader _edge(Rect rect, bool foot, double solid, double clear) =>
      LinearGradient(
        begin: foot ? Alignment.topCenter : Alignment.centerLeft,
        end: foot ? Alignment.bottomCenter : Alignment.centerRight,
        colors: const [Color(0xFF000000), Color(0xFF000000), Color(0x00000000)],
        stops: [0, solid, math.max(solid, clear)],
      ).createShader(rect);

  /// How much of the picture is seen at [y] of its height, and how much of its own light it has there: both ease off.
  ({double seen, double light}) footAt(double y) {
    final span = footClear - footSolid;
    final t = span <= 0
        ? (y < footSolid ? 0.0 : 1.0)
        : ((y - footSolid) / span).clamp(0.0, 1.0);
    final eased = t * t * (3 - 2 * t);
    return (seen: 1 - eased, light: 1 - footShade * eased);
  }

  /// The mask of the foot where the picture darkens as it goes, for a [ShaderMask] with [BlendMode.modulate]: the grey
  /// of each stop takes the light and its alpha the picture.
  Shader _shadedFoot(Rect rect) {
    const steps = 8;
    final stops = [
      for (var i = 0; i <= steps; i++)
        footSolid + (footClear - footSolid) * i / steps,
    ];
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        for (final y in stops)
          Color.from(
            alpha: footAt(y).seen,
            red: footAt(y).light,
            green: footAt(y).light,
            blue: footAt(y).light,
          ),
      ],
      stops: stops,
    ).createShader(rect);
  }

  /// [child] under this melt.
  Widget wrap(Widget child) {
    var w = child;
    if (footSolid < 0.999) {
      w = ShaderMask(
        blendMode: footShade > 0 ? BlendMode.modulate : BlendMode.dstIn,
        shaderCallback: (r) => footShade > 0
            ? _shadedFoot(r)
            : _edge(r, true, footSolid, footClear),
        child: w,
      );
    }
    if (rightSolid < 0.999) {
      w = ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (r) => _edge(r, false, rightSolid, rightClear),
        child: w,
      );
    }
    return w;
  }
}

/// The places a cover stands in the full player, and the one cover that flies between two of them when the player
/// changes: from where the cover was to where it is now, its corners, shadow and melting edges going from the one to the
/// other, so that it is the same picture in the same shape where it leaves and where it lands.
class CoverMorph extends ChangeNotifier {
  CoverMorph(TickerProvider vsync)
    : anim = AnimationController(
        vsync: vsync,
        duration: const Duration(milliseconds: PlayerMotion.coverMs),
      ) {
    anim.addListener(() {
      _follow();
      notifyListeners();
    });
    anim.addStatusListener((s) {
      if (s == AnimationStatus.completed) {
        _flight = null;
        _root = null;
        notifyListeners();
      }
    });
  }

  /// The space the flight is measured in, while one flies.
  RenderBox? _root;

  /// Where the place it flies to is now. It moves while the cover flies (the panel it is in rises as it shows, a
  /// layout settles), and a cover flying to where the place was when it left lands beside it and jumps in (owner
  /// 2026-12-22): so it flies to where the place is each frame, as laid out in the last one.
  void _follow() {
    final f = _flight;
    final root = _root;
    final box = f?.target?.box;
    if (f == null || root == null || box == null || !root.attached) return;
    final to = f.target!.restingIn(root)!;
    if (to != f.to) _flight = f.towards(to);
  }

  final AnimationController anim;
  final _slots = <MorphSlotState>[];
  int _stamp = 0;
  CoverFlight? _flight;
  CoverFlight? _pending;

  /// Where the cover is drawn now while it flies, in the space of [root].
  CoverFlight? get flight => _flight;

  double get t => const CoverSpring().transform(anim.value);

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

  /// How [slot] shows: hidden while a cover flies. The flying one lands exactly on its place, in its shape, and the
  /// place shows in the same frame as it goes, so that two covers are never seen at once (a cross-fade between a flat
  /// card and the melting full cover flashed, owner 2026-12-22).
  double opacityOf(MorphSlotState slot) => _flight == null ? 1 : 0;

  /// Where the cover that stands is drawn, in [root]'s space; null while it flies.
  Rect? placeIn(RenderBox root) {
    final box = _flight != null ? null : _newest()?.box;
    if (box == null || !box.attached || !box.hasSize) return null;
    return MatrixUtils.transformRect(
      box.getTransformTo(root),
      Offset.zero & box.size,
    );
  }

  /// Before the player is laid out anew: where the cover stands now (or where it is in its flight), in [root]'s space.
  /// [from] and [to] are the window's sizes when the phone turned, so that the place is carried over in proportion.
  void capture(RenderBox root, {Size? from, Size? to}) {
    final flying = _flight;
    var start = flying == null ? null : Rect.lerp(flying.from, flying.to, t);
    var radius = flying?.radiusAt(t);
    var melt = flying?.meltAt(t);
    var shadows = flying?.shadowsAt(t);
    final current = flying?.target ?? _newest();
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
      melt = current.widget.melt;
      shadows = current.widget.shadows;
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
      fromMelt: melt ?? CoverMelt.none,
      toMelt: melt ?? CoverMelt.none,
      fromShadows: shadows ?? const [],
      toShadows: shadows ?? const [],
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
    _root = null;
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
    final end = target.restingIn(root)!;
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
      fromMelt: p.fromMelt,
      toMelt: target.widget.melt,
      fromShadows: p.fromShadows,
      toShadows: target.widget.shadows,
      url: target.widget.url,
      natural: target.widget.natural,
      target: target,
    );
    _root = root;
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
    required this.fromMelt,
    required this.toMelt,
    required this.fromShadows,
    required this.toShadows,
    required this.url,
    required this.natural,
    required this.target,
  });

  final Rect from;
  final double fromRadius;
  final Rect to;
  final double toRadius;
  final CoverMelt fromMelt;
  final CoverMelt toMelt;
  final List<BoxShadow> fromShadows;
  final List<BoxShadow> toShadows;
  final String? url;

  /// The size the picture is decoded at where it lands, so that the flying one is that very picture.
  final double natural;
  final MorphSlotState? target;

  /// The same flight to where its place has gone.
  CoverFlight towards(Rect place) => CoverFlight(
    from: from,
    fromRadius: fromRadius,
    to: place,
    toRadius: toRadius,
    fromMelt: fromMelt,
    toMelt: toMelt,
    fromShadows: fromShadows,
    toShadows: toShadows,
    url: url,
    natural: natural,
    target: target,
  );

  /// The place at [t], on whole pixels of a screen of [ratio]: a box between two pixels leaves a line under a mask.
  Rect rectAt(double t, double ratio) {
    final r = Rect.lerp(from, to, t)!;
    double s(double v) => (v * ratio).roundToDouble() / ratio;
    return Rect.fromLTRB(s(r.left), s(r.top), s(r.right), s(r.bottom));
  }

  double radiusAt(double t) =>
      math.max(0, fromRadius + (toRadius - fromRadius) * t);

  /// The melting edges at [t], held between the two ends while the spring is past its place.
  CoverMelt meltAt(double t) =>
      CoverMelt.lerp(fromMelt, toMelt, t.clamp(0.0, 1.0));

  List<BoxShadow> shadowsAt(double t) =>
      BoxShadow.lerpList(fromShadows, toShadows, t.clamp(0.0, 1.0)) ?? const [];
}

/// A place a cover stands in: hidden while a cover flies to it or from it, so that the two are never seen at once.
/// [url], [radius], [natural], [melt] and [shadows] are what the flying cover is drawn with, so that it looks as the
/// place does where it leaves it and where it lands. The box measured is this widget's own: put it inside any scale the
/// cover is drawn at.
class MorphSlot extends StatefulWidget {
  const MorphSlot({
    super.key,
    required this.url,
    required this.radius,
    required this.natural,
    this.melt = CoverMelt.none,
    this.shadows = const [],
    required this.child,
  });

  final String? url;
  final double radius;
  final double natural;

  /// The mask the place is drawn under, over the same box as this widget.
  final CoverMelt melt;
  final List<BoxShadow> shadows;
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

  /// Where it stands in [root]'s space, or will once what carries it in ([PlayerSwitcher]) has stopped: the cover flies
  /// straight there, not after a place that is still on its way.
  Rect? restingIn(RenderBox root) {
    final b = box;
    if (b == null) return null;
    final carried =
        context.getInheritedWidgetOfExactType<_Carried>()?.shown?.offset ??
        Offset.zero;
    return MatrixUtils.transformRect(
      b.getTransformTo(root),
      Offset.zero & b.size,
    ).shift(-carried);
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
        final radius = BorderRadius.circular(f.radiusAt(t));
        final shadows = f.shadowsAt(t);
        // The picture decoded at the size it lands at, cut to the place as the full cover cuts it, under the melting
        // edges going from the ones of where it left to the ones of where it lands
        Widget cover = ClipRRect(
          borderRadius: radius,
          child: f
              .meltAt(t)
              .wrap(
                FittedBox(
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
        );
        if (shadows.isNotEmpty) {
          cover = DecoratedBox(
            decoration: BoxDecoration(borderRadius: radius, boxShadow: shadows),
            child: cover,
          );
        }
        return Stack(
          children: [
            Positioned.fromRect(
              rect: rect,
              child: IgnorePointer(child: cover),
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
  const PlayerSwitcher({
    super.key,
    required this.child,
    this.depth = 0,
    this.axis = Axis.horizontal,
  });

  final Widget child;

  /// How far in [child] is. At [PlayerMotionLevel.full] a deeper one comes in from the right and moves the old to the
  /// left, and one less deep comes back from the left ([PlayerMotion.slide]); one as deep rises into its place.
  final int depth;

  /// [Axis.vertical] for the upright players: a deeper one comes from below and moves the old up ([PlayerMotion.lift]),
  /// within the place, which cuts them off while they move.
  final Axis axis;

  @override
  State<PlayerSwitcher> createState() => _PlayerSwitcherState();
}

class _Shown {
  _Shown(this.child, this.anim, this.move, {required this.rises});

  Widget child;

  /// How far it has faded in.
  final AnimationController anim;

  /// Runs while it goes to or from a side, from [_from] to [_to].
  final AnimationController move;
  double _from = 0, _to = 0;

  /// Whether it comes in from below rather than from a side.
  bool rises;

  Key? get key => child.key;

  /// How far from its place it is drawn now, both ways taken together.
  Offset offset = Offset.zero;

  double get aside =>
      _from + (_to - _from) * const CoverSpring().transform(move.value);

  void go(double to, {double? from}) {
    _from = from ?? aside;
    _to = to;
    move.forward(from: 0);
  }

  void dispose() {
    anim.dispose();
    move.dispose();
  }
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
      AnimationController(
        vsync: this,
        value: 1,
        duration: const Duration(milliseconds: PlayerMotion.coverMs),
      ),
      rises: true,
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
    shown.dispose();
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
        s.dispose();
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
    final way = _level == PlayerMotionLevel.full
        ? (widget.depth - oldWidget.depth).sign
        : 0;
    if (back == null) _current.rises = way == 0;
    if (way != 0) {
      final box = context.findRenderObject();
      final far = widget.axis == Axis.horizontal
          ? PlayerMotion.slide
          : box is RenderBox && box.hasSize
          ? math.min(box.size.height * PlayerMotion.lift, PlayerMotion.liftMost)
          : 0.0;
      before.go(-way * far);
      _current.go(0, from: back == null ? way * far : null);
    } else if (back != null) {
      back.go(0);
    }
  }

  @override
  void dispose() {
    for (final s in [..._leaving, _current]) {
      s.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final stack = Stack(
      fit: StackFit.expand,
      children: [
        for (final s in [..._leaving, _current])
          KeyedSubtree(
            key: ObjectKey(s),
            child: switch (_level) {
              PlayerMotionLevel.full => _FadeThrough(
                shown: s,
                axis: widget.axis,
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
    if (widget.axis == Axis.horizontal) return stack;
    // What goes down with the cover goes under the seek bar, not over it. At rest nothing is cut (the shadow of a cover)
    final moves = Listenable.merge([
      for (final s in [..._leaving, _current]) s.move,
    ]);
    return ListenableBuilder(
      listenable: moves,
      child: stack,
      builder: (context, child) => ClipRect(
        clipBehavior:
            _leaving.any((s) => s.move.isAnimating) || _current.move.isAnimating
            ? Clip.hardEdge
            : Clip.none,
        child: child,
      ),
    );
  }
}

/// In a [PlayerSwitcher] that goes up and down: [child] only fades, where it stands, while what is around it moves. For
/// the song at the head of a panel, beside the place the cover flies to.
class StaysPut extends StatelessWidget {
  const StaysPut({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final shown = context.dependOnInheritedWidgetOfExactType<_Carried>()?.shown;
    final still = _Carried(shown: null, child: child);
    if (shown == null) return still;
    return ListenableBuilder(
      listenable: Listenable.merge([shown.anim, shown.move]),
      child: still,
      builder: (context, child) =>
          Transform.translate(offset: -shown.offset, child: child),
    );
  }
}

/// Tells a cover's place ([MorphSlot]) what carries it, null for nothing ([StaysPut]).
class _Carried extends InheritedWidget {
  const _Carried({required this.shown, required super.child});

  final _Shown? shown;

  @override
  bool updateShouldNotify(_Carried old) => shown != old.shown;
}

class _FadeThrough extends AnimatedWidget {
  _FadeThrough({
    required this.shown,
    required this.axis,
    required this.ratio,
    required this.child,
  }) : super(listenable: Listenable.merge([shown.anim, shown.move]));

  final _Shown shown;
  final Axis axis;
  final double ratio;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final a = shown.anim;
    const all = PlayerMotion.fullMs;
    final leaving = a.status == AnimationStatus.reverse;
    final double opacity;
    double rise = 0;
    if (leaving) {
      // Gone in the first [outMs], where it stands unless it goes aside
      final gone = (1 - a.value) * all / PlayerMotion.outMs;
      opacity = 1 - Curves.easeIn.transform(gone.clamp(0.0, 1.0));
    } else {
      // In after [inDelayMs], rising into its place
      final k = Curves.easeOutCubic.transform(
        ((a.value * all - PlayerMotion.inDelayMs) /
                (all - PlayerMotion.inDelayMs))
            .clamp(0.0, 1.0),
      );
      opacity = k;
      if (shown.rises) rise = PlayerMotion.rise * (1 - k);
    }
    double whole(double v) => (v * ratio).roundToDouble() / ratio;
    shown.offset = axis == Axis.horizontal
        ? Offset(whole(shown.aside), whole(rise))
        : Offset(0, whole(shown.aside + rise));
    return Opacity(
      opacity: opacity,
      child: Transform.translate(
        offset: shown.offset,
        child: _Carried(shown: shown, child: child),
      ),
    );
  }
}

/// A place in a [Stack] that slides to where it is next when [at] changes, on the spring the covers fly on, while [on];
/// else it is there at once (a window dragged to another size). What is in it keeps its size on the way.
class SlidingPlace extends StatefulWidget {
  const SlidingPlace({
    super.key,
    required this.rect,
    required this.at,
    required this.on,
    required this.child,
  });

  final Rect rect;
  final Object at;
  final bool on;
  final Widget child;

  @override
  State<SlidingPlace> createState() => _SlidingPlaceState();
}

class _SlidingPlaceState extends State<SlidingPlace>
    with SingleTickerProviderStateMixin {
  late final _move = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: PlayerMotion.coverMs),
  );
  late Offset _from = widget.rect.topLeft;

  Offset _now(Offset to) =>
      _from + (to - _from) * const CoverSpring().transform(_move.value);

  @override
  void didUpdateWidget(SlidingPlace old) {
    super.didUpdateWidget(old);
    if (old.at != widget.at && widget.on) {
      _from = _now(old.rect.topLeft);
      _move.forward(from: 0);
    } else if (old.rect != widget.rect) {
      _move.value = 1;
    }
  }

  @override
  void dispose() {
    _move.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    return AnimatedBuilder(
      animation: _move,
      child: widget.child,
      builder: (context, child) {
        final place = _now(widget.rect.topLeft);
        return Positioned(
          left: (place.dx * ratio).roundToDouble() / ratio,
          top: (place.dy * ratio).roundToDouble() / ratio,
          width: widget.rect.width,
          height: widget.rect.height,
          child: child!,
        );
      },
    );
  }
}

/// Fades [child] in where it is when [at] changes, while [on]: for whom nothing is to move, what would have slid.
class FadesAnew extends StatefulWidget {
  const FadesAnew({
    super.key,
    required this.at,
    required this.on,
    required this.child,
  });

  final Object at;
  final bool on;
  final Widget child;

  @override
  State<FadesAnew> createState() => _FadesAnewState();
}

class _FadesAnewState extends State<FadesAnew>
    with SingleTickerProviderStateMixin {
  late final _anim = AnimationController(
    vsync: this,
    value: 1,
    duration: PlayerMotion.duration(PlayerMotionLevel.fade),
  );

  @override
  void didUpdateWidget(FadesAnew old) {
    super.didUpdateWidget(old);
    if (old.at != widget.at && widget.on) _anim.forward(from: 0);
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: _anim, child: widget.child);
}

/// The player as it was drawn before the phone turned, going out over the new layout while that comes in, so that there is
/// never a moment with nothing but the colours of the cover. Without the cover ([hole]), which flies.
class LeavingLayout extends StatefulWidget {
  const LeavingLayout({
    super.key,
    required this.image,
    required this.size,
    required this.hole,
    required this.onGone,
  });

  /// Let go of when this is.
  final ui.Image image;
  final Size size;
  final Rect? hole;
  final VoidCallback onGone;

  /// How long it takes: the new layout is half in by then.
  static const ms = 220;

  @override
  State<LeavingLayout> createState() => _LeavingLayoutState();
}

class _LeavingLayoutState extends State<LeavingLayout>
    with SingleTickerProviderStateMixin {
  late final _gone = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: LeavingLayout.ms),
  );

  @override
  void initState() {
    super.initState();
    _gone.forward().then((_) => widget.onGone());
  }

  @override
  void dispose() {
    _gone.dispose();
    widget.image.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ClipRect(
      child: CustomPaint(
        key: const ValueKey('leaving-layout'),
        painter: _LeavingPainter(widget.image, widget.size, widget.hole, _gone),
      ),
    ),
  );
}

class _LeavingPainter extends CustomPainter {
  _LeavingPainter(this.image, this.was, this.hole, this.gone)
    : super(repaint: gone);

  final ui.Image image;
  final Size was;
  final Rect? hole;
  final Animation<double> gone;

  @override
  void paint(Canvas canvas, Size size) {
    // In the middle of the window, at the size it had
    canvas.translate(
      (size.width - was.width) / 2,
      (size.height - was.height) / 2,
    );
    if (hole case final hole?) {
      canvas.clipRect(hole, clipOp: ui.ClipOp.difference);
    }
    canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      Offset.zero & was,
      Paint()
        ..filterQuality = FilterQuality.low
        ..color = Color.fromRGBO(
          0,
          0,
          0,
          1 - Curves.easeIn.transform(gone.value),
        ),
    );
  }

  @override
  bool shouldRepaint(_LeavingPainter old) =>
      image != old.image || was != old.was || hole != old.hole;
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
  Animation<double>? _shown;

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
    // At full, the new layout comes in a little after the cover sets off, as a panel's contents do
    _shown = level == PlayerMotionLevel.full
        ? CurvedAnimation(
            parent: _anim!,
            curve: const Interval(
              PlayerMotion.inDelayMs / PlayerMotion.fullMs,
              1,
              curve: Curves.easeOut,
            ),
          )
        : _anim;
  }

  @override
  void dispose() {
    _anim?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = _shown;
    if (a == null) return widget.child;
    return FadeTransition(opacity: a, child: widget.child);
  }
}

/// A part of the upright controls that an open panel does not need (the volume, the running line of the lyrics): it
/// fades out where it stands and keeps its room, so that the controls over and under it stay still when a panel opens,
/// as Apple Music's do (owner 2026-12-22). Taken out of the tree, it moved them by its height at once.
class PanelHides extends StatelessWidget {
  const PanelHides({super.key, required this.hidden, required this.child});

  final bool hidden;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final level = PlayerMotion.of(context);
    return AnimatedOpacity(
      opacity: hidden ? 0 : 1,
      duration: level == PlayerMotionLevel.none
          ? Duration.zero
          : const Duration(milliseconds: PlayerMotion.outMs),
      child: IgnorePointer(
        ignoring: hidden,
        // Hidden, what runs in it (the line of the lyrics repaints every frame) stops
        child: TickerMode(
          enabled: !hidden,
          child: ExcludeSemantics(excluding: hidden, child: child),
        ),
      ),
    );
  }
}
