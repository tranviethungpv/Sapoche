import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/models.dart';
import '../../strings.dart';
import '../../theme/theme.dart';
import '../scope.dart';
import 'motion.dart';
import 'playlist_picker.dart' show showAddToPlaylist;

/// A heart that keeps the song in the liked songs, and lights up when it is there.
class LikeButton extends StatelessWidget {
  const LikeButton({
    super.key,
    required this.track,
    this.size = 24,
    this.star = false,
    this.plus = false,
  });

  final Track track;
  final double size;

  /// A star in place of the heart.
  final bool star;

  /// A plus in a ring, and a tick once the song is kept. A touch on the tick opens the playlists to add the song to:
  /// taking it out of the liked songs is in its "…".
  final bool plus;

  @override
  Widget build(BuildContext context) {
    final library = AppScope.of(context).library;
    final p = context.palette;
    return ListenableBuilder(
      listenable: library,
      builder: (context, _) {
        final liked = library.isLikedSong(track);
        return IconButton(
          onPressed: () {
            HapticFeedback.selectionClick();
            if (plus && liked) {
              showAddToPlaylist(context, [track]);
            } else {
              library.toggleLike(track);
            }
          },
          tooltip: liked ? (plus ? S.addToPlaylist : S.unlike) : S.like,
          padding: EdgeInsets.zero,
          // The ring stands on the margin of the page, not the room round it
          alignment: plus ? AlignmentDirectional.centerEnd : Alignment.center,
          constraints: BoxConstraints.tightFor(
            width: size + 16,
            height: size + 16,
          ),
          icon: AnimatedSwitcher(
            duration: Motion.of(context, Motion.spring),
            // The heart that lights up is a little too big for a moment, then settles
            switchInCurve: liked ? Motion.bouncy : Motion.smooth,
            transitionBuilder: (child, animation) =>
                ScaleTransition(scale: animation, child: child),
            child: Icon(
              plus
                  ? (liked
                        ? CupertinoIcons.checkmark_circle_fill
                        : CupertinoIcons.plus_circle)
                  : star
                  ? (liked ? CupertinoIcons.star_fill : CupertinoIcons.star)
                  : (liked
                        ? CupertinoIcons.heart_fill
                        : CupertinoIcons.heart),
              key: ValueKey(liked),
              size: size,
              color: liked ? p.primary : (plus ? p.text : p.textTertiary),
            ),
          ),
        );
      },
    );
  }
}
