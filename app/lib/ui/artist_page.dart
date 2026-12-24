import 'package:flutter/cupertino.dart' show CupertinoIcons;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/music_models.dart';
import '../strings.dart';
import '../theme/theme.dart';
import 'collection_screen.dart';
import 'player/player_message.dart';
import 'player/track_section.dart';
import 'home_shell.dart';
import 'widgets/cover_header.dart';
import 'widgets/glass.dart';
import 'widgets/menu_lines.dart';
import 'widgets/page_width.dart';
import 'scope.dart';
import 'widgets/artwork.dart';
import 'widgets/music_shelf.dart';
import 'widgets/play_row.dart';
import 'widgets/queue_actions.dart';
import 'widgets/title_on_scroll.dart';
import 'widgets/under_bar_fade.dart';
import 'widgets/player_backdrop.dart';
import 'widgets/motion.dart';
import 'widgets/focus_nav.dart';
import 'widgets/liquid/glass_snack_bar.dart';
import 'widgets/spinner.dart';

/// Opens the page of an artist in the tab that is showing, with a way back.
Future<void> openArtist(BuildContext context, String artistId) {
  // A message still showing would be drawn by the new page too, and the two would fight over it
  ScaffoldMessenger.of(context).removeCurrentSnackBar();
  return TabNavigation.push(
    context,
    MaterialPageRoute<void>(builder: (_) => ArtistScreen(artistId: artistId)),
  );
}

/// An artist: picture, what they say about themselves, their best known songs and who else to listen to.
class ArtistScreen extends StatefulWidget {
  const ArtistScreen({super.key, required this.artistId});

  final String artistId;

  @override
  State<ArtistScreen> createState() => _ArtistScreenState();
}

class _ArtistScreenState extends State<ArtistScreen> {
  Future<ArtistPage>? _page;

