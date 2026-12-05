import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_log.dart';
import '../recap/recap_rows.dart';
import 'recap_doc.dart';
import 'sync_client.dart';
import 'sync_controller.dart';
import 'sync_crypto.dart';

/// Where the engine keeps what it must remember between runs (one text).
abstract interface class RecapStateStore {
  Future<String?> read();
  Future<void> write(String text);
}

/// In the preferences of the app, as the library's sync state is.
class PrefsRecapState implements RecapStateStore {
  const PrefsRecapState();

  static const _key = 'recap.sync';

  @override
  Future<String?> read() async => (await SharedPreferences.getInstance()).getString(_key);

  @override
  Future<void> write(String text) async => (await SharedPreferences.getInstance()).setString(_key, text);
}

/// What came of putting a backup file's statistics in: how many devices the file spoke of and how many of them added something.
class RecapRestored {
  const RecapRestored({required this.devices, required this.added});

  final int devices;
  final int added;
}

/// Keeps the listening statistics of all the devices of one person: this device's own (which the native side counts) and what the
/// others sent, so that the Recap is the same wherever it is opened and is not lost with a phone.
///
/// The statistics travel as a document of their own beside the library, under names the same key gives (`SyncKey.deriveRecap`), so
/// whoever syncs a library has them and nothing else is asked. Each device writes only its own part; parts are added up when the
/// report is worked out (see [RecapDoc]). Nothing here ever touches the library's sync, and a failure here is only a line in the log.
class RecapSync extends ChangeNotifier {
  RecapSync({
    required this._ownRows,
    required this._clearOwn,
    required this._key,
    required this._transport,
    required this._store,
    int Function()? nowMs,
    this.offload = true,
    this.offloadBytes = 16 * 1024,
    this.pushGap = const Duration(hours: 1),
    this.openGap = const Duration(days: 1),
    this.pageGap = const Duration(minutes: 5),
  }) : _now = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch);

  /// What the native side holds of this device's statistics, all of it.
  final Future<RecapRows> Function() _ownRows;

  /// Clears this device's own statistics without telling the others (they are cleared already: that is why this is called).
  final Future<void> Function() _clearOwn;
  final SyncKey? Function() _key;
  final SyncTransport _transport;
  final RecapStateStore _store;
  final int Function() _now;

  /// Whether the document is sealed, opened and packed on an isolate of its own (a test in fake time cannot wait for one).
  final bool offload;

  /// Minimum text size (bytes) before spinning up an isolate for packing/unpacking stored statistics.
  final int offloadBytes;

  /// The time that must have passed since the last run before the app, on its way to the background, starts another.
  final Duration pushGap;

  /// The same, for the app coming back to the front.
  final Duration openGap;

  /// The same, for the page of the Recap being opened.
  final Duration pageGap;

  /// How often a run starts over because another device wrote at the same time.
  static const _tries = 3;

  /// The time after which this device writes its part again though nothing changed: the server lets a document go 180 days after
  /// the last write (a lifecycle rule on the bucket), and a person who has not listened for a while must not lose it.
  static const _beat = Duration(days: 30);

  var _device = '';
  var _known = RecapDoc();

  /// The name on the server of the document the numbers in [_known] were last put together with: a clearing is only
  /// passed on between the devices of one document.
  String? _epochDoc;
  var _syncedAt = 0;
  var _loaded = false;
  Future<void>? _loading;
  Future<bool>? _running;
  String? _watching;

  /// Resolves when the run that is going, if any, is over.
  @visibleForTesting
  Future<void> get idle async {
    await _running;
  }

  // ------------------------------------------------------------------ start

  Future<void> load() => _loading ??= _loadOnce().whenComplete(() => _loading = null);

  Future<void> _loadOnce() async {
    try {
      final text = await _store.read();
      if (text != null) {
        final decoded = offload && !kIsWeb && text.length >= offloadBytes
            ? await compute(_decodeRecapState, text)
            : _decodeRecapState(text);
        _device = decoded.device;
        _epochDoc = decoded.epochDoc;
        _syncedAt = decoded.syncedAt;
        _known = decoded.known;
      }
    } on Object catch (e) {
      // What cannot be read is as if it were not there: the next run makes it again from the server
      AppLog.w('recap', 'the sync state could not be read: ${AppLog.describe(e)}');
      _known = RecapDoc();
      _epochDoc = null;
    }
    if (_device.isEmpty) _device = _newId();
    _loaded = true;
    notifyListeners();
    appMoved(resumed: true);
  }

  /// Syncs once the library does, when the key is a new one (the person signed in, joined another library, or started one): the
  /// statistics come right after, without waiting for the page to be opened.
  void attach(SyncController sync) {
    sync.addListener(() {
      final code = sync.key?.code;
      if (code == null || code == _watching) return;
      _watching = code;
      unawaited(_afterLibrary(sync));
    });
  }

  Future<void> _afterLibrary(SyncController sync) async {
    try {
      if (!_loaded) await load();
      final key = _key();
      if (key == null) return;
      // The same library as the last run: nothing is new, and the usual gaps decide
      if ((await key.deriveRecap()).docId == _epochDoc) return;
      // The statistics wait for the library: the first sync of a library is what the person is waiting for
      for (var i = 0; i < 240 && sync.phase == SyncPhase.syncing; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      await this.sync('start');
    } on Object catch (e) {
      AppLog.w('recap', 'could not start syncing: ${AppLog.describe(e)}');
    }
  }

  // ------------------------------------------------------------------ what the page reads

  /// Every statistic there is: this device's own and, when other devices sent theirs, those added up with it.
  Future<RecapRows> rows() async {
    final own = await _ownRows();
    // Nothing of any other device: what this device counted is all there is, as it was before there was a sync
    if (_known.parts.keys.every((id) => id == _device)) return own;
    final view = _known.copy();
    final part = RecapPart.fromRows(own, epoch: view.epoch, until: _now());
    if (!part.isEmpty) view.parts[_device] = part;
    return view.rows(recording: own.recording, extraTracks: own.tracks);
  }

  // ------------------------------------------------------------------ when to sync

  /// The app came to the front or is leaving it. On the way out a run is made when the last was over [pushGap] ago (what was
  /// heard since is then put up), on the way back when it was over [openGap] ago.
  void appMoved({required bool resumed}) {
    if (!_loaded || _key() == null) return;
    final since = Duration(milliseconds: _now() - _syncedAt);
    if (resumed ? since > openGap : since > pushGap) unawaited(sync(resumed ? 'open' : 'background'));
  }

  /// The page of the Recap was opened: a run is made when the last was over [pageGap] ago. True when what the page shows changed.
  Future<bool> pageOpened() async {
    if (!_loaded || _key() == null || Duration(milliseconds: _now() - _syncedAt) < pageGap) return false;
    return sync('page');
  }

  /// This device's statistics were cleared by the person: the others are told by the next run, which is made now.
  Future<void> cleared() async {
    if (!_loaded) await load();
    _known
      ..epoch += 1
      ..parts.clear()
      ..tracks.clear();
    await _save();
    AppLog.k('recap', 'cleared (this device${_key() == null ? '' : ', the others at their next sync'})');
    notifyListeners();
    if (_key() != null) unawaited(sync('clear'));
  }

  // ------------------------------------------------------------------ the run

  /// Brings this device's statistics and the server's together, both ways. [on] says why (for the log). True when what other
  /// devices sent changed, so that a page that shows it should read again. One run at a time; a call that comes during one waits for
  /// it.
  Future<bool> sync(String on) async {
    if (!_loaded) await load();
    final running = _running;
    if (running != null) return running;
    final run = _run(on).whenComplete(() => _running = null);
    _running = run;
    return run;
  }

  Future<bool> _run(String on) async {
    final key = _key();
    if (key == null) return false;
    try {
      final secrets = await key.deriveRecap();
      for (var attempt = 0; attempt < _tries; attempt++) {
        try {
          return await _once(secrets, on);
        } on SyncException catch (e) {
          if (e.failure != SyncFailure.changed || attempt == _tries - 1) rethrow;
        }
      }
    } on SyncException catch (e) {
      AppLog.w('recap', 'recap doc skipped: ${e.failure.name}');
    } on FormatException catch (e) {
      // A document that cannot be opened is not overwritten: it may be from a newer app
      AppLog.w('recap', 'recap doc skipped: unreadable (${e.message})');
    } on Object catch (e) {
      AppLog.e('recap', 'recap doc failed: ${AppLog.describe(e)}');
    }
    return false;
  }

  Future<bool> _once(SyncSecrets secrets, String on) async {
    final blob = await _transport.get(secrets.docId);
    final remote = blob == null ? null : RecapDoc.fromJson(await SyncSeal.openJson(blob.bytes, secrets, offload: offload));
    final sameDoc = _epochDoc == secrets.docId;

    // A clearing on another device of this document: this device's own statistics were cleared there, and go too
    var epoch = _known.epoch;
    var clearedElsewhere = false;
    if (remote != null) {
      clearedElsewhere = sameDoc && remote.epoch > _known.epoch;
      epoch = sameDoc ? (remote.epoch > epoch ? remote.epoch : epoch) : remote.epoch;
    }
    if (clearedElsewhere) {
      await _clearOwn();
      AppLog.k('recap', 'cleared on another device: cleared here too');
    }

    final merged = _known.copy()..epoch = epoch;
    // Another document is another library: what this device holds from before joins it as it is, whatever its clearings were
    if (!sameDoc) {
      for (final id in merged.parts.keys.toList()) {
        merged.parts[id] = merged.parts[id]!.copyWith(epoch: epoch);
      }
    }
    if (remote != null) merged.absorb(remote);
    final own = await _ownRows();
    final mine = RecapPart.fromRows(own, epoch: epoch, until: _now());
    final existing = merged.parts[_device];
    if (!mine.isEmpty || existing != null) {
      merged.parts[_device] = existing == null ? mine : RecapPart.merge(existing, mine);
    }
    for (final e in own.tracks.entries) {
      merged.tracks[e.key] = e.value;
    }
    for (final id in merged.parts.keys.toList()) {
      merged.parts[id] = merged.parts[id]!.copyWith(epoch: epoch);
    }
    merged.prune();

    var pushedBytes = 0;
    final written = remote?.parts[_device]?.until;
    final stale = written != null && _now() - written > _beat.inMilliseconds;
    if (remote == null ? !merged.isEmpty : stale || _fingerprint(merged) != _fingerprint(remote)) {
      final sealed = await SyncSeal.sealJson(merged.toJson(), secrets, offload: offload);
      await _transport.put(secrets.docId, secrets.token, sealed, ifMatch: blob?.etag);
      pushedBytes = sealed.length;
    }

    final before = _fingerprint(_known, without: _device);
    final foreign = merged.copy()..parts.remove(_device);
    foreign.prune();
    _known = foreign;
    _epochDoc = secrets.docId;
    _syncedAt = _now();
    await _save();
    final changed = clearedElsewhere || before != _fingerprint(_known, without: _device);
    if (pushedBytes > 0) {
      AppLog.k('recap', 'recap doc pushed $pushedBytes bytes, devices=${merged.parts.length}, on=$on');
    }
    if (changed) {
      AppLog.k('recap', 'recap doc pulled devices=${merged.parts.length}');
      notifyListeners();
    }
    return changed;
  }

  /// What a document says, as text, apart from when its parts were written: two documents with the same text need no new copy.
  static String _fingerprint(RecapDoc doc, {String? without}) {
    final json = doc.toJson();
    final parts = (json['parts'] as Map<String, Object?>)..remove(without);
    for (final part in parts.values) {
      (part as Map<String, Object?>).remove('until');
    }
    return jsonEncode(json);
  }

  // ------------------------------------------------------------------ the backup file

  /// The statistics of every device this one knows, for the backup file, and how many devices that is; null when there are none.
  /// The text goes into the file as it is (gzip, then base64): the native side does not read it.
  Future<({String text, int devices})?> backup() async {
    if (!_loaded) await load();
    final doc = _known.copy();
    final own = await _ownRows();
    final mine = RecapPart.fromRows(own, epoch: doc.epoch, until: _now());
    if (!mine.isEmpty) doc.parts[_device] = mine;
    for (final e in own.tracks.entries) {
      doc.tracks[e.key] = e.value;
    }
    doc.prune();
    if (doc.isEmpty) return null;
    final devices = doc.parts.values.where((p) => !p.isEmpty).length;
    AppLog.k('recap', 'recap in backup: devices=$devices');
    final packed = offload && !kIsWeb && _isHeavy(doc) ? await compute(_packDoc, doc) : _packDoc(doc);
    return (text: packed, devices: devices);
  }

  /// Puts the statistics a backup file holds with what this device has. Putting the same file in twice, or a file and then the
  /// server's copy, adds nothing twice: a device's part is taken once, the larger figure of each.
  Future<RecapRestored> restore(String text) async {
    if (!_loaded) await load();
    final doc = offload && !kIsWeb && text.length >= offloadBytes
        ? await compute(_unpackDoc, text)
        : _unpackDoc(text);
    var added = 0;
    final before = _fingerprint(_known);
    for (final e in doc.parts.entries) {
      // The part of this device is what its own store counts: a file made here earlier has nothing it does not have
      if (e.key == _device || e.value.isEmpty) continue;
      // A file is put in now: it belongs to the statistics as they stand, whichever clearings it was made between
      final part = e.value.copyWith(epoch: _known.epoch);
      final was = _known.parts[e.key];
      final next = was == null ? part : RecapPart.merge(was, part);
      if (was == null || !was.sameContent(next)) added++;
      _known.parts[e.key] = next;
    }
    for (final e in doc.tracks.entries) {
      _known.tracks.putIfAbsent(e.key, () => e.value);
    }
    _known.prune();
    await _save();
    final devices = doc.parts.values.where((p) => !p.isEmpty).length;
    AppLog.k('recap', 'recap restored from file: devices=$devices, new=$added');
    if (before != _fingerprint(_known)) notifyListeners();
    if (_key() != null) unawaited(sync('restore'));
    return RecapRestored(devices: devices, added: added);
  }

  // ------------------------------------------------------------------ what is remembered

  bool _isHeavy(RecapDoc doc) {
    if (offloadBytes == 0) return true;
    var rows = 0;
    for (final p in doc.parts.values) {
      rows += p.days.length + p.hours.length + p.rooms.length + p.backfill.length;
    }
    return rows >= 300;
  }

  Future<void> _save() async {
    try {
      final job = (_device, _epochDoc, _syncedAt, _known.copy());
      final encoded = offload && !kIsWeb && _isHeavy(_known) ? await compute(_encodeRecapState, job) : _encodeRecapState(job);
      await _store.write(encoded);
    } on Object catch (e) {
      AppLog.w('recap', 'the sync state could not be saved: ${AppLog.describe(e)}');
    }
  }

  static String _pack(Map<String, Object?> json) => base64Encode(Uint8List.fromList(GZipEncoder().encode(utf8.encode(jsonEncode(json)))));

  static Map<String, Object?> _unpack(String text) {
    try {
      return (jsonDecode(utf8.decode(GZipDecoder().decodeBytes(base64Decode(text)))) as Map).cast<String, Object?>();
    } on Object {
      throw const FormatException('Not a statistics document');
    }
  }

  /// 16 hexadecimal digits: names this device's part in the document.
  static String _newId() {
    final random = Random.secure();
    return [for (var i = 0; i < 16; i++) random.nextInt(16).toRadixString(16)].join();
  }
}

class _DecodedRecapState {
  const _DecodedRecapState({required this.device, required this.epochDoc, required this.syncedAt, required this.known});

  final String device;
  final String? epochDoc;
  final int syncedAt;
  final RecapDoc known;
}

_DecodedRecapState _decodeRecapState(String text) {
  final json = (jsonDecode(text) as Map).cast<String, Object?>();
  final known = json['known'] as String?;
  return _DecodedRecapState(
    device: json['device'] as String? ?? '',
    epochDoc: json['doc'] as String?,
    syncedAt: (json['at'] as num?)?.toInt() ?? 0,
    known: known == null ? RecapDoc() : RecapDoc.fromJson(RecapSync._unpack(known)),
  );
}

String _encodeRecapState((String, String?, int, RecapDoc) job) {
  final (device, epochDoc, syncedAt, known) = job;
  return jsonEncode({'device': device, 'doc': epochDoc, 'at': syncedAt, 'known': RecapSync._pack(known.toJson())});
}

String _packDoc(RecapDoc doc) => RecapSync._pack(doc.toJson());

RecapDoc _unpackDoc(String text) => RecapDoc.fromJson(RecapSync._unpack(text));
