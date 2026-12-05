import 'dart:ui' show FrameTiming;

import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/frame_watch.dart';

void main() {
  test('RouteTracker sanitizes route names and never keeps ids or query parameters', () {
    expect(RouteTracker.sanitize(null), '/');
    expect(RouteTracker.sanitize(''), '/');
    expect(RouteTracker.sanitize('/'), '/');
    expect(RouteTracker.sanitize('settings'), '/settings');
    expect(RouteTracker.sanitize('/settings?tab=advanced'), '/settings');
    expect(RouteTracker.sanitize('library:42'), '/library');
    expect(RouteTracker.sanitize('room:ABCDEF?k=secret'), '/room');
  });

  test('SlowFrameMonitor ignores frames within 100 ms and logs a slow frame at once', () {
    var clock = DateTime(2026, 12, 5, 10, 0, 0);
    final lines = <String>[];
    final monitor = SlowFrameMonitor(
      report: lines.add,
      now: () => clock,
      route: () => 'settings',
    );
    addTearDown(monitor.dispose);

    monitor.record(build: const Duration(milliseconds: 16), raster: const Duration(milliseconds: 100));
    expect(lines, isEmpty);

    monitor.record(build: const Duration(milliseconds: 145), raster: const Duration(milliseconds: 12));
    expect(lines, ['slow frames: 1 in the last 10 s, worst build=145ms raster=12ms on /settings']);
  });

  test('SlowFrameMonitor coalesces bursts into at most one line per 10 seconds with worst build/raster', () {
    var clock = DateTime(2026, 12, 5, 10, 0, 0);
    final lines = <String>[];
    final monitor = SlowFrameMonitor(
      report: lines.add,
      now: () => clock,
      route: () => '/',
    );
    addTearDown(monitor.dispose);

    monitor.record(build: const Duration(milliseconds: 120), raster: const Duration(milliseconds: 20), route: '/');
    expect(lines.length, 1);

    // Three more slow frames within the 10 s window are held and coalesced
    clock = clock.add(const Duration(seconds: 2));
    monitor.record(build: const Duration(milliseconds: 180), raster: const Duration(milliseconds: 40), route: 'library:77');
    clock = clock.add(const Duration(seconds: 3));
    monitor.record(build: const Duration(milliseconds: 90), raster: const Duration(milliseconds: 260), route: 'settings');
    clock = clock.add(const Duration(seconds: 1));
    monitor.record(build: const Duration(milliseconds: 110), raster: const Duration(milliseconds: 30), route: '/');
    expect(lines.length, 1);

    // After the 10 s window, flush outputs all three coalesced with worst build, worst raster, and route of worst frame
    clock = clock.add(const Duration(seconds: 5));
    monitor.flush();
    expect(lines.length, 2);
    expect(lines.last, 'slow frames: 3 in the last 10 s, worst build=180ms raster=260ms on /settings');
    expect(lines.last, isNot(contains('77')));
  });

  test('SlowFrameMonitor skips the first cold-start frame from scheduler timings', () {
    final clock = DateTime(2026, 12, 5, 10, 0, 0);
    final lines = <String>[];
    final monitor = SlowFrameMonitor(
      report: lines.add,
      now: () => clock,
      route: () => '/',
    );
    addTearDown(monitor.dispose);

    FrameTiming frame(int buildMs, int rasterMs) => FrameTiming(
      vsyncStart: 0,
      buildStart: 0,
      buildFinish: buildMs * 1000,
      rasterStart: buildMs * 1000,
      rasterFinish: (buildMs + rasterMs) * 1000,
      rasterFinishWallTime: (buildMs + rasterMs) * 1000,
    );

    // First frame (cold-start shader/pipeline warmup) is ignored even if raster > 100 ms
    monitor.handleTimings([frame(2, 120)]);
    expect(lines, isEmpty);

    // Subsequent slow frames are reported normally
    monitor.handleTimings([frame(5, 130)]);
    expect(lines, ['slow frames: 1 in the last 10 s, worst build=5ms raster=130ms on /']);
  });
}
