import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../data/music_models.dart';
import '../../strings.dart';
import '../../theme/theme.dart';
import '../home_shell.dart';
import 'track_tile.dart';

/// What a list of songs says to its rows about itself, so that in a wide window they can stand in columns, as in
/// Spotify's: the song, its album, its length. A list opens one with [TrackColumnsScope]; a row outside any has no album.
class TrackColumns extends InheritedWidget {
  const TrackColumns({
    super.key,
    required this.album,
    this.artist = false,
    this.length = true,
    this.contentMax,
    required super.child,
  });

  /// Whether the list has an album to say for some of its songs. With none, the column would be a gap, and is left out.
  final bool album;

  /// Whether the artist has a column of its own, as in a playlist of Apple Music, and the title stands alone in its row.
  final bool artist;

  /// The same for the length: a list whose songs have none (what a search finds) has no column for it, and the one row
  /// that has (the top result) does not stand out with it.
  final bool length;
  final double? contentMax;

  static bool albumOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TrackColumns>()?.album ??
      false;

  static bool artistOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TrackColumns>()?.artist ??
      false;

  /// A row outside any list that says otherwise has its length.
  static bool lengthOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TrackColumns>()?.length ?? true;

  /// The window is wide and the row long enough for columns: a tablet or a computer, and a row of [minRow] dp or more.
  static bool fits(BuildContext context, double rowWidth) =>
      HomeShell.hasPlayerBarOf(context) && rowWidth >= minRow;

  static const minRow = 720.0;

  /// How wide the content of a row is allowed to be: with the album or the artist column it is the width of a page; without it, one
  /// song's line reads best near, and a longer one only puts the name and the length far from each other.
  static double maxContent({required bool album}) => album ? 1180 : 760;

  static double maxContentOf(BuildContext context, {required bool album}) =>
      context.dependOnInheritedWidgetOfExactType<TrackColumns>()?.contentMax ??
      maxContent(album: album);

  /// Share of the room the title, the artist and the album have, once the length and the buttons are taken off.
  static const titleFlex = 5;
  static const artistFlex = 3;
  static const albumFlex = 3;

  /// The width of the length, and of the buttons after it (the "…" menu is a 48 dp button).
  static const lengthWidth = 56.0;

  /// The same for a list of songs of which [album] says whether some have an album.
  @override
  bool updateShouldNotify(TrackColumns old) =>
      album != old.album || artist != old.artist || length != old.length || contentMax != old.contentMax;
}

/// Opens a list of songs: [tracks] says whether the album and the length columns are wanted, by whether any song has one.
class TrackColumnsScope extends StatelessWidget {
  const TrackColumnsScope({
    super.key,
    required this.tracks,
    this.contentMax,
    this.album = true,
    this.artist = false,
    required this.child,
  });

  final Iterable<Object> tracks;

  /// A list by many artists whose rows say nothing else under the title (a playlist, the liked songs).
  final bool artist;

  /// Not in the page of an album, where every row would say its name again.
  final bool album;

  /// How wide the rows may be, where it is not the usual cap of a list with no album: a list that has rows of other
  /// kinds as wide as the page (search) has its songs as wide as they are.
  final double? contentMax;
  final Widget child;

  @override
  Widget build(BuildContext context) => TrackColumns(
    album: album && tracks.any((t) => t is MusicTrack && (t.album ?? '').isNotEmpty),
    artist: artist && tracks.any((t) => t is Track && t.artist.isNotEmpty),
    length: tracks.any((t) => t is Track && t.durMs > 0),
    contentMax: contentMax,
    child: child,
  );
}

/// The thin row of names over the columns of a list of songs, in a wide window; nothing in a narrow one.
class TrackColumnsHeader extends StatelessWidget {
  const TrackColumnsHeader({super.key});

  /// Where the title starts: the padding of a row, a cover and the gap after it.
  static const _titleAt =
      TrackTile.horizontalPadding + TrackTile.coverSize + TrackTile.coverGap;

  /// As wide as its words and not as its column, for what measures the words against the ground behind them.
  static Widget _label(String text, TextStyle? style) => Align(
    alignment: Alignment.centerLeft,
    child: Text(text, style: style, maxLines: 1),
  );

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return LayoutBuilder(
      builder: (context, box) {
        if (!TrackColumns.fits(context, box.maxWidth)) {
          return const SizedBox.shrink();
        }
        final album = TrackColumns.albumOf(context);
        final artist = TrackColumns.artistOf(context);
        final length = TrackColumns.lengthOf(context);
        // With no other column to head, "Title" alone over the rows would say nothing
        if (!album && !artist && !length) return const SizedBox.shrink();
        final style = Theme.of(context).textTheme.labelMedium
            ?.copyWith(color: p.textSecondary, letterSpacing: 0.4);
        return Padding(
          padding: const EdgeInsets.fromLTRB(
            _titleAt,
            4,
            TrackTile.horizontalPadding,
            4,
          ),
          child: Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth:
                    TrackColumns.maxContentOf(context, album: album || artist) -
                    _titleAt +
                    TrackTile.horizontalPadding,
              ),
              child: Row(
                children: [
                  Expanded(
                    flex: TrackColumns.titleFlex,
                    child: _label(S.sortTitle, style),
                  ),
                  if (artist)
                    Expanded(
                      flex: TrackColumns.artistFlex,
                      child: _label(S.infoArtist, style),
                    ),
                  if (album)
                    Expanded(
                      flex: TrackColumns.albumFlex,
                      child: _label(S.infoAlbum, style),
                    ),
                  if (length)
                    SizedBox(
                      width: TrackColumns.lengthWidth,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Tooltip(
                          message: S.infoLength,
                          child: Icon(
                            CupertinoIcons.clock,
                            size: 15,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  // Where the "…" button of a row is
                  const SizedBox(width: 56),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Keeps what goes with a list of songs (the card of the song playing, the heading with its buttons) to the width of the
/// rows under it in a wide window, so that the buttons are not a screen away from what they are for.
class ListWidth extends StatelessWidget {
  const ListWidth({super.key, required this.child, this.roomy = false});

  final Widget child;
  final bool roomy;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (!TrackColumns.fits(context, box.maxWidth)) return child;
      return Align(
        alignment: Alignment.topLeft,
        // The padding of the rows at each side comes with the content
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: TrackColumns.maxContentOf(context, album: roomy) + 40,
          ),
          child: roomy
              ? TrackColumns(
                  album: false,
                  contentMax: TrackColumns.maxContent(album: true),
                  child: child,
                )
              : child,
        ),
      );
    },
  );
}
