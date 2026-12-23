import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'widgets/liquid/glass_field.dart';
import 'widgets/liquid/glass_surfaces.dart';
import 'widgets/liquid/glass_snack_bar.dart';

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_log.dart';
import '../data/app_settings.dart';
import '../data/import/spotify_client.dart';
import '../data/library_controller.dart';
import '../format.dart';
import '../data/models.dart';
import '../strings.dart';
import 'recap/recap_page.dart';
import 'recap/recap_top_page.dart';
import '../theme/theme.dart';
import 'account_menu.dart';
import 'collection_screen.dart';
import 'home_shell.dart';
import 'scope.dart';
import 'widgets/artwork.dart' show barlessThumbnail;
import 'widgets/cover_header.dart';
import 'widgets/delete_background.dart';
import 'widgets/download_actions.dart';
import 'widgets/downloads_header.dart';
import 'widgets/folder_cover.dart';
import 'widgets/folder_sheets.dart';
import 'widgets/menu_lines.dart';
import 'widgets/offline_button.dart';
import 'widgets/on_screen.dart';
import 'widgets/spotify_import_sheet.dart';
import 'widgets/library_lost_notice.dart';
import 'widgets/sync_card.dart';
import 'widgets/page_width.dart';
import 'widgets/play_actions.dart';
import 'widgets/play_row.dart';
import 'widgets/player_backdrop.dart';
import 'widgets/playlist_cover.dart';
import 'widgets/queue_actions.dart';
import 'widgets/root_title.dart';
import 'widgets/scroll_edge.dart';
import 'widgets/text_dialog.dart';
import 'widgets/track_menu.dart';
import 'widgets/track_tile.dart';
import 'widgets/motion.dart';
import 'widgets/focus_nav.dart';
import 'widgets/glass.dart';
import 'widgets/row_chevron.dart';

/// What a person keeps: liked songs, what they heard lately, and their playlists. Opening one puts its page
/// over the tab, as the page of an album is, with a way back.
/// What the sidebar of a wide screen asks the library to open: [liked], [downloaded], [local] or the id of a playlist (never
/// negative). Set to a value to ask, and the page forgets it once it has been shown.
class LibraryRequests extends ValueNotifier<int?> {
  LibraryRequests() : super(null);

  static const liked = -1;
  static const downloaded = -2;
  static const local = -3;
  static const recent = -4;
}

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key, this.requests});

  final LibraryRequests? requests;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

sealed class _Open {
  const _Open();
}

class _Liked extends _Open {
  const _Liked();
}

class _Recent extends _Open {
  const _Recent();
}

class _Downloaded extends _Open {
  const _Downloaded();
}

class _Local extends _Open {
  const _Local();
}

class _Playlist extends _Open {
  const _Playlist(this.id);
  final int id;
}

class _Folder extends _Open {
  const _Folder(this.id);
  final int id;
}

class _LibraryPageState extends State<LibraryPage> {
  Widget? _made;
  (int, String)? _madeAt;

  @override
  void initState() {
    super.initState();
    widget.requests?.addListener(_onRequest);
  }

  @override
  void didUpdateWidget(LibraryPage old) {
    super.didUpdateWidget(old);
    if (old.requests != widget.requests) {
      old.requests?.removeListener(_onRequest);
      widget.requests?.addListener(_onRequest);
    }
  }

  @override
  void dispose() {
    widget.requests?.removeListener(_onRequest);
    super.dispose();
  }

  void _onRequest() {
    final request = widget.requests?.value;
    if (request == null) return;
    widget.requests!.value = null;
    _show(switch (request) {
      LibraryRequests.liked => const _Liked(),
      LibraryRequests.downloaded => const _Downloaded(),
      LibraryRequests.local => const _Local(),
      LibraryRequests.recent => const _Recent(),
      final id => _Playlist(id),
    });
  }

  void _show(_Open value) {
    if (!mounted) return;
    _openScreen(context, value);
  }

  @override
  Widget build(BuildContext context) {
    final library = AppScope.of(context).library;
    // The list starts below the status bar and scrolls up under it, to its glass edge
    return SafeArea(
      top: false,
      bottom: false,
      child: ListenableBuilder(
        listenable: library,
        builder: (context, _) {
          // Drawing the page costs most of 100 ms on a slow phone with a few hundred songs, and the library tells of
          // changes often: while the tab is not showing (or a list is open over it) the page waits, and when it shows
          // again it is drawn anew only if the library or the language changed
          final now = (library.revision, S.current);
          if (_made != null &&
              (isCovered(context) || now == _madeAt)) {
            return _made!;
          }
          _madeAt = now;
          return _made = _Overview(library: library, onOpen: _show);
        },
      ),
    );
  }
}

void _openScreen(BuildContext context, _Open value) {
  if (value is _Playlist) AppScope.of(context).library.openPlaylist(value.id);
  // A message still showing would be drawn by the new page too, and the two would fight over it
  ScaffoldMessenger.of(context).removeCurrentSnackBar();
  TabNavigation.push(
    context,
    MaterialPageRoute<void>(
      // The sidebar lights the row of a list that it has one for
      settings: RouteSettings(
        name: switch (value) {
          _Liked() => Where.library(LibraryRequests.liked),
          _Downloaded() => Where.library(LibraryRequests.downloaded),
          _Local() => Where.library(LibraryRequests.local),
          _Recent() => Where.library(LibraryRequests.recent),
          _Playlist(:final id) => Where.library(id),
          _ => null,
        },
      ),
      builder: (_) => _LibraryScreen(open: value),
    ),
  );
}

/// Opens the recently played list over the tab that is showing, from outside the library.
void openRecent(BuildContext context) => _openScreen(context, const _Recent());

/// Opens one list of the library over the tab that is showing, from outside the library: the liked songs
/// ([LibraryRequests.liked]), the downloads ([LibraryRequests.downloaded]) or the playlist with that id.
void openLibrarySpot(BuildContext context, int spot) =>
    _openScreen(context, switch (spot) {
      LibraryRequests.liked => const _Liked(),
      LibraryRequests.downloaded => const _Downloaded(),
      LibraryRequests.local => const _Local(),
      LibraryRequests.recent => const _Recent(),
      final id => _Playlist(id),
    });

/// Opens a folder of playlists of the library over the tab that is showing, from outside the library (Search).
void openLibraryFolder(BuildContext context, int id) =>
    _openScreen(context, _Folder(id));

/// The page of one list of the library.
class _LibraryScreen extends StatelessWidget {
  const _LibraryScreen({required this.open});

  final _Open open;

