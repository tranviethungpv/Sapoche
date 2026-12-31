import 'dart:async' show unawaited;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart' show SpringSimulation;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/services.dart' show DeviceOrientation, SystemChrome;

import '../data/app_log.dart';
import '../data/posture.dart';
import 'cover_glow.dart';
import 'now_playing_page.dart';
import 'player/apple_music_player.dart' show fullCoverIsSquare;
import 'player/look.dart';
import 'player/parts.dart' show NowPlayingPanel, PlayerCoverArt;
import 'scope.dart';
import 'widgets/artwork.dart';
import 'widgets/glass.dart';
import 'widgets/motion.dart';
import 'widgets/player_backdrop.dart';

/// The full player as a sheet inside the home screen rather than a route: a pushed route would
/// cancel the finger that is dragging it open. One animation value, 0 closed to 1 open, is the
/// sheet's position, and taps, drags and the Back button all move that same value. Listeners hear
/// when the sheet starts or stops being open.
///
/// The sheet grows out of the mini player: closed, its top edge is the mini player's top edge and
/// its shape is the mini player's capsule; open, it is the whole screen. The top edge therefore
/// travels from the mini player to the top of the screen, and a finger that holds the sheet stays
/// level with it all the way.
class PlayerSheetController extends ChangeNotifier {
  PlayerSheetController(TickerProvider vsync, {this.isStill, this.coverFlies, this.miniAway})
    : position = AnimationController(vsync: vsync);

  final AnimationController position;

  /// Asks whether the sheet should jump to where it is going instead of gliding (Minimal effects, reduce motion).
  final bool Function()? isStill;

  /// Asks whether the cover flies between the two players, or the page brings its own ([PlayerSheetLayer.coverFliesIn]).
  final bool Function()? coverFlies;

  /// Asks whether there is no mini player to land on, as a card on the page shows the song in its place ([miniHidden]).
  final bool Function()? miniAway;

  /// Keys the cover flight measures: the mini player's cover, the full player's cover and page.
  final miniCover = GlobalKey();

  /// The corners of that cover: a small square with a little round to it, as Apple Music's.
  static const miniCoverRadius = 6.0;

  /// The place of the mini player's capsule, which the sheet grows out of, and the capsule itself, which rides up with the
  /// sheet from there ([MiniRide]).
  final miniBar = GlobalKey();
  final miniFace = GlobalKey();

  /// Whether a card on the page in front already shows the song and its button, so that the mini player gives way.
  final miniHidden = ValueNotifier<bool>(false);

  final _hiding = <Object>{};

  /// Whoever shows the song on its page says so with itself as [owner]; the mini player gives way while any of them does,
  /// whichever order a card that goes and the one that takes its place say it in. Asked from a frame's callback, which
  /// can come after the sheet is gone.
  void hideMini(Object owner, bool hide) {
    if (_disposed) return;
    if (hide) {
      _hiding.add(owner);
    } else {
      _hiding.remove(owner);
    }
    miniHidden.value = _hiding.isNotEmpty;
  }

  final pageCover = GlobalKey();

  /// Whether a page of the player lies over the cover (`RisingPanel`): it does not fly to the mini player then, and the
  /// picture of a browser, which floats over everything, is not there.
  bool covered = false;
  final pageRoot = GlobalKey();

  /// True while a finger, or the animation that settles after it, moves the sheet. The value is
  /// then the position itself; otherwise easing curves are applied on top of it.
  bool linear = false;

  bool _open = false;
  bool _disposed = false;

  /// Which jump to the end is the latest: a finger that takes hold, or another jump, cancels the one waiting for the
  /// end of the frame.
  int _jump = 0;

  /// How far the top edge has to go, in pixels, as of the last movement of the finger.
  double _travel = 1;

  static const _flingVelocity = 800.0;

  /// Where the mini player's capsule is on the screen; a guess while it is not on it.
  Rect miniRect(Size screen) =>
      placeOf(miniBar) ??
      Rect.fromLTWH(12, screen.height * 0.85, screen.width - 24, 64);

