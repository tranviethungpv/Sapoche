import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'data/app_log.dart';
import 'frame_watch_stub.dart' if (dart.library.js_interop) 'frame_watch_web.dart' as web_long_tasks;

/// Tracks the top safe route name (never a song, room code, playlist id or search term) so slow-frame warnings say which screen
/// was showing without leaking personal data.
class RouteTracker extends NavigatorObserver {
  RouteTracker._();

  static final RouteTracker instance = RouteTracker._();

  final _stack = <String>[];

  /// The current safe route name, like `/` or `/settings`.
  String get current => _stack.isEmpty ? '/' : _stack.last;

  /// Turns a [RouteSettings.name] into a safe page label with no ids or query parameters.
  static String sanitize(String? raw) {
    if (raw == null || raw.isEmpty || raw == '/') return '/';
    final cut = raw.indexOf('?');
    final clean = cut >= 0 ? raw.substring(0, cut) : raw;
    if (clean.startsWith('library:')) return '/library';
    final colon = clean.indexOf(':');
    final head = colon >= 0 ? clean.substring(0, colon) : clean;
    final safe = head.replaceAll(RegExp(r'[^a-zA-Z0-9/_-]'), '');
    if (safe.isEmpty || safe == '/') return '/';
    return safe.startsWith('/') ? safe : '/$safe';
  }

  String _labelOf(Route<dynamic> route) {
    final name = route.settings.name;
    if (name == null || name.isEmpty) return current;
    return sanitize(name);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.add(_labelOf(route));
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_stack.isNotEmpty) _stack.removeLast();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_stack.isNotEmpty) _stack.removeLast();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (_stack.isNotEmpty) _stack.removeLast();
    if (newRoute != null) _stack.add(_labelOf(newRoute));
  }
}

/// Counts frames whose build or raster exceeded [threshold] (100 ms) and writes at most one warning every [window] (10 s) to
/// the diary under tag `frame`, so a real stutter leaves a trace in exported logs without flooding them.
class SlowFrameMonitor {
  SlowFrameMonitor({
    void Function(String line)? report,
    DateTime Function()? now,
    String Function()? route,
    this.threshold = const Duration(milliseconds: 100),
    this.window = const Duration(seconds: 10),
  }) : _report = report ?? ((line) => AppLog.w('frame', line)),
       _now = now ?? DateTime.now,
       _route = route ?? (() => RouteTracker.instance.current);

  final void Function(String line) _report;
  final DateTime Function() _now;
  final String Function() _route;
  final Duration threshold;
  final Duration window;

  var _count = 0;
  var _worstBuild = Duration.zero;
  var _worstRaster = Duration.zero;
  var _worstRoute = '/';
  DateTime? _lastReported;
  Timer? _flushTimer;
  var _started = false;
  var _warmedUp = false;
  void Function()? _stopWeb;

  /// Starts listening to Flutter frame timings (and on the web, the browser's Long Tasks API as a fallback).
  void start() {
    if (_started) return;
    _started = true;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    if (kIsWeb) {
      _stopWeb = web_long_tasks.watchLongTasks((ms) {
        record(build: Duration(milliseconds: ms), raster: Duration.zero);
      });
    }
  }

  void _onTimings(List<FrameTiming> timings) {
    for (final t in timings) {
      // Skip the very first frame after startup: shader/pipeline warmup consistently rasterizes in >100 ms on cold start.
      if (!_warmedUp) {
        _warmedUp = true;
        continue;
      }
      record(build: t.buildDuration, raster: t.rasterDuration);
    }
  }

  /// Exposes [_onTimings] for unit tests verifying cold-start warmup skipping.
  @visibleForTesting
  void handleTimings(List<FrameTiming> timings) => _onTimings(timings);

  /// Notes one frame (or one browser long task); ignores anything within [threshold].
  void record({required Duration build, required Duration raster, String? route}) {
    if (build <= threshold && raster <= threshold) return;
    final page = RouteTracker.sanitize(route ?? _route());
    final worstBefore = _worstBuild >= _worstRaster ? _worstBuild : _worstRaster;
    final worstNow = build >= raster ? build : raster;
    if (_count == 0 || worstNow >= worstBefore) _worstRoute = page;
    if (build > _worstBuild) _worstBuild = build;
    if (raster > _worstRaster) _worstRaster = raster;
    _count++;

    final at = _now();
    final last = _lastReported;
    if (last == null || at.difference(last) >= window) {
      _flush(at);
    } else if (_flushTimer == null) {
      final wait = window - at.difference(last);
      _flushTimer = Timer(wait, () {
        _flushTimer = null;
        if (_count > 0) _flush(_now());
      });
    }
  }

  /// Flushes any buffered slow frames now (used on disposal or in tests).
  void flush() {
    _flushTimer?.cancel();
    _flushTimer = null;
    if (_count > 0) _flush(_now());
  }

  void _flush(DateTime at) {
    _flushTimer?.cancel();
    _flushTimer = null;
    final line =
        'slow frames: $_count in the last ${window.inSeconds} s, '
        'worst build=${_worstBuild.inMilliseconds}ms raster=${_worstRaster.inMilliseconds}ms on $_worstRoute';
    _count = 0;
    _worstBuild = Duration.zero;
    _worstRaster = Duration.zero;
    _worstRoute = '/';
    _lastReported = at;
    _report(line);
  }

  void dispose() {
    _flushTimer?.cancel();
    _flushTimer = null;
    _stopWeb?.call();
    _stopWeb = null;
    if (_started) {
      SchedulerBinding.instance.removeTimingsCallback(_onTimings);
      _started = false;
    }
  }
}
