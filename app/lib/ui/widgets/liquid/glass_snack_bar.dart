import 'package:flutter/material.dart';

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
         content: _Toast(content: content, action: action),
         behavior: SnackBarBehavior.floating,
         backgroundColor: Colors.transparent,
         elevation: 0,
         padding: EdgeInsets.zero,
         shape: const StadiumBorder(),
       );
}

class _Toast extends StatelessWidget {
  const _Toast({required this.content, required this.action});

  final Widget content;
  final SnackBarAction? action;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Glass(
      alone: true,
      borderRadius: BorderRadius.circular(26),
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 12, action == null ? 20 : 8, 12),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: p.text),
          child: Row(
            children: [
              Expanded(child: content),
              ?action,
            ],
          ),
        ),
      ),
    );
  }
}
