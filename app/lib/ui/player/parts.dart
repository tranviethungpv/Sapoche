import 'package:flutter/cupertino.dart' show CupertinoIcons;
import '../widgets/liquid/glass_snack_bar.dart';

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../../data/app_log.dart';
import '../../data/app_settings.dart' show PlayerStyle;
import '../../data/models.dart';
import '../../data/music_models.dart';
import '../../data/room_controller.dart';
import '../../format.dart';
import '../../strings.dart';
import '../../theme/palette.dart';
import '../../theme/theme.dart';
import '../chat_sheet.dart';
import '../members_sheet.dart';
import 'look.dart';
import 'player_menu_hint.dart';
import 'player_motion.dart';
import 'up_next_view.dart' show RepeatButton, ShuffleButton;
import 'video_controls.dart';
import '../player_sheet.dart';
import '../connect_ui.dart';
import '../scope.dart';
import '../sleep_sheet.dart';
import '../widgets/artwork.dart';
import '../widgets/avatars.dart';
import '../widgets/explicit_badge.dart';
import '../tv/tv.dart' show TvScope;
import '../widgets/focus_nav.dart';
import '../widgets/touch_box.dart';
import '../widgets/track_links.dart';
import '../widgets/track_menu.dart';
import '../widgets/like_button.dart';
import '../widgets/menu_lines.dart' show MenuLine;
import '../widgets/marquee_text.dart';
import '../widgets/motion.dart';
import '../widgets/transport.dart';
import '../widgets/video_frame.dart';
import '../widgets/video_view.dart';
import '../widgets/reactions.dart';

/// What the middle of the full player shows: the cover, or one of the panels that take its place.
enum NowPlayingPanel { cover, lyrics, upNext, comments }

/// Tablets get buttons a little bigger than a phone's, so that they keep up with the cover that has room to grow.
double playerScale(MediaQueryData media) =>
    media.size.shortestSide >= 600 ? 1.15 : 1.0;

/// Previous, play and next. By default the pink disc between two plain glyphs, which is how Sapoche's player has always
/// looked; the look of the player (`PlayerLook`) can make the disc white or take it away, and put shuffle and repeat
/// either side. Otherwise they live in Up Next, as in Apple Music.
class TransportRow extends StatelessWidget {
  const TransportRow({
    super.key,
    required this.controller,
    this.playSize = 72,
    this.shuffleRepeat,
    this.snug = false,
    this.wide = false,
  });

  final RoomController controller;
  final double playSize;

  /// Shuffle and repeat at the two edges of the place, and the rest at even distances between them, as Spotify has them.
  final bool wide;

  /// The five bare glyphs at the sizes and distances Apple Music has them on an iPad (`docs/systems/ui-apple.md`): they
  /// stand under a cover that is to be the largest thing there, whatever [playSize] says.
  final bool snug;

  /// Whether shuffle and repeat stand at the two ends; the look of the player says when this is null.
  final bool? shuffleRepeat;

  @override
  Widget build(BuildContext context) {
    final scale = playerScale(MediaQuery.of(context));
    final look = PlayerLookScope.of(context);
    // Without a disc the glyph is all there is, so it gets the room the disc would have had
    final bare = look.disc == PlayDisc.bare;
    final ends = shuffleRepeat ?? look.shuffleRepeat;
    if (snug) return _snug(look);
    // Shuffle and repeat take a place each at the sides: the rest is a little smaller to keep them on a narrow screen
    // The bare glyphs are as large as Apple Music's on an iPhone, measured on its pictures (`docs/systems/ui-apple.md`)
    final skip = bare
        ? 44.0
        : look.plus
        ? 48.0
        : ends
        ? 40.0
        : 52.0;
    return ListenableBuilder(
      listenable: controller.playState,
      builder: (context, _) => Row(
        mainAxisAlignment: wide
            ? MainAxisAlignment.spaceBetween
            : MainAxisAlignment.spaceEvenly,
        children: [
          if (ends)
            ShuffleButton(controller: controller, bare: true),
          SkipButton(
            forward: false,
            onPressed: controller.prev,
            size: skip * scale,
            fast: look.rewindGlyphs,
            tall: look.plus,
          ),
          PlayPauseButton(
            playing: controller.isPlaying,
            starting: controller.isStarting,
            onPressed: controller.togglePlay,
            size:
                (bare
                    ? playSize * 1.4
                    : ends
                    ? playSize * 0.9
                    : playSize) *
                scale,
            glyphSize: bare ? 60 * scale : null,
            filled: !bare,
            white: look.disc == PlayDisc.white,
          ),
          SkipButton(
            forward: true,
            onPressed: controller.next,
            size: skip * scale,
            fast: look.rewindGlyphs,
            tall: look.plus,
          ),
          if (ends)
            RepeatButton(controller: controller, bare: true),
        ],
      ),
    );
  }

  /// Where the middle of shuffle and of previous are, of the width of the row; repeat and next are their mirror.
  static const _endAt = 0.1115, _skipAt = 0.274;

