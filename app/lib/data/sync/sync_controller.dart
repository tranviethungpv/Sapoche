import 'dart:async';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';

import '../app_log.dart';
import 'sync_apply.dart';
import 'sync_client.dart';
import 'sync_crypto.dart';
import 'sync_doc.dart';
import 'sync_local.dart';
import 'sync_merge.dart';

/// Where the sync key is kept: the keychain on an iPhone, the app's own preferences elsewhere.
abstract interface class SyncKeyStore {
  Future<String?> read();
  Future<void> write(String? code);
}

/// Where the engine keeps what it must remember between runs (one text).
abstract interface class SyncStateStore {
  Future<String?> read();
  Future<void> write(String text);
}

/// Optional lightweight sidecar for [SyncStateStore] so a no-op sync can persist [SyncController.lastSync] without
/// re-encoding and rewriting the whole base document.
abstract interface class SyncLastSyncStore implements SyncStateStore {
  Future<int?> readLastSync();
  Future<void> writeLastSync(int at);
}

enum SyncPhase { off, idle, syncing, failed, refused }

/// A copy of the library of this phone taken before something that could change a lot of it.
class SyncSafety {
  const SyncSafety({required this.at, required this.kind, required this.data});

  /// `first` (before the first merge) or `restore` (before an older version was put back).
  final String kind;
  final int at;

  /// gzip of the JSON of a [SyncDoc], in base64.
  final String data;
}

