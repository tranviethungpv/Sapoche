// Adapted from the example app of liquid_glass_renderer 1.0.0-dev.3 (Apache-2.0, https://github.com/whynotmake-it/flutter_liquid_glass).
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:motor/motor.dart';

import '../../../theme/palette.dart';
import '../../../theme/theme.dart';
import '../focus_nav.dart';
import '../glass.dart';
import '../../../data/glass_config.dart';
import '../motion.dart' as app;
import 'listenable_transform.dart';
import 'tab_selection.dart';

/// A tab of the [LiquidTabBar]: [id] is what the app calls it, which is not its place in the bar.
@immutable
class LiquidTab {
  const LiquidTab({required this.id, required this.icon, required this.label});

  final int id;
  final IconData icon;
  final String label;
}

/// The tabs of the app as iOS 27 draws them: a capsule of glass with a platter under the tab that is open. Held, the
/// platter lifts into a clear lens that is a little bigger than the capsule, follows the finger across the tabs and
/// settles on the nearest when let go; what is under the lens is in the accent colour, what is outside it is not.
///
/// The lens is a second piece of glass with a layer of its own (it has to bend the capsule and its icons, which the
/// capsule's layer cannot), mounted only while it shows. Without glass (the effects are lightened, the system asks for
/// less transparency) there is no lens: the platter stays, and moves to the tab that is touched.
///
/// The bar floats under a [GlassLayer]. Nothing rebuilds while a finger moves: the platter, the mask of the accent
/// colour and the lens read the springs as they paint.
class LiquidTabBar extends StatefulWidget {
  const LiquidTabBar({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelected,
    required this.height,
    this.wide = false,
    this.fading = false,
    this.active = true,
    this.axis = Axis.horizontal,
    this.iconOnly = false,
  });

  final List<LiquidTab> tabs;

  /// The [LiquidTab.id] of the tab that is open.
  final int selected;
  final ValueChanged<int> onSelected;
  final double height;

  /// Each tab is its icon with the word beside it, not above: the bar is low.
  final bool wide;

  /// Whether the bar is being faded in or out as a whole (the bars fold). The dark platter blends with what is under
  /// it, and a faded layer has nothing under it to blend with: it would flash white, so it is a plain shade meanwhile.
  final bool fading;

  /// Whether one of [tabs] is currently open. False while a detached tab (Search) is open: the platter and accent tint
  /// stay hidden until a finger touches the bar or another tab is picked.
  final bool active;

  /// The way the tabs run. [Axis.vertical] is the rail of a tablet or of a phone on its side: the tabs go down it, the
  /// width comes from the constraints and [height] is the whole length of the rail.
  final Axis axis;

  /// Only the icons, no words (a rail too narrow for them); the names stay as tooltips and for a screen reader.
  final bool iconOnly;

  @override
  State<LiquidTabBar> createState() => _LiquidTabBarState();
}

