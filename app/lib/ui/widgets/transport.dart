import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../strings.dart';
import '../../theme/theme.dart';
import 'motion.dart';
import 'touch_box.dart';

/// Play or pause glyph that morphs between the two, with a spinner while the room is starting.
class PlayPauseButton extends StatelessWidget {
  const PlayPauseButton({
    super.key,
    required this.playing,
    required this.starting,
    required this.onPressed,
    this.size = 72,
    this.glyphSize,
    this.filled = true,
    this.white = false,
  });

  final bool playing;
  final bool starting;
  final VoidCallback onPressed;
  final double size;

  /// Overrides the icon size inside the button (defaults to `size * 0.56`), used by the bare Full cover pause glyph.
  final double? glyphSize;

  /// Filled pink disc (full player) or bare glyph (mini player).
  final bool filled;

  /// With [filled], a white disc with a black glyph instead of the accent's.
  final bool white;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final glyphColor = filled ? (white ? Colors.black : p.onPrimary) : p.text;
    final ring = filled ? glyphColor.withValues(alpha: 0.7) : p.primary;
    // A container of its own, or the screen reader merges it with the buttons around it
    return Semantics(
      container: true,
      button: true,
      label: playing ? S.pause : S.play,
      child: TouchBox(
        onTap: onPressed,
        semantic: false,
        child: SizedBox.square(
          dimension: size,
          child: Material(
            color: filled
                ? (white ? Colors.white : p.primary)
                : Colors.transparent,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onPressed,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  AnimatedSwitcher(
                    duration: Motion.of(context, Motion.short),
                    transitionBuilder: (child, animation) => ScaleTransition(
                      scale: animation,
                      child: FadeTransition(opacity: animation, child: child),
                    ),
                    child: Icon(
                      playing ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
                      key: ValueKey(playing),
                      size: glyphSize ?? size * 0.56,
                      color: glyphColor,
                    ),
                  ),
                  if (starting)
                    SizedBox.square(
                      dimension: size * 0.86,
                      // The whole circle is drawn faintly and the arc runs round it: an arc alone looks like a drawing
                      // that was cut short
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: ring,
                        backgroundColor: ring.withValues(alpha: 0.25),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Previous or next: a plain glyph with a generous tap target.
class SkipButton extends StatelessWidget {
  const SkipButton({
    super.key,
    required this.forward,
    required this.onPressed,
    this.size = 44,
    this.box,
    this.fast = false,
    this.tall = false,
  });

  final bool forward;
  final VoidCallback onPressed;
  final double size;

  /// A square of this side with the glyph in it at the proportion [PlayPauseButton] has, so that the two are as large
  /// as each other and level when they stand side by side (the mini player). Without it, [size] is the glyph's.
  final double? box;

  /// A double triangle (rewind, forward) in place of the single one with its bar.
  final bool fast;

  /// As high as it is wide, with a thin bar, as Spotify draws it.
  final bool tall;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      tooltip: forward ? S.nextSong : S.previousSong,
      iconSize: box == null ? size : box! * 0.56,
      style: box == null
          ? null
          : IconButton.styleFrom(
              // As wide as a finger, like the play button beside it, even where the bar is lower than that
              fixedSize: Size(math.max(box!, touchSize), box!),
              padding: EdgeInsets.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
      icon: Icon(
        fast
            ? (forward
                  ? CupertinoIcons.forward_fill
                  : CupertinoIcons.backward_fill)
            : tall
            ? (forward
                  ? Icons.skip_next_rounded
                  : Icons.skip_previous_rounded)
            : (forward
                  ? CupertinoIcons.forward_end_fill
                  : CupertinoIcons.backward_end_fill),
      ),
      color: context.palette.text,
    );
  }
}
