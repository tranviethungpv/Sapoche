import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../../data/app_log.dart';
import '../../data/models.dart';
import '../../data/room_controller.dart';
import '../../strings.dart';
import '../../theme/theme.dart';
import '../connect_ui.dart';
import '../player_sheet.dart';
import '../widgets/edge_fade.dart';
import '../widgets/playback_bar.dart';
import '../widgets/volume_bar.dart';
import 'apple_music_player.dart' show FullCoverPicture, PlayerQuality;
import 'comments_view.dart';
import 'landscape_player.dart' show snapRect, snapToPixels;
import 'lyrics_ticker.dart';
import 'lyrics_view.dart';
import 'parts.dart';
import 'player_motion.dart';
import 'up_next_view.dart';

/// Where the player of the full cover puts its parts in the window of a tablet on its side or a computer, as Apple Music
/// does on an iPad: one column in the middle (the cover, the song, its bar and buttons), which goes to the left when a
/// panel opens at its right (`docs/systems/ui-apple.md`, "iPad"). The cover in it is Sapoche's own, not Apple's plain
/// square (owner 2026-12-23): it runs up to the window's top, and its foot and sides melt into the colours behind it.
@immutable
class CentredFrame {
  const CentredFrame({
    required this.column,
    required this.art,
    required this.panel,
    required this.ticker,
  });

  /// Whether a window of [size] has the room for it; lower or narrower, the player on its side of a phone is drawn.
  static bool fits(Size size, EdgeInsets padding) =>
      size.width > size.height &&
      size.width - padding.horizontal >= 760 &&
      size.height - padding.vertical >= 540;

  /// The row at the top (the way out, Audio or Video) and the one at the foot (the output, the lyrics, the queue).
  static const head = 40.0;
  static const foot = 50.0;

  /// The song, its bar, its buttons and the volume under the cover, and the gap between them and the cover.
  /// As close together as Apple's: every dp here is one the cover does not have.
  static const _controls = 160.0;
  static const _volume = 52.0;

  /// What the quality of the sound takes under the times, for a finger to find it. Only a high window has it there: in
  /// a lower one it stands in the row at the foot, and the cover is that much larger.
  static const _quality = 26.0;
  static const _ticker = 30.0;
  static const _gap = 8.0;

  /// How far the song stands over the melted foot of the cover.
  static const _overlap = 56.0;

  /// The cover with the controls under it.
  final Rect column;

  /// The cover, or the picture of a video, at the top of [column].
  final Size art;

  /// How wide the song and its controls are, under the middle of the cover: within what of it does not melt away.
  double get controls =>
      math.max(340.0, math.min(art.width * 0.84, 560.0)).floorToDouble();

  /// Where a panel is; it stays the same while the panel is closed, for it to fade out there.
  final Rect panel;

  /// Whether the running line of the lyrics has the height it needs, and with it the quality of the sound.
  final bool ticker;

  factory CentredFrame.of(
    Size size,
    EdgeInsets padding, {
    required bool open,
    required bool video,
    required bool volume,
    required double ratio,
  }) {
    final margin = size.width < 1000 ? 40.0 : 56.0;
    final between = size.width < 1000 ? 40.0 : 64.0;
    final left = padding.left + margin;
    final u = size.width - padding.horizontal - 2 * margin;
    final top = padding.top + head;
    final v = size.height - padding.bottom - foot - top;
    final ticker = !video && v >= 680;
    final under =
        _gap +
        _controls +
        (volume ? _volume : 0) +
        (ticker ? _ticker + (kIsWeb ? 0 : _quality) : 0);
    // The cover is as large open as closed, so that the column only slides; a picture gives way to the panel
    double whole(double v) => (v * ratio).floor() / ratio;
    final double w, h;
    if (video) {
      final widest = open ? (u * 0.45).clamp(320.0, 560.0) : u * 0.78;
      h = math.max(90.0, math.min(v - under, widest * 9 / 16));
      w = h * 16 / 9;
    } else {
      // From the window's top, with the song over its foot: in a high window taller than it is wide
      final room = math.max(120.0, top + v - under + _gap + _overlap);
      w = whole(math.min(room, u * 0.5).clamp(120.0, 760.0));
      h = whole(math.min(room, w * 1.25));
    }
    final cw = math.max(w, 340.0);
    final panelW = math.min(u - cw - between, 640.0);
    final x = left + (u - (cw + between + panelW)) / 2;
    final block = video ? math.min(v, h + under) : top + v;
    return CentredFrame(
      // The place on whole pixels and the size as it is, for it to be the same open and closed
      column:
          Offset(
            snapToPixels(open ? x : left + (u - cw) / 2, ratio),
            video ? snapToPixels(top + (v - block) / 2, ratio) : 0,
          ) &
          Size(cw, block),
      art: Size(w, h),
      panel: snapRect(Rect.fromLTWH(x + cw + between, top, panelW, v), ratio),
      ticker: ticker,
    );
  }
}

