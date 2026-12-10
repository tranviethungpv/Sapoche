import 'package:flutter/material.dart';

import '../../../data/glass_config.dart';
import '../../../theme/theme.dart';
import '../glass.dart';

/// A snack bar as iOS 27 draws a toast: a floating pill of glass, in place of [SnackBar]. The glass is the snack bar's
/// whole face, so the action, if there is one, sits on it with the words. Everything else is as a [SnackBar] is: the
/// theme's insets (`ToastLayout`), how long it stays, the swipe that sends it away.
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
         shape: GlassConfig.classic ? null : const StadiumBorder(),
       );
}

class _Toast extends StatelessWidget {
  const _Toast({required this.content, required this.action});

  final Widget content;
  final SnackBarAction? action;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final light = p.brightness == Brightness.light;
    final radius = BorderRadius.circular(22);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: light
            ? const [
                BoxShadow(
                  color: Color(0x22000000),
                  blurRadius: 20,
                  offset: Offset(0, 6),
                ),
              ]
            : null,
      ),
      child: Glass(
        alone: true,
        live: true,
        tint: light ? Colors.white.withValues(alpha: 0.50) : null,
        borderRadius: radius,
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
