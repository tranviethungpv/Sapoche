import 'package:flutter/cupertino.dart';

import '../../theme/theme.dart';

/// What turns while something loads, drawn as iOS draws it (the ticks of [CupertinoActivityIndicator]) in the accent,
/// or in [color]. In a box smaller than itself (a button, a row's mark) it shrinks to fit it.
/// A loader with a known share done stays a ring ([CircularProgressIndicator] with a value), as iOS draws a download.
class Spinner extends StatelessWidget {
  const Spinner({super.key, this.color});

  final Color? color;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: CupertinoActivityIndicator(
      color: color ?? context.palette.primary,
      radius: 12,
    ),
  );
}
