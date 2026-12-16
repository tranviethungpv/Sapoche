import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Opens a browser `<input type="file">` for CSV/JSON/TXT playlist imports (B4).
Future<({String name, String text})?> pickBrowserTextFile() {
  final completer = Completer<({String name, String text})?>();
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = '.csv,.json,.txt,text/csv,application/json,text/plain';

  input.onchange = ((web.Event _) {
    final file = input.files?.item(0);
    if (file == null) {
      if (!completer.isCompleted) completer.complete(null);
      return;
    }
    final reader = web.FileReader();
    reader.onload = ((web.Event _) {
      final result = reader.result;
      final text = result.isA<JSString>() ? (result as JSString).toDart : '';
      if (!completer.isCompleted) completer.complete((name: file.name, text: text));
    }).toJS;
    reader.onerror = ((web.Event _) {
      if (!completer.isCompleted) completer.complete(null);
    }).toJS;
    reader.readAsText(file);
  }).toJS;

  input.oncancel = ((web.Event _) {
    if (!completer.isCompleted) completer.complete(null);
  }).toJS;

  input.click();
  return completer.future;
}
