import 'package:flutter/cupertino.dart' show CupertinoIcons;
import '../widgets/glass.dart';
import '../widgets/liquid/glass_snack_bar.dart';

import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RendererBinding;
import 'package:flutter/services.dart';

import '../../data/app_settings.dart' show PlayerStyle;
import '../../data/models.dart';
import '../../data/music_models.dart';
import '../../data/room_controller.dart';
import '../../strings.dart';
import '../../theme/theme.dart';
import '../scope.dart';
import 'look.dart';
import '../sleep_sheet.dart';
import '../widgets/avatars.dart' show adderBadge;
import '../widgets/touch_box.dart';
import '../widgets/focus_nav.dart';
import '../widgets/menu_lines.dart';
import '../widgets/delete_background.dart';
import '../widgets/edge_fade.dart';
import '../widgets/queued_autoplay.dart';
import '../widgets/track_tile.dart';
import 'player_message.dart';
import 'track_section.dart';
import '../widgets/motion.dart';
import '../widgets/spinner.dart';
import '../widgets/queue_handle.dart';
import '../widgets/playlist_picker.dart';
import '../widgets/song_selection.dart';

/// What plays after this song: the queue, which can be put in another order or thinned out, then what would
/// play once it runs out, as Apple Music's Up Next does with its Autoplay.
class UpNextView extends StatelessWidget {
  const UpNextView({
    super.key,
    required this.controller,
    this.column = false,
    this.sheet = false,
  });

  final RoomController controller;

  /// In the column right of the full cover, on the colours of the player rather than in a card: at the top what it is
  /// and where it plays from; the next song says so; on a computer the handles only under the pointer.
  final bool column;

  /// In a sheet that has shuffle, repeat and autoplay at its foot ([QueueFoot]): no pills here. In a room each song has
  /// the picture of who added it.
  final bool sheet;

  /// Height of the button for the songs being picked, and the room under and over it.
  static const _actionHeight = 52.0;
  static const _actionRoom = 12.0;

  @override
  Widget build(BuildContext context) =>
      SelectionHost(list: 'queue', inPlayer: true, builder: _page);

