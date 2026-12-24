import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../data/room_controller.dart';
import '../../strings.dart';
import '../../theme/theme.dart';
import '../cover_glow.dart';
import '../widgets/artwork.dart';
import '../widgets/edge_fade.dart';
import '../widgets/flat_backdrop.dart' show CoverTone, FlatBackdrop;
import '../widgets/marquee_text.dart';
import '../widgets/playback_bar.dart';
import '../widgets/transport.dart';
import 'lyrics_view.dart';
import 'parts.dart';
import 'player_stage.dart' show playerColumnMax;
import 'up_next_view.dart';

const _margin = 28.0;

/// The lyrics whole, as Spotify has them (`docs/systems/ui-spotify.md`): a page of its own on the colour of the cover,
/// the song in the middle of its head, sung lines white and the coming ones black, and at the foot the seek bar and the
/// buttons.
class SpotifyLyrics extends StatelessWidget {
  const SpotifyLyrics({
    super.key,
    required this.controller,
    required this.current,
    required this.onClose,
  });

  final RoomController controller;
  final QueueEntry current;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return CoverTone(
      url: current.thumb,
      builder: (context, tone) => Material(
        color: CoverGlow.forCard(tone ?? FlatBackdrop.floor),
        child: child(context, theme),
      ),
    );
  }

  Widget child(BuildContext context, TextTheme theme) => SafeArea(
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: playerColumnMax),
        child: Column(
          children: [
            const SizedBox(height: 2),
            SizedBox(
              height: 56,
              child: Row(
                children: [
                  const SizedBox(width: 6),
                  IconButton(
                    onPressed: onClose,
                    tooltip: S.showCover,
                    icon: const Icon(CupertinoIcons.chevron_down, size: 32),
                    color: Colors.white,
                  ),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          current.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          current.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.bodySmall?.copyWith(color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                  PlayerMoreButton(controller: controller, current: current),
                  const SizedBox(width: 6),
                ],
              ),
            ),
            Expanded(
              child: EdgeFade(
                top: 16,
                bottom: 32,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: _margin - 4),
                  child: LyricsView(
                    controller: controller,
                    track: current,
                    onCard: true,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: _margin),
              child: PlaybackBar(controller: controller),
            ),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: _margin - 12),
              child: Row(
                children: [
                  const SizedBox(width: 48),
                  Expanded(
                    child: ListenableBuilder(
                      listenable: controller.playState,
                      builder: (context, _) => Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          SkipButton(
                            forward: false,
                            onPressed: controller.prev,
                            size: 40,
                            tall: true,
                          ),
                          const SizedBox(width: 20),
                          PlayPauseButton(
                            playing: controller.isPlaying,
                            starting: controller.isStarting,
                            onPressed: controller.togglePlay,
                            size: 65,
                            white: true,
                          ),
                          const SizedBox(width: 20),
                          SkipButton(
                            forward: true,
                            onPressed: controller.next,
                            size: 40,
                            tall: true,
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 48,
                    child: current.isLocal
                        ? null
                        : IconButton(
                            onPressed: () => controller.shareSong(current),
                            tooltip: S.shareSong,
                            icon: const Icon(CupertinoIcons.share, size: 24),
                            color: Colors.white,
                          ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    ),
  );
}

/// The queue, as Spotify has it: a sheet over the player with the song that plays at its head, the songs to come, and
/// at its foot shuffle, repeat, autoplay and the sleep timer.
class SpotifyQueue extends StatelessWidget {
  const SpotifyQueue({
    super.key,
    required this.controller,
    required this.current,
    required this.onClose,
  });

  final RoomController controller;
  final QueueEntry current;
  final VoidCallback onClose;

  /// The ground of the sheet, and the round of its two upper corners.
  static const ground = Color(0xFF1F1F1F);
  static const _radius = 16.0;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return Material(
      color: ground,
      clipBehavior: Clip.antiAlias,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(_radius)),
      child: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: playerColumnMax),
            child: Column(
              children: [
                // A touch on the mark at the top closes the sheet, as a pull does
                Semantics(
                  button: true,
                  label: S.close,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onClose,
                    child: SizedBox(
                      height: 48,
                      width: double.infinity,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Positioned(
                            top: 8,
                            child: PlayerGrabber(
                              color: p.text.withValues(alpha: 0.3),
                            ),
                          ),
                          Positioned(
                            bottom: 4,
                            child: ExcludeSemantics(
                              child: Text(
                                S.queueTitle,
                                style: theme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
                  child: Row(
                    children: [
                      // The very picture of the face, which is there already: another copy came in a moment later
                      Artwork(
                        url: current.thumb,
                        size: 52,
                        radius: 4,
                        sharp: true,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            MarqueeText(
                              current.title,
                              style: theme.titleMedium?.copyWith(
                                color: p.primary,
                              ),
                              rounds: MarqueeText.playerRounds,
                            ),
                            Text(
                              current.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.bodyMedium?.copyWith(
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      PlayerMoreButton(
                        controller: controller,
                        current: current,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: UpNextView(controller: controller, sheet: true),
                ),
                QueueFoot(controller: controller),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