  /// The page is all there, over the mini player it came out of, once this much of the way is open.
  static const solid = 0.18;

  /// Whether the page hides the mini player altogether, so that what changes there is not seen.
  bool get coversMini => position.value > 0 && eased > solid;

  /// How far the capsule is above its place: at the top edge of the sheet, for as long as it is seen through the page.
  double rideOf(Size screen) => inMotion ? eased.clamp(0.0, solid) * miniRect(screen).top : 0;

  /// Where what has [key] is on the screen, or inside what has the key [within], or null while that is not known.
  static Rect? placeOf(GlobalKey key, {GlobalKey? within}) {
    try {
      final box = key.currentContext?.findRenderObject();
      final around = within?.currentContext?.findRenderObject();
      if (within != null && around == null) return null;
      if (box is RenderBox && box.attached && box.hasSize) {
        return MatrixUtils.transformRect(box.getTransformTo(around), Offset.zero & box.size);
      }
    } on FlutterError {
      // On its way to another place in the tree, as when a phone is turned while the player is open
    } on AssertionError {
      // A box above it is made anew in this very frame and not laid out yet: it is known again in the next one
    } on StateError {
      // The same, in a build without assertions: only there does the size say it so, and no test sees it
    }
    return null;
  }

  /// Being opened, or open.
  bool get isOpen => _open;

  /// Between closed and open, when the cover is in flight.
  bool get inMotion => position.value > 0 && position.value < 1;

  // A command arriving mid-flight starts a new curve at the visible
  // height. The controller stays on its own clock until the next endpoint.
  ({double raw, double shown, double target})? _segment;

  /// Where the sheet is after easing, 0 closed to 1 open.
  double get eased {
    final v = position.value;
    if (linear) return v;
    final segment = _segment;
    if (segment != null && v > 0 && v < 1) {
      final t = ((v - segment.raw) / (segment.target - segment.raw)).clamp(0.0, 1.0);
      return segment.shown + (segment.target - segment.shown) * Motion.smooth.transform(t);
    }
    // Either way it leaves at once and settles into its place, as the player of Apple Music does
    return position.status == AnimationStatus.reverse
        ? const FlippedCurve(Motion.smooth).transform(v)
        : Motion.smooth.transform(v);
  }

  /// What the middle of the player shows: the cover, or lyrics, the queue, the comments in its place. It lives here and
  /// not in the page of the player, so that it stays when the phone is turned and the player is laid out on its side.
  final panel = ValueNotifier<NowPlayingPanel>(NowPlayingPanel.cover);

  void open() {
    _setOpen(true);
    _animate(1);
  }

  /// Opens the player on one of its panels, for the buttons of the player bar of a wide screen.
  void openOn(PlayerPanel which) {
    panel.value = switch (which) {
      PlayerPanel.lyrics => NowPlayingPanel.lyrics,
      PlayerPanel.upNext => NowPlayingPanel.upNext,
      PlayerPanel.comments => NowPlayingPanel.comments,
    };
    open();
  }

  /// Set while something in the player has Back to itself: songs of the queue being picked, which it ends.
  VoidCallback? takesBack;

  /// What Back does with the player open: a panel goes back to the cover, else the player closes.
  void back() {
    if (takesBack case final take?) return take();
    if (panel.value != NowPlayingPanel.cover) {
      panel.value = NowPlayingPanel.cover;
    } else {
      close();
    }
  }

  void close() {
    _setOpen(false);
    _animate(0);
  }

  /// The finger has taken hold; the sheet stops wherever it was.
  void beginDrag() {
    _jump++;
    final shown = eased;
    position.stop();
    _segment = null;
    linear = true;
    // A drag measures distance from what is on screen, not the curve's time.
    if (position.value != shown) position.value = shown;
    _setOpen(true);
  }

  /// [dy] is the finger's vertical movement in pixels, positive downwards. The sheet's top edge moves by
  /// the same amount: it has the distance between the mini player and the top of the screen to go.
  void dragBy(double dy, Size screen) {
    _travel = miniRect(screen).top.clamp(1.0, screen.height);
    position.value = (position.value - dy / _travel).clamp(0.0, 1.0);
  }