  Widget _page(BuildContext context, SongSelection selection) {
    final selecting = selection.on;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final snapshot = controller.snapshot;
        final upNext = snapshot.upNext;
        final current = snapshot.current;
        final full =
            PlayerLookScope.of(context).style == PlayerStyle.appleMusic;
        // All that is to come, autoplay's songs too: every row with a ring. A song that starts to play stays picked
        selection.offer(
          [...upNext, if (_autoplays(snapshot)) ...snapshot.autoUpNext],
          order: snapshot.queue,
        );
        final pills = !sheet && (!column || full);
        final bar = Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: SelectionBar(selection),
        );
        return Column(
          children: [
            // The full cover has one head at every size: the pills with their icons, under the name where the song is not
            // above it already
            if (column)
              pills
                  ? _columnHead(context, snapshot, selection)
                  : SelectionSwap(
                      on: selecting,
                      keep: true,
                      idleGlass: false,
                      pickingGlass: false,
                      idle: _columnHead(context, snapshot, selection),
                      picking: bar,
                    ),
            if (pills)
              SelectionSwap(
                on: selecting,
                keep: true,
                idleGlass: false,
                pickingGlass: false,
                idle: _pills(snapshot, words: !full),
                picking: bar,
              ),
            // A sheet has nothing at its top that could give way
            if (sheet) Reveal(shown: selecting, axis: Axis.vertical, child: bar),
            // The last row is not cut off where the list ends: it fades out (the page behind is tinted by the cover, so
            // this is a mask, not a veil of the plain background)
            Expanded(
              child: Stack(
                children: [
                  EdgeFade(
                    bottom: 28,
                    child: _list(context, snapshot, upNext, current, selection),
                  ),
                  Positioned(
                    left: 20,
                    right: 20,
                    bottom: _actionRoom,
                    child: SelectionProgress(
                      on: selecting,
                      builder: (context, seen, _) => seen == 0
                          ? const SizedBox.shrink()
                          : IgnorePointer(
                              ignoring: !selecting,
                              child: ExcludeFocus(
                                excluding: !selecting,
                                child: Center(
                                  heightFactor: 1,
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(maxWidth: 340),
                                    child: GlassFade(
                                      visibility: seen,
                                      child: SelectionAction(
                                        selection,
                                        height: _actionHeight,
                                        alone: true,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  /// Whether what is shown under the queue is what autoplay will play, as [_Suggestions] shows it.
  bool _autoplays(RoomSnapshot snapshot) =>
      snapshot.inRoom || controller.autoplay && snapshot.repeat == Repeat.off;

  /// Starts picking songs of the queue, whose rows have no menu to a finger. It keeps its place while they are picked.
  Widget _select(BuildContext context, SongSelection selection) => IgnorePointer(
    ignoring: selection.on,
    child: ExcludeFocus(
      excluding: selection.on,
      child: AnimatedOpacity(
        opacity: selection.on ? 0 : 1,
        duration: Motion.of(context, Motion.short),
        child: TextButton(
          key: const ValueKey('queue-select'),
          style: TextButton.styleFrom(
            minimumSize: const Size(48, 48),
            tapTargetSize: MaterialTapTargetSize.padded,
          ),
          onPressed: selection.start,
          child: Text(S.select),
        ),
      ),
    ),
  );

  /// Shuffle, repeat and autoplay as three pills of one width. With [words] they say what they are where the words fit,
  /// and drop them together where the longest does not; without, they are icons alone (Apple Music iOS 27).
  Widget _pills(RoomSnapshot snapshot, {required bool words}) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
    child: LayoutBuilder(
      builder: (context, box) {
        final autoplay = !snapshot.inRoom || snapshot.roomAutoplay != null;
        final said = words && _pillWordsFit(context, box.maxWidth, autoplay);
        return Row(
          children: [
            Expanded(child: ShuffleButton(controller: controller, words: said)),
            const SizedBox(width: 10),
            Expanded(child: RepeatButton(controller: controller, words: said)),
            if (autoplay) ...[
              const SizedBox(width: 10),
              Expanded(
                child: _AutoplayButton(controller: controller, words: said),
              ),
            ],
          ],
        );
      },
    ),
  );

  /// The head of the [column]: "Up next" and the list it plays from, over the pills.
  Widget _columnHead(
    BuildContext context,
    RoomSnapshot snapshot,
    SongSelection selection,
  ) {
    final theme = Theme.of(context).textTheme;
    final label = snapshot.label;
    final from = !snapshot.inRoom && label != null && label.isNotEmpty
        ? label
        : null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 4, 8),
      child: Row(children: [
        Expanded(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                S.upNext,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (from != null)
              Text(
                from,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.bodyMedium?.copyWith(
                  color: context.palette.textSecondary,
                ),
              ),
          ],
        )),
        if (snapshot.upNext.isNotEmpty) _select(context, selection),
      ]),
    );
  }

  /// What dragging and swiping do to a row of the queue, as lines of a menu: up, down, to the top, out.
  Future<void> _rowMenu(
    BuildContext row,
    QueueEntry entry,
    int i,
    int count,
    void Function(int from, int to) onReorder,
    SongSelection selection,
  ) async {
    final value = await showLinesMenu(row, [
      MenuLine(
        'next',
        Icons.vertical_align_top_rounded,
        S.playNext,
        enabled: i > 0,
      ),
      MenuLine('up', CupertinoIcons.arrow_up, S.moveUp, enabled: i > 0),
      MenuLine(
        'down',
        CupertinoIcons.arrow_down,
        S.moveDown,
        enabled: i < count - 1,
      ),
      MenuLine('select', CupertinoIcons.checkmark_circle, S.selectMany, apart: true),
      MenuLine(
        'remove',
        CupertinoIcons.delete,
        S.removeFromQueue,
        apart: true,
      ),
    ]);
    switch (value) {
      case 'select':
        selection.start(entry);
      case 'next':
        onReorder(i, 0);
      case 'up':
        onReorder(i, i - 1);
      case 'down':
        onReorder(i, i + 1);
      case 'remove':
        HapticFeedback.lightImpact();
        controller.remove(entry);
    }
  }

  void _clearQueued(BuildContext context, List<QueueEntry> queued) {
    final cleared = [...queued];
    if (cleared.isEmpty) return;
    HapticFeedback.selectionClick();
    controller.clearQueued();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        GlassSnackBar(
          content: Text(S.queueCleared),
          action: SnackBarAction(
            label: S.undo,
            onPressed: () => controller.addMany(cleared),
          ),
          duration: Waits.offer,
        ),
      );
  }

  Widget _queuedHeading(
    BuildContext context,
    List<QueueEntry> queued,
    SongSelection selection,
  ) => SectionHeading(
    S.nextInQueue,
    action: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!column) _select(context, selection),
        SelectionDim(
          on: selection.on,
          child: TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              tapTargetSize: MaterialTapTargetSize.padded,
            ),
            onPressed: () => _clearQueued(context, queued),
            child: Text(S.clear),
          ),
        ),
      ],
    ),
  );

  Widget _list(
    BuildContext context,
    RoomSnapshot snapshot,
    List<QueueEntry> upNext,
    QueueEntry? current,
    SongSelection selection,
  ) {
    final selecting = selection.on;
    final inRoom = snapshot.inRoom;
    final queued = inRoom ? const <QueueEntry>[] : snapshot.queuedUpNext;
    final contextList = inRoom ? upNext : snapshot.contextUpNext;
    final label = snapshot.label;
    final contextTitle =
        !inRoom && label != null && label.isNotEmpty ? S.nextFrom(label) : S.upNext;
    final twoGroups = !inRoom && queued.isNotEmpty && contextList.isNotEmpty;
    final itemCount = upNext.length + (twoGroups ? 1 : 0);

    void onReorder(int from, int to) {
      if (inRoom) {
        controller.move(upNext[from], snapshot.myIndex + 1 + to);
        return;
      }
      if (!twoGroups) {
        controller.move(
          upNext[from],
          snapshot.myIndex + 1 + to,
          queued: queued.isNotEmpty,
        );
        return;
      }
      final divider = queued.length;
      if (from == divider) return;
      final entry = upNext[from < divider ? from : from - 1];
      // After taking the dragged row out, the divider sits at divider - 1 when the row came from above it, else at divider
      final dividerAfter = from < divider ? divider - 1 : divider;
      final intoQueued = to <= dividerAfter;
      final songIndex = intoQueued ? to : to - 1;
      controller.move(
        entry,
        snapshot.myIndex + 1 + songIndex,
        queued: intoQueued,
      );
    }

    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        // With nothing queued and autoplay on, "Up next" and "nothing is queued" are not said twice over: the one line
        // "Autoplay · plays after your queue" under the buttons is all there is above the suggestions, which are then
        // what the screen is for
        if (inRoom) ...[
          // The head of the column says it already
          if (!column && !(upNext.isEmpty && snapshot.roomAutoplay != null))
            SliverToBoxAdapter(
              child: SectionHeading(
                S.upNext,
                action: upNext.isEmpty ? null : _select(context, selection),
              ),
            ),
          // Said whenever nothing is queued and autoplay is not there to say it: a heading with nothing under it reads as
          // broken
          if (upNext.isEmpty && snapshot.roomAutoplay == null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Text(
                  S.nothingAfter,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: context.palette.textSecondary),
                ),
              ),
            ),
        ] else if (queued.isNotEmpty)
          SliverToBoxAdapter(child: _queuedHeading(context, queued, selection))
        else if (contextList.isNotEmpty && !column)
          SliverToBoxAdapter(
            child: SectionHeading(contextTitle, action: _select(context, selection)),
          )
        // Autoplay off too: nothing below says anything, and the empty page reads as broken
        else if (upNext.isEmpty && current != null && !controller.autoplay)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text(
                S.nothingAfter,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: context.palette.textSecondary),
              ),
            ),
          ),
        SliverReorderableList(
          itemCount: itemCount,
          onReorderItem: onReorder,
          proxyDecorator: QueueHandle.lifted,
          itemBuilder: (context, i) {
            if (twoGroups && i == queued.length) {
              return SectionHeading(
                contextTitle,
                key: const ValueKey('context-heading'),
              );
            }
            final entry =
                upNext[twoGroups && i > queued.length ? i - 1 : i];
            return Dismissible(
              key: ValueKey(entry.id),
              direction: selecting ? DismissDirection.none : DismissDirection.endToStart,
              background: const DeleteBackground(),
              onDismissed: (_) {
                HapticFeedback.lightImpact();
                controller.remove(entry);
              },
              // Dragging and swiping are for a finger: a remote holds OK (or presses Menu) for the same four things
              child: Builder(
                builder: (row) => MenuKeys(
                  onMenu: selecting
                      ? null
                      : () => _rowMenu(row, entry, i, itemCount, onReorder, selection),
                  child: ReorderableDelayedDragStartListener(
                    index: i,
                    enabled: !selecting,
                    child: _ColumnRow(
                      column: column,
                      builder: (handles) => TrackTile(
                        track: entry,
                        selection: selection,
                        badge: sheet && inRoom ? adderBadge(snapshot, entry) : null,
                        // Put here by smart shuffle, not by the list: marked, and one touch from a playlist (G11)
                        subtitle: entry.smart ? S.smartRow(entry.artist) : null,
                        // The song that plays when this one ends, said in the column of a wide screen
                        lead: column && i == 0 ? S.playsNext : null,
                        onTap: () => controller.jump(entry),
                        trailing: entry.smart
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    key: ValueKey('smart-add-${entry.id}'),
                                    onPressed: () =>
                                        showAddToPlaylist(context, [entry]),
                                    tooltip: S.addToPlaylist,
                                    icon: const Icon(
                                      CupertinoIcons.text_badge_plus,
                                      size: 22,
                                    ),
                                  ),
                                  if (handles) QueueHandle(index: i),
                                ],
                              )
                            : handles
                            ? QueueHandle(index: i)
                            : const SizedBox(width: 40, height: 48),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        if (!inRoom && current != null && controller.autoplay)
          SliverToBoxAdapter(
            child: SelectionDim(on: selecting, child: _AutoplayContextBar(
              controller: controller,
              currentId: current.videoId,
              queueSize: snapshot.queue.length,
            )),
          ),
        if (current != null)
          _Suggestions(
            controller: controller,
            current: current,
            column: column,
            selection: selection,
          ),
        SliverToBoxAdapter(
          child: AnimatedContainer(
            duration: Motion.of(context, Motion.spring),
            curve: Motion.smooth,
            height: 24 + (selecting ? _actionHeight + _actionRoom : 0),
          ),
        ),
      ],
    );
  }
}

/// A row of the queue. In the [column] of a wide screen, on a computer with a mouse, the handle shows only while the
/// pointer is over the row. A finger has no hover, so on a phone or a tablet the handle stays, whatever else is
/// connected: a pen or the touchpad of a keyboard cover counts as a mouse.
class _ColumnRow extends StatefulWidget {
  const _ColumnRow({
    required this.column,
    required this.builder,
  });

  final bool column;
  final Widget Function(bool handles) builder;

  @override
  State<_ColumnRow> createState() => _ColumnRowState();
}

class _ColumnRowState extends State<_ColumnRow> {
  bool _over = false;

  @override
  Widget build(BuildContext context) {
    if (!widget.column) return widget.builder(true);
    final touch = defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;
    final mouse = !touch && RendererBinding.instance.mouseTracker.mouseIsConnected;
    return MouseRegion(
      onEnter: (_) => setState(() => _over = true),
      onExit: (_) => setState(() => _over = false),
      child: widget.builder(!mouse || _over),
    );
  }
}

/// Whether the words of the three pills fit in a pill each, at the size they are drawn: the icon, a gap and the word,
/// between the padding of the pill.
bool _pillWordsFit(BuildContext context, double width, bool autoplay) {
  final style = Theme.of(context).textTheme.labelLarge;
  final words = [S.shuffle, S.repeat, if (autoplay) S.autoplay];
  final pill = (width - 10 * (words.length - 1)) / words.length;
  for (final word in words) {
    final painter = TextPainter(
      text: TextSpan(text: word, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final needed = 8 + 24 + 6 + painter.width + 8;
    painter.dispose();
    if (needed > pill) return false;
  }
  return true;
}

/// Shuffle, on or off. On, what is still to come is mixed and stays mixed as songs are added; off, the songs go back in
/// their order. A room whose server is too old for that has only a one-time mix: the icon turns once and a note says
/// so, as shuffle did before it was a mode.
class ShuffleButton extends StatefulWidget {
  const ShuffleButton({
    super.key,
    required this.controller,
    this.words = true,
    this.bare = false,
    this.tile = false,
    this.size = 24,
  });

  final RoomController controller;

  /// Whether the pill has its word beside the icon.
  final bool words;

  /// Only the icon, lit in the accent while on, with no pill: for the face of a player.
  final bool bare;

  /// Of the [bare] icon.
  final double size;

  /// A square with the icon over the word, for the foot of the queue ([QueueFoot]).
  final bool tile;

  @override
  State<ShuffleButton> createState() => _ShuffleButtonState();
}

class _ShuffleButtonState extends State<ShuffleButton> {
  int _turns = 0;

  void _press(bool? shuffle) {
    HapticFeedback.selectionClick();
    final c = widget.controller;
    if (shuffle != null) {
      final snapshot = c.snapshot;
      // Off, then shuffle, then smart shuffle when a list of this device's own is playing (G11), then off
      if (shuffle && !snapshot.smartShuffle && _smartAvailable(snapshot)) return unawaited(c.setShuffle(true, smart: true));
      return unawaited(c.setShuffle(!shuffle));
    }
    setState(() => _turns++);
    c.shuffle();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        GlassSnackBar(
          content: Text(S.upNextShuffled),
          duration: Waits.word,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final snapshot = widget.controller.snapshot;
    final shuffle = snapshot.shuffle;
    final on = shuffle ?? false;
    final smart = on && snapshot.smartShuffle;
    // A room that only lets its owner steer: nothing to press for a guest. Without the mode, nothing to mix below two
    final enabled =
        snapshot.canControl && (shuffle != null || snapshot.upNext.length > 1);
    final color = on
        ? (widget.bare || widget.tile ? p.primary : p.onPrimary)
        : enabled
        ? (widget.bare || widget.tile ? _bareOff(context) : p.textSecondary)
        : p.textTertiary.withValues(alpha: 0.5);
    return _Pill(
      bare: widget.bare,
      tile: widget.tile,
      iconSize: widget.size,
      onPressed: enabled ? () => _press(shuffle) : null,
      tooltip: shuffle == null
          ? S.shuffle
          : smart
          ? S.shuffleSmartOn
          : on
          ? S.shuffleOn
          : S.shuffleOff,
      label: !smart
          ? S.shuffle
          : widget.tile
          ? S.shuffleSmartShort
          : S.shuffleSmart,
      words: widget.words,
      color: color,
      on: on,
      icon: AnimatedRotation(
        turns: _turns.toDouble(),
        duration: Motion.of(context, Motion.spring),
        curve: Motion.snappy,
        child: smart
            ? Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(CupertinoIcons.shuffle, color: color),
                  Positioned(
                    top: -4,
                    right: -5,
                    child: Icon(CupertinoIcons.sparkles, size: 12, color: color),
                  ),
                ],
              )
            : Icon(CupertinoIcons.shuffle, color: color),
      ),
    );
  }
}

/// A bare icon that is off: dimmed on the full cover, as Apple Music has shuffle and repeat there.
Color _bareOff(BuildContext context) =>
    PlayerLookScope.of(context).style == PlayerStyle.appleMusic
    ? context.palette.textSecondary
    : context.palette.glassIcons;

/// Smart shuffle has a list of this device's own to work from: outside a room, with a named list (playlist, album, liked) playing.
bool _smartAvailable(RoomSnapshot snapshot) => snapshot.room == null && (snapshot.label?.isNotEmpty ?? false);

/// Cycles off, repeat all, repeat this song. Lit up while repeating.
class RepeatButton extends StatelessWidget {
  const RepeatButton({
    super.key,
    required this.controller,
    this.words = true,
    this.bare = false,
    this.tile = false,
    this.size = 24,
  });

  final RoomController controller;

  /// Whether the pill has its word beside the icon.
  final bool words;

  /// Only the icon, lit in the accent while on, with no pill: for the face of a player.
  final bool bare;

  /// Of the [bare] icon.
  final double size;

  /// A square with the icon over the word, for the foot of the queue ([QueueFoot]).
  final bool tile;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final mode = controller.snapshot.repeat;
    final on = mode != Repeat.off;
    final color = on
        ? (bare || tile ? p.primary : p.onPrimary)
        : bare || tile
        ? _bareOff(context)
        : p.textSecondary;
    return _Pill(
      bare: bare,
      tile: tile,
      iconSize: size,
      onPressed: controller.cycleRepeat,
      tooltip: switch (mode) {
        Repeat.off => S.repeatOff,
        Repeat.all => S.repeatAll,
        Repeat.one => S.repeatOne,
      },
      label: S.repeat,
      words: words,
      color: color,
      on: on,
      icon: Icon(
        mode == Repeat.one ? CupertinoIcons.repeat_1 : CupertinoIcons.repeat,
        color: color,
      ),
    );
  }
}

/// Whether what plays when the queue ends goes on by itself: this device's own choice outside a room, the room's in
/// one (only whoever controls the room can change it). Lit up while on.
class _AutoplayButton extends StatelessWidget {
  const _AutoplayButton({
    required this.controller,
    this.words = true,
    this.tile = false,
  });

  /// See [ShuffleButton.tile].
  final bool tile;

  final RoomController controller;

  /// Whether the pill has its word beside the icon.
  final bool words;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final snapshot = controller.snapshot;
    final alone = !snapshot.inRoom;
    final on = alone ? controller.autoplay : snapshot.roomAutoplay == true;
    final canChange = alone || snapshot.canControl;
    final color = on
        ? (tile ? p.primary : p.onPrimary)
        : canChange
        ? (tile ? _bareOff(context) : p.textSecondary)
        : p.textTertiary.withValues(alpha: 0.5);
    return _Pill(
      tile: tile,
      onPressed: canChange
          ? () => alone
                ? controller.setAutoplay(!on)
                : controller.setRoomAutoplay(!on)
          : null,
      tooltip: S.autoplay,
      label: tile ? S.autoplayTile : S.autoplay,
      words: words,
      color: color,
      on: on,
      icon: Icon(Icons.all_inclusive_rounded, color: color),
    );
  }
}

