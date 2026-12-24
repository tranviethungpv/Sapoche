import 'package:flutter/material.dart';

import '../../../data/glass_config.dart';
import '../../../theme/theme.dart';
import '../glass.dart';
import '../motion.dart';
import 'glass_routes.dart';

/// A snack bar as iOS 27 draws a toast: a floating pill of glass, in place of [SnackBar]. The glass is the snack bar's
/// whole face, so the action, if there is one, sits on it with the words. Everything else is as a [SnackBar] is: the
/// theme's insets (`ToastLayout`), how long it stays, the swipe that sends it away. It comes and goes by its glass
/// ([GlassFadeTransition]) and not in the fade of a [SnackBar], which would show the glass only once it was over.
class GlassSnackBar extends SnackBar {
  GlassSnackBar({
    super.key,
    required Widget content,
    SnackBarAction? action,
    super.duration,
    super.animation,
  }) : super(
         // Classic: the snack bar of 1.70, in the theme's colours (a plain bar with its action on it)
         content: GlassConfig.classic
             ? Builder(
                 builder: (context) => DefaultTextStyle.merge(
                   style: TextStyle(color: context.palette.onSnack),
                   child: content,
                 ),
               )
             : _Toast(content: content, action: action),
         action: GlassConfig.classic ? action : null,
         behavior: SnackBarBehavior.floating,
         backgroundColor: GlassConfig.classic ? null : Colors.transparent,
         elevation: GlassConfig.classic ? null : 0,
         padding: GlassConfig.classic ? null : EdgeInsets.zero,
         // The snack bar cuts what it holds by its shape: a capsule cut the corners off a toast of three lines, and any
         // shape cuts the shadow
         shape: GlassConfig.classic ? null : _shape,
         clipBehavior: GlassConfig.classic ? Clip.hardEdge : Clip.none,
       );

  static final _shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(_Toast.radius),
  );

  /// What the messenger shows: this snack bar with the animation it runs.
  @override
  SnackBar withAnimation(Animation<double> newAnimation, {Key? fallbackKey}) {
    if (content is! _Toast) return super.withAnimation(newAnimation, fallbackKey: fallbackKey);
    return SnackBar(
      key: key ?? fallbackKey,
      content: _Arriving(animation: newAnimation, child: content),
      backgroundColor: backgroundColor,
      elevation: elevation,
      padding: padding,
      shape: shape,
      clipBehavior: clipBehavior,
      behavior: behavior,
      duration: duration,
      persist: persist,
      // To the snack bar it is all there from the start
      animation: Standing(newAnimation),
    );
  }
}

/// A toast on its way: it rises a little into its place as its glass fades in, and only fades as it goes.
class _Arriving extends StatelessWidget {
  const _Arriving({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  static const _rise = 12.0;

  @override
  Widget build(BuildContext context) => GlassFadeTransition(
    opacity: animation.drive(CurveTween(curve: Curves.easeOut)),
    child: AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) => Transform.translate(
        offset: animation.status == AnimationStatus.reverse || Motion.reduced(context)
            ? Offset.zero
            : Offset(0, _rise * (1 - Motion.curve.transform(animation.value))),
        child: child,
      ),
    ),
  );
}

class _Toast extends StatelessWidget {
  const _Toast({required this.content, required this.action});

  final Widget content;
  final SnackBarAction? action;

  static const radius = 22.0;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final light = p.brightness == Brightness.light;
    final corners = BorderRadius.circular(radius);
    return GlassShadow(
      borderRadius: corners,
      shadows: [
        if (light)
          const BoxShadow(
            color: Color(0x22000000),
            blurRadius: 20,
            offset: Offset(0, 6),
          ),
      ],
      child: Glass(
        alone: true,
        live: true,
        tint: light ? Colors.white.withValues(alpha: 0.50) : null,
        borderRadius: corners,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            18,
            action == null ? 8 : 4,
            action == null ? 18 : 6,
            action == null ? 8 : 4,
          ),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: p.text, fontSize: 13.5, height: 1.3),
            child: TextButtonTheme(
              data: TextButtonThemeData(
                style: TextButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  visualDensity: VisualDensity.compact,
                ),
              ),
              child: Row(
                children: [
                  Expanded(child: content),
                  ?action,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