/// Keeps the library of this phone and the sealed copy on the server alike: reads the one, merges with the other (see
/// [mergeDocs]) and puts what came out in both. Nothing else decides what a sync does; this only runs it, one at a time.
class SyncController extends ChangeNotifier {
  SyncController({
    required this._library,
    required this._transport,
    required this._keys,
    required this._state,
    required String Function() deviceLabel,
    int Function()? nowMs,
    this.settle = const Duration(seconds: 5),
    this.offload = true,
    this.offloadBytes = 32 * 1024,
  }) : _label = deviceLabel,
       _now = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch);

  final SyncLibrary _library;
  final SyncTransport _transport;
  final SyncKeyStore _keys;
  final SyncStateStore _state;
  final String Function() _label;
  final int Function() _now;

  /// How long after a change of the library a sync waits, so that a run of changes makes one.
  final Duration settle;

  /// Whether the library is sealed, merged and encoded on an isolate of its own; a test that runs in fake time cannot wait for one.
  final bool offload;

  /// Minimum JSON size (bytes) before spinning up an isolate: tiny libraries finish in under a millisecond inline.
  final int offloadBytes;

  /// A device that has not been heard of for this long is no longer listed.
  static const _deviceStale = Duration(days: 120);

  /// The time after which a device is told to the others again though nothing else changed.
  static const _beat = Duration(hours: 12);

  /// How often a run starts over because another phone wrote at the same time.
  static const _tries = 3;

  SyncKey? _key;
  SyncSecrets? _secrets;
  SyncDoc? _base;
  String? _etag;
  var _map = UidMap();
  var _deviceId = '';
  var _lastSync = 0;
  var _deviceCount = 0;
  var _pendingClear = 0;
  var _saved = false;
  var _cardDismissed = false;
  var _safety = <SyncSafety>[];
  var _phase = SyncPhase.off;
  SyncFailure? _failure;
  SyncRefused? _refused;
  Timer? _timer;
  Future<void>? _running;
  Future<void>? _loading;
  var _again = false;
  var _quietUntil = 0;
  var _loaded = false;

  // ------------------------------------------------------------------ what the screen shows

  bool get enabled => _key != null;
  SyncPhase get phase => _phase;

  /// Why the last run failed (while [phase] is `failed`).
  SyncFailure? get failure => _failure;

  /// The change that waits for the person's word (while [phase] is `refused`).
  SyncRefused? get refused => _refused;

  /// When the last run ended well, or null.
  DateTime? get lastSync => _lastSync == 0 ? null : DateTime.fromMillisecondsSinceEpoch(_lastSync);

  /// How many phones the library has been synced from lately, this one included.
  int get deviceCount => _deviceCount;

  /// The key, to be written down or shown to another phone.
  SyncKey? get key => _key;

  /// The person said they have kept the recovery code.
  bool get recoverySaved => _saved;

  /// The card in the library that offers sync is to be shown: sync is off and the person has not sent it away.
  bool get offerCard => _loaded && _key == null && !_cardDismissed;

  /// The person does not want the card in the library again.
  Future<void> dismissCard() async {
    _cardDismissed = true;
    await _save();
    notifyListeners();
  }

  /// What was kept before the first merge, which can be undone.
  SyncSafety? get firstCopy => _safety.where((s) => s.kind == 'first').firstOrNull;

  // ------------------------------------------------------------------ start and stop

  /// Reads the key and what was remembered; syncs when there is a key.
  Future<void> load() => _loading ??= _loadOnce().whenComplete(() => _loading = null);

  Future<void> _loadOnce() async {
    try {
      final code = await _keys.read();
      _key = code == null ? null : SyncKey.parse(code);
      _secrets = await _key?.derive();
      final text = await _state.read();
      if (text != null) {
        final decoded = offload && !kIsWeb && text.length >= offloadBytes
            ? await compute(_decodeSyncState, text)
            : _decodeSyncState(text);
        _applyDecodedState(decoded);
      }
      if (_state case final SyncLastSyncStore sidecar) {
        final savedAt = await sidecar.readLastSync() ?? 0;
        if (_key != null && savedAt > _lastSync) _lastSync = savedAt;
      }
    } on Object catch (e) {
      AppLog.w('cloud', 'the sync state could not be read: ${AppLog.describe(e)}');
      // What cannot be read is as if it were not there: the next sync makes it again from the server
    }
    if (_deviceId.isEmpty) _deviceId = UidMap.newUid();
    _loaded = true;
    _phase = _key == null ? SyncPhase.off : SyncPhase.idle;
    notifyListeners();
    if (_key != null) unawaited(syncNow());
  }

  /// Starts a library of its own from this phone, under a new key; the key is then to be written down ([key]).
  Future<SyncFailure?> enable() => _begin(SyncKey.generate(), mustExist: false);

  /// Joins the library of [key] (from another phone or a recovery code) and merges this phone's into it: nothing is removed.
  Future<SyncFailure?> join(SyncKey key) => _begin(key, mustExist: true);

  /// Starts syncing under [key] whether or not a library is there yet (the account's key may name one that was deleted).
  Future<SyncFailure?> start(SyncKey key) => _begin(key, mustExist: false);

  Future<SyncFailure?> _begin(SyncKey key, {required bool mustExist}) async {
    await _ready();
    final secrets = await key.derive();
    if (mustExist) {
      try {
        if (await _transport.get(secrets.docId) == null) {
          AppLog.w('cloud', 'no library on the server under the key to join');
          return SyncFailure.missing;
        }
      } on SyncException catch (e) {
        AppLog.w('cloud', 'joining a library failed: ${e.failure.name}');
        return e.failure;
      }
    }
    AppLog.k('cloud', mustExist ? 'sync joins a library' : 'sync starts under a key');
    _key = key;
    _secrets = secrets;
    _base = null;
    _etag = null;
    _map = UidMap();
    _lastSync = 0;
    _saved = mustExist;
    _phase = SyncPhase.idle;
    await _keys.write(key.code);
    await _save();
    notifyListeners();
    await syncNow();
    return _phase == SyncPhase.failed ? _failure : null;
  }

  /// Stops syncing. The library stays on this phone; with [deleteRemote] the sealed copy goes from the server too, for every
  /// phone (they are told at their next sync that there is none, and put theirs up again).
  Future<void> disable({bool deleteRemote = false}) async {
    final secrets = _secrets;
    _timer?.cancel();
    if (deleteRemote && secrets != null) {
      try {
        await _transport.delete(secrets.docId, secrets.token);
      } on SyncException catch (e) {
        AppLog.w('cloud', 'deleting the library from the server failed: ${e.failure.name}');
        _failure = e.failure;
        _phase = SyncPhase.failed;
        notifyListeners();
        return;
      }
      await _dropRecap(_key!, retire: false);
    }
    if (_key != null) AppLog.k('cloud', 'sync turned off${deleteRemote ? ', the library was deleted from the server' : ''}');
    _key = null;
    _secrets = null;
    _base = null;
    _etag = null;
    _map = UidMap();
    _safety = [];
    _lastSync = 0;
    _deviceCount = 0;
    _pendingClear = 0;
    _phase = SyncPhase.off;
    await _keys.write(null);
    await _save();
    notifyListeners();
  }

  /// Whether the library under this phone's key was replaced by another under a new key: the person signed out of every device,
  /// and this phone was one of them.
  Future<bool> keyRetired() async {
    final secrets = _secrets;
    if (secrets == null) return false;
    try {
      await _transport.get(secrets.docId);
      return false;
    } on SyncException catch (e) {
      return e.failure == SyncFailure.retired;
    }
  }

  /// Puts the library of this phone up under a new key, after one last sync under the old one. The old copy is not touched: the
  /// caller gives it up ([retire]) once the account holds the new key, or goes back ([undoRekey]) when that failed. Null, with
  /// nothing changed, when the new library could not be put up.
  Future<(SyncKey, SyncKey)?> rekey() async {
    await _ready();
    final old = _key;
    if (old == null) return null;
    await syncNow();
    final saved = _saved;
    final fresh = SyncKey.generate();
    if (await _begin(fresh, mustExist: false) != null) {
      await _begin(old, mustExist: false);
      _saved = saved;
      await _save();
      notifyListeners();
      return null;
    }
    return (old, fresh);
  }

  /// Gives the library under [old] up for good: it is taken off the server and its address closed, so that no phone that still has
  /// the old key can bring it back. Best effort: a server that holds the key does it itself when the account's key is replaced.
  Future<void> retire(SyncKey old) async {
    final secrets = await old.derive();
    try {
      await _transport.delete(secrets.docId, secrets.token, retire: true);
    } on SyncException catch (e) {
      AppLog.w('cloud', 'giving up the old library failed: ${e.failure.name}');
    }
    await _dropRecap(old, retire: true);
  }

  /// Takes the document of the listening statistics that lives beside a library off the server too (see `recap_sync.dart`). Best
  /// effort: it holds nothing but what the person's own phones put there, sealed, and the next delete or a new key closes it.
  Future<void> _dropRecap(SyncKey key, {required bool retire}) async {
    try {
      final secrets = await key.deriveRecap();
      await _transport.delete(secrets.docId, secrets.token, retire: retire);
    } on SyncException catch (e) {
      AppLog.w('cloud', 'deleting the statistics from the server failed: ${e.failure.name}');
    }
  }

  /// Goes back to the old key after [rekey], the account having refused the new one: the new library is taken off the server.
  Future<void> undoRekey(SyncKey old, SyncKey fresh) async {
    final saved = _saved;
    final secrets = await fresh.derive();
    try {
      await _transport.delete(secrets.docId, secrets.token);
    } on SyncException catch (e) {
      AppLog.w('cloud', 'taking the new library off the server failed: ${e.failure.name}');
    }
    await _dropRecap(fresh, retire: false);
    await _begin(old, mustExist: false);
    _saved = saved;
    await _save();
    notifyListeners();
  }

  /// The person says the recovery code is kept somewhere safe.
  Future<void> markSaved() async {
    _saved = true;
    await _save();
    notifyListeners();
  }

  /// The recovery code is no longer safe to forget: the server stops holding the key, so the code is the only way back.
  Future<void> markUnsaved() async {
    _saved = false;
    await _save();
    notifyListeners();
  }

  // ------------------------------------------------------------------ when to sync

  /// The library of this phone changed (a like, a playlist): sync a few seconds later. Changes the sync itself made do not count.
  void libraryChanged() {
    if (_key == null || _now() < _quietUntil) return;
    _timer?.cancel();
    _timer = Timer(settle, () => unawaited(syncNow()));
  }

  /// The person cleared the history: the others are told, since a listen that is gone from here is otherwise only a trimmed one.
  void historyCleared() {
    if (_key == null) return;
    _pendingClear = _now();
    unawaited(_save());
  }

  /// The app came back to the front or is leaving it: sync now.
  void appMoved() {
    if (_key != null) unawaited(syncNow());
  }

  /// Runs a sync, or lets the one that runs go once more when it was asked during it. With [force] a change that takes away a
  /// lot goes through (the person said so).
  Future<void> syncNow({bool force = false}) async {
    if (_key == null) return;
    _timer?.cancel();
    if (_running != null) {
      if (!force) _again = true;
      await _running;
      if (!force) return;
    }
    _running = _run(force).whenComplete(() => _running = null);
    await _running;
    while (_again && _key != null) {
      _again = false;
      _running = _run(false).whenComplete(() => _running = null);
      await _running;
    }
  }

  Future<void> _ready() async {
    if (!_loaded) await load();
    await _running;
  }

  Future<void> _run(bool force) async {
    _phase = SyncPhase.syncing;
    _failure = null;
    _refused = null;
    notifyListeners();
    try {
      for (var attempt = 0; attempt < _tries; attempt++) {
        try {
          await _once(force);
          _phase = SyncPhase.idle;
          break;
        } on SyncException catch (e) {
          if (e.failure != SyncFailure.changed || attempt == _tries - 1) rethrow;
        }
      }
    } on SyncRefused catch (e) {
      _refused = e;
      _phase = SyncPhase.refused;
      AppLog.w('cloud', 'refused: $e');
    } on SyncException catch (e) {
      _failure = e.failure;
      _phase = SyncPhase.failed;
      AppLog.w('cloud', 'failed: ${e.failure.name}');
    } on FormatException catch (e) {
      _failure = SyncFailure.server;
      _phase = SyncPhase.failed;
      AppLog.w('cloud', 'failed: unreadable library: ${e.message}');
    } on Object catch (e) {
      _failure = SyncFailure.server;
      _phase = SyncPhase.failed;
      AppLog.e('cloud', 'failed: ${AppLog.describe(e)}');
    }
    notifyListeners();
  }

  Future<void> _once(bool force) async {
    final secrets = _secrets!;
    final snapJson = await _library.snapshot();
    final blob = await _transport.get(secrets.docId);
    final remote = blob == null ? null : await SyncSeal.open(blob.bytes, secrets, offload: offload);
    // A library the server no longer has was deleted from another phone: this one puts its own up again, losing nothing
    final base = remote == null ? null : _base;
    final now = _now();
    final prevMapPlaylists = Map<String, int>.of(_map.playlists);
    final prevMapFolders = Map<String, int>.of(_map.folders);
    final useIsolate = offload && !kIsWeb && snapJson.length >= offloadBytes;
    final workWatch = Stopwatch()..start();
    final input = _SyncPlanInput(
      snapJson: snapJson,
      remote: remote,
      base: base,
      mapPlaylists: prevMapPlaylists,
      mapFolders: prevMapFolders,
      canDownload: _library.canDownload,
      force: force,
      now: now,
      pendingClear: _pendingClear,
      deviceId: _deviceId,
      deviceLabel: _label(),
      etag: blob?.etag,
      beatMs: _beat.inMilliseconds,
      deviceStaleMs: _deviceStale.inMilliseconds,
    );
    final plan = useIsolate ? await compute(_planSync, input) : _planSync(input);
    workWatch.stop();
    final workMs = workWatch.elapsedMilliseconds;
    final workNote = 'sync work took ${workMs}ms (${useIsolate ? 'on an isolate' : 'here'})';
    if (workMs > 100) {
      AppLog.i('cloud', workNote);
    } else {
      AppLog.d('cloud', workNote);
    }

    _map = UidMap(playlists: plan.mapPlaylists, folders: plan.mapFolders);
    if (plan.refusedFromHere != null) throw plan.refusedFromHere!;
    if (plan.firstCopyData != null) {
      _safety = [
        SyncSafety(at: now, kind: 'first', data: plan.firstCopyData!),
        ..._safety.where((s) => s.kind != 'first'),
      ];
      await _save();
    }

    final merged = plan.merged;
    _summarise(base == null ? (remote == null ? 'first, no library on the server' : 'first, joined the library there') : 'regular', plan.local, remote, merged, force);
    final etag = await _publish(secrets, merged, blob?.etag, needPublish: plan.needPublish);

    if (plan.refusedFromServer != null) throw plan.refusedFromServer!;
    final othersCleared = base != null && _pendingClear == 0 && merged.historyClearedAt > base.historyClearedAt;
    if (othersCleared) AppLog.k('cloud', 'the history was cleared on another device: cleared here too');
    _quietUntil = _now() + 4000;
    final unasked = await applyMerged(
      library: _library,
      local: plan.localLib,
      merged: merged,
      map: _map,
      base: base,
      clearHistory: othersCleared,
      saveMap: _save,
    );
    _quietUntil = _now() + 4000;
    final mapChanged = !mapEquals(prevMapPlaylists, _map.playlists) || !mapEquals(prevMapFolders, _map.folders);
    await _remember(merged, etag, unasked: unasked, mapChanged: mapChanged);
  }

  /// One line for a run: what this phone had, what the server had and what came of the two, as counts. A run that changes nothing
  /// is detail (it comes every few minutes); a first run, a forced one and any run that moved something is a milestone.
  void _summarise(String kind, SyncDoc local, SyncDoc? remote, SyncDoc merged, bool force) {
    String counts(SyncDoc? d) => d == null
        ? 'none'
        : '${d.likes.length} liked, ${d.playlists.length} playlists, ${d.history.length} listens, ${d.skips.length} skips, ${d.blocked.length} blocked';
    final line = 'sync ($kind${force ? ', forced' : ''}): this phone ${counts(local)}; server ${counts(remote)}; result ${counts(merged)}';
    final moved = remote == null ||
        counts(local) != counts(merged) ||
        counts(remote) != counts(merged) ||
        kind.startsWith('first') ||
        force;
    if (moved) {
      AppLog.k('cloud', line);
    } else {
      AppLog.d('cloud', line);
    }
  }

  /// Puts [merged] on the server unless it says what the server already has; gives the tag of what is there after.
  Future<String> _publish(SyncSecrets secrets, SyncDoc merged, String? etag, {required bool needPublish}) async {
    if (!needPublish && etag != null) return etag;
    final sealed = await SyncSeal.seal(merged, secrets, offload: offload);
    AppLog.i(
      'cloud',
      'put ${sealed.length} bytes: likes ${merged.likes.length}, playlists ${merged.playlists.length}, '
          'downloads ${merged.downloads.length}, devices ${merged.devices.length}',
    );
    return _transport.put(secrets.docId, secrets.token, sealed, ifMatch: etag);
  }

  /// [unasked] are the downloads this phone could not ask for yet: they stay out of the copy, so the next run asks again.
  Future<void> _remember(SyncDoc merged, String etag, {Set<String> unasked = const {}, bool mapChanged = false}) async {
    final prevBase = _base;
    final nextBase = SyncDoc(
      likes: merged.likes,
      folders: merged.folders,
      playlists: merged.playlists,
      history: merged.history,
      historyClearedAt: merged.historyClearedAt,
      blocked: merged.blocked,
      marks: merged.marks,
      downloads: {for (final e in merged.downloads.entries) if (!unasked.contains(e.key)) e.key: e.value},
    );
    final unchanged = prevBase != null &&
        !mapChanged &&
        _etag == etag &&
        _deviceCount == merged.devices.length &&
        _pendingClear == 0 &&
        _lastSync > 0 &&
        SyncDoc.sameContent(prevBase, nextBase);
    _base = nextBase;
    _etag = etag;
    _lastSync = _now();
    _deviceCount = merged.devices.length;
    _pendingClear = 0;
    if (!unchanged) {
      await _save();
    } else if (_state case final SyncLastSyncStore sidecar) {
      await sidecar.writeLastSync(_lastSync);
    }
  }

  // ------------------------------------------------------------------ the safety net

  /// The older libraries the server kept.
  Future<List<SyncVersion>> versions() async {
    final secrets = _secrets;
    return secrets == null ? const [] : _transport.versions(secrets.docId);
  }

  /// Puts the library the server kept at [version] in place of this one, on the server and on this phone; the other phones
  /// take it at their next sync like any change. A copy of this phone's library is kept first.
  Future<SyncFailure?> restoreVersion(SyncVersion version) async {
    await _ready();
    final secrets = _secrets;
    if (secrets == null) return null;
    _phase = SyncPhase.syncing;
    notifyListeners();
    try {
      final bytes = await _transport.version(secrets.docId, version.at);
      if (bytes == null) throw const SyncException(SyncFailure.missing);
      final old = await SyncSeal.open(bytes, secrets, offload: offload);
      final localLib = LocalLibrary.fromJson(await _library.snapshot());
      await _keepCopy('restore', _map.toDoc(localLib));
      final current = await _transport.get(secrets.docId);
      old.devices[_deviceId] = SyncDevice(label: _label(), seenAt: _now());
      final etag = await _transport.put(secrets.docId, secrets.token, await SyncSeal.seal(old, secrets, offload: offload), ifMatch: current?.etag);
      _quietUntil = _now() + 4000;
      final unasked = await applyMerged(library: _library, local: localLib, merged: old, map: _map, clearHistory: true, saveMap: _save);
      await _remember(old, etag, unasked: unasked);
      _phase = SyncPhase.idle;
      AppLog.k('cloud', 'an older library was put back');
      notifyListeners();
      return null;
    } on SyncException catch (e) {
      AppLog.w('cloud', 'putting an older library back failed: ${e.failure.name}');
      _failure = e.failure;
      _phase = SyncPhase.failed;
      notifyListeners();
      return e.failure;
    }
  }

  /// Takes the library of this phone back to what it was before the first merge, and stops syncing (the server keeps its copy).
  Future<void> undoFirst() async {
    final copy = firstCopy;
    if (copy == null) return;
    final doc = SyncDoc.fromJson((jsonDecode(utf8.decode(GZipDecoder().decodeBytes(base64Decode(copy.data)))) as Map).cast<String, Object?>());
    final localLib = LocalLibrary.fromJson(await _library.snapshot());
    _quietUntil = _now() + 4000;
    await applyMerged(library: _library, local: localLib, merged: doc, map: _map, clearHistory: true, saveMap: _save);
    AppLog.k('cloud', 'the first merge was undone');
    await disable();
  }

  Future<void> _keepCopy(String kind, SyncDoc local) async {
    final heavy = local.songs.length + local.history.length >= 150 || offloadBytes == 0;
    final data = offload && !kIsWeb && heavy ? await compute(_packSafetyCopy, local) : _packSafetyCopy(local);
    _safety = [
      SyncSafety(at: _now(), kind: kind, data: data),
      ..._safety.where((s) => s.kind != kind),
    ];
    await _save();
  }

  // ------------------------------------------------------------------ what is remembered

  void _applyDecodedState(_DecodedSyncState decoded) {
    _base = decoded.base;
    _etag = decoded.etag;
    _map = decoded.map;
    _deviceId = decoded.deviceId;
    _lastSync = decoded.lastSync;
    _deviceCount = decoded.deviceCount;
    _pendingClear = decoded.pendingClear;
    _saved = decoded.saved;
    _cardDismissed = decoded.cardDismissed;
    _safety = decoded.safety;
  }

  Future<void> _save() async {
    final state = _DecodedSyncState(
      base: _base,
      etag: _etag,
      map: UidMap(playlists: Map<String, int>.of(_map.playlists), folders: Map<String, int>.of(_map.folders)),
      deviceId: _deviceId,
      lastSync: _lastSync,
      deviceCount: _deviceCount,
      pendingClear: _pendingClear,
      saved: _saved,
      cardDismissed: _cardDismissed,
      safety: List<SyncSafety>.of(_safety),
    );
    final heavy = _base != null && (_base!.likes.length + _base!.history.length + _base!.playlists.length >= 150 || offloadBytes == 0);
    final encoded = offload && !kIsWeb && heavy ? await compute(_encodeSyncState, state) : _encodeSyncState(state);
    await _state.write(encoded);
    if (_state case final SyncLastSyncStore sidecar) {
      await sidecar.writeLastSync(_lastSync);
    }
  }

  @override
  void notifyListeners() {
    // A sync that was under way when this was let go still comes to its end
    if (!_disposed) super.notifyListeners();
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}