  @override
  Widget build(BuildContext context) {
    final library = AppScope.of(context).library;
    return ListenableBuilder(
      listenable: Listenable.merge([library, library.downloadNews]),
      builder: (context, _) => switch (open) {
        _Liked() => _TrackList(
          title: S.likedSongs,
          tracks: library.liked,
          emptyTitle: S.noLikedTitle,
          emptyBody: S.noLikedBody,
          compactHead: true,
          cover: (side) => _IconTile(
            CupertinoIcons.heart_fill,
            size: side,
            radius: 16,
            iconSize: side * 0.4,
          ),
          download: library.liked.isEmpty || kIsWeb
              ? null
              : DownloadAllButton(
                  tracks: library.liked,
                  onPressed: () => startDownload(context, library.liked),
                ),
          menu: [
            if (library.liked.isNotEmpty && !kIsWeb)
              _MenuAction(CupertinoIcons.arrow_down_circle, S.downloadAll,
                () => startDownload(context, library.liked),
              ),
          ],
        ),
        _Downloaded() => _TrackList(
          title: S.downloadedSongs,
          // Only what is on the phone is a song to play; the rest is told by the header
          tracks: [for (final d in library.downloaded) d.track],
          subtitles: [
            for (final d in library.downloaded)
              '${d.track.artist} · ${formatBytes(d.bytes)}',
          ],
          compactHead: true,
          cover: (side) => _IconTile(
            CupertinoIcons.arrow_down_circle_fill,
            size: side,
            radius: 16,
            iconSize: side * 0.4,
          ),
          emptyTitle: S.noDownloadsTitle,
          emptyBody: S.noDownloadsBody,
          filterBar: DownloadsHeader(library: library),
          menu: [
            if (library.downloads.isNotEmpty)
              _MenuAction(CupertinoIcons.delete, S.deleteAll,
                () => _confirmDeleteDownloads(context, library),
              ),
          ],
        ),
        _Recent() => _TrackList(
          title: S.recentlyPlayed,
          tracks: [for (final e in library.recent) e.track],
          emptyTitle: S.noRecentTitle,
          emptyBody: S.noRecentBody,
          subtitles: [
            for (final e in library.recent)
              '${e.track.artist} · ${S.ago(DateTime.now().difference(e.at))}',
          ],
          compactHead: true,
          cover: (side) => _IconTile(
            CupertinoIcons.clock,
            size: side,
            radius: 16,
            iconSize: side * 0.4,
          ),
          menu: [
            if (library.recent.isNotEmpty)
              _MenuAction(Icons.delete_sweep_outlined, S.clearHistory,
                () => _confirmClear(context, library),
              ),
          ],
        ),
        _Local() => const _LocalPage(),
        _Playlist(:final id) => _PlaylistPage(library: library, id: id),
        _Folder(:final id) => _FolderPage(library: library, id: id),
      },
    );
  }

  Future<void> _confirmDeleteDownloads(
    BuildContext context,
    LibraryController library,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      animationStyle: Motion.dialog(context),
      builder: (context) => GlassAlertDialog(
        content: Text(S.deleteDownloadsQuestion),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(S.cancel),
          ),
          DestructiveAction(child: TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(S.delete),
          )),
        ],
      ),
    );
    if (ok == true) library.clearDownloads();
  }

  Future<void> _confirmClear(
    BuildContext context,
    LibraryController library,
  ) async {
    // The statistics of the listening go with the history unless the person keeps them
    var alsoRecap = true;
    final ok = await showDialog<bool>(
      context: context,
      animationStyle: Motion.dialog(context),
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => GlassAlertDialog(
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(S.clearHistoryQuestion),
              const SizedBox(height: 8),
              CheckboxListTile(
                key: const ValueKey('clear-recap-too'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(S.recapClearAlso),
                value: alsoRecap,
                onChanged: (on) => setState(() => alsoRecap = on ?? true),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(S.cancel),
            ),
            DestructiveAction(child: TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(S.clear),
            )),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await library.clearHistory();
    if (alsoRecap) await library.clearRecap();
  }
}

class _Overview extends StatelessWidget {
  const _Overview({required this.library, required this.onOpen});

  final LibraryController library;
  final ValueChanged<_Open> onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final p = context.palette;
    final top = ScrollEdge.topOf(context);
    final account = HomeShell.accountOnPagesOf(context);
    // New playlist and Edit side by side in one capsule, and the account beside it, as the navigation bar of the
    // Library of Apple Music iOS 27 has them: they stay at the top while the page scrolls under them, so the capsule
    // is live glass (a pinned top button, docs/systems/ui.md); the large title scrolls away with the page. One layer
    // for the two: each piece of glass with a layer of its own reads the whole screen back again every frame
    final actions = GlassLayer(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _HeaderActions(
            children: [
              _addButton(context, library),
              IconButton(
                key: const ValueKey('library-edit'),
                onPressed: () => _editRows(context, library),
                tooltip: S.editLibrary,
                icon: Icon(CupertinoIcons.text_badge_checkmark, color: p.text),
              ),
            ],
          ),
          // On glass too: an avatar with no picture is a ring, through which the rows passing under it would show
          if (account) ...[
            const SizedBox(width: 4),
            Glass(
              alone: true,
              live: true,
              pinned: true,
              borderRadius: BorderRadius.circular(24),
              child: const AccountButton(),
            ),
          ],
        ],
      ),
    );
    return ScrollEdge(
      child: Stack(
        children: [
          RootTitle(
            title: S.tabLibrary,
            // The pill of making and choosing, and the avatar beside it where the page has it
            end: HomeShell.accountOnPagesOf(context) ? 172 : 128,
            child: ListView(
            padding: EdgeInsets.only(
              top: top,
              bottom: HomeShell.bottomInsetOf(context),
            ),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(S.tabLibrary, style: theme.headlineLarge),
                    ),
                    // The room of the buttons pinned over this row, so that a long title stops before them
                    SizedBox(width: account ? 148 : 96, height: 48),
                  ],
                ),
              ),
              const LibraryLostNotice(),
              const SyncCard(),
              // Redrawn when the rows are edited, which the library does not tell
              ListenableBuilder(
                listenable: AppScope.of(context).settings,
                builder: (context, _) =>
                    Column(children: _navRows(context, library)),
              ),
              if (library.folders.isNotEmpty ||
                  library.loosePlaylists.isNotEmpty)
                _RecentlyAddedGrid(
                  library: library,
                  folders: library.folders,
                  playlists: library.loosePlaylists,
                  onOpen: onOpen,
                )
              else ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 22, 16, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(S.playlists, style: theme.titleLarge),
                      ),
                    ],
                  ),
                ),
                // Nothing under the heading would read as a page that did not load
                Padding(
                  padding: const EdgeInsets.fromLTRB(36, 24, 36, 0),
                  child: Column(
                    children: [
                      Text(S.noPlaylistsTitle, style: theme.titleMedium),
                      const SizedBox(height: 6),
                      Text(
                        S.noPlaylistsBody,
                        textAlign: TextAlign.center,
                        style: theme.bodyMedium?.copyWith(
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 14),
                      FilledButton(
                        onPressed: () => _create(context, library),
                        child: Text(S.newPlaylist),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          )),
          Positioned(top: top + 18, right: 16, child: actions),
        ],
      ),
    );
  }

  /// The rows at the top this device can offer, in the order of a new install: a browser keeps no downloads, and the
  /// music on the phone is there once it was switched on.
  static List<String> _rowIds(LibraryController library) => [
    'liked',
    'recent',
    'recap',
    'top',
    if (!kIsWeb) 'downloaded',
    if (library.localStatus.enabled) 'local',
  ];

  List<Widget> _navRows(BuildContext context, LibraryController library) {
    final settings = AppScope.of(context).settings;
    final shown = [
      for (final row in settings.libraryRows(_rowIds(library)))
        if (row.shown) row.id,
    ];
    return [
      for (final (i, id) in shown.indexed)
        _navRow(library, id, divider: i < shown.length - 1),
    ];
  }

  Widget _navRow(
    LibraryController library,
    String id, {
    required bool divider,
  }) {
    final (icon, title) = libraryRowLook(id);
    return switch (id) {
      'liked' => _LibraryNavRow(
        icon: icon,
        title: title,
        count: S.songCount(library.liked.length),
        divider: divider,
        onTap: () => onOpen(const _Liked()),
      ),
      'recent' => _LibraryNavRow(
        icon: icon,
        title: title,
        count: S.songCount(library.recent.length),
        divider: divider,
        onTap: () => onOpen(const _Recent()),
      ),
      'recap' => Builder(
        builder: (context) => _LibraryNavRow(
          key: const ValueKey('recap-row'),
          icon: icon,
          title: title,
          divider: divider,
          onTap: () => openRecap(context),
        ),
      ),
      'top' => Builder(
        builder: (context) => _LibraryNavRow(
          key: const ValueKey('recap-top-row'),
          icon: icon,
          title: title,
          divider: divider,
          onTap: () => openRecapTop(context),
        ),
      ),
      // The count is told by the list of downloads, which does not tell the library
      'downloaded' => ValueListenableBuilder(
        valueListenable: library.downloadList,
        builder: (context, downloads, _) => _LibraryNavRow(
          icon: icon,
          title: title,
          count: S.songCount(
            downloads.where((d) => d.state == DownloadState.done).length,
          ),
          divider: divider,
          onTap: () => onOpen(const _Downloaded()),
        ),
      ),
      _ => _LibraryNavRow(
        icon: icon,
        title: title,
        count: library.localStatus.access == LocalAccess.granted
            ? S.songCount(library.localStatus.count)
            : null,
        divider: divider,
        onTap: () => onOpen(const _Local()),
      ),
    };
  }

  Future<void> _editRows(BuildContext context, LibraryController library) =>
      showGlassSheet<void>(
        useRootNavigator: true,
        context: context,
        isScrollControlled: true,
        sheetAnimationStyle: Motion.sheet(context),
        builder: (_) => _EditRowsSheet(
          settings: AppScope.of(context).settings,
          ids: _rowIds(library),
        ),
      );

  Widget _addButton(BuildContext context, LibraryController library) =>
      PopupMenuButton<String>(
        key: const ValueKey('library-add'),
        useRootNavigator: true,
        popUpAnimationStyle: Motion.dialog(context),
        icon: Icon(CupertinoIcons.text_badge_plus, color: context.palette.text),
        tooltip: S.newPlaylist,
        onSelected: (value) => switch (value) {
          'new' => _create(context, library),
          'folder' => _createFolder(context, library),
          'importFile' => _importFile(context, library),
          _ => _import(context, library),
        },
        itemBuilder: (context) => glassMenu(
          popupLines([
            MenuLine('new', CupertinoIcons.text_badge_plus, S.newPlaylist),
            MenuLine('folder', Icons.create_new_folder_outlined, S.newFolder),
            MenuLine('import', Icons.link_rounded, S.importFromLink),
            MenuLine('importFile', Icons.upload_file_outlined, S.importFromFile),
          ]),
        ),
      );

  Future<void> _create(BuildContext context, LibraryController library) async {
    final name = await showTextDialog(
      context,
      title: S.newPlaylist,
      hint: S.playlistName,
      maxLength: 60,
    );
    if (name == null || name.isEmpty) return;
    final id = await library.createPlaylist(name);
    if (id != null) onOpen(_Playlist(id));
  }

  Future<void> _createFolder(
    BuildContext context,
    LibraryController library,
  ) async {
    final name = await showTextDialog(
      context,
      title: S.newFolder,
      hint: S.folderName,
      maxLength: 60,
    );
    if (name == null || name.isEmpty) return;
    final id = await library.createFolder(name);
    if (id != null) onOpen(_Folder(id));
  }

  /// Makes a playlist out of a YouTube link: the songs of a playlist, or the one song of a video.
  Future<void> _import(BuildContext context, LibraryController library) async {
    final room = AppScope.roomOf(context);
    final messenger = ScaffoldMessenger.of(context);
    final text = await showTextDialog(
      context,
      title: S.importFromLink,
      hint: S.importHint,
      maxLength: 300,
      capitalization: TextCapitalization.none,
    );
    if (text == null || text.isEmpty) return;
    final spotify = SpotifyLink.parse(text);
    if (spotify != null) {
      if (!context.mounted) return;
      await showSpotifyImportSheet(
        context,
        link: spotify,
        library: library,
        onSaved: (id) => onOpen(_Playlist(id)),
      );
      return;
    }
    void say(String message) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(GlassSnackBar(content: Text(message)));
    final LinkResult? link;
    try {
      link = await room.lookup(text);
    } on Object {
      return say(S.importFailed);
    }
    if (link == null) return say(S.importFailed);
    if (link.tracks.isEmpty) return say(S.importEmpty);
    final id = await library.createPlaylist(
      link.playlistTitle ?? link.tracks.first.title,
      link.tracks,
    );
    if (id != null) onOpen(_Playlist(id));
  }

  /// Imports a playlist from a CSV, Spotify JSON, or TXT file (B4).
  Future<void> _importFile(BuildContext context, LibraryController library) async {
    final room = AppScope.roomOf(context);
    final messenger = ScaffoldMessenger.of(context);
    final picked = await room.pickTextFile();
    if (picked == null || !context.mounted) return;
    final ok = await showFileImportSheet(
      context,
      fileName: picked.name,
      content: picked.text,
      library: library,
      onSaved: (id) => onOpen(_Playlist(id)),
    );
    if (!ok && context.mounted) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(GlassSnackBar(content: Text(S.importFileFailed)));
    }
  }
}