  Widget _snug(PlayerLook look) => LayoutBuilder(
    builder: (context, box) {
      const end = 48.0, skip = 56.0, play = 56.0;
      double gap(double from, double to, double taken) =>
          max(0, (to - from) * box.maxWidth - taken);
      final edge = SizedBox(width: gap(0, _endAt, end / 2));
      final near = SizedBox(width: gap(_endAt, _skipAt, (end + skip) / 2));
      final far = SizedBox(width: gap(_skipAt, 0.5, (skip + play) / 2));
      return ListenableBuilder(
        listenable: controller.playState,
        builder: (context, _) => Row(
          children: [
            edge,
            ShuffleButton(controller: controller, bare: true, size: 20),
            near,
            SkipButton(
              forward: false,
              onPressed: controller.prev,
              size: 40,
              fast: look.rewindGlyphs,
            ),
            far,
            PlayPauseButton(
              playing: controller.isPlaying,
              starting: controller.isStarting,
              onPressed: controller.togglePlay,
              size: play,
              glyphSize: 60,
              filled: false,
            ),
            far,
            SkipButton(
              forward: true,
              onPressed: controller.next,
              size: 40,
              fast: look.rewindGlyphs,
            ),
            near,
            RepeatButton(controller: controller, bare: true, size: 20),
          ],
        ),
      );
    },
  );
}

/// Closes the player. The grabber of the upright player is too small a mark when the phone is on its side.
class PlayerCloseButton extends StatelessWidget {
  const PlayerCloseButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: PlayerSheetScope.of(context).close,
    tooltip: S.close,
    icon: const Icon(CupertinoIcons.chevron_down, size: 32),
    color: context.palette.textSecondary,
  );
}

/// The cover, or the picture when the song is shown as a video. It is the same in the upright player and on its side.
class PlayerCoverArt extends StatelessWidget {
  const PlayerCoverArt({
    super.key,
    required this.controller,
    required this.current,
    required this.size,
    this.pausedScale = 0.86,
  });

  final RoomController controller;
  final QueueEntry current;
  final double size;

  /// How large a paused cover is of its [size]. Less small where the controls under it are as wide as it is and stand
  /// close: a cover much smaller leaves them far off.
  final double pausedScale;

  /// The shadow under the cover, [t] being how far it is from paused to playing. A cover that does not shrink lies flat
  /// on the ground, with none.
  static List<BoxShadow> shadowsOf(BuildContext context, PlayerLook look, double t) =>
      context.shadowsOf([
        if (look.coverShrinks)
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.14 + 0.14 * t),
            blurRadius: 18 + 18 * t,
            offset: Offset(0, 8 + 10 * t),
          ),
      ]);

  @override
  Widget build(BuildContext context) {
    final sheet = PlayerSheetScope.of(context);
    final look = PlayerLookScope.of(context);
    // In a browser the picture is the frame of YouTube, which floats over this place
    if (kIsWeb && controller.snapshot.video && !sheet.covered) {
      return Center(
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: VideoFrameSlot(
            key: sheet.pageCover,
            radius: look.coverRadius,
            child: LayoutBuilder(
              builder: (context, box) => Artwork(
                url: current.thumb,
                size: box.maxWidth,
                radius: look.coverRadius,
                sharp: true,
              ),
            ),
          ),
        ),
      );
    }
    if (controller.snapshot.video && !kIsWeb) {
      return VideoView(
        key: const ValueKey('video'),
        controller: controller,
        cover: current,
        // A TV has its own bar and buttons over the picture, which a remote reaches: the touch controls would be a second set
        overlay: TvScope.of(context)
            ? null
            : VideoControls(controller: controller),
      );
    }
    final radius = look.coverRadius;
    return ListenableBuilder(
      listenable: controller.playState,
      // Paused covers shrink, like in Apple Music; the shadow settles with the cover rather than jumping ahead of it
      builder: (context, _) => TweenAnimationBuilder<double>(
        tween: Tween(end: controller.isPlaying || !look.coverShrinks ? 1 : 0),
        duration: Motion.of(context, Motion.spring),
        curve: Motion.bouncy,
        builder: (context, t, child) {
          final shadows = shadowsOf(context, look, t);
          return Transform.scale(
            scale: pausedScale + (1 - pausedScale) * t,
            // The place the cover flies to and from when the player changes, inside the scale so that a paused cover
            // leaves from the size it is seen at, and with its shadow
            child: MorphSlot(
              url: current.thumb,
              radius: radius,
              shadows: shadows,
              // The shadow goes with the cover that flies to the mini player: left here, it was a dark square in its place
              child: CoverSlot(
                controller: sheet,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(radius),
                    boxShadow: shadows,
                  ),
                  child: child,
                ),
              ),
            ),
          );
        },
        child: Artwork(
          key: sheet.pageCover,
          url: current.thumb,
          size: size,
          radius: radius,
          sharp: true,
          crossfade: true,
        ),
      ),
    );
  }
}

class PlayerTitleRow extends StatefulWidget {
  const PlayerTitleRow({
    super.key,
    required this.controller,
    required this.current,
    this.wrapLines = 1,
    this.showMore = true,
    this.dense = false,
    this.extra,
  });

  final RoomController controller;
  final QueueEntry current;

  /// The small player of a phone on its side: the title and the artist a size smaller, and the "…" with more in it
  /// (there is no row of icons to hold them).
  final bool dense;

  /// Something between the song and its heart: Audio or Video, in the small player.
  final Widget? extra;

  /// Whether the "…" of the song stands after the heart (the style of cards has it in the header instead).
  final bool showMore;

  /// How many lines the title may take before it runs: more than one only where the height has room for them, as the
  /// cover of a phone's player does while it keeps its size.
  final int wrapLines;

  @override
  State<PlayerTitleRow> createState() => _PlayerTitleRowState();
}

