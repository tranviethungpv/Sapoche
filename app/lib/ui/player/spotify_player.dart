import 'dart:async';

import '../widgets/glass.dart';

import 'dart:math';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../data/comments.dart';
import '../../data/models.dart';
import '../../data/music_models.dart';
import '../../data/room_controller.dart';
import '../../strings.dart';
import '../../theme/palette.dart';
import '../../theme/theme.dart';
import '../artist_page.dart' show openArtist;
import '../player_sheet.dart';
import '../connect_ui.dart';
import '../scope.dart';
import '../tv/tv.dart' show TvScope;
import '../cover_glow.dart';
import '../widgets/ask_builder.dart';
import '../widgets/like_button.dart';
import '../widgets/artwork.dart';
import '../widgets/flat_backdrop.dart' show CoverTone;
import '../widgets/low_rate_timer.dart';
import '../widgets/marquee_text.dart';
import '../widgets/playback_bar.dart';
import '../widgets/transport.dart';
import '../widgets/volume_bar.dart';
import '../widgets/whole_pixel_clip.dart';
import 'player_stage.dart';
import 'look.dart';
import 'lyrics_ticker.dart';
import 'parts.dart';
import 'player_motion.dart';
import 'rising_panel.dart';
import 'spotify_panels.dart';
import 'up_next_view.dart' show RepeatButton, ShuffleButton;
import '../widgets/motion.dart';

/// What the head of the card says the song is playing from: the list that plays, else its album, else the room, else who made it (a song with no
/// album would have the head say only "Now playing"). Null where none of them is known.
String? _playingFrom(RoomController c, QueueEntry current, String? album) {
  final label = c.snapshot.label;
  if (label != null && label.isNotEmpty) return label;
  if (album != null) return album;
  if (c.snapshot.inRoom) return S.room;
  final artist = current.artist.trim();
  return artist.isEmpty ? null : artist;
}

/// What the song is playing from, for the head of a player: the card's, and the TV's, which has "NOW PLAYING" before it
/// (it is read from far off, with nothing else to say what the screen is). The album comes when YouTube Music has said
/// which it is (the queue knows only the song).
class PlayingFromLine extends StatelessWidget {
  const PlayingFromLine({
    super.key,
    required this.controller,
    required this.current,
    this.textAlign = TextAlign.center,
  });

  final RoomController controller;
  final QueueEntry current;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return AskBuilder<SongRadio>(
      about: current.isLocal ? null : current.videoId,
      ask: (context) => AppScope.of(context).music.radio(current.videoId),
      builder: (context, async) {
        final album = async.data?.songOf(current.videoId)?.album;
        final line = _playingFrom(controller, current, album);
        if (!TvScope.of(context)) {
          return Text(
            line ?? S.nowPlaying,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: textAlign,
            style: theme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          );
        }
        return Text(
          line == null
              ? S.nowPlaying.toUpperCase()
              : '${S.nowPlaying.toUpperCase()} · $line',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: textAlign,
          style: theme.labelSmall?.copyWith(
            color: p.textSecondary,
            letterSpacing: 0.8,
            fontWeight: FontWeight.w700,
          ),
        );
      },
    );
  }
}

/// The player of the style of cards: the face of the song (the cover, the seek bar, the buttons with shuffle and repeat
/// beside the play button) fills the screen, and below it, as the page is scrolled, are cards: the lyrics, the artist,
/// the queue, the comments. A card opens its page whole, which Back closes first. On a screen on its side the face is
/// shorter: the cards are under the cover and the song in a column that scrolls, and the buttons stay at the foot.
class SpotifyPlayer extends StatelessWidget {
  const SpotifyPlayer({
    super.key,
    required this.controller,
    required this.current,
    required this.panel,
    required this.onPanel,
    required this.onChoose,
  });

  final RoomController controller;
  final QueueEntry current;
  final NowPlayingPanel panel;
  final ValueChanged<NowPlayingPanel> onPanel;
  final ValueChanged<NowPlayingPanel> onChoose;

  /// Whether [panel] comes up over the face, in the tall player ([rises]). The others take the place of the cover.
  static bool isOver(NowPlayingPanel panel) =>
      panel == NowPlayingPanel.lyrics || panel == NowPlayingPanel.upNext;

