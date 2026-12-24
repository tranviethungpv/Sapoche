import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'liquid/glass_surfaces.dart';

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/app_log.dart';
import '../../data/models.dart';
import '../../strings.dart';
import '../../theme/theme.dart';
import '../home_shell.dart';
import 'artwork.dart';
import 'focus_nav.dart';
import 'motion.dart';
import 'sheet_tile.dart';

/// One line of a menu: an icon, the words, an optional [subtitle] (e.g. album name under "Go to album"), and what it
/// does. [apart] starts a new visual group with a hairline divider above it. [short] puts the action in the compact
/// top row of icon+label quick buttons (Apple Music iOS 27: Download, Like, Share) when at least two quick actions exist.
class MenuLine {
  const MenuLine(
    this.value,
    this.icon,
    this.label, {
    this.enabled = true,
    this.apart = false,
    this.short,
    this.subtitle,
  });

  final String value;
  final IconData icon;
  final String label;
  final bool enabled;
  final bool apart;
  final String? short;
  final String? subtitle;
}

/// What a line of a popup menu says: its icon, the words, and an optional quiet subtitle below.
class MenuLabel extends StatelessWidget {
  const MenuLabel(
    this.icon,
    this.label, {
    super.key,
    this.enabled = true,
    this.subtitle,
  });

  final IconData icon;
  final String label;
  final bool enabled;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final sub = subtitle;
    final hasSub = sub != null && sub.isNotEmpty;
    return Row(
      children: [
        Icon(icon, size: 20, color: enabled ? p.textSecondary : p.textTertiary),
        const SizedBox(width: 12),
        Expanded(
          child: hasSub
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.bodySmall?.copyWith(color: p.textSecondary),
                    ),
                  ],
                )
              : Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }
}

/// The lines of [lines] that are done most ([MenuLine.short]), for the compact row of quick buttons at the top of a
/// menu: none if there is only one, as a row of one looks lost.
List<MenuLine> quickLines(List<MenuLine> lines) {
  final quick = [
    for (final line in lines)
      if (line.short != null) line,
  ];
  return quick.length < 2 ? const [] : quick;
}

/// A hairline divider between groups inside an anchored glass menu.
class _MenuRule extends PopupMenuEntry<String> {
  const _MenuRule();

  static const heightOf = 9.0;

  @override
  double get height => heightOf;

  @override
  bool represents(String? value) => false;

  @override
  State<_MenuRule> createState() => _MenuRuleState();
}

class _MenuRuleState extends State<_MenuRule> {
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: const Divider(height: 1),
  );
}

/// The popup items of [lines], each with its icon and group dividers, matching Apple Music iOS 27: compact quick row
/// at the top (no song header — the menu anchors directly beside the track or button), then grouped actions below.
List<PopupMenuEntry<String>> popupLines(List<MenuLine> lines) {
  final quick = quickLines(lines);
  final regular = [
    for (final line in lines)
      if (!quick.contains(line)) line,
  ];
  final entries = <PopupMenuEntry<String>>[
    if (quick.isNotEmpty) _QuickRow(quick),
  ];
  for (var i = 0; i < regular.length; i++) {
    final line = regular[i];
    if (i > 0 && line.apart) {
      entries.add(const _MenuRule());
    }
    entries.add(
      PopupMenuItem<String>(
        key: ValueKey('menu-${line.value}'),
        value: line.value,
        enabled: line.enabled,
        child: MenuLabel(
          line.icon,
          line.label,
          enabled: line.enabled,
          subtitle: line.subtitle,
        ),
      ),
    );
  }
  return entries;
}

/// The compact top row of quick actions in an anchored glass menu (Apple Music iOS 27: 3 borderless icon+label buttons
/// separated from the list below by a hairline rule).
class _QuickRow extends PopupMenuEntry<String> {
  const _QuickRow(this.lines);

  final List<MenuLine> lines;

  static const width = 276.0;
  static const _padding = EdgeInsets.fromLTRB(10, 8, 10, 6);
  static const _gap = 4.0;

