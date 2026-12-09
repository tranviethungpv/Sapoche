import 'package:flutter/material.dart';

import '../glass.dart';

/// A text field on glass: the [child] [TextField] draws no fill of its own, the glass is its ground.
class GlassField extends StatelessWidget {
  const GlassField({super.key, required this.child, this.radius = 14});

  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) => Glass(alone: true, borderRadius: BorderRadius.circular(radius), child: child);
}
