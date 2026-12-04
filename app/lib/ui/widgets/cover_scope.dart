import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// Covers that are already pixels, by the address they are of.
abstract interface class CoverSource {
  /// The cover of [url], or null when there is none.
  ui.Image? operator [](String url);
}

/// Tells the covers under it to be drawn from [covers] and from nowhere else, so that a picture made of them is the same
/// whatever the network does while it is made.
class CoverScope extends InheritedWidget {
  const CoverScope({super.key, required this.covers, required super.child});

  final CoverSource covers;

  static CoverSource? maybeOf(BuildContext context) => context.getInheritedWidgetOfExactType<CoverScope>()?.covers;

  @override
  bool updateShouldNotify(CoverScope oldWidget) => covers != oldWidget.covers;
}