/// The icon and the name of a row at the top of the Library, by its id (see `_Overview._rowIds`).
(IconData, String) libraryRowLook(String id) => switch (id) {
  'liked' => (CupertinoIcons.heart, S.likedSongs),
  'recent' => (CupertinoIcons.clock, S.recentlyPlayed),
  'recap' => (Icons.insights_outlined, S.recapTitle),
  'top' => (Icons.emoji_events_outlined, S.recapTopTitle(DateTime.now().year)),
  'downloaded' => (CupertinoIcons.arrow_down_circle, S.downloadedSongs),
  _ => (CupertinoIcons.device_phone_portrait, S.localMusic),
};

/// Buttons side by side in one capsule at the top of the Library (New playlist, Edit), as Apple Music iOS 27 groups
/// them in its navigation bar. It stays where it is while the page scrolls under it, so it is live glass that bends
/// what passes under it, as the other pinned top buttons are.
class _HeaderActions extends StatelessWidget {
  const _HeaderActions({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Glass(
    alone: true,
    live: true,
    pinned: true,
    borderRadius: BorderRadius.circular(24),
    child: Row(mainAxisSize: MainAxisSize.min, children: children),
  );
}

/// Edit for the rows at the top of the Library: a tick shows or hides one, the handle drags it to its place. Where
/// nothing can drag (a TV's remote) each row has Move up and Move down instead. What is changed is kept at once.
class _EditRowsSheet extends StatefulWidget {
  const _EditRowsSheet({required this.settings, required this.ids});

  final AppSettings settings;
  final List<String> ids;

  @override
  State<_EditRowsSheet> createState() => _EditRowsSheetState();
}

class _EditRowsSheetState extends State<_EditRowsSheet> {
  late List<({String id, bool shown})> _rows = widget.settings.libraryRows(
    widget.ids,
  );
  /// The rows as they were when the sheet opened, to tell in the diary whether anything changed.
  late final String _before;

  @override
  void initState() {
    super.initState();
    _before = _describe(_rows);
  }

  static String _describe(List<({String id, bool shown})> rows) =>
      [for (final r in rows) r.shown ? r.id : '-${r.id}'].join(',');

  void _keep(List<({String id, bool shown})> rows) {
    setState(() => _rows = rows);
    widget.settings.keepLibraryRows(rows);
  }

  void _move(int from, int to) {
    final rows = [..._rows];
    final row = rows.removeAt(from);
    rows.insert(to, row);
    _keep(rows);
  }

  @override
  void dispose() {
    final after = _describe(_rows);
    // Which rows and in what order: names of the app's own rows, nothing of the person's
    if (after != _before) AppLog.k('library', 'rows edited: $after');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final keys = HomeShell.isTv(context);
    Widget row(int i) {
      final r = _rows[i];
      final (icon, title) = libraryRowLook(r.id);
      return Material(
        key: ValueKey('edit-row-${r.id}'),
        type: MaterialType.transparency,
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                checked: r.shown,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _keep([
                    for (final (j, other) in _rows.indexed)
                      j == i ? (id: other.id, shown: !other.shown) : other,
                  ]),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 52),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          Icon(
                            r.shown
                                ? CupertinoIcons.checkmark_circle_fill
                                : CupertinoIcons.circle,
                            color: r.shown ? p.primary : p.textTertiary,
                          ),
                          const SizedBox(width: 14),
                          Icon(icon, size: 22, color: p.primary),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.bodyLarge,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (keys) ...[
              IconButton(
                onPressed: i == 0 ? null : () => _move(i, i - 1),
                tooltip: S.moveUp,
                icon: const Icon(CupertinoIcons.arrow_up),
              ),
              IconButton(
                onPressed: i == _rows.length - 1 ? null : () => _move(i, i + 1),
                tooltip: S.moveDown,
                icon: const Icon(CupertinoIcons.arrow_down),
              ),
            ] else
              ReorderableDragStartListener(
                index: i,
                child: SizedBox.square(
                  dimension: 48,
                  child: Icon(
                    CupertinoIcons.line_horizontal_3,
                    color: p.textTertiary,
                    semanticLabel: S.moveUp,
                  ),
                ),
              ),
          ],
        ),
      );
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(S.editLibrary, style: theme.headlineSmall),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(S.done),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8, bottom: 8),
              child: Text(
                keys ? S.editLibraryHintKeys : S.editLibraryHint,
                style: theme.bodyMedium?.copyWith(color: p.textSecondary),
              ),
            ),
            Flexible(
              child: ReorderableListView.builder(
                shrinkWrap: true,
                buildDefaultDragHandles: false,
                itemCount: _rows.length,
                onReorderItem: _move,
                itemBuilder: (context, i) => row(i),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A single-line library row in the layout of Apple Music iOS 27.2 (no box behind the icon, title on the left, optional
/// count on the right in secondary text, a trailing chevron), with the icon in Sapoche's pink where Apple's is black:
/// the same accent as the glyphs of the sidebar and of Settings.
class _LibraryNavRow extends StatelessWidget {
  const _LibraryNavRow({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.count,
    this.divider = true,
  });

  final IconData icon;
  final String title;
  final String? count;
  final VoidCallback onTap;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final hasCount = count != null && count!.isNotEmpty;
    // At very large accessibility text sizes, stack the count under the title so neither overflows or truncates
    final stackCount =
        hasCount && MediaQuery.textScalerOf(context).scale(14) > 22;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 50),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Row(
                children: [
                  Icon(icon, size: 22, color: p.primary),
                  const SizedBox(width: 14),
                  Expanded(
                    child: stackCount
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.bodyLarge,
                              ),
                              Text(
                                count!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.bodyMedium?.copyWith(
                                  color: p.textSecondary,
                                ),
                              ),
                            ],
                          )
                        : Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.bodyLarge,
                          ),
                  ),
                  if (hasCount && !stackCount) ...[
                    const SizedBox(width: 8),
                    Flexible(
                      flex: 0,
                      child: Text(
                        count!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.bodyMedium?.copyWith(
                          color: p.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                  ],
                  const RowChevron(),
                ],
              ),
            ),
          ),
        ),
        if (divider)
          const Divider(height: 1, indent: 56, endIndent: 20),
      ],
    );
  }
}

