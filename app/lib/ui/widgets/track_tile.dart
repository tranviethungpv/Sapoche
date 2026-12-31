import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/models.dart';
import '../../data/music_models.dart';
import '../../format.dart';
import '../../theme/theme.dart';
import 'artwork.dart';
import 'explicit_badge.dart';
import 'focus_nav.dart';
import '../scope.dart';
import 'menu_lines.dart' show SongMenuHandle;
import 'meta_line.dart';
import 'liquid/glass_routes.dart' show MenuPreview;
import 'track_links.dart';
import 'track_menu.dart';
import 'track_columns.dart';
import '../collection_screen.dart' show openCollection;
import 'motion.dart';
import 'song_selection.dart';
import 'spinner.dart';

/// Lets the "…" menu in a row's trailing be opened by the row itself, from a right click, as a mouse (DeX, a computer)
/// does. The row provides the handle and the menu takes it.
class RowMenuKey extends InheritedWidget {
  const RowMenuKey({super.key, required this.menuKey, this.selection, required super.child});

  final SongMenuHandle menuKey;

  /// Where the song can be picked along with others, which the menu then offers.
  final SongSelection? selection;

  static SongSelection? selectionOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<RowMenuKey>()?.selection;

  static SongMenuHandle? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<RowMenuKey>()?.menuKey;

  @override
  bool updateShouldNotify(RowMenuKey old) => false;
}

/// One song in a list: cover, title, artist, and something on the right.
class TrackTile extends StatefulWidget {
  const TrackTile({
    super.key,
    required this.track,
    this.subtitle,
    this.meta,
    this.lead,
    this.trailing,
    this.onTap,
    this.leading,
    this.leadingOverlay,
    this.badge,
    this.mark,
    this.highlight = false,
    this.dimmed = false,
    this.dense = false,
    this.selection,
  });

  final Track track;

  /// Replaces the artist line, e.g. "Added by Anna".
  final String? subtitle;

  /// A count ("1.8B views") at the end of the line under the title, which gives way before the artist is cut. When it is
  /// not given and the row has no [subtitle], it is the count the song's list gave, or one shown for it earlier.
  final String? meta;

  /// What kind of thing it is ("Song"), at the start of that line, the first to give way.
  final String? lead;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Takes the place of the cover, e.g. the number of the song in an album.
  final Widget? leading;

  /// Drawn over the cover, e.g. the equalizer for the song that is playing.
  final Widget? leadingOverlay;

  /// Small, on the corner of the cover, e.g. the picture of the person who added the song.
  final Widget? badge;

  /// Small, at the start of the line under the title, e.g. "New" for an artist new to the person.
  final Widget? mark;
  final bool highlight;
  final bool dimmed;

  /// Rows closer together, for a list of songs with no cover to give each its height.
  final bool dense;

  /// The songs being picked on this page: its menu starts it, and while it is on a touch picks the song.
  final SongSelection? selection;

  /// Shared row geometry used by [TrackTile], search result rows, [SkeletonList], and [TrackColumnsHeader].
  static const coverSize = 48.0;
  static const coverGap = 14.0;
  static const horizontalPadding = 20.0;
  static const verticalPadding = 4.0;

  @override
  State<TrackTile> createState() => _TrackTileState();
}

class _TrackTileState extends State<TrackTile> {
  final _menu = SongMenuHandle();
  Offset? _pressAt;

  /// The row as it is drawn, without the ink of a touch: what is lifted while its menu is open.
  final _drawn = GlobalKey();

  /// The words, which the keys go back to once the menu of this row has started picking.
  final _words = FocusNode(debugLabel: 'song');

  bool _picking = false;
  bool _picked = false;

  @override
  void initState() {
    super.initState();
    _follow(null);
  }

  @override
  void didUpdateWidget(TrackTile old) {
    super.didUpdateWidget(old);
    _follow(old.selection);
  }