class _PlayerTitleRowState extends State<PlayerTitleRow> {
  MusicTrack? _song;
  bool _waiting = false;
  String? _askedFor;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ask();
  }

  @override
  void didUpdateWidget(PlayerTitleRow old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller && _waiting) {
      old.controller.removeListener(_ask);
      _waiting = false;
    }
    if (old.current.videoId != widget.current.videoId) {
      _song = null;
      _askedFor = null;
    }
    _ask();
  }

  @override
  void dispose() {
    if (_waiting) widget.controller.removeListener(_ask);
    super.dispose();
  }

  Future<void> _ask() async {
    final track = widget.current;
    if (track.isLocal) return;
    final showYear =
        PlayerLookScope.of(context).style == PlayerStyle.appleMusic;
    final needsRadio = !track.explicit || (showYear && track.year == null);
    if (!needsRadio) return;
    // Wait until the song has sound before calling the cached watch/next endpoint
    final starting = widget.controller.isStarting;
    if (starting != _waiting) {
      _waiting = starting;
      if (starting) {
        widget.controller.addListener(_ask);
      } else {
        widget.controller.removeListener(_ask);
      }
    }
    if (starting || _askedFor == track.videoId) return;
    _askedFor = track.videoId;
    try {
      final song = (await AppScope.of(context).music.radio(track.videoId))
          .songOf(track.videoId);
      if (mounted && widget.current.videoId == track.videoId && song != null) {
        setState(() => _song = song);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    // The star and the dots as large as Apple Music's: the glyphs of this font fill less of their box than Apple's
    final bareIcon = MediaQuery.sizeOf(context).shortestSide < 600 ? 27.0 : 24.0;
    final theme = Theme.of(context).textTheme;
    final p = context.palette;
    final look = PlayerLookScope.of(context);
    final current = widget.current;
    final dense = widget.dense;
    final explicit = current.explicit || (_song?.explicit ?? false);
    final rawYear = current.year ?? _song?.year;
    final year =
        look.style == PlayerStyle.appleMusic &&
            rawYear != null &&
            rawYear.isNotEmpty
        ? rawYear
        : null;
    final apple = look.style == PlayerStyle.appleMusic;
    final title = MarqueeText(
      current.title,
      style: dense
          ? theme.titleMedium?.copyWith(
              fontSize: look.star ? 17 : 16,
              fontWeight: apple ? FontWeight.w600 : FontWeight.w700,
            )
          : apple
          ? theme.titleMedium?.copyWith(fontSize: 18)
          : theme.headlineSmall?.copyWith(fontSize: 18),
      rounds: MarqueeText.playerRounds,
      wrapLines: widget.wrapLines,
    );
    return Row(
      children: [
        // The picture stands where the cover was: the cover is by the name then
        if (look.plus && !dense && widget.controller.snapshot.video) ...[
          Artwork(url: current.thumb, size: 48, radius: 4),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (explicit)
                Row(
                  children: [
                    Flexible(child: title),
                    const SizedBox(width: 6),
                    ExplicitBadge(
                      size: dense ? 16 : 18,
                      color: p.textSecondary,
                    ),
                  ],
                )
              else
                title,
              SizedBox(height: dense ? 0 : 2),
              _ArtistLine(
                controller: widget.controller,
                current: current,
                dense: dense,
                year: year,
              ),
            ],
          ),
        ),
        ?widget.extra,
        // Full cover uses bare star and More icons beside the title, as Apple Music iOS 27 does
        if (look.star) ...[
          LikeButton(track: current, size: dense ? 22 : bareIcon, star: true),
          if (widget.showMore)
            PlayerMoreButton(
              controller: widget.controller,
              current: current,
              compact: dense,
              iconSize: dense ? null : bareIcon,
            ),
        ] else ...[
          LikeButton(
            track: current,
            size: dense ? 24 : 31,
            plus: look.plus,
          ),
          if (widget.showMore)
            PlayerMoreButton(
              controller: widget.controller,
              current: current,
              compact: dense,
            ),
        ],
      ],
    );
  }
}

/// The artist of the song, and after it, small and still, the release year (Full cover only) and how many watched it
/// ("1.8B views"). It comes after a request of its own, once the song has sound, so it only narrows the line when it
/// arrives and nothing moves down.
class _ArtistLine extends StatefulWidget {
  const _ArtistLine({
    required this.controller,
    required this.current,
    this.dense = false,
    this.year,
  });

  final RoomController controller;
  final QueueEntry current;
  final bool dense;
  final String? year;

  @override
  State<_ArtistLine> createState() => _ArtistLineState();
}

