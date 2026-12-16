import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/models.dart';
import '../../data/song_key.dart';
import '../../data/room_controller.dart';
import '../../strings.dart';
import '../../theme/theme.dart';
import 'avatars.dart';
import 'delete_background.dart';
import 'track_tile.dart';

/// The songs autoplay lined up in a room. They play after the queue the members made and are not part of it, which the
/// note says; a touch plays one now and a swipe takes it off.
class QueuedAutoplay extends StatelessWidget {
  const QueuedAutoplay({
    super.key,
    required this.controller,
    required this.entries,
  });

  final RoomController controller;
  final List<QueueEntry> entries;

  @override
  Widget build(BuildContext context) {
    // The reasons come with the context of autoplay, which the screen asks for; the rows follow them
    return ValueListenableBuilder<Map<String, String>>(
      valueListenable: controller.autoplayReasons,
      builder: (context, reasons, _) => _rows(context, reasons),
    );
  }

  Widget _rows(BuildContext context, Map<String, String> reasons) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
          child: Text(
            S.roomAutoplayQueued,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: context.palette.textSecondary,
            ),
          ),
        ),
        for (final entry in entries)
          Dismissible(
            key: ValueKey('autoplay-${entry.id}'),
            direction: DismissDirection.endToStart,
            background: const DeleteBackground(),
            onDismissed: (_) {
              HapticFeedback.lightImpact();
              controller.remove(entry);
            },
            child: TrackTile(
              track: entry,
              subtitle: _why(entry, reasons, controller.snapshot.label),
              badge: const AutoplayBadge(),
              onTap: () => controller.jump(entry),
            ),
          ),
      ],
    );
  }

  /// The artist, then why autoplay chose the song when it told (G10).
  static String? _why(QueueEntry entry, Map<String, String> reasons, String? list) {
    final told = reasons[entry.videoId];
    if (told == null) return null;
    final bar = told.indexOf('|');
    final why = S.autoplayWhy(bar < 0 ? told : told.substring(0, bar), bar < 0 ? '' : told.substring(bar + 1), list: list);
    if (why == null) return null;
    final artist = displayArtist(entry.artist);
    return artist.isEmpty ? why : '$artist · $why';
  }
}
