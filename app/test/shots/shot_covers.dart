import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// The covers whose colours matter to a test of contrast: the pink bars of the player over a pink, a red and a peach cover, and a
/// nearly white and a nearly black one. Any other address draws a colour of its own.
const _hues = {'pinkcover00': (345.0, 0.75, 0.72), 'redcover000': (2.0, 0.75, 0.45), 'peachcover0': (22.0, 0.9, 0.78), 'whitecover0': (40.0, 0.2, 0.94), 'blackcover0': (260.0, 0.2, 0.07)};

final _drawn = <String, Uint8List>{};
var _asked = 0;
var _answered = 0;

/// A cover that looks like an album's, for an address: a smooth diagonal between two colours and a soft disc, both
/// chosen by the video id in the address (so the sizes a cover is asked in are one picture), the same every run.
Uint8List albumCover(String url) => _drawn.putIfAbsent(_coverId(url), () => _draw(_coverId(url)));

/// The sizes one cover is asked in (`/vi/<id>/<size>.jpg`, `<address>=w120-h120`) are one picture.
String _coverId(String url) => RegExp(r'/vi/([^/]+)/').firstMatch(url)?.group(1) ?? url.split('/').last.split('=').first;

Uint8List _draw(String id) {
  var hash = 7;
  for (final unit in id.codeUnits) {
    hash = (hash * 131 + unit) & 0x7FFFFFFF;
  }
  final hue = (hash % 360).toDouble();
  (int, int, int) rgb(double h, double s, double l) {
    final c = HSLColor.fromAHSL(1, h % 360, s, l).toColor();
    return ((c.r * 255).round(), (c.g * 255).round(), (c.b * 255).round());
  }

  final own = _hues[id];
  final a = own == null ? rgb(hue, 0.65, 0.55) : rgb(own.$1, own.$2, own.$3);
  final b = own == null ? rgb(hue + 50, 0.7, 0.3) : rgb(own.$1 + 8, own.$2, own.$3 * 0.85);
  final disc = own == null ? rgb(hue + 180, 0.5, 0.75) : rgb(own.$1 + 15, own.$2 * 0.8, own.$3);
  const side = 240;
  final image = img.Image(width: side, height: side);
  final cx = side * (0.3 + (hash >> 8) % 40 / 100), cy = side * (0.3 + (hash >> 12) % 40 / 100);
  for (var y = 0; y < side; y++) {
    for (var x = 0; x < side; x++) {
      final k = (x + y) / (2 * side);
      var r = a.$1 * (1 - k) + b.$1 * k, g = a.$2 * (1 - k) + b.$2 * k, bl = a.$3 * (1 - k) + b.$3 * k;
      final d = math.sqrt((x - cx) * (x - cx) + (y - cy) * (y - cy)) / (side * 0.28);
      if (d < 1) {
        final m = 0.55 * (1 - d * d);
        r = r * (1 - m) + disc.$1 * m;
        g = g * (1 - m) + disc.$2 * m;
        bl = bl * (1 - m) + disc.$3 * m;
      }
      image.setPixelRgb(x, y, r.round(), g.round(), bl.round());
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}

/// From here every picture address answers with a drawn cover ([albumCover]) instead of the error the tests get; undone by
/// [stopCovers], which has to run inside the test.
void startCovers() => debugNetworkImageHttpClientProvider = _CoverClient.new;
void stopCovers() => debugNetworkImageHttpClientProvider = null;

/// Lets the covers asked for come in: they are fetched and decoded outside the test's clock.
Future<void> settleCovers(WidgetTester t) async {
  var calm = 0;
  // Calm for a few rounds: a cover that is in may make another be asked for (the backdrop reads the one of the song)
  for (var i = 0; i < 60 && calm < 6; i++) {
    final before = _answered;
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    await t.pump();
    calm = _asked == _answered && before == _answered ? calm + 1 : 0;
  }
  // Not until nothing moves: the spinner of a video that loads never stops
  for (var i = 0; i < 4; i++) {
    await t.pump(const Duration(milliseconds: 500));
  }
}

/// [draw], with covers for as long as it runs.
Future<void> withCovers(WidgetTester t, Future<void> Function() draw) async {
  final outer = debugNetworkImageHttpClientProvider;
  startCovers();
  try {
    await draw();
    await settleCovers(t);
  } finally {
    debugNetworkImageHttpClientProvider = outer;
  }
}

class _CoverClient implements HttpClient {
  @override
  bool autoUncompress = false;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _CoverRequest(url);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CoverRequest implements HttpClientRequest {
  _CoverRequest(this.uri);

  @override
  final Uri uri;

  @override
  Future<HttpClientResponse> close() async {
    _asked++;
    return _CoverResponse(albumCover(uri.toString()));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CoverResponse extends Stream<List<int>> implements HttpClientResponse {
  _CoverResponse(this.bytes);

  final Uint8List bytes;

  @override
  int get statusCode => HttpStatus.ok;

  @override
  int get contentLength => bytes.length;

  @override
  HttpClientResponseCompressionState get compressionState => HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData, {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream<List<int>>.value(bytes).listen(onData, onError: onError, cancelOnError: cancelOnError, onDone: () {
        _answered++;
        onDone?.call();
      });

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