class _ArtistLineState extends State<_ArtistLine> {
  ({int count, bool plays})? _views;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_views == null) _ask();
  }

  @override
  void didUpdateWidget(_ArtistLine old) {
    super.didUpdateWidget(old);
    if (old.current.videoId != widget.current.videoId) {
      _views = null;
      _ask();
    }
  }

  /// The style of cards has the artist alone there, as Spotify does.
  bool get _counts =>
      PlayerLookScope.of(context).style != PlayerStyle.spotify;

  /// Whether it is waiting for the song to have sound (it listens to the controller until it does).
  bool _waiting = false;

  @override
  void dispose() {
    if (_waiting) widget.controller.removeListener(_ask);
    super.dispose();
  }

  Future<void> _ask() async {
    final track = widget.current;
    if (track.isLocal || !_counts) return;
    // The start of a song has the network to itself: the count is asked for once it has sound
    final starting = widget.controller.isStarting;
    if (starting != _waiting) {
      _waiting = starting;
      if (starting) {
        widget.controller.addListener(_ask);
      } else {
        widget.controller.removeListener(_ask);
      }
    }
    if (starting) return;
    // A list that showed the song has said already how many watched it, and that is the number
    if (AppScope.of(context).music.seenViews(track.videoId) != null) return;
    final views = await AppScope.of(context).music.viewCount(track);
    if (mounted && widget.current.videoId == track.videoId) {
      setState(() => _views = views);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final track = widget.current;
    final look = PlayerLookScope.of(context);
    final apple = look.style == PlayerStyle.appleMusic;
    // A file on this phone has no YouTube artist to go to, so its name is not made to look like a link
    final style = apple
        ? theme.bodyLarge?.copyWith(
            color: p.textSecondary,
            fontSize: widget.dense ? 13 : 18,
          )
        : theme.titleMedium?.copyWith(
            color: p.textSecondary,
            fontWeight: FontWeight.w500,
            fontSize: widget.dense ? 13 : null,
          );
    final seen = _counts
        ? AppScope.of(context).music.seenViews(track.videoId)
        : null;
    final views = _views;
    final count =
        seen ??
        (views == null ? null : formatViews(views.count, plays: views.plays));
    final year = widget.year;
    final tail = apple
        ? theme.bodyLarge?.copyWith(
            color: p.textSecondary,
            fontSize: widget.dense ? 13 : 18,
          )
        : theme.titleMedium?.copyWith(
            color: p.textSecondary,
            fontSize: widget.dense ? 13 : null,
          );
    Widget artist(String name) {
      final line = MarqueeText(
        name,
        style: style,
        rounds: MarqueeText.playerRounds,
      );
      if (track.isLocal) return line;
      return FocusTap(onTap: () => openArtistOf(context, track), child: line);
    }

    // When the line is tight, drop the year first, then the count, and never cut the artist to keep either.
    final candidates = <String>[
      if (year != null && count != null) '$year · $count',
      ?count,
      if (year != null && count == null) year,
    ];
    if (candidates.isEmpty) return artist(track.artist);
    return LayoutBuilder(
      builder: (context, box) {
        double width(String text, TextStyle? style) => (TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout()).width;
        if (track.artist.isEmpty) {
          for (final item in candidates) {
            if (width(item, tail) <= box.maxWidth) {
              return Text(item, maxLines: 1, softWrap: false, style: tail);
            }
          }
          return artist(track.artist);
        }
        final name = width(track.artist, style);
        for (final item in candidates) {
          final text = ' · $item';
          if (name + width(text, tail) <= box.maxWidth) {
            return Row(
              children: [
                Flexible(child: artist(track.artist)),
                Text(text, maxLines: 1, softWrap: false, style: tail),
              ],
            );
          }
        }
        return artist(track.artist);
      },
    );
  }
}

/// The "…" of the song: the menu every song row has, without putting the song that is playing on the queue. The sleep
/// timer and the comments come first in it, each with a line that says how it stands.
class PlayerMoreButton extends StatelessWidget {
  const PlayerMoreButton({
    super.key,
    required this.controller,
    required this.current,
    this.compact = false,
    this.bar = false,
    this.linesUnderCover = false,
    this.iconSize,
  });

  final RoomController controller;
  final QueueEntry current;

  /// The small player has no row of icons: where the sound goes is in the menu.
  final bool compact;

  /// In the bar over the pages, where there is no panel yet: the comments open the player on them.
  final bool bar;

  /// Where the running line of the lyrics is: the menu can turn it off.
  final bool linesUnderCover;

  /// Of the dots; 24 when null.
  final double? iconSize;

  @override
  Widget build(BuildContext context) {
    final snapshot = controller.snapshot;
    final who = current.addedBy == snapshot.you
        ? S.you
        : snapshot.nameOf(current.addedBy);
    // The TV's player keeps a button for each of them
    final tv = TvScope.of(context);
    final extra = [
      if (compact && showsConnectButton(context))
        MenuLine('output', connectLook(context, controller).icon, connectLook(context, controller).tooltip),
    ];
    final menu = TrackMenu(
      track: current,
      iconSize: iconSize,
      addedBy: who.isEmpty ? null : who,
      leadOf: tv ? null : () => _first(context),
      extra: extra,
      onExtra: (value) => switch (value) {
        'sleep' => showSleepSheet(context, controller),
        'lyrics-line' => _switchLyricsLine(context),
        'output' => openConnect(context, controller),
        'comments' =>
          bar
              ? PlayerSheetScope.of(context).openOn(PlayerPanel.comments)
              : PlayerLookScope.panelOf(
                  context,
                )?.call(NowPlayingPanel.comments),
        _ => null,
      },
    );
    return bar || tv ? menu : PlayerMenuHint(child: menu);
  }

  void _switchLyricsLine(BuildContext context) {
    final line = AppScope.of(context).settings.lyricsLine;
    line.value = !line.value;
    AppLog.k('ui', 'lyrics under the cover: ${line.value ? 'on' : 'off'}');
  }

  /// The sleep timer and the comments, with what is known of each as the menu opens.
  List<MenuLine> _first(BuildContext context) {
    final sleep = controller.sleep;
    return [
      MenuLine(
        'sleep',
        sleep.on ? CupertinoIcons.moon_fill : CupertinoIcons.moon,
        S.sleepTimer,
        subtitle: sleepStatusLine(controller),
      ),
      if (!current.isLocal)
        MenuLine(
          'comments',
          CupertinoIcons.chat_bubble,
          S.comments,
          subtitle: AppScope.of(context).comments.feed(current.videoId).total,
        ),
      if (linesUnderCover)
        MenuLine(
          'lyrics-line',
          CupertinoIcons.quote_bubble,
          S.lyricsLine,
          subtitle: AppScope.of(context).settings.lyricsLine.value
              ? S.noticesOn
              : S.noticesOff,
        ),
    ];
  }
}

/// The icons of the toolbar when off. The tertiary text colour is too faint over the glow of a cover (under 2:1 over a
/// bright one in the dark theme); the main text colour, a little softened, reads like the rest of the player.
Color _toolTint(Palette p) => p.text.withValues(alpha: 0.8);