  /// Whether this window has the tall player, whose lyrics and queue are pages over it.
  static bool rises(BuildContext context) => !playerIsCompact(
    context,
    MediaQuery.sizeOf(context).height -
        MediaQuery.paddingOf(context).vertical,
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final height = box.maxHeight - MediaQuery.paddingOf(context).vertical;
      return playerIsCompact(context, height)
          ? SafeArea(
              child: _Compact(
                controller: controller,
                current: current,
                panel: panel,
                onPanel: onPanel,
                onChoose: onChoose,
              ),
            )
          : _Tall(
              controller: controller,
              current: current,
              panel: panel,
              onPanel: onPanel,
              onChoose: onChoose,
              height: height,
            );
    },
  );
}

class _Tall extends StatefulWidget {
  const _Tall({
    required this.controller,
    required this.current,
    required this.panel,
    required this.onPanel,
    required this.onChoose,
    required this.height,
  });

  final RoomController controller;
  final QueueEntry current;
  final NowPlayingPanel panel;
  final ValueChanged<NowPlayingPanel> onPanel;
  final ValueChanged<NowPlayingPanel> onChoose;
  final double height;

  @override
  State<_Tall> createState() => _TallState();
}

/// The space at each side of the song, the bar and the buttons, and how much of the width the cover takes: Spotify's
/// (`docs/systems/ui-spotify.md`).
const _margin = 28.0;
const _coverShare = 0.8;

/// How much of the first card shows at the foot of the face before the page is scrolled. Less in a room, whose strip
/// needs the height.
const _peek = 52.0;
const _peekInRoom = 24.0;

class _TallState extends State<_Tall> with SingleTickerProviderStateMixin {
  var _scroll = ScrollController(keepScrollOffset: false);

  /// What the face shows: the panel, or what it showed before one that comes up over it.
  late NowPlayingPanel _under = SpotifyPlayer.isOver(widget.panel)
      ? NowPlayingPanel.cover
      : widget.panel;
  late PlayerSheetController _sheet;

  bool get _covered => SpotifyPlayer.isOver(widget.panel);

  /// How far the page has given way to a panel: the cards are gone, and the page, wherever it was scrolled to, is back at
  /// its top with the cover's spring. Without it a panel opened from a card had the whole page jump there in one frame.
  late final _away = AnimationController(
    vsync: this,
    value: _under == NowPlayingPanel.cover ? 0 : 1,
    duration: const Duration(milliseconds: PlayerMotion.coverMs),
  );
  late final _cards = _away.drive(
    Tween(
      begin: 1.0,
      end: 0.0,
    ).chain(CurveTween(curve: const Interval(0, 0.4, curve: Curves.easeInOut))),
  );

  /// Where the page was scrolled to when the panel opened, and how far [_away] was then.
  double _from = 0, _began = 0;

  /// How far up the page still is on its way back to the top.
  double get _up {
    double left(double t) => 1 - const CoverSpring().transform(t);
    return _from == 0 || _away.value == 1
        ? 0
        : _from * left(_away.value) / left(_began);
  }

  /// The face is in the page that scrolls with the cover, and alone with a panel: the same one, so that what it shows
  /// goes from the one to the other ([PlayerSwitcher]) and is not built anew.
  final _faceKey = GlobalKey();
  final _cardsKey = GlobalKey();
  late final _physics = PullPhysics(blocked: () => _pulling);

  /// Whether a pull down from the top of the page is closing the player.
  bool _pulling = false;