  @override
  void dispose() {
    widget.selection?.removeListener(_selected);
    _words.dispose();
    super.dispose();
  }

  void _follow(SongSelection? old) {
    if (old != widget.selection) {
      old?.removeListener(_selected);
      widget.selection?.addListener(_selected);
    }
    _picking = widget.selection?.on ?? false;
    _picked = widget.selection?.has(widget.track) ?? false;
  }

  void _selected() {
    final selection = widget.selection!;
    final on = selection.on;
    final picked = selection.has(widget.track);
    if (on == _picking && picked == _picked) return;
    if (on && !_picking && selection.startedAt == widget.track.videoId && keysAreInUse) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _words.requestFocus();
      });
    }
    setState(() {
      _picking = on;
      _picked = picked;
    });
  }

  @override
  Widget build(BuildContext context) {
    final TrackTile(
      :track,
      :subtitle,
      :lead,
      :leading,
      :leadingOverlay,
      :badge,
      :mark,
      :highlight,
      :dimmed,
      :dense,
      :selection,
    ) = widget;
    final onTap = _picking ? () => selection!.toggle(track) : widget.onTap;
    final buttons = widget.trailing ?? TrackMenu(track: track);
    final trailing = selection == null
        ? buttons
        : SelectionMark(on: _picking, picked: _picked, child: buttons);
    // A row with no line of its own ("Added by Anna") shows the count that a list gave the song, if one did
    final meta = widget.meta ?? (subtitle == null ? AppScope.of(context).music.viewsFor(track) : null);
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final length = track.durMs > 0
        ? Text(
            formatDuration(track.durMs),
            textAlign: TextAlign.end,
            style: theme.bodySmall?.copyWith(color: p.textTertiary),
          )
        : null;
    Widget picture() =>
        Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            Artwork(url: track.thumb, size: TrackTile.coverSize),
            if (leadingOverlay != null)
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.38),
                    borderRadius: BorderRadius.circular(
                      SapocheTheme.artworkRadius,
                    ),
                  ),
                  child: Center(child: leadingOverlay),
                ),
              ),
            if (badge != null) Positioned(right: -6, bottom: -6, child: badge),
          ],
        );
    // A song that cannot be chosen (heard already, its file gone) is dimmed in its picture, never in its words: their
    // colour is the one that keeps 4.5:1, and a row faded as a whole put them at 2.3:1
    Widget cover() => Opacity(opacity: dimmed ? 0.5 : 1, child: leading ?? picture());
    final title = Text(
      track.title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.bodyLarge?.copyWith(
        color: highlight
            ? p.primary
            : dimmed
            ? p.textSecondary
            : p.text,
      ),
    );
    // A song that is on the phone says so, and one on its way says where it stands
    Widget download({bool after = false}) => ListenableBuilder(
      listenable: AppScope.of(context).library.downloadNews,
      builder: (context, _) => _DownloadMark(track.videoId, after: after),
    );
    // With the artist in a column of its own the title stands alone, its marks after it, as in Apple Music
    Widget alone() => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(child: title),
            if (track.explicit)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: ExplicitBadge(size: 15, color: p.textSecondary),
              ),
            download(after: true),
          ],
        ),
        // Its file is gone, say: not the artist, who is in the column
        if (subtitle != null && subtitle.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.bodyMedium?.copyWith(color: p.textSecondary),
          ),
        ],
      ],
    );
    Widget names() => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        title,
        // A song with nothing to say about it (an album's, by the one artist) has the title alone
        if ((subtitle ?? track.artist).isNotEmpty ||
            meta != null ||
            track.explicit ||
            mark != null) ...[
          const SizedBox(height: 2),
          Row(
            children: [
              download(),
              if (mark != null)
                Padding(padding: const EdgeInsets.only(right: 6), child: mark),
              if (track.explicit)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: ExplicitBadge(size: 15, color: p.textSecondary),
                ),
              if ((subtitle ?? track.artist).isNotEmpty || meta != null)
                Expanded(
                  child: MetaLine(
                    text: subtitle ?? track.artist,
                    meta: meta,
                    lead: lead,
                    style: theme.bodyMedium?.copyWith(color: p.textSecondary),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
    // Rows inside a drag-to-reorder list reserve long-press for dragging; elsewhere long-press anchors the song menu
    // at the finger (Apple Music iOS 27).
    final reorderable =
        context.findAncestorWidgetOfExactType<ReorderableDelayedDragStartListener>() !=
        null;
    final tile = RowMenuKey(
      menuKey: _menu,
      selection: selection,
      // Holding OK, the Menu key or X on a remote opens the same "…" that a right click does
      child: MenuKeys(
        onMenu: () => _menu.open?.call(),
        ready: () => !_picking && _menu.open != null,
        child: InkWell(
          // The buttons in the row would be nearer to every arrow than the row itself: for a finger only
          canRequestFocus: false,
          onTap: onTap,
          onTapDown: (details) => _pressAt = details.globalPosition,
          onLongPress: reorderable || _picking
              ? null
              : () {
                  if (_menu.open == null) return;
                  HapticFeedback.mediumImpact();
                  final row = _drawn.currentContext;
                  _menu.open?.call(
                    _pressAt,
                    row == null ? null : () => MenuPreview.of(row),
                  );
                },
          onSecondaryTapUp: _picking ? null : (details) => _menu.open?.call(details.globalPosition),
          child: RepaintBoundary(
            key: _drawn,
            child: LayoutBuilder(
              builder: (context, box) {
                // In a wide window the row stands in columns: the song, its artist and album if the list has them, its length
                final columns = TrackColumns.fits(context, box.maxWidth);
                final album = columns && TrackColumns.albumOf(context);
                final artist = columns && TrackColumns.artistOf(context);
                final words = artist ? alone() : names();
                final row = IgnorePointer(ignoring: _picking, child: Row(
                  children: [
                    cover(),
                    const SizedBox(width: TrackTile.coverGap),
                    Expanded(
                      flex: columns ? TrackColumns.titleFlex : 1,
                      // The words are what a remote takes hold of; the buttons beside them are not inside it. (The
                      // cover stays out of it so that the words keep the room the columns give them)
                      child: FocusTap(
                        onTap: onTap,
                        focusNode: _words,
                        touch: false,
                        // The next column starts a little way from where a long title ends
                        child: album || artist
                            ? Padding(
                                padding: const EdgeInsets.only(right: 16),
                                child: words,
                              )
                            : words,
                      ),
                    ),
                    if (artist)
                      Expanded(
                        flex: TrackColumns.artistFlex,
                        child: ExcludeFocus(
                          excluding: _picking,
                          child: _ArtistCell(track: track, meta: meta),
                        ),
                      ),
                    if (album)
                      Expanded(
                        flex: TrackColumns.albumFlex,
                        child: ExcludeFocus(
                          excluding: _picking,
                          child: _AlbumCell(track: track),
                        ),
                      ),
                    if (columns) ...[
                      if (TrackColumns.lengthOf(context))
                        SizedBox(
                          width: TrackColumns.lengthWidth,
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: length,
                          ),
                        ),
                      const SizedBox(width: 8),
                      trailing,
                    ] else ...[
                      const SizedBox(width: 8),
                      // A row with nothing of its own on the right has the song's "…", as every list of Apple Music does;
                      // liking it is the heart at the top of that menu
                      trailing,
                    ],
                  ],
                ));
                return Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: TrackTile.horizontalPadding,
                    vertical: dense ? 0 : TrackTile.verticalPadding,
                  ),
                  child: columns
                      // The Align loosens the width a list gives (a ListView's is tight), or the cap would hold for nothing
                      ? Align(
                          alignment: Alignment.centerLeft,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: dense ? 52 : 0,
                              maxWidth: TrackColumns.maxContentOf(
                                context,
                                album: album || artist,
                              ),
                            ),
                            child: row,
                          ),
                        )
                      // A row of an album is never lower than a thing to touch, whatever its text
                      : ConstrainedBox(
                          constraints: BoxConstraints(minHeight: dense ? 52 : 0),
                          child: row,
                        ),
                );
              },
            ),
          ),
        ),
      ),
    );
    if (selection == null) return tile;
    // Nothing in the row but the row takes a touch while songs are picked: the artist and the album open their pages
    return Semantics(
      checked: _picking ? _picked : null,
      child: AnimatedContainer(
        duration: Motion.of(context, Motion.short),
        color: p.primary.withValues(alpha: _picking && _picked ? 0.1 : 0),
        child: tile,
      ),
    );
  }
}

