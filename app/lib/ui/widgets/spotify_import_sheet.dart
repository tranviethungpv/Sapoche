import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/import/file_import_parser.dart';
import '../../data/import/playlist_import.dart';
import '../../data/import/spotify_client.dart';
import '../../data/import/track_matcher.dart';
import '../../data/library_controller.dart';
import '../../data/models.dart';
import '../../data/music_models.dart';
import '../../format.dart';
import '../../strings.dart';
import '../scope.dart';
import 'artwork.dart';
import 'liquid/glass_surfaces.dart';
import 'motion.dart';

/// Opens the Spotify playlist import & review bottom sheet (B3).
Future<void> showSpotifyImportSheet(
  BuildContext context, {
  required SpotifyLink link,
  required LibraryController library,
  required void Function(int playlistId) onSaved,
}) async {
  final room = AppScope.roomOf(context);
  final music = AppScope.of(context).music;
  final controller = PlaylistImportController(
    spotify: SpotifyClient(
      serverUrl: room.serverAddress,
      roomKey: room.roomKeyForProxy,
    ),
    search: music.search,
    createPlaylist: (name, tracks) => library.createPlaylist(name, tracks),
    seedTaste: library.seedTasteFromTracks,
  );
  unawaited(controller.startSpotify(link));
  await _openImportModal(context, controller, onSaved);
}

/// Opens the playlist import & review sheet for a CSV/JSON/TXT file (B4).
Future<bool> showFileImportSheet(
  BuildContext context, {
  required String fileName,
  required String content,
  required LibraryController library,
  required void Function(int playlistId) onSaved,
}) async {
  final playlists = FileImportParser.parse(content, fileName: fileName);
  if (playlists.isEmpty) return false;
  var chosen = playlists.first;
  if (playlists.length > 1) {
    final picked = await showGlassSheet<ImportFilePlaylist>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      sheetAnimationStyle: Motion.sheet(context),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(S.choosePlaylistToImport, style: Theme.of(ctx).textTheme.titleMedium),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final pl in playlists)
                    ListTile(
                      title: Text(pl.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(S.songCount(pl.tracks.length)),
                      onTap: () => Navigator.of(ctx).pop(pl),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (picked == null || !context.mounted) return true;
    chosen = picked;
  }
  final room = AppScope.roomOf(context);
  final music = AppScope.of(context).music;
  final controller = PlaylistImportController(
    spotify: SpotifyClient(
      serverUrl: room.serverAddress,
      roomKey: room.roomKeyForProxy,
    ),
    search: music.search,
    createPlaylist: (name, tracks) => library.createPlaylist(name, tracks),
    seedTaste: library.seedTasteFromTracks,
  );
  unawaited(controller.startTracks(chosen.name, chosen.tracks));
  await _openImportModal(context, controller, onSaved);
  return true;
}

Future<void> _openImportModal(
  BuildContext context,
  PlaylistImportController controller,
  void Function(int playlistId) onSaved,
) async {
  final room = AppScope.roomOf(context);
  final music = AppScope.of(context).music;
  await showGlassSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    sheetAnimationStyle: Motion.sheet(context),
    builder: (ctx) => _SpotifyImportSheet(
      controller: controller,
      onPreview: (track) {
        final t = Track(
          videoId: track.videoId,
          title: track.title,
          artist: track.artist,
          thumb: track.thumb,
          durMs: track.durMs,
          explicit: track.explicit,
          year: track.year,
        );
        unawaited(room.playSong(t));
      },
      onManualSearch: (query) => music.search(query, songs: true),
      onSaved: (id) {
        Navigator.of(ctx).pop();
        onSaved(id);
      },
    ),
  );
  controller.dispose();
}

class _SpotifyImportSheet extends StatelessWidget {
  const _SpotifyImportSheet({
    required this.controller,
    required this.onPreview,
    required this.onManualSearch,
    required this.onSaved,
  });