/// Two-column cover grid (3-4 columns on wider screens) of saved folders and playlists in the library,
/// matching Apple Music's "Recently Added" shelf; hidden when the library has no playlists or folders.
class _RecentlyAddedGrid extends StatelessWidget {
  const _RecentlyAddedGrid({
    required this.library,
    required this.folders,
    required this.playlists,
    required this.onOpen,
  });

  final LibraryController library;
  final List<PlaylistFolder> folders;
  final List<SavedPlaylist> playlists;
  final ValueChanged<_Open> onOpen;

  static const _gap = 14.0;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    Widget card({
      required Key key,
      required Widget cover,
      required String title,
      required String subtitle,
      required bool kept,
      required VoidCallback onTap,
      required double width,
    }) => SizedBox(
      width: width,
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            cover,
            const SizedBox(height: 6),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.titleSmall,
            ),
            Row(
              children: [
                if (kept)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Icon(
                      CupertinoIcons.arrow_down_circle_fill,
                      size: 13,
                      color: p.primary,
                      semanticLabel: S.downloadedSongs,
                    ),
                  ),
                Expanded(
                  child: Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.bodySmall?.copyWith(color: p.textSecondary),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    return Column(
      key: const ValueKey('library-recently-added'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 16, 10),
          child: Row(
            children: [
              Expanded(child: Text(S.recentlyAdded, style: theme.titleLarge)),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: LayoutBuilder(
            builder: (context, box) {
              final columns = box.maxWidth >= 900
                  ? 4
                  : box.maxWidth >= 600
                  ? 3
                  : 2;
              final tileWidth = (box.maxWidth - _gap * (columns - 1)) / columns;
              return Wrap(
                spacing: _gap,
                runSpacing: 16,
                children: [
                  for (final folder in folders)
                    card(
                      key: ValueKey('recent-folder-${folder.id}'),
                      width: tileWidth,
                      cover: FolderCover(
                        thumbs: _folderThumbs(library.playlistsIn(folder.id)),
                        size: tileWidth,
                        radius: 12,
                      ),
                      title: folder.name,
                      subtitle: _folderSummary(library.playlistsIn(folder.id)),
                      kept: folder.offline,
                      onTap: () => onOpen(_Folder(folder.id)),
                    ),
                  for (final playlist in playlists)
                    card(
                      key: ValueKey('recent-grid-${playlist.id}'),
                      width: tileWidth,
                      cover: PlaylistCover(
                        thumbs: playlist.thumbs,
                        size: tileWidth,
                        radius: 12,
                      ),
                      title: playlist.name,
                      subtitle: S.songCount(playlist.count),
                      kept: playlist.offline,
                      onTap: () => onOpen(_Playlist(playlist.id)),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _IconTile extends StatelessWidget {
  const _IconTile(
    this.icon, {
    this.size = 54,
    this.radius = SapocheTheme.artworkRadius,
    this.iconSize = 24,
  });

  final IconData icon;
  final double size;
  final double radius;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // A plain tinted tile, as on 1.70: the content layer is flat, and a veil here read grey beside the pink playlist covers
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: p.primaryContainer,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Icon(icon, size: iconSize, color: p.primary),
    );
  }
}

class _CollectionRow extends StatelessWidget {
  const _CollectionRow({
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailing,
    this.kept = false,
  });

  final Widget leading;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  /// A playlist or folder kept on the phone: a mark before the subtitle, as a downloaded song has.
  final bool kept;

  /// In place of the arrow that says the row opens something.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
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
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.bodyLarge,
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      if (kept)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: Icon(
                            CupertinoIcons.arrow_down_circle_fill,
                            size: 15,
                            color: p.primary,
                            semanticLabel: S.downloadedSongs,
                          ),
                        ),
                      Flexible(
                        child: Text(
                          subtitle,
                          style: theme.bodyMedium?.copyWith(color: p.textSecondary),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            trailing ?? const RowChevron(),
          ],
        ),
      ),
    );
  }
}

/// The pictures a folder's cover is made of: one from each of its playlists in turn, then a second from each, and so on,
/// each picture once, up to four, so that a folder of two playlists still has a grid and not the cover of the first.
List<String> _folderThumbs(List<SavedPlaylist> playlists) {
  final thumbs = <String>[];
  for (var round = 0; round < 4 && thumbs.length < 4; round++) {
    for (final p in playlists) {
      if (round < p.thumbs.length &&
          thumbs.length < 4 &&
          !thumbs.contains(p.thumbs[round])) {
        thumbs.add(p.thumbs[round]);
      }
    }
  }
  return thumbs;
}

String _folderSummary(List<SavedPlaylist> playlists) => S.folderSummary(
  playlists.length,
  playlists.fold(0, (songs, p) => songs + p.count),
);

/// A playlist: its songs can be dragged into another order and swiped away, and it can be renamed or deleted.
class _PlaylistPage extends StatelessWidget {
  const _PlaylistPage({required this.library, required this.id});

  final LibraryController library;
  final int id;

  @override
  Widget build(BuildContext context) {
    final playlist = library.playlists.where((p) => p.id == id).firstOrNull;
    final tracks = library.playlistTracks(id);
    final thumbs = playlist?.thumbs ?? const <String>[];
    return _TrackList(
      title: playlist?.name ?? '',
      tracks: tracks,
      thumbs: thumbs,
      cover: (side) => PlaylistCover(
        thumbs: thumbs,
        size: side,
        radius: 16,
        sharp: true,
      ),
      emptyTitle: S.emptyPlaylistTitle,
      emptyBody: S.emptyPlaylistBody,
      onRemove: (track) => library.removeFromPlaylist(id, track),
      onMove: (track, to) => library.movePlaylistItem(id, track, to),
      // A browser downloads nothing
      download: playlist == null || kIsWeb ? null : OfflineButton.playlist(playlist),
      menu: [
        if (tracks.isNotEmpty)
          _MenuAction(
            Icons.radio_rounded,
            S.playlistRadio,
            () => AppScope.roomOf(context).playContextRadio(tracks),
          ),
        if (playlist != null)
          _MenuAction(Icons.drive_file_move_outlined, S.moveToFolder,
            () => showMoveToFolder(context, playlist),
          ),
        _MenuAction(CupertinoIcons.pencil, S.rename, () => _rename(context, playlist)),
        _MenuAction(CupertinoIcons.delete, S.deletePlaylist, () => _delete(context, playlist)),
      ],
    );
  }

  Future<void> _rename(BuildContext context, SavedPlaylist? playlist) async {
    final name = await showTextDialog(
      context,
      title: S.rename,
      hint: S.playlistName,
      initial: playlist?.name ?? '',
      maxLength: 60,
    );
    if (name != null && name.isNotEmpty) library.renamePlaylist(id, name);
  }

  Future<void> _delete(BuildContext context, SavedPlaylist? playlist) async {
    final ok = await showDialog<bool>(
      context: context,
      animationStyle: Motion.dialog(context),
      builder: (context) => GlassAlertDialog(
        content: Text(S.deletePlaylistQuestion(playlist?.name ?? '')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(S.cancel),
          ),
          DestructiveAction(child: TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(S.delete),
          )),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    // The page leaves first and the playlist goes once it has, so that the page is not seen empty on its way out
    final route = ModalRoute.of(context)! as TransitionRoute<void>;
    Navigator.pop(context);
    await route.completed;
    library.deletePlaylist(id);
  }
}

/// The "…" button of a page or a row, with what it offers: a soft round disc beside Play, or a plain icon in a row. On a
/// phone it is a sheet from the bottom, with [head] (what the page is) at its top, as for a song or an album.
class _MoreButton extends StatelessWidget {
  const _MoreButton(this.menu, {this.round = true, this.topBar = false, this.head});

  final List<_MenuAction> menu;
  final bool round;
  final bool topBar;
  final Widget? head;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return MoreMenuButton(
      iconColor: round || topBar ? null : p.textTertiary,
      style: topBar
          ? roundButtonStyle(context, size: 48, live: true, pinned: true)
          : round
          ? roundButtonStyle(context)
          : null,
      head: head,
      lines: [
        for (final (i, action) in menu.indexed)
          MenuLine('$i', action.icon, action.label),
      ],
      onSelected: (value) => menu[int.parse(value)].run(),
    );
  }
}

/// A folder of playlists: Play goes through all of them one after the other, Shuffle mixes their songs together with
/// each playlist spread along the whole, and the playlists it keeps are listed below.
class _FolderPage extends StatelessWidget {
  const _FolderPage({required this.library, required this.id});

  final LibraryController library;
  final int id;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final folder = library.folders.where((f) => f.id == id).firstOrNull;
    final playlists = library.playlistsIn(id);
    final thumbs = _folderThumbs(playlists);
    final menu = [
      if (folder != null) ...[
        _MenuAction(CupertinoIcons.text_badge_plus, S.addPlaylists, () => showAddPlaylists(context, folder)),
        _MenuAction(CupertinoIcons.pencil, S.rename, () => _rename(context, folder)),
        _MenuAction(Icons.folder_delete_outlined, S.deleteFolder, () => _delete(context, folder)),
      ],
    ];
    // The page takes its colours from the first cover, as the page of an album does
    return Stack(
      fit: StackFit.expand,
      children: [
        PlayerBackdrop(
          coverUrl: playlists.firstOrNull?.thumbs.firstOrNull,
          mesh: true,
        ),
        Padding(
          padding: SideInset.paddingOf(context),
          child: LayoutBuilder(
            builder: (context, box) {
              final split = SplitLayout.of(box);
              final gutter = ((box.maxWidth - 1100) / 2).clamp(
                0.0,
                double.infinity,
              );
              final fullBleed = split == null && thumbs.isNotEmpty;
              final headerInfo = Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 18, 24, 0),
                    child: Text(
                      folder?.name ?? '',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: theme.headlineSmall,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      _folderSummary(playlists),
                      style: theme.bodySmall?.copyWith(color: p.textSecondary),
                    ),
                  ),
                  if (playlists.isNotEmpty)
                    PlayRow(
                      onPlay: () => playPlaylists(
                        context,
                        playlists,
                        shuffle: false,
                        label: folder?.name,
                      ),
                      onShuffle: () => playPlaylists(
                        context,
                        playlists,
                        shuffle: true,
                        label: folder?.name,
                      ),
                      // A browser downloads nothing
                      download: folder == null || kIsWeb
                          ? null
                          : OfflineButton.folder(folder),
                    )
                  else if (folder != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 18),
                      child: FilledButton.icon(
                        onPressed: () => showAddPlaylists(context, folder),
                        style: FilledButton.styleFrom(
                          shape: const StadiumBorder(),
                        ),
                        icon: const Icon(CupertinoIcons.add),
                        label: Text(S.addPlaylists),
                      ),
                    ),
                  const SizedBox(height: 6),
                ],
              );
              final header = fullBleed
                  ? CoverHeader(
                      url: thumbs.length < 4
                          ? barlessThumbnail(thumbs.first)
                          : null,
                      picture: thumbs.length >= 4
                          ? (w, h) {
                              final side = math.max(w, h);
                              return OverflowBox(
                                minWidth: w,
                                maxWidth: w,
                                minHeight: side,
                                maxHeight: side,
                                child: FolderCover(
                                  thumbs: thumbs,
                                  size: side,
                                  radius: 0,
                                  sharp: true,
                                ),
                              );
                            }
                          : null,
                      overlap: 36,
                      fallback: Center(
                        child: CollectionCover(
                          picture: (side) => FolderCover(
                            thumbs: thumbs,
                            size: side,
                            radius: 16,
                            sharp: true,
                          ),
                        ),
                      ),
                      bottom: headerInfo,
                    )
                  : Column(
                      children: [
                        Center(
                          child: CollectionCover(
                            side: split?.cover,
                            picture: (side) => FolderCover(
                              thumbs: thumbs,
                              size: side,
                              radius: 16,
                              sharp: true,
                            ),
                          ),
                        ),
                        headerInfo,
                      ],
                    );
              final listSlivers = <Widget>[
                if (playlists.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(36, 36, 36, 0),
                      child: Column(
                        children: [
                          Text(S.emptyFolderTitle, style: theme.titleMedium),
                          const SizedBox(height: 6),
                          Text(
                            S.emptyFolderBody,
                            textAlign: TextAlign.center,
                            style: theme.bodyMedium?.copyWith(
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  SliverList.builder(
                    itemCount: playlists.length,
                    itemBuilder: (context, i) {
                      final playlist = playlists[i];
                      return _CollectionRow(
                        leading: PlaylistCover(
                          thumbs: playlist.thumbs,
                          size: 54,
                        ),
                        title: playlist.name,
                        subtitle: S.songCount(playlist.count),
                        kept: library.isKept(playlist),
                        onTap: () =>
                            _openScreen(context, _Playlist(playlist.id)),
                        trailing: _MoreButton([
                          _MenuAction(
                            Icons.drive_file_move_outlined,
                            S.moveToFolder,
                            () => showMoveToFolder(context, playlist),
                          ),
                          _MenuAction(
                            Icons.folder_off_outlined,
                            S.removeFromFolder,
                            () => library.moveToFolder(playlist.id, null),
                          ),
                        ], round: false),
                      );
                    },
                  ),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: HomeShell.bottomInsetOf(context) + 8,
                  ),
                ),
              ];
              return Scaffold(
                extendBodyBehindAppBar: fullBleed,
                appBar: AppBar(
                  backgroundColor: fullBleed ? Colors.transparent : null,
                  systemOverlayStyle:
                      fullBleed ? CoverHeader.statusBarStyle : null,
                  clipBehavior: Clip.none,
                  toolbarHeight: RoundBackButton.barHeight,
                  leadingWidth: RoundBackButton.barWidth,
                  leading: const RoundBackButton(),
                  actions: [
                    if (menu.isNotEmpty)
                      TopActionSlot(
                        child: _MoreButton(
                          menu,
                          topBar: true,
                          head: SheetHead(
                            leading: FolderCover(
                              thumbs: thumbs,
                              size: 48,
                              radius: 10,
                            ),
                            title: folder?.name ?? '',
                            subtitle: _folderSummary(playlists),
                          ),
                        ),
                      ),
                  ],
                ),
                // A browser with room: the folder on the left, its playlists on the right
                body: split != null
                    ? Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: splitMax),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: split.pad,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  width: split.left,
                                  child: SingleChildScrollView(
                                    padding: EdgeInsets.only(
                                      bottom: HomeShell.bottomInsetOf(context),
                                    ),
                                    child: header,
                                  ),
                                ),
                                SizedBox(width: split.gap),
                                Expanded(
                                  child: CustomScrollView(
                                    slivers: [
                                      const SliverToBoxAdapter(
                                        child: SizedBox(height: 8),
                                      ),
                                      ...listSlivers,
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                    : CustomScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        slivers: [
                          SliverPadding(
                            padding: EdgeInsets.symmetric(horizontal: gutter),
                            sliver: SliverMainAxisGroup(
                              slivers: [
                                SliverToBoxAdapter(child: header),
                                ...listSlivers,
                              ],
                            ),
                          ),
                        ],
                      ),
              );
            },
          ),
        ),
      ],
    );
  }

  Future<void> _rename(BuildContext context, PlaylistFolder folder) async {
    final name = await showTextDialog(
      context,
      title: S.rename,
      hint: S.folderName,
      initial: folder.name,
      maxLength: 60,
    );
    if (name != null && name.isNotEmpty) library.renameFolder(id, name);
  }

  Future<void> _delete(BuildContext context, PlaylistFolder folder) async {
    final ok = await showDialog<bool>(
      context: context,
      animationStyle: Motion.dialog(context),
      builder: (context) => GlassAlertDialog(
        content: Text(S.deleteFolderQuestion(folder.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(S.cancel),
          ),
          DestructiveAction(child: TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(S.delete),
          )),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    // The page leaves first and the folder goes once it has, so that the page is not seen empty on its way out
    final route = ModalRoute.of(context)! as TransitionRoute<void>;
    Navigator.pop(context);
    await route.completed;
    library.deleteFolder(id);
  }
}

enum _LocalSort { recent, title, artist, album }

/// The music files on this phone, laid out as the other lists are, with a box to search them and a way to order them.
class _LocalPage extends StatefulWidget {
  const _LocalPage();

  @override
  State<_LocalPage> createState() => _LocalPageState();
}

class _LocalPageState extends State<_LocalPage> with WidgetsBindingObserver {
  final _query = TextEditingController();
  _LocalSort _sort = _LocalSort.recent;
  LibraryController? _library;

  bool get _ios => defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_library != null) return;
    final library = _library = AppScope.of(context).library;
    // The list is read while this page is open, and read again from the files: they may have changed since
    library.watchLocal(true).then((_) => library.scanLocal());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Music copied in, or the permission given in the settings of the phone, while the app was away
    if (state == AppLifecycleState.resumed) {
      _library?.watchLocal(true).then((_) => _library?.scanLocal());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _library?.watchLocal(false);
    _query.dispose();
    super.dispose();
  }

  List<LocalSong> _shown(List<LocalSong> all) {
    final q = _query.text.trim().toLowerCase();
    final list = [
      for (final s in all)
        if (!s.missing &&
            (q.isEmpty ||
                s.track.title.toLowerCase().contains(q) ||
                s.track.artist.toLowerCase().contains(q) ||
                s.album.toLowerCase().contains(q)))
          s,
    ];
    int by(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());
    list.sort(
      (a, b) => switch (_sort) {
        _LocalSort.recent => b.addedAt.compareTo(a.addedAt),
        _LocalSort.title => by(a.track.title, b.track.title),
        _LocalSort.artist => by(a.track.artist, b.track.artist),
        _LocalSort.album => by(a.album, b.album),
      },
    );
    return list;
  }

  String _sortName(_LocalSort sort) => switch (sort) {
    _LocalSort.recent => S.sortRecent,
    _LocalSort.title => S.sortTitle,
    _LocalSort.artist => S.sortArtist,
    _LocalSort.album => S.sortAlbum,
  };

  Future<void> _addFiles(LibraryController library) async {
    final copied = await library.importLocal();
    if (copied == null || copied == 0 || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(GlassSnackBar(content: Text(S.localAdded(copied))));
  }

  @override
  Widget build(BuildContext context) {
    final library = AppScope.of(context).library;
    return ListenableBuilder(
      // The files have a notifier of their own, apart from the library's (see [LibraryController.localSongs])
      listenable: Listenable.merge([library, library.localSongs]),
      builder: (context, _) {
        final status = library.localStatus;
        // An iPhone needs no permission: its music is in the folder of the app
        final granted = _ios || status.access == LocalAccess.granted;
        final shown = granted ? _shown(library.local) : const <LocalSong>[];
        final searching = _query.text.trim().isNotEmpty;
        return _TrackList(
          title: S.localMusic,
          tracks: [for (final s in shown) s.track],
          subtitles: [
            for (final s in shown)
              [s.track.artist, s.album].where((t) => t.isNotEmpty).join(' · '),
          ],
          compactHead: true,
          cover: (side) => _IconTile(
            CupertinoIcons.device_phone_portrait,
            size: side,
            radius: 16,
            iconSize: side * 0.4,
          ),
          menu: [
            if (granted) ...[
              for (final sort in _LocalSort.values)
                _MenuAction(
                  Icons.sort_rounded,
                  '${S.sortBy}: ${_sortName(sort)}',
                  () => setState(() => _sort = sort),
                ),
              _MenuAction(Icons.refresh_rounded, S.localRefresh, library.scanLocal),
              if (_ios) _MenuAction(Icons.add_circle_outline_rounded, S.localAddFiles, () => _addFiles(library)),
            ],
          ],
          filterBar: granted && library.local.any((s) => !s.missing)
              ? _LocalFilter(
                  controller: _query,
                  unsupported: library.lastScan.unsupported,
                  onChanged: () => setState(() {}),
                )
              : null,
          emptyView: granted
              ? _LocalEmpty(
                  title: S.localEmptyTitle,
                  body: searching
                      ? null
                      : _ios
                      ? S.localEmptyIos
                      : S.localEmptyAndroid,
                  action: _ios && !searching ? S.localAddFiles : null,
                  onAction: () => _addFiles(library),
                )
              : _LocalEmpty(
                  title: S.localAllowTitle,
                  body: status.access == LocalAccess.blocked
                      ? S.localBlockedBody
                      : S.localAllowBody,
                  action: status.access == LocalAccess.blocked
                      ? S.localOpenSettings
                      : S.localAllow,
                  onAction: library.requestLocalAccess,
                ),
        );
      },
    );
  }
}

/// The box that narrows the songs on this phone, and a word about the files that cannot be played here.
class _LocalFilter extends StatelessWidget {
  const _LocalFilter({
    required this.controller,
    required this.unsupported,
    required this.onChanged,
  });

  final TextEditingController controller;
  final int unsupported;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
      child: Column(
        children: [
          TvFieldGate(
            builder: (fieldNode, readOnly) => GlassField(radius: 14, child: TextField(
              focusNode: fieldNode,
              readOnly: readOnly,
              controller: controller,
              onChanged: (_) => onChanged(),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: S.localFilter,
                prefixIcon: const Icon(CupertinoIcons.search),
                isDense: true,
              ),
            )),
          ),
          if (unsupported > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                S.localUnsupported(unsupported),
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: p.textSecondary),
              ),
            ),
        ],
      ),
    );
  }
}

