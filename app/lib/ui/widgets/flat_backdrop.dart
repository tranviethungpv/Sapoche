import 'package:flutter/material.dart';

import '../cover_glow.dart';
import 'motion.dart';

/// The ground of the player in the style of cards: one colour, that of the top of the blurred cover
/// ([CoverGlow.ground]), going slowly down to near black at the foot, standing still. It changes from song to song by
/// fading. The player is dark in both themes.
class FlatBackdrop extends StatelessWidget {
  const FlatBackdrop({super.key, required this.coverUrl});

  final String? coverUrl;

  /// What the colour fades to.
  static const floor = Color(0xFF121212);

  @override
  Widget build(BuildContext context) => CoverTone(
    url: coverUrl,
    builder: (context, tone) => DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [tone ?? floor, floor],
          stops: const [0, 0.95],
        ),
      ),
      child: const SizedBox.expand(),
    ),
  );
}

/// The dark ground of the cover at [url] for [builder], fading to it from that of the cover before. Null until the first
/// is known.
class CoverTone extends StatefulWidget {
  const CoverTone({super.key, required this.url, required this.builder});

  final String? url;
  final Widget Function(BuildContext context, Color? tone) builder;

  @override
  State<CoverTone> createState() => _CoverToneState();
}

class _CoverToneState extends State<CoverTone> {
  late Color? _tone = widget.url == null
      ? null
      : CoverGlow.groundReady(widget.url!);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(CoverTone old) {
    super.didUpdateWidget(old);
    if (widget.url != old.url) _load();
  }

  Future<void> _load() async {
    final url = widget.url;
    final tone = url == null ? null : await CoverGlow.ground(url);
    if (!mounted || widget.url != url || tone == _tone) return;
    setState(() => _tone = tone);
  }

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<Color?>(
    tween: ColorTween(end: _tone ?? FlatBackdrop.floor),
    duration: Motion.of(context, Motion.tint),
    builder: (context, tone, _) => widget.builder(context, tone),
  );
}
