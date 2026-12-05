import 'package:flutter/material.dart';

import '../../theme/theme.dart';
import '../scope.dart';
import 'player_backdrop.dart';
import 'wash.dart';

/// The backdrop of the pages that are not about one album or artist (home, search, library, settings): the plain
/// background of the app with a glow along the top in the colours of the song that is playing, which thins out
/// by a third of the way down. Only the top is lit, as only the one thing is what a page is about; what scrolls
/// under the glass bars keeps its own colours. With nothing playing it is the pink veil.
///
/// It is the same picture as the player's, made once per song, so it costs no more than the veil did.
class AmbientBackdrop extends StatefulWidget {
  const AmbientBackdrop({super.key, required this.child});

  final Widget child;

  /// How far down the page the glow reaches.
  static const glowHeight = 0.34;

  /// True while the full player sheet covers the whole screen (not docked), so the hidden backdrop skips CoverGlow.top work.
  static final covered = ValueNotifier<bool>(false);

  @override
  State<AmbientBackdrop> createState() => _AmbientBackdropState();
}

class _AmbientBackdropState extends State<AmbientBackdrop> {
  String? _lastCover;

  @override
  Widget build(BuildContext context) {
    final room = AppScope.roomOf(context);
    final p = context.palette;
    final tickerActive = TickerMode.valuesOf(context).enabled;
    return ColoredBox(
      color: p.base,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Minimal effects: no glow of the cover and no wash behind the pages, only the colour of the page. The slot
          // stays, so that the pages (and what is open on them) are not built again when the level changes
          if (context.flat)
            const SizedBox.shrink()
          else
            ListenableBuilder(
              listenable: Listenable.merge([room, AmbientBackdrop.covered]),
              builder: (context, _) {
                // Skip generating a new CoverGlow.top while hidden behind the full player or a pushed route.
                if (tickerActive && !AmbientBackdrop.covered.value) {
                  _lastCover = room.snapshot.current?.thumb;
                }
                final cover = _lastCover;
                if (cover == null) {
                  return const PinkWash(
                    opaque: false,
                    child: SizedBox.expand(),
                  );
                }
                return PlayerBackdrop(coverUrl: cover, glowHeight: AmbientBackdrop.glowHeight);
              },
            ),
          widget.child,
        ],
      ),
    );
  }
}