/// What the list of the music on this phone says when there is nothing to list, with the one thing to do about it.
class _LocalEmpty extends StatelessWidget {
  const _LocalEmpty({
    required this.title,
    this.body,
    this.action,
    this.onAction,
  });

  final String title;
  final String? body;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(36, 40, 36, 0),
      child: Column(
        children: [
          Icon(
            CupertinoIcons.device_phone_portrait,
            size: 44,
            color: p.primary.withValues(alpha: 0.55),
          ),
          const SizedBox(height: 14),
          Text(title, style: theme.titleMedium, textAlign: TextAlign.center),
          if (body != null) ...[
            const SizedBox(height: 6),
            Text(
              body!,
              textAlign: TextAlign.center,
              style: theme.bodyMedium?.copyWith(color: p.textSecondary),
            ),
          ],
          if (action != null) ...[
            const SizedBox(height: 18),
            FilledButton(onPressed: onAction, child: Text(action!)),
          ],
        ],
      ),
    );
  }
}

/// One thing the "…" button of a list offers.
class _MenuAction {
  const _MenuAction(this.icon, this.label, this.run);

  final IconData icon;
  final String label;
  final VoidCallback run;
}

/// The songs of one collection, laid out as the page of an album is: the cover, what the collection is called, play
/// and shuffle, then the songs. With [onMove] the rows can be dragged into another order, with [onRemove] they can be
/// swiped away.
class _TrackList extends StatelessWidget {
  const _TrackList({
    required this.title,
    required this.tracks,
    required this.cover,
    this.thumbs = const [],
    this.subtitles,
    this.menu = const [],
    this.emptyTitle,
    this.emptyBody,
    this.emptyView,
    this.filterBar,
    this.onRemove,
    this.onMove,
    this.compactHead = false,
    this.download,
  });

