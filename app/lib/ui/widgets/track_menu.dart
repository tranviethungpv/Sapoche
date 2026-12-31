import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../data/music_models.dart';
import '../../strings.dart';
import '../scope.dart';
import '../song_info_sheet.dart';
import 'download_actions.dart';
import 'menu_lines.dart';
import 'not_interested.dart';
import 'playlist_picker.dart';
import 'queue_actions.dart';
import 'track_links.dart';
import 'track_tile.dart';

/// The "…" of a song, the same wherever the song is shown (a search, a playlist, an artist, the library, the player), so
/// that what can be done to a song does not depend on the page it was found on. A phone gets the sheet, a wide window the
/// small menu.
///
/// Where the song is the one playing, [onAdd] and [onPlayNext] are left out and so are the two lines they would serve.
/// [addedBy] is who put it on the queue, for the sheet of the song's info.
class TrackMenu extends StatelessWidget {
  const TrackMenu({
    super.key,
    required this.track,
    this.onAdd,
    this.onPlayNext,
    this.addedBy,
    this.leadOf,
    this.extra = const [],
    this.onExtra,
    this.iconSize,
  });

  final Track track;
  final VoidCallback? onAdd;
  final VoidCallback? onPlayNext;
  final String? addedBy;

  /// Lines of the place the menu is in that come before every other, right under the quick buttons (the sleep timer and
  /// the comments, in the player).
  final List<MenuLine> Function()? leadOf;

  /// Lines of the place the menu is in (the player), before the song's info, and what a touch on one does.
  final List<MenuLine> extra;
  final void Function(String value)? onExtra;

  /// Of the dots; 24 when null.
  final double? iconSize;

  @override
  Widget build(BuildContext context) {
    final library = AppScope.of(context).library;
    final room = AppScope.roomOf(context);
    final selection = RowMenuKey.selectionOf(context);
    // A file on this phone has no YouTube artist or album, is not downloaded, has no link and is not to be blocked
    final online = !track.isLocal;
    final albumName = track is MusicTrack ? (track as MusicTrack).album : null;
    final liked = library.isLikedSong(track);
    final hasQueueGroup = onPlayNext != null || onAdd != null;
    List<MenuLine> lines() {
      final lead = leadOf?.call() ?? const <MenuLine>[];
      return [
      // Quick top row (Apple Music iOS 27: Download, Like, Share — borderless icon+label buttons)
      if (online && !kIsWeb)
        ...switch (library.downloadState(track.videoId)) {
          DownloadState.done => [
            MenuLine(
              'undownload',
              CupertinoIcons.arrow_down_circle_fill,
              S.removeDownload,
              short: S.removeDownloadShort,
            ),
          ],
          DownloadState.queued || DownloadState.waiting => [
            MenuLine(
              'none',
              Icons.downloading_rounded,
              S.downloading,
              enabled: false,
              short: S.downloading,
            ),
          ],
          _ => [
            MenuLine(
              'download',
              CupertinoIcons.arrow_down_circle,
              S.download,
              short: S.download,
            ),
          ],
        },
      MenuLine(
        'like',
        liked ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
        liked ? S.unlike : S.like,
        short: liked ? S.unlike : S.like,
      ),
      if (online)
        MenuLine(
          'share',
          CupertinoIcons.share,
          S.shareSong,
          short: S.shareSong,
        ),
      ...lead,
      // Group 1: Add to playlist
      MenuLine(
        'playlist',
        CupertinoIcons.text_badge_plus,
        S.addToPlaylist,
        apart: lead.isNotEmpty,
      ),
      // Where the list lets songs be picked: this one first
      if (selection != null)
        MenuLine('select', CupertinoIcons.checkmark_circle, S.selectMany),
      // Group 2: Queue actions (Play next, Add to queue)
      if (onPlayNext != null)
        MenuLine(
          'next',
          Icons.playlist_play_rounded,
          S.playNext,
          apart: true,
        ),
      if (onAdd != null)
        MenuLine(
          'end',
          CupertinoIcons.list_bullet,
          S.addToQueue,
          apart: onPlayNext == null,
        ),
      // Group 3: Navigation, chat, player extras, song info
      if (online)
        MenuLine(
          'album',
          Icons.album_outlined,
          S.goToAlbum,
          subtitle: albumName,
          apart: true,
        ),
      if (online)
        MenuLine('artist', Icons.person_outline_rounded, S.goToArtist),
      // Only where the room has a chat to send it to
      if (canSendToChat(room, track))
        MenuLine('chat', CupertinoIcons.chat_bubble, S.songSendToChat),
      ...extra,
      MenuLine(
        'info',
        CupertinoIcons.info_circle,
        S.songInfo,
        apart: !online && (hasQueueGroup || extra.isEmpty),
      ),
      // Group 4: Less like this
      if (online)
        MenuLine('blocked', Icons.block_rounded, S.notInterested, apart: true),
      ];
    }

    return SongMenuButton(
      // The row this is in opens it from a right click
      menuKey: RowMenuKey.maybeOf(context),
      track: track,
      iconSize: iconSize,
      lines: lines,
      onSelected: (value) => switch (value) {
        'next' => onPlayNext?.call(),
        'end' => onAdd?.call(),
        'like' => library.toggleLike(track),
        'playlist' => showAddToPlaylist(context, [track]),
        'select' => selection?.start(track),
        'download' => startDownload(context, [track]),
        'undownload' => library.removeDownload(track.videoId),
        'artist' => openArtistOf(context, track),
        'album' => openAlbumOf(context, track),
        'share' => room.shareSong(track),
        'chat' => sendTrackToChat(context, track),
        'info' => showSongInfo(context, track, addedBy: addedBy),
        'blocked' => showNotInterested(context, track),
        _ => onExtra?.call(value),
      },
    );
  }
}