  /// What the menu adds to its height for the quick row and its bottom rule.
  static const heightOf = 60.0 + 14 + 1;

  @override
  double get height => heightOf;

  @override
  bool represents(String? value) => false;

  @override
  State<_QuickRow> createState() => _QuickRowState();
}

class _QuickRowState extends State<_QuickRow> {
  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: _QuickRow.width,
          child: Padding(
            padding: _QuickRow._padding,
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, line) in widget.lines.indexed) ...[
                    if (i > 0) const SizedBox(width: _QuickRow._gap),
                    Expanded(
                      child: _QuickButton(
                        key: ValueKey('menu-${line.value}'),
                        line: line,
                        compact: true,
                        onTap: () => Navigator.of(context).pop(line.value),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }
}

/// Estimates the height of a popup menu for [lines] at the current [textScale], accounting for the quick row,
/// two-line subtitles, and group rules, to decide scrolling bounds and whether a lifted row fits beside it.
double _estimatedMenuHeight(
  List<MenuLine> lines, {
  required double textScale,
}) {
  final quick = quickLines(lines);
  final regular = [
    for (final line in lines)
      if (!quick.contains(line)) line,
  ];
  final rowBase = math.max(kMinInteractiveDimension, 48.0 * textScale);
  var h = 16.0;
  if (quick.isNotEmpty) h += math.max(_QuickRow.heightOf, 60.0 * textScale + 18);
  for (var i = 0; i < regular.length; i++) {
    if (i > 0 && regular[i].apart) h += _MenuRule.heightOf;
    final hasSub =
        regular[i].subtitle != null && regular[i].subtitle!.isNotEmpty;
    h += rowBase + (hasSub ? 18.0 * textScale : 0);
  }
  return h;
}

/// The window as a menu over it is laid out in: a page has taken off the room it already keeps from the system's bars.
MediaQueryData _windowOf(BuildContext context) =>
    MediaQuery.of(Navigator.of(context, rootNavigator: true).context);

/// Where a popup menu opens from [button] or [anchorPoint]: below the anchor by default, flipping above it
/// when that would cross the bottom bars or viewport foot, and clamping within the safe area. [anchorRow] is the lifted row
/// under the finger, which the menu keeps clear of.
///
/// The place is taken as the menu opens: it closes when the window changes ([showGlassMenu]), and the button may be made
/// over by then.
MenuPlace popupAbovePlayer(
  BuildContext button, {
  Offset? anchorPoint,
  Rect? anchorRow,
}) {
  final Rect at;
  if (anchorPoint == null) {
    final box = button.findRenderObject()! as RenderBox;
    at = box.localToGlobal(Offset.zero) & box.size;
  } else {
    at = Rect.fromLTRB(
      anchorPoint.dx,
      anchorRow?.top ?? anchorPoint.dy,
      anchorPoint.dx + 1,
      anchorRow?.bottom ?? anchorPoint.dy + 1,
    );
  }
  final padding = _windowOf(button).viewPadding;
  final topSafe = math.max(8.0, padding.top + 8);
  final footSafe = math.max(8.0, padding.bottom + 8);
  // Clear of the bars as they are at the top of a page (the mini player open above the tabs), the most they cover
  final bars = HomeShell.openBottomInsetOf(button);
  return (window, menu) {
    final floor = window.height - bars;
    // Prefer below the anchor (right under the "…" button or finger), flipping above if it would cross the player/bars
    var top = at.bottom;
    var lift = 0.0;
    if (top + menu.height > floor) {
      final above = math.min(at.top, floor) - menu.height;
      if (above >= topSafe) {
        top = above;
      } else {
        // Keep the menu clear of the bottom bar / player bar whenever it fits above [floor], and the lifted row over it
        top = math.max(
          topSafe,
          math.min(floor - menu.height, window.height - footSafe),
        );
        if (anchorRow != null) lift = at.bottom - top;
      }
    }
    return (
      RelativeRect.fromRect(
        Rect.fromLTWH(at.left, top, at.width, 0),
        Offset.zero & window,
      ),
      lift,
    );
  };
}

/// A popup menu of [lines] from [button] (or [anchorPoint]), on Liquid Glass and with the page not dimmed, closing when the
/// window changes size ([showGlassMenu]). With a [preview] it stands beside the lifted row. When [maxHeight] is set, the
/// glass body caps its height and scrolls inside.
Future<String?> showPopup(
  BuildContext button, {
  required List<MenuLine> lines,
  Offset? anchorPoint,
  double? maxHeight,
  MenuPreview? preview,
}) {
  final quick = quickLines(lines);
  final box = button.findRenderObject() as RenderBox?;
  final origin = anchorPoint != null
      ? Rect.fromCenter(center: anchorPoint, width: 1, height: 1)
      : box!.localToGlobal(Offset.zero) & box.size;
  // Beside the lifted row, not over it: under it or above it from where the finger is
  final beside = preview == null ? null : MenuPreview.placeOf(preview.row);
  return showGlassMenu<String>(
    button,
    entries: popupLines(lines),
    origin: origin,
    constraints: BoxConstraints(
      minWidth: quick.isEmpty ? 220 : _QuickRow.width,
      maxWidth: quick.isEmpty ? 280 : _QuickRow.width,
      maxHeight: maxHeight != null ? maxHeight + 16 : double.infinity,
    ),
    maxHeight: maxHeight,
    preview: preview,
    place: popupAbovePlayer(
      button,
      anchorPoint: anchorPoint,
      anchorRow: beside,
    ),
  );
}

/// [preview] where a menu of [height] and the lifted row have room in the window together; else null, with a line in the
/// diary.
MenuPreview? _besideMenu(BuildContext context, MenuPreview preview, double height) {
  final media = _windowOf(context);
  final top = math.max(8.0, media.viewPadding.top + 8);
  final bottom = media.size.height - HomeShell.openBottomInsetOf(context);
  if (MenuPreview.placeOf(preview.row).height + height <= bottom - top) {
    return preview;
  }
  MenuPreview.skipped('no-room');
  preview.image.dispose();
  return null;
}

/// Shows an anchored iOS 27 Liquid Glass menu near [context] (or [anchorPoint]), with the row a finger rested on lifted
/// beside it ([preview]). When taller than the viewport (e.g.
/// phone landscape), caps height and scrolls inside the anchored popup. Falls back to a bottom [ActionSheet] (with
/// [sheetHead]) and logs one warning (`[ui] song menu fell back to sheet: reason=<tv|no-anchor|too-tall>`) when D-pad
/// TV mode is active, no anchor can be resolved, or the viewport cannot even fit the quick row plus 3 rows.
Future<String?> showAnchoredMenu(
  BuildContext context, {
  required List<MenuLine> lines,
  Widget? sheetHead,
  Offset? anchorPoint,
  MenuPreview? Function()? preview,
}) {
  Future<String?> fallback(String reason) {
    AppLog.w('ui', 'song menu fell back to sheet: reason=$reason');
    focusFirstOfNewRoute();
    return showGlassSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      sheetAnimationStyle: Motion.sheet(context),
      builder: (sheet) => ActionSheet(
        head: sheetHead,
        lines: lines,
        onSelected: (value) => Navigator.of(sheet).pop(value),
      ),
    );
  }

  if (HomeShell.isTv(context)) return fallback('tv');

  final render = context.findRenderObject();
  final hasBox = render is RenderBox && render.attached && render.hasSize;
  if (anchorPoint == null && !hasBox) return fallback('no-anchor');

  final media = _windowOf(context);
  final textScale = media.textScaler.scale(16) / 16;
  final estHeight = _estimatedMenuHeight(lines, textScale: textScale);
  final availHeight =
      media.size.height - media.viewPadding.top - media.viewPadding.bottom - 24;
  final quick = quickLines(lines);
  final regularCount = lines.length - quick.length;
  final rowBase = math.max(kMinInteractiveDimension, 48.0 * textScale);
  final quickHeight = quick.isEmpty
      ? 0.0
      : math.max(_QuickRow.heightOf, 60.0 * textScale + 18);
  final minNeeded = 16.0 + quickHeight + math.min(regularCount, 3) * rowBase;
  if (availHeight < minNeeded) return fallback('too-tall');

  final height = math.min(estHeight, availHeight);
  final lifted = anchorPoint == null ? null : preview?.call();
  final maxBodyHeight = estHeight > availHeight
      ? math.max(0.0, availHeight - 16)
      : null;
  return showPopup(
    context,
    lines: lines,
    anchorPoint: anchorPoint,
    maxHeight: maxBodyHeight,
    preview: lifted == null || !context.mounted
        ? null
        : _besideMenu(context, lifted, height),
  );
}