/// The artist of a song in the column of that name, with the count of its plays while both fit: a touch opens the artist.
class _ArtistCell extends StatelessWidget {
  const _ArtistCell({required this.track, this.meta});

  final Track track;
  final String? meta;

  @override
  Widget build(BuildContext context) {
    if (track.artist.isEmpty) return const SizedBox.shrink();
    final line = MetaLine(
      text: track.artist,
      meta: meta,
      style: Theme.of(context).textTheme.bodyMedium
          ?.copyWith(color: context.palette.textSecondary),
    );
    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: track.isLocal
          ? line
          : Align(
              alignment: Alignment.centerLeft,
              child: FocusTap(
                onTap: () => openArtistOf(context, track),
                child: line,
              ),
            ),
    );
  }
}

/// The album of a song in the column of that name: its words, and a touch on them opens the album.
class _AlbumCell extends StatelessWidget {
  const _AlbumCell({required this.track});

  final Track track;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final track = this.track;
    final name = track is MusicTrack ? track.album : null;
    if (name == null || name.isEmpty) return const SizedBox.shrink();
    final id = (track as MusicTrack).albumId;
    final text = Text(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodyMedium
          ?.copyWith(color: p.textSecondary),
    );
    if (id == null) {
      return Padding(padding: const EdgeInsets.only(right: 12), child: text);
    }
    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: Align(
        alignment: Alignment.centerLeft,
        child: FocusTap(
          onTap: () =>
              openCollection(context, id: id, title: name, thumb: track.thumb),
          child: text,
        ),
      ),
    );
  }
}

