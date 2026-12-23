import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../strings.dart';
import '../../theme/theme.dart';
import 'artwork.dart';
import 'cover_hue.dart';
import 'mix_art.dart';
import 'playlist_cover.dart';

/// The pictures of the cards of "Made for you", one look for each kind of list, as Apple Music draws its own mixes
/// one way and its stations another (owner, 2026-12-13: one mould of cover and name for every card was too stiff).
/// Words stand only on grounds drawn here, never on a cover, so no cover has to be veiled for them
/// (`docs/systems/ui.md`, K22). Every picture is [size] wide and [pickTall] times as tall, and still: nothing moves, so it costs one
/// drawing. What the card says ([PickWords]) stands at its foot, inside it.

/// How much taller than wide the cards are: 3:4, as Apple Music's.
const pickTall = 4 / 3;

/// What a card says at its foot, at the person's text size: why it is there, its name and a line about it. A name that
/// its picture already carries is not said twice ([title] null).
class PickWords {
  const PickWords({required this.kicker, this.title, required this.subtitle});

  final String kicker;
  final String? title;
  final String subtitle;
}

/// The foot of a card: [words] on [ground], which comes over the picture little by little above them. [above] stands
/// where it does.
class _Foot extends StatelessWidget {
  const _Foot({
    required this.size,
    required this.ground,
    required this.words,
    this.ink = Colors.white,
    this.above,
  });

  final double size;
  final Color ground;
  final PickWords? words;
  final Color ink;
  final Widget? above;

  /// How far above the words their ground begins to rise, of the width of the card.
  static const _rise = 0.24;

