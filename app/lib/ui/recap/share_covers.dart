import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../data/app_log.dart';
import '../widgets/artwork.dart';
import '../widgets/cached_cover.dart';
import '../widgets/cover_scope.dart';

/// Gets the bytes of a picture at [url], or null when it cannot be had. Where the picture of a cover comes from.
typedef CoverFetch = Future<Uint8List?> Function(String url);

/// How long one cover is waited for: a picture made for sharing leaves a cover out rather than wait on a slow one.
const _coverWait = Duration(seconds: 8);

/// The covers as the app keeps them on a phone (a file once fetched), and fetched from the address in a browser.
Future<Uint8List?> fetchCoverBytes(String url) async {
  try {
    final bytes = kIsWeb ? await http.readBytes(Uri.parse(url)) : await CoverFiles.bytes(url);
    return bytes.isEmpty ? null : bytes;
  } on Object {
    return null;
  }
}

/// Where the covers come from; a test puts its own here.
@visibleForTesting
CoverFetch shareCoverFetch = fetchCoverBytes;

/// The covers of a picture that is being made, decoded to pixels. A picture made out of the screen cannot wait for a cover to
/// arrive, and in a browser cannot draw one that the page did not fetch as bytes, so every cover is brought in first, and a
/// cover that did not come is left to the plain tile.
class ShareCovers implements CoverSource {
  ShareCovers() : _fetch = shareCoverFetch;

  final CoverFetch _fetch;
  final Map<String, ui.Image> _images = {};
  bool _disposed = false;

  @override
  ui.Image? operator [](String url) => _images[url];

  int get length => _images.length;

  /// Brings in every cover of [urls], six at a time. Done when they are all in or given up on; never throws.
  Future<void> load(Iterable<String> urls) async {
    final queue = urls.toSet().where((u) => !_images.containsKey(u)).toList();
    var failed = 0;
    Future<void> worker() async {
      while (queue.isNotEmpty && !_disposed) {
        final url = queue.removeLast();
        final image = await _one(url);
        if (_disposed) return image?.dispose();
        if (image == null) {
          failed++;
        } else {
          _images[url] = image;
        }
      }
    }

    await Future.wait([for (var i = 0; i < 6; i++) worker()]);
    if (failed > 0) AppLog.w('recap', 'share covers missing=$failed');
  }

  /// The largest picture of [url] there is, then the one without bars, then the one the song came with.
  Future<ui.Image?> _one(String url) async {
    final asked = <String>{};
    for (final address in [sharpThumbnail(url), barlessThumbnail(url), url]) {
      if (!asked.add(address)) continue;
      try {
        final bytes = await _fetch(address).timeout(_coverWait);
        if (bytes == null) continue;
        final codec = await ui.instantiateImageCodec(bytes);
        try {
          return (await codec.getNextFrame()).image;
        } finally {
          codec.dispose();
        }
      } on Object {
        // This address gave nothing a picture can be made of: the next
      }
    }
    return null;
  }

  void dispose() {
    _disposed = true;
    for (final image in _images.values) {
      image.dispose();
    }
    _images.clear();
  }
}