class _DecodedSyncState {
  const _DecodedSyncState({
    required this.base,
    required this.etag,
    required this.map,
    required this.deviceId,
    required this.lastSync,
    required this.deviceCount,
    required this.pendingClear,
    required this.saved,
    required this.cardDismissed,
    required this.safety,
  });

  final SyncDoc? base;
  final String? etag;
  final UidMap map;
  final String deviceId;
  final int lastSync;
  final int deviceCount;
  final int pendingClear;
  final bool saved;
  final bool cardDismissed;
  final List<SyncSafety> safety;
}

_DecodedSyncState _decodeSyncState(String text) {
  final json = jsonDecode(text) as Map<String, Object?>;
  final base = json['base'];
  return _DecodedSyncState(
    base: base == null ? null : SyncDoc.fromJson((base as Map).cast<String, Object?>()),
    etag: json['etag'] as String?,
    map: UidMap.fromJson((json['map'] as Map?)?.cast<String, Object?>() ?? const {}),
    deviceId: json['device'] as String? ?? '',
    lastSync: (json['lastSync'] as num?)?.toInt() ?? 0,
    deviceCount: (json['devices'] as num?)?.toInt() ?? 0,
    pendingClear: (json['pendingClear'] as num?)?.toInt() ?? 0,
    saved: json['saved'] == true,
    cardDismissed: json['cardDismissed'] == true,
    safety: [
      for (final s in json['safety'] as List? ?? const [])
        SyncSafety(kind: (s as Map)['kind'] as String, at: (s['at'] as num).toInt(), data: s['data'] as String),
    ],
  );
}

