import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

/// Watches browser main-thread blocks via the PerformanceObserver Long Tasks API where supported (Chrome, Edge), feeding tasks
/// over 100 ms into [SlowFrameMonitor] so web stutters are logged even when Flutter `FrameTiming` does not fire.
void Function()? watchLongTasks(void Function(int durationMs) onTask) {
  try {
    final global = globalContext;
    if (!global.has('PerformanceObserver')) return null;
    final observer = web.PerformanceObserver(
      ((web.PerformanceObserverEntryList list, web.PerformanceObserver _) {
        final entries = list.getEntries().toDart;
        for (final entry in entries) {
          final ms = entry.duration.round();
          if (ms > 100) onTask(ms);
        }
      }).toJS,
    );
    observer.observe(web.PerformanceObserverInit(entryTypes: ['longtask'.toJS].toJS));
    return () => observer.disconnect();
  } on Object {
    // Safari and Firefox do not implement `longtask`; FrameTiming still covers them when available
    return null;
  }
}
