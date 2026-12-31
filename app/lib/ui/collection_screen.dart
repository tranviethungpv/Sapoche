import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'widgets/liquid/glass_snack_bar.dart';

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_log.dart';
import '../data/library_controller.dart' show LibraryController;
import '../data/music_models.dart';
import '../format.dart';
import '../strings.dart';
import '../theme/theme.dart';
import 'artist_page.dart';
import 'home_shell.dart';
import 'player/player_message.dart';
import 'scope.dart';
import 'widgets/artwork.dart';
import 'widgets/cover_header.dart';
import 'widgets/download_actions.dart';
import 'widgets/menu_lines.dart';
import 'widgets/music_shelf.dart';
import 'widgets/offline_button.dart';
import 'widgets/page_width.dart';
import 'widgets/title_on_scroll.dart';
import 'widgets/play_actions.dart';
import 'widgets/play_row.dart';
import 'widgets/player_backdrop.dart';
import 'widgets/queue_actions.dart';
import 'widgets/song_selection.dart';
import 'widgets/track_columns.dart';
import 'widgets/track_menu.dart';
import 'widgets/track_tile.dart';
import 'widgets/under_bar_fade.dart';
import 'widgets/motion.dart';
import 'widgets/focus_nav.dart';
import 'widgets/spinner.dart';

/// Opens an album or a playlist in the tab that is showing, with a way back. [title] and [thumb] are what the
/// person was looking at, shown until the page itself arrives.
Future<void> openCollection(
  BuildContext context, {
  required String id,
  String? title,
  String? thumb,
}) {
  // A message still showing would be drawn by the new page too, and the two would fight over it
  ScaffoldMessenger.of(context).removeCurrentSnackBar();
  return TabNavigation.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => CollectionScreen(id: id, title: title, thumb: thumb),
    ),
  );
}

/// An album or a playlist, in the manner of Apple Music: its cover, who made it, play and shuffle, the songs
/// numbered (for an album) or with their covers (for a playlist), and more to look at below.
class CollectionScreen extends StatefulWidget {
  const CollectionScreen({super.key, required this.id, this.title, this.thumb});

  final String id;
  final String? title;
  final String? thumb;

  @override
  State<CollectionScreen> createState() => _CollectionScreenState();
}

class _CollectionScreenState extends State<CollectionScreen> {
  Future<CollectionPage>? _page;

  void _load() {
    final room = AppScope.roomOf(context);
    final page = AppScope.of(context).music.collection(widget.id);
    _page = page;
    // The first songs of an album or playlist are the likely first touch: their streams are looked up while the page is read
    page.then((found) => room.warmUp(found.tracks.take(3).toList())).ignore();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_page == null) _load();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<CollectionPage>(
      future: _page,
      builder: (context, async) {
        final page = async.data;
        // The page takes its colours from the cover, which is known from the start when it was tapped on a card
        return Stack(
          fit: StackFit.expand,
          children: [
            PlayerBackdrop(
              coverUrl: page?.thumb ?? widget.thumb,
              mesh: true,
            ),
            Padding(
              padding: SideInset.flushOf(context),
              child: page != null
                  ? TitleOnScroll(
                      title: page.title,
                      builder: (context, title) =>
                          _Content(page: page, title: title),
                    )
                  : Scaffold(
                      appBar: AppBar(clipBehavior: Clip.none, toolbarHeight: RoundBackButton.barHeight, leadingWidth: RoundBackButton.barWidth, leading: const RoundBackButton()),
                      body: async.hasError
                          ? PlayerMessage(
                              icon: Icons.cloud_off_rounded,
                              text: S.playlistFailed,
                              action: S.tryAgain,
                              onAction: () => setState(_load),
                            )
                          : _Waiting(title: widget.title, thumb: widget.thumb),
                    ),
            ),
          ],
        );
      },
    );
  }
}

/// What the person tapped on, until the page arrives.
class _Waiting extends StatelessWidget {
  const _Waiting({this.title, this.thumb});