/// The player of the full cover in the window of a tablet on its side or a computer ([CentredFrame]).
class CentredPlayer extends StatelessWidget {
  const CentredPlayer({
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

  static String? _told;

  static void _tell(Size size, bool open) {
    final line =
        'player landscape: tier=centred look=full '
        '${size.width.round()}x${size.height.round()} side=${open ? 'panel' : 'none'}';
    if (line == _told) return;
    _told = line;
    AppLog.k('ui', line);
  }

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final video = controller.snapshot.video;
    final open = panel != NowPlayingPanel.cover;
    final volume = !kIsWeb || controllingAnother(context);
    final level = PlayerMotion.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final f = CentredFrame.of(
          box.biggest,
          padding,
          open: open,
          video: video,
          volume: volume,
          ratio: ratio,
        );
        _tell(box.biggest, open);
        return Stack(
          children: [
            // The column slides as one, on the spring the covers fly on: nothing in it changes its size
            AnimatedPositioned.fromRect(
              rect: f.column,
              duration: level == PlayerMotionLevel.full && !video
                  ? const Duration(milliseconds: PlayerMotion.coverMs)
                  : Duration.zero,
              curve: const CoverSpring(),
              child: FadesAnew(
                at: open,
                on: level == PlayerMotionLevel.fade,
                child: _column(context, f, volume),
              ),
            ),
            Positioned.fromRect(
              rect: f.panel,
              child: IgnorePointer(
                ignoring: !open,
                child: PlayerSwitcher(
                  child: KeyedSubtree(
                    key: ValueKey(panel),
                    child: _panel(context, f),
                  ),
                ),
              ),
            ),
            Positioned(
              left: padding.left + 12,
              right: padding.right + 12,
              top: padding.top,
              height: CentredFrame.head,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Row(
                    children: [
                      const PlayerCloseButton(),
                      const Spacer(),
                      ModeToggle(controller: controller),
                    ],
                  ),
                  // On the picture where the column is under it
                  PlayerGrabber(
                    color: open || video
                        ? context.palette.text.withValues(alpha: 0.4)
                        : const Color(0xB3FFFFFF),
                  ),
                ],
              ),
            ),
            Positioned(
              left: padding.left + 28,
              right: padding.right + 28,
              bottom: padding.bottom + 2,
              height: 48,
              child: _foot(context, f, box.maxWidth),
            ),
          ],
        );
      },
    );
  }

  Widget _column(BuildContext context, CentredFrame f, bool volume) {
    final sheet = PlayerSheetScope.of(context);
    final video = controller.snapshot.video;
    const melt = FullCoverPicture.columnMelt;
    final under = video
        ? f.art.height + CentredFrame._gap
        : f.art.height - CentredFrame._overlap;
    return Stack(
      alignment: Alignment.topCenter,
      children: [
        SizedBox(
          width: f.art.width,
          height: f.art.height,
          child: video
              ? PlayerCoverArt(
                  controller: controller,
                  current: current,
                  size: f.art.width,
                )
              : melt.wrap(
                  Stack(
                    fit: StackFit.expand,
                    children: [
                      CoverSlot(
                        controller: sheet,
                        child: FullCoverPicture(
                          pageCover: sheet.pageCover,
                          url: current.thumb,
                          width: f.art.width,
                          height: f.art.height,
                          melt: melt,
                        ),
                      ),
                      // A little dark at the top for the grabber; the clock and the notices are not over the picture
                      const Align(
                        alignment: Alignment.topCenter,
                        child: SizedBox(
                          width: double.infinity,
                          height: 80,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Color(0x47000000),
                                  Color(0x1F000000),
                                  Color(0x00000000),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
        Positioned(
          top: under,
          bottom: 0,
          width: f.controls,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.topCenter,
            child: SizedBox(
              width: f.controls,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PlayerTitleRow(controller: controller, current: current),
                  if (f.ticker)
                    PanelHides(
                      hidden: panel != NowPlayingPanel.cover,
                      child: LyricsTicker(
                        controller: controller,
                        track: current,
                      ),
                    ),
                  PlaybackBar(
                    controller: controller,
                    snug: true,
                    middle: f.ticker && !kIsWeb
                        ? PlayerQuality(controller: controller)
                        : null,
                  ),
                  TransportRow(
                    controller: controller,
                    shuffleRepeat: true,
                    snug: true,
                  ),
                  if (volume) ...[
                    const SizedBox(height: 4),
                    VolumeBar(controller: controller),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _panel(BuildContext context, CentredFrame f) => switch (panel) {
    NowPlayingPanel.cover => const SizedBox.shrink(),
    NowPlayingPanel.lyrics => EdgeFade(
      top: 40,
      bottom: 40,
      child: LyricsView(
        controller: controller,
        track: current,
        large: f.panel.width >= 480,
      ),
    ),
    NowPlayingPanel.upNext => UpNextView(controller: controller, column: true),
    NowPlayingPanel.comments => CommentsPanel(
      controller: controller,
      track: current,
    ),
  };

  /// Where the sound goes at the left, the room in the middle, the lyrics and the queue at the right.
  Widget _foot(BuildContext context, CentredFrame f, double width) => Row(
    children: [
      Expanded(
        child: Row(
          children: [
            if (showsConnectButton(context))
              ConnectButton(
                controller: controller,
                width: 48,
                height: 48,
                iconSize: 24,
                outlined: true,
              ),
            Flexible(child: DeviceLine(controller: controller, top: 0)),
            if (!f.ticker && !kIsWeb && !controller.snapshot.video)
              Flexible(
                child: PlayerQuality(
                  controller: controller,
                  alignment: Alignment.center,
                ),
              ),
            if (controller.sleep.on) ...[
              const SizedBox(width: 10),
              SleepChip(controller: controller),
            ],
          ],
        ),
      ),
      if (controller.snapshot.inRoom)
        SizedBox(
          width: (width * 0.36).clamp(260.0, 420.0),
          child: RoomStrip(controller: controller),
        ),
      Expanded(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            for (final (icon, label, target) in [
              (CupertinoIcons.quote_bubble, S.lyrics, NowPlayingPanel.lyrics),
              (CupertinoIcons.list_bullet, S.upNext, NowPlayingPanel.upNext),
            ]) ...[
              const SizedBox(width: 8),
              PanelButton(
                icon: icon,
                label: label,
                target: target,
                panel: panel,
                onPanel: onPanel,
              ),
            ],
          ],
        ),
      ),
    ],
  );
}
