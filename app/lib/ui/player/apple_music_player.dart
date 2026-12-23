import 'package:flutter/cupertino.dart' show CupertinoIcons;

import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../data/room_controller.dart';
import '../../strings.dart';
import '../../theme/theme.dart';
import '../player_sheet.dart';
import '../widgets/artwork.dart';
import '../widgets/focus_nav.dart' show FocusTap;
import '../widgets/motion.dart';
import '../widgets/playback_bar.dart';
import '../widgets/volume_bar.dart';
import '../widgets/whole_pixel_clip.dart';
import 'classic_player.dart';
import '../connect_ui.dart';
import 'lyrics_ticker.dart';
import 'parts.dart';
import 'player_motion.dart';

/// The player of the style of the full cover: the cover runs across the whole width at the top and melts into the
/// colours behind it, the buttons are plain glyphs with no disc, and the row of icons has the lyrics, where the sound
/// goes and the queue (the comments and the sleep timer are first in the "…" of the song). With a picture to show, a panel
/// open, the places are the classic player's, with this style's look. On a screen on its side the cover runs across the
/// whole width of the player and up to its top edge, whatever the height.
class AppleMusicPlayer extends StatelessWidget {
  const AppleMusicPlayer({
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

  @override
  Widget build(BuildContext context) {
    // Full cover player uses bare icons and flat panel surfaces with no Liquid Glass layer inside the player.
    return LayoutBuilder(
      builder: (context, box) => playerIsCompact(context, box.maxHeight)
          ? _compact(context)
          : _tall(context, box.maxHeight),
    );
  }

  /// A phone on its side: the cover across the player and up to its top, melting into the colours behind it, with the
  /// song over its foot; the seek bar in one line and the buttons with Lyrics and Up next at the ends of them. A picture
  /// is as wide as the player at its top, and a panel takes the place of the cover under a line with the song.
  Widget _compact(BuildContext context) {
    final video = controller.snapshot.video;
    final cover = panel == NowPlayingPanel.cover;
    final inRoom = controller.snapshot.inRoom;
    final controls = Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      child: Column(
        children: [
          const SizedBox(height: 8),
          PlaybackBar(controller: controller, inline: true),
          const SizedBox(height: 2),
          CompactTransport(
            controller: controller,
            leading: PanelButton(
              icon: CupertinoIcons.quote_bubble,
              label: S.lyrics,
              target: NowPlayingPanel.lyrics,
              panel: panel,
              onPanel: onPanel,
            ),
            trailing: PanelButton(
              icon: CupertinoIcons.list_bullet,
              label: S.upNext,
              target: NowPlayingPanel.upNext,
              panel: panel,
              onPanel: onPanel,
            ),
          ),
          if (inRoom || controller.sleep.on)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (inRoom)
                  Expanded(
                    child: RoomStrip(controller: controller, compact: true),
                  ),
                SleepChip(controller: controller),
              ],
            ),
        ],
      ),
    );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: playerCompactWidthMax),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            children: [
              Expanded(
                child: PlayerSwitcher(
                  axis: Axis.vertical,
                  depth: cover ? 0 : 1,
                  child: cover
                      ? _CompactCover(
                          key: const ValueKey('cover'),
                          controller: controller,
                          current: current,
                          video: video,
                        )
                      : Padding(
                          key: ValueKey(panel),
                          padding: const EdgeInsets.only(top: 10),
                          child: PlayerPanelStage(
                            controller: controller,
                            current: current,
                            panel: panel,
                            onCover: () => onChoose(NowPlayingPanel.cover),
                            compact: true,
                          ),
                        ),
                ),
              ),
              controls,
            ],
          ),
        ),
      ),
    );
  }

  /// Lower than this the upright player has no room to spare: an open panel takes the running line's, and the last row
  /// stands nearer the foot.
  static const _short = 700.0;

  /// Lower still (the smallest phones), a panel takes the room of the volume and of the device's name too.
  static const _tiny = 600.0;

  Widget _tall(BuildContext context, double height) {
    final short = height < _short;
    final squeezed = panel != NowPlayingPanel.cover && short;
    final least = squeezed && height < _tiny;
    final p = context.palette;
    final inset = MediaQuery.paddingOf(context).top;
    // The cover runs up under the status bar; with a picture to show or a panel open the way out is the grabber, as in
    // the classic player
    final media = MediaQuery.of(context);
    // A tablet held up or a window as large: the cover still runs across all of it, and what is under it, and a panel,
    // stand in a column at the middle, with shuffle and repeat by the play button as Apple Music has them there
    final big = media.size.width >= 600 && media.size.height >= 700;
    Widget column(Widget child) => Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: big ? playerColumnMax : playerColumnMax * 1.5,
        ),
        child: child,
      ),
    );
    // In what it stands over, so that the place under it is as tall with a panel as with the cover: the height changing at
    // once made what was leaving jump before it moved
    Widget headed(Key key, Widget child) => LayoutBuilder(
      key: key,
      builder: (context, box) {
        // On the smallest phones the cover leaves its place lower than the head of a panel that is still going out
        final height = max(box.maxHeight, inset + 44 + 150);
        return OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: height,
          maxHeight: height,
          child: Column(
            children: [
              SizedBox(height: inset),
              // The way out in the middle and the button for Audio or Video on the right
              StaysPut(
                child: SizedBox(
                  height: 44,
                  width: double.infinity,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      PlayerGrabber(
                        color: p.textTertiary.withValues(alpha: 0.5),
                      ),
                      if (squeezed)
                        Positioned(
                          left: 12,
                          child: SleepChip(controller: controller),
                        ),
                      Positioned(
                        right: 12,
                        child: ModeToggle(controller: controller),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(child: column(child)),
            ],
          ),
        );
      },
    );
    return Column(
      children: [
        Expanded(
          child: PlayerSwitcher(
            axis: Axis.vertical,
            depth: panel == NowPlayingPanel.cover ? 0 : 1,
            child: switch (panel) {
              // A picture keeps its own frame, with margins, as in the classic player
              NowPlayingPanel.cover when controller.snapshot.video => headed(
                const ValueKey('cover'),
                PlayerCoverStage(
                  controller: controller,
                  current: current,
                  margin: _margin,
                ),
              ),
              NowPlayingPanel.cover => _FullCover(
                key: const ValueKey('cover'),
                controller: controller,
                current: current,
                column: big ? playerColumnMax : double.infinity,
              ),
              _ => headed(
                ValueKey(panel),
                PlayerPanelStage(
                  controller: controller,
                  current: current,
                  panel: panel,
                  onCover: () => onChoose(NowPlayingPanel.cover),
                ),
              ),
            },
          ),
        ),
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: big ? playerColumnMax : playerColumnMax * 1.5,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: _margin),
            child: Column(
              children: [
                const SizedBox(height: 4),
                // The lines of the lyrics, running, above the seek bar
                // Faded while a panel is open, its room kept so that the panel is not laid out anew under the fade
                if (!controller.snapshot.video &&
                    !squeezed &&
                    !(height < _tiny && controller.sleep.on))
                  PanelHides(
                    hidden: panel != NowPlayingPanel.cover,
                    child: LyricsTicker(controller: controller, track: current),
                  ),
                const SizedBox(height: 6),
                PlaybackBar(
                  controller: controller,
                  middle: controller.snapshot.video || kIsWeb
                      ? null
                      : PlayerQuality(controller: controller),
                ),
                TransportRow(controller: controller, shuffleRepeat: big),
                const SizedBox(height: 6),
                // Shown with a panel open too: faded in its kept room it gave nothing (owner 2026-12-22)
                if (!least && (!kIsWeb || controllingAnother(context)))
                  VolumeBar(controller: controller),
                const SizedBox(height: 4),
                PlayerToolbar(
                  controller: controller,
                  panel: panel,
                  onPanel: onPanel,
                ),
                if (!squeezed)
                  PlayerFootLine(controller: controller)
                else if (!least)
                  DeviceLine(controller: controller),
                if (controller.snapshot.inRoom) ...[
                  if (!controller.sleep.on) const SizedBox(height: 6),
                  RoomStrip(controller: controller),
                ],
                // The chip of the timer has a finger's height, which the gap under it takes in
                SizedBox(
                  height: short
                      ? 8
                      : controller.sleep.on && !controller.snapshot.inRoom
                      ? playerBottomGap - 22
                      : playerBottomGap,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The space at each side of the bars, the buttons and the song.
const _margin = 22.0;

/// [value] cut down to a whole number of device pixels. A mask that ends part-way through a pixel row leaves that row
/// partly unmasked, and the picture's last row then shows as a thin line across the screen (on a tablet whose pixel
/// ratio is not a whole number, the Tab S7); the same is done for the glow of `PlayerBackdrop`.
double _wholePixels(BuildContext context, double value) {
  final scale = MediaQuery.devicePixelRatioOf(context);
  return (value * scale).floor() / scale;
}

/// The cover across the whole width and as tall as the place gives it, its foot melting into what is behind; the song
/// stands over that foot, so that nothing is left empty between the cover and the seek bar.
class _FullCover extends StatelessWidget {
  const _FullCover({
    super.key,
    required this.controller,
    required this.current,
    this.column = double.infinity,
  });

  final RoomController controller;
  final QueueEntry current;

  /// The most the song's row takes across, at the middle: as wide as the controls under it.
  final double column;

  /// How far below the status bar the blur fades out.
  static const _blurFade = 40.0;

  /// The mask of the blur: full at the top, then easing off to nothing (a smooth step, in nine stops).
  static const _ease = [
    Color(0xFF000000),
    Color(0xF7000000),
    Color(0xE0000000),
    Color(0xB8000000),
    Color(0x80000000),
    Color(0x48000000),
    Color(0x1F000000),
    Color(0x07000000),
    Color(0x00000000),
  ];

  /// How far the song stands over the foot of the cover.
  static const _overlap = 56.0;

  /// About the height of the title, the artist and the star, and the gap above them (more with larger text).
  static double _titleHeight(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(64.0) + 12;

  @override
  Widget build(BuildContext context) {
    final sheet = PlayerSheetScope.of(context);
    final top = MediaQuery.paddingOf(context).top;
    return LayoutBuilder(
      builder: (context, box) {
        // The picture fills the width and what height there is, cropped to it; not taller than 1.4 of its width, where
        // the screen is much taller than it is wide
        final height = _wholePixels(
          context,
          min(
            box.maxWidth * 1.4,
            max(0.0, box.maxHeight - _titleHeight(context) + _overlap),
          ),
        );
        return SizedBox(
          height: box.maxHeight,
          child: Stack(
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: height,
                child: FullCoverPicture.footMelt.wrap(
                  CoverSlot(
                    controller: sheet,
                    child: FullCoverPicture(
                      pageCover: sheet.pageCover,
                      url: current.thumb,
                      width: box.maxWidth,
                      height: height,
                      melt: FullCoverPicture.footMelt,
                    ),
                  ),
                ),
              ),
              // Under the status bar the picture is blurred and a little darkened, so that the time and the notices on it
              // are not lost in the picture. The blur is a blurred copy of the cover laid over the sharp one, and it is
              // let through by a mask that thins out by an easing curve, so that the sharp picture comes up out of the
              // blur with no line where it begins
              if (top > 0) ...[
                // Not at the minimum of effects: the blur and its mask are two layers drawn over the picture
                if (!context.flat)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    height: _wholePixels(context, top + _blurFade),
                    child: ShaderMask(
                      blendMode: BlendMode.dstIn,
                      shaderCallback: (rect) => const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: _ease,
                      ).createShader(rect),
                      child: ClipRect(
                        child: OverflowBox(
                          alignment: Alignment.topCenter,
                          minHeight: height,
                          maxHeight: height,
                          child: ImageFiltered(
                            imageFilter: ui.ImageFilter.blur(
                              sigmaX: 12,
                              sigmaY: 12,
                              tileMode: TileMode.clamp,
                            ),
                            child: Artwork(
                              url: current.thumb,
                              size: height,
                              width: box.maxWidth,
                              radius: 0,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                // A little dark that thins out the same way
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: top + _blurFade,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        // Without the blur the dark carries the time and the notices alone, so it is stronger
                        colors: context.flat
                            ? const [
                                Color(0xA6000000),
                                Color(0x85000000),
                                Color(0x57000000),
                                Color(0x2E000000),
                                Color(0x0F000000),
                                Color(0x00000000),
                              ]
                            : const [
                                Color(0x73000000),
                                Color(0x5C000000),
                                Color(0x3A000000),
                                Color(0x1C000000),
                                Color(0x08000000),
                                Color(0x00000000),
                              ],
                        stops: const [0, 0.2, 0.45, 0.7, 0.88, 1],
                      ),
                    ),
                  ),
                ),
              ],
              // Audio or Video, on the picture, under the status bar
              Positioned(
                top: top + 4,
                right: 12,
                child: StaysPut(
                  child: ModeToggle(controller: controller, onPicture: true),
                ),
              ),
              // The way out, on the picture
              Positioned(
                top: top + 6,
                left: 0,
                right: 0,
                child: const StaysPut(
                  child: Center(child: PlayerGrabber(color: Color(0xB3FFFFFF))),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: max(0.0, height - _overlap),
                child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: column),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: _margin),
                      child: PlayerTitleRow(
                        controller: controller,
                        current: current,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The picture of the full cover, [width] by [height]. A place wider than tall (the card of a tablet, or beside the
/// pages on a phone on its side) shows the picture square, as wide as the place and cut at the top and foot: a wide crop
/// of a square cover held in the black of a 16:9 thumbnail would show the black at the sides, and the square's edges.
class FullCoverPicture extends StatelessWidget {
  const FullCoverPicture({
    super.key,
    required this.pageCover,
    required this.url,
    required this.width,
    required this.height,
    this.axis = Axis.vertical,
    this.melt = CoverMelt.none,
  });

  /// The mask over the full cover of a phone held upright: its foot melts into the colours behind it.
  static const footMelt = CoverMelt(footSolid: 0.45, footClear: 0.9);

  /// The mask over it on a screen on its side: its right edge melts.
  static const rightMelt = CoverMelt(rightSolid: 0.66, rightClear: 1);

  /// The mask over it in the column of a large window on its side: its foot and both its sides melt.
  static const columnMelt = CoverMelt(
    footSolid: 0.45,
    footClear: 0.9,
    leftSolid: 0.2,
    rightSolid: 0.8,
  );

  /// The mask the picture is drawn under, which the cover flying from or to it takes on (`player_motion.dart`).
  final CoverMelt melt;

  final GlobalKey pageCover;
  final String? url;
  final double width;
  final double height;

  /// The edge the mask over the picture melts away at: the foot, or the right edge on a screen on its side.
  final Axis axis;

  @override
  Widget build(BuildContext context) {
    final side = max(height, width);
    // The key is on the part that shows, which is where the cover flies to
    // The foot is left undrawn by a pixel row or two: the mask ends in a part row where the box stands at a half pixel,
    // and what is drawn there shows as a line across the cover (on the phone and the Tab S7)
    return MorphSlot(
      url: url,
      radius: 0,
      natural: side,
      melt: melt,
      child: WholePixelClip(
        key: pageCover,
        axis: axis,
        sides: melt.leftSolid > 0,
        child: OverflowBox(
          minHeight: side,
          maxHeight: side,
          child: Artwork(
            url: url,
            size: side,
            width: width,
            radius: 0,
            sharp: true,
            crossfade: true,
          ),
        ),
      ),
    );
  }
}

/// The cover of a phone on its side: across the whole width and up to the top edge, its foot melting into the colours
/// behind it, with the song over that foot. A picture (the video) is 16 to 9 across the width at the top instead, and
/// the song is under it.
class _CompactCover extends StatelessWidget {
  const _CompactCover({
    super.key,
    required this.controller,
    required this.current,
    required this.video,
  });

  final RoomController controller;
  final QueueEntry current;
  final bool video;

  /// The song stands this high over the foot of the cover.
  static const _overlap = 34.0;

  /// The foot of this smaller cover melts over more of it.
  static const melt = CoverMelt(footSolid: 0.52, footClear: 1);

  /// The song's line: the title and the artist.
  static const _titleHeight = 48.0;

  @override
  Widget build(BuildContext context) {
    final sheet = PlayerSheetScope.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final title = Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: PlayerTitleRow(
            controller: controller,
            current: current,
            dense: true,
          ),
        );
        if (video) {
          // The picture keeps its shape across the width; the song is under it
          return Stack(
            children: [
              Column(
                children: [
                  Expanded(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: box.maxHeight * 16 / 9,
                        ),
                        child: PlayerCoverArt(
                          controller: controller,
                          current: current,
                          size: box.maxWidth,
                        ),
                      ),
                    ),
                  ),
                  title,
                ],
              ),
              Positioned(
                top: 8,
                right: 10,
                child: ModeToggle(controller: controller, onPicture: true),
              ),
            ],
          );
        }
        final height = _wholePixels(
          context,
          max(0.0, box.maxHeight - _titleHeight + _overlap),
        );
        return Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: height,
              child: _CompactCover.melt.wrap(
                CoverSlot(
                  controller: sheet,
                  child: FullCoverPicture(
                    pageCover: sheet.pageCover,
                    url: current.thumb,
                    width: box.maxWidth,
                    height: height,
                    melt: _CompactCover.melt,
                  ),
                ),
              ),
            ),
            // Audio or Video, on the picture
            Positioned(
              top: 8,
              right: 10,
              child: ModeToggle(controller: controller, onPicture: true),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: max(0.0, height - _overlap),
              child: title,
            ),
          ],
        );
      },
    );
  }
}

/// What the stream or file playing right now is coded in ("Opus"), between the two times; a touch shows its bitrate and
/// sample rate too, for a while. Hidden until the player knows what it is playing (and never shown on the web, where
/// YouTube's frame hides it).
class PlayerQuality extends StatefulWidget {
  const PlayerQuality({
    super.key,
    required this.controller,
    this.alignment = Alignment.topCenter,
  });

  final RoomController controller;

  /// Where the words are in the place that answers a touch: level with the times of the bar, unless it stands elsewhere.
  final Alignment alignment;

  /// The height it keeps under the seek bar, whether the format is known yet or not: a finger's.
  static const height = 44.0;

  @override
  State<PlayerQuality> createState() => _PlayerQualityState();
}

class _PlayerQualityState extends State<PlayerQuality> {
  bool _whole = false;
  Timer? _back;

  void _touch() {
    _back?.cancel();
    setState(() => _whole = !_whole);
    if (_whole) {
      _back = Timer(Waits.offer, () => setState(() => _whole = false));
    }
  }

  @override
  void dispose() {
    _back?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: PlayerQuality.height,
    child: ValueListenableBuilder<PlayerPosition>(
      valueListenable: widget.controller.player,
      builder: (context, position, _) {
        final fmt = position.audioFormat;
        final full = fmt?.format() ?? '';
        if (fmt == null || full.isEmpty) return const SizedBox.shrink();
        final p = context.palette;
        final style = Theme.of(context).textTheme.labelMedium
            ?.copyWith(color: p.textSecondary);
        final codec = fmt.codec;
        final short = codec == null || codec.isEmpty ? full : codec;
        final text = _whole ? full : short;
        // Read whole at once: there is nothing for a touch to add
        return Semantics(
          container: true,
          label: S.soundFormat(full),
          excludeSemantics: true,
          child: FocusTap(
            semantic: false,
            onTap: _touch,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Align(
                alignment: widget.alignment,
                widthFactor: 1,
                child: AnimatedSwitcher(
                  duration: Motion.of(context, Motion.short),
                  child: Row(
                    key: ValueKey(_whole),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        CupertinoIcons.waveform,
                        size: 14,
                        color: p.textSecondary,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        // Large words on a narrow phone: shrunk rather than cut, as the last of them is a number
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(text, maxLines: 1, style: style),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
