import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_color_utilities/material_color_utilities.dart';

import '../../data/app_log.dart';
import 'artwork.dart';
import 'cached_cover.dart';

/// The colour a cover is of: its pixels gathered into a few colours, and the one that stands for the picture picked
/// by how much of it there is and how vivid it is, the way Android picks the colours of a wallpaper (Material's
/// `QuantizerCelebi` and `Score`). Read once per cover from a picture 48 pixels wide, and kept for the session.
abstract final class CoverHue {
  static final _known = <String, Color?>{};
  static final _reading = <String, Future<Color?>>{};
  static final _logged = <String>{};

  /// Whether [url] has been read, whatever came of it.
  static bool isKnown(String url) => _known.containsKey(url);

  /// The colour of [url] once read: null also when it has none (grey, black, white) or could not be read.
  static Color? known(String url) => _known[url];

  static Future<Color?> of(String url) {
    if (_known.containsKey(url)) return SynchronousFuture(_known[url]);
    return _reading[url] ??= _read(url).then((hue) {
      _reading.remove(url);
      return _known[url] = hue;
    });
  }

  static Future<Color?> _read(String url) async {
    final done = Completer<ui.Image?>();
    // The small picture without black bars, the one the card shows
    final stream = ResizeImage(CachedCover(barlessThumbnail(url)), width: 48).resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        if (!done.isCompleted) done.complete(pixelsOf(info)?.clone());
        info.dispose();
        stream.removeListener(listener);
      },
      onError: (_, _) {
        if (!done.isCompleted) done.complete(null);
        stream.removeListener(listener);
      },
    );
    stream.addListener(listener);
    final image = await done.future.timeout(const Duration(seconds: 10), onTimeout: () => null);
    if (image == null) return _fellBack('load');
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) return _fellBack('pixels');
      return await pick(data.buffer.asUint8List());
    } catch (_) {
      return _fellBack('pixels');
    } finally {
      image.dispose();
    }
  }

  static Color? _fellBack(String reason) {
    if (_logged.add(reason)) AppLog.w('ui', 'cover hue fell back to the card colour: reason=$reason');
    return null;
  }

  /// The colour that stands for the picture [rgba], or null when it has none worth tinting with (grey, black, white).
  @visibleForTesting
  static Future<Color?> pick(Uint8List rgba) async {
    final pixels = [
      for (var i = 0; i + 3 < rgba.length; i += 4)
        if (rgba[i + 3] == 255) 0xFF000000 | rgba[i] << 16 | rgba[i + 1] << 8 | rgba[i + 2],
    ];
    if (pixels.isEmpty) return null;
    final gathered = await QuantizerCelebi().quantize(pixels, 128);
    const none = 0;
    final best = Score.score(gathered.colorToCount, desired: 1, fallbackColorARGB: none).first;
    return best == none ? null : Color(best);
  }

  /// The two inks of a cover of [hue], one hue at two depths, so that it looks printed in one colour rather than
  /// turned inside out (owner, 2026-12-13: two hues looked like a negative). The deep one is where white words stand.
  static (Color, Color) inks(Color hue) {
    final hct = Hct.fromInt(hue.toARGB32());
    return (
      Color(Hct.from(hct.hue, math.min(hct.chroma, 36), 14).toInt()),
      Color(Hct.from(hct.hue, math.min(hct.chroma, 48), 80).toInt()),
    );
  }

  /// [design] turned a little towards [hue] (at most 15°), so that a drawn colour sits with the cover under it.
  static Color harmonize(Color design, Color hue) =>
      Color(Blend.harmonize(design.toARGB32(), hue.toARGB32())).withValues(alpha: design.a);

  @visibleForTesting
  static void remember(String url, Color? hue) => _known[url] = hue;

  @visibleForTesting
  static void reset() {
    _known.clear();
    _reading.clear();
    _logged.clear();
  }
}

/// Builds with the colour of the cover [url] ([CoverHue.of]): null while it is being read, [fallback] when the cover
/// has no colour or cannot be read.
class CoverHueBuilder extends StatefulWidget {
  const CoverHueBuilder({super.key, required this.url, required this.fallback, required this.builder});

  final String url;
  final Color fallback;
  final Widget Function(BuildContext context, Color? hue) builder;

  @override
  State<CoverHueBuilder> createState() => _CoverHueBuilderState();
}

class _CoverHueBuilderState extends State<CoverHueBuilder> {
  bool _read = false;
  Color? _hue;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  @override
  void didUpdateWidget(CoverHueBuilder old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) _ask();
  }

  void _ask() {
    final url = widget.url;
    _read = CoverHue.isKnown(url);
    _hue = CoverHue.known(url);
    if (_read) return;
    CoverHue.of(url).then((hue) {
      if (!mounted || widget.url != url) return;
      setState(() {
        _read = true;
        _hue = hue;
      });
    });
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _read ? _hue ?? widget.fallback : null);
}