/// Lyrics, the queue, the comments, the sleep timer and where the sound goes: the things to reach for while listening.
class PlayerToolbar extends StatelessWidget {
  const PlayerToolbar({
    super.key,
    required this.controller,
    required this.panel,
    required this.onPanel,
    this.kind,
  });

  final RoomController controller;
  final NowPlayingPanel panel;
  final ValueChanged<NowPlayingPanel> onPanel;

  /// Which buttons; the look of the player says when this is null.
  final ToolbarKind? kind;

  /// Room the lit sleep timer needs to say the hour it stops at, beside the other buttons; narrower, it is a lit icon.
  static const _pillWidth = 112.0;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final scale = playerScale(MediaQuery.of(context));
    // A browser plays through whatever the computer is set to: it has the button only to move the sound to another device
    final kind = this.kind ?? PlayerLookScope.of(context).toolbar;
    final connectShown = showsConnectButton(context);
    // The full cover has Apple Music's three (the sleep timer and the comments are in the "…"); a TV keeps them all, as a
    // remote reaches them faster there
    final three = kind == ToolbarKind.plain && !TvScope.of(context);
    final count = (connectShown ? 5 : 4) - (three ? 2 : 0);
    return LayoutBuilder(
      builder: (context, box) {
        // Five buttons of 52 are 260 wide: more than a phone of 320 dp leaves between the margins of the player
        final slot = min(52.0 * scale, box.maxWidth / count);
        final height = max(48.0, 44 * scale);
        final plain = kind == ToolbarKind.plain;
        final glyphSize = 26.0 * scale;
        Widget button(IconData icon, String label, NowPlayingPanel target) {
          final on = panel == target;
          return IconButton(
            onPressed: () => onPanel(target),
            tooltip: label,
            isSelected: on,
            icon: Icon(icon, size: glyphSize),
            style: _litStyle(context, lit: on, size: Size(slot, height)),
          );
        }

        final current = controller.snapshot.current;
        if (kind == ToolbarKind.face) {
          return Row(
            children: [
              if (connectShown)
                ConnectButton(controller: controller, width: slot, height: height),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: SleepChip(controller: controller),
                  ),
                ),
              ),
              if (current != null && !current.isLocal)
                IconButton(
                  onPressed: () => controller.shareSong(current),
                  tooltip: S.shareSong,
                  icon: Icon(CupertinoIcons.share, size: 24 * scale),
                  style: IconButton.styleFrom(
                    foregroundColor: _toolTint(p),
                    fixedSize: Size(slot, height),
                  ),
                ),
              button(
                CupertinoIcons.list_bullet,
                S.upNext,
                NowPlayingPanel.upNext,
              ),
            ],
          );
        }
        if (plain) {
          // Bare thin-stroke icons across the foot of the Full cover player, as in Apple Music iOS 27
          final items = [
            button(CupertinoIcons.quote_bubble, S.lyrics, NowPlayingPanel.lyrics),
            if (connectShown)
              ConnectButton(
                controller: controller,
                width: slot,
                height: height,
                iconSize: glyphSize,
                outlined: true,
              ),
            if (!three) ...[
              SleepButton(
                controller: controller,
                width: slot,
                height: height,
                iconSize: glyphSize,
                pill: false,
              ),
              button(
                CupertinoIcons.chat_bubble,
                S.youtubeComments,
                NowPlayingPanel.comments,
              ),
            ],
            button(
              CupertinoIcons.list_bullet,
              S.upNext,
              NowPlayingPanel.upNext,
            ),
          ];
          if (items.length < 4) {
            // The outer two as far from the middle as Apple Music has them, wider than even gaps give: 125 on a screen
            // of 440 (this place is the screen without the 22 at each side)
            final out = min(
              (box.maxWidth + 44) * 125 / 440,
              (box.maxWidth - slot) / 2,
            );
            return Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final (i, item) in items.indexed) ...[
                  if (i > 0)
                    SizedBox(
                      width: max(0, out * 2 / (items.length - 1) - slot),
                    ),
                  item,
                ],
              ],
            );
          }
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: items,
          );
        }
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            button(CupertinoIcons.quote_bubble, S.lyrics, NowPlayingPanel.lyrics),
            button(CupertinoIcons.list_bullet, S.upNext, NowPlayingPanel.upNext),
            // Not the bubble of the room's chat, which is a different thing
            button(
              CupertinoIcons.chat_bubble,
              S.youtubeComments,
              NowPlayingPanel.comments,
            ),
            SleepButton(
              controller: controller,
              width: slot,
              pill: box.maxWidth - (count - 1) * slot >= _pillWidth,
            ),
            if (connectShown) ConnectButton(controller: controller, width: slot),
          ],
        );
      },
    );
  }
}

/// The style of a tool that is filled with the accent while it is [lit]. The fill comes and goes with the colour of the
/// icon: a button's own background changes in one frame while its icon takes [_litFade], which left a dark icon on nothing.
ButtonStyle _litStyle(BuildContext context, {required bool lit, required Size size}) {
  final p = context.palette;
  final fade = Motion.of(context, _litFade);
  return IconButton.styleFrom(
    foregroundColor: lit ? p.onPrimary : _toolTint(p),
    fixedSize: size,
    animationDuration: fade,
    // In the pill the button is laid out as high as it is drawn: the pill has the 48
    tapTargetSize: size.height < kMinInteractiveDimension ? MaterialTapTargetSize.shrinkWrap : null,
  ).copyWith(
    backgroundBuilder: (_, _, child) => TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: lit ? p.primary : p.primary.withValues(alpha: 0)),
      duration: fade,
      builder: (_, color, child) => Ink(
        decoration: ShapeDecoration(color: color, shape: const StadiumBorder()),
        child: child,
      ),
      child: child,
    ),
  );
}

