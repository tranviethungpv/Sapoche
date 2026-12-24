import 'dart:math';

import 'package:flutter/material.dart';

import '../../data/app_settings.dart' show PlayerStyle;
import '../../data/models.dart';
import '../../data/room_controller.dart';
import '../../strings.dart';
import '../../theme/theme.dart';
import 'comments_view.dart';
import 'lyrics_view.dart';
import 'up_next_view.dart';
import '../widgets/artwork.dart';
import '../widgets/edge_fade.dart';
import '../widgets/like_button.dart';
import '../widgets/marquee_text.dart';
import 'look.dart';
import 'parts.dart';
import 'player_motion.dart';

/// Side of the full player's cover. It depends only on the screen, so the cover can be decoded
/// at this size before the player is ever opened.
/// [share] is how much of the width of a phone the cover takes at most.
double coverSize(
  MediaQueryData media, {
  double margin = playerMargin,
  double share = 1,
}) {
  final wide = media.size.shortestSide >= 600;
  final across = min(
    min(media.size.width, playerColumnMax) - 2 * margin,
    wide ? double.infinity : media.size.width * share,
  );
  // Everything except the cover needs about this much height (the seek bar, the buttons, the volume, the icons); the
  // cover takes what is left. Its side margins are the ones of Apple Music, 32 on each side
  final otherContent = 460.0 * playerScale(media);
  return min(
    across,
    media.size.height - media.padding.vertical - otherContent,
  ).clamp(140.0, playerColumnMax - 2 * margin);
}

/// The side margin of the full player: the cover, the title, the seek bar and the buttons all start and end on it.
const playerMargin = 32.0;

/// How wide the upright player's column gets. On a tablet it does not stretch across the screen: a cover that is a
/// third of the screen is out of proportion with buttons the size of a phone's.
const playerColumnMax = 560.0;

/// What is left under the last row of buttons, on top of the system's own bar: the icons do not sit on the edge.
const playerBottomGap = 28.0;

/// A player shorter than this (a phone on its side) has no height for the upright column and draws the small one.
const playerCompactHeight = 480.0;

/// Whether a player [height] dp tall, drawn here, is the small one.
bool playerIsCompact(BuildContext context, double height) =>
    height < playerCompactHeight;

/// The most the small player grows across: beside a wide window it stays a column.
const playerCompactWidthMax = 560.0;

/// The big cover (or the picture) with the title and the buttons that go with the song. Shared by the styles
/// of the upright player.
class PlayerCoverStage extends StatelessWidget {
  const PlayerCoverStage({
    super.key,
    required this.controller,
    required this.current,
    this.margin = playerMargin,
    this.coverShare = 1,
    this.showMore = true,
    this.gap = _coverGap,
    this.bottom = 16,
    this.between,
    this.betweenGap = 0,
    this.lowered = false,
    this.videoBleeds = false,
  });

  final RoomController controller;
  final QueueEntry current;

  /// The space at each side of the cover and of the song under it.
  final double margin;

  /// How much of the width of a phone the cover takes at most.
  final double coverShare;

  /// Whether the "…" of the song stands in the title's row.
  final bool showMore;

  /// The space between the cover and the title, and what is kept free under the title.
  final double gap;
  final double bottom;

  /// Something between the cover and the title (the running lines of the lyrics). Its height is in [bottom].
  final Widget? between;

  /// The space between [between] and the title under it. It is in [bottom] too.
  final double betweenGap;

  /// The block of the cover and the song stands at the foot of its place, next to the seek bar, and what room there is
  /// over is above the cover, not round it.
  final bool lowered;

  /// Whether the picture of a video goes to the two edges of a phone, past [margin].
  final bool videoBleeds;

