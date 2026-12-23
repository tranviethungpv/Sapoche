import 'package:flutter/material.dart';

import '../../theme/theme.dart';
import '../scope.dart';
import 'player_backdrop.dart';

/// The ground of the pages that are not about one album or artist (home, search, library, settings): plain white or
/// black, as in Apple Music, with a glow along the top in the colours of the song that is playing, which thins out to
/// nothing by a third of the way down. The glow is Sapoche's own and the owner wants it kept (2026-12-23). With nothing
/// playing the ground is plain. A page pushed over another brings its own, so that the one below does not show through.
///
/// The glow is one small picture made once per song, so it costs no more than a plain ground when nothing changes.
class AmbientBackdrop extends StatefulWidget {
  const AmbientBackdrop({super.key, required this.child});

  final Widget child;

  /// How far down the page the glow reaches.
  static const glowHeight = 0.34;

  /// True while the full player covers the whole screen: the glow behind it is not made anew for each song then.
  static final covered = ValueNotifier<bool>(false);

  @override
  State<AmbientBackdrop> createState() => _AmbientBackdropState();
}

class _AmbientBackdropState extends State<AmbientBackdrop> {
  String? _cover;

  @override
  Widget build(BuildContext context) {
    final room = AppScope.roomOf(context);
    final seen = TickerMode.valuesOf(context).enabled;
    return ColoredBox(
      color: context.palette.base,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Minimal effects: only the colour of the page. The slot stays, so that the page is not built again when the
          // level changes
          if (context.flat)
            const SizedBox.shrink()
          else
            ListenableBuilder(
              listenable: Listenable.merge([room, AmbientBackdrop.covered]),
              builder: (context, _) {
                if (seen && !AmbientBackdrop.covered.value) {
                  _cover = room.snapshot.current?.thumb;
                }
                return PlayerBackdrop(
                  coverUrl: _cover,
                  glowHeight: AmbientBackdrop.glowHeight,
                );
              },
            ),
          widget.child,
        ],
      ),
    );
  }
}