/// A button of the strip over the queue, wide and soft like Apple Music's: filled with the theme colour while on.
class _Pill extends StatelessWidget {
  const _Pill({
    required this.onPressed,
    required this.tooltip,
    required this.label,
    required this.words,
    required this.color,
    required this.on,
    required this.icon,
    this.bare = false,
    this.tile = false,
    this.iconSize = 24,
  });

  /// The icon over the word on a square of the foot of the queue ([QueueFoot]), both in the accent while on.
  final bool tile;

  /// Only the icon, in a square the size of a touch.
  final bool bare;
  final double iconSize;
  final VoidCallback? onPressed;
  final String tooltip;

  /// What the button is, in words next to its icon: three icons side by side were guessed at. Smaller when the pill is
  /// narrow or the words long; the tooltip says what it does now.
  final String label;
  final bool words;
  final Color color;
  final bool on;
  final Widget icon;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (bare) {
      final button = IconButton(
        onPressed: onPressed,
        tooltip: tooltip,
        icon: icon,
        iconSize: iconSize,
        color: color,
        disabledColor: color,
      );
      if (PlayerLookScope.of(context).style != PlayerStyle.spotify) return button;
      // A dot under it while it is on: the colour alone is not enough of a sign
      return Stack(
        alignment: Alignment.bottomCenter,
        children: [
          button,
          Positioned(
            bottom: 5,
            child: AnimatedOpacity(
              opacity: on ? 1 : 0,
              duration: Motion.of(context, Motion.quick),
              child: SizedBox.square(
                dimension: 4,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: p.primary, shape: BoxShape.circle),
                ),
              ),
            ),
          ),
        ],
      );
    }
    if (tile) {
      return MergeSemantics(
        child: Tooltip(
          message: tooltip,
          child: Material(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPressed,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(2, 12, 2, 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    icon,
                    const SizedBox(height: 6),
                    // Four words side by side: larger ones than this would lose their ends
                    MediaQuery.withClampedTextScaling(
                      maxScaleFactor: 1.15,
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              color: color,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    // The pill is drawn 40 high; a touch answers in the 48 round it
    // One thing to a screen reader: the place that is touched, with the words of the tooltip
    return MergeSemantics(child: TouchBox(
      onTap: onPressed,
      child: Tooltip(
      message: tooltip,
      child: Glass(
        alone: true,
        tint: on ? p.primary : null,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          excludeFromSemantics: true,
          onTap: onPressed,
          child: SizedBox(
            height: 40,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      icon,
                      if (words) ...[
                        const SizedBox(width: 6),
                        Text(
                          label,
                          maxLines: 1,
                          style: Theme.of(context).textTheme.labelLarge
                              ?.copyWith(color: color),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
    ));
  }
}

/// Shuffle, repeat, autoplay and the sleep timer as four squares of one width, at the foot of the sheet of the queue.
class QueueFoot extends StatelessWidget {
  const QueueFoot({super.key, required this.controller});

  final RoomController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final snapshot = controller.snapshot;
      final sleep = controller.sleep;
      final color = sleep.on ? context.palette.primary : _bareOff(context);
      final tiles = [
        ShuffleButton(controller: controller, tile: true),
        RepeatButton(controller: controller, tile: true),
        if (!snapshot.inRoom || snapshot.roomAutoplay != null)
          _AutoplayButton(controller: controller, tile: true),
        _Pill(
          tile: true,
          onPressed: () => showSleepSheet(context, controller),
          tooltip: sleep.on ? sleepLabel(context, sleep) : S.sleepTimer,
          // The hour it stops at, once it is set to one
          label: sleep.mode == SleepMode.time && sleep.endsAt != null
              ? sleepClock(context, sleep.endsAt!)
              : S.sleepTimerShort,
          words: true,
          color: color,
          on: sleep.on,
          icon: Icon(
            sleep.on ? CupertinoIcons.moon_fill : CupertinoIcons.moon,
            color: color,
          ),
        ),
      ];
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: Row(
          children: [
            for (final (i, tile) in tiles.indexed) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(child: tile),
            ],
          ],
        ),
      );
    },
  );
}

/// Songs like the one playing, from its radio. They are what plays when the queue ends, and a switch turns that off:
/// this device's own choice outside a room, the room's in one (a server too old for that has nothing play by itself,
/// so they are only there to pick from). A sliver.
class _Suggestions extends StatefulWidget {
  const _Suggestions({
    required this.controller,
    required this.current,
    required this.column,
    required this.selection,
  });

  final RoomController controller;
  final QueueEntry current;
  final SongSelection selection;

  /// See [UpNextView.column].
  final bool column;

  @override
  State<_Suggestions> createState() => _SuggestionsState();
}

class _SuggestionsState extends State<_Suggestions> {
  static const _shown = 15;

  /// In a room that has no songs of autoplay lined up yet: the radio of the song playing, to pick from.
  Future<SongRadio>? _radio;
  String? _for;

  /// Outside a room: autoplay lining up its songs after the queue, so what is shown is what will play.
  Future<bool>? _lining;
  String? _liningFor;

  void _load() {
    _for = widget.current.videoId;
    // Outside a room nobody looks at it, and then nobody would hear that it failed
    _radio = AppScope.of(context).music.radio(widget.current.videoId)..ignore();
  }

  void _prepare() {
    _liningFor = widget.current.videoId;
    _lining = widget.controller.prepareAutoplay();
  }

  bool get _needsLining {
    final c = widget.controller;
    final snapshot = c.snapshot;
    return !snapshot.inRoom && c.autoplay && snapshot.repeat == Repeat.off && snapshot.autoUpNext.isEmpty;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_radio == null) _load();
    if (_lining == null && _needsLining) _prepare();
  }

  @override
  void didUpdateWidget(_Suggestions old) {
    super.didUpdateWidget(old);
    if (widget.current.videoId != _for) _load();
    if (widget.current.videoId != _liningFor && _needsLining) _prepare();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final snapshot = c.snapshot;
    final alone = !snapshot.inRoom;
    final lined = snapshot.autoUpNext;
    if (alone && lined.isNotEmpty && c.autoplay && snapshot.repeat == Repeat.off) return _lined(c, lined);
    if (alone) return SliverToBoxAdapter(child: _alone(context, c, snapshot));
    // Songs the room already lined up are what plays next once the queue ends: they stand where the suggestions would
    if (lined.isNotEmpty) {
      return SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: SectionHeading(S.autoplay, icon: CupertinoIcons.sparkles),
          ),
          _lined(c, lined),
        ],
      );
    }
    // The room has not lined songs up yet (it does when the queue is nearly done): these are only suggestions
    return SliverToBoxAdapter(
      child: SelectionDim(on: widget.selection.on, child: _suggested(snapshot)),
    );
  }

  Widget _lined(RoomController c, List<QueueEntry> lined) => QueuedAutoplay(
    controller: c,
    entries: lined,
    selection: widget.selection,
    row: (build) => _ColumnRow(column: widget.column, builder: build),
  );

  Widget _suggested(RoomSnapshot snapshot) {
    return FutureBuilder<SongRadio>(
      key: ValueKey(_for),
      future: _radio,
      builder: (context, async) {
        final Widget body;
        if (async.connectionState != ConnectionState.done) {
          body = const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Spinner()),
          );
        } else if (async.hasError) {
          body = SizedBox(
            height: 200,
            child: PlayerMessage(
              icon: Icons.cloud_off_rounded,
              text: S.musicFailed,
              action: S.tryAgain,
              onAction: () => setState(_load),
            ),
          );
        } else {
          final radio = async.data!.tracks
              .where((t) => t.videoId != widget.current.videoId)
              .toList();
          final songs = snapshot
              .fresh(radio, queuedOnly: false)
              .take(_shown)
              .toList();
          // A heading with nothing under it reads as broken
          if (songs.isEmpty) return const SizedBox.shrink();
          body = TrackSection(title: '', tracks: songs);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [SectionHeading(S.suggested), body],
        );
      },
    );
  }

  /// What stands where the songs autoplay will play after this queue go, under the heading of the context bar above, while
  /// there are none. Nothing when it is off.
  Widget _alone(BuildContext context, RoomController c, RoomSnapshot snapshot) {
    if (!c.autoplay) return const SizedBox.shrink();
    if (snapshot.repeat != Repeat.off) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
        child: Text(
          S.autoplayAfterRepeat,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.palette.textSecondary),
        ),
      );
    }
    return FutureBuilder<bool>(
      key: ValueKey(_liningFor),
      future: _lining,
      builder: (context, async) {
        if (async.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Spinner()),
          );
        }
        // Found: the queue changes and the songs stand here in a moment
        if (async.data == true) return const SizedBox.shrink();
        return SizedBox(
          height: 200,
          child: PlayerMessage(
            icon: Icons.cloud_off_rounded,
            text: S.autoplayNothing,
            action: S.tryAgain,
            onAction: () => setState(_prepare),
          ),
        );
      },
    );
  }
}

