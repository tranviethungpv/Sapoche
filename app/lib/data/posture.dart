import 'dart:async';

import 'package:flutter/services.dart';

/// How the phone itself is held, whatever way up the screen is drawn.
enum Posture { upright, side, flat }

/// Tells the first time a phone is turned on its side while someone watches. A phone that was on its side already, or lies on
/// a table with that as the last thing its sensor saw, has not been turned: it has to be seen upright or flat first.
class TurnWatch {
  TurnWatch(this._turned);

  final void Function() _turned;

  /// PostureWatch.kt and PostureWatch.swift: `watch` starts them, and answers false on a phone that cannot tell; `stop` ends
  /// it. They call `posture` with a name of [Posture] at the start and at each change.
  static const _channel = MethodChannel('app.sapoche/posture');

  /// How long the phone has to lie flat, and to be on its side, to be believed: one that leans sideways near flat is read as
  /// both in turn, and one picked up passes through its side on the way.
  static const flatFor = Duration(milliseconds: 500);
  static const sideFor = Duration(milliseconds: 200);

  Timer? _wait;
  bool _armed = false;
  bool _over = false;

  /// What the phone was first seen as, for the diary; null until it was seen.
  Posture? first;

  /// False where the phone cannot tell how it is held.
  Future<bool> start() async {
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'posture') return;
      final posture = Posture.values.asNameMap()[call.arguments];
      if (posture != null) _seen(posture);
    });
    try {
      return await _channel.invokeMethod<bool>('watch') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  void _seen(Posture posture) {
    if (_over) return;
    first ??= posture;
    _wait?.cancel();
    switch (posture) {
      case Posture.upright:
        _armed = true;
      case Posture.flat:
        if (!_armed) _wait = Timer(flatFor, () => _armed = true);
      case Posture.side:
        if (_armed) {
          _wait = Timer(sideFor, () {
            stop();
            _turned();
          });
        }
    }
  }

  void stop() {
    if (_over) return;
    _over = true;
    _wait?.cancel();
    _channel.setMethodCallHandler(null);
    _channel.invokeMethod<void>('stop').ignore();
  }
}