  final String? title;
  final String? thumb;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = WidePage.fits(box.maxWidth);
      final theme = Theme.of(context).textTheme;
      final name = title == null
          ? const SizedBox.shrink()
          : Text(
              title!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: wide ? TextAlign.start : TextAlign.center,
              style: wide ? theme.headlineLarge : theme.headlineSmall,
            );
      return Column(
        children: [
          // Where the page will have them, for nothing to jump when it is here
          if (wide)
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: WidePage.gutter(box.maxWidth),
              ),
              child: WideHead(page: box.maxWidth, url: thumb, info: name),
            )
          else ...[
            CollectionCover(url: thumb),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 18, 24, 0),
              child: name,
            ),
          ],
          const Expanded(child: Center(child: Spinner())),
        ],
      );
    },
  );
}

/// The cover, large and with a soft shadow.
class CollectionCover extends StatelessWidget {
  const CollectionCover({super.key, this.url, this.side, this.picture});

  final String? url;

  /// Side of the cover; by default what the width of the screen gives, and no more than half its height, so that a
  /// phone on its side is not given a cover taller than itself.
  final double? side;

  /// Draws what is not one picture of [url] (a playlist's grid, an icon), at the side it is given.
  final Widget Function(double side)? picture;

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final size =
        side ??
        math.min(screen.width * 0.74, screen.height * 0.5).clamp(120.0, 320.0);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: context.shadowsOf([
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.2),
              blurRadius: 28,
              offset: const Offset(0, 14),
            ),
          ]),
        ),
        child:
            picture?.call(size) ??
            Artwork(url: url, size: size, radius: 16, sharp: true),
      ),
    );
  }
}

/// The head of a wide page ([WidePage]): the cover at the left, and beside it, down to its foot, what is said of it.
class WideHead extends StatelessWidget {
  const WideHead({
    super.key,
    required this.page,
    this.url,
    this.picture,
    required this.info,
  });

  /// How wide the page is, with what it leaves empty at its sides.
  final double page;
  final String? url;
  final Widget Function(double side)? picture;
  final Widget info;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        CollectionCover(url: url, picture: picture, side: WidePage.cover(page)),
        const SizedBox(width: 32),
        Expanded(child: info),
      ],
    ),
  );
}

class _Content extends StatefulWidget {
  const _Content({required this.page, required this.title});

  final CollectionPage page;

  /// The name of the page for the app bar, which shows it once the page has scrolled.
  final Widget title;

  @override
  State<_Content> createState() => _ContentState();
}

class _ContentState extends State<_Content> {
  /// How many songs Play, Shuffle and the menu take from a long playlist: what a queue holds.
  static const _cap = 200;

  late final _selection = SongSelection(_isAlbum ? 'album' : 'youtube-playlist');
  final _scroll = ScrollController();
  late final List<MusicTrack> _tracks = [...widget.page.tracks];
  late String? _more = widget.page.more;
  bool _loadingMore = false;
  bool _moreFailed = false;
  bool _open = false;
  PlayWorking _working = PlayWorking.none;

  CollectionPage get _page => widget.page;
  bool get _isAlbum =>
      _page.id.startsWith('MPRE') ||
      const {'Album', 'Single', 'EP'}.contains(_page.kind);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// The episodes after the first ones of a podcast come without the name of the show: the page's name stands for it.
  List<MusicTrack> _named(List<MusicTrack> tracks) => [
    for (final t in tracks) t.artist.isEmpty ? t.byArtist(_page.title) : t,
  ];

  void _onScroll() {
    if (_more != null &&
        !_loadingMore &&
        !_moreFailed &&
        _scroll.position.extentAfter < 600) {
      _loadMore();
    }
  }

  /// The load that is under way, for who needs the songs of it.
  Future<void>? _load;

  Future<void> _loadMore() => _loadingMore ? _load! : _load = _fetchMore();