const _litFade = 200;

/// Lyrics or the queue as a button at the end of the row of buttons of the small player: lit while its panel is open, and
/// a second touch on it goes back to the cover.
class PanelButton extends StatelessWidget {
  const PanelButton({
    super.key,
    required this.icon,
    required this.label,
    required this.target,
    required this.panel,
    required this.onPanel,
  });

  final IconData icon;
  final String label;
  final NowPlayingPanel target;
  final NowPlayingPanel panel;
  final ValueChanged<NowPlayingPanel> onPanel;

  @override
  Widget build(BuildContext context) {
    final on = panel == target;
    return IconButton(
      onPressed: () => onPanel(target),
      tooltip: label,
      isSelected: on,
      icon: Icon(icon, size: 24),
      style: _litStyle(context, lit: on, size: const Size(44, 44)),
    );
  }
}

/// The row of buttons of the small player of a phone on its side: previous, play, next, and what the style puts at either
/// end of them (Lyrics and Up next, or shuffle and repeat). 52 high, the discs a little smaller than the upright player's.
class CompactTransport extends StatelessWidget {
  const CompactTransport({
    super.key,
    required this.controller,
    required this.leading,
    required this.trailing,
  });

  final RoomController controller;
  final Widget leading;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    final look = PlayerLookScope.of(context);
    final bare = look.disc == PlayDisc.bare;
    return SizedBox(
      height: 52,
      child: ListenableBuilder(
        listenable: controller.playState,
        builder: (context, _) => Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            leading,
            SkipButton(
              forward: false,
              onPressed: controller.prev,
              size: bare ? 32 : 28,
              fast: look.rewindGlyphs,
            ),
            PlayPauseButton(
              playing: controller.isPlaying,
              starting: controller.isStarting,
              onPressed: controller.togglePlay,
              size: bare ? 52 : 50,
              filled: !bare,
              white: look.disc == PlayDisc.white,
            ),
            SkipButton(
              forward: true,
              onPressed: controller.next,
              size: bare ? 32 : 28,
              fast: look.rewindGlyphs,
            ),
            trailing,
          ],
        ),
      ),
    );
  }
}

/// The cover, or the picture, in the place the small player keeps for it: as large as the place allows, left out when
/// what is left is under 96 (a cover that small shows nothing). A picture is as wide as the place and 16 to 9.
class CompactCover extends StatelessWidget {
  const CompactCover({
    super.key,
    required this.controller,
    required this.current,
    this.maxSide = 480,
  });

  final RoomController controller;
  final QueueEntry current;
  final double maxSide;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (controller.snapshot.video) {
        if (box.maxHeight < 54) return const SizedBox.shrink();
        return Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: box.maxHeight * 16 / 9),
            child: PlayerCoverArt(
              controller: controller,
              current: current,
              size: box.maxWidth,
            ),
          ),
        );
      }
      // A little room under it for its shadow, where it has one
      final shadow = PlayerLookScope.of(context).coverShrinks ? 10.0 : 0.0;
      final side = min(box.maxHeight - shadow, min(box.maxWidth, maxSide));
      if (side < 96) return const SizedBox.shrink();
      return Center(
        child: PlayerCoverArt(
          controller: controller,
          current: current,
          size: side,
        ),
      );
    },
  );
}

/// The sleep timer that runs, always on the face of the player of the full cover, whose row of icons has no button for
/// it: what is left, counting down, and a touch opens its sheet. Nothing while no timer is set.
class SleepChip extends StatefulWidget {
  const SleepChip({super.key, required this.controller});

  final RoomController controller;

  @override
  State<SleepChip> createState() => _SleepChipState();
}

class _SleepChipState extends State<SleepChip> {
  Timer? _tick;

