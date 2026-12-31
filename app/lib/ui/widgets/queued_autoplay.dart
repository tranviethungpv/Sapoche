import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/app_log.dart';
import '../../data/models.dart';
import '../../data/song_key.dart';
import '../../data/room_controller.dart';
import '../../strings.dart';
import '../../theme/theme.dart';
import 'avatars.dart';
import 'delete_background.dart';
import 'menu_lines.dart';
import 'motion.dart' show Waits;
import 'queue_handle.dart';
import 'song_selection.dart';
import 'track_menu.dart';
import 'track_tile.dart';

/// The songs autoplay lined up, as a sliver. They play after the queue the person or the members made and are not part of
/// it, which the note says; a touch plays one now, a swipe takes it off, and the grip puts them in another order.
class QueuedAutoplay extends StatefulWidget {
  const QueuedAutoplay({
    super.key,
    required this.controller,
    required this.entries,
    this.row = _plain,
    this.selection,
  });

  /// See [TrackTile.selection].
  final SongSelection? selection;

  final RoomController controller;
  final List<QueueEntry> entries;

  /// What the page puts round a row, and whether the row shows its grip there.
  final Widget Function(Widget Function(bool handles) build) row;

  static Widget _plain(Widget Function(bool handles) build) => build(true);

  @override
  State<QueuedAutoplay> createState() => _QueuedAutoplayState();
}

class _QueuedAutoplayState extends State<QueuedAutoplay> {
  /// The songs as they were just put or thinned out, until the queue says so itself: a room answers over the network, and a row that
  /// went back to its old place meanwhile would look refused.
  List<QueueEntry>? _put;
  Timer? _giveUp;

  static List<String> _ids(List<QueueEntry> entries) => [for (final e in entries) e.id];

  @override
  void didUpdateWidget(QueuedAutoplay old) {
    super.didUpdateWidget(old);
    if (_put != null && !listEquals(_ids(old.entries), _ids(widget.entries))) _settle();
  }

  void _show(List<QueueEntry> entries) {
    _giveUp?.cancel();
    _giveUp = Timer(Waits.offer, () => setState(_settle));
    setState(() => _put = entries);
  }

  void _settle() {
    _giveUp?.cancel();
    _put = null;
  }

  @override
  void dispose() {
    _giveUp?.cancel();
    super.dispose();
  }

  void _move(List<QueueEntry> entries, int from, int to) {
    if (from == to || to < 0 || to >= entries.length) return;
    final c = widget.controller;
    // The place in the whole queue of the song that is there now; never before the first of them, which is the queue's
    final at = c.snapshot.queue.indexWhere((e) => e.id == entries[to].id);
    if (at < 0) return;
    final moved = entries[from];
    AppLog.k('ui', 'autoplay reordered: ${from + 1} to ${to + 1} of ${entries.length}, room=${c.snapshot.inRoom}');
    _show([...entries]..removeAt(from)..insert(to, moved));
    // No word of a group: it stays autoplay's, and only its place among them changes
    unawaited(c.move(moved, at));
  }

  @override
  Widget build(BuildContext context) {
    // The reasons come with the context of autoplay, which the screen asks for; the rows follow them
    return ValueListenableBuilder<Map<String, String>>(
      valueListenable: widget.controller.autoplayReasons,
      builder: (context, reasons, _) => _rows(context, reasons),
    );
  }

  Widget _rows(BuildContext context, Map<String, String> reasons) {
    final controller = widget.controller;
    final entries = _put ?? widget.entries;
    // A guest who may only add songs moves none, nor is there anything to move one song past
    final movable = entries.length > 1 && controller.snapshot.canControl;
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: Text(
              S.roomAutoplayQueued,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: context.palette.textSecondary,
              ),
            ),
          ),
        ),
        SliverReorderableList(
          itemCount: entries.length,
          onReorderItem: (from, to) => _move(entries, from, to),
          proxyDecorator: QueueHandle.lifted,
          itemBuilder: (context, i) {
            final entry = entries[i];
            return Dismissible(
              key: ValueKey('autoplay-${entry.id}'),
              direction: widget.selection?.on ?? false
                  ? DismissDirection.none
                  : DismissDirection.endToStart,
              background: const DeleteBackground(),
              onDismissed: (_) {
                HapticFeedback.lightImpact();
                _show([for (final e in entries) if (e.id != entry.id) e]);
                controller.remove(entry);
              },
              child: widget.row(
                (handles) => TrackTile(
                  track: entry,
                  selection: widget.selection,
                  subtitle: _why(entry, reasons, controller.snapshot.label),
                  // An artist the person has not heard is marked, as the reason would say in words (G10)
                  mark: _isNew(entry, reasons) ? const NewArtistMark() : null,
                  badge: const AutoplayBadge(),
                  onTap: () => controller.jump(entry),
                  trailing: movable
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // The same moves for a remote, a keyboard and a screen reader, which cannot drag
                            TrackMenu(
                              track: entry,
                              extra: [
                                MenuLine('up', CupertinoIcons.arrow_up, S.moveUp, enabled: i > 0, apart: true),
                                MenuLine('down', CupertinoIcons.arrow_down, S.moveDown, enabled: i < entries.length - 1),
                              ],
                              onExtra: (value) => _move(entries, i, value == 'up' ? i - 1 : i + 1),
                            ),
                            handles ? QueueHandle(index: i) : const SizedBox(width: 40, height: 48),
                          ],
                        )
                      : null,
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  static bool _isNew(QueueEntry entry, Map<String, String> reasons) => reasons[entry.videoId] == 'new';

  /// The artist, then why autoplay chose the song when it told (G10). An artist new to the person has the mark instead.
  static String? _why(QueueEntry entry, Map<String, String> reasons, String? list) {
    final told = reasons[entry.videoId];
    if (told == null || told == 'new') return null;
    final bar = told.indexOf('|');
    final why = S.autoplayWhy(bar < 0 ? told : told.substring(0, bar), bar < 0 ? '' : told.substring(bar + 1), list: list);
    if (why == null) return null;
    final artist = displayArtist(entry.artist);
    return artist.isEmpty ? why : '$artist · $why';
  }
}

/// The small "New" before the artist of a song autoplay chose from an artist the person has not heard (G10). Flat, as
/// content is; read out in full.
class NewArtistMark extends StatelessWidget {
  const NewArtistMark({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      label: S.autoplayWhy('new', ''),
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(color: p.primaryContainer, borderRadius: BorderRadius.circular(6)),
        child: Text(
          S.newArtistMark,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(color: p.primary, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}
