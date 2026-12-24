// Finds what comes, goes or changes in one frame of a motion: the owner's "it stalls, then the blur is there"
// (`docs/ops/ui-standard.md` "Chuyển động"). Fed every frame of a change, it looks for a small square of the screen that
// changes much from one frame to the next while nothing moved round it just before or just after.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// The screen as it is drawn now, four bytes to the pixel, and how many pixels wide it is.
Future<(Uint8List, int)> drawScreen(WidgetTester t) async {
  final view = t.binding.renderViews.first;
  final layer = view.debugLayer! as OffsetLayer;
  return (await t.runAsync(() async {
    final image = await layer.toImage(view.paintBounds);
    final bytes = await image.toByteData();
    final width = image.width;
    image.dispose();
    return (bytes!.buffer.asUint8List(), width);
  }))!;
}

class Pop {
  Pop(this.frame, this.area, this.by);

  final int frame;
  final Rect area;

  /// How much the worst square of it changed, of 255.
  final double by;

  @override
  String toString() =>
      'frame $frame at ${area.left.round()},${area.top.round()} to ${area.right.round()},${area.bottom.round()} by ${by.toStringAsFixed(1)}';
}

class PopFinder {
  PopFinder({bool keep = false}) : kept = keep ? [] : null;

  static const cell = 12;

  /// What a square has to change by to be seen as a step. Words drawn at another size have their edges somewhere else, which
  /// is up to 22 and cannot be seen; a blur, a cover or a panel that comes in one frame is 60 and more.
  static const step = 24.0;

  (Uint8List, int)? _last;
  final _changes = <Float32List>[];

  /// [_changes] with what only moved a little left out.
  final _steps = <Float32List>[];
  var _across = 0, _down = 0;

  /// Every frame, for [write]; null for none kept.
  final List<(Uint8List, int)>? kept;

  void add((Uint8List, int) frame) {
    kept?.add(frame);
    final last = _last;
    _last = frame;
    if (last == null || last.$2 != frame.$2 || last.$1.length != frame.$1.length) {
      // Another window: the frames before it are not of one picture with it
      _changes.add(Float32List(0));
      _steps.add(Float32List(0));
      return;
    }
    final width = frame.$2, height = frame.$1.length ~/ 4 ~/ width;
    _across = width ~/ cell;
    _down = height ~/ cell;
    final sums = Float32List(_across * _down);
    final a = last.$1.buffer.asUint32List(), b = frame.$1.buffer.asUint32List();
    final aa = last.$1, bb = frame.$1;
    for (var y = 0; y < _down * cell; y++) {
      final row = y ~/ cell * _across, line = y * width;
      for (var x = 0; x < _across * cell; x++) {
        final k = line + x;
        if (a[k] == b[k]) continue;
        final j = k * 4;
        sums[row + x ~/ cell] += (aa[j] - bb[j]).abs() + (aa[j + 1] - bb[j + 1]).abs() + (aa[j + 2] - bb[j + 2]).abs();
      }
    }
    final stepped = Float32List(sums.length);
    for (var i = 0; i < sums.length; i++) {
      sums[i] /= cell * cell * 3;
      if (sums[i] >= step) stepped[i] = _moved(aa, bb, width, height, i % _across * cell, i ~/ _across * cell, sums[i]);
    }
    _changes.add(sums);
    _steps.add(stepped);
  }

  /// What is left of a change of [change] in the square at [left], [top] when what is in it may have moved by up to two
  /// pixels: words go from one whole pixel to the next, whatever they are asked to.
  static double _moved(Uint8List a, Uint8List b, int width, int height, int left, int top, double change) {
    var least = change;
    for (var dy = -2; dy <= 2; dy++) {
      for (var dx = -2; dx <= 2; dx++) {
        if (left + dx < 0 || top + dy < 0 || left + dx + cell > width || top + dy + cell > height) continue;
        var sum = 0;
        for (var y = 0; y < cell; y++) {
          var j = ((top + y) * width + left) * 4, k = ((top + y + dy) * width + left + dx) * 4;
          for (var x = 0; x < cell; x++, j += 4, k += 4) {
            sum += (a[k] - b[j]).abs() + (a[k + 1] - b[j + 1]).abs() + (a[k + 2] - b[j + 2]).abs();
          }
        }
        final mean = sum / (cell * cell * 3);
        if (mean < least) least = mean;
      }
    }
    return least;
  }

  /// The most that changed within [reach] squares of [x], [y] in frame [f].
  double _round(int f, int x, int y, [int reach = 5]) {
    if (f < 0 || f >= _changes.length || _changes[f].isEmpty) return 0;
    var most = 0.0;
    for (var j = y - reach; j <= y + reach; j++) {
      if (j < 0 || j >= _down) continue;
      for (var i = x - reach; i <= x + reach; i++) {
        if (i < 0 || i >= _across) continue;
        final v = _changes[f][j * _across + i];
        if (v > most) most = v;
      }
    }
    return most;
  }

  /// The frame before each of [pops] and the frame itself, side by side at [path].
  Future<void> write(WidgetTester t, List<Pop> pops, String path) => t.runAsync(() async {
    for (final pop in pops) {
      final (a, width) = kept![pop.frame - 1];
      final (b, _) = kept![pop.frame];
      final height = a.length ~/ 4 ~/ width;
      final both = img.Image(width: width * 2 + 8, height: height);
      for (final (k, bytes) in [a, b].indexed) {
        img.compositeImage(both, img.Image.fromBytes(width: width, height: height, bytes: bytes.buffer, numChannels: 4), dstX: k * (width + 8));
      }
      File('$path-${pop.frame}.png').writeAsBytesSync(img.encodePng(both, level: 1));
    }
  });

  /// The steps, one for each frame that has any. The first frame is one at rest, or else ([moving]) the change was under way
  /// by then and what went on in the frame before it is not known.
  List<Pop> pops({bool moving = false}) {
    final found = <Pop>[];
    for (var f = moving ? 2 : 1; f < _changes.length; f++) {
      if (_changes[f].isEmpty || f > 1 && _changes[f - 1].isEmpty) continue;
      Rect? area;
      var by = 0.0;
      // Not the outermost squares: what leaves the screen there has nothing beyond it to be seen moving
      for (var y = 1; y < _down - 1; y++) {
        for (var x = 1; x < _across - 1; x++) {
          final v = _steps[f][y * _across + x];
          if (v < step) continue;
          // Still on both sides, or coming to rest with it (the frame before it slow, the ones after it still)
          final before = _round(f - 1, x, y), next = _round(f + 1, x, y);
          if (before < v * 0.25 && next < v * 0.25) {
            final r = Rect.fromLTWH(x * cell + 0.0, y * cell + 0.0, cell + 0.0, cell + 0.0);
            area = area?.expandToInclude(r) ?? r;
            if (v > by) by = v;
          }
        }
      }
      if (area != null) found.add(Pop(f, area, by));
    }
    return found;
  }
}
