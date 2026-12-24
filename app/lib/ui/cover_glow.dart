import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'widgets/artwork.dart' show barlessThumbnail;
import 'widgets/cached_cover.dart';

/// The soft, blurred picture of a cover that lights the full player's background, the way Apple Music does: the
/// cover itself, enlarged, blurred and more vivid. In the dark theme it is darkened until white text reads well on
/// any colours; in the light theme it is faded towards white until dark text does.
///
/// The cover is shrunk to a few dozen pixels, blurred and tinted once into a small picture, which is then just
/// stretched over the screen. Nothing is blurred while the player is open, so it costs nothing per frame.
///
/// The background of the pages of an album, an artist or a playlist is made differently ([page]): not from the shape of
/// the cover, which shows as a smear of faces when it is stretched across a page, but from a coarse grid of its colours.
class CoverGlow {
  CoverGlow._();

  /// Size of the finished picture; it is stretched, and stretching a smooth picture stays smooth.
  static const width = 72;
  static const height = 156;

  /// Side of the cover that is read, in pixels.
  static const _side = 48;

  /// How vivid the colours are made.
  static const saturation = 1.75;

  /// The brightness the background should average, 0 black to 1 white.
  static const _targetLuma = 0.30;

  /// How vivid the colours are made in the light theme: less than in the dark one, where they have a dark ground to
  /// glow on, as against pale ones that turn garish.
  static const _lightSaturation = 1.35;

  /// The brightness the background should average in the light theme, 0 black to 1 white: pale enough for dark text.
  static const _lightLuma = 0.8;

  /// Saturation for the vivid ground of the full cover, where no white or black veil is laid over the controls: kept
  /// gentler than the veiled grounds, since the colours are not washed out by a veil afterwards.
  static const _vividLightSaturation = 1.25;
  static const _vividDarkSaturation = 1.4;

  /// Soft luminance bounds for the vivid ground (in linear light, 0 to 1), chosen so every pixel keeps 4.5:1 with
  /// `Palette.onCover.textSecondary` and 3:1 with `textTertiary` (`test/on_cover_test.dart`) while leaving pixels
  /// that already read well untouched.
  static const _vividDarkKnee = 0.075;
  static const _vividDarkCap = 0.120;
  static const _vividLightFloor = 0.265;
  static const _vividLightKnee = 0.38;

  /// Minimum luminance of the flat card ground in the light theme, so the lyrics card (6% darker than it) keeps 4.5:1.
  static const _lightCardFloor = 0.312;

  static final Float64List _srgbToLinear = Float64List.fromList([
    for (var i = 0; i < 256; i++) _channelToLinear(i / 255.0),
  ]);

  static const _linearLutSize = 2048;
  static final Uint8List _linearToSrgb = Uint8List.fromList([
    for (var i = 0; i < _linearLutSize; i++)
      _channelToSrgb(i / (_linearLutSize - 1)),
  ]);

  static double _channelToLinear(double c) =>
      c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();

  static int _channelToSrgb(double c) {
    final s = c <= 0.0031308
        ? c * 12.92
        : 1.055 * math.pow(c, 1.0 / 2.4) - 0.055;
    return (s * 255).round().clamp(0, 255);
  }

  static int _linearToChannel(double v) =>
      _linearToSrgb[(v.clamp(0.0, 1.0) * (_linearLutSize - 1)).round()];

  /// Size of the picture of what goes on under the full cover ([renderBelow]): the whole cover, a square of
  /// [belowCover], and as much again as the foot of the player is long.
  static const belowCover = 48;
  static const belowHeight = 84;

  /// Size of the picture of a page. Its shape does not matter: it is made of a few soft patches of
  /// colour, which stay soft however far they are stretched.
  static const pageWidth = 64;
  static const pageHeight = 48;

  /// The colours of the cover are taken in a grid of this many cells on a side.
  static const grid = 5;

  /// How vivid the colours of a page are made in the light theme. More than [_lightSaturation]: averaged, the colours
  /// of a cover turn dull, and on white they turn grey.
  static const _pageLightSaturation = 1.6;

