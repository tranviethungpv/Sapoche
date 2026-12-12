import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../../data/app_log.dart';
import 'artwork.dart';
import 'cached_cover.dart';

/// The colour a cover ends in along its bottom edge, deepened until white words read on it: the ground of the words
/// under a "Top Picks" card, so that the picture runs on into them as one (Apple Music iOS 27). Read once per cover
/// from a picture a few dozen pixels wide, and kept for the rest of the session.
abstract final class CoverTone {
  static final _known = <String, Color?>{};
  static final _reading = <String, Future<Color?>>{};
  static final _logged = <String>{};

  /// The tone of [url] when it has been read already (null also when it could not be read).
  static Color? known(String url) => _known[url];

  /// Whether [url] has been read, whatever came of it.
  static bool isKnown(String url) => _known.containsKey(url);

  /// The tone of [url], or null when its pixels cannot be had (no picture, a browser that will not show them).
  static Future<Color?> of(String url) {
    if (_known.containsKey(url)) return SynchronousFuture(_known[url]);
    return _reading[url] ??= _read(url).then((tone) {
      _reading.remove(url);
      return _known[url] = tone;
    });
  }

  static Future<Color?> _read(String url) async {
    final done = Completer<ui.Image?>();
    // The small picture without black bars: the same picture as the cover, cropped the same way
    final stream = ResizeImage(CachedCover(barlessThumbnail(url)), width: 32).resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        if (!done.isCompleted) done.complete(info.image.clone());
        info.dispose();
        stream.removeListener(listener);
      },
      onError: (_, _) {
        if (!done.isCompleted) done.complete(null);
        stream.removeListener(listener);
      },
    );
    stream.addListener(listener);
    final image = await done.future;
    if (image == null) return _fellBack('load');
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final edge = data == null ? null : edgeOf(data.buffer.asUint8List(), image.width, image.height);
      return edge == null ? _fellBack('pixels') : deepForWhite(edge);
    } catch (_) {
      return _fellBack('pixels');
    } finally {
      image.dispose();
    }
  }

  static Color? _fellBack(String reason) {
    if (_logged.add(reason)) AppLog.w('ui', 'pick tone fell back: reason=$reason');
    return null;
  }

  /// The mean colour of the bottom eighth of the square a cover shows of [rgba] (the middle of a wide picture), or
  /// null when there is nothing there to see.
  @visibleForTesting
  static Color? edgeOf(Uint8List rgba, int width, int height) {
    final side = width < height ? width : height;
    final left = (width - side) ~/ 2;
    final rows = (side / 8).ceil();
    var r = 0.0, g = 0.0, b = 0.0, weight = 0.0;
    for (var y = height - rows; y < height; y++) {
      for (var x = left; x < left + side; x++) {
        final i = (y * width + x) * 4;
        final a = rgba[i + 3] / 255;
        r += rgba[i] * a;
        g += rgba[i + 1] * a;
        b += rgba[i + 2] * a;
        weight += a;
      }
    }
    if (weight < 1) return null;
    return Color.fromARGB(255, (r / weight).round(), (g / weight).round(), (b / weight).round());
  }

  /// [colour] made only as deep as white words need to read on it at 4.5:1, its hue and saturation kept.
  static Color deepForWhite(Color colour) {
    final hsl = HSLColor.fromColor(colour);
    var lightness = hsl.lightness;
    var deep = colour;
    while (1.05 / (deep.computeLuminance() + 0.05) < 4.5 && lightness > 0) {
      lightness = (lightness - 0.02).clamp(0.0, 1.0);
      deep = hsl.withLightness(lightness).toColor();
    }
    return deep;
  }

  @visibleForTesting
  static void reset() {
    _known.clear();
    _reading.clear();
    _logged.clear();
  }
}