/// Where a song stands on the way onto the phone, the size of a line of text: nothing when it was never asked for.
class _DownloadMark extends StatelessWidget {
  const _DownloadMark(this.videoId, {this.after = false});

  final String videoId;

  /// After the words it goes with, not before them.
  final bool after;

  @override
  Widget build(BuildContext context) {
    final library = AppScope.of(context).library;
    final p = context.palette;
    final Widget? mark;
    if (library.downloadBatch.value.active == videoId) {
      mark = SizedBox.square(
        dimension: 12,
        child: Spinner(color: p.primary),
      );
    } else {
      mark = switch (library.downloadState(videoId)) {
        DownloadState.done => Icon(
          CupertinoIcons.arrow_down_circle_fill,
          size: 15,
          color: p.primary,
        ),
        DownloadState.queued || DownloadState.waiting => Icon(
          Icons.arrow_circle_down_outlined,
          size: 15,
          color: p.textTertiary,
        ),
        DownloadState.failed || DownloadState.unavailable => Icon(
          CupertinoIcons.exclamationmark_circle,
          size: 15,
          color: p.error,
        ),
        null => null,
      };
    }
    if (mark == null) return const SizedBox.shrink();
    return Padding(
      padding: after
          ? const EdgeInsets.only(left: 6)
          : const EdgeInsets.only(right: 4),
      child: SizedBox.square(dimension: 15, child: Center(child: mark)),
    );
  }
}