  /// [velocity] is in pixels per second, positive downwards.
  void endDrag(double velocity, {required bool startedClosed}) {
    final open = velocity.abs() > _flingVelocity
        ? velocity < 0
        : position.value > (startedClosed ? 0.4 : 0.75);
    _setOpen(open);
    _animate(open ? 1 : 0, velocity: -velocity / _travel);
  }

  @override
  void dispose() {
    _disposed = true;
    position.dispose();
    miniHidden.dispose();
    panel.dispose();
    super.dispose();
  }

  void _setOpen(bool open) {
    if (_open == open) return;
    _open = open;
    notifyListeners();
  }

  /// Sends the sheet to [target]. With a [velocity] (in ways per second, positive opening) a finger let go of it: it
  /// goes on from there on a spring at the speed the finger had.
  void _animate(double target, {double? velocity}) {
    if (_disposed) return;
    final jump = ++_jump;
    if (isStill?.call() ?? false) {
      linear = false;
      // At the end of this frame, not in it: the screen is being built, and what the sheet grows out of (the mini
      // player) may not be laid out yet
      SchedulerBinding.instance
        ..addPostFrameCallback((_) {
          if (_disposed || jump != _jump) return;
          _segment = null;
          position.value = target;
          if (target == 0 && !_open) panel.value = NowPlayingPanel.cover;
        })
        ..scheduleFrame();
      return;
    }
    _segment = velocity == null && inMotion
        ? (raw: position.value, shown: eased, target: target)
        : null;
    linear = velocity != null;
    final TickerFuture run;
    if (velocity != null) {
      run = position.animateWith(
        SpringSimulation(
          Motion.release,
          position.value,
          target,
          velocity,
          snapToEnd: true,
        ),
      );
    } else {
      final distance = ((_segment?.shown ?? position.value) - target).abs();
      final duration = Duration(
        milliseconds: (Motion.spring * distance).round().clamp(
          Motion.quick,
          Motion.spring,
        ),
      );
      // Direction matters: the easing above reads whether the sheet is going back
      run = target == 1
          ? position.animateTo(1, duration: duration)
          : position.animateBack(0, duration: duration);
    }
    run.whenComplete(() {
      if (jump != _jump || _disposed) return;
      _segment = null;
      linear = false;
      // The player is closed: the next time it opens on the cover
      // (not when it was opened again in the meantime: a touch on the bar closes it for a moment, as it starts the drag)
      if (target == 0 && !_disposed && !_open && position.value == 0) {
        panel.value = NowPlayingPanel.cover;
      }
    });
  }
}

/// Which way up the app may be, decided here and nowhere else. A phone stands upright on every page and turns only with the
/// full player or the full screen of a video, as Apple Music has it; a tablet and a TV turn as they like, and a browser
/// cannot be told.
///
/// The player opens upright, however the phone is held, and turns once the phone is turned while it is open: let go of any
/// sooner, the system would turn it at once to the last way its sensor saw, which on a table may be its side from long ago.
abstract final class ScreenTurn {
  static bool _phone = false;
  static bool _player = false;

  /// While the player waits to be turned, and once it was.
  static TurnWatch? _watch;
  static bool _turned = false;
  static List<DeviceOrientation>? _video;

  /// What the system was asked for last; empty is as the device likes, which is how an app starts.
  static List<DeviceOrientation> _asked = const [];
  static bool _told = false;

  /// The window is a phone's, or not; [player] is the full player, from when it stands open until it is closed.
  static void follow({required bool phone, required bool player}) {
    _phone = phone;
    if (player != _player) {
      _player = player;
      _watch?.stop();
      _watch = null;
      _turned = false;
    }
    if (phone && player && !_turned && _watch == null) unawaited(_await());
    unawaited(_apply());
  }

  static Future<void> _await() async {
    late final TurnWatch watch;
    void free(String reason) {
      if (_watch != watch) return;
      _turned = true;
      AppLog.k('ui', 'orientation: free reason=$reason first=${watch.first?.name}');
      unawaited(_apply());
    }

    _watch = watch = TurnWatch(() => free('turned'));
    // A phone that cannot tell how it is held is left to the system
    if (!await watch.start()) {
      watch.stop();
      free('no-sensor');
    }
  }