  void _load() {
    _page = AppScope.of(context).music.artist(widget.artistId);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_page == null) _load();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ArtistPage>(
      future: _page,
      builder: (context, async) {
        final page = async.data;
        final failed = async.hasError || (page != null && page.name.isEmpty);
        // The page takes its colours from the picture, as the page of an album does
        return Stack(
          fit: StackFit.expand,
          children: [
            PlayerBackdrop(coverUrl: page?.thumb, mesh: true),
            Padding(
              padding: SideInset.flushOf(context),
              child: page != null && !failed
                  ? TitleOnScroll(
                      title: page.name,
                      builder: (context, title) =>
                          _Content(page: page, title: title),
                    )
                  : Scaffold(
                      appBar: AppBar(
                        clipBehavior: Clip.none,
                        toolbarHeight: RoundBackButton.barHeight,
                        leadingWidth: RoundBackButton.barWidth,
                        leading: const RoundBackButton(),
                      ),
                      body: failed
                          ? PlayerMessage(
                              icon: Icons.cloud_off_rounded,
                              text: S.musicFailed,
                              action: S.tryAgain,
                              onAction: () => setState(_load),
                            )
                          : const Center(
                              child: Spinner(),
                            ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _Content extends StatefulWidget {
  const _Content({required this.page, required this.title});

  final ArtistPage page;

  /// The name of the artist for the app bar, which shows once the page has scrolled.
  final Widget title;

  @override
  State<_Content> createState() => _ContentState();
}

class _ContentState extends State<_Content> {
  bool _open = false;
  PlayWorking _working = PlayWorking.none;

  ArtistPage get _page => widget.page;

  /// What Play and Shuffle take: all of the top songs when YouTube Music keeps them in a playlist, else the few
  /// that are on the page. A page with neither (a profile) has nothing to play from here.
  Future<List<MusicTrack>> _songs() async {
    final id = _page.topSongsId;
    if (id != null) {
      try {
        final all = await AppScope.of(context).music.collection(id);
        if (all.tracks.isNotEmpty) return all.tracks;
      } on Object {
        // The few on the page will do
      }
    }
    return _page.topSongs;
  }

  Future<void> _play({required bool shuffle}) async {
    if (_working != PlayWorking.none) return;
    HapticFeedback.selectionClick();
    setState(() => _working = shuffle ? PlayWorking.shuffle : PlayWorking.play);
    final songs = [...await _songs()];
    if (!mounted) return;
    setState(() => _working = PlayWorking.none);
    if (songs.isEmpty) return;
    if (shuffle) songs.shuffle();
    await AppScope.roomOf(context).playTracks(
      songs,
      label: '${_page.name} · ${S.topSongs}',
    );
  }

  Future<void> _menu(String action) async {
    if (_working != PlayWorking.none) return;
    setState(() => _working = PlayWorking.other);
    final songs = [...await _songs()];
    if (!mounted) return;
    setState(() => _working = PlayWorking.none);
    if (songs.isEmpty) return;
    switch (action) {
      case 'next':
        await queueTracks(context, songs, playNext: true);
      case 'queue':
        await queueTracks(context, songs);
    }
  }

  /// Picks the artist's newest release from `singles` / `albums`, preferring the higher 4-digit year (ties go to
  /// `singles`, which is where YouTube Music puts fresh drops). Returns null when the artist has neither.
  Release? get _latestRelease {
    final single = _page.singles.firstOrNull;
    final album = _page.albums.firstOrNull;
    if (single == null) return album;
    if (album == null) return single;
    int yearOf(String? text) {
      if (text == null) return 0;
      final m = RegExp(r'\b(19|20)\d{2}\b').firstMatch(text);
      return m == null ? 0 : int.parse(m.group(0)!);
    }
    return yearOf(album.subtitle) > yearOf(single.subtitle) ? album : single;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final more = _moreAction(context);
        final hasCover = _page.thumb != null && _page.thumb!.isNotEmpty;
        return Scaffold(
          extendBodyBehindAppBar: true,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            systemOverlayStyle: hasCover ? CoverHeader.statusBarStyleOf(context) : null,
            clipBehavior: Clip.none,
            toolbarHeight: RoundBackButton.barHeight,
            leadingWidth: RoundBackButton.barWidth,
            leading: const RoundBackButton(),
            title: widget.title,
            actions: [?more],
          ),
          body: UnderBarFade(child: _column(context, box.maxWidth)),
        );
      },
    );
  }

  /// The picture across the whole page with the name over its foot, and the songs and releases under it, at every size,
  /// as Apple Music has it on the web.
  Widget _column(BuildContext context, double available) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final wide = WidePage.fits(available);
    final gutter = EdgeInsets.symmetric(horizontal: WidePage.gutter(available));
    final headerBottom = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
          child: Text(
            // A hyphen in a name ("Sơn Tùng M-TP") is not a place to break the line: "M-" above "TP"
            _page.name.replaceAll('-', '\u2011'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: theme.headlineLarge,
          ),
        ),
        if (_page.subscribers != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
            child: Text(
              S.subscribers(
                _page.subscribers!.replaceAll(' subscribers', ''),
              ),
              textAlign: TextAlign.center,
              style: theme.bodySmall?.copyWith(color: p.textSecondary),
            ),
          ),
        _playRow(),
      ],
    );
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.only(bottom: HomeShell.bottomInsetOf(context)),
      children: [
        CoverHeader(
          url: _page.thumb,
          overlap: 44,
          maxHeight: wide ? 520 : 440,
          share: wide ? 0.6 : 0.5,
          // A little above the middle, where faces are
          focus: const Alignment(0, -0.35),
          fallback: Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 8),
            child: Container(
              width: 124,
              height: 124,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: p.primaryContainer,
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Icon(CupertinoIcons.person_fill, size: 54, color: p.primary),
                  // A browser may have a picture it can show here and not melt into the page
                  Artwork(url: _page.thumb, size: 124, radius: 62, blank: true),
                ],
              ),
            ),
          ),
          bottom: headerBottom,
        ),
        for (final part in [
          ..._shelves(context, wide: wide),
          ..._about(context, wide: wide),
        ])
          Padding(padding: gutter, child: part),
      ],
    );
  }

  Widget? _moreAction(BuildContext context) {
    if (_page.topSongs.isEmpty && _page.topSongsId == null) return null;
    return TopActionSlot(
      child: MoreMenuButton(
        style: roundButtonStyle(
          context,
          size: 48,
          live: true,
          pinned: true,
        ),
        head: SheetHead(
          leading: _page.thumb != null
              ? ClipOval(
                  child: Artwork(
                    url: _page.thumb,
                    size: 48,
                    radius: 24,
                  ),
                )
              : Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: context.palette.primaryContainer,
                  ),
                  child: Icon(
                    CupertinoIcons.person_fill,
                    color: context.palette.primary,
                  ),
                ),
          title: _page.name,
          subtitle: _page.subscribers == null
              ? null
              : S.subscribers(
                  _page.subscribers!.replaceAll(' subscribers', ''),
                ),
        ),
        icon: _working == PlayWorking.other
            ? const SizedBox.square(
                dimension: 20,
                child: Spinner(),
              )
            : null,
        onSelected: _menu,
        lines: [
          MenuLine('next', Icons.playlist_play_rounded, S.playNext),
          MenuLine('queue', CupertinoIcons.list_bullet, S.addToQueue),
        ],
      ),
    );
  }

  Widget _playRow() => _page.topSongs.isNotEmpty || _page.topSongsId != null
      ? PlayRow(
          roundPlay: true,
          working: _working,
          onPlay: () => _play(shuffle: false),
          onShuffle: () => _play(shuffle: true),
        )
      : const SizedBox.shrink();

  /// What the artist has: the latest release card, best known songs, releases, YouTube Music shelves, and similar artists.
  List<Widget> _shelves(BuildContext context, {required bool wide}) {
    final page = _page;
    final latest = _latestRelease;
    return [
      if (latest != null)
        // As wide as one of the two columns of songs under it
        FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: wide ? 0.5 : 1,
          child: _LatestReleaseCard(release: latest),
        ),
      TrackSection(
        title: S.topSongs,
        tracks: page.topSongs,
        asList: true,
        // Two or fewer would leave the second column nearly empty, and what heads them far from them
        pair: wide && page.topSongs.length > 2,
        listLabel: '${page.name} · ${S.topSongs}',
        headerAction: page.topSongsId == null
            ? null
            : TextButton(
                onPressed: () => openCollection(
                  context,
                  id: page.topSongsId!,
                  title: S.topSongs,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(S.seeAll),
                    const SizedBox(width: 2),
                    const Icon(CupertinoIcons.chevron_right, size: 18),
                  ],
                ),
              ),
      ),
      _releases(S.albums, page.albums),
      _releases(S.singlesAndEps, page.singles),
      for (final shelf in page.shelves) MusicShelfView(shelf: shelf),
      if (page.similar.isNotEmpty) ...[
        SectionHeading(S.fansAlsoLike),
        ArtistRow(
          artists: page.similar,
          onOpen: (id) => openArtist(context, id),
        ),
      ],
    ];
  }

  /// What they say of themselves, shortened until it is touched.
  List<Widget> _about(BuildContext context, {required bool wide}) {
    const inset = 20.0;
    final page = _page;
    if (page.description == null) return const [];
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(inset, 18, inset, 6),
        child: Text(S.aboutArtist, style: theme.titleLarge),
      ),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: inset),
        alignment: Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: wide ? 760 : double.infinity),
          child: FocusTap(
            onTap: () => setState(() => _open = !_open),
            child: MotionSize(
              alignment: Alignment.topCenter,
              child: Text(
                page.description!,
                maxLines: _open ? null : 5,
                overflow: _open ? TextOverflow.visible : TextOverflow.ellipsis,
                style: theme.bodyMedium?.copyWith(color: p.textSecondary),
              ),
            ),
          ),
        ),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(left: inset - 12),
          child: TextButton(
            // Its words start where the text above them does: 12 of padding, taken off the inset
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            onPressed: () => setState(() => _open = !_open),
            child: Text(_open ? S.showLess : S.showMore),
          ),
        ),
      ),
    ];
  }

  /// A row of albums or singles to open.
  Widget _releases(String title, List<Release> releases) => MusicShelfView(
    shelf: MusicShelf(title: title, albums: releases),
  );
}

