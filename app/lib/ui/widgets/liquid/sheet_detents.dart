import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../../../strings.dart';
import '../../tv/tv.dart';
import '../motion.dart';

/// Tells what is in a sheet that it stands as a card in the middle of a wide window, with one height and no grip.
class SheetCard extends InheritedWidget {
  const SheetCard({super.key, required super.child});

  /// From this width on a sheet is a card: at the foot of a tablet or a computer's window it was a small thing far from
  /// where it was asked for. A lower window (a phone on its side) and a TV, where a remote goes down to it, keep the sheet.
  static const _width = 720.0;
  static const _height = 480.0;

  static bool fits(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    return window.width >= _width &&
        window.height >= _height &&
        !TvScope.of(context);
  }

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SheetCard>() != null;

  @override
  bool updateShouldNotify(SheetCard old) => false;
}

/// The two heights a long sheet stands at, as on iOS: about half of the window, and nearly all of it. A finger moves it
/// between them, and past the lower one closes it.
class SheetHeight extends ChangeNotifier {
  SheetHeight(TickerProvider vsync, {bool tall = false})
    : _at = tall ? 1 : 0,
      _live = AnimationController.unbounded(vsync: vsync) {
    _live.addListener(notifyListeners);
  }

  static const medium = 0.55;
  static const large = 0.94;

  /// Under this height of the window half of it shows too little: the sheet has the one height it always had.
  static const least = 600.0;

  static bool fits(BuildContext context) =>
      MediaQuery.sizeOf(context).height >= least &&
      !TvScope.of(context) &&
      !SheetCard.of(context);

  /// How much of a throw's speed counts for where it ends, in seconds.
  static const _throw = 0.25;

  final AnimationController _live;
  int _at;

  /// Whether a finger or a spring has it, between its two places.
  bool _free = false;
  bool _held = false;

  bool get tall => _at == 1;
  bool get held => _held;

  /// The height now, of the two [stops] (the lower first).
  double of(List<double> stops) =>
      _free ? _live.value.clamp(0.0, stops[1]) : stops[_at];

  /// A finger moved [down] by so much, on a sheet that is [now] high and can be [most].
  void pull(double down, {required double now, required double most}) {
    final from = _free ? _live.value : now;
    _held = _free = true;
    _live.value = (from - down).clamp(0.0, math.max(from, most));
  }

  /// The finger let go at the speed [down]. False when the sheet is to close.
  bool release(double down, List<double> stops, {required bool still}) {
    if (!_held) return true;
    _held = false;
    final aim = _live.value - down * _throw;
    if (aim < stops[0] / 2) return false;
    // One that is all shown at the lower height has one place
    if (stops[1] - stops[0] > 1) {
      _at = (aim - stops[0]).abs() <= (aim - stops[1]).abs() ? 0 : 1;
    }
    _go(stops[_at], -down, still);
    return true;
  }

  /// To the higher place or the lower one, as a screen reader asks.
  void step(bool up, List<double> stops, {required double now, required bool still}) {
    if (!_free) _live.value = now;
    _at = up ? 1 : 0;
    _go(stops[_at], 0, still);
  }

  void _go(double to, double velocity, bool still) {
    if (still) {
      _live.stop();
      _free = false;
      notifyListeners();
      return;
    }
    _free = true;
    _live
        .animateWith(
          SpringSimulation(Motion.release, _live.value, to, velocity),
        )
        .then((_) {
          _free = false;
          notifyListeners();
        });
  }

  @override
  void dispose() {
    _live.dispose();
    super.dispose();
  }
}

/// A sheet that opens at the lower of the two heights of [SheetHeight] when its [child] is longer than that, and is as
/// high as its child when not. Pulled up by its grip or its list it grows to the higher one before the list scrolls;
/// pulled down from the top of the list it goes back, and then closes. The first list or scroll view of [child] with no
/// controller of its own is the one that does it.
class SheetDetents extends StatefulWidget {
  const SheetDetents({super.key, required this.child});

  final Widget child;

  @override
  State<SheetDetents> createState() => _SheetDetentsState();
}