String _encodeSyncState(_DecodedSyncState s) => jsonEncode({
  'base': s.base?.toJson(),
  'etag': s.etag,
  'map': s.map.toJson(),
  'device': s.deviceId,
  'lastSync': s.lastSync,
  'devices': s.deviceCount,
  'pendingClear': s.pendingClear,
  'saved': s.saved,
  'cardDismissed': s.cardDismissed,
  'safety': [
    for (final item in s.safety) {'kind': item.kind, 'at': item.at, 'data': item.data},
  ],
});

String _packSafetyCopy(SyncDoc local) {
  final packed = GZipEncoder().encode(utf8.encode(jsonEncode(local.toJson())));
  return base64Encode(Uint8List.fromList(packed));
}

class _SyncPlanInput {
  const _SyncPlanInput({
    required this.snapJson,
    required this.remote,
    required this.base,
    required this.mapPlaylists,
    required this.mapFolders,
    required this.canDownload,
    required this.force,
    required this.now,
    required this.pendingClear,
    required this.deviceId,
    required this.deviceLabel,
    required this.etag,
    required this.beatMs,
    required this.deviceStaleMs,
  });

  final String snapJson;
  final SyncDoc? remote;
  final SyncDoc? base;
  final Map<String, int> mapPlaylists;
  final Map<String, int> mapFolders;
  final bool canDownload;
  final bool force;
  final int now;
  final int pendingClear;
  final String deviceId;
  final String deviceLabel;
  final String? etag;
  final int beatMs;
  final int deviceStaleMs;
}