  Future<void> _fetchMore() async {
    final token = _more;
    if (token == null) return;
    setState(() {
      _loadingMore = true;
      _moreFailed = false;
    });
    try {
      final next = await AppScope.of(context).music.more(token);
      if (!mounted) return;
      setState(() {
        _tracks.addAll(_named(next.tracks));
        _more = next.more;
        _loadingMore = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      if (_selection.working) {
        AppLog.w('library', 'select: the rest of the list could not be had: ${AppLog.describe(e)}');
      }
      setState(() {
        _loadingMore = false;
        _moreFailed = true;
      });
    }
  }

  /// Whether there is more of the list to fetch before all of it is picked: no more than a playlist can take.
  bool get _restToPick => _more != null && _tracks.length < LibraryController.maxPlaylist;

  /// Fetches the rest of the list for all of it to be picked. Without a network the songs that are here are, and the
  /// person is told.
  Future<void> _loadRest() async {
    _moreFailed = false;
    while (mounted && _selection.on && _restToPick && !_moreFailed) {
      // One that the scrolling asked for is waited for
      await _loadMore();
    }
    if (!mounted || !_selection.on) return;
    _offer();
    if (_moreFailed) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(GlassSnackBar(content: Text(S.selectedLoaded(_tracks.length))));
    }
  }

  void _offer() => _selection.offer(_tracks, loadRest: _restToPick ? _loadRest : null);

  /// Every song there is, up to [_cap]: the rest of a long playlist is asked for first. When that fails the songs
  /// that are here will do.
  Future<List<MusicTrack>> _everySong() async {
    final songs = [..._tracks];
    var token = _more;
    final music = AppScope.of(context).music;
    try {
      while (token != null && songs.length < _cap) {
        final next = await music.more(token);
        songs.addAll(_named(next.tracks));
        token = next.more;
      }
    } on Object {
      // What is here is enough to go on with
    }
    return songs.take(_cap).toList();
  }

  /// Plays the playlist from song [i]. A long playlist has more pages than are here: the rest is fetched while it
  /// plays and put at the end of the queue, unless the queue has become something else by then.
  Future<void> _playFrom(int i) async {
    final room = AppScope.roomOf(context);
    final listed = [..._tracks];
    final every = _more == null || room.snapshot.inRoom ? null : _everySong();
    await playFrom(context, listed, i, label: _page.title);
    final songs = await every;
    if (songs == null || songs.length <= listed.length) return;
    final snap = room.snapshot;
    final contextSongs = [
      for (final e in snap.queue)
        if (!e.queued && !e.auto) e.videoId,
    ];
    if ((snap.label != null && snap.label != _page.title) ||
        contextSongs.isEmpty ||
        contextSongs.first != listed.first.videoId) {
      return;
    }
    await room.addMany(songs.sublist(listed.length), queued: false);
  }

  Future<void> _playAll({required bool shuffle}) async {
    if (_working != PlayWorking.none) return;
    HapticFeedback.selectionClick();
    setState(() => _working = shuffle ? PlayWorking.shuffle : PlayWorking.play);
    final songs = await _everySong();
    if (!mounted) return;
    setState(() => _working = PlayWorking.none);
    if (songs.isEmpty) return;
    if (shuffle) songs.shuffle();
    final room = AppScope.roomOf(context);
    // In a room the songs are only put on the queue
    if (room.snapshot.inRoom) return queueTracks(context, songs);
    await room.playTracks(songs, label: _page.title);
  }

  Future<void> _menu(String action) async {
    if (action == 'select') return _selection.start();
    if (_working != PlayWorking.none) return;
    setState(() => _working = PlayWorking.other);
    final songs = await _everySong();
    if (!mounted) return;
    setState(() => _working = PlayWorking.none);
    if (songs.isEmpty) return;
    switch (action) {
      case 'radio':
        await AppScope.roomOf(context).playContextRadio(songs);
      case 'next':
        await queueTracks(context, songs, playNext: true);
      case 'queue':
        await queueTracks(context, songs);
      case 'download':
        await startDownload(context, songs);
      default:
        final messenger = ScaffoldMessenger.of(context);
        final saved = await AppScope.of(context).library
            .createPlaylist(_page.title, songs);
        if (saved == null) return;
        HapticFeedback.selectionClick();
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(GlassSnackBar(content: Text(S.playlistSaved)));
    }
  }

  @override
  Widget build(BuildContext context) => SelectionHost(selection: _selection, builder: _body);

  Widget _body(BuildContext context, SongSelection selection) {
    _offer();
    final selecting = selection.on;
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final meta = [
      if (_page.kind != null) S.collectionKind(_page.kind!),
      ?_page.year,
    ].join(' · ');
    return LayoutBuilder(
      builder: (context, box) {
        // Wide, the cover goes beside what is said of it, and the songs take the whole width under them
        final wide = WidePage.fits(box.maxWidth);
        final gutter = WidePage.gutter(box.maxWidth);
        final align = wide
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center;
        final textAlign = wide ? TextAlign.start : TextAlign.center;
        final moreButton = TopActionSlot(
          child: SelectionSwap(
            on: selecting,
            alignment: Alignment.centerRight,
            picking: SelectionAll(selection),
            idle: MoreMenuButton(
            style: roundButtonStyle(
              context,
              size: 48,
              live: true,
              pinned: true,
            ),
            head: SheetHead(
              leading: Artwork(url: _page.thumb, size: 48, radius: 10),
              title: _page.title,
              subtitle: _page.owner,
            ),
            icon: _working == PlayWorking.other
                ? const SizedBox.square(
                    dimension: 20,
                    child: Spinner(),
                  )
                : null,
            onSelected: _menu,
            lines: [
              if (_tracks.isNotEmpty)
                MenuLine('select', CupertinoIcons.checkmark_circle, S.selectSongs),
              MenuLine('radio', Icons.radio_rounded, S.playlistRadio),
              MenuLine('next', Icons.playlist_play_rounded, S.playNext),
              MenuLine('queue', CupertinoIcons.list_bullet, S.addToQueue),
              MenuLine('save', Icons.library_add_outlined, S.saveAsPlaylist),
              // A browser downloads nothing
              if (!kIsWeb)
                MenuLine('download', CupertinoIcons.arrow_down_circle, S.downloadAll),
            ],
          )),
        );
        final info = Column(
          crossAxisAlignment: align,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: wide
                  ? EdgeInsets.zero
                  : const EdgeInsets.fromLTRB(24, 18, 24, 0),
              child: Text(
                _page.title,
                textAlign: textAlign,
                style: wide
                    ? theme.headlineLarge
                    : theme.headlineSmall,
              ),
            ),
            if (_page.owner != null)
              Padding(
                padding: wide
                    ? const EdgeInsets.only(top: 4)
                    : const EdgeInsets.fromLTRB(24, 4, 24, 0),
                child: FocusTap(
                  onTap: _page.ownerId == null
                      ? null
                      : () => openArtist(context, _page.ownerId!),
                  child: Text(
                    _page.owner!,
                    textAlign: textAlign,
                    style: theme.bodyLarge?.copyWith(
                      fontSize: 20,
                      color: _page.ownerId == null
                          ? p.textSecondary
                          : p.text,
                    ),
                  ),
                ),
              ),
            if (meta.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  meta,
                  style: theme.bodySmall?.copyWith(color: p.textSecondary),
                ),
              ),
            // Beside the cover the buttons are the last thing, at its foot
            if (wide && _page.description != null)
              _description(context, wide: true),
            PlayRow(
              inline: wide,
              working: _working,
              onPlay: () => _playAll(shuffle: false),
              onShuffle: () => _playAll(shuffle: true),
              // A browser downloads nothing
              download: kIsWeb
                  ? null
                  : DownloadAllButton(
                      tracks: _tracks,
                      onPressed: () => _menu('download'),
                    ),
            ),
            if (!wide && _page.description != null) _description(context),
          ],
        );
        // What comes after the songs: more loading, the facts and the shelves below
        final tail = SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_loadingMore)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(
                    child: SizedBox.square(
                      dimension: 22,
                      child: Spinner(),
                    ),
                  ),
                ),
              if (_moreFailed)
                Center(
                  child: TextButton(
                    onPressed: _loadMore,
                    child: Text(S.tryAgain),
                  ),
                ),
              if (_page.stats.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
                  child: Text(
                    _page.stats.map(_stat).join(' · '),
                    style: theme.bodySmall?.copyWith(color: p.textSecondary),
                  ),
                ),
              for (final shelf in _page.shelves)
                SelectionDim(on: selecting, child: MusicShelfView(shelf: shelf)),
              AnimatedContainer(
                duration: Motion.of(context, Motion.spring),
                curve: Motion.smooth,
                height:
                    HomeShell.bottomInsetOf(context) +
                    8 +
                    (selecting ? HomeShell.selectionInsetOf(context) : 0),
              ),
            ],
          ),
        );
        final fullBleed = !wide && _page.thumb != null && _page.thumb!.isNotEmpty;
        return Scaffold(
          extendBodyBehindAppBar: !wide,
          appBar: AppBar(
            backgroundColor: wide ? null : Colors.transparent,
            systemOverlayStyle: fullBleed ? CoverHeader.statusBarStyleOf(context) : null,
            clipBehavior: Clip.none,
            toolbarHeight: RoundBackButton.barHeight,
            leadingWidth: RoundBackButton.barWidth,
            leading: RoundBackButton(
              selecting: selecting,
              onPressed: selecting ? selection.end : null,
            ),
            title: SelectionSwap(
              on: selecting,
              idleGlass: false,
              idle: widget.title,
              picking: SelectionCount(selection),
            ),
            actions: [moreButton],
          ),
          body: UnderBarFade(child: TrackColumnsScope(
            tracks: _tracks,
            album: !_isAlbum,
            artist: !_isAlbum,
            contentMax: wide ? double.infinity : null,
            child: CustomScrollView(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: gutter),
                  sliver: SliverMainAxisGroup(
                    slivers: [
                      SliverToBoxAdapter(
                        child: wide
                            ? WideHead(page: box.maxWidth, url: _page.thumb, info: info)
                            : CoverHeader(
                                url: _page.thumb,
                                overlap: 36,
                                fallback: Center(
                                  child: CollectionCover(url: _page.thumb),
                                ),
                                bottom: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [info, const SizedBox(height: 6)],
                                ),
                              ),
                      ),
                      // The first song is not set hard against what is said above it
                      const SliverToBoxAdapter(child: SizedBox(height: 14)),
                      if (wide && _tracks.isNotEmpty)
                        SliverToBoxAdapter(
                          child: Column(
                            children: [
                              if (!_isAlbum) const TrackColumnsHeader(),
                              RowLine.top(context),
                            ],
                          ),
                        ),
                      SliverList.builder(
                        itemCount: _tracks.length,
                        itemBuilder: (context, i) =>
                            RowLine(on: wide, child: _row(context, i)),
                      ),
                      tail,
                    ],
                  ),
                ),
              ],
            ),
          )),
        );
      },
    );
  }

  Widget _description(BuildContext context, {bool wide = false}) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final style = theme.bodyMedium?.copyWith(color: p.textSecondary);
    final text = _page.description!;
    return Padding(
      padding: wide
          ? const EdgeInsets.only(top: 14)
          : const EdgeInsets.fromLTRB(20, 14, 20, 0),
      // Beside a cover a line as long as the page is not one to read
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: wide ? 560 : double.infinity),
        child: LayoutBuilder(
          builder: (context, box) {
            final painter = TextPainter(
              text: TextSpan(text: text, style: style),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
              maxLines: 2,
            )..layout(maxWidth: box.maxWidth);
            final exceeds = painter.didExceedMaxLines;
            painter.dispose();
            return FocusTap(
              onTap: exceeds || _open
                  ? () => setState(() => _open = !_open)
                  : null,
              child: MotionSize(
                alignment: wide ? Alignment.topLeft : Alignment.topCenter,
                child: Column(
                  crossAxisAlignment: wide
                      ? CrossAxisAlignment.start
                      : CrossAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      text,
                      textAlign: wide ? TextAlign.start : TextAlign.center,
                      maxLines: _open ? null : 2,
                      overflow: _open
                          ? TextOverflow.visible
                          : TextOverflow.ellipsis,
                      style: style,
                    ),
                    if (exceeds || _open)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          _open ? S.showLess : S.showMore,
                          style: theme.labelLarge?.copyWith(color: p.link),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// A fact under the title, with its views or plays said in the language of the app ("5M views" is "5 Tr lượt xem").
  static String _stat(String fact) {
    final split = splitViews(fact);
    return split.views == null ? fact : [split.text, split.views!].where((e) => e.isNotEmpty).join(' · ');
  }

  Widget _row(BuildContext context, int i) {
    final track = _tracks[i];
    final p = context.palette;
    return TrackTile(
      track: track,
      selection: _selection,
      // The playlist plays on from the song touched, as in the library
      onTap: () => _playFrom(i),
      // An album's songs are numbered and all by the same artist, so the artist is only said when it is another
      dense: _isAlbum,
      leading: _isAlbum
          ? SizedBox(
              width: 30,
              child: Text(
                '${i + 1}',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: p.textSecondary),
              ),
            )
          : null,
      subtitle: _isAlbum ? (track.artist == _page.owner ? '' : track.artist) : null,
      meta: _isAlbum ? splitViews(track.stats).views : null,
      trailing: TrackMenu(
        track: track,
        onAdd: () => queueTrack(context, track),
        onPlayNext: () => queueTrack(context, track, playNext: true),
      ),
    );
  }
}
