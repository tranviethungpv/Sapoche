import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../data/music_models.dart';
import '../../theme/theme.dart';
import '../widgets/queue_actions.dart';
import '../widgets/play_actions.dart';
import '../widgets/track_columns.dart';
import '../widgets/track_menu.dart';
import '../widgets/cached_cover.dart';
import '../widgets/track_tile.dart';

/// A heading and rows of songs that a touch plays, each with the usual "more" menu. Outside a room a touch plays the
/// song with songs like it after it; with [asList] the rows are a list, and it plays from the song touched.
class TrackSection extends StatelessWidget {
  const TrackSection({
    super.key,
    required this.title,
    required this.tracks,
    this.headerAction,
    this.asList = false,
    this.listLabel,
    this.pair = false,
  });

  final String title;
  final List<Track> tracks;

  /// At the end of the heading, like a switch.
  final Widget? headerAction;

  final bool asList;

  /// Name of the list when [asList] is true; falls back to [title].
  final String? listLabel;

  /// In a wide page the rows stand in two columns, the second going on from the first.
  final bool pair;

  @override
  Widget build(BuildContext context) {
    if (tracks.isEmpty) return const SizedBox.shrink();
    Widget row(int i) => TrackTile(
      track: tracks[i],
      onTap: asList
          ? () => playFrom(context, tracks, i, label: listLabel ?? title)
          : () => playNow(context, tracks[i]),
      trailing: TrackMenu(
        track: tracks[i],
        onAdd: () => queueTrack(context, tracks[i]),
        onPlayNext: () => queueTrack(context, tracks[i], playNext: true),
      ),
    );
    final heading = title.isEmpty
        ? null
        : SectionHeading(title, action: headerAction);
    if (pair) {
      final half = (tracks.length + 1) ~/ 2;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ?heading,
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (from, to) in [(0, half), (half, tracks.length)])
                Expanded(
                  child: Column(
                    children: [for (var i = from; i < to; i++) row(i)],
                  ),
                ),
            ],
          ),
        ],
      );
    }
    // The heading keeps to the width of the rows in a wide window, so that its button is above their "…" and not a screen away
    return ListWidth(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [?heading, for (var i = 0; i < tracks.length; i++) row(i)],
      ),
    );
  }
}

/// A title above a block of a page, with room for something at its end. When [onTap] is set, the heading shows a
/// trailing chevron (Apple Music "Recently Played ›" style) and opens the full page when tapped.
class SectionHeading extends StatelessWidget {
  const SectionHeading(
    this.title, {
    super.key,
    this.action,
    this.icon,
    this.onTap,
  });

  final String title;
  final Widget? action;

  /// Before the title: the sparkle the autoplay badge on a cover has, so that the badge is explained where it is met.
  final IconData? icon;

  /// Opens the full page for this section when the heading itself is tapped.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final label = Row(
      mainAxisSize: onTap != null ? MainAxisSize.min : MainAxisSize.max,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 18, color: p.primary),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        if (onTap != null) ...[
          const SizedBox(width: 2),
          Icon(CupertinoIcons.chevron_right, size: 22, color: p.textSecondary),
        ],
      ],
    );
    if (onTap != null && action == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              child: Align(alignment: Alignment.centerLeft, child: label),
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        action == null ? 18 : 6,
        12,
        action == null ? 6 : 0,
      ),
      child: Row(
        children: [
          Expanded(child: label),
          ?action,
        ],
      ),
    );
  }
}

/// Round pictures with a name under each, in a row that scrolls sideways: artists to look at next.
class ArtistRow extends StatelessWidget {
  const ArtistRow({super.key, required this.artists, required this.onOpen});

  final List<ArtistCard> artists;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SizedBox(
      height: 132,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: artists.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, i) {
          final artist = artists[i];
          return InkWell(
            onTap: () => onOpen(artist.id),
            borderRadius: BorderRadius.circular(46),
            child: SizedBox(
              width: 92,
              child: Column(
                children: [
                  ClipOval(
                    child: SizedBox.square(
                      dimension: 92,
                      child: artist.thumb == null
                          ? ColoredBox(
                              color: p.primaryContainer,
                              child: Icon(
                                CupertinoIcons.person_fill,
                                color: p.primary,
                              ),
                            )
                          : Image(
                              image: ResizeImage(
                                CachedCover(artist.thumb!),
                                width: 276,
                              ),
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  ColoredBox(color: p.primaryContainer),
                            ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    artist.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