  RoomController get _c => widget.controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sheet = PlayerSheetScope.of(context)..covered = _covered;
  }

  @override
  void didUpdateWidget(_Tall old) {
    super.didUpdateWidget(old);
    _sheet.covered = _covered;
    final was = _under != NowPlayingPanel.cover;
    if (!_covered) _under = widget.panel;
    final open = _under != NowPlayingPanel.cover;
    if (open == was) return;
    final still = PlayerMotion.of(context) != PlayerMotionLevel.full;
    if (open) {
      _from = _scroll.hasClients ? _scroll.offset : 0;
      _began = _away.value;
      still ? _away.value = 1 : _away.forward();
    } else {
      // Closed before it was back at its top, the page goes on from where it is
      if (_up > 0) {
        final before = _scroll;
        WidgetsBinding.instance.addPostFrameCallback((_) => before.dispose());
        _scroll = ScrollController(
          initialScrollOffset: _up,
          keepScrollOffset: false,
        );
      }
      still ? _away.value = 0 : _away.reverse();
    }
  }

  @override
  void dispose() {
    _sheet.covered = false;
    _away.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// The page is a scroll view, so the pull that closes the player does not reach the sheet by itself: what a drag
  /// down still asks for at the top of the page is given to it. From then on, until the finger lets go or the player is
  /// back up, the page does not scroll (`PullPhysics`): every movement of the finger, up as well as down, is the sheet's.
  /// Without that, a finger turned upwards would scroll the page under a sheet left half way, with its cover hanging
  /// where the pull had put it.
  bool _onScroll(ScrollNotification n) {
    final sheet = PlayerSheetScope.of(context);
    if (n is OverscrollNotification &&
        n.dragDetails != null &&
        (n.overscroll < 0 || _pulling)) {
      if (!_pulling) {
        _pulling = true;
        sheet.beginDrag();
      }
      sheet.dragBy(-n.overscroll, MediaQuery.sizeOf(context));
      // All the way up again and the finger still going up: the page is its own again
      if (n.overscroll > 0 && sheet.position.value >= 1) {
        _pulling = false;
        sheet.endDrag(0, startedClosed: false);
      }
    } else if (n is ScrollEndNotification && _pulling) {
      _pulling = false;
      sheet.endDrag(n.dragDetails?.primaryVelocity ?? 0, startedClosed: false);
    }
    return false;
  }

  /// The height of the running line of the lyrics.
  static const _line = 28.0;

  /// The space under it, which answers a touch with it.
  static const _lineGap = 20.0;

  Widget _face() {
    final panel = _under;
    final current = widget.current;
    const margin = _margin;
    return Center(
      key: _faceKey,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: playerColumnMax),
        child: Column(
          children: [
            const SizedBox(height: 2),
            // The way out on the left, what is playing from in the middle, the "…" of the song on the right. The two
            // buttons are as wide as each other, for the words to stand in the middle of the screen
            SizedBox(
              height: 52,
              child: Row(
                children: [
                  const SizedBox(width: 6),
                  const PlayerCloseButton(),
                  Expanded(
                    child: PlayingFromLine(controller: _c, current: current),
                  ),
                  PlayerMoreButton(
                    controller: _c,
                    current: current,
                    linesUnderCover: true,
                  ),
                  const SizedBox(width: 6),
                ],
              ),
            ),
            Expanded(
              child: PlayerSwitcher(
                axis: Axis.vertical,
                depth: panel == NowPlayingPanel.cover ? 0 : 1,
                child: switch (panel) {
                  NowPlayingPanel.cover => PlayerCoverStage(
                    key: const ValueKey('cover'),
                    controller: _c,
                    current: current,
                    margin: margin,
                    coverShare: _coverShare,
                    videoBleeds: true,
                    showMore: false,
                    gap: 12,
                    // The running line of the lyrics and the pill of the video stand between the cover and the title,
                    // and cost their height
                    bottom:
                        4 + _line + _lineGap + (current.isLocal ? 0 : ModePill.height),
                    lowered: true,
                    between: Column(
                      children: [
                        if (!_c.snapshot.video)
                          ValueListenableBuilder<bool>(
                            valueListenable: AppScope.of(
                              context,
                            ).settings.lyricsLine,
                            builder: (context, on, child) => Reveal(
                              shown: on,
                              axis: Axis.vertical,
                              child: child!,
                            ),
                            child: LyricsTicker(
                              controller: _c,
                              track: current,
                              height: _line,
                              gap: _lineGap,
                            ),
                          ),
                        ModePill(controller: _c),
                      ],
                    ),
                  ),
                  _ => PlayerPanelStage(
                    key: ValueKey(panel),
                    controller: _c,
                    current: current,
                    panel: panel,
                    onCover: () => widget.onChoose(NowPlayingPanel.cover),
                  ),
                },
              ),
            ),
            const SizedBox(height: 2),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: margin),
              child: PlaybackBar(controller: _c),
            ),
            const SizedBox(height: 4),
            // The buttons are wider than what is drawn in them: the drawings are what stands on the margin
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: margin - 12),
              child: Column(
                children: [
                  TransportRow(controller: _c, wide: true),
                  const SizedBox(height: 14),
                  PlayerToolbar(
                    controller: _c,
                    panel: panel,
                    onPanel: widget.onPanel,
                    kind: ToolbarKind.face,
                  ),
                ],
              ),
            ),
            if (controllingAnother(context) || _c.snapshot.inRoom)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: margin),
                child: Column(
                  children: [
                    if (controllingAnother(context)) VolumeBar(controller: _c),
                    if (_c.snapshot.inRoom) RoomStrip(controller: _c),
                  ],
                ),
              ),
            const SizedBox(height: 4),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // The face stops a little short of the screen: the top edge of the lyrics card shows under it, to say there is more
    // below. As tall with a panel open, for the seek bar and the buttons to stand still while it opens
    final face = SizedBox(
      height: widget.height - (_c.snapshot.inRoom ? _peekInRoom : _peek),
      child: _face(),
    );
    final open = _under != NowPlayingPanel.cover;
    final cards = Center(
      key: _cardsKey,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: playerColumnMax),
        child: FadeTransition(
          opacity: _cards,
          child: PlayerCards(
            controller: _c,
            current: widget.current,
            onChoose: widget.onChoose,
            // The button of the queue is on the face
            upNext: false,
          ),
        ),
      ),
    );
    final page = Stack(
      children: [
        if (open)
          // A page held open (a panel) is one screen, and does not scroll: a list in the panel that brings a line of its
          // own into view would move the page too. The cards are for the cover, and go
          ClipRect(
            child: AnimatedBuilder(
              animation: _away,
              builder: (context, child) =>
                  Transform.translate(offset: Offset(0, -_up), child: child),
              child: OverflowBox(
                alignment: Alignment.topCenter,
                minHeight: 0,
                maxHeight: double.infinity,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    face,
                    // Taken out by itself once gone: the face is not built again as the cover lands
                    ListenableBuilder(
                      listenable: _away,
                      child: IgnorePointer(child: cards),
                      builder: (context, child) =>
                          _away.isCompleted ? const SizedBox.shrink() : child!,
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: CustomScrollView(
              controller: _scroll,
              physics: _physics,
              slivers: [
                SliverToBoxAdapter(child: face),
                SliverToBoxAdapter(child: cards),
              ],
            ),
          ),
        // Past the cover the song stays in view: its name and the play button, held at the top
        ListenableBuilder(
          listenable: _scroll,
          builder: (context, _) {
            final past =
                !open &&
                _scroll.hasClients &&
                _scroll.offset > widget.height - 220;
            return Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: IgnorePointer(
                ignoring: !past,
                child: AnimatedOpacity(
                  opacity: past ? 1 : 0,
                  duration: Motion.of(context, Motion.quick),
                  child: ExcludeSemantics(
                    excluding: !past,
                    child: _StickyHeader(
                      controller: _c,
                      current: widget.current,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
    void close() => widget.onChoose(NowPlayingPanel.cover);
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(excluding: _covered, child: SafeArea(child: page)),
        RisingPanel(
          open: widget.panel == NowPlayingPanel.lyrics,
          onClose: close,
          child: SpotifyLyrics(
            controller: _c,
            current: widget.current,
            onClose: close,
          ),
        ),
        RisingPanel(
          open: widget.panel == NowPlayingPanel.upNext,
          onClose: close,
          gap: MediaQuery.paddingOf(context).top + 10,
          child: SpotifyQueue(
            controller: _c,
            current: widget.current,
            onClose: close,
          ),
        ),
      ],
    );
  }
}

/// The face of a phone on its side, a column that is short: "Playing from" in one line over a place that scrolls (the
/// cover and the song, then the cards), and the seek bar and the buttons held at the foot, with shuffle and repeat at the
/// ends of them. A panel opened from a card takes the place that scrolls, under a line with the song.
class _Compact extends StatelessWidget {
  const _Compact({
    required this.controller,
    required this.current,
    required this.panel,
    required this.onPanel,
    required this.onChoose,
  });

  final RoomController controller;
  final QueueEntry current;
  final NowPlayingPanel panel;
  final ValueChanged<NowPlayingPanel> onPanel;
  final ValueChanged<NowPlayingPanel> onChoose;

  RoomController get _c => controller;

  Widget _header(BuildContext context) {
    return SizedBox(
      height: 32,
      child: Row(
        children: [
          const SizedBox(width: 40),
          Expanded(
            // The album, when YouTube Music has said which it is (the queue knows only the song)
            child: PlayingFromLine(controller: _c, current: current),
          ),
          SizedBox(
            width: 40,
            child: PlayerMoreButton(
              controller: _c,
              current: current,
              compact: true,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cover = panel == NowPlayingPanel.cover;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: playerCompactWidthMax),
        child: Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 8),
          child: Column(
            children: [
              Expanded(
                child: PlayerSwitcher(
                  axis: Axis.vertical,
                  depth: cover ? 0 : 1,
                  child: cover
                      ? Column(
                          key: const ValueKey('cover'),
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              child: _header(context),
                            ),
                            Expanded(
                              child: _Scrolling(
                                controller: _c,
                                current: current,
                                onChoose: onChoose,
                              ),
                            ),
                          ],
                        )
                      : PlayerPanelStage(
                          key: ValueKey(panel),
                          controller: _c,
                          current: current,
                          panel: panel,
                          onCover: () => onChoose(NowPlayingPanel.cover),
                          compact: true,
                        ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  children: [
                    const SizedBox(height: 4),
                    PlaybackBar(controller: _c, inline: true),
                    CompactTransport(
                      controller: _c,
                      leading: ShuffleButton(controller: _c, bare: true),
                      trailing: RepeatButton(controller: _c, bare: true),
                    ),
                    if (_c.snapshot.inRoom)
                      RoomStrip(controller: _c, compact: true),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The column that scrolls in [_Compact]: the cover and the song, then the cards. The cover is as large as the place
/// leaves it after the song, with a little of the first card showing under, to say that there is more.
class _Scrolling extends StatelessWidget {
  const _Scrolling({
    required this.controller,
    required this.current,
    required this.onChoose,
  });

  final RoomController controller;
  final QueueEntry current;
  final ValueChanged<NowPlayingPanel> onChoose;

  /// The song under the cover, and what is left showing of the card under it.
  static const _title = 48.0;
  static const _peek = 16.0;

  @override
  Widget build(BuildContext context) {
    final video = controller.snapshot.video;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth - 32;
        final room = max(0.0, box.maxHeight - _title - 8 - _peek);
        final side = video
            ? min(room, width * 9 / 16)
            : min(width, max(room, 96.0));
        return ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (rect) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF000000), Color(0xFF000000), Color(0x00000000)],
            stops: [0, 0.88, 1],
          ).createShader(rect),
          // Under the mask: it ends on a whole pixel row, or the row it ends in is part unmasked
          child: WholePixelClip(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  SizedBox(
                    height: side,
                    child: CompactCover(
                      controller: controller,
                      current: current,
                      maxSide: width,
                    ),
                  ),
                  const SizedBox(height: 8),
                  PlayerTitleRow(
                    controller: controller,
                    current: current,
                    dense: true,
                    showMore: false,
                    extra: ModeToggle(controller: controller),
                  ),
                  PlayerCards(
                    controller: controller,
                    current: current,
                    onChoose: onChoose,
                    margin: 0,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _StickyHeader extends StatelessWidget {
  const _StickyHeader({required this.controller, required this.current});

  final RoomController controller;
  final QueueEntry current;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return CoverTone(
      url: current.thumb,
      builder: (context, tone) =>
          Material(color: tone ?? p.base, child: _row(context, p)),
    );
  }

  Widget _row(BuildContext context, Palette p) => Padding(
    padding: const EdgeInsets.fromLTRB(_margin, 8, 20, 8),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MarqueeText(
                current.title,
                style: Theme.of(context).textTheme.titleMedium,
                rounds: MarqueeText.playerRounds,
              ),
              Text(
                current.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: p.textSecondary),
              ),
            ],
          ),
        ),
        LikeButton(track: current, size: 28, plus: true),
        const SizedBox(width: 4),
        ListenableBuilder(
          listenable: controller.playState,
          builder: (context, _) => PlayPauseButton(
            playing: controller.isPlaying,
            starting: controller.isStarting,
            onPressed: controller.togglePlay,
            size: 40,
            white: true,
          ),
        ),
      ],
    ),
  );
}

/// The cards under the face. Each is a way into a page of the player, with a little of what is on it.
class PlayerCards extends StatefulWidget {
  const PlayerCards({
    super.key,
    required this.controller,
    required this.current,
    required this.onChoose,
    this.margin = _margin - 10,
    this.columns = 1,
    this.upNext = true,
  });

  final RoomController controller;
  final QueueEntry current;
  final ValueChanged<NowPlayingPanel> onChoose;

  /// The space at each side of the cards.
  final double margin;

  /// Two on a wide screen on its side: the lyrics and the artist at the left, more of the queue and the comments at the
  /// right.
  final int columns;

  /// Whether the queue has a card.
  final bool upNext;

  @override
  State<PlayerCards> createState() => _PlayerCardsState();
}

/// Asks for the lyrics and the artist of the song together, and shows the cards once both are known: the top of the
/// first one is in view under the face, and cards that come and go there one after the other would flicker.
class _PlayerCardsState extends State<PlayerCards> {
  /// How long the cards wait for the slower of the two.
  static const _patience = Duration(seconds: 2);

  Lyrics? _lyrics;
  ArtistPage? _artist;
  bool _hasArtist = false;

  /// The song [_lyrics] is of, and the one asked about last.
  String? _known, _asked;
  bool _ready = false;
  Timer? _late;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  @override
  void didUpdateWidget(PlayerCards old) {
    super.didUpdateWidget(old);
    _load();
  }

  @override
  void dispose() {
    _late?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final track = widget.current;
    if (_asked == track.videoId) return;
    _asked = track.videoId;
    final music = AppScope.of(context).music;
    Lyrics? lyrics;
    ArtistPage? artist;
    var sung = false, made = false;
    void show() {
      if (!mounted || _asked != track.videoId) return;
      setState(() {
        _ready = true;
        if (sung) {
          _lyrics = lyrics;
          _known = track.videoId;
        }
        if (made) {
          // A card that goes still says what it said
          _artist = artist ?? _artist;
          _hasArtist = artist != null;
        }
      });
    }

    var waited = false;
    _late?.cancel();
    _late = Timer(_patience, () {
      waited = true;
      show();
    });
    Future<void> words() async {
      try {
        lyrics = await music.lyrics(track);
      } on Object {
        lyrics = null;
      }
      sung = true;
      if (waited) show();
    }

    Future<void> maker() async {
      if (!track.isLocal) {
        try {
          final id = (await music.radio(track.videoId))
              .songOf(track.videoId)
              ?.artistId;
          artist = id == null ? null : await music.artist(id);
        } on Object {
          artist = null;
        }
      }
      made = true;
      if (waited) show();
    }

    await Future.wait([words(), maker()]);
    if (waited || _asked != track.videoId) return;
    _late?.cancel();
    show();
  }

  @override
  Widget build(BuildContext context) {
    final PlayerCards(:controller, :current, :onChoose, :margin) = widget;
    final upNext = controller.snapshot.upNext;
    final two = widget.columns > 1;
    final waiting = _known != current.videoId;
    final first = [
      Reveal(
        // While the lyrics of a song are on their way the card is as it was for the song before
        shown: _lyrics != null,
        axis: Axis.vertical,
        child: _LyricsCard(
          controller: controller,
          current: current,
          lyrics: waiting ? null : _lyrics,
          onTap: () => onChoose(NowPlayingPanel.lyrics),
        ),
      ),
      Reveal(
        shown: _hasArtist,
        axis: Axis.vertical,
        child: AnimatedSwitcher(
          duration: Motion.of(context, Motion.medium),
          child: _artist == null
              ? const SizedBox.shrink()
              : _ArtistCard(key: ValueKey(_artist!.id), artist: _artist!),
        ),
      ),
    ];
    final second = [
      if (widget.upNext && upNext.isNotEmpty)
        _UpNextCard(
          songs: upNext.take(two ? 5 : 3).toList(),
          onTap: () => onChoose(NowPlayingPanel.upNext),
        ),
      _CommentsCard(
        key: ValueKey('comments-${current.videoId}'),
        current: current,
        onTap: () => onChoose(NowPlayingPanel.comments),
      ),
    ];
    return AnimatedOpacity(
      opacity: _ready ? 1 : 0,
      duration: Motion.of(context, Motion.medium),
      child: Padding(
        padding: EdgeInsets.fromLTRB(margin, 8, margin, 32),
        child: two
            ? _TwoColumns(
                // A song with no lyrics by an artist with no page has nothing for the first column
                both: _lyrics != null || _hasArtist,
                first: Column(children: first),
                second: Column(children: second),
              )
            : Column(children: [...first, ...second]),
      ),
    );
  }
}

/// A card: a title, what is on the page it opens, a touch anywhere on it opens it.
class _Card extends StatelessWidget {
  const _Card({
    required this.title,
    required this.child,
    this.onTap,
    this.trailing,
    this.color,
    this.padding = const EdgeInsets.all(18),
  });

  final String title;
  final Widget child;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Color? color;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Glass(
        alone: true,
        tint: color,
        borderRadius: BorderRadius.circular(20),
        child: Semantics(
          button: onTap != null,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: padding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: theme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      ?trailing,
                    ],
                  ),
                  const SizedBox(height: 10),
                  child,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The lyrics, on the colour of the cover, bright enough for white words and black ones: sung lines are white, the coming
/// ones black, as Spotify has them. Two round buttons share the song and open the lyrics whole. A song without lyrics has
/// no card.
/// The cards side by side; [second] has the whole width while there is nothing in [first], and gives way as it comes.
class _TwoColumns extends StatelessWidget {
  const _TwoColumns({required this.both, required this.first, required this.second});

  final bool both;
  final Widget first;
  final Widget second;

  static const _gap = 14.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final half = (box.maxWidth - _gap) / 2;
      return TweenAnimationBuilder<double>(
        tween: Tween(end: both ? 1 : 0),
        duration: Motion.of(context, Motion.medium),
        curve: Curves.easeInOut,
        builder: (context, open, _) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // At its full width all the while, uncovered: its words are not laid out again at every step
            ClipRect(
              clipBehavior: open == 1 ? Clip.none : Clip.hardEdge,
              child: Align(
                alignment: Alignment.topRight,
                widthFactor: open,
                child: SizedBox(width: half, child: first),
              ),
            ),
            SizedBox(width: _gap * open),
            Expanded(child: second),
          ],
        ),
      );
    },
  );
}

class _LyricsCard extends StatelessWidget {
  const _LyricsCard({
    required this.controller,
    required this.current,
    required this.lyrics,
    required this.onTap,
  });

  final RoomController controller;
  final QueueEntry current;

  /// Null while they are on their way.
  final Lyrics? lyrics;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.titleLarge?.copyWith(
      fontWeight: FontWeight.w800,
      height: 1.3,
      color: Colors.white,
    );
    final lyrics = this.lyrics;
    final track = current;
    return CoverTone(
      url: track.thumb,
      builder: (context, tone) => _Card(
        title: S.lyrics,
        onTap: onTap,
        color: tone == null ? null : CoverGlow.forCard(tone),
        padding: const EdgeInsets.fromLTRB(18, 8, 8, 18),
        trailing: Row(
          children: [
            if (!track.isLocal)
              _CardButton(
                icon: CupertinoIcons.share,
                label: S.shareSong,
                onTap: () => controller.shareSong(track),
              ),
            _CardButton(
              icon: CupertinoIcons.arrow_up_left_arrow_down_right,
              label: S.show,
              onTap: onTap,
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.only(right: 10),
          child: MotionSize(
            alignment: Alignment.topCenter,
            child: lyrics == null
                ? Text('', style: style)
                // Lyrics with times run along with the song; without, the first lines
                : lyrics.synced
                ? _LiveLines(
                    key: ValueKey(track.videoId),
                    controller: controller,
                    lyrics: lyrics,
                    style: style,
                  )
                : Text(
                    (lyrics.plain ?? '').split('\n').take(5).join('\n'),
                    maxLines: 6,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
          ),
        ),
      ),
    );
  }
}

/// A dark round button at the head of a card.
class _CardButton extends StatelessWidget {
  const _CardButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onTap,
    tooltip: label,
    icon: DecoratedBox(
      decoration: const BoxDecoration(
        color: Color(0x73000000),
        shape: BoxShape.circle,
      ),
      child: SizedBox.square(
        dimension: 32,
        child: Icon(icon, size: 16, color: Colors.white),
      ),
    ),
    style: IconButton.styleFrom(
      fixedSize: const Size(48, 48),
      padding: EdgeInsets.zero,
    ),
  );
}

/// A few lines of the lyrics round the one being sung: white up to it and black after, and the window moves on as
/// the song does (the lines of the page itself are in `LyricsView`).
class _LiveLines extends StatefulWidget {
  const _LiveLines({
    super.key,
    required this.controller,
    required this.lyrics,
    required this.style,
  });

  final RoomController controller;
  final Lyrics lyrics;
  final TextStyle? style;

  @override
  State<_LiveLines> createState() => _LiveLinesState();
}

class _LiveLinesState extends State<_LiveLines> {
  /// A line lights up a little before it is sung, as in the page of the lyrics.
  static const _leadMs = 250;

  /// How many lines show, and how many of them come before the one being sung.
  static const _shown = 5;
  static const _before = 1;

  late final LowRateTimer _ticker = LowRateTimer(Waits.beat, _update);
  int _active = 0;

  RoomController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _c.player.addListener(_sync);
    _c.addListener(_sync);
    _active = _line();
    _ticker.run(_c.player.value.playing);
  }

  @override
  void dispose() {
    _c.player.removeListener(_sync);
    _c.removeListener(_sync);
    _ticker.dispose();
    super.dispose();
  }

  int _line() => widget.lyrics.lineAt(_c.positionMs() + _leadMs) ?? 0;

  void _sync() {
    _ticker.run(_c.player.value.playing);
    _update();
  }

  void _update() {
    if (!mounted) return;
    final line = _line();
    if (line != _active) setState(() => _active = line);
  }

  @override
  Widget build(BuildContext context) {
    final lines = widget.lyrics.lines;
    // The window starts one line before the one being sung and keeps its size at the end of the song
    final start = (_active - _before)
        .clamp(0, max(0, lines.length - _shown))
        .toInt();
    final end = min(lines.length, start + _shown);
    return AnimatedSwitcher(
      duration: Motion.of(context, Motion.long),
      child: Column(
        key: ValueKey(start),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = start; i < end; i++)
            if (lines[i].text.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: AnimatedDefaultTextStyle(
                  duration: Motion.of(context, Motion.long),
                  style: widget.style!.copyWith(
                    color: i <= _active ? Colors.white : Colors.black,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  child: Text(lines[i].text),
                ),
              ),
        ],
      ),
    );
  }
}

/// The artist of the song: a big picture with the name and how many follow, a touch goes to the artist's page. The
/// queue knows only the song, so who the artist is comes from YouTube Music ([PlayerCards]).
class _ArtistCard extends StatelessWidget {
  const _ArtistCard({super.key, required this.artist});

  final ArtistPage artist;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Glass(
        alone: true,
        borderRadius: BorderRadius.circular(20),
        child: Semantics(
          button: true,
          child: InkWell(
            onTap: () => openArtist(context, artist.id),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LayoutBuilder(
                  builder: (context, box) => Stack(
                    children: [
                      Artwork(
                        url: artist.thumb,
                        size: box.maxWidth / 1.5,
                        width: box.maxWidth,
                        radius: 0,
                        sharp: true,
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        child: DecoratedBox(
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0x99000000), Color(0x00000000)],
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(18),
                            child: Text(
                              S.aboutArtist,
                              style: theme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        artist.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (artist.subscribers != null)
                        Text(
                          S.subscribers(artist.subscribers!),
                          style: theme.bodyMedium?.copyWith(
                            color: p.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _UpNextCard extends StatelessWidget {
  const _UpNextCard({required this.songs, required this.onTap});

  final List<QueueEntry> songs;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return _Card(
      title: S.upNext,
      onTap: onTap,
      child: Column(
        children: [
          for (final song in songs)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Artwork(url: song.thumb, size: 44, radius: 6),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.bodyLarge,
                        ),
                        Text(
                          song.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.bodySmall?.copyWith(
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _CommentsCard extends StatefulWidget {
  const _CommentsCard({super.key, required this.current, required this.onTap});

  final QueueEntry current;
  final VoidCallback onTap;

  @override
  State<_CommentsCard> createState() => _CommentsCardState();
}

class _CommentsCardState extends State<_CommentsCard> {
  CommentsFeed? _feed;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Asked for when the card is built, which is when the page is scrolled near it
    if (_feed == null) {
      _feed = AppScope.of(context).comments.feed(widget.current.videoId);
      // Once the build is over: starting tells the feed's listeners, and one of them may be the card or the panel
      // fading out beside this one, which is not being built
      scheduleMicrotask(() {
        if (mounted) _feed?.start();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final feed = _feed!;
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: feed,
      builder: (context, _) {
        if (feed.off) return const SizedBox.shrink();
        final first = feed.comments.isEmpty ? null : feed.comments.first;
        return _Card(
          title: S.youtubeComments,
          trailing: feed.total == null
              ? null
              : Text(
                  feed.total!,
                  style: theme.labelMedium?.copyWith(color: p.textSecondary),
                ),
          onTap: widget.onTap,
          child: first == null
              ? Text(
                  feed.failed
                      ? S.commentsFailed
                      : feed.loading
                      ? ''
                      : S.commentsNone,
                  style: theme.bodyMedium?.copyWith(color: p.textSecondary),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      first.author,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.labelLarge?.copyWith(color: p.textSecondary),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      first.text,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: theme.bodyMedium,
                    ),
                  ],
                ),
        );
      },
    );
  }
}
