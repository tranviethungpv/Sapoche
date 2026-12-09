import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'transparency_port.dart';

TransparencyPort createTransparencyPort() => _BrowserTransparency();

class _BrowserTransparency implements TransparencyPort {
  _BrowserTransparency()
    : _query = web.window.matchMedia('(prefers-reduced-transparency: reduce)') {
    _query.addEventListener(
      'change',
      ((web.Event _) => _changes.add(_query.matches)).toJS,
    );
  }

  final web.MediaQueryList _query;
  final _changes = StreamController<bool>.broadcast();

  @override
  bool get reduced => _query.matches;

  @override
  Stream<bool> get changes => _changes.stream;
}