/// Lines in a menu of their own, for a row whose "…" is not drawn: anchored glass menu on phones/desktop, falling back
/// to a bottom sheet on TV or when too tall. What was chosen comes back, or null.
Future<String?> showLinesMenu(
  BuildContext context,
  List<MenuLine> lines, {
  Offset? anchorPoint,
}) => showAnchoredMenu(context, lines: lines, anchorPoint: anchorPoint);

/// The "…" of a song: opens an Apple Music iOS 27 anchored Liquid Glass menu beside the button (or at the finger when
/// long-pressed on the row via [menuKey]), falling back to a bottom sheet with the song header on TV or when too tall.
class SongMenuButton extends StatefulWidget {
  const SongMenuButton({
    super.key,
    required this.track,
    required this.lines,
    required this.onSelected,
    this.menuKey,
    this.iconSize,
  });

  final Track track;

  /// Made when the menu is opened, not when the button is drawn: what a song can be offered (download, like) changes
  /// under a button that nobody redraws.
  final List<MenuLine> Function() lines;
  final void Function(String value) onSelected;
  final SongMenuHandle? menuKey;

  /// Of the dots; 24 when null.
  final double? iconSize;

  @override
  State<SongMenuButton> createState() => _SongMenuButtonState();
}

/// What a row holds to open the menu of its "…" from a long-press, right click, or remote Menu key.
class SongMenuHandle {
  Future<void> Function([Offset? anchorPoint, MenuPreview? Function()? preview])? open;
}

