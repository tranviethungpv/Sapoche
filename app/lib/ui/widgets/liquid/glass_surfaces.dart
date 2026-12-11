import 'package:flutter/material.dart';

import '../../../theme/theme.dart';
import '../glass.dart';

/// A bottom sheet whose ground is Liquid Glass, as the sheets of iOS 27 float over the page with a gap round them:
/// in place of [showModalBottomSheet], with the parts of it that the app uses. A sheet that is given a
/// [backgroundColor] of its own (one that draws its ground itself) is left as Material draws it.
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
}) {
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
    builder: (context) => GlassSheet(handle: handle, child: builder(context)),
    isScrollControlled: isScrollControlled,
    useRootNavigator: useRootNavigator,
    useSafeArea: useSafeArea,
    // The glass is the ground, and has the handle: Material's would be drawn on nothing
    showDragHandle: false,
    sheetAnimationStyle: sheetAnimationStyle,
    backgroundColor: Colors.transparent,
    // Lighter barrier in Light Mode so the frosted glass sheet samples a bright backdrop instead of muddy dark grey
    barrierColor: light ? Colors.black.withValues(alpha: 0.24) : null,
    elevation: 0,
    constraints: constraints,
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
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(34),
          boxShadow: light
              ? const [
                  BoxShadow(
                    color: Color(0x22000000),
                    blurRadius: 28,
                    offset: Offset(0, 8),
                  ),
                ]
              : null,
        ),
        child: Glass(
          alone: true,
          live: true,
          tint: light ? Colors.white.withValues(alpha: 0.50) : null,
          borderRadius: BorderRadius.circular(34),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (handle)
                Padding(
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
              Flexible(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

/// What a popup menu is given as its items, for its ground to be Liquid Glass: one entry that holds them all on a piece
/// of glass. The menu itself is then made with a clear [color] and no elevation ([glassMenu] says both).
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
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: light ? 0.08 : 0.24),
            blurRadius: light ? 18 : 22,
            spreadRadius: -2,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      // Flat while the menu grows in, real glass once it stands: refracting the page on every frame of the opening cost
      // 2–5 ms of raster p95 against the old sheet on SH-51G
      child: Glass(
        alone: true,
        live: true,
        deferTransition: true,
        borderRadius: BorderRadius.circular(24),
        child: content,
      ),
    );
  }
}

/// [entries] on glass, for `showMenu` and `PopupMenuButton` (with `color: Colors.transparent` and `elevation: 0`).
List<PopupMenuEntry<T>> glassMenu<T>(
  List<PopupMenuEntry<T>> entries, {
  double? maxHeight,
}) => [GlassMenuBody<T>(entries: entries, maxHeight: maxHeight)];

/// An alert as iOS 27 draws it: a floating piece of Liquid Glass over a dimmed page, with the title, the words and the
/// buttons in a column. In place of [AlertDialog], with the parts of it that the app uses.
class GlassAlertDialog extends StatelessWidget {
  const GlassAlertDialog({
    super.key,
    this.title,
    this.content,
    this.actions,
    this.actionsOverflowDirection,
  });

  final Widget? title;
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
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(32),
              // Subtle elevation shadow in Light Mode lifts the glass alert off bright pages, matching iOS 26
              boxShadow: light
                  ? const [
                      BoxShadow(
                        color: Color(0x26000000),
                        blurRadius: 32,
                        offset: Offset(0, 12),
                      ),
                    ]
                  : null,
            ),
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
                  if (title != null)
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        24,
                        24,
                        24,
                        content == null ? 8 : 12,
                      ),
                      child: DefaultTextStyle(
                        style: text.titleLarge ?? const TextStyle(),
                        child: title!,
                      ),
                    ),
                  if (content != null)
                    Flexible(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(
                          24,
                          title == null ? 24 : 0,
                          24,
                          8,
                        ),
                        child: DefaultTextStyle(
                          style: (text.bodyMedium ?? const TextStyle())
                              .copyWith(color: p.textSecondary),
                          child: content!,
                        ),
                      ),
                    ),
                  if (actions != null && actions!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      child: OverflowBar(
                        alignment: MainAxisAlignment.end,
                        spacing: 8,
                        overflowSpacing: 4,
                        overflowDirection:
                            actionsOverflowDirection ?? VerticalDirection.down,
                        children: actions!,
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
