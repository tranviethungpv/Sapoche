import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../theme/theme.dart';
import '../glass.dart';
import '../motion.dart';
import 'glass_routes.dart';
import 'sheet_detents.dart';

export 'glass_routes.dart';

/// A bottom sheet whose ground is Liquid Glass, as the sheets of iOS 27 float over the page with a gap round them:
/// in place of [showModalBottomSheet], with the parts of it that the app uses. A sheet that is given a
/// [backgroundColor] of its own (one that draws its ground itself) is left as Material draws it. One with [detents], for
/// what may be long, opens at half of the window and is pulled up from there ([SheetDetents]). In a wide window it is a
/// card in the middle instead ([SheetCard]), closed by a touch beside it.
Future<T?> showGlassSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool useRootNavigator = false,
  bool useSafeArea = false,
  bool? showDragHandle,
  AnimationStyle? sheetAnimationStyle,
  Color? backgroundColor,
  BoxConstraints? constraints,
  bool detents = false,
}) {
  if (SheetCard.fits(context)) {
    final light = Theme.of(context).brightness == Brightness.light;
    return showSheetCard<T>(
      context: context,
      useRootNavigator: useRootNavigator,
      onGlass: backgroundColor == null,
      shade: backgroundColor == null && light ? _lightShade : null,
      builder: (context) => _Card(
        maxWidth: constraints?.maxWidth ?? (backgroundColor == null ? 560 : 640),
        // Of the window, as Material has it for a sheet that does not say it may be higher
        share: isScrollControlled ? 0.86 : 9 / 16,
        glass: backgroundColor == null,
        head: showDragHandle ?? true,
        child: Builder(builder: builder),
      ),
    );
  }
  if (Motion.pace(context) == MotionPace.fade) {
    final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
    final words = MaterialLocalizations.of(context);
    final light = Theme.of(context).brightness == Brightness.light;
    return navigator.push(
      FadedSheetRoute<T>(
        vsync: navigator,
        builder: backgroundColor != null
            ? builder
            : (context) => _onGlass(
                builder,
                handle: showDragHandle ?? true,
                detents: detents,
              ),
        capturedThemes: InheritedTheme.capture(
          from: context,
          to: navigator.context,
        ),
        isScrollControlled: isScrollControlled,
        barrierLabel: words.scrimLabel,
        barrierOnTapHint: words.scrimOnTapHint(words.bottomSheetLabel),
        backgroundColor: backgroundColor ?? Colors.transparent,
        modalBarrierColor: backgroundColor == null && light ? _lightShade : null,
        constraints: constraints,
        useSafeArea: useSafeArea,
        onGlass: backgroundColor == null,
      ),
    );
  }
  if (backgroundColor != null) {
    return showModalBottomSheet<T>(
      context: context,
      builder: builder,
      isScrollControlled: isScrollControlled,
      useRootNavigator: useRootNavigator,
      useSafeArea: useSafeArea,
      showDragHandle: showDragHandle,
      sheetAnimationStyle: sheetAnimationStyle,
      backgroundColor: backgroundColor,
      constraints: constraints,
    );
  }
  final handle = showDragHandle ?? true;
  final light = Theme.of(context).brightness == Brightness.light;
  return showModalBottomSheet<T>(
    context: context,
    builder: (context) => _onGlass(builder, handle: handle, detents: detents),
    isScrollControlled: isScrollControlled,
    useRootNavigator: useRootNavigator,
    useSafeArea: useSafeArea,
    // The glass is the ground, and has the handle: Material's would be drawn on nothing
    showDragHandle: false,
    sheetAnimationStyle: sheetAnimationStyle,
    backgroundColor: Colors.transparent,
    // Lighter barrier in Light Mode so the frosted glass sheet samples a bright backdrop instead of muddy dark grey
    barrierColor: light ? _lightShade : null,
    elevation: 0,
    constraints: constraints,
  );
}

const _lightShade = Color(0x3D000000);

/// A sheet as a card in the middle of the window, clear of the keyboard. What is in it is told that nothing of the
/// window's edges falls on it; one that draws its own ground (the chat) still sees the keyboard, whose place it fills.
class _Card extends StatelessWidget {
  const _Card({
    required this.maxWidth,
    required this.share,
    required this.glass,
    required this.head,
    required this.child,
  });

  final double maxWidth;
  final double share;
  final bool glass;