class _SyncPlanOutput {
  const _SyncPlanOutput({
    required this.localLib,
    required this.local,
    required this.merged,
    required this.mapPlaylists,
    required this.mapFolders,
    required this.needPublish,
    this.firstCopyData,
    this.refusedFromHere,
    this.refusedFromServer,
  });

  final LocalLibrary localLib;
  final SyncDoc local;
  final SyncDoc merged;
  final Map<String, int> mapPlaylists;
  final Map<String, int> mapFolders;
  final bool needPublish;
  final String? firstCopyData;
  final SyncRefused? refusedFromHere;
  final SyncRefused? refusedFromServer;
}

/// Pure-compute core of a library sync: runs in an isolate above [SyncController.offloadBytes] on native platforms so the UI
/// thread never blocks on JSON parsing, three-way merging, structural diffing or gzipping a large library.
_SyncPlanOutput _planSync(_SyncPlanInput input) {
  final localLib = LocalLibrary.fromJson(input.snapJson);
  final map = UidMap(playlists: Map<String, int>.of(input.mapPlaylists), folders: Map<String, int>.of(input.mapFolders));
  final base = input.base;
  final remote = input.remote;
  if (base == null && remote != null) _adoptByNameStatic(map, localLib, remote);
  final local = map.toDoc(localLib);
  if (!input.canDownload) _leaveOfflineStatic(local, base ?? remote);

  if (base != null && !input.force) {
    final loss = SyncLoss.between(base, local);
    if (loss.tooMuch(base)) {
      return _SyncPlanOutput(
        localLib: localLib,
        local: local,
        merged: SyncDoc(),
        mapPlaylists: map.playlists,
        mapFolders: map.folders,
        needPublish: false,
        refusedFromHere: SyncRefused(loss, fromHere: true),
      );
    }
  }

  final firstCopyData = base == null && !local.isEmpty ? _packSafetyCopy(local) : null;
  final merged = mergeDocs(base: base, local: local, remote: remote ?? SyncDoc(), now: input.now, localClearedAt: input.pendingClear);

  final mine = remote?.devices[input.deviceId];
  final stale = mine == null || input.now - mine.seenAt > input.beatMs;
  final needPublish = remote == null || input.etag == null || stale || !SyncDoc.sameContent(merged, remote);
  if (needPublish) {
    merged.devices[input.deviceId] = SyncDevice(label: input.deviceLabel, seenAt: input.now);
    merged.devices.removeWhere((_, d) => input.now - d.seenAt > input.deviceStaleMs);
  }

  SyncRefused? refusedFromServer;
  if (base != null && !input.force) {
    final loss = SyncLoss.between(local, merged);
    if (loss.tooMuch(local)) refusedFromServer = SyncRefused(loss, fromHere: false);
  }

  return _SyncPlanOutput(
    localLib: localLib,
    local: local,
    merged: merged,
    mapPlaylists: map.playlists,
    mapFolders: map.folders,
    needPublish: needPublish,
    firstCopyData: firstCopyData,
    refusedFromServer: refusedFromServer,
  );
}