  @override
  Widget build(BuildContext context) {
    final words = this.words;
    if (words == null) return above ?? const SizedBox.shrink();
    final theme = Theme.of(context).textTheme;
    final pad = size * 0.075;
    Widget line(String text, TextStyle? style, {double alpha = 1}) => Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style?.copyWith(color: ink.withValues(alpha: alpha)),
    );
    return CustomPaint(
      painter: _Ground(ground, size * _rise),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: size * _rise,
            child: Align(
              alignment: Alignment.bottomLeft,
              widthFactor: 1,
              child: above,
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(pad, size * 0.04, pad, pad * 0.9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                line(words.kicker, theme.bodySmall, alpha: 0.8),
                if (words.title case final title?) line(title, theme.titleSmall),
                line(words.subtitle, theme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The ground of the words at the foot of a card, in one piece, so that no seam shows where it stops rising: nothing at
/// its top, whole from [rise] down.
class _Ground extends CustomPainter {
  const _Ground(this.color, this.rise);

  final Color color;
  final double rise;

  /// How much of the ground there is under the words; what is left of the picture still shows through.
  static const _cover = 0.94;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRect(
    Offset.zero & size,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0, 0.35, 0.7, 1],
        colors: [
          for (final alpha in const [0.0, 0.3, 0.8, 1.0])
            color.withValues(alpha: _cover * alpha),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, rise)),
  );

  @override
  bool shouldRepaint(_Ground old) => old.color != color || old.rise != rise;
}

Widget _atFoot(Widget foot) =>
    Positioned(left: 0, right: 0, bottom: 0, child: foot);

/// A mix of a taste: the artists it is named after set large on its own colour ([MixArt]), the way Apple's mixes carry
/// their name in the picture.
class TypeArt extends StatelessWidget {
  const TypeArt({
    super.key,
    required this.size,
    required this.seed,
    required this.number,
    required this.names,
    this.cover,
    this.words,
  });

  final double size;
  final int seed;
  final int number;
  final List<String> names;

  /// A cover of its songs, printed in its own colour ([CoverHue], [Duotone]) under the names; none, and the colour of
  /// the mix alone.
  final String? cover;
  final PickWords? words;

  @override
  Widget build(BuildContext context) {
    final big = size * 0.16;
    final pad = size * 0.075;
    final own = MixArt.colorsFor(seed, context.palette.primary)[1];
    Widget foot(Color hue) =>
        _atFoot(_Foot(size: size, ground: CoverHue.inks(hue).$1, words: words));
    return SizedBox(
      width: size,
      height: size * pickTall,
      child: Stack(
        fit: StackFit.expand,
        children: [
          MixArt(seed: seed),
          if (cover case final cover?)
            CoverHueBuilder(
              url: cover,
              fallback: own,
              builder: (context, hue) => Stack(
                fit: StackFit.expand,
                children: [
                  if (hue != null) ..._tinted(cover, hue),
                  foot(hue ?? own),
                ],
              ),
            )
          else
            foot(own),
          Padding(
            padding: EdgeInsets.fromLTRB(pad, pad, pad, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _mark(S.dailyMix(number).toUpperCase(), size, Colors.white.withValues(alpha: 0.82)),
                SizedBox(height: size * 0.03),
                // A long name is made smaller to fit its line, not cut
                for (final name in names.take(2))
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      name,
                      maxLines: 1,
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: big,
                        fontWeight: FontWeight.w900,
                        height: 1.02,
                        letterSpacing: -big * 0.03,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The cover printed in its own [hue], its deep ink coming over its upper part, where the names are.
  List<Widget> _tinted(String cover, Color hue) {
    final (ground, bright) = CoverHue.inks(hue);
    return [
      Duotone(url: cover, dark: ground, light: bright, keep: Duotone.kept),
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            // Deep over both names, however light the cover is there
            stops: const [0, 0.4, 0.62],
            colors: [
              ground.withValues(alpha: 0.92),
              ground.withValues(alpha: 0.72),
              ground.withValues(alpha: 0),
            ],
          ),
        ),
      ),
    ];
  }
}

/// A cover filling its box, cut to its shape and drawn in two inks: its shadows in [dark], its lights in [light], the
/// way a print in two inks looks, with [keep] of its own colours left in. It stays a picture of the song.
class Duotone extends StatelessWidget {
  const Duotone({super.key, required this.url, required this.dark, required this.light, this.keep = 0});

  final String url;
  final Color dark;
  final Color light;

  /// How much of the cover's own colours stays, 0 to 1.
  final double keep;

  /// What the cards keep of a cover's colours, so that faces and skies still look like themselves.
  static const kept = 0.35;

  static ColorFilter filter(Color dark, Color light, {double keep = 0}) =>
      ColorFilter.matrix(filterMatrix(dark, light, keep: keep));

  /// A channel goes from [dark]'s to [light]'s as the brightness of the pixel goes from black to white, mixed with
  /// [keep] of the pixel as it is; the matrix works on 0..255, the colours' channels are 0..1.
  @visibleForTesting
  static List<double> filterMatrix(Color dark, Color light, {double keep = 0}) {
    final ink = 1 - keep;
    List<double> row(int channel, double from, double to) => [
      for (var c = 0; c < 3; c++) (to - from) * const [0.2126, 0.7152, 0.0722][c] * ink + (c == channel ? keep : 0),
      0,
      from * 255 * ink,
    ];
    return [...row(0, dark.r, light.r), ...row(1, dark.g, light.g), ...row(2, dark.b, light.b), 0, 0, 0, 1, 0];
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final side = math.max(box.maxWidth, box.maxHeight);
      return ClipRect(
        child: OverflowBox(
          minWidth: side,
          maxWidth: side,
          minHeight: side,
          maxHeight: side,
          child: ColorFiltered(
            colorFilter: filter(dark, light, keep: keep),
            child: Artwork(url: barlessThumbnail(url), size: side, radius: 0, sharp: true, blank: true),
          ),
        ),
      );
    },
  );
}

/// The mix of this time of day: the sky of that hour, its sun or its moon, and three of its covers over the words.
class SkyArt extends StatelessWidget {
  const SkyArt({
    super.key,
    required this.size,
    required this.part,
    required this.covers,
    this.cover,
    this.words,
  });

  final double size;

  /// morning, afternoon, evening or night.
  final String part;
  final List<String> covers;

  /// Seen through the sky, printed in its own colour ([CoverHue], [Duotone]), the sky turned a little towards it.
  final String? cover;
  final PickWords? words;

  /// From the top down. The upper half, where the words are, is deep enough for white words on every sky.
  static List<Color> colorsOf(String part) => switch (part) {
    'morning' => const [Color(0xFF173A6B), Color(0xFF2F5F9E), Color(0xFFE69A7A), Color(0xFFFFD6A5)],
    'afternoon' => const [Color(0xFF0A4579), Color(0xFF1F6FB8), Color(0xFF6FB6D9), Color(0xFFF7DFA0)],
    'evening' => const [Color(0xFF141E5A), Color(0xFF4E2A7E), Color(0xFFE0706A), Color(0xFFFFC78A)],
    _ => const [Color(0xFF05081C), Color(0xFF121A4D), Color(0xFF2E2766), Color(0xFF5B4790)],
  };

  @override
  Widget build(BuildContext context) {
    final pad = size * 0.075;
    final disc = size * 0.17;
    final night = part == 'night' || part == 'evening';
    final colors = colorsOf(part);
    final tile = size * 0.17;
    return SizedBox(
      width: size,
      height: size * pickTall,
      child: Stack(
        children: [
          _sky(colors),
          // The cover seen through a thinner sky: the sky is whole where the words are, thin in its middle
          if (cover case final cover?)
            Positioned.fill(
              child: CoverHueBuilder(
                url: cover,
                fallback: colors[2],
                builder: (context, hue) {
                  if (hue == null) return const SizedBox.shrink();
                  final (dark, light) = CoverHue.inks(hue);
                  return Stack(
                    children: [
                      Positioned.fill(
                        child: Duotone(url: cover, dark: dark, light: light, keep: Duotone.kept),
                      ),
                      _sky([
                        for (final (i, alpha) in const [0.95, 0.5, 0.35, 0.85].indexed)
                          CoverHue.harmonize(colors[i], hue).withValues(alpha: alpha),
                      ]),
                    ],
                  );
                },
              ),
            ),
          Positioned(
            right: pad,
            top: pad,
            width: disc,
            height: disc,
            child: CustomPaint(painter: _Disc(moon: night)),
          ),
          Positioned(
            left: pad,
            top: pad,
            right: pad + disc + 4,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _mark(S.skyMark(part), size, Colors.white.withValues(alpha: 0.85)),
                SizedBox(height: size * 0.03),
                Text(
                  S.skyWords(part),
                  maxLines: 2,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: size * 0.11,
                    fontWeight: FontWeight.w300,
                    height: 1.05,
                    letterSpacing: -size * 0.002,
                  ),
                ),
              ],
            ),
          ),
          // The land under the sky is as deep as the top of it: white words read there on every sky
          _atFoot(
            _Foot(
              size: size,
              ground: Color.lerp(colors.first, Colors.black, 0.25)!,
              words: words,
              above: Padding(
                padding: EdgeInsets.only(left: pad, bottom: size * 0.02),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final cover
                        in covers.where((c) => c != this.cover).take(3)) ...[
                      DecoratedBox(
                        position: DecorationPosition.foreground,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(tile * 0.22),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.45),
                          ),
                        ),
                        child: PlaylistCover(
                          thumbs: [cover],
                          size: tile,
                          radius: tile * 0.22,
                        ),
                      ),
                      SizedBox(width: size * 0.028),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Widget _sky(List<Color> colors) => Positioned.fill(
  child: DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: colors,
        stops: const [0, 0.46, 0.82, 1],
      ),
    ),
  ),
);

/// The sun of the day, or the moon of the evening and the night, glowing.
class _Disc extends CustomPainter {
  const _Disc({required this.moon});

  final bool moon;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    final c = size.center(Offset.zero);
    final light = moon ? const Color(0xFFFFF4D6) : const Color(0xFFFFF1C9);
    canvas.drawCircle(
      c,
      r * 1.9,
      Paint()
        ..shader = RadialGradient(colors: [light.withValues(alpha: 0.35), light.withValues(alpha: 0)])
            .createShader(Rect.fromCircle(center: c, radius: r * 1.9)),
    );
    final disc = Path()..addOval(Rect.fromCircle(center: c, radius: r));
    // The moon is the disc less a disc over its upper left: cut out, so that what is behind shows through, sky or cover
    final shape = moon
        ? Path.combine(
            PathOperation.difference,
            disc,
            Path()..addOval(Rect.fromCircle(center: c + Offset(-r * 0.42, -r * 0.3), radius: r * 0.92)),
          )
        : disc;
    canvas.drawPath(shape, Paint()..color = light);
  }

  @override
  bool shouldRepaint(_Disc old) => old.moon != moon;
}

/// Favourites not heard for long: three of their covers fanned out like old record sleeves on a sheet of paper, a
/// little faded.
class RecordsArt extends StatelessWidget {
  const RecordsArt({
    super.key,
    required this.size,
    required this.covers,
    this.cover,
    this.words,
  });

  final double size;
  final List<String> covers;

  /// Printed faintly in the paper, in sepia ([Duotone]).
  final String? cover;
  final PickWords? words;

  static const paper = Color(0xFFE9DFCF);
  static const ink = Color(0xFF2B2118);

  /// A little sepia, so that the covers look kept a while.
  static const _faded = ColorFilter.matrix([
    0.80, 0.18, 0.04, 0, 8, //
    0.10, 0.82, 0.06, 0, 6,
    0.08, 0.14, 0.70, 0, 0,
    0, 0, 0, 1, 0,
  ]);

  @override
  Widget build(BuildContext context) {
    final sleeve = size * 0.52;
    Widget record(int i, double turn, double dx, double dy) {
      final picture = i < covers.length
          ? PlaylistCover(thumbs: [covers[i]], size: sleeve, radius: sleeve * 0.05)
          : DecoratedBox(
              decoration: BoxDecoration(
                color: const [Color(0xFFB9895B), Color(0xFF9C5D4A), Color(0xFF7D6A55)][i],
                borderRadius: BorderRadius.circular(sleeve * 0.05),
              ),
              child: SizedBox.square(dimension: sleeve),
            );
      return Positioned(
        left: (size - sleeve) / 2 + dx,
        top: size * 0.2 + dy,
        child: Transform.rotate(
          angle: turn * math.pi / 180,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(sleeve * 0.05),
              boxShadow: context.shadowsOf(const [
                BoxShadow(color: Color(0x593C2814), blurRadius: 14, offset: Offset(0, 6)),
              ]),
            ),
            child: ColorFiltered(colorFilter: _faded, child: picture),
          ),
        ),
      );
    }

    return SizedBox(
      width: size,
      height: size * pickTall,
      child: ColoredBox(
        color: paper,
        child: Stack(
          children: [
            if (cover case final cover?)
              Positioned.fill(
                child: Opacity(
                  opacity: 0.45,
                  child: Duotone(url: cover, dark: const Color(0xFF8C7558), light: paper),
                ),
              ),
            record(1, -12, -size * 0.17, size * 0.02),
            record(2, 11, size * 0.17, size * 0.02),
            record(0, 0, 0, -size * 0.03),
            _atFoot(_Foot(size: size, ground: paper, ink: ink, words: words)),
          ],
        ),
      ),
    );
  }
}

/// Something new: covers of artists the person has not heard, as round stars of different sizes joined by faint
/// lines, on the blue of the night.
class StarsArt extends StatelessWidget {
  const StarsArt({
    super.key,
    required this.size,
    required this.covers,
    this.cover,
    this.words,
  });

