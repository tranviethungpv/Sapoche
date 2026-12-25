import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../theme/theme.dart';

/// The grip at the end of a row of the queue, as Apple Music has it: dragging it moves the song at once (a long press on
/// the row still moves it too). A screen reader and a remote move songs by the row's menu, so the grip is not read.
class QueueHandle extends StatelessWidget {
  const QueueHandle({super.key, required this.index});

  /// The row's place in the reorderable list.
  final int index;

  /// A row while it is dragged: barely larger, and no card under it.
  static Widget lifted(Widget child, int index, Animation<double> animation) =>
      Material(
        color: Colors.transparent,
        elevation: 0,
        child: ScaleTransition(
          scale: Tween(begin: 1.0, end: 1.02).animate(animation),
          child: child,
        ),
      );

  @override
  Widget build(BuildContext context) => ReorderableDragStartListener(
    index: index,
    child: ExcludeSemantics(
      // The whole place takes the touch, not only the lines: beside them it went to the row
      child: ColoredBox(
        color: Colors.transparent,
        child: SizedBox(
          width: 40,
          height: 48,
          child: Icon(
            CupertinoIcons.line_horizontal_3,
            size: 22,
            color: context.palette.textTertiary,
          ),
        ),
      ),
    ),
  );
}
