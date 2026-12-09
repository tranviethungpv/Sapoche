import 'dart:async';

/// What [WebBackend] needs of the browser to know that the person asked for less transparency (`prefers-reduced-transparency`,
/// which some browsers have and others do not: where it is missing, it never says "reduced"). [transparency_port_web.dart] is the
/// page's.
abstract class TransparencyPort {
  /// Whether less transparency is asked for now.
  bool get reduced;

  /// The new answer, each time the person changes the setting while the page is open.
  Stream<bool> get changes;
}

/// For a test, and for everything that is not a page.
class FixedTransparency implements TransparencyPort {
  FixedTransparency([this.reduced = false]);

  @override
  bool reduced;

  final _changes = StreamController<bool>.broadcast();

  @override
  Stream<bool> get changes => _changes.stream;

  void set(bool value) {
    reduced = value;
    _changes.add(value);
  }
}