  /// In the order they were last used, the oldest first (a map literal keeps the order of insertion).
  static final _cache = <String, ui.Image>{};
  static final _pending = <String, Future<ui.Image?>>{};
  static const _kept = 12;

  /// The one flat colour the full player of the style of cards stands on: the colour of the top of the blurred cover
  /// ([of]), light or dark as the theme is ([vivid]: the richer light ground the full cover has). Null when the cover cannot be read.
  static Future<Color?> ground(
    String url, {
    bool light = false,
    bool vivid = false,
  }) async {
    final glow = await of(url, light: light, vivid: vivid);
    if (glow == null) return null;
    return _grounds[glow] ??= await groundOf(glow, light: light);
  }

  static final _grounds = Expando<Color>();

  /// [ground] when it is made already, for a page to stand on it from its first frame.
  static Color? groundReady(String url, {bool light = false, bool vivid = false}) {
    final glow = _cache[_keyOf(url, light, vivid: vivid)];
    return glow == null ? null : _grounds[glow];
  }

  /// The ground [tone] at the brightness where white words and black ones both keep 4.5:1 on it: the lyrics card, whose
  /// lines are white once sung and black before.
  static Color forCard(Color tone) {
    int of(double c) => (c * 255).round();
    final out = _liftToLuminance(of(tone.r), of(tone.g), of(tone.b), _cardLuma);
    final linear = [for (final c in [out.$1, out.$2, out.$3]) _srgbToLinear[c]];
    final lum = 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2];
    final by = math.min(1.0, _cardLuma / math.max(lum, 1e-6));
    return Color.fromARGB(
      255,
      _linearToChannel(linear[0] * by),
      _linearToChannel(linear[1] * by),
      _linearToChannel(linear[2] * by),
    );
  }

  static const _cardLuma = 0.179;

  /// The mean colour of the top of [glow] (a picture of [render]), under a veil in the dark theme that keeps white words
  /// readable on it. Public so that it can be tested with made-up covers.
  static Future<Color> groundOf(ui.Image glow, {required bool light}) async {
    final data = await glow.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) return const Color(0xFF808080);
    final rows = (glow.height * 0.45).round();
    var r = 0.0, g = 0.0, b = 0.0, n = 0;
    for (var y = 0; y < rows; y++) {
      for (var x = 0; x < glow.width; x++) {
        final at = (y * glow.width + x) * 4;
        r += data.getUint8(at);
        g += data.getUint8(at + 1);
        b += data.getUint8(at + 2);
        n++;
      }
    }
    final mean = n == 0
        ? const Color(0xFF808080)
        : Color.fromARGB(
            255,
            (r / n).round(),
            (g / n).round(),
            (b / n).round(),
          );
    // The veil over the top of the page: black at about a third in the dark theme; in the light one the flat ground
    // also sits behind the lyrics card (6% darker than it), so a near-black cover is lifted just enough for that card
    if (!light) return Color.alphaBlend(const Color(0x59000000), mean);
    final lifted = _liftToLuminance(
      (mean.r * 255).round(),
      (mean.g * 255).round(),
      (mean.b * 255).round(),
      _lightCardFloor,
    );
    return Color.fromARGB(255, lifted.$1, lifted.$2, lifted.$3);
  }

  /// Raises an sRGB pixel to at least linear luminance [floor], scaling its linear channels first so the hue and
  /// saturation stay intact, and only mixing white for whatever remains after a channel reaches full brightness.
  static (int, int, int) _liftToLuminance(int r, int g, int b, double floor) {
    var rl = _srgbToLinear[r];
    var gl = _srgbToLinear[g];
    var bl = _srgbToLinear[b];
    var lum = 0.2126 * rl + 0.7152 * gl + 0.0722 * bl;
    if (lum >= floor) return (r, g, b);
    final peak = math.max(rl, math.max(gl, bl));
    if (peak > 1e-6 && lum > 1e-6) {
      final scale = math.min(floor / lum, 1.0 / peak);
      rl *= scale;
      gl *= scale;
      bl *= scale;
      lum = 0.2126 * rl + 0.7152 * gl + 0.0722 * bl;
    }
    if (lum < floor) {
      final t = (floor - lum) / math.max(1e-6, 1.0 - lum);
      rl += t * (1.0 - rl);
      gl += t * (1.0 - gl);
      bl += t * (1.0 - bl);
    }
    return (_linearToChannel(rl), _linearToChannel(gl), _linearToChannel(bl));
  }

  /// Brings every pixel of the blurred vivid picture just inside the luminance range where on-cover words keep 4.5:1
  /// (and icons 3:1), leaving pixels that already read well untouched and easing the rest smoothly so no band appears.
  static Future<ui.Image> _toneVivid(
    ui.Image source, {
    required bool light,
  }) async {
    final data = await source.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) return source;
    final bytes = Uint8List.fromList(data.buffer.asUint8List());
    for (var i = 0; i + 3 < bytes.length; i += 4) {
      final r = bytes[i], g = bytes[i + 1], b = bytes[i + 2];
      final rl = _srgbToLinear[r];
      final gl = _srgbToLinear[g];
      final bl = _srgbToLinear[b];
      final lum = 0.2126 * rl + 0.7152 * gl + 0.0722 * bl;
      if (light) {
        if (lum >= _vividLightKnee) continue;
        const span = _vividLightKnee - _vividLightFloor;
        final d = _vividLightKnee - lum;
        final target = _vividLightKnee - (span * d) / (span + d);
        final out = _liftToLuminance(r, g, b, target);
        bytes[i] = out.$1;
        bytes[i + 1] = out.$2;
        bytes[i + 2] = out.$3;
      } else {
        if (lum <= _vividDarkKnee) continue;
        const span = _vividDarkCap - _vividDarkKnee;
        final d = lum - _vividDarkKnee;
        final target = _vividDarkKnee + (span * d) / (span + d);
        final scale = target / lum;
        bytes[i] = _linearToChannel(rl * scale);
        bytes[i + 1] = _linearToChannel(gl * scale);
        bytes[i + 2] = _linearToChannel(bl * scale);
      }
    }
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      bytes,
      source.width,
      source.height,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    final toned = await done.future;
    source.dispose();
    return toned;
  }

  /// The blurred picture for the cover at [url], pale when [light], or null when the cover cannot be read.
  static Future<ui.Image?> of(
    String url, {
    bool light = false,
    bool vivid = false,
  }) => _of(url, light, vivid: vivid);

  /// The mesh of colours of the cover at [url] for the whole of a page: see [renderPage].
  static Future<ui.Image?> page(String url, {bool light = false}) =>
      _of(url, light, page: true);

  /// The same mesh thinning out to nothing at its foot: the glow along the top of the pages that are not about one
  /// cover (home, library, settings), in the colours of the song playing.
  static Future<ui.Image?> top(String url, {bool light = false}) =>
      _of(url, light, page: true, fades: true);

  /// The cover at [url] going on under itself, for the player of the full cover: see [renderBelow].
  static Future<ui.Image?> below(String url) => _of(url, false, below: true);

  /// The pictures of [of], [page], [top] and [below] when they are made already; null while they are not.
  static ui.Image? ready(
    String url, {
    bool light = false,
    bool below = false,
    bool page = false,
    bool fades = false,
    bool vivid = false,
  }) => _cache[_keyOf(url, light, below: below, page: page, fades: fades, vivid: vivid)];

  static String _keyOf(
    String url,
    bool light, {
    bool below = false,
    bool page = false,
    bool fades = false,
    bool vivid = false,
  }) =>
      '${below
          ? 'below '
          : fades
          ? 'top '
          : page
          ? 'page '
          : ''}${vivid ? 'vivid-' : ''}${light ? 'light' : 'dark'} $url';

  static Future<ui.Image?> _of(
    String url,
    bool light, {
    bool below = false,
    bool page = false,
    bool fades = false,
    bool vivid = false,
  }) {
    final key = _keyOf(url, light, below: below, page: page, fades: fades, vivid: vivid);
    final image = _cache.remove(key);
    if (image != null) {
      // Most recently used goes last
      _cache[key] = image;
      return Future.value(image);
    }
    return _pending.putIfAbsent(key, () async {
      final image = await _make(
        url,
        light,
        below: below,
        page: page,
        fades: fades,
        vivid: vivid,
      );
      // A cover that did not come (a slow network, no network) is asked for again the next time, not given up on
      if (image != null) _remember(key, image);
      _pending.remove(key);
      return image;
    });
  }

  static void _remember(String key, ui.Image image) {
    _cache[key] = image;
    // Let go of, not disposed of: a page left open in another tab may still be drawn with it
    while (_cache.length > _kept) {
      _cache.remove(_cache.keys.first);
    }
  }

  static Future<ui.Image?> _make(
    String url,
    bool light, {
    bool below = false,
    bool page = false,
    bool fades = false,
    bool vivid = false,
  }) async {
    final small = await _load(
      below ? barlessThumbnail(url) : url,
      squeezed: !below,
    );
    if (small == null) return null;
    try {
      return below
          ? await renderBelow(small)
          : page
          ? await renderPage(small, light: light, fades: fades)
          : await render(small, light: light, vivid: vivid);
    } finally {
      small.dispose();
    }
  }

  /// The cover at [url], small: [squeezed] into a square, or in its own shape.
  static Future<ui.Image?> _load(String url, {bool squeezed = true}) async {
    final completer = Completer<ui.Image?>();
    final stream = ResizeImage(
      CachedCover(url),
      width: _side,
      height: squeezed ? _side : null,
      allowUpscaling: false,
    ).resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        // The stream owns this image and may drop it: keep a copy
        if (!completer.isCompleted) completer.complete(pixelsOf(info)?.clone());
        stream.removeListener(listener);
      },
      onError: (_, _) {
        if (!completer.isCompleted) completer.complete(null);
        stream.removeListener(listener);
      },
    );
    stream.addListener(listener);
    return completer.future.timeout(
      const Duration(seconds: 10),
      onTimeout: () => null,
    );
  }

  /// Blurs and tints [cover] into the small picture. Public so that it can be tested with a made-up cover.
  static Future<ui.Image> render(
    ui.Image cover, {
    bool light = false,
    bool vivid = false,
  }) async {
    final data = await cover.toByteData(format: ui.ImageByteFormat.rawRgba);
    final luma = data == null ? 0.5 : averageLuma(data.buffer.asUint8List());
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final paint = Paint()
      ..filterQuality = FilterQuality.high
      ..imageFilter = ui.ImageFilter.blur(
        sigmaX: 5,
        sigmaY: 5,
        tileMode: TileMode.mirror,
      )
      ..colorFilter = ColorFilter.matrix(
        vivid
            ? tint(
                1,
                saturation: light
                    ? _vividLightSaturation
                    : _vividDarkSaturation,
              )
            : light
            ? tint(
                lightKeep(luma),
                lift: 1 - lightKeep(luma),
                saturation: _lightSaturation,
              )
            : tint(darkening(luma)),
      );
    // The cover fills the height and is cropped at the sides, as it would be on a tall screen
    final target = Rect.fromCenter(
      center: const Offset(width / 2, height / 2),
      width: height.toDouble(),
      height: height.toDouble(),
    );
    canvas.drawImageRect(
      cover,
      Rect.fromLTWH(0, 0, cover.width.toDouble(), cover.height.toDouble()),
      target,
      paint,
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    picture.dispose();
    return vivid ? _toneVivid(image, light: light) : image;
  }

  /// How light (in linear light, 0 to 1) the picture of [renderBelow] may be at [y], in heights of the cover: as it is
  /// over the upper part, where the sharp cover hides it, then eased down to what white words need by the name of the
  /// song, and a little further under the buttons.
  static double belowCap(double y) {
    double ease(double from, double to) {
      final t = ((y - from) / (to - from)).clamp(0.0, 1.0);
      return t * t * (3 - 2 * t);
    }

    // In steps the eye sees as even, over as much of the cover as there is: begun later, a white cover had a dark band
    // over the name
    final t = ((y - 0.2) / 0.64).clamp(0.0, 1.0);
    final root = 1.3 + (0.39 - 1.3) * (0.6 * t + 0.4 * ease(0.2, 0.84));
    return math.pow(root - 0.05 * ease(0.86, 1.15), 2.2).toDouble();
  }

  /// How much of it is seen at [y]: all of it down to the song's name, then less and less, into the colours behind.
  static double belowSeen(double y) {
    final t = ((y - 0.88) / (belowHeight / belowCover - 0.98)).clamp(0.0, 1.0);
    return 1 - t * t * (3 - 2 * t);
  }

  /// [cover] blurred, and under its foot its mirror image blurred more: laid where the sharp cover is, it is what the
  /// foot of that cover melts into, so that the colours run on down behind the buttons with no line where the picture
  /// ends, as in Apple Music. Only what is too light for white words is darkened ([belowCap]): a dark cover keeps all of
  /// its colour. Public so that it can be tested with a made-up cover.
  static Future<ui.Image> renderBelow(ui.Image cover) async {
    const side = belowCover;
    const wide = Size(side + 0.0, belowHeight + 0.0);
    Future<ui.Image> draw(void Function(Canvas canvas) paint) async {
      final recorder = ui.PictureRecorder();
      paint(Canvas(recorder));
      final picture = recorder.endRecording();
      final image = await picture.toImage(side, belowHeight);
      picture.dispose();
      return image;
    }

    // The square in the middle of the picture, as the player crops it
    final least = math.min(cover.width, cover.height).toDouble();
    final src = Rect.fromCenter(
      center: Offset(cover.width / 2, cover.height / 2),
      width: least,
      height: least,
    );
    const place = Rect.fromLTWH(0, 0, side + 0.0, side + 0.0);
    final sharp = await draw((canvas) {
      final paint = Paint()..filterQuality = FilterQuality.medium;
      canvas
        ..drawImageRect(cover, src, place, paint)
        ..translate(0, side * 2)
        ..scale(1, -1)
        ..drawImageRect(cover, src, place, paint);
    });
    final whole = Offset.zero & wide;
    Paint blurred(double sigma) => Paint()
      ..imageFilter = ui.ImageFilter.blur(
        sigmaX: sigma,
        sigmaY: sigma,
        tileMode: TileMode.clamp,
      );
    final soft = await draw(
      (canvas) => canvas
        ..drawImage(sharp, Offset.zero, blurred(1.6))
        ..saveLayer(whole, Paint())
        ..drawImage(
          sharp,
          Offset.zero,
          // Averaged this far, colours turn dull
          blurred(7)..colorFilter = ColorFilter.matrix(
            tint(1, saturation: _vividDarkSaturation),
          ),
        )
        ..drawRect(
          whole,
          Paint()
            ..blendMode = BlendMode.dstIn
            ..shader = ui.Gradient.linear(
              const Offset(0, side * 0.62),
              const Offset(0, side * 0.95),
              const [Color(0x00000000), Color(0xFF000000)],
            ),
        )
        ..restore(),
    );
    sharp.dispose();
    final data = await soft.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) return soft;
    final bytes = Uint8List.fromList(data.buffer.asUint8List());
    for (var y = 0; y < belowHeight; y++) {
      final at = (y + 0.5) / side;
      final cap = belowCap(at);
      final knee = cap * 0.6;
      final seen = belowSeen(at);
      for (var x = 0; x < side; x++) {
        final i = (y * side + x) * 4;
        final r = _srgbToLinear[bytes[i]];
        final g = _srgbToLinear[bytes[i + 1]];
        final b = _srgbToLinear[bytes[i + 2]];
        final lum = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        var keep = 1.0;
        if (lum > knee) {
          final over = lum - knee;
          keep = (knee + (cap - knee) * over / (cap - knee + over)) / lum;
        }
        // Colours are kept multiplied by how much of them is seen
        bytes[i] = (_linearToChannel(r * keep) * seen).round();
        bytes[i + 1] = (_linearToChannel(g * keep) * seen).round();
        bytes[i + 2] = (_linearToChannel(b * keep) * seen).round();
        bytes[i + 3] = (255 * seen).round();
      }
    }
    soft.dispose();
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      bytes,
      side,
      belowHeight,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    return done.future;
  }

  /// The colours of a page, in the manner of Apple Music's mesh of colours: the cover is not blurred but
  /// reduced to a [grid] of patches of colour, which are smoothed into one another. No shape of the cover is left (a
  /// face stretched across a page is a smear), only where its colours are, and they are brought up as in [render]. It
  /// is see-through, more so towards the foot, over the ground of the page, or gone there when it [fades]. Public so
  /// that it can be tested.
  static Future<ui.Image> renderPage(
    ui.Image cover, {
    bool light = false,
    bool fades = false,
  }) async {
    final data = await cover.toByteData(format: ui.ImageByteFormat.rawRgba);
    final rgba = data?.buffer.asUint8List() ?? Uint8List(0);
    final luma = averageLuma(rgba);
    final keep = lightKeep(luma);
    final tone = light
        ? tint(keep, lift: 1 - keep, saturation: _pageLightSaturation)
        : tint(darkening(luma));
    final lift = light ? bright(1, 1.15) : bright(1.15, 1);
    final cells = gridColors(rgba, cover.width, cover.height);

    const w = pageWidth + 0.0, h = pageHeight + 0.0;
    const area = Rect.fromLTWH(0, 0, w, h);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..saveLayer(area, Paint())
      ..saveLayer(
        area,
        Paint()
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: 6.5,
            sigmaY: 6.5,
            tileMode: TileMode.clamp,
          ),
      );
    for (var i = 0; i < grid * grid; i++) {
      final column = i % grid, row = i ~/ grid;
      // The cells at the edge run on past it, so that the blur has colour to take there and not nothing
      final left = column == 0 ? -w : w * column / grid;
      final right = column == grid - 1 ? 2 * w : w * (column + 1) / grid;
      final top = row == 0 ? -h : h * row / grid;
      final bottom = row == grid - 1 ? 2 * h : h * (row + 1) / grid;
      canvas.drawRect(
        Rect.fromLTRB(left, top, right, bottom),
        Paint()..color = _through(lift, _through(tone, cells[i])),
      );
    }
    canvas
      ..restore()
      ..drawRect(
        area,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.linear(
            area.topCenter,
            area.bottomCenter,
            fades
                ? const [
                    Color(0x99FFFFFF),
                    Color(0x52FFFFFF),
                    Color(0x00FFFFFF),
                  ]
                : const [
                    Color(0x99FFFFFF),
                    Color(0x80FFFFFF),
                    Color(0x66FFFFFF),
                  ],
            const [0, 0.5, 1],
          ),
      )
      ..restore();
    final picture = recorder.endRecording();
    final image = await picture.toImage(pageWidth, pageHeight);
    picture.dispose();
    return image;
  }

  /// The colour of each cell of a [grid] by [grid] division of a picture, row by row, from raw RGBA: the mean of its
  /// pixels, counting the vivid and the light ones for more. A plain mean of red and green is a muddy brown, and of a
  /// black bar around a video's picture a dark patch; this one keeps to the colours that the eye takes the cover for.
  static List<Color> gridColors(Uint8List rgba, int width, int height) {
    final sum = List.filled(grid * grid * 4, 0.0);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final at = (y * width + x) * 4;
        if (at + 3 >= rgba.length || rgba[at + 3] < 128) continue;
        final r = rgba[at], g = rgba[at + 1], b = rgba[at + 2];
        final high = math.max(r, math.max(g, b));
        final low = math.min(r, math.min(g, b));
        final vivid = high == 0 ? 0.0 : (high - low) / high;
        final weight = (0.2 + vivid) * (0.25 + high / 255);
        final cell = (y * grid ~/ height) * grid + x * grid ~/ width;
        sum[cell * 4] += r * weight;
        sum[cell * 4 + 1] += g * weight;
        sum[cell * 4 + 2] += b * weight;
        sum[cell * 4 + 3] += weight;
      }
    }
    return [
      for (var i = 0; i < grid * grid; i++)
        sum[i * 4 + 3] == 0
            ? const Color(0xFF808080)
            : Color.fromARGB(
                255,
                (sum[i * 4] / sum[i * 4 + 3]).round(),
                (sum[i * 4 + 1] / sum[i * 4 + 3]).round(),
                (sum[i * 4 + 2] / sum[i * 4 + 3]).round(),
              ),
    ];
  }

  /// [color] after the colour matrix [m].
  static Color _through(List<double> m, Color color) {
    final r = color.r * 255, g = color.g * 255, b = color.b * 255;
    int channel(int row) =>
        (m[row * 5] * r +
                m[row * 5 + 1] * g +
                m[row * 5 + 2] * b +
                m[row * 5 + 4])
            .round()
            .clamp(0, 255);
    return Color.fromARGB(255, channel(0), channel(1), channel(2));
  }

  /// A colour matrix that multiplies the colours by [gain] and makes them [vivid] times as vivid.
  static List<double> bright(double gain, double vivid) {
    const r = 0.2126, g = 0.7152, b = 0.0722;
    final s = vivid;
    double k(double v) => v * gain;
    return [
      k(r * (1 - s) + s), k(g * (1 - s)), k(b * (1 - s)), 0, 0, //
      k(r * (1 - s)), k(g * (1 - s) + s), k(b * (1 - s)), 0, 0, //
      k(r * (1 - s)), k(g * (1 - s)), k(b * (1 - s) + s), 0, 0, //
      0, 0, 0, 1, 0,
    ];
  }

  /// How bright the pixels are on average, 0 to 1, from raw RGBA.
  static double averageLuma(Uint8List rgba) {
    var sum = 0.0;
    var count = 0;
    for (var i = 0; i + 3 < rgba.length; i += 4) {
      if (rgba[i + 3] < 128) continue;
      sum +=
          (0.2126 * rgba[i] + 0.7152 * rgba[i + 1] + 0.0722 * rgba[i + 2]) /
          255;
      count++;
    }
    return count == 0 ? 0.5 : sum / count;
  }

  /// By how much to darken a cover of this [luma]: a pale cover a lot, a dark one hardly at all.
  static double darkening(double luma) =>
      (_targetLuma / (luma <= 0.01 ? 0.01 : luma)).clamp(0.38, 0.9);

  /// How much of the colour of a cover of this [luma] is kept in the light theme, the rest being white: a dark cover
  /// is faded a lot to stay pale, a light or colourful one keeps more of its colours.
  static double lightKeep(double luma) =>
      ((1 - _lightLuma) / (1 - (luma > 0.9 ? 0.9 : luma))).clamp(0.2, 0.3);

  /// A colour matrix that makes colours more vivid, darkens them by [factor] and then mixes in [lift] of white.
  static List<double> tint(
    double factor, {
    double lift = 0,
    double saturation = CoverGlow.saturation,
  }) {
    final s = saturation;
    const r = 0.2126, g = 0.7152, b = 0.0722;
    double k(double v) => v * factor;
    final white = lift * 255;
    return [
      k(r * (1 - s) + s),
      k(g * (1 - s)),
      k(b * (1 - s)),
      0,
      white,
      k(r * (1 - s)),
      k(g * (1 - s) + s),
      k(b * (1 - s)),
      0,
      white,
      k(r * (1 - s)),
      k(g * (1 - s)),
      k(b * (1 - s) + s),
      0,
      white,
      0,
      0,
      0,
      1,
      0,
    ];
  }
}