  final String title;
  final List<Track> tracks;

  /// Artwork thumbnails of the playlist when it has real cover art (drives edge-to-edge [CoverHeader] on phones).
  final List<String> thumbs;

  /// The cover is an icon, not a picture: centered icon tile on a phone instead of a full-bleed cover.
  final bool compactHead;

  /// Draws the cover at the side the page gives it.
  final Widget Function(double side) cover;

  /// Replaces the artist line of each row, when given.
  final List<String>? subtitles;

  /// What the "…" button beside Play offers; no button when there is nothing.
  final List<_MenuAction> menu;
  final String? emptyTitle;
  final String? emptyBody;

  /// Shown in place of [emptyTitle] and [emptyBody] when there are no songs.
  final Widget? emptyView;

  /// Drawn between the play buttons and the songs, e.g. a box to search the songs in.
  final Widget? filterBar;
  final ValueChanged<Track>? onRemove;
  final void Function(Track track, int toIndex)? onMove;

  /// Beside Play: keeps the songs on the phone.
  final Widget? download;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final room = AppScope.roomOf(context);

    void confirm(String text, {SnackBarAction? action}) {
      HapticFeedback.selectionClick();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(GlassSnackBar(content: Text(text), action: action));
    }

    Future<void> add(Track track, {bool playNext = false}) async {
      if (room.snapshot.isQueued(track)) {
        confirm(S.alreadyInQueue);
        return;
      }
      // The others in a room do not have the file
      if (room.snapshot.inRoom && track.isLocal) {
        confirm(S.localNoRoom);
        return;
      }
      final undo = undoAddAction(room, track);
      await room.add(track, playNext: playNext);
      if (context.mounted) {
        confirm(playNext ? S.willPlayNext : S.addedToQueue, action: undo);
      }
    }