class _SongMenuButtonState extends State<SongMenuButton> {
  @override
  void initState() {
    super.initState();
    widget.menuKey?.open = _open;
  }

  @override
  void didUpdateWidget(SongMenuButton old) {
    super.didUpdateWidget(old);
    if (old.menuKey != widget.menuKey) {
      if (identical(old.menuKey?.open, _open)) old.menuKey?.open = null;
      widget.menuKey?.open = _open;
    }
  }

  @override
  void dispose() {
    if (identical(widget.menuKey?.open, _open)) widget.menuKey?.open = null;
    super.dispose();
  }

  Future<void> _open([
    Offset? anchorPoint,
    MenuPreview? Function()? preview,
  ]) async {
    final made = widget.lines();
    if (made.isEmpty) return;
    final value = await showAnchoredMenu(
      context,
      lines: made,
      anchorPoint: anchorPoint,
      preview: preview,
      sheetHead: SheetHead(
        leading: Artwork(url: widget.track.thumb, size: 48, radius: 10),
        title: widget.track.title,
        subtitle: widget.track.artist,
      ),
    );
    if (value != null && mounted) widget.onSelected(value);
  }

  @override
  Widget build(BuildContext context) => IconButton(
    icon: Icon(
      CupertinoIcons.ellipsis,
      size: widget.iconSize,
      color: context.palette.textSecondary,
    ),
    tooltip: MaterialLocalizations.of(context).showMenuTooltip,
    onPressed: _open,
  );
}

/// The head of a sheet of actions: what they are about, as a cover, a name and a line under it.
class SheetHead extends StatelessWidget {
  const SheetHead({super.key, required this.leading, required this.title, this.subtitle});

  final Widget leading;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          leading,
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.titleMedium,
                ),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.bodySmall?.copyWith(color: p.textSecondary),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The sheet of a phone's menu: a [head] on what it is about, then a line for each thing to do, in the make of the rows of