  /// Whether to leave the room over the content that a grip has in a sheet.
  final bool head;
  final Widget child;

  static const _margin = 24.0;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final keyboard = glass ? media.viewInsets.bottom : 0.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(_margin, _margin, _margin, _margin + keyboard),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: maxWidth,
            maxWidth: maxWidth,
            maxHeight: media.size.height * share,
          ),
          child: SheetCard(
            child: MediaQuery(
              data: media.copyWith(
                padding: EdgeInsets.zero,
                viewPadding: EdgeInsets.zero,
                viewInsets: glass ? EdgeInsets.zero : null,
              ),
              child: glass
                  ? GlassSheet(
                      handle: false,
                      child: Padding(
                        padding: EdgeInsets.only(top: head ? 20 : 0),
                        child: child,
                      ),
                    )
                  : Material(type: MaterialType.transparency, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

Widget _onGlass(
  WidgetBuilder builder, {
  required bool handle,
  required bool detents,
}) {
  final sheet = GlassSheet(handle: handle, child: Builder(builder: builder));
  return SheetInsets(
    // Built under the trimmed insets, so that what the sheet reads of them is what falls on it
    child: detents ? SheetDetents(child: sheet) : sheet,
  );
}

/// The side insets of the window as they fall on a sheet narrower than it, which stands in the middle: a phone on its
/// side keeps room for its camera at one edge, and a sheet far from that edge must not keep it inside (owner 2026-12-22:
/// the account sheet's content sat off to one side).
class SheetInsets extends StatelessWidget {
  const SheetInsets({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final media = MediaQuery.of(context);
      final edge = math.max(0.0, (media.size.width - box.maxWidth) / 2);
      if (edge == 0 || !box.hasBoundedWidth) return child;
      EdgeInsets fall(EdgeInsets e) => e.copyWith(
        left: math.max(0.0, e.left - edge),
        right: math.max(0.0, e.right - edge),
      );
      return MediaQuery(
        data: media.copyWith(
          padding: fall(media.padding),
          viewPadding: fall(media.viewPadding),
        ),
        child: child,
      );
    },
  );
}

/// The glass of a sheet: a piece of glass with a gap round it and, if [handle], the grip at its top.
class GlassSheet extends StatelessWidget {
  const GlassSheet({super.key, required this.child, this.handle = true});

  final Widget child;
  final bool handle;

  static const _gap = 8.0;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final light = p.brightness == Brightness.light;
    return Padding(
      padding: const EdgeInsets.fromLTRB(_gap, 0, _gap, _gap),
      child: GlassShadow(
        borderRadius: BorderRadius.circular(34),
        shadows: [
          if (light)
            const BoxShadow(
              color: Color(0x22000000),
              blurRadius: 28,
              offset: Offset(0, 8),
            ),
        ],
        child: Glass(
          alone: true,
          live: true,
          tint: light ? Colors.white.withValues(alpha: 0.50) : null,
          borderRadius: BorderRadius.circular(34),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (handle)
                SheetGrip(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 10, bottom: 6),
                    child: Container(
                      width: 36,
                      height: 5,
                      decoration: BoxDecoration(
                        color: p.outline,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ),
              Flexible(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

/// What a popup menu is given as its items, for its ground to be Liquid Glass: one entry that holds them all on a piece
/// of glass ([showGlassMenu]).
class GlassMenuBody<T> extends PopupMenuEntry<T> {
  const GlassMenuBody({super.key, required this.entries, this.maxHeight});

  final List<PopupMenuEntry<T>> entries;
  final double? maxHeight;

  @override
  double get height => entries.fold(0.0, (sum, entry) => sum + entry.height);

  @override
  bool represents(T? value) => entries.any((entry) => entry.represents(value));

  @override
  State<GlassMenuBody<T>> createState() => _GlassMenuBodyState<T>();
}

class _GlassMenuBodyState<T> extends State<GlassMenuBody<T>> {
  @override
  Widget build(BuildContext context) {
    final light = context.palette.brightness == Brightness.light;
    Widget content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: widget.entries,
    );
    if (widget.maxHeight case final maxH?) {
      content = ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: SingleChildScrollView(child: content),
      );
    }
    // iOS 27 context menus sit on translucent glass that absorbs the backdrop colour, with a light lift shadow and no
    // dark outer border (solid when Reduce Transparency or classic mode is active).
    return GlassShadow(
      borderRadius: BorderRadius.circular(24),
      shadows: [
        BoxShadow(
          color: Colors.black.withValues(alpha: light ? 0.08 : 0.24),
          blurRadius: light ? 18 : 22,
          spreadRadius: -2,
          offset: const Offset(0, 4),
        ),
      ],
      // The veil keeps the shape of what is behind (a pink button)
      // from standing as a streak among the lines; what is left of it is its colour
      child: Glass(
        alone: true,
        live: true,
        tint: context.palette.menu.withValues(alpha: light ? 0.6 : 0.5),
        borderRadius: BorderRadius.circular(24),
        child: content,
      ),
    );
  }
}

/// An alert as iOS 27 draws it: a floating piece of Liquid Glass over a dimmed page, with the title, the words and the
/// buttons in a column. In place of [AlertDialog], with the parts of it that the app uses.
class GlassAlertDialog extends StatelessWidget {
  const GlassAlertDialog({
    super.key,
    required this.title,
    this.content,
    this.actions,
    this.actionsOverflowDirection,
  });

  /// An alert that asks [question]: the question itself is its title, what comes after it is under it. [title] is for one
  /// that does not begin with a question.
  factory GlassAlertDialog.asking(
    String question, {
    Key? key,
    String? title,
    required List<Widget> actions,
  }) {
    final (head, rest) = title == null
        ? headOf(question)
        : (title, question);
    return GlassAlertDialog(
      key: key,
      title: Text(head),
      content: rest == null ? null : Text(rest),
      actions: actions,
    );
  }

  /// [question] up to its question mark, and what is said after it.
  static (String, String?) headOf(String question) {
    final end = question.indexOf('?') + 1;
    if (end == 0 || end == question.length) return (question, null);
    return (question.substring(0, end), question.substring(end).trim());
  }

  final Widget title;
  final Widget? content;
  final List<Widget>? actions;
  final VerticalDirection? actionsOverflowDirection;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final light = p.brightness == Brightness.light;
    return Dialog(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 280, maxWidth: 420),
          child: GlassShadow(
            borderRadius: BorderRadius.circular(32),
            // Subtle elevation shadow in Light Mode lifts the glass alert off bright pages, matching iOS 26
            shadows: [
              if (light)
                const BoxShadow(
                  color: Color(0x26000000),
                  blurRadius: 32,
                  offset: Offset(0, 12),
                ),
            ],
            child: Glass(
              alone: true,
              live: true,
              // Higher-density frosted veil in Light Mode keeps dialog text crisp (>10:1 contrast) over bright pages
              tint: light ? Colors.white.withValues(alpha: 0.50) : null,
              borderRadius: BorderRadius.circular(32),
            child: Semantics(
              scopesRoute: true,
              namesRoute: true,
              explicitChildNodes: true,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      24,
                      24,
                      24,
                      content == null ? 8 : 12,
                    ),
                    child: DefaultTextStyle(
                      style: text.titleMedium ?? const TextStyle(),
                      child: title,
                    ),
                  ),
                  if (content != null)
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                        child: DefaultTextStyle(
                          style: text.bodyMedium ?? const TextStyle(),
                          child: content!,
                        ),
                      ),
                    ),
                  if (actions != null && actions!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                      child: _AlertActions(
                        actions: actions!,
                        stackDirection:
                            actionsOverflowDirection ?? VerticalDirection.down,
                      ),
                    ),
                ],
              ),
            ),
          ),
          ),
        ),
      ),
    );
  }
}