void _leaveOfflineStatic(SyncDoc local, SyncDoc? known) {
  for (final e in local.playlists.entries.toList()) {
    local.playlists[e.key] = e.value.copyWith(offline: known?.playlists[e.key]?.offline ?? false);
  }
  for (final e in local.folders.entries.toList()) {
    local.folders[e.key] = SyncFolder(
      name: e.value.name,
      createdAt: e.value.createdAt,
      updatedAt: e.value.updatedAt,
      offline: known?.folders[e.key]?.offline ?? false,
    );
  }
}

void _adoptByNameStatic(UidMap map, LocalLibrary local, SyncDoc remote) {
  void adopt(Map<String, int> m, Iterable<(int, String)> mine, Map<String, String> remoteNames) {
    final bound = m.values.toSet();
    for (final (id, name) in mine) {
      if (bound.contains(id)) continue;
      final uid = remoteNames.entries.where((e) => e.value == name && !m.containsKey(e.key)).map((e) => e.key).firstOrNull;
      if (uid != null) m[uid] = id;
    }
  }

  adopt(map.playlists, [for (final p in local.playlists) (p.id, p.name)], {for (final e in remote.playlists.entries) e.key: e.value.name});
  adopt(map.folders, [for (final f in local.folders) (f.id, f.name)], {for (final e in remote.folders.entries) e.key: e.value.name});
}