class _LiquidTabBarState extends State<LiquidTabBar>
    with TickerProviderStateMixin {
  /// Room round the row of tabs, so that the platter has glass on every side.
  static const _barPadding = EdgeInsets.symmetric(horizontal: 6, vertical: 4);
  static const _railPadding = EdgeInsets.symmetric(horizontal: 4, vertical: 6);

  bool get _vertical => widget.axis == Axis.vertical;
  EdgeInsets get _padding => _vertical ? _railPadding : _barPadding;

  /// The platter over light glass, and over dark glass, which iOS 27 darkens more the darker the glass is.
  static const _lightPlatter = [(Color(0x14000000), BlendMode.srcOver)];
  static const _darkPlatter = [
    (Color(0xFFDEDEDE), BlendMode.multiply),
    (Color(0xFF121212), BlendMode.difference),
  ];

  /// A solid bar has no glass under the platter to take its tone from.
  static const _solidPlatter = [(Color(0x1A808080), BlendMode.srcOver)];

  /// The dark platter's shade without blending, for a bar that is fading.
  static const _fadingDarkPlatter = [(Color(0x2E000000), BlendMode.srcOver)];

  /// Pulling past either end stretches the bar sideways by a twelfth of the pull.
  static const _stretchResistance = 1 / 12;

  /// How much the bar swells while it is held (iOS 27: 4.2%).
  static const _pressScale = 1.042;

  /// How much larger the icons look in the lens than outside it.
  static const _lensIconScale = 1.1;

  static const _follow = Motion.interactiveSpring(snapToEnd: true);
  static const _settle = Motion.bouncySpring(snapToEnd: true);
  static const _thickness = Motion.smoothSpring(
    duration: Duration(milliseconds: 300),
    snapToEnd: true,
  );
  static const _squash = Motion.cupertino(
    duration: Duration(milliseconds: 150),
  );

  /// The lens springs back to rest like iOS 27's: damping 0.55, period 0.74 s.
  static const _recover = Motion.cupertino(
    duration: Duration(milliseconds: 618),
    bounce: .45,
  );

  /// A clear lens that shows the bar 18% smaller and bends and splits colour along its rim, strongly enough to warp
  /// what is under it (the owner found the first 10 / 15 / 14% too faint).
  static const _lensSettings = LiquidGlassSettings(
    refractionHeight: 20,
    refractionAmount: 20,
    refractionFitsShape: false,
    dispersion: -.3,
    frost: 0,
    contourStrength: .3,
    backdropShrink: 0.18,
  );

  late final _position = SingleMotionController(
    motion: _settle,
    vsync: this,
    initialValue: _slotOf(widget.selected).toDouble(),
  );
  late final _press = SingleMotionController(motion: _thickness, vsync: this);
  late final _jelly = SingleMotionController(motion: _recover, vsync: this);
  late final _stretch = MotionController<Offset>(
    motion: _follow,
    vsync: this,
    converter: const OffsetMotionConverter(),
    initialValue: Offset.zero,
  );
  late final _selection = TabSelection(
    position: _position,
    press: _press,
    jelly: _jelly,
    tabCount: widget.tabs.length,
    backdropShrink: _lensSettings.backdropShrink,
    iconScale: _lensIconScale,
    axis: widget.axis,
  );
  late final _barTransform = Listenable.merge([_press, _stretch]);
  final _showLens = ValueNotifier(false);
  final _lensVisibility = ValueNotifier<double>(0);

  double _jellyTarget = 0;
  double _speedPeak = 0;
  late int _target = _slotOf(widget.selected);
  Size _size = Size.zero;
  bool _held = false;
  bool _dragging = false;
  double _pressTarget = 0;

  /// The finger's last position in tabs, without rubber banding.
  double _finger = 0;
  Offset? _pendingDrag;
  int? _pendingDragFrame;

  /// Whether the lens is drawn at all, and whether the springs run: set in [build] from the glass mode and the person's
  /// motion setting.
  bool _lens = true;
  bool _springs = true;

  int _slotOf(int id) =>
      math.max(0, widget.tabs.indexWhere((tab) => tab.id == id));
  int get _lastTab => widget.tabs.length - 1;
  double get _slot =>
      (_vertical
          ? _size.height - _padding.vertical
          : _size.width - _padding.horizontal) /
      widget.tabs.length;
  double get _arrivalDistance => .15 * math.max(_lastTab, 1);

  @override
  void initState() {
    super.initState();
    _position
      ..addListener(_onPositionTick)
      ..addStatusListener(_onPositionStatus);
    _press.addListener(_onPressTick);
  }

  @override
  void didUpdateWidget(LiquidTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _selection.tabCount = widget.tabs.length;
    if (widget.selected != oldWidget.selected && !_held) {
      _moveTo(_slotOf(widget.selected));
    }
  }

  @override
  void dispose() {
    _cancelPendingDrag();
    _position
      ..removeListener(_onPositionTick)
      ..removeStatusListener(_onPositionStatus)
      ..dispose();
    _press
      ..removeListener(_onPressTick)
      ..dispose();
    _jelly.dispose();
    _stretch.dispose();
    _showLens.dispose();
    _lensVisibility.dispose();
    super.dispose();
  }

  void _onPositionTick() {
    final speed = _position.velocity.abs() * _slot;
    final target = TabSelection.jellyTarget(speed);
    if (target > _speedPeak && target > .05) {
      _speedPeak = target;
      if (target - _jellyTarget > .01) {
        _jellyTarget = target;
        _springTo(_jelly, _squash, target);
      }
    } else if (_jellyTarget != 0 && target < _speedPeak * .85) {
      _speedPeak = 0;
      _jellyTarget = 0;
      _springTo<double>(_jelly, _recover, 0);
    }
    _updatePress();
  }

  void _onPositionStatus(AnimationStatus status) {
    if (status.isAnimating || _jellyTarget == 0) return;
    _speedPeak = 0;
    _jellyTarget = 0;
    _springTo<double>(_jelly, _recover, 0);
  }

  void _onPressTick() {
    _lensVisibility.value = _press.value.clamp(0.0, 1.0);
    _showLens.value = _pressTarget == 1 || _press.value > .005;
  }

  /// Keeps the lens up while held and until the platter has nearly reached its tab.
  void _updatePress() {
    final show =
        _lens &&
        (_held || (_position.value - _target).abs() > _arrivalDistance);
    final target = show ? 1.0 : 0.0;
    if (target == _pressTarget) return;
    _pressTarget = target;
    _press.animateTo(target);
    _onPressTick();
  }

  double get _swell => 1 + (_pressScale - 1) * math.max(_press.value, 0);

  /// The tab position under [local], undoing the bar's swell about its centre.
  double _positionAt(Offset local) {
    final length = _vertical ? _size.height : _size.width;
    final center = length / 2;
    final at = _vertical ? local.dy : local.dx;
    final x = center + (at - center) / _swell;
    return (x - (_vertical ? _padding.top : _padding.left)) / _slot - .5;
  }

  int _tabAt(Offset local) => _positionAt(local).round().clamp(0, _lastTab);

  /// Retargets [controller], switching to [motion] only if it differs: setting a motion restarts the simulation.
  static void _springTo<T extends Object>(
    MotionController<T> controller,
    Motion motion,
    T target,
  ) {
    if (controller.motion != motion) controller.motion = motion;
    controller.animateTo(target);
  }

  void _track(Offset local, {required Motion motion}) {
    _finger = _positionAt(local);
    final clamped = _finger.clamp(0.0, _lastTab.toDouble());
    if (_springs) {
      _springTo(_position, motion, clamped);
    } else {
      _position.value = clamped;
    }
    if (!_lens) return;
    final at = _vertical ? local.dy : local.dx;
    final length = _vertical ? _size.height : _size.width;
    final past = at < 0 ? at : math.max(at - length, 0).toDouble();
    _springTo(
      _stretch,
      _follow,
      Offset(_vertical ? 0 : past, _vertical ? past : 0).withResistance(
        _stretchResistance,
      ),
    );
  }

  void _onDown(DragDownDetails details) {
    if (_size.isEmpty) return;
    _cancelPendingDrag();
    _held = true;
    _dragging = false;
    _track(details.localPosition, motion: _settle);
    _updatePress();
  }

  void _onDragUpdate(Offset local) {
    if (!_held) return;
    _dragging = true;
    _finger = _positionAt(local);
    final scheduled = _pendingDrag != null;
    _pendingDrag = local;
    if (!scheduled) {
      _pendingDragFrame = SchedulerBinding.instance.scheduleFrameCallback(
        _flushDrag,
      );
    }
  }

  /// Retargets the springs to the latest drag position, once per frame: a spring restarted outside a frame starts its
  /// clock on the next one, which still shows the start value.
  void _flushDrag(Duration timeStamp) {
    final local = _pendingDrag;
    _pendingDrag = null;
    _pendingDragFrame = null;
    if (local != null && _held) _track(local, motion: _follow);
  }

  void _cancelPendingDrag() {
    if (_pendingDragFrame case final id?) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(id);
    }
    _pendingDrag = null;
    _pendingDragFrame = null;
  }

  void _onDragEnd(DragEndDetails details) {
    if (!_held) return;
    final flick = details.velocity.pixelsPerSecond;
    final velocity = (_vertical ? flick.dy : flick.dx) / _slot;
    final nearest = _finger.round().clamp(0, _lastTab);
    var target = nearest;
    // A flick carries at least one tab further, projected 0.3 s ahead
    if (velocity.abs() > .5 * math.max(_lastTab, 1)) {
      target = (_finger + velocity * .3).round().clamp(0, _lastTab);
      if (velocity > 0 && target <= nearest && nearest < _lastTab) {
        target = nearest + 1;
      } else if (velocity < 0 && target >= nearest && nearest > 0) {
        target = nearest - 1;
      }
    }
    _release(target);
  }

  void _onCancel() {
    if (!_held) return;
    _release(
      _dragging ? _finger.round().clamp(0, _lastTab) : _slotOf(widget.selected),
    );
  }

  void _release(int slot, {bool tap = false}) {
    _cancelPendingDrag();
    _held = false;
    _dragging = false;
    if (_lens) _springTo(_stretch, _settle, Offset.zero);
    _moveTo(slot);
    _select(slot, again: tap);
  }

  void _moveTo(int slot) {
    _target = slot;
    if (_springs) {
      _springTo(_position, _settle, slot.toDouble());
    } else {
      _position.value = slot.toDouble();
    }
    _updatePress();
  }

  /// [again]: the tab that is open was touched, which the app takes as "back to its first page". A drag that ends where it
  /// began, or is cancelled, is not a touch.
  void _select(int slot, {bool again = false}) {
    final id = widget.tabs[slot].id;
    if (widget.active && id == widget.selected && !again) return;
    if (!widget.active || id != widget.selected) {
      HapticFeedback.selectionClick();
    }
    widget.onSelected(id);
  }

  void _activate(int slot) {
    _moveTo(slot);
    _select(slot, again: true);
  }

  Matrix4 _barMatrix(Size size) {
    final swell = _swell;
    final stretch = _stretch.value;
    final (x, y) = _stretchScale(stretch, size);
    final center = size.center(Offset.zero) + stretch / 2;
    return Matrix4.translationValues(center.dx, center.dy, 0)
      ..scaleByDouble(x * swell, y * swell, 1, 1)
      ..translateByDouble(-size.width / 2, -size.height / 2, 0, 1);
  }

  /// Volume-preserving stretch for an offset in pixels, as [RawLiquidStretch] computes it.
  static (double, double) _stretchScale(Offset stretch, Size size) {
    if (stretch == Offset.zero || size.isEmpty) return (1, 1);
    final rx = stretch.dx.abs() / size.width;
    final ry = stretch.dy.abs() / size.height;
    final baseX = 1 + rx;
    final baseY = 1 + ry;
    final volume = 1 + math.sqrt(rx * rx + ry * ry) * .5;
    final correction = math.sqrt(volume / (baseX * baseY));
    return (baseX * correction, baseY * correction);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final glassy =
        GlassConfig.mode != GlassMode.solid && GlassLayerScope.of(context);
    final springs = !app.Motion.reduced(context);
    final lens = glassy && springs;
    if (!lens && _lens) {
      // The lens goes while it is up (the effects were just lightened): the platter is all that is left
      _pressTarget = 0;
      _press.value = 0;
      _jelly.value = 0;
      _stretch.value = Offset.zero;
      _showLens.value = false;
    }
    _lens = lens;
    _springs = springs;
    final platter = !glassy
        ? _solidPlatter
        : p.brightness == Brightness.dark
        ? (widget.fading ? _fadingDarkPlatter : _darkPlatter)
        : _lightPlatter;
    return LayoutBuilder(
      builder: (context, constraints) {
        _size = Size(constraints.maxWidth, widget.height);
        final bar = Glass(
          borderRadius: BorderRadius.circular(
            (_vertical ? _size.width : widget.height) / 2,
          ),
          child: SizedBox.fromSize(
            size: _size,
            child: Padding(
              padding: _padding,
              child: RepaintBoundary(child: _buildRows(p, platter, lens)),
            ),
          ),
        );
        // Fake glass cannot read what is painted above its own backdrop filter, so a fake lens sits beneath the bar
        final fake = !GlassConfig.refracts;
        final lensWidget = _buildLens();
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          // The tabs carry the semantics (name, selected, tap); this one is only the finger's, and an unnamed button
          excludeFromSemantics: true,
          onTapUp: (details) =>
              _release(_tabAt(details.localPosition), tap: true),
          onHorizontalDragDown: _vertical ? null : _onDown,
          onHorizontalDragStart: _vertical
              ? null
              : (details) => _onDragUpdate(details.localPosition),
          onHorizontalDragUpdate: _vertical
              ? null
              : (details) => _onDragUpdate(details.localPosition),
          onHorizontalDragEnd: _vertical ? null : _onDragEnd,
          onHorizontalDragCancel: _vertical ? null : _onCancel,
          onVerticalDragDown: _vertical ? _onDown : null,
          onVerticalDragStart: _vertical
              ? (details) => _onDragUpdate(details.localPosition)
              : null,
          onVerticalDragUpdate: _vertical
              ? (details) => _onDragUpdate(details.localPosition)
              : null,
          onVerticalDragEnd: _vertical ? _onDragEnd : null,
          onVerticalDragCancel: _vertical ? _onCancel : null,
          child: ListenableTransform(
            listenable: _barTransform,
            transform: _barMatrix,
            child: Stack(
              clipBehavior: Clip.none,
              children: [if (fake) lensWidget, bar, if (!fake) lensWidget],
            ),
          ),
        );
      },
    );
  }

  Widget _buildRows(Palette p, List<(Color, BlendMode)> platter, bool lens) {
    final showSelection = widget.active || _held;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (showSelection)
          CustomPaint(
            painter: TabPlatterPainter(
              _selection,
              layers: platter,
              fadesWithLens: lens,
            ),
          ),
        if (showSelection)
          ClipPath(
            clipper: TabSelectionClipper(_selection, inverse: true),
            child: _buildRow(p.text, p.text, semantics: true),
          )
        else
          _buildRow(p.text, p.text, semantics: true),
        if (showSelection)
          IgnorePointer(
            child: ExcludeSemantics(
              child: ClipPath(
                clipper: TabSelectionClipper(_selection),
                child: ListenableTransform(
                  listenable: _selection.listenable,
                  transform: (size) => scaleAbout(
                    _selection.rect(size).center,
                    _selection.tintScale,
                  ),
                  // The glyph is the accent, the word its deep shade: the accent itself is 3.5:1 on the tint of the
                  // platter, too little for a word this small
                  child: CustomPaint(
                    painter: _AccentRowPainter(
                      selection: _selection,
                      tabs: widget.tabs,
                      icon: p.primary,
                      label: p.link,
                      wide: widget.wide,
                      axis: widget.axis,
                      iconOnly: widget.iconOnly,
                      style: Theme.of(context).textTheme.labelSmall,
                      textScaler: MediaQuery.textScalerOf(context),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildRow(Color icon, Color label, {bool semantics = false}) {
    Widget item(LiquidTab tab) => RepaintBoundary(
      child: _TabItem(
        tab: tab,
        icon: icon,
        label: label,
        wide: widget.wide,
        iconOnly: widget.iconOnly,
      ),
    );

    return Flex(
      direction: widget.axis,
      children: [
        for (final (slot, tab) in widget.tabs.indexed)
          Expanded(
            child: semantics
                // The node is as tall as the bar, not as the row inside its padding: 48 dp to be found and pressed
                ? OverflowBox(
                    // (A rail's tabs are as tall as their slot, and as wide as the rail.)
                    minHeight: _vertical ? null : widget.height,
                    maxHeight: _vertical ? null : widget.height,
                    child: Tooltip(
                    message: tab.label,
                    // A long press is the bar's own (holding lifts the lens): the tip is for a pointer
                    triggerMode: TooltipTriggerMode.manual,
                    excludeFromSemantics: true,
                    child: Semantics(
                      container: true,
                      button: true,
                      selected: widget.active && tab.id == widget.selected,
                      label: tab.label,
                      onTap: () => _activate(slot),
                      excludeSemantics: true,
                      // The arrow keys and OK reach the tab; a touch is the bar's
                      child: FocusTap(
                        onTap: () => _activate(slot),
                        touch: false,
                        semantic: false,
                        child: item(tab),
                      ),
                    ),
                  ),
                  )
                : item(tab),
          ),
      ],
    );
  }

  Widget _buildLens() {
    return Positioned.fill(
      child: IgnorePointer(
        child: ValueListenableBuilder(
          valueListenable: _showLens,
          builder: (context, show, lens) =>
              show ? lens! : const SizedBox.shrink(),
          child: CustomSingleChildLayout(
            delegate: LoupeLayoutDelegate(_selection, padding: _padding),
            child: ListenableTransform(
              listenable: _jelly,
              transform: (size) {
                final (:x, :y) = _selection.jellyScale;
                return scaleAbout(size.center(Offset.zero), x, y);
              },
              child: RepaintBoundary(
                child: ValueListenableBuilder(
                  valueListenable: _lensVisibility,
                  builder: (context, visibility, child) => CustomPaint(
                    painter: _LensShadowPainter(visibility),
                    child: LiquidGlass.withOwnLayer(
                      settings: _lensSettings,
                      fake: !GlassConfig.refracts,
                      appearance: LiquidGlassAppearance(visibility: visibility),
                      shape: const LiquidRoundedSuperellipse(borderRadius: 64),
                      child: const SizedBox.expand(),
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
}

/// The lens's soft shadow, painted only outside it: a glass shadow would lie under the lens's own layer, which reads it
/// and would dim the whole lens, while Apple's is as bright inside as the bar.
class _LensShadowPainter extends CustomPainter {
  const _LensShadowPainter(this.visibility);

  final double visibility;

  static const _shadow = BoxShadow(color: Color(0x1A000000), blurRadius: 30);

  @override
  void paint(Canvas canvas, Size size) {
    final opacity = visibility.clamp(0.0, 1.0);
    if (opacity == 0) return;
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(size.shortestSide / 2),
    );
    final paint = _shadow.toPaint()
      ..color = _shadow.color.withValues(alpha: _shadow.color.a * opacity);
    canvas
      ..save()
      ..clipPath(
        Path()
          ..addRect(rrect.outerRect.inflate(_shadow.blurRadius * 2))
          ..addRRect(rrect)
          ..fillType = PathFillType.evenOdd,
      )
      ..drawRRect(rrect, paint)
      ..restore();
  }

  @override
  bool shouldRepaint(_LensShadowPainter oldDelegate) =>
      oldDelegate.visibility != visibility;
}

class _TabItem extends StatelessWidget {
  const _TabItem({
    required this.tab,
    required this.icon,
    required this.label,
    required this.wide,
    this.iconOnly = false,
  });

  final LiquidTab tab;
  final Color icon;
  final Color label;
  final bool wide;
  final bool iconOnly;

  @override
  Widget build(BuildContext context) {
    final glyph = Icon(tab.icon, color: icon, size: wide ? 22 : 26);
    if (iconOnly) return Center(child: glyph);
    final name = Text(
      tab.label,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.visible,
      style: Theme.of(context).textTheme.labelSmall
          ?.copyWith(color: label, fontSize: 10.5, fontWeight: FontWeight.w600),
    );
    // On its side the word goes beside the icon: there is no height to stack them. The whole group shrinks to the room it
    // has (a longer word, large text), and never touches the next tab
    final group = wide
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [glyph, const SizedBox(width: 6), name],
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [glyph, const SizedBox(height: 2), name],
          );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: FittedBox(fit: BoxFit.scaleDown, child: group),
    );
  }
}

/// The tabs once more, in the accent colour, painted straight on the canvas: they show only through the lens, and as
/// widgets they would be a second "Listen" and a second search icon for everything that looks for one (a test, a screen
/// reader). Laid out as [_TabItem] lays them out; each grows about its own centre while the lens is up.
class _AccentRowPainter extends CustomPainter {
  _AccentRowPainter({
    required this.selection,
    required this.tabs,
    required this.icon,
    required this.label,
    required this.wide,
    required this.style,
    required this.textScaler,
    this.axis = Axis.horizontal,
    this.iconOnly = false,
  }) : super(repaint: selection.listenable);

  final TabSelection selection;
  final List<LiquidTab> tabs;
  final Color icon;
  final Color label;
  final bool wide;
  final Axis axis;
  final bool iconOnly;
  final TextStyle? style;
  final TextScaler textScaler;

  @override
  void paint(Canvas canvas, Size size) {
    final vertical = axis == Axis.vertical;
    final cell = vertical
        ? Size(size.width, size.height / tabs.length)
        : Size(size.width / tabs.length, size.height);
    final glyphSize = wide ? 22.0 : 26.0;
    final grow = selection.iconGrowth;
    for (final (i, tab) in tabs.indexed) {
      final glyph = TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: String.fromCharCode(tab.icon.codePoint),
          style: TextStyle(
            inherit: false,
            color: icon,
            fontSize: glyphSize,
            fontFamily: tab.icon.fontFamily,
            package: tab.icon.fontPackage,
            height: 1,
            leadingDistribution: TextLeadingDistribution.even,
          ),
        ),
      )..layout();
      final word = iconOnly
          ? null
          : (TextPainter(
              textDirection: TextDirection.ltr,
              textScaler: textScaler,
              maxLines: 1,
              text: TextSpan(
                text: tab.label,
                style: style?.copyWith(
                  color: label,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            )..layout());
      final center = vertical
          ? Offset(cell.width / 2, (i + .5) * cell.height)
          : Offset((i + .5) * cell.width, cell.height / 2);
      // The group of icon and word, as the row above has it in a FittedBox that only shrinks
      final gap = wide ? 6.0 : 2.0;
      final wordW = word?.width ?? 0.0;
      final wordH = word?.height ?? 0.0;
      final groupW = word == null
          ? glyphSize
          : wide
          ? glyphSize + gap + wordW
          : math.max(glyphSize, wordW);
      final groupH = word == null
          ? glyphSize
          : wide
          ? math.max(glyphSize, wordH)
          : glyphSize + gap + wordH;
      final fit = math.min(
        1.0,
        math.min((cell.width - 8) / groupW, cell.height / groupH),
      );
      canvas
        ..save()
        ..translate(center.dx, center.dy)
        ..scale(grow * fit);
      if (word == null) {
        glyph.paint(canvas, Offset(-glyph.width / 2, -glyph.height / 2));
      } else if (wide) {
        glyph.paint(
          canvas,
          Offset(
            -groupW / 2 + (glyphSize - glyph.width) / 2,
            -glyph.height / 2,
          ),
        );
        word.paint(
          canvas,
          Offset(-groupW / 2 + glyphSize + gap, -word.height / 2),
        );
      } else {
        glyph.paint(
          canvas,
          Offset(
            -glyph.width / 2,
            -groupH / 2 + (glyphSize - glyph.height) / 2,
          ),
        );
        word.paint(
          canvas,
          Offset(-word.width / 2, -groupH / 2 + glyphSize + gap),
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_AccentRowPainter old) =>
      old.selection != selection ||
      !listEquals(old.tabs, tabs) ||
      old.icon != icon ||
      old.label != label ||
      old.wide != wide ||
      old.axis != axis ||
      old.iconOnly != iconOnly ||
      old.style != style ||
      old.textScaler != textScaler;
}