/// the room's settings (`SheetTile`) so that the sheets of the app read as one.
class ActionSheet extends StatelessWidget {
  const ActionSheet({super.key, this.head, required this.lines, required this.onSelected});

  final Widget? head;
  final List<MenuLine> lines;
  final void Function(String value) onSelected;

  @override
  Widget build(BuildContext context) {
    Widget row(MenuLine line) => SheetTile(
      key: ValueKey('menu-${line.value}'),
      icon: line.icon,
      title: line.label,
      help: line.subtitle,
      enabled: line.enabled,
      onTap: () => onSelected(line.value),
    );
    // Two or more things done most become a row of compact quick buttons; one alone stays a line
    final quick = quickLines(lines);
    final regular = [
      for (final line in lines)
        if (!quick.contains(line)) line,
    ];
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ?head,
            if (quick.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 8),
                // As tall as the tallest, when one label takes two lines
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, line) in quick.indexed) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(
                          child: _QuickButton(
                            key: ValueKey('menu-${line.value}'),
                            line: line,
                            onTap: () => onSelected(line.value),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            for (final (i, line) in regular.indexed) ...[
              if (i > 0 && line.apart)
                const Divider(height: 17),
              row(line),
            ],
          ],
        ),
      ),
    );
  }
}

/// A big button at the top of a sheet: the icon over a word or two, for what is done most.
class _QuickButton extends StatelessWidget {
  const _QuickButton({
    super.key,
    required this.line,
    required this.onTap,
    this.compact = false,
  });

  final MenuLine line;
  final VoidCallback onTap;

  /// In a popup, where four buttons share 280 dp: smaller words and less room round them, so that "Download" is not
  /// broken in two, and the icons start at the same height whatever the words take.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = line.enabled ? p.text : p.textTertiary;
    return Semantics(
      button: true,
      label: line.label,
      excludeSemantics: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Material(
          // Apple Music iOS 27 quick buttons sit bare on the glass menu (no filled box behind them)
          color: compact ? Colors.transparent : p.text.withValues(alpha: 0.07),
          child: InkWell(
            onTap: line.enabled ? onTap : null,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: compact ? 58 : 72),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 4 : 4,
                  vertical: compact ? 8 : 10,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      line.icon,
                      size: compact ? 22 : 24,
                      color: compact
                          ? (line.enabled ? p.text : p.textTertiary)
                          : (line.enabled ? p.primary : p.textTertiary),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      line.short!,
                      semanticsLabel: line.label,
                      textAlign: TextAlign.center,
                      maxLines: compact ? 1 : 2,
                      overflow: TextOverflow.ellipsis,
                      style:
                          (compact
                                  ? Theme.of(context).textTheme.labelSmall
                                  : Theme.of(context).textTheme.labelMedium)
                              ?.copyWith(color: color),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The "…" of a page (an album, a playlist) or of a row of a list: on a phone it opens a sheet from the bottom, with
/// [head] at its top, like the "…" of a song; where there is room it is the small menu, which keeps clear of the player
/// bar. [icon] takes the place of the three dots (a spinner while the page is working).
class MoreMenuButton extends StatelessWidget {
  const MoreMenuButton({
    super.key,
    required this.lines,
    required this.onSelected,
    this.head,
    this.icon,
    this.style,
    this.iconColor,
    this.tooltip,
  });

  final List<MenuLine> lines;
  final void Function(String value) onSelected;
  final Widget? head;
  final Widget? icon;
  final ButtonStyle? style;
  final Color? iconColor;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final dots = icon ?? Icon(CupertinoIcons.ellipsis, color: iconColor);
    final label = tooltip ?? S.showMore;
    return Builder(
      builder: (button) => IconButton(
        icon: dots,
        tooltip: label,
        style: style,
        onPressed: () async {
          final value = await showAnchoredMenu(
            button,
            lines: lines,
            sheetHead: head,
          );
          if (value != null && button.mounted) onSelected(value);
        },
      ),
    );
  }
}