    return ListenableBuilder(
      listenable: room,
      builder: (context, _) {
        final inRoom = room.snapshot.inRoom;

        Future<void> playAll({required bool shuffle}) async {
          HapticFeedback.selectionClick();
          await room.playTracks(
            shuffle ? ([...tracks]..shuffle()) : tracks,
            label: title,
          );
          // In a room the songs are only put on the queue: say so
          if (inRoom) confirm(S.playlistAdded);
        }

        final library = AppScope.of(context).library;
        Widget row(int i) {
          final track = tracks[i];
          // A song whose file is gone is dimmed and says so; there is nothing to play
          final missing = library.isMissing(track);
          final tile = TrackTile(
            track: track,
            subtitle: missing ? S.fileMissing : subtitles?[i],
            dimmed: missing,
            // Outside a room the whole list is the queue and the song plays from where it stands; in a room it is queued
            onTap: missing
                ? () => confirm(S.fileMissing)
                : inRoom
                ? () => add(track)
                : () => playFrom(context, tracks, i, label: title),
            trailing: TrackMenu(
              track: track,
              onAdd: () => add(track),
              onPlayNext: () => add(track, playNext: true),
            ),
          );
          if (onRemove == null) return tile;
          return Dismissible(
            key: ValueKey('remove ${track.videoId}'),
            direction: DismissDirection.endToStart,
            background: const DeleteBackground(),
            onDismissed: (_) {
              HapticFeedback.lightImpact();
              onRemove!(track);
            },
            child: tile,
          );
        }

        // The page takes its colours from the first cover, as the page of an album does
        return Stack(
          fit: StackFit.expand,
          children: [
            PlayerBackdrop(
              coverUrl: tracks.firstOrNull?.thumb,
              mesh: true,
            ),
            Padding(
              padding: SideInset.paddingOf(context),
              child: LayoutBuilder(
                builder: (context, box) {
                  // Wide, the cover goes beside what is said of it, and the songs keep to a readable width
                  final split = SplitLayout.of(box);
                  final wide = split != null || box.maxWidth >= 720;
                  final gutter = ((box.maxWidth - 1100) / 2).clamp(
                    0.0,
                    double.infinity,
                  );
                  final info = Column(
                    crossAxisAlignment: wide
                        ? CrossAxisAlignment.start
                        : CrossAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: wide
                            ? EdgeInsets.zero
                            : const EdgeInsets.fromLTRB(24, 18, 24, 0),
                        child: Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: wide ? TextAlign.start : TextAlign.center,
                          style: wide
                              ? theme.headlineLarge
                              : theme.headlineSmall,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          S.songCount(tracks.length),
                          style: theme.bodySmall?.copyWith(
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                      if (tracks.isNotEmpty)
                        PlayRow(
                          inline: wide,
                          onPlay: () => playAll(shuffle: false),
                          onShuffle: () => playAll(shuffle: true),
                          download: download,
                        ),
                    ],
                  );
                  // A list with nothing in it that has its own words to say (not what the songs are for, but what is to
                  // be done about it) is only the title and those words, at the top: the cover and the count would
                  // push the one thing to do under the bars, and a page this short never scrolls to fold them
                  // (Not while a box to search them is above: a search that finds nothing keeps the page as it was)
                  final bare =
                      tracks.isEmpty &&
                      (emptyView != null || emptyTitle != null) &&
                      filterBar == null;
                  final fullBleed =
                      !bare && !wide && !compactHead && thumbs.isNotEmpty;
                  final listSlivers = <Widget>[
                    if (filterBar != null)
                      SliverToBoxAdapter(child: filterBar),
                    if (tracks.isEmpty &&
                        (emptyTitle != null || emptyView != null))
                      SliverToBoxAdapter(child: emptyView ?? _empty(context))
                    else if (onMove != null)
                      SliverReorderableList(
                        itemCount: tracks.length,
                        onReorderItem: (from, to) =>
                            onMove!(tracks[from], to),
                        proxyDecorator: (child, _, animation) => Material(
                          color: Colors.transparent,
                          elevation: 0,
                          child: ScaleTransition(
                            scale: Tween(
                              begin: 1.0,
                              end: 1.02,
                            ).animate(animation),
                            child: child,
                          ),
                        ),
                        itemBuilder: (context, i) =>
                            ReorderableDelayedDragStartListener(
                              key: ValueKey('row ${tracks[i].videoId}'),
                              index: i,
                              child: row(i),
                            ),
                      )
                    else
                      SliverList.builder(
                        itemCount: tracks.length,
                        itemBuilder: (context, i) => row(i),
                      ),
                    SliverToBoxAdapter(
                      child: SizedBox(
                        // With the mini player open, and not as the bars are once a long page has folded
                        // them: this one has nothing to scroll
                        height: bare
                            ? HomeShell.openBottomInsetOf(context)
                            : HomeShell.bottomInsetOf(context) + 8,
                      ),
                    ),
                  ];
                  return Scaffold(
                    extendBodyBehindAppBar: fullBleed,
                    appBar: AppBar(
                      backgroundColor: fullBleed ? Colors.transparent : null,
                      systemOverlayStyle:
                          fullBleed ? CoverHeader.statusBarStyle : null,
                      clipBehavior: Clip.none,
                      toolbarHeight: RoundBackButton.barHeight,
                      leadingWidth: RoundBackButton.barWidth,
                      leading: const RoundBackButton(),
                      actions: [
                        if (menu.isNotEmpty)
                          TopActionSlot(
                            child: _MoreButton(
                              menu,
                              topBar: true,
                              head: SheetHead(
                                leading: SizedBox.square(
                                  dimension: 48,
                                  child: cover(48),
                                ),
                                title: title,
                                subtitle: S.songCount(tracks.length),
                              ),
                            ),
                          ),
                      ],
                    ),
                    // A browser with room: the cover and what is said of the songs on the left, the songs on the right
                    body: !bare && split != null
                        ? Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                maxWidth: splitMax,
                              ),
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: split.pad,
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SizedBox(
                                      width: split.left,
                                      child: SingleChildScrollView(
                                        padding: EdgeInsets.only(
                                          bottom: HomeShell.bottomInsetOf(
                                            context,
                                          ),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            CollectionCover(
                                              side: split.cover,
                                              picture: cover,
                                            ),
                                            const SizedBox(height: 20),
                                            info,
                                          ],
                                        ),
                                      ),
                                    ),
                                    SizedBox(width: split.gap),
                                    Expanded(
                                      child: CustomScrollView(
                                        slivers: [
                                          const SliverToBoxAdapter(
                                            child: SizedBox(height: 8),
                                          ),
                                          ...listSlivers,
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )
                        : CustomScrollView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            slivers: [
                              SliverPadding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: gutter,
                                ),
                                sliver: SliverMainAxisGroup(
                                  slivers: [
                                    SliverToBoxAdapter(
                                      child: bare
                                          ? Padding(
                                              padding:
                                                  const EdgeInsets.fromLTRB(
                                                    24,
                                                    4,
                                                    24,
                                                    0,
                                                  ),
                                              child: Text(
                                                title,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                textAlign: TextAlign.center,
                                                style: theme.headlineSmall,
                                              ),
                                            )
                                          : wide
                                          ? Padding(
                                              padding:
                                                  const EdgeInsets.fromLTRB(
                                                    20,
                                                    4,
                                                    20,
                                                    6,
                                                  ),
                                              child: Row(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.end,
                                                children: [
                                                  CollectionCover(
                                                    side: 232,
                                                    picture: cover,
                                                  ),
                                                  const SizedBox(width: 32),
                                                  Expanded(child: info),
                                                ],
                                              ),
                                            )
                                          : compactHead
                                          // Icon-only lists (Liked, Recently played, Downloaded, On this phone):
                                          // centered icon tile + centered title/count/PlayRow for the same rhythm as albums
                                          ? Column(
                                              children: [
                                                const SizedBox(height: 4),
                                                Center(
                                                  child: SizedBox.square(
                                                    dimension: 112,
                                                    child: cover(112),
                                                  ),
                                                ),
                                                info,
                                                const SizedBox(height: 6),
                                              ],
                                            )
                                          : fullBleed
                                          ? CoverHeader(
                                              url: thumbs.length < 4
                                                  ? barlessThumbnail(
                                                      thumbs.first,
                                                    )
                                                  : null,
                                              picture: thumbs.length >= 4
                                                  ? (w, h) {
                                                      final side = math.max(
                                                        w,
                                                        h,
                                                      );
                                                      return OverflowBox(
                                                        minWidth: w,
                                                        maxWidth: w,
                                                        minHeight: side,
                                                        maxHeight: side,
                                                        child: PlaylistCover(
                                                          thumbs: thumbs,
                                                          size: side,
                                                          radius: 0,
                                                          sharp: true,
                                                        ),
                                                      );
                                                    }
                                                  : null,
                                              overlap: 36,
                                              fallback: Center(
                                                child: CollectionCover(
                                                  picture: cover,
                                                ),
                                              ),
                                              bottom: Column(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  info,
                                                  const SizedBox(height: 6),
                                                ],
                                              ),
                                            )
                                          : Column(
                                              children: [
                                                Center(
                                                  child: CollectionCover(
                                                    picture: cover,
                                                  ),
                                                ),
                                                info,
                                                const SizedBox(height: 6),
                                              ],
                                            ),
                                    ),
                                    // The first song is not set hard against what is said above it
                                    if (!bare)
                                      const SliverToBoxAdapter(
                                        child: SizedBox(height: 14),
                                      ),
                                    ...listSlivers,
                                  ],
                                ),
                              ),
                            ],
                          ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _empty(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(36, 48, 36, 0),
      child: Column(
        children: [
          Icon(
            CupertinoIcons.list_bullet,
            size: 44,
            color: p.primary.withValues(alpha: 0.55),
          ),
          const SizedBox(height: 14),
          Text(emptyTitle!, style: theme.titleMedium),
          if (emptyBody != null) ...[
            const SizedBox(height: 6),
            Text(
              emptyBody!,
              textAlign: TextAlign.center,
              style: theme.bodyMedium?.copyWith(color: p.textSecondary),
            ),
          ],
          // The one thing to do about an empty list: a song has to be found first
          const SizedBox(height: 18),
          FilledButton.tonalIcon(
            onPressed: TabNavigation.search,
            icon: const Icon(CupertinoIcons.search, size: 18),
            label: Text(S.findSongs),
          ),
        ],
      ),
    );
  }
}
