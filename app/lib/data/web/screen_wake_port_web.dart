import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'screen_wake_port.dart';

ScreenWakePort createScreenWakePort() => _BrowserScreenWake();

/// The browser lets a wake lock go by itself when the page is hidden (another tab, the phone locked), so it is asked
/// for again when the page shows while it is still wanted.
class _BrowserScreenWake implements ScreenWakePort {
  _BrowserScreenWake() {
    web.document.addEventListener(
      'visibilitychange',
      ((web.Event _) {
        if (_wanted && web.document.visibilityState == 'visible') _ask();
      }).toJS,
    );
  }

  bool _wanted = false;
  web.WakeLockSentinel? _lock;

  /// Whether this browser has the Screen Wake Lock API at all.
  static bool get _has => web.window.navigator.has('wakeLock');

  @override
  void keep(bool on) {
    _wanted = on;
    if (!_has) return;
    if (on) {
      _ask();
    } else {
      final lock = _lock;
      _lock = null;
      lock?.release();
    }
  }

  void _ask() {
    if (_lock != null && !_lock!.released) return;
    web.window.navigator.wakeLock.request('screen').toDart.then(
      (lock) {
        // Let go of while it was on its way
        if (!_wanted) {
          lock.release();
          return;
        }
        _lock = lock;
      },
      onError: (Object e) {
        // A page not in front, a battery saver: the screen goes dark as it would
        web.console.log('screen wake refused: $e'.toJS);
      },
    );
  }
}