  final double size;
  final List<String> covers;

  /// The night they are in, printed in its own colour ([CoverHue], [Duotone]) under the blue of the night.
  final String? cover;
  final PickWords? words;

  /// Where the stars are, as fractions of the side: centre and diameter.
  static const _stars = [(0.23, 0.27, 0.25), (0.53, 0.17, 0.18), (0.79, 0.42, 0.28), (0.45, 0.56, 0.16)];

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size * pickTall,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment.topCenter,
            radius: 1.25,
            colors: [Color(0xFF1B2B4A), Color(0xFF070B16)],
          ),
        ),
        child: Stack(
          children: [
            if (cover case final cover?)
              Positioned.fill(
                child: CoverHueBuilder(
                  url: cover,
                  fallback: const Color(0xFF4A6FB0),
                  builder: (context, hue) {
                    if (hue == null) return const SizedBox.shrink();
                    final (dark, light) = CoverHue.inks(hue);
                    final night = CoverHue.harmonize(const Color(0xFF070B16), hue);
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        Duotone(url: cover, dark: dark, light: light, keep: Duotone.kept),
                        // The night comes back over its edges and its foot, where the words are
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: const [0, 0.55, 1],
                              colors: [
                                night.withValues(alpha: 0.2),
                                night.withValues(alpha: 0.4),
                                night.withValues(alpha: 0.95),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            Positioned.fill(child: CustomPaint(painter: _Lines(_stars))),
            for (final (i, (x, y, d)) in _stars.indexed)
              Positioned(
                left: (x - d / 2) * size,
                top: (y * pickTall - d / 2) * size,
                child: _star(i, d * size),
              ),
            _atFoot(
              _Foot(size: size, ground: const Color(0xFF070B16), words: words),
            ),
          ],
        ),
      ),
    );
  }

  Widget _star(int i, double side) {
    final ring = BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white.withValues(alpha: 0.75), width: 1.5),
      boxShadow: const [BoxShadow(color: Color(0x7378B4FF), blurRadius: 16)],
    );
    // Covers come round when there are fewer than four; none at all, and a star is a lit disc
    final picture = covers.isEmpty
        ? DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [const Color(0xFFBFD6FF), const Color(0xFF3B5B9A).withValues(alpha: 0.9)],
              ),
            ),
            child: SizedBox.square(dimension: side),
          )
        : PlaylistCover(thumbs: [covers[i % covers.length]], size: side, radius: side / 2);
    return DecoratedBox(position: DecorationPosition.foreground, decoration: ring, child: picture);
  }
}

class _Lines extends CustomPainter {
  const _Lines(this.stars);

  final List<(double, double, double)> stars;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path();
    for (final (i, (x, y, _)) in stars.indexed) {
      final p = Offset(x * size.width, y * size.height);
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = const Color(0x59A0C8FF),
    );
  }

  @override
  bool shouldRepaint(_Lines old) => false;
}

/// A small label set in capitals on a picture, as large as the picture is.
Widget _mark(String text, double size, Color color, {double spacing = 1}) => Text(
  text,
  maxLines: 1,
  overflow: TextOverflow.ellipsis,
  textScaler: TextScaler.noScaling,
  style: TextStyle(color: color, fontSize: size * 0.055, fontWeight: FontWeight.w800, letterSpacing: spacing),
);