/// An alert's action that deletes, signs out or loses something: its words are red ([Palette.destructive]), as iOS
/// marks it.
class DestructiveAction extends StatelessWidget {
  const DestructiveAction({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final base = TextButtonTheme.of(context).style ?? const ButtonStyle();
    return TextButtonTheme(
      data: TextButtonThemeData(
        style: base.copyWith(
          foregroundColor: WidgetStatePropertyAll(context.palette.destructive),
        ),
      ),
      child: child,
    );
  }
}

/// The buttons of an alert as iOS 27 draws them: capsules on a faint grey, side by side and each half the width, or
/// one under the other when a label would not fit in half. Their words keep the accent, red for a [DestructiveAction].
class _AlertActions extends StatelessWidget {
  const _AlertActions({required this.actions, required this.stackDirection});

  final List<Widget> actions;

  /// Which way the capsules run when they are stacked: down keeps the order they are given in, top to bottom.
  final VerticalDirection stackDirection;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return TextButtonTheme(
      data: TextButtonThemeData(
        style: TextButton.styleFrom(
          backgroundColor: p.text.withValues(alpha: 0.08),
          foregroundColor: p.link,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: const StadiumBorder(),
          textStyle: Theme.of(context).textTheme.labelLarge,
        ),
      ),
      child: _CapsuleRow(stackDirection: stackDirection, children: actions),
    );
  }
}

