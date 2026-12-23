import 'package:flutter/material.dart';

import '../../theme/theme.dart';

/// The ground of the pages that are not about one album or artist (home, search, library, settings): plain white or
/// black, as in Apple Music. A page pushed over another brings its own, so that the one below does not show through.
class AmbientBackdrop extends StatelessWidget {
  const AmbientBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.palette.base,
    child: SizedBox.expand(child: child),
  );
}
