/// What [WebBackend] needs of the browser to keep the screen on while the words of the song are read (the Screen Wake
/// Lock API, which some browsers have and others do not: where it is missing, the screen goes dark as it would).
/// [screen_wake_port_web.dart] is the page's.
abstract interface class ScreenWakePort {
  /// Keeps the screen on ([on]) or lets it go dark again.
  void keep(bool on);
}

/// For a test, and for everything that is not a page: remembers what it was asked.
class RecordedScreenWake implements ScreenWakePort {
  final asks = <bool>[];

  @override
  void keep(bool on) => asks.add(on);
}