/// Highlight card for an artist's latest single or album (Apple Music iOS 27): cover on the left, "Latest release"
/// kicker, title and YouTube subtitle (with year) in the middle, and a circular Play button on the right.
class _LatestReleaseCard extends StatefulWidget {
  const _LatestReleaseCard({required this.release});

  final Release release;

  @override
  State<_LatestReleaseCard> createState() => _LatestReleaseCardState();
}

class _LatestReleaseCardState extends State<_LatestReleaseCard> {
  bool _loading = false;

  Future<void> _play() async {
    if (_loading) return;
    HapticFeedback.selectionClick();
    setState(() => _loading = true);
    try {
      final col = await AppScope.of(context).music.collection(widget.release.id);
      if (!mounted) return;
      setState(() => _loading = false);
      if (col.tracks.isEmpty) return;
      final room = AppScope.roomOf(context);
      final inRoom = room.snapshot.inRoom;
      final messenger = ScaffoldMessenger.of(context);
      await room.playTracks(col.tracks, label: widget.release.title);
      if (inRoom) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            GlassSnackBar(
              content: Text(S.playlistAdded),
              duration: Waits.word,
            ),
          );
      }
    } on Object {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final r = widget.release;
    return Padding(
      key: const ValueKey('artist-latest-release'),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
      child: Glass(
        alone: true,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              // Separate interactive surfaces so TV D-pad focus reaches both the release and its Play button
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => openCollection(
                    context,
                    id: r.id,
                    title: r.title,
                    thumb: r.thumb,
                  ),
                  child: Row(
                    children: [
                      Artwork(url: r.thumb, size: 72, radius: 10),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              S.newest,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.labelSmall?.copyWith(
                                color: p.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              r.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (r.subtitle != null &&
                                r.subtitle!.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                r.subtitle!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.bodySmall?.copyWith(
                                  color: p.textSecondary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                key: const ValueKey('latest-release-play'),
                onPressed: _play,
                tooltip: S.play,
                style: IconButton.styleFrom(
                  fixedSize: const Size.square(48),
                  backgroundColor: p.primary,
                  foregroundColor: p.onPrimary,
                  shape: const CircleBorder(),
                ),
                icon: _loading
                    ? SizedBox.square(
                        dimension: 18,
                        child: Spinner(color: p.onPrimary),
                      )
                    : const Icon(CupertinoIcons.play_fill, size: 24),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
