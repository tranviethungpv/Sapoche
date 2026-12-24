import 'dart:math' as math;
import 'dart:ui' as ui;
import 'dart:ui' show FlutterView, SemanticsRole;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../data/app_log.dart';
import '../../../theme/theme.dart';
import '../focus_nav.dart';
import '../glass.dart';
import '../motion.dart';
import 'glass_surfaces.dart';

/// How what floats over a page comes and goes, as on iOS: an alert settles into its place from a little larger, a menu
/// grows out of what was touched on a spring, and both only fade while the system's "reduce motion" is on
/// ([Motion.pace]).

/// A route that is seen to fade while the system asks for less motion: a controller left to itself runs twenty times as
/// fast then, and the fade that stands in for the movement would be no fade.
mixin _Paced<T> on ModalRoute<T> {
  MotionPace get pace;

  /// How far it had come when it began to go; null until then.
  double? _left;

  @override
  void install() {
    super.install();
    controller!.addStatusListener((status) {
      if (status == AnimationStatus.reverse) _left ??= controller!.value;
    });
  }

  /// A measure of it at [t] of its way: as [came] has it while it comes, and from there, whatever that was, by [goes]
  /// (told what is left of its going, 1 to 0) once it goes. So one closed before it was all there does not jump.
  double _along(
    double t,
    double Function(double t) came,
    double Function(double from, double left) goes,
  ) {
    final left = _left;
    return left == null
        ? came(t)
        : goes(came(left), left == 0 ? 0 : (t / left).clamp(0.0, 1.0));
  }

  /// How much of it is seen. It goes evenly over its whole time: when it stood until the last third and went then, most
  /// of it was gone in the last frame (owner 2026-12-24).
  late final Animation<double> opacity = animation!.drive(
    Animatable.fromCallback(
      (t) => _along(
        t,
        pace.opacity.transform,
        (from, left) => from * Curves.easeInOut.transform(left),
      ),
    ),
  );

  @override
  AnimationController createAnimationController() => pace != MotionPace.fade
      ? super.createAnimationController()
      : _fades(navigator!);
}

AnimationController _fades(TickerProvider vsync) => AnimationController(
  vsync: vsync,
  duration: MotionPace.fade.of(0),
  animationBehavior: AnimationBehavior.preserve,
);

/// An alert: in place of [showDialog], over the page made darker. The answer comes as it begins to go; [onGone] is called
/// once it is off the screen, for what it still draws until then (a [TextEditingController]) to be let go of.
Future<T?> showGlassDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  VoidCallback? onGone,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = _AlertRoute<T>(
    context: context,
    builder: builder,
    themes: InheritedTheme.capture(from: context, to: navigator.context),
    barrierDismissible: barrierDismissible,
    pace: Motion.pace(context),
  );
  if (onGone != null) route.completed.whenComplete(onGone);
  return navigator.push(route);
}

class _AlertRoute<T> extends DialogRoute<T> with _Paced<T> {
  _AlertRoute({
    required super.context,
    required super.builder,
    required super.themes,
    required super.barrierDismissible,
    super.barrierColor,
    required this.pace,
  }) : super(traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop);

  @override
  final MotionPace pace;

  @override
  Duration get transitionDuration => pace.of(Motion.spring);

  @override
  Duration get reverseTransitionDuration => pace.of(Motion.medium);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => GlassFadeTransition(
    opacity: opacity,
    child: _settling(animation, child),
  );

  Widget _settling(Animation<double> animation, Widget child) =>
      pace == MotionPace.full
      ? AnimatedBuilder(
          animation: animation,
          // It comes from a little larger and goes where it stands
          builder: (context, child) => Transform.scale(
            scale: _along(
              animation.value,
              (t) => 1.12 - 0.12 * Motion.smooth.transform(t),
              (from, _) => from,
            ),
            child: child,
          ),
          child: child,
        )
      : child;
}

/// A sheet in a wide window ([SheetCard]): it comes and goes as an alert does, in the middle. One opened from another
/// takes its place, which comes back when it closes, and the page is made darker only once.
Future<T?> showSheetCard<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  required bool useRootNavigator,
  required bool onGlass,
  Color? shade,
}) {
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  return navigator.push(
    _CardRoute<T>(
      context: context,
      builder: builder,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      barrierColor: ModalRoute.of(context) is _CardRoute
          ? Colors.transparent
          : shade ?? Colors.black54,
      onGlass: onGlass,
      pace: Motion.pace(context),
    ),
  );
}

class _CardRoute<T> extends _AlertRoute<T> {
  _CardRoute({
    required super.context,
    required super.builder,
    required super.themes,
    required super.barrierColor,
    required super.pace,
    required this.onGlass,
  }) : super(barrierDismissible: true);

