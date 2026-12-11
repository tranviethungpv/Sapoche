import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'liquid/glass_switch.dart';

import 'package:flutter/material.dart';

import '../../theme/theme.dart';

/// One row of a sheet (the room's settings, the menu of a song), the same make for each: an icon, what it is, a line on what it does, and at the end
/// its switch, a chevron, or a [trailing] widget of its own. With [onChanged] the whole row is the switch.
class SheetTile extends StatelessWidget {
  const SheetTile({
    super.key,
    required this.icon,
    required this.title,
    this.help,
    this.value,
    this.onChanged,
    this.onTap,
    this.chevron = false,
    this.destructive = false,
    this.trailing,
    this.detail,
    this.below,
    this.enabled = true,
    this.tall = false,
  });

  final IconData icon;
  final String title;
  final String? help;

  /// A switch, when there is [onChanged].
  final bool? value;
  final ValueChanged<bool>? onChanged;
  final VoidCallback? onTap;
  final bool chevron;

  /// Leaving: in the colour of a warning.
  final bool destructive;
  final Widget? trailing;

  /// A few words at the end of the line (an hour, a size): text only, so the row stays one to reach by key.
  final String? detail;

  /// Under the line of help, for a link.
  final Widget? below;

  /// Dimmed and not to be touched, for what cannot be done now.
  final bool enabled;

  /// At least 48 dp high, for a menu that is a popup too, where a row has that much to be reached by a finger.
  final bool tall;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final color = destructive
        ? p.error
        : enabled
        ? p.text
        : p.textTertiary;
    final end =
        trailing ??
        (onChanged != null
            ? GlassSwitch(value: value ?? false, onChanged: onChanged)
            : detail != null
            ? Text(
                detail!,
                style: theme.bodyMedium?.copyWith(color: p.textSecondary),
              )
            : chevron
            ? Icon(CupertinoIcons.chevron_right, color: p.textTertiary)
            : null);
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          SizedBox(
            width: 28,
            child: Icon(
              icon,
              size: 24,
              color: destructive
                  ? p.error
                  : enabled
                  ? p.textSecondary
                  : p.textTertiary,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.bodyLarge?.copyWith(color: color)),
                if (help != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    help!,
                    style: theme.bodySmall?.copyWith(color: p.textSecondary),
                  ),
                ],
                ?below,
              ],
            ),
          ),
          if (end != null) ...[const SizedBox(width: 12), end],
        ],
      ),
    );
    // A screen reader reads the switch together with what it is for
    return MergeSemantics(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        // A row with a control of its own in it (a switch, a button, a link) leaves the keys to that control: the row
        // would be nearer to every arrow than it is, and it could never be reached
        canRequestFocus:
            !(onChanged != null || trailing != null || below != null),
        onTap: !enabled
            ? null
            : onChanged != null
            ? () => onChanged!(!(value ?? false))
            : onTap,
        child: tall ? ConstrainedBox(constraints: const BoxConstraints(minHeight: 48), child: Align(alignment: Alignment.centerLeft, child: row)) : row,
      ),
    );
  }
}
