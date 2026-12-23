import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../data/room_controller.dart';
import '../../strings.dart';
import '../connect_ui.dart';
import '../../theme/theme.dart';
import '../player/parts.dart' show PlayerMoreButton;
import '../player/up_next_view.dart' show RepeatButton, ShuffleButton;
import '../player_sheet.dart';
import 'artwork.dart';
import 'glass.dart';
import 'marquee_text.dart';
import 'playback_bar.dart';
import 'room_nearby.dart';
import 'transport.dart';
import 'motion.dart';

/// The player over the foot of the pages of a tablet or a computer, in the manner of Apple Music on an iPad: shuffle, back,
/// play, on and repeat at the left, the song with its seek bar in the middle, its menu, the lyrics and the queue at the
/// right. Tap it, or drag it up, to open the full player.
class PlayerBar extends StatelessWidget {
  const PlayerBar({super.key, required this.controller});

  final RoomController controller;

  static const height = 68.0;

  /// Wider than this the song and its buttons need no more: the bar stays a capsule in the middle of the pages.
  static const maxWidth = 760.0;

  @override
  Widget build(BuildContext context) {
    final sheet = PlayerSheetScope.of(context);
    return ListenableBuilder(
      // Also the devices of the person: with no song here, a room of one of them takes the place of the bar
      listenable: Listenable.merge([
        controller,
        controller.playState,
        connectOf(context),
      ]),
      builder: (context, _) {
        final offered = roomOffered(context, controller);
        return AnimatedSwitcher(
          duration: Motion.of(context, Motion.medium),
          switchInCurve: Motion.curve,
          // The bar that was leaving is dropped as a new one comes, see MiniPlayer
          layoutBuilder: (shown, leaving) => Stack(
            alignment: Alignment.center,
            children: [
              if (controller.snapshot.current == null) ...leaving,
              ?shown,
            ],
          ),
          transitionBuilder: (child, animation) => SlideTransition(
            position: Tween(
              begin: const Offset(0, 0.6),
              end: Offset.zero,
            ).animate(animation),
            child: FadeTransition(opacity: animation, child: child),
          ),
          child: offered != null
              ? RoomNearbyCapsule(
                  key: const ValueKey('room'),
                  controller: controller,
                  device: offered.device,
                  room: offered.room,
                  height: PlayerBar.height,
                )
              : controller.snapshot.current == null
              ? const SizedBox(key: ValueKey('none'), width: double.infinity)
              : PlayerOpenDrag(
                  key: const ValueKey('player'),
                  child: KeyedSubtree(
                    key: sheet.miniBar,
                    child: PlayerBarBody(
                      controller: controller,
                      onTap: sheet.open,
                    ),
                  ),
                ),
        );
      },
    );
  }
}

/// The bar itself. With [ghost] it is only a picture of it, drawn by the opening player as the bar turns into it: it
/// takes no touches and leaves the cover to the cover that flies.
class PlayerBarBody extends StatelessWidget {
  const PlayerBarBody({
    super.key,
    required this.controller,
    this.onTap,
    this.ghost = false,
  });

  final RoomController controller;
  final VoidCallback? onTap;
  final bool ghost;

  static const _cover = 44.0;

  /// Narrower than this, shuffle and repeat are left to the queue, so that the song has room for its name.
  static const _allButtons = 700.0;

  /// Narrower than this (beside the sidebar of a small window) the way back goes too, as in the mini player of a phone.
  static const _back = 560.0;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final sheet = PlayerSheetScope.of(context);
    final current = controller.snapshot.current;
    if (current == null) return const SizedBox.shrink();
    // Another device of the person plays: the bar says where, in place of the artist
    final other = controllingAnother(context)
        ? connectOf(context)?.activeDevice
        : null;
    return Glass(
      alone: ghost,
      borderRadius: BorderRadius.circular(PlayerBar.height / 2),
      child: InkWell(
        onTap: onTap,
        // A bar of a fixed height does not grow with large text: what it holds would not fit, so the words stop at 1.15
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.15,
          child: SizedBox(
            height: PlayerBar.height,
            child: LayoutBuilder(
              builder: (context, box) => Row(
                children: [
                  const SizedBox(width: 12),
                  ListenableBuilder(
                    listenable: controller.playState,
                    builder: (context, _) => Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (box.maxWidth >= _allButtons)
                          ShuffleButton(controller: controller, bare: true),
                        if (box.maxWidth >= _back)
                          SkipButton(
                            forward: false,
                            onPressed: controller.prev,
                            size: 26,
                            fast: true,
                          ),
                        PlayPauseButton(
                          playing: controller.isPlaying,
                          starting: controller.isStarting,
                          onPressed: controller.togglePlay,
                          size: 48,
                          filled: false,
                        ),
                        SkipButton(
                          forward: true,
                          onPressed: controller.next,
                          size: 26,
                          fast: true,
                        ),
                        if (box.maxWidth >= _allButtons)
                          RepeatButton(controller: controller, bare: true),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  // The cover flies from here into the full player
                  if (ghost)
                    const SizedBox.square(dimension: _cover)
                  else
                    Artwork(
                      key: sheet.miniCover,
                      url: current.thumb,
                      size: _cover,
                      radius: PlayerSheetController.miniCoverRadius,
                    ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        MarqueeText(
                          current.title,
                          style: theme.titleSmall,
                          rounds: MarqueeText.barRounds,
                        ),
                        other != null
                            ? PlayingOnLine(
                                device: other,
                                style: theme.bodySmall,
                              )
                            : MarqueeText(
                                controller.snapshot.solo
                                    ? '${current.artist} · ${S.onYourOwn}'
                                    : current.artist,
                                style: theme.bodySmall?.copyWith(
                                  color: p.textSecondary,
                                ),
                                rounds: MarqueeText.barRounds,
                              ),
                        PlaybackBar(controller: controller, compact: true),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  PlayerMoreButton(
                    controller: controller,
                    current: current,
                    bar: true,
                  ),
                  IconButton(
                    onPressed: () => sheet.openOn(PlayerPanel.lyrics),
                    tooltip: S.lyrics,
                    icon: Icon(CupertinoIcons.quote_bubble, color: p.text),
                  ),
                  IconButton(
                    onPressed: () => sheet.openOn(PlayerPanel.upNext),
                    tooltip: S.upNext,
                    icon: Icon(CupertinoIcons.list_bullet, color: p.text),
                  ),
                  const SizedBox(width: 12),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