  /// The full screen of a video holds the screen to [ways], or with null lets go of it.
  static Future<void> hold(List<DeviceOrientation>? ways) {
    _video = ways;
    return _apply();
  }

  static Future<void> _apply() async {
    final upright = _phone && !(_player && _turned);
    final ways =
        _video ??
        (upright
            ? const [DeviceOrientation.portraitUp]
            : const <DeviceOrientation>[]);
    if (listEquals(ways, _asked)) return;
    _asked = ways;
    if (upright && !_told) {
      _told = true;
      AppLog.k('ui', 'orientation: portrait-only reason=phone');
    }
    await SystemChrome.setPreferredOrientations(ways);
  }

  @visibleForTesting
  static void forget() {
    _phone = _player = _told = _turned = false;
    _watch?.stop();
    _watch = null;
    _video = null;
    _asked = const [];
  }
}

/// The panels of the full player that can be opened on from outside it.
enum PlayerPanel { lyrics, upNext, comments }

class PlayerSheetScope extends InheritedWidget {
  const PlayerSheetScope({
    super.key,
    required this.controller,
    required super.child,
  });

  final PlayerSheetController controller;

  static PlayerSheetController of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<PlayerSheetScope>()!
      .controller;

  @override
  bool updateShouldNotify(PlayerSheetScope old) => controller != old.controller;
}

/// Draws the sheet over the home screen, and the cover flying between the two players.
class PlayerSheetLayer extends StatelessWidget {
  const PlayerSheetLayer({super.key, required this.controller});

  final PlayerSheetController controller;

  /// Whether the cover flies between the mini player and the player that the settings and the window of [context] make.
  static bool coverFliesIn(BuildContext context) =>
      PlayerLook.of(AppScope.of(context).settings.playerStyle).coverFlies ||
      fullCoverIsSquare(MediaQuery.sizeOf(context), MediaQuery.paddingOf(context));

  /// The sheet has taken the whole width once this much of the way is open.
  static const _settled = 0.5;

