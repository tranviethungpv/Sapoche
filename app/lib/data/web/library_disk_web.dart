import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'library_store.dart';

/// The library in the IndexedDB of the browser: split into parts (`library.core`, `library.history`, `library.recap`) so a
/// change only encodes and writes its own part, while still reading legacy single-record `library` documents on upgrade.
class IndexedDbDisk implements PartedLibraryDisk {
  IndexedDbDisk({this.name = 'sapoche', this.key = 'library'});

  final String name;
  final String key;
  static const _store = 'documents';

  Future<web.IDBDatabase> _open() {
    final done = Completer<web.IDBDatabase>();
    final request = web.window.indexedDB.open(name, 1);
    request.onupgradeneeded = ((web.Event _) {
      (request.result as web.IDBDatabase).createObjectStore(_store);
    }).toJS;
    request.onsuccess = ((web.Event _) => done.complete(request.result as web.IDBDatabase)).toJS;
    request.onerror = ((web.Event _) => done.completeError(StateError('IndexedDB would not open: ${request.error?.message}'))).toJS;
    return done.future;
  }

  Future<T> _run<T>(String mode, web.IDBRequest Function(web.IDBObjectStore store) ask, T Function(JSAny? result) read) async {
    final db = await _open();
    try {
      final done = Completer<T>();
      final request = ask(db.transaction(_store.toJS, mode).objectStore(_store));
      request.onsuccess = ((web.Event _) => done.complete(read(request.result))).toJS;
      request.onerror = ((web.Event _) => done.completeError(StateError('IndexedDB failed: ${request.error?.message}'))).toJS;
      return await done.future;
    } finally {
      db.close();
    }
  }

  @override
  Future<String?> read() => _run('readonly', (s) => s.get(key.toJS), (r) => (r as JSString?)?.toDart);

  @override
  Future<void> write(String json) => _run('readwrite', (s) => s.put(json.toJS, key.toJS), (_) {});

  @override
  Future<Map<String, String>> readParts(List<String> parts) async {
    final db = await _open();
    try {
      final tx = db.transaction(_store.toJS, 'readonly');
      final store = tx.objectStore(_store);
      final out = <String, String>{};
      final pending = <Future<void>>[];
      for (final part in parts) {
        final done = Completer<void>();
        final req = store.get('$key.$part'.toJS);
        req.onsuccess = ((web.Event _) {
          final text = (req.result as JSString?)?.toDart;
          if (text != null) out[part] = text;
          done.complete();
        }).toJS;
        req.onerror = ((web.Event _) => done.completeError(StateError('IndexedDB failed: ${req.error?.message}'))).toJS;
        pending.add(done.future);
      }
      await Future.wait(pending);
      return out;
    } finally {
      db.close();
    }
  }

  @override
  Future<void> writeParts(Map<String, String> parts, {bool dropLegacy = false}) async {
    if (parts.isEmpty) return;
    final db = await _open();
    try {
      final tx = db.transaction(_store.toJS, 'readwrite');
      final store = tx.objectStore(_store);
      final done = Completer<void>();
      tx.oncomplete = ((web.Event _) => done.complete()).toJS;
      tx.onerror = ((web.Event _) => done.completeError(StateError('IndexedDB failed: ${tx.error?.message}'))).toJS;
      tx.onabort = ((web.Event _) => done.completeError(StateError('IndexedDB aborted'))).toJS;
      for (final e in parts.entries) {
        store.put(e.value.toJS, '$key.${e.key}'.toJS);
      }
      if (dropLegacy) {
        store.delete(key.toJS);
      }
      await done.future;
    } finally {
      db.close();
    }
  }
}