class _SheetDetentsState extends State<SheetDetents>
    with SingleTickerProviderStateMixin {
  late final _height = SheetHeight(this);
  late final _scroll = _DetentScroll(this);
  List<double> _stops = const [0, 0];

  double get _now => (context.findRenderObject()! as RenderBox).size.height;

  /// How much of the list is out of sight.
  double get _more => _scroll.hasClients && _scroll.position.hasContentDimensions
      ? _scroll.position.maxScrollExtent - _scroll.position.minScrollExtent
      : 0;

  /// The two places for this child, which are its own height where it is lower than they are.
  List<double> get _places {
    final all = _now + _more;
    return [math.min(_stops[0], all), math.min(_stops[1], all)];
  }

  /// Whether the sheet took the move of a finger, which its list then does not.
  bool pull(double down) {
    final now = _now;
    if (down < 0 && (_more <= 0 || now >= _stops[1] - 0.5)) return false;
    _height.pull(down, now: now, most: _places[1]);
    return true;
  }

  bool release(double down) {
    if (!_height.held) return false;
    if (!_height.release(down, _places, still: Motion.reduced(context))) {
      Navigator.of(context).maybePop();
    }
    return true;
  }

  void step(bool up) => _height.step(
    up,
    _places,
    now: _now,
    still: Motion.reduced(context),
  );

  @override
  void dispose() {
    _height.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!SheetHeight.fits(context)) return widget.child;
    final window = MediaQuery.sizeOf(context).height;
    return LayoutBuilder(
      builder: (context, box) {
        _stops = [
          math.min(window * SheetHeight.medium, box.maxHeight),
          math.min(window * SheetHeight.large, box.maxHeight),
        ];
        return ListenableBuilder(
          listenable: _height,
          builder: (context, child) => ConstrainedBox(
            constraints: BoxConstraints(maxHeight: _height.of(_stops)),
            child: child,
          ),
          child: _DetentScope(
            sheet: this,
            child: PrimaryScrollController(
              controller: _scroll,
              automaticallyInheritForPlatforms: TargetPlatform.values.toSet(),
              child: widget.child,
            ),
          ),
        );
      },
    );
  }
}

class _DetentScope extends InheritedWidget {
  const _DetentScope({required this.sheet, required super.child});

  final _SheetDetentsState sheet;

  @override
  bool updateShouldNotify(_DetentScope old) => sheet != old.sheet;
}

/// The grip at the top of a sheet. On one with two heights ([SheetDetents]) it moves it between them, for a finger and,
/// as something to turn up and down, for a screen reader.
class SheetGrip extends StatelessWidget {
  const SheetGrip({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final sheet = context.dependOnInheritedWidgetOfExactType<_DetentScope>()?.sheet;
    if (sheet == null) return child;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragUpdate: (d) => sheet.pull(d.delta.dy),
      onVerticalDragEnd: (d) => sheet.release(d.velocity.pixelsPerSecond.dy),
      onVerticalDragCancel: () => sheet.release(0),
      child: SheetSizeSemantics(
        onStep: sheet.step,
        child: SizedBox(width: double.infinity, child: Center(heightFactor: 1, child: child)),
      ),
    );
  }
}

/// What a screen reader says of the grip of a sheet with two heights, and how it moves it.
class SheetSizeSemantics extends StatelessWidget {
  const SheetSizeSemantics({
    super.key,
    required this.onStep,
    required this.child,
  });

  final ValueChanged<bool> onStep;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: S.sheetSize,
    onIncrease: () => onStep(true),
    onDecrease: () => onStep(false),
    child: child,
  );
}

class _DetentScroll extends ScrollController {
  _DetentScroll(this.sheet);

  final _SheetDetentsState sheet;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _DetentPosition(
    sheet: sheet,
    physics: physics,
    context: context,
    oldPosition: oldPosition,
  );
}

class _DetentPosition extends ScrollPositionWithSingleContext {
  _DetentPosition({
    required this.sheet,
    required super.physics,
    required super.context,
    super.oldPosition,
  });

  final _SheetDetentsState sheet;

  /// Whether the finger on the list is moving the sheet. A finger on the grip is not the list's to let go of: the list
  /// is told to settle ([goBallistic]) whenever the sheet changes its size, in the middle of the layout.
  bool _pulling = false;

  @override
  void applyUserOffset(double delta) {
    // Down to its top the list scrolls, and what is left of the move is the sheet's
    final own = delta > 0 ? math.min(delta, math.max(0.0, pixels - minScrollExtent)) : 0.0;
    if (own > 0) super.applyUserOffset(own);
    final rest = delta - own;
    if (rest == 0) return;
    if (pixels <= minScrollExtent && sheet.pull(rest)) {
      _pulling = true;
      return;
    }
    super.applyUserOffset(rest);
  }

  @override
  void goBallistic(double velocity) {
    final sheets = _pulling && sheet.release(-velocity);
    _pulling = false;
    super.goBallistic(sheets ? 0 : velocity);
  }
}