  final PlaylistImportController controller;
  final void Function(MusicTrack track) onPreview;
  final Future<List<MusicTrack>> Function(String query) onManualSearch;
  final void Function(int playlistId) onSaved;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final phase = controller.phase;
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.85,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  controller.title.isEmpty ? S.importFromLink : controller.title,
                  style: tt.titleLarge,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 8),
                if (phase == ImportPhase.reading) ...[
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: Text(S.spotifyReading, style: tt.bodyMedium)),
                    ],
                  ),
                  const SizedBox(height: 24),
                ] else if (phase == ImportPhase.failed) ...[
                  const SizedBox(height: 8),
                  Text(
                    controller.error == 'empty' ? S.importEmpty : S.spotifyReadFailed,
                    style: tt.bodyMedium?.copyWith(color: cs.error),
                  ),
                  const SizedBox(height: 16),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(S.close),
                    ),
                  ),
                ] else if (phase == ImportPhase.matching) ...[
                  Text(
                    S.spotifyMatching(controller.processed, controller.totalToMatch),
                    style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 10),
                  LinearProgressIndicator(
                    value: controller.totalToMatch > 0
                        ? controller.processed / controller.totalToMatch
                        : null,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  if (controller.moreUnreadable > 0) ...[
                    const SizedBox(height: 10),
                    Text(
                      S.spotifyMoreUnreadable(controller.moreUnreadable),
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                  const SizedBox(height: 20),
                ] else if (phase == ImportPhase.review || phase == ImportPhase.saving) ...[
                  Text(
                    S.spotifySummary(
                      controller.sureCount,
                      controller.reviewCount,
                      controller.missingCount,
                    ),
                    style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                  ),
                  if (controller.moreUnreadable > 0) ...[
                    const SizedBox(height: 6),
                    Text(
                      S.spotifyMoreUnreadable(controller.moreUnreadable),
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Flexible(
                    child: _ReviewList(
                      results: controller.results,
                      onPreview: onPreview,
                      onPick: (index) => _openCandidatePicker(context, index),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: phase == ImportPhase.saving || controller.selectedCount == 0
                        ? null
                        : () async {
                            final id = await controller.savePlaylist();
                            if (id != null) onSaved(id);
                          },
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    child: phase == ImportPhase.saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(S.spotifySavePlaylist(controller.selectedCount)),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _openCandidatePicker(BuildContext context, int index) async {
    final row = controller.results[index];
    await showGlassSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      sheetAnimationStyle: Motion.sheet(context),
      builder: (ctx) => _CandidatePickerSheet(
        row: row,
        onPreview: onPreview,
        onManualSearch: onManualSearch,
        onSelected: (track) {
          controller.pickCandidate(index, track);
          Navigator.of(ctx).pop();
        },
      ),
    );
  }
}

class _ReviewList extends StatelessWidget {
  const _ReviewList({
    required this.results,
    required this.onPreview,
    required this.onPick,
  });

  final List<ImportMatchResult> results;
  final void Function(MusicTrack track) onPreview;
  final void Function(int index) onPick;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    // Surface review & missing rows first, then sure matches
    final indices = [
      for (var i = 0; i < results.length; i++)
        if (results[i].status != MatchStatus.sure) i,
      for (var i = 0; i < results.length; i++)
        if (results[i].status == MatchStatus.sure) i,
    ];
    return ListView.separated(
      shrinkWrap: true,
      itemCount: indices.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, pos) {
        final idx = indices[pos];
        final row = results[idx];
        final chosen = row.chosen;
        final badge = switch (row.status) {
          MatchStatus.sure => null,
          MatchStatus.review => S.spotifyToCheck,
          MatchStatus.missing => S.spotifyNotFound,
        };
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          leading: Artwork(url: chosen?.thumb, size: 44, radius: 8),
          title: Text(
            row.seed.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            chosen != null
                ? '${chosen.title} · ${chosen.artist}'
                : (row.seed.artists.isNotEmpty ? row.seed.artists.join(', ') : S.spotifyNotFound),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tt.bodySmall?.copyWith(
              color: chosen == null ? cs.error : cs.onSurfaceVariant,
            ),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (badge != null)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Text(
                    badge,
                    style: tt.labelSmall?.copyWith(
                      color: row.status == MatchStatus.missing ? cs.error : cs.primary,
                    ),
                  ),
                ),
              if (chosen != null)
                IconButton(
                  icon: const Icon(Icons.play_arrow_rounded),
                  tooltip: S.spotifyPreview,
                  onPressed: () => onPreview(chosen),
                ),
            ],
          ),
          onTap: () => onPick(idx),
        );
      },
    );
  }
}

class _CandidatePickerSheet extends StatefulWidget {
  const _CandidatePickerSheet({
    required this.row,
    required this.onPreview,
    required this.onManualSearch,
    required this.onSelected,
  });

  final ImportMatchResult row;
  final void Function(MusicTrack track) onPreview;
  final Future<List<MusicTrack>> Function(String query) onManualSearch;
  final void Function(MusicTrack? track) onSelected;

  @override
  State<_CandidatePickerSheet> createState() => _CandidatePickerSheetState();
}

class _CandidatePickerSheetState extends State<_CandidatePickerSheet> {
  late final TextEditingController _query = TextEditingController(
    text: '${widget.row.seed.title} ${widget.row.seed.artists.firstOrNull ?? ''}'.trim(),
  );
  List<MusicTrack>? _manual;
  var _searching = false;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _query.text.trim();
    if (q.isEmpty) return;
    setState(() => _searching = true);
    try {
      final hits = await widget.onManualSearch(q);
      if (mounted) setState(() => _manual = hits.take(6).toList());
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tracks = _manual ?? [for (final c in widget.row.candidates) c.track];
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(S.spotifyChooseMatch, style: tt.titleMedium),
          const SizedBox(height: 4),
          Text(
            '${widget.row.seed.title} · ${widget.row.seed.artists.join(', ')}',
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _query,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _search(),
                  decoration: InputDecoration(
                    hintText: S.spotifySearchManually,
                    isDense: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                onPressed: _searching ? null : _search,
                tooltip: S.spotifySearchManually,
                icon: _searching
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.search_rounded),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final t in tracks)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    leading: Artwork(url: t.thumb, size: 42, radius: 8),
                    title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(
                      '${t.artist} · ${formatDuration(t.durMs)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.play_arrow_rounded),
                      tooltip: S.spotifyPreview,
                      onPressed: () => widget.onPreview(t),
                    ),
                    onTap: () => widget.onSelected(t),
                  ),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  leading: const Icon(Icons.close_rounded),
                  title: Text(S.spotifySkipTrack),
                  onTap: () => widget.onSelected(null),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