  RoomController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _c.addListener(_watch);
    _watch();
  }

  @override
  void didUpdateWidget(SleepChip old) {
    super.didUpdateWidget(old);
    if (old.controller == _c) return;
    old.controller.removeListener(_watch);
    _c.addListener(_watch);
    _watch();
  }

  @override
  void dispose() {
    _c.removeListener(_watch);
    _tick?.cancel();
    super.dispose();
  }

  /// Counts only while there is an hour to count to.
  void _watch() {
    final counts = _c.sleep.mode == SleepMode.time;
    if (counts == (_tick != null)) return;
    _tick?.cancel();
    _tick = counts
        ? Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}))
        : null;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _c,
    builder: (context, _) {
      final sleep = _c.sleep;
      if (!sleep.on) return const SizedBox.shrink();
      final p = context.palette;
      final endsAt = sleep.endsAt;
      return Semantics(
        container: true,
        button: true,
        label: S.sleepChip(sleepStatusLine(_c) ?? ''),
        onTap: () => showSleepSheet(context, _c),
        excludeSemantics: true,
        child: TouchBox(
          key: const ValueKey('sleep-chip'),
          semantic: false,
          onTap: () => showSleepSheet(context, _c),
          child: Container(
            padding: const EdgeInsets.fromLTRB(8, 4, 10, 4),
            decoration: BoxDecoration(
              color: p.primary,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(CupertinoIcons.moon_fill, size: 13, color: p.onPrimary),
                const SizedBox(width: 5),
                Text(
                  sleep.mode == SleepMode.time && endsAt != null
                      // Rounded up: it says 0:01 until the music stops
                      ? formatDuration(timeToSleep(endsAt).inMilliseconds + 999)
                      : S.sleepSongEnd,
                  maxLines: 1,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: p.onPrimary,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Opens the list of devices to play on: this one, the person's others, and the system's own outputs. Its icon says where
/// the sound goes (the device that plays while another does, else headphones, a speaker), and it is lit up while that is not
/// this device's own speaker.
class ConnectButton extends StatelessWidget {
  const ConnectButton({
    super.key,
    required this.controller,
    this.width = 52,
    this.height = 44,
    this.iconSize = 26,
    this.outlined = false,
  });

  final RoomController controller;
  final double width;
  final double height;
  final double iconSize;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final connect = connectOf(context);
    return ListenableBuilder(
      listenable: Listenable.merge([controller, ?connect]),
      builder: (context, _) {
        final look = connectLook(context, controller, outlined: outlined);
        return IconButton(
          onPressed: () => openConnect(context, controller),
          tooltip: look.tooltip,
          icon: Icon(look.icon, size: iconSize),
          style: _litStyle(context, lit: look.lit, size: Size(width, height)),
        );
      },
    );
  }
}

/// Opens the sleep timer; lit up, with the hour it stops at, while one is set (where there is room for the hour).
class SleepButton extends StatelessWidget {
  const SleepButton({
    super.key,
    required this.controller,
    required this.width,
    required this.pill,
    this.height = 44,
    this.iconSize = 26,
  });

  final RoomController controller;
  final double width;
  final double height;
  final double iconSize;

  /// Whether there is room to say the hour; without it a timer that is set is only lit.
  final bool pill;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final sleep = controller.sleep;
    if (sleep.on && pill) {
      return Flexible(
        child: TextButton.icon(
          onPressed: () => showSleepSheet(context, controller),
          icon: const Icon(CupertinoIcons.moon, size: 20),
          label: Text(
            sleepLabel(context, sleep),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          style: TextButton.styleFrom(
            foregroundColor: p.onPrimary,
            backgroundColor: p.primary,
            shape: const StadiumBorder(),
          ),
        ),
      );
    }
    return IconButton(
      onPressed: () => showSleepSheet(context, controller),
      tooltip: sleep.on ? sleepLabel(context, sleep) : S.sleepTimer,
      icon: Icon(CupertinoIcons.moon, size: iconSize),
      style: _litStyle(context, lit: sleep.on, size: Size(width, height)),
    );
  }
}

/// What a touch on Audio or Video does. The picture is this device's own choice and follows at once. The song also
/// changes to its other release (the music video, or the audio release) like YouTube Music's switch does: outside a
/// room for this device, in a room for everybody, because the queue is shared. A room only goes to the video
/// that way, not back: somebody else may be watching it.
Future<void> _chooseMode(BuildContext context, bool video) async {
  final controller = AppScope.roomOf(context);
  final music = AppScope.of(context).music;
  final messenger = ScaffoldMessenger.of(context);
  final snapshot = controller.snapshot;
  final current = snapshot.current;
  if (video == videoShown(context, controller)) return;
  await controller.setVideoMode(video);
  if (current == null ||
      (snapshot.inRoom && (!video || !snapshot.canControl))) {
    return;
  }
  MusicTrack? other;
  try {
    // Already the release asked for? A video that was reached from its audio release is known to be one
    if (video || music.audioOf(current) == null) {
      if (await music.isAudioRelease(current) == !video) return;
    }
    other = await music.otherRelease(current, video: video);
  } on Object {
    return; // no network: the picture alone
  }
  // The person may have moved on while YouTube was asked
  if (controller.snapshot.current?.id != current.id) return;
  if (other == null) {
    if (video) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(GlassSnackBar(content: Text(S.noVideoVersion)));
    }
    return;
  }
  await controller.swapVersion(current, other);
  if (snapshot.inRoom) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(GlassSnackBar(content: Text(S.videoForEveryone)));
  }
}

/// One button for Audio or Video: it shows the mode it goes to (the picture while the song is heard, the cover while
/// the picture shows). Not for a file on this phone, which has no video. [onPicture] draws a bare white glyph with a
/// subtle shadow so it reads over any bright or dark artwork or video frame without a disc or glass pill.
class ModeToggle extends StatelessWidget {
  const ModeToggle({
    super.key,
    required this.controller,
    this.onPicture = false,
  });

  final RoomController controller;
  final bool onPicture;

  @override
  Widget build(BuildContext context) {
    if (controller.snapshot.current?.isLocal ?? false) {
      return const SizedBox.shrink();
    }
    final video = videoShown(context, controller);
    final p = context.palette;
    return IconButton(
      onPressed: () => _chooseMode(context, !video),
      tooltip: video ? S.modeAudio : S.modeVideo,
      icon: Icon(
        video ? CupertinoIcons.music_note : Icons.ondemand_video_rounded,
        size: 24,
        shadows: onPicture
            ? const [
                Shadow(
                  color: Color(0x99000000),
                  blurRadius: 8,
                  offset: Offset(0, 1),
                ),
                Shadow(
                  color: Color(0x55000000),
                  blurRadius: 2,
                  offset: Offset(0, 0.5),
                ),
              ]
            : null,
      ),
      style: IconButton.styleFrom(
        foregroundColor: onPicture ? Colors.white : p.textSecondary,
        backgroundColor: Colors.transparent,
        fixedSize: const Size(44, 44),
      ),
    );
  }
}

/// Audio or Video in words, over the title of the song, as Spotify has it: the mode a touch goes to.
class ModePill extends StatelessWidget {
  const ModePill({super.key, required this.controller});

  final RoomController controller;

  /// Of the place it takes; the pill is drawn [_drawn] high in it.
  static const height = 48.0;
  static const _drawn = 32.0;

  @override
  Widget build(BuildContext context) {
    if (controller.snapshot.current?.isLocal ?? false) {
      return const SizedBox.shrink();
    }
    final video = videoShown(context, controller);
    final p = context.palette;
    void press() => _chooseMode(context, !video);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: SizedBox(
        height: height,
        child: MergeSemantics(
          child: TouchBox(
            onTap: press,
            child: Tooltip(
              message: video ? S.modeAudio : S.modeVideo,
              child: Material(
                color: const Color(0x73000000),
                shape: const StadiumBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  excludeFromSemantics: true,
                  onTap: press,
                  child: SizedBox(
                    height: _drawn,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 14, 0),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            video
                                ? CupertinoIcons.music_note
                                : Icons.ondemand_video_rounded,
                            size: 17,
                            color: p.text,
                          ),
                          const SizedBox(width: 7),
                          Text(
                            video ? S.switchToAudio : S.switchToVideo,
                            maxLines: 1,
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(
                                  color: p.text,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PlayerGrabber extends StatelessWidget {
  const PlayerGrabber({super.key, required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 5,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(3),
    ),
  );
}

/// Who is listening and whether this phone is in step with them, with the ways to react and to write to them.
class RoomStrip extends StatelessWidget {
  const RoomStrip({super.key, required this.controller, this.compact = false});

  final RoomController controller;

  /// Smaller icons for the compact player of a phone on its side while keeping ≥ 44 dp (48 dp padded) touch targets.
  final bool compact;

  @override
  Widget build(BuildContext context) => _row(context);

  Widget _row(BuildContext context) {
    final snapshot = controller.snapshot;
    return Row(
      children: [
        // Who is here: tapping opens the list of members
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => showMembersSheet(context),
          child: Padding(
            // 26/30 high faces plus padding to reach the 48 a finger needs
            padding: EdgeInsets.symmetric(vertical: compact ? 11 : 9),
            child: Semantics(
              label: S.listening(snapshot.listeningCount),
              child: AvatarStack(
                members: snapshot.members,
                size: compact ? 26 : 30,
                max: 3,
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: ListenableBuilder(
              listenable: controller.player,
              builder: (context, _) => SyncChip(controller: controller),
            ),
          ),
        ),
        // Full cover uses bare icons here too, matching its bottom toolbar (G6)
        if (PlayerLookScope.of(context).star && controller.hasChat) ...[
          ReactButton(
            controller: controller,
            size: compact ? 20 : 24,
          ),
          ChatButton(
            controller: controller,
            filled: true,
            color: context.palette.textTertiary,
            size: compact ? 20 : 24,
            style: compact
                ? IconButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size.square(44),
                  )
                : null,
          ),
        ] else ...[
          ReactButton(controller: controller),
          ChatButton(
            controller: controller,
            color: context.palette.textTertiary,
            size: 26,
          ),
        ],
      ],
    );
  }
}

/// Within this many ms of the room counts as in sync (the drift control aims well inside it).
const _inSyncMs = 80;

/// What the room's sync state is on this device: [label] in words, and [number] behind it (how far off, in ms or
/// seconds), which is for the person's own row of the list of members and not for the pill, where it changed with every
/// reading and was cut off when the label was long.
class SyncReading {
  const SyncReading(this.label, this.color, [this.number]);

  final String label;
  final Color color;
  final String? number;
}

/// The reading to show, or null when there is nothing to say: nobody else is listening, so there is nobody to be in
/// step with, or this device is stopped for a reason that is not the room's.
SyncReading? syncReading(RoomController controller, Palette p) {
  final snapshot = controller.snapshot;
  final player = controller.player.value;
  final drift = player.driftMs;
  if (snapshot.solo) return SyncReading(S.onYourOwn, p.primary);
  if (snapshot.listeningCount <= 1) return null;
  if (!controller.isPlaying) {
    // Stopped on this device by something outside the app while the room plays on: say so, and play catches up
    if (!(snapshot.wantsPlaying && player.heldBack)) return null;
    return SyncReading(S.pausedHere, p.textSecondary);
  }
  if (controller.isStarting) return SyncReading(S.buffering, p.textSecondary);
  // The network, not the app: this device plays a little behind the room until it can catch up
  if (player.weak && player.lagMs > _inSyncMs) {
    return SyncReading(
      S.weakNetworkLabel,
      p.textSecondary,
      S.behindBy(formatLag(player.lagMs)),
    );
  }
  if (drift == null) return SyncReading(S.syncing, p.textSecondary);
  if (drift.abs() <= _inSyncMs) {
    return SyncReading(S.inSync, p.success, formatDrift(drift));
  }
  // Off by an audible amount: the drift control is bringing this phone back
  return SyncReading(S.catchingUp, p.textSecondary, formatDrift(drift));
}

/// The room's sync state on this device, as a pill; a touch opens the list of members.
class SyncChip extends StatelessWidget {
  const SyncChip({super.key, required this.controller, this.margin});

  final RoomController controller;

  /// Room around the pill, left out with it while there is nothing to say.
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final reading = syncReading(controller, context.palette);
    if (reading == null) return const SizedBox.shrink();
    final label = reading.label;
    final color = reading.color;
    return TouchBox(
      onTap: () => showMembersSheet(context),
      // The state changes its colour, in step with the words: the words themselves change with every reading
      child: AnimatedContainer(
        duration: Motion.of(context, Motion.medium),
        margin: margin,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: Motion.of(context, Motion.medium),
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 7),
            Flexible(
              child: AnimatedDefaultTextStyle(
                duration: Motion.of(context, Motion.medium),
                // Nearer to the text than the dot is: small words in the colour itself were 4:1 on their own tint
                style: Theme.of(context).textTheme.labelMedium!.copyWith(
                  color: Color.lerp(color, context.palette.text, 0.6),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                child: Text(label),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