  @override
  Widget build(BuildContext context) {
    final settings = AppScope.of(context).settings;
    return AnimatedBuilder(
      animation: Listenable.merge([
        controller.position,
        settings.playerStyleListenable,
      ]),
      child: const NowPlayingPage(),
      builder: (context, page) {
        if (controller.position.value == 0) return const _Prepares();
        final screen = MediaQuery.sizeOf(context);
        final open = controller.eased;
        final mini = controller.miniRect(screen);
        // The sheet's top edge, on the screen: the mini player's at first, then the screen's
        final top = (1 - open) * mini.top;
        // What shows of it, in the sheet's own space: the mini player's capsule grows into the whole page
        final grown = Curves.easeOut.transform(
          (open / _settled).clamp(0.0, 1.0),
        );
        final shape = RRect.fromLTRBR(
          mini.left * (1 - grown),
          0,
          // The mini player is in the middle of a phone's screen but not always beside a rail, and the player bar of a
          // wide screen runs from the sidebar to the edge
          mini.right + (screen.width - mini.right) * grown,
          mini.height + (screen.height - mini.height) * open,
          Radius.circular(mini.height / 2 * (1 - grown)),
        );
        // Closed, there is nothing of the page over the mini player, glass and words and all: it comes in over the capsule,
        // which rides up under it ([MiniRide]). So the last of a sheet that settles is the mini player itself, and nothing
        // is left to change when the sheet goes. (It ended in a flat picture of the capsule once, which turned to glass
        // after a rest: owner 2026-12-23)
        final there = (open / PlayerSheetController.solid).clamp(0.0, 1.0);
        // The flying cover is part of the sheet, so it moves with it and can never lag behind or
        // stick out past its edge
        return Transform.translate(
          offset: Offset(0, top),
          child: ClipRRect(
            clipper: _ShapeClipper(shape),
            clipBehavior: grown < 1 ? Clip.antiAlias : Clip.none,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Opacity(opacity: there, child: page),
                if (controller.inMotion && coverFliesIn(context))
                  // With no mini player to land on, the cover goes with the page
                  Opacity(
                    opacity: controller.miniAway?.call() ?? false ? there : 1,
                    child: Stack(children: [_CoverFlight(controller: controller)]),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// While the player is closed: makes the colours it opens on, dark in either theme, for the song in the mini player ([PlayerBackdrop.prepare]).
class _Prepares extends StatefulWidget {
  const _Prepares();

  @override
  State<_Prepares> createState() => _PreparesState();
}

class _PreparesState extends State<_Prepares> {
  String? _made;

  void _prepare(String? url, bool cards) {
    if (url == null) return;
    final what = '$cards $url';
    if (what == _made) return;
    _made = what;
    if (cards) {
      unawaited(CoverGlow.ground(url));
    } else {
      unawaited(PlayerBackdrop.prepare(url, light: false));
      unawaited(CoverGlow.below(url));
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppScope.of(context).settings;
    final room = AppScope.roomOf(context);
    return ListenableBuilder(
      listenable: Listenable.merge([room, settings.playerStyleListenable]),
      builder: (context, _) {
        _prepare(
          room.snapshot.current?.thumb,
          PlayerLook.of(settings.playerStyle).flatBackdrop,
        );
        return const SizedBox.shrink();
      },
    );
  }
}

class _ShapeClipper extends CustomClipper<RRect> {
  _ShapeClipper(this.shape);

  final RRect shape;

  @override
  RRect getClip(Size size) => shape;

  @override
  bool shouldReclip(_ShapeClipper old) => old.shape != shape;
}

/// The cover on its way between the mini player and its place in the full player, drawn inside
/// the sheet. It starts where the mini player's cover is and grows into place as the sheet rises;
/// closing plays the same in reverse.
class _CoverFlight extends StatelessWidget {
  const _CoverFlight({required this.controller});

  static const flying = ValueKey('cover-in-flight');

  final PlayerSheetController controller;

  RenderBox? _box(GlobalKey key) {
    final box = key.currentContext?.findRenderObject();
    return box is RenderBox && box.attached && box.hasSize ? box : null;
  }

  @override
  Widget build(BuildContext context) {
    final room = AppScope.roomOf(context);
    final small = PlayerSheetController.placeOf(controller.miniCover, within: controller.miniFace);
    final pageBox = controller.covered ? null : _box(controller.pageCover);
    final root = _box(controller.pageRoot);
    if (small == null) return const SizedBox.shrink();
    // In the sheet's own space, where the capsule is at the top
    final start = small.shift(Offset(controller.miniRect(MediaQuery.sizeOf(context)).left, 0));
    // The page is not laid out yet in the first frame of all: the cover is still where the capsule has it. With no cover
    // in the page to go to or come from it fades there
    if (pageBox == null || root == null) {
      return Positioned.fromRect(
        key: flying,
        rect: start,
        child: Opacity(
          opacity: 1 - controller.eased,
          child: Artwork(
            url: room.snapshot.current?.thumb,
            size: start.width,
            radius: PlayerSheetController.miniCoverRadius,
          ),
        ),
      );
    }
    // Measured inside the page, so the sheet's own movement does not enter into it
    final page = MatrixUtils.transformRect(
      pageBox.getTransformTo(root),
      Offset.zero & pageBox.size,
    );
    final t = Curves.easeInOut.transform(controller.eased);
    final rect = Rect.lerp(start, page, t)!;
    // From the mini player's small square to the full player's, which a paused cover is a little smaller than
    const round = PlayerSheetController.miniCoverRadius;
    final look = PlayerLook.of(AppScope.of(context).settings.playerStyle);
    final scale = page.width / pageBox.size.width;
    final radius = round + (look.coverRadius * scale - round) * t;
    final shadows = PlayerCoverArt.shadowsOf(
      context,
      look,
      room.isPlaying ? 1 : 0,
    );
    return Positioned.fromRect(
      key: flying,
      rect: rect,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            // Fainter and smaller on its way down: there is none under the mini player's
            boxShadow: [for (final s in shadows) s.scale(scale * t).copyWith(color: s.color.withValues(alpha: s.color.a * t))],
          ),
          // Decoded whole, whatever the size: the very picture of the full player's
          child: Artwork(
            url: room.snapshot.current?.thumb,
            size: rect.width,
            radius: radius,
            sharp: true,
          ),
        ),
      ),
    );
  }
}

/// The mini player's capsule (or the player bar) on its way with the sheet: it stays at the sheet's top edge as that goes
/// up, under the page that comes in over it.
class MiniRide extends StatelessWidget {
  const MiniRide({super.key, this.backdropKey, required this.child});

  /// What the glass of the capsule reads from, where it shares its [GlassLayer] with other glass (the tabs). On its way it
  /// then has a layer of its own: one that holds both changes its height in every frame, and a strip of the old edge of the
  /// tabs showed under them for a frame as the player closed (docs/systems/ui-glass.md). At rest one layer is cheaper.
  final BackdropKey? backdropKey;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final sheet = PlayerSheetScope.of(context);
    return KeyedSubtree(
      key: sheet.miniBar,
      child: AnimatedBuilder(
        animation: sheet.position,
        child: KeyedSubtree(key: sheet.miniFace, child: child),
        builder: (context, child) => Transform.translate(
          offset: Offset(0, -sheet.rideOf(MediaQuery.sizeOf(context))),
          child: backdropKey != null && sheet.position.value > 0
              ? GlassLayer(backdropKey: backdropKey, child: child!)
              : child,
        ),
      ),
    );
  }
}

/// The mini player's cover, which gives its place to the cover in flight.
class MiniCoverSlot extends StatelessWidget {
  const MiniCoverSlot({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final sheet = PlayerSheetScope.of(context);
    return AnimatedBuilder(
      animation: sheet.position,
      child: child,
      builder: (context, child) => Opacity(
        opacity: sheet.inMotion && (sheet.coverFlies?.call() ?? false) ? 0 : 1,
        child: child,
      ),
    );
  }
}

/// Hides its child while the cover is in flight, so the two are never seen at once.
class CoverSlot extends StatelessWidget {
  const CoverSlot({super.key, required this.controller, required this.child});

  final PlayerSheetController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final flies = PlayerLookScope.of(context).coverFlies;
    return AnimatedBuilder(
      animation: controller.position,
      child: child,
      builder: (context, child) =>
          Opacity(opacity: controller.inMotion && flies ? 0 : 1, child: child),
    );
  }
}

/// Pull the open player down. Wraps the player page.
class PlayerPull extends StatelessWidget {
  const PlayerPull({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final sheet = PlayerSheetScope.of(context);
    final screen = MediaQuery.sizeOf(context);
    return GestureDetector(
      // The sheet follows from the touch, not from where the finger had moved far enough to count as a drag
      dragStartBehavior: DragStartBehavior.down,
      onVerticalDragStart: (_) => sheet.beginDrag(),
      onVerticalDragUpdate: (d) => sheet.dragBy(d.delta.dy, screen),
      onVerticalDragEnd: (d) =>
          sheet.endDrag(d.primaryVelocity ?? 0, startedClosed: false),
      onVerticalDragCancel: () => sheet.endDrag(0, startedClosed: false),
      child: child,
    );
  }
}

/// Drag up on a bar (the mini player) to pull the full player open under the finger.
class PlayerOpenDrag extends StatelessWidget {
  const PlayerOpenDrag({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final sheet = PlayerSheetScope.of(context);
    final screen = MediaQuery.sizeOf(context);
    return GestureDetector(
      dragStartBehavior: DragStartBehavior.down,
      onVerticalDragStart: (_) => sheet.beginDrag(),
      onVerticalDragUpdate: (d) => sheet.dragBy(d.delta.dy, screen),
      onVerticalDragEnd: (d) =>
          sheet.endDrag(d.primaryVelocity ?? 0, startedClosed: true),
      onVerticalDragCancel: () => sheet.endDrag(0, startedClosed: true),
      child: child,
    );
  }
}