  /// Whether the card's ground is glass, and not one it draws itself.
  final bool onGlass;

  @override
  bool canTransitionTo(TransitionRoute<dynamic> nextRoute) =>
      nextRoute is _CardRoute;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final shown = AnimationMin(
      opacity,
      ReverseAnimation(secondaryAnimation),
    );
    final moved = _settling(animation, child);
    return onGlass
        ? GlassFadeTransition(opacity: shown, child: moved)
        : FadeTransition(opacity: shown, child: moved);
  }
}

/// Where a menu of the size [menu] goes in a window of the size [window], told once it is laid out: at the top of the
/// place, away from the nearer side edge. And how far up the lifted row goes for the menu to fit under it.
typedef MenuPlace = (RelativeRect, double lift) Function(Size window, Size menu);

/// A menu of [entries] on glass ([GlassMenuBody]), at [place]: in place of [showMenu]. It grows out of [origin], a place
/// in the window, and goes back into it. With a [preview], the row it is about stands lifted beside it over the page made
/// a little darker. It closes when the window changes size: what it stands beside is laid out anew.
Future<T?> showGlassMenu<T>(
  BuildContext context, {
  required List<PopupMenuEntry<T>> entries,
  required MenuPlace place,
  required Rect origin,
  BoxConstraints constraints = const BoxConstraints(
    minWidth: 112,
    maxWidth: 280,
  ),
  double? maxHeight,
  MenuPreview? preview,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  final watch = _ClosesOnResize(navigator, View.of(context))..start();
  focusFirstOfNewRoute();
  return navigator
      .push(
        _MenuRoute<T>(
          entries: entries,
          place: place,
          origin: origin,
          constraints: constraints,
          maxHeight: maxHeight,
          preview: preview,
          themes: InheritedTheme.capture(from: context, to: navigator.context),
          barrierLabel: MaterialLocalizations.of(
            context,
          ).menuDismissLabel,
          pace: Motion.pace(context),
          light: Theme.of(context).brightness == Brightness.light,
        ),
      )
      .whenComplete(watch.stop);
}

class _MenuRoute<T> extends PopupRoute<T> with _Paced<T> {
  _MenuRoute({
    required this.entries,
    required this.place,
    required this.origin,
    required this.constraints,
    required this.maxHeight,
    required this.preview,
    required this.themes,
    required this.barrierLabel,
    required this.pace,
    required this.light,
  }) : super(traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop);

  final List<PopupMenuEntry<T>> entries;
  final MenuPlace place;
  final Rect origin;
  final BoxConstraints constraints;
  final double? maxHeight;
  final MenuPreview? preview;
  final CapturedThemes themes;
  @override
  final MotionPace pace;
  final bool light;

  @override
  final String barrierLabel;

  /// Where the menu was laid out: what it grows out of is told against it.
  Rect? _stands;

  @override
  bool get barrierDismissible => true;

  @override
  Color? get barrierColor =>
      preview == null ? null : Colors.black.withValues(alpha: light ? 0.2 : 0.42);

  @override
  Duration get transitionDuration => pace.of(Motion.spring);

  @override
  Duration get reverseTransitionDuration => pace.of(Motion.medium);

  /// The point of the menu, from -1 to 1 each way, that stands still while it grows: the one nearest to [origin].
  Alignment get _from {
    final menu = _stands;
    if (menu == null || menu.isEmpty) return Alignment.topRight;
    final d = origin.center - menu.center;
    return Alignment(
      (d.dx / (menu.width / 2)).clamp(-1.0, 1.0),
      (d.dy / (menu.height / 2)).clamp(-1.0, 1.0),
    );
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final media = MediaQuery.of(context);
    final lifted = preview;
    return MediaQuery.removePadding(
      context: context,
      removeTop: true,
      removeBottom: true,
      removeLeft: true,
      removeRight: true,
      child: LayoutBuilder(
        builder: (context, _) => CustomMultiChildLayout(
          delegate: _MenuLayout(
            place: place,
            row: lifted?.row,
            risen: pace == MotionPace.full
                ? animation.drive(CurveTween(curve: Motion.snappy))
                : kAlwaysCompleteAnimation,
            padding: media.padding,
            avoid: DisplayFeatureSubScreen.avoidBounds(media).toList(),
            onPlaced: (rect) => _stands = rect,
          ),
          children: [
            if (lifted != null)
              LayoutId(
                id: _Part.row,
                child: FadeTransition(
                  opacity: opacity,
                  // In the theme of the menu beside it: the row was drawn for the player's dark ground, which the app's
                  // light one is not
                  child: themes.wrap(_Lifted(preview: lifted)),
                ),
              ),
            LayoutId(
              id: _Part.menu,
              child: _grown(animation, themes.wrap(_menu(context))),
            ),
          ],
        ),
      ),
    );
  }

  Widget _menu(BuildContext context) => ConstrainedBox(
    constraints: constraints,
    child: IntrinsicWidth(
      stepWidth: 56,
      child: Semantics(
        role: SemanticsRole.menu,
        scopesRoute: true,
        namesRoute: true,
        explicitChildNodes: true,
        label: MaterialLocalizations.of(context).popupMenuLabel,
        child: Material(
          type: MaterialType.transparency,
          child: SingleChildScrollView(
            // Its shadow is drawn in it
            clipBehavior: Clip.none,
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: GlassMenuBody<T>(entries: entries, maxHeight: maxHeight),
          ),
        ),
      ),
    ),
  );

  Widget _grown(Animation<double> animation, Widget menu) => GlassFadeTransition(
    opacity: opacity,
    child: pace == MotionPace.full
        ? AnimatedBuilder(
            animation: animation,
            builder: (context, child) {
              final scale = _along(
                animation.value,
                (t) => 0.25 + 0.75 * Motion.snappy.transform(t),
                (from, left) =>
                    from * (0.6 + 0.4 * Curves.easeOut.transform(left)),
              );
              return Transform.scale(
                scale: scale,
                alignment: _from,
                child: child,
              );
            },
            child: menu,
          )
        : menu,
  );

  @override
  void dispose() {
    preview?.image.dispose();
    super.dispose();
  }
}

enum _Part { row, menu }

/// Puts the menu where [place] says, growing away from the nearer side edge of the window, inside the window (and on the
/// nearer side of a fold), and the lifted [row] where the menu leaves it, as far on its way there as [risen] is.
class _MenuLayout extends MultiChildLayoutDelegate {
  _MenuLayout({
    required this.place,
    required this.row,
    required this.risen,
    required this.padding,
    required this.avoid,
    required this.onPlaced,
  }) : super(relayout: risen);

  final MenuPlace place;
  final Rect? row;
  final Animation<double> risen;
  final EdgeInsets padding;
  final List<Rect> avoid;
  final ValueChanged<Rect> onPlaced;

  static const _edge = 8.0;

  @override
  void performLayout(Size size) {
    final menu = layoutChild(
      _Part.menu,
      BoxConstraints.loose(
        size,
      ).deflate(const EdgeInsets.all(_edge) + padding),
    );
    final (at, lift) = place(size, menu);
    final wanted = at.left > at.right
        ? size.width - at.right - menu.width
        : at.left;
    final from = at.toRect(Offset.zero & size).center;
    final screen = DisplayFeatureSubScreen.subScreensInBounds(
      Offset.zero & size,
      avoid,
    ).reduce((a, b) => (b.center - from).distance < (a.center - from).distance ? b : a);
    final free = padding.deflateRect(screen).deflate(_edge);
    final placed = Offset(
      wanted.clamp(free.left, math.max(free.left, free.right - menu.width)),
      at.top.clamp(free.top, math.max(free.top, free.bottom - menu.height)),
    );
    positionChild(_Part.menu, placed);
    onPlaced(placed & menu);
    final row = this.row;
    if (row == null) return;
    final stands = Rect.lerp(
      row,
      MenuPreview.placeOf(row).shift(Offset(0, -lift)),
      risen.value,
    )!;
    layoutChild(_Part.row, BoxConstraints.tight(stands.size));
    positionChild(_Part.row, stands.topLeft);
  }

  @override
  bool shouldRelayout(_MenuLayout old) =>
      row != old.row || padding != old.padding || !listEquals(avoid, old.avoid);
}

/// The row a menu is about, as it was drawn when the finger rested on it: a picture, which stands over the page while the
/// menu is open.
class MenuPreview {
  const MenuPreview({required this.image, required this.row});

  final ui.Image image;

  /// Where the row is in the window.
  final Rect row;

  /// How far the ground of the lifted row reaches past the row, and in from the edges of a row as wide as the window.
  static const margin = 6.0;

  /// The place of the lifted row, ground and all, not moved.
  static Rect placeOf(Rect row) => Rect.fromLTRB(
    row.left + margin,
    row.top - margin,
    row.right - margin,
    row.bottom + margin,
  );

  static final _told = <String>{};

  /// Says once a session why a menu opened without the row lifted.
  static void skipped(String reason) {
    if (_told.add(reason)) AppLog.w('ui', 'menu preview skipped: $reason');
  }

  @visibleForTesting
  static void reset() => _told.clear();

  /// The row at [context], whose own render object is a [RepaintBoundary]'s; null, with a line in the diary, where it
  /// cannot be had.
  static MenuPreview? of(BuildContext context) {
    final box = context.findRenderObject();
    if (box is! RenderRepaintBoundary || !box.attached || !box.hasSize) {
      skipped('no-row');
      return null;
    }
    try {
      return MenuPreview(
        image: box.toImageSync(
          pixelRatio: MediaQuery.devicePixelRatioOf(context),
        ),
        row: box.localToGlobal(Offset.zero) & box.size,
      );
    } on Object {
      skipped('no-picture');
      return null;
    }
  }
}

/// The lifted row, on a ground of its own with a shadow.
class _Lifted extends StatelessWidget {
  const _Lifted({required this.preview});

  final MenuPreview preview;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: DecoratedBox(
        key: const ValueKey('menu-preview'),
        decoration: BoxDecoration(
          color: context.palette.menu,
          borderRadius: BorderRadius.circular(16),
          boxShadow: context.shadowsOf(const [
            BoxShadow(
              color: Color(0x40000000),
              blurRadius: 24,
              offset: Offset(0, 8),
            ),
          ]),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          // The row at its own size, its middle in the middle of the ground
          child: OverflowBox(
            minWidth: 0,
            minHeight: 0,
            maxWidth: double.infinity,
            maxHeight: double.infinity,
            child: SizedBox.fromSize(
              size: preview.row.size,
              child: RawImage(image: preview.image, fit: BoxFit.fill),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Pops the menu that is on top of [navigator] when the size of [view] changes. A popup is modal, so while this runs it
/// is the top route.
class _ClosesOnResize with WidgetsBindingObserver {
  _ClosesOnResize(this.navigator, this.view) : _size = view.physicalSize;

  final NavigatorState navigator;
  final FlutterView view;
  final Size _size;

  void start() => WidgetsBinding.instance.addObserver(this);

  void stop() => WidgetsBinding.instance.removeObserver(this);

  @override
  void didChangeMetrics() {
    if (view.physicalSize == _size) return;
    stop();
    if (navigator.mounted) navigator.maybePop();
  }
}

/// A round button that opens a menu of [entries] under itself: in place of [PopupMenuButton].
class GlassMenuButton<T> extends StatelessWidget {
  const GlassMenuButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.entries,
    required this.onSelected,
    this.style,
  });

  final Widget icon;
  final String tooltip;

  /// Made when the menu is opened.
  final List<PopupMenuEntry<T>> Function() entries;
  final ValueChanged<T> onSelected;
  final ButtonStyle? style;

  @override
  Widget build(BuildContext context) => IconButton(
    icon: icon,
    tooltip: tooltip,
    style: style,
    onPressed: () async {
      final box = context.findRenderObject()! as RenderBox;
      // Told once: the button may be made over while the menu closes, as when the window turns
      final at = box.localToGlobal(Offset.zero) & box.size;
      final chosen = await showGlassMenu<T>(
        context,
        entries: entries(),
        origin: at,
        place: (window, _) =>
            (RelativeRect.fromRect(at, Offset.zero & window), 0),
      );
      if (chosen != null && context.mounted) onSelected(chosen);
    },
  );
}

/// A sheet while the system's "reduce motion" is on: it stands in its place at once and fades, sheet and shade together,
/// instead of rising. Pulled down by a finger it fades with the pull.
class FadedSheetRoute<T> extends ModalBottomSheetRoute<T> {
  FadedSheetRoute({
    required TickerProvider vsync,
    required super.builder,
    required super.capturedThemes,
    required super.isScrollControlled,
    required super.barrierLabel,
    required super.barrierOnTapHint,
    required super.backgroundColor,
    required super.modalBarrierColor,
    required super.constraints,
    required super.useSafeArea,
    required this.onGlass,
    super.elevation = 0,
  }) : super(
         showDragHandle: false,
         transitionAnimationController: _fades(vsync),
       );

  /// Whether the sheet's ground is glass, and not one it draws itself.
  final bool onGlass;

  Standing? _there;

  /// What the sheet is placed by: always up. The route itself comes and goes as any other.
  @override
  Animation<double>? get animation {
    final own = super.animation;
    if (own == null) return null;
    if (_there?.parent != own) _there = Standing(own);
    return _there;
  }

  @override
  void dispose() {
    super.dispose();
    // One that was given is not let go of by the route
    transitionAnimationController!.dispose();
  }

  @override
  Widget buildModalBarrier() =>
      FadeTransition(opacity: super.animation!, child: super.buildModalBarrier());

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => onGlass
      ? GlassFadeTransition(opacity: super.animation!, child: child)
      : FadeTransition(opacity: super.animation!, child: child);
}

/// The state of [parent] with the value of one that has arrived.
class Standing extends Animation<double> with AnimationWithParentMixin<double> {
  Standing(this.parent);

  @override
  final Animation<double> parent;

  @override
  double get value => 1;
}