/// Lays [children] out in a row of equal widths when each fits its share at its natural width, otherwise in a column
/// of full-width rows in [stackDirection].
class _CapsuleRow extends MultiChildRenderObjectWidget {
  const _CapsuleRow({required super.children, required this.stackDirection});

  final VerticalDirection stackDirection;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCapsuleRow(stackDirection);

  @override
  void updateRenderObject(BuildContext context, _RenderCapsuleRow renderObject) {
    renderObject.stackDirection = stackDirection;
  }
}

class _CapsuleParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderCapsuleRow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _CapsuleParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _CapsuleParentData> {
  _RenderCapsuleRow(this._stackDirection);

  static const _gap = 8.0;

  VerticalDirection _stackDirection;
  set stackDirection(VerticalDirection value) {
    if (value == _stackDirection) return;
    _stackDirection = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _CapsuleParentData) {
      child.parentData = _CapsuleParentData();
    }
  }

  List<RenderBox> get _children {
    final list = <RenderBox>[];
    var child = firstChild;
    while (child != null) {
      list.add(child);
      child = childAfter(child);
    }
    return list;
  }

  bool _inRow(List<RenderBox> children, double width) {
    if (children.length > 2) return false;
    final share = (width - _gap * (children.length - 1)) / children.length;
    return children.every((c) => c.getMaxIntrinsicWidth(double.infinity) <= share);
  }

  Size _layout(BoxConstraints constraints, {required bool dry}) {
    final children = _children;
    final width = constraints.maxWidth;
    if (children.isEmpty || !width.isFinite) return constraints.smallest;
    Size place(RenderBox child, BoxConstraints c) =>
        dry ? child.getDryLayout(c) : (child..layout(c, parentUsesSize: true)).size;
    if (_inRow(children, width)) {
      final share = (width - _gap * (children.length - 1)) / children.length;
      var height = 0.0;
      for (final (i, child) in children.indexed) {
        final size = place(child, BoxConstraints.tightFor(width: share));
        height = math.max(height, size.height);
        if (!dry) (child.parentData! as _CapsuleParentData).offset = Offset(i * (share + _gap), 0);
      }
      return constraints.constrain(Size(width, height));
    }
    final ordered = _stackDirection == VerticalDirection.up ? children.reversed : children;
    var y = 0.0;
    for (final child in ordered) {
      final size = place(child, BoxConstraints.tightFor(width: width));
      if (!dry) (child.parentData! as _CapsuleParentData).offset = Offset(0, y);
      y += size.height + _gap;
    }
    return constraints.constrain(Size(width, y - _gap));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => _layout(constraints, dry: true);

  @override
  void performLayout() => size = _layout(constraints, dry: false);

  @override
  double computeMinIntrinsicWidth(double height) =>
      _children.fold(0.0, (w, c) => math.max(w, c.getMinIntrinsicWidth(height)));

  @override
  double computeMaxIntrinsicWidth(double height) {
    final children = _children;
    if (children.isEmpty) return 0;
    final widest = children.fold(0.0, (w, c) => math.max(w, c.getMaxIntrinsicWidth(height)));
    return children.length > 2 ? widest : widest * children.length + _gap * (children.length - 1);
  }

  @override
  double computeMinIntrinsicHeight(double width) => _intrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) => _intrinsicHeight(width);

  double _intrinsicHeight(double width) {
    final children = _children;
    if (children.isEmpty) return 0;
    if (width.isFinite && _inRow(children, width)) {
      final share = (width - _gap * (children.length - 1)) / children.length;
      return children.fold(0.0, (h, c) => math.max(h, c.getMaxIntrinsicHeight(share)));
    }
    return children.fold(0.0, (h, c) => h + c.getMaxIntrinsicHeight(width)) + _gap * (children.length - 1);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);
}
