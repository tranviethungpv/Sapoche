import 'package:flutter/material.dart';

import '../../../data/glass_config.dart';
import '../../../theme/theme.dart';
import '../focus_nav.dart';
import '../glass.dart';

/// A chip as iOS 27 draws it: a pill of Liquid Glass; the one that is chosen has the accent colour over its glass. In
/// place of [ChoiceChip], [FilterChip] and the chips of the pages that were made by hand.
///
/// It is as high as [height] and answers a touch in the 48 dp round it. Reached with the arrow keys and pressed with OK.
class GlassChip extends StatelessWidget {
  const GlassChip({
    super.key,
    required this.label,
    this.selected = false,
    this.onSelected,
    this.avatar,
    this.height = 36,
    this.textStyle,
  });

  /// What the chip says: a [Text], which is given the colour of its state.
  final Widget label;
  final bool selected;

  /// Called with the state the chip would have; null for a chip that cannot be touched.
  final ValueChanged<bool>? onSelected;
  final Widget? avatar;
  final double height;
  final TextStyle? textStyle;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: GlassConfig.liquid,
    builder: (context, liquid, _) => liquid ? _glassBuild(context) : _classicBuild(context),
  );

  /// The chip of 1.70, which the classic look keeps.
  Widget _classicBuild(BuildContext context) => FilterChip(
    avatar: avatar,
    label: label,
    labelStyle: textStyle,
    selected: selected,
    showCheckmark: false,
    onSelected: onSelected,
    materialTapTargetSize: MaterialTapTargetSize.padded,
  );

  Widget _glassBuild(BuildContext context) {
    final p = context.palette;
    final enabled = onSelected != null;
    final color = (selected ? p.onPrimary : p.text).withValues(alpha: enabled ? 1 : 0.5);
    void tap() => onSelected?.call(!selected);
    // MergeSemantics: the words of the chip are its name for a screen reader (the node has no label of its own)
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        enabled: enabled,
        onTap: enabled ? tap : null,
        child: FocusTap(
          onTap: enabled ? tap : null,
          semantic: false,
          behavior: HitTestBehavior.opaque,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Center(
              widthFactor: 1,
              child: Glass(
                alone: true,
                tint: selected ? p.primary : null,
                borderRadius: BorderRadius.circular(height / 2),
                child: SizedBox(
                  height: height,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(avatar == null ? 14 : 8, 0, 14, 0),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (avatar != null) ...[
                          IconTheme.merge(data: IconThemeData(color: color, size: 18), child: avatar!),
                          const SizedBox(width: 6),
                        ],
                        Flexible(
                          child: DefaultTextStyle.merge(
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: (textStyle ?? Theme.of(context).textTheme.labelLarge ?? const TextStyle()).copyWith(color: color),
                            child: label,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
