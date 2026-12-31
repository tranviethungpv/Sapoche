import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'glass.dart';
import 'liquid/glass_surfaces.dart';
import 'liquid/glass_snack_bar.dart';

import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../strings.dart';
import '../../theme/theme.dart';
import '../scope.dart';
import 'motion.dart';
import 'playlist_cover.dart';
import 'text_dialog.dart';

/// What became of songs that went to a playlist: how many are new in it, how many were there already, whether some were
/// left out as it can hold no more, and whether it was [made] for them.
typedef PlaylistAdd = ({int added, int already, bool full, bool made});

/// Asks which playlist [tracks] go into, or offers to make one, and says what happened. Null when nothing did: the sheet
/// was closed, or the library could not be written, which it says itself.
Future<PlaylistAdd?> showAddToPlaylist(BuildContext context, List<Track> tracks) async {
  final library = AppScope.of(context).library;
  final messenger = ScaffoldMessenger.of(context);
  final choice = await showGlassSheet<Object>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    sheetAnimationStyle: Motion.sheet(context),
    builder: (_) => _Picker(playlists: library.playlists, songs: tracks.length),
  );
  if (choice == null) return null;

  /// Reads the playlist to tell the songs that were there from those there was no room for.
  Future<PlaylistAdd> told(int id, String name, {int? added}) async {
    var missing = 0;
    if (added != tracks.length) {
      final there = {
        for (final t in (await library.songsOfPlaylists([id])).single) t.videoId,
      };
      missing = tracks.where((t) => !there.contains(t.videoId)).length;
    }
    final result = (
      added: added ?? tracks.length - missing,
      already: added == null ? 0 : tracks.length - added - missing,
      full: missing > 0,
      made: added == null,
    );
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(GlassSnackBar(content: Text(_words(result, name))));
    return result;
  }

  if (choice is SavedPlaylist) {
    final added = await library.addToPlaylist(choice.id, tracks);
    return added == null ? null : told(choice.id, choice.name, added: added);
  }
  if (!context.mounted) return null;
  final name = await showTextDialog(
    context,
    title: S.newPlaylist,
    hint: S.playlistName,
    maxLength: 60,
  );
  if (name == null || name.isEmpty) return null;
  final id = await library.createPlaylist(name, tracks);
  return id == null ? null : told(id, name);
}

String _words(PlaylistAdd r, String name) => switch (r) {
  (added: 0, full: true, already: _, made: _) => S.playlistFull(name),
  (full: true, added: _, already: _, made: _) => S.addedUntilFull(r.added, name),
  (added: 0, already: _, full: _, made: _) => S.alreadyInPlaylist(name),
  (already: > 0, added: _, full: _, made: _) => S.addedSomeTo(r.added, r.already, name),
  (added: 1, already: _, full: _, made: _) => S.addedToPlaylist(name),
  _ => S.addedSongs(r.added, name),
};

class _Picker extends StatelessWidget {
  const _Picker({required this.playlists, required this.songs});

  final List<SavedPlaylist> playlists;

  /// How many go in.
  final int songs;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 12),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text(
                songs > 1 ? S.addSongCount(songs) : S.addToPlaylist,
                style: theme.titleLarge,
              ),
            ),
            ListTile(
              leading: Glass(
                alone: true,
                borderRadius: BorderRadius.circular(SapocheTheme.artworkRadius),
                child: SizedBox(
                  width: 46,
                  height: 46,
                  child: Icon(CupertinoIcons.add, color: p.primary),
                ),
              ),
              title: Text(S.newPlaylist),
              onTap: () => Navigator.pop(context, 'new'),
            ),
            for (final playlist in playlists)
              ListTile(
                leading: PlaylistCover(thumbs: playlist.thumbs, size: 46),
                title: Text(
                  playlist.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(S.songCount(playlist.count)),
                onTap: () => Navigator.pop(context, playlist),
              ),
          ],
        ),
      ),
    );
  }
}