/// Shows the current autoplay context (e.g. "Autoplay · Chinese music") and horizontal radio filter chips (C1).
class _AutoplayContextBar extends StatefulWidget {
  const _AutoplayContextBar({
    required this.controller,
    required this.currentId,
    required this.queueSize,
  });

  final RoomController controller;
  final String currentId;

  /// Songs in the queue: a round of autoplay that ends after the song began adds some, and brings the chips of its radio.
  final int queueSize;

  @override
  State<_AutoplayContextBar> createState() => _AutoplayContextBarState();
}

class _AutoplayContextBarState extends State<_AutoplayContextBar> {
  AutoplayContextInfo _info = AutoplayContextInfo.empty;

  /// The chip touched ('' for All), lit at once: the radio behind it comes over the network, which can take long, and the
  /// side that fetches it only says it is on when the songs came. Null when nothing is waiting for an answer.
  String? _picked;

  /// The last chip touched that is not asked for yet; another touched meanwhile takes its place, they are asked one by one.
  ({String playlistId, String? params, String label})? _next;
  var _asking = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _AutoplayContextBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentId != widget.currentId || oldWidget.queueSize != widget.queueSize) _load();
  }

  var _loads = 0;

  Future<void> _load() async {
    final n = ++_loads;
    final info = await widget.controller.autoplayContext();
    // Not over what a chip's answer shows, nor over a newer ask
    if (mounted && n == _loads && !_asking) setState(() => _info = info);
  }

  void _select(String playlistId, String? params, String label) {
    setState(() => _picked = label);
    _next = (playlistId: playlistId, params: params, label: label);
    if (!_asking) _ask();
  }

  Future<void> _ask() async {
    _asking = true;
    try {
      while (_next != null && mounted) {
        final chip = _next!;
        _next = null;
        final info = await widget.controller.filterAutoplay(chip.playlistId, params: chip.params, label: chip.label);
        _loads++; // an ask for the context that began before this answer is older than it
        if (mounted) setState(() => _info = info);
      }
    } finally {
      _asking = false;
      // What is on is what the other side says; a chip it did not take stops looking on
      if (mounted) setState(() => _picked = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final region = S.regionLabel(_info.region);
    // Sapoche's own chip leads the ones of YouTube Music, which do not need the network or a signed in account
    final chips = [
      RadioChipInfo.familiar,
      for (final c in _info.chips)
        if (c.label.toLowerCase() != 'all') c,
    ].take(7).toList();
    final about = S.autoplayContext(region, widget.controller.snapshot.label);

    final on = _picked ?? _info.activeChip ?? '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The one heading of autoplay, the size of the other headings; where its songs are from and what they follow
          // go whole on a smaller line under it (a long list name cut the heading short), with the filters under that
          SectionHeading(S.autoplay, icon: CupertinoIcons.sparkles),
          if (about != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                about,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: context.palette.textSecondary),
              ),
            ),
          if (chips.isNotEmpty) ...[
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  _MoodPill(
                    label: S.autoplayAll,
                    selected: on.isEmpty,
                    loading: _picked != null && on.isEmpty,
                    onTap: () => _select('', null, ''),
                  ),
                  for (final chip in chips) ...[
                    const SizedBox(width: 8),
                    _MoodPill(
                      label: chip.playlistId == RadioChipInfo.familiar.playlistId ? S.autoplayFamiliar : chip.label,
                      selected: on == chip.label,
                      loading: _picked != null && on == chip.label,
                      onTap: () => _select(chip.playlistId, chip.params, chip.label),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Soft translucent pill for autoplay radio filter chips in Up Next (C1), matching `_Pill`'s rounded look.
class _MoodPill extends StatelessWidget {
  const _MoodPill({
    required this.label,
    required this.selected,
    required this.loading,
    required this.onTap,
  });

  final String label;
  final bool selected;

  /// Asked for, and its songs have not come yet: a small wheel says the touch was taken.
  final bool loading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final radius = BorderRadius.circular(999);
    final bg = selected
        ? p.primary.withValues(alpha: 0.88)
        : onSurface.withValues(alpha: 0.09);
    final fg = selected ? p.onPrimary : p.textSecondary;
    // One thing to a screen reader, with its word and whether it is the chosen one
    return MergeSemantics(child: Semantics(selected: selected, child: TouchBox(
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          excludeFromSemantics: true,
          onTap: onTap,
          borderRadius: radius,
          child: Ink(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: radius,
            ),
            child: Center(
              child: MotionSize(
                alignment: Alignment.center,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (loading) ...[
                      SizedBox.square(dimension: 14, child: Spinner(color: fg)),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      label,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: fg,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      ),
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    )));
  }
}