  @override
  Widget build(BuildContext context) {
    final artSize = coverSize(
      MediaQuery.of(context),
      margin: margin,
      share: coverShare,
    );
    if (controller.snapshot.video) {
      // The picture takes all the height there is and keeps its own shape in it: a wide one is as wide as the
      // column, an upright one as tall as the place, never over the title and the controls
      final sides = EdgeInsets.symmetric(horizontal: margin);
      final bleeds =
          videoBleeds && MediaQuery.sizeOf(context).shortestSide < 600;
      return Column(
          children: [
            Expanded(
              child: Padding(
                padding: bleeds ? EdgeInsets.zero : sides,
                child: Padding(
                  key: const ValueKey('video-place'),
                  padding: EdgeInsets.only(top: 12, bottom: bleeds ? 4 : 16),
                  child: PlayerCoverArt(
                    controller: controller,
                    current: current,
                    size: artSize,
                  ),
                ),
              ),
            ),
            if (between != null) ...[
              Padding(padding: sides, child: between!),
              SizedBox(height: betweenGap),
            ],
            Padding(
              padding: sides,
              child: PlayerTitleRow(
                controller: controller,
                current: current,
                showMore: showMore,
              ),
            ),
            if (bleeds) const SizedBox(height: 8),
          ],
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        // The cover and the title under it are one block, in the middle of the place above the controls, as in Apple
        // Music. The title keeps its size and the cover is what gives way when the screen is short
        final side = min(
          artSize,
          max(0.0, box.maxHeight - _titleHeight - gap - bottom),
        );
        // The lines the title can take are counted; Spotify's runs on one
        final twoLines =
            coverShare == 1 &&
            side >= artSize &&
            box.maxHeight - side - gap - _titleHeight - bottom >= 32;
        // A lowered block fills the place, and what room is left is shared by three gaps so that no one looks too wide (all of
        // it above the cover left the cover far from the head): above the cover, between the cover and what is under it, and
        // under the title. The song stays near the seek bar, and the cover near the head
        if (lowered && side >= artSize) {
          return SizedBox(
            width: box.maxWidth,
            height: box.maxHeight,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: margin),
              child: Column(
                children: [
                  const Spacer(flex: _roomAbove),
                  Center(
                    child: PlayerCoverArt(
                      controller: controller,
                      current: current,
                      size: side,
                    ),
                  ),
                  SizedBox(height: gap),
                  const Spacer(flex: _roomBetween),
                  if (between != null) ...[
                    between!,
                    SizedBox(height: betweenGap),
                  ],
                  PlayerTitleRow(
                    controller: controller,
                    current: current,
                    showMore: showMore,
                    wrapLines: twoLines ? 2 : 1,
                  ),
                  const Spacer(flex: _roomBelow),
                ],
              ),
            ),
          );
        }
        // When even the title is a little too tall for the place (the keyboard is up), the block shrinks to fit
        return Align(
          alignment: lowered ? Alignment.bottomCenter : Alignment.center,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(
              width: box.maxWidth - 2 * margin,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(
                    child: PlayerCoverArt(
                      controller: controller,
                      current: current,
                      size: side,
                    ),
                  ),
                  // With no room left for the cover the title is all there is
                  SizedBox(height: side > 0 ? gap : 0),
                  if (between != null) ...[
                    between!,
                    SizedBox(height: betweenGap),
                  ],
                  PlayerTitleRow(
                    controller: controller,
                    current: current,
                    showMore: showMore,
                    // A second line is for a screen where the cover keeps its size with it: one line of the title is
                    // taller than [_titleHeight] by about 32 dp
                    wrapLines: twoLines ? 2 : 1,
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

/// How a lowered block shares the room that is left: above the cover, between the cover and what is under it, under the title.
const _roomAbove = 2;
const _roomBetween = 5;
const _roomBelow = 1;

/// About the height of the title, the artist and the heart under the cover.
const _titleHeight = 64.0;

/// The space between the cover and the title under it.
const _coverGap = 28.0;

/// A panel in place of the cover, under a small cover and the title so that the song stays in view. Shared by
/// the styles of the upright player.
class PlayerPanelStage extends StatelessWidget {
  const PlayerPanelStage({
    super.key,
    required this.controller,
    required this.current,
    required this.panel,
    required this.onCover,
    this.compact = false,
  });

  final RoomController controller;
  final QueueEntry current;
  final NowPlayingPanel panel;
  final VoidCallback onCover;

  /// The small player of a phone on its side: the cover and the song are one line of 40, and the panel has all the rest.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final look = PlayerLookScope.of(context);
    const margin = playerMargin;
    final side = compact ? 16.0 : margin;
    // On a phone the small cover, the names and the star are as large as Apple Music's: 79 of a width of 440.
    // Not in a low window, where the panel needs the room
    final window = MediaQuery.sizeOf(context);
    final large = !compact && window.height >= 700;
    final small = large ? (window.width * 79 / 440).clamp(56.0, 80.0) : 56.0;
    return Column(
      children: [
        StaysPut(
          child: Padding(
            padding: compact
                ? const EdgeInsets.fromLTRB(16, 0, 12, 6)
                : EdgeInsets.fromLTRB(margin, 14, 20, 8),
            child: Row(
              children: [
                Semantics(
                  button: true,
                  label: S.showCover,
                  excludeSemantics: true,
                  child: GestureDetector(
                    onTap: onCover,
                    // Even in a browser's Video mode: YouTube asks for a frame of 200 pixels, which is not the room a small
                    // cover has, so the frame is hidden here (it plays on) as it is in Audio and under the closed player
                    // Where the large cover shrinks to when a panel opens
                    child: MorphSlot(
                      url: current.thumb,
                      radius: compact ? 6 : 10,
                      child: Artwork(
                        url: current.thumb,
                        size: compact ? 40 : small,
                        radius: compact ? 6 : 10,
                        // The very picture that flies in: another copy, cut and sharpened otherwise, showed as a jump
                        sharp: true,
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: compact
                      ? 8
                      : large
                      ? 14
                      : 12,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      MarqueeText(
                        current.title,
                        style: compact
                            ? theme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              )
                            : theme.titleMedium?.copyWith(
                                fontSize: large ? 18 : null,
                              ),
                        rounds: MarqueeText.playerRounds,
                      ),
                      MarqueeText(
                        current.artist,
                        style: (compact ? theme.bodySmall : theme.bodyMedium)
                            ?.copyWith(
                              color: p.textSecondary,
                              fontSize: large ? 16 : null,
                            ),
                        rounds: MarqueeText.playerRounds,
                      ),
                    ],
                  ),
                ),
                LikeButton(
                  track: current,
                  size: compact
                      ? 22
                      : large
                      ? 27
                      : 24,
                  star: look.star,
                  plus: look.plus,
                ),
                PlayerMoreButton(
                  controller: controller,
                  current: current,
                  compact: compact,
                  iconSize: large ? 27 : null,
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: switch (panel) {
            // The lines go up under the song above them and down to the seek bar: they fade out there, not cut off
            NowPlayingPanel.lyrics => EdgeFade(
              top: 24,
              bottom: 40,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: side),
                child: LyricsView(controller: controller, track: current),
              ),
            ),
            NowPlayingPanel.comments => Padding(
              padding: EdgeInsets.symmetric(horizontal: side),
              child: look.style == PlayerStyle.appleMusic
                  ? CommentsPanel(controller: controller, track: current)
                  : CommentsView(controller: controller, track: current),
            ),
            // The queue has 20 of its own at each side, and the song above it 32: the difference is made up here
            _ => Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 0 : max(0.0, margin - 20),
              ),
              child: UpNextView(controller: controller),
            ),
          },
        ),
      ],
    );
  }
}
