import 'dart:math' as math;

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
import 'widgets/player_backdrop.dart';
import 'widgets/motion.dart';
import 'widgets/focus_nav.dart';
import 'widgets/liquid/glass_snack_bar.dart';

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
              padding: SideInset.paddingOf(context),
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
                              child: CircularProgressIndicator(strokeWidth: 2),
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
        final split = SplitLayout.of(box);
        if (split != null) {
          return Scaffold(
            appBar: AppBar(
              clipBehavior: Clip.none,
              toolbarHeight: RoundBackButton.barHeight,
              leadingWidth: RoundBackButton.barWidth,
              leading: const RoundBackButton(),
              title: widget.title,
            ),
            body: _split(context, split),
          );
        }
        final hasCover = _page.thumb != null && _page.thumb!.isNotEmpty;
        return Scaffold(
          extendBodyBehindAppBar: true,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            systemOverlayStyle: hasCover ? CoverHeader.statusBarStyle : null,
            clipBehavior: Clip.none,
            toolbarHeight: RoundBackButton.barHeight,
            leadingWidth: RoundBackButton.barWidth,
            leading: const RoundBackButton(),
            title: widget.title,
          ),
          body: _column(context, box.maxWidth),
        );
      },
    );
  }

  /// A browser, a tablet on its side, a television: the picture, the buttons and what the artist says of themselves stay
  /// on the left, and the songs, the releases and the other artists take the rest, as the page of a playlist does.
  Widget _split(BuildContext context, SplitLayout split) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: splitMax),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: split.pad),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: split.left,
                child: SingleChildScrollView(
                  padding: EdgeInsets.only(
                    bottom: HomeShell.bottomInsetOf(context),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Hero(page: _page, available: split.cover, inset: 0, compact: split.phone),
                      _playRow(inline: true),
                      ..._about(context, inset: 0),
                    ],
                  ),
                ),
              ),
              SizedBox(width: split.gap),
              Expanded(
                child: ListView(
                  physics: const BouncingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  padding: EdgeInsets.only(
                    top: 8,
                    bottom: HomeShell.bottomInsetOf(context),
                  ),
                  children: _shelves(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _column(BuildContext context, double available) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    // In a big window the page keeps to a readable width, in the middle
    final gutter = ((available - 1100) / 2).clamp(0.0, double.infinity);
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
        _playRow(roundPlay: true),
      ],
    );
    return ListView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: EdgeInsets.fromLTRB(
        gutter,
        0,
        gutter,
        HomeShell.bottomInsetOf(context),
      ),
      children: [
        CoverHeader(
          url: _page.thumb,
          overlap: 44,
          fallback: Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 8),
            child: Container(
              width: 124,
              height: 124,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: p.primaryContainer,
              ),
              child: Icon(Icons.person_rounded, size: 54, color: p.primary),
            ),
          ),
          bottom: headerBottom,
        ),
        ..._shelves(context),
        ..._about(context),
      ],
    );
  }

  Widget _playRow({bool inline = false, bool roundPlay = false}) =>
      _page.topSongs.isNotEmpty || _page.topSongsId != null
      ? PlayRow(
          inline: inline,
          roundPlay: roundPlay,
          working: _working,
          onPlay: () => _play(shuffle: false),
          onShuffle: () => _play(shuffle: true),
          more: roundPlay
              ? MoreMenuButton(
                  style: roundButtonStyle(context),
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
                              Icons.person_rounded,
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
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : null,
                  onSelected: _menu,
                  lines: [
                    MenuLine('next', Icons.playlist_play_rounded, S.playNext),
                    MenuLine('queue', Icons.queue_music_rounded, S.addToQueue),
                  ],
                )
              : null,
        )
      : const SizedBox.shrink();

  /// What the artist has: the latest release card, best known songs, releases, YouTube Music shelves, and similar artists.
  List<Widget> _shelves(BuildContext context) {
    final page = _page;
    final latest = _latestRelease;
    return [
      if (latest != null) _LatestReleaseCard(release: latest),
      TrackSection(
        title: S.topSongs,
        tracks: page.topSongs,
        asList: true,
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
                    const Icon(Icons.chevron_right_rounded, size: 18),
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

  /// What they say of themselves, shortened until it is touched; [inset] is how far from the edge the text begins.
  List<Widget> _about(BuildContext context, {double inset = 20}) {
    final page = _page;
    if (page.description == null) return const [];
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return [
      Padding(
        padding: EdgeInsets.fromLTRB(inset, 18, inset, 6),
        child: Text(S.aboutArtist, style: theme.titleMedium),
      ),
      Padding(
        padding: EdgeInsets.symmetric(horizontal: inset),
        child: FocusTap(
          onTap: () => setState(() => _open = !_open),
          child: MotionSize(
            milliseconds: 220,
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
      Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: EdgeInsets.only(left: math.max(inset - 12, 0)),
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
              duration: const Duration(milliseconds: 1400),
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
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: p.onPrimary,
                        ),
                      )
                    : const Icon(Icons.play_arrow_rounded, size: 24),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The picture of the artist across the page, with the name and what is known of their reach on it.
class _Hero extends StatelessWidget {
  const _Hero({required this.page, required this.available, this.inset = 20, this.compact = false});

  final ArtistPage page;

  /// The width the page has.
  final double available;

  /// The space kept clear on each side of the picture.
  final double inset;

  /// A phone on its side: the picture is too small to carry the name on it, so the name stands beside it.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    // A square on a phone; a wide banner on a big screen, where a square would be taller than the window
    final width = available - 2 * inset;
    if (compact) return _compact(context);
    final size = width;
    final height = width > 640 ? width * 0.36 : width;
    return Padding(
      padding: EdgeInsets.fromLTRB(inset, 4, inset, 0),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: SizedBox(
          width: width,
          height: height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              page.thumb == null
                  ? ColoredBox(
                      color: p.primaryContainer,
                      child: Icon(
                        Icons.person_rounded,
                        size: height * 0.3,
                        color: p.primary,
                      ),
                    )
                  // The picture is square, so a banner shows a band of it, from a little above its middle
                  : OverflowBox(
                      alignment: const Alignment(0, -0.35),
                      minWidth: size,
                      maxWidth: size,
                      minHeight: size,
                      maxHeight: size,
                      child: Artwork(
                        url: page.thumb,
                        size: size,
                        radius: 0,
                        sharp: true,
                      ),
                    ),
              // Dark at the bottom, so the name reads on any picture
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.45, 1],
                    colors: [Color(0x00000000), Color(0xB3000000)],
                  ),
                ),
              ),
              Positioned(
                left: 18,
                right: 18,
                bottom: 16,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      // A hyphen in a name ("Sơn Tùng M-TP") is not a place to break the line: "M-" above "TP"
                      page.name.replaceAll('-', '\u2011'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.headlineLarge?.copyWith(color: Colors.white),
                    ),
                    if (page.subscribers != null)
                      Text(
                        S.subscribers(
                          page.subscribers!.replaceAll(' subscribers', ''),
                        ),
                        style: theme.bodyMedium?.copyWith(
                          color: Colors.white.withValues(alpha: 0.85),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The picture at its size, and beside it the name and the reach, as there is no room on the picture for them.
  Widget _compact(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final size = available - 2 * inset;
    return Padding(
      padding: EdgeInsets.fromLTRB(inset, 4, inset, 0),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: SizedBox.square(
              dimension: size,
              child: page.thumb == null
                  ? ColoredBox(
                      color: p.primaryContainer,
                      child: Icon(Icons.person_rounded, size: size * 0.4, color: p.primary),
                    )
                  : Artwork(url: page.thumb, size: size, radius: 0, sharp: true),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  page.name.replaceAll('-', '\u2011'),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme.titleLarge,
                ),
                if (page.subscribers != null)
                  Text(
                    S.subscribers(page.subscribers!.replaceAll(' subscribers', '')),
                    style: theme.bodyMedium?.copyWith(color: p.textSecondary),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
