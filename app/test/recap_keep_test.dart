import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/account/account_client.dart';
import 'package:sapoche/data/account/account_controller.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/library_controller.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/recap/recap_rows.dart';
import 'package:sapoche/data/sync/recap_sync.dart';
import 'package:sapoche/data/sync/sync_crypto.dart';
import 'package:sapoche/strings.dart';

import 'account/account_test.dart' show FakeAccounts, FakeGoogle, MemoryAccountStore;
import 'fake_backend.dart';
import 'pump_app.dart';
import 'sync/sync_harness.dart';

final _year = DateTime.now().year;

String _day(int n) => '$_year-01-${(n % 28 + 1).toString().padLeft(2, '0')}';

/// 40 songs of 8 artists in this year: past the bar of the Recap.
RecapRows _rows({int devices = 1}) {
  final tracks = [for (var i = 0; i < 40; i++) Track(videoId: 'v${i.toString().padLeft(10, '0')}', title: 'Tune $i', artist: 'Artist ${i % 8}', durMs: 200000, year: '${1995 + i}')];
  return RecapRows(
    days: [for (var i = 0; i < 40; i++) RecapDay(day: _day(i), videoId: tracks[i].videoId, plays: 1 + i % 5, ms: (200 + i * 10) * 1000, roomMs: 0, firstAt: 1000 + i)],
    hours: [for (var h = 0; h < 24; h++) RecapHour(day: _day(h), hour: h, ms: 5 * 60000)],
    tracks: {for (final t in tracks) t.videoId: t},
    exactSince: 1,
    devices: devices,
  );
}

void main() {
  late Phone phone;
  late AccountController account;
  late FakeAccounts accounts;

  Future<FakeBackend> open(WidgetTester tester, {RecapRows? rows, bool withAccount = true, Map<String, Object> prefs = const {}, RecapSync? recapSync}) async {
    phone = Phone('A', FakeServer(), Clock());
    accounts = FakeAccounts();
    account = AccountController(
      client: AccountClient(server: () => 'https://server.example', headers: () async => const {}, client: accounts.client),
      store: MemoryAccountStore(),
      google: FakeGoogle()..next = 'ann',
      sync: phone.sync,
    );
    final (backend, _) = await pumpApp(
      tester,
      listen: false,
      prefs: prefs,
      account: withAccount ? account : null,
      sync: withAccount ? phone.sync : null,
      recapSync: recapSync,
      prepare: (b) => b.recap = rows ?? _rows(),
    );
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(411, 1200);
    addTearDown(tester.view.resetPhysicalSize);
    backend.emit(const StateEvent(RoomSnapshot()));
    backend.emit(const LibraryEvent());
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.tabLibrary).last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('recap-row')));
    await tester.pumpAndSettle();
    return backend;
  }

  group('the line that asks to sign in to keep the Recap', () {
    testWidgets('a person who neither signed in nor syncs is told, in both languages', (tester) async {
      await open(tester);
      expect(find.byKey(const ValueKey('recap-keep')), findsOneWidget);
      expect(find.text(S.recapKeep(web: false)), findsOneWidget);
      S.current = 'vi';
      await tester.pumpAndSettle();
      expect(S.recapKeep(web: false), 'Đăng nhập để Recap không mất khi đổi máy');
      expect(S.recapKeep(web: true), 'Đăng nhập để Recap không mất khi xoá dữ liệu trình duyệt');
    });

    testWidgets('the cross puts it away for thirty days and no longer', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('recap-keep-hide')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('recap-keep')), findsNothing);
    });

    testWidgets('put away less than thirty days ago it stays away', (tester) async {
      final recent = DateTime.now().subtract(const Duration(days: 29)).millisecondsSinceEpoch;
      await open(tester, prefs: {'recap_keep_hidden_at': recent});
      expect(find.byKey(const ValueKey('recap-keep')), findsNothing);
    });

    testWidgets('an old dismissal is forgotten', (tester) async {
      final old = DateTime.now().subtract(const Duration(days: 31)).millisecondsSinceEpoch;
      await open(tester, prefs: {'recap_keep_hidden_at': old});
      expect(find.byKey(const ValueKey('recap-keep')), findsOneWidget);
    });

    testWidgets('a person who syncs is not told', (tester) async {
      phone = Phone('A', FakeServer(), Clock());
      await phone.sync.enable();
      accounts = FakeAccounts();
      account = AccountController(
        client: AccountClient(server: () => 'https://server.example', headers: () async => const {}, client: accounts.client),
        store: MemoryAccountStore(),
        google: FakeGoogle()..next = 'ann',
        sync: phone.sync,
      );
      final (backend, _) = await pumpApp(tester, listen: false, account: account, sync: phone.sync, prepare: (b) => b.recap = _rows());
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(411, 1200);
      addTearDown(tester.view.resetPhysicalSize);
      backend.emit(const StateEvent(RoomSnapshot()));
      backend.emit(const LibraryEvent());
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.tabLibrary).last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('recap-row')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('recap-keep')), findsNothing);
      expect(find.text(S.recapTotalLabel), findsOneWidget, reason: 'the page itself is there');
    });

    testWidgets('at the biggest text the line and its button wrap and nothing overflows', (tester) async {
      await open(tester);
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(1280, 800);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('recap-keep')), findsOneWidget);
      expect(find.byKey(const ValueKey('recap-keep-hide')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an app with no account at all (a build without one) shows nothing', (tester) async {
      await open(tester, withAccount: false);
      expect(find.byKey(const ValueKey('recap-keep')), findsNothing);
    });

    testWidgets('a Recap with nothing in it is not told to be kept', (tester) async {
      await open(tester, rows: const RecapRows());
      expect(find.byKey(const ValueKey('recap-keep')), findsNothing);
    });
  });

  group('the Recap of more than one device', () {
    testWidgets('says how many devices it is put together from, and does not when it is one', (tester) async {
      await open(tester, rows: _rows(devices: 3));
      expect(find.text(S.recapDevices(3)), findsOneWidget);
    });

    testWidgets('a single device says nothing of it', (tester) async {
      await open(tester);
      expect(find.textContaining('devices'), findsNothing);
    });

    testWidgets('the statistics of the other devices are on the page, added up with this one', (tester) async {
      final server = FakeServer();
      final keys = SyncKey.generate();
      // Another device had put up what it heard: one song this phone never played
      final other = RecapSync(
        ownRows: () async => RecapRows(
          days: [RecapDay(day: _day(3), videoId: 'zzzzzzzzzzz', plays: 9, ms: 9 * 3600000, roomMs: 0, firstAt: 5)],
          tracks: {'zzzzzzzzzzz': const Track(videoId: 'zzzzzzzzzzz', title: 'From the other phone', artist: 'Far Away', durMs: 200000)},
          exactSince: 1,
        ),
        clearOwn: () async {},
        key: () => keys,
        transport: server,
        store: _Memory(),
        offload: false,
      );
      await tester.runAsync(() => other.sync('open'));
      late RecapSync mine;
      FakeBackend? backend;
      mine = RecapSync(
        ownRows: () async => backend!.recap,
        clearOwn: () async {},
        key: () => keys,
        transport: server,
        store: _Memory(),
        offload: false,
      );
      phone = Phone('A', FakeServer(), Clock());
      final (b, _) = await pumpApp(tester, listen: false, recapSync: mine, prepare: (b) => b.recap = _rows());
      backend = b;
      await tester.runAsync(() => mine.sync('open'));
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(411, 1200);
      addTearDown(tester.view.resetPhysicalSize);
      b.emit(const StateEvent(RoomSnapshot()));
      b.emit(const LibraryEvent());
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.tabLibrary).last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('recap-row')));
      await tester.pumpAndSettle();
      expect(find.text(S.recapDevices(2)), findsOneWidget);
      expect(find.text('From the other phone'), findsOneWidget, reason: 'nine hours of it make it the top song');
    });
  });

  group('the backup file carries the statistics', () {
    Future<(LibraryController, FakeBackend, RecapSync)> make({String? file}) async {
      final backend = FakeBackend()..recap = _rows();
      final library = LibraryController(backend, quiet: Duration.zero);
      final sync = RecapSync(
        ownRows: () async => backend.recap,
        clearOwn: () async {},
        key: () => null,
        transport: FakeServer(),
        store: _Memory(),
        offload: false,
      );
      library.recapSync = sync;
      return (library, backend, sync);
    }

    test('saving gives the file the statistics and says so', () async {
      final (library, backend, _) = await make();
      final saved = await library.exportBackup();
      expect(backend.exportedRecap, isNotNull);
      expect(saved!.recapDevices, 1);
      expect(S.backupSaved(2, 1, 0, recap: saved.recapDevices), contains('listening statistics'));
    });

    test('a library with no statistics saves a file without them', () async {
      final backend = FakeBackend();
      final library = LibraryController(backend, quiet: Duration.zero);
      library.recapSync = RecapSync(ownRows: () async => const RecapRows(), clearOwn: () async {}, key: () => null, transport: FakeServer(), store: _Memory(), offload: false);
      final saved = await library.exportBackup();
      expect(backend.exportedRecap, isNull);
      expect(saved!.recapDevices, 0);
    });

    test('adding from a file puts the statistics of its devices with this one, once', () async {
      // The file of another phone
      final old = RecapSync(
        ownRows: () async => RecapRows(
          days: [RecapDay(day: '2026-12-01', videoId: 'yyyyyyyyyyy', plays: 4, ms: 800000, roomMs: 0, firstAt: 9)],
          tracks: {'yyyyyyyyyyy': const Track(videoId: 'yyyyyyyyyyy', title: 'Old phone song', artist: 'A', durMs: 200000)},
          exactSince: 1,
        ),
        clearOwn: () async {},
        key: () => null,
        transport: FakeServer(),
        store: _Memory(),
        offload: false,
      );
      final text = (await old.backup())!.text;
      final (library, backend, _) = await make();
      backend.backupCounts = BackupCounts(liked: 1, recap: text);
      final first = await library.importBackup();
      expect(first!.recapDevices, 1);
      final rows = await library.recapRows();
      expect(rows.days.where((d) => d.videoId == 'yyyyyyyyyyy').single.plays, 4);
      expect(rows.devices, 2);
      final second = await library.importBackup();
      expect(second!.recapDevices, 0, reason: 'nothing new the second time');
      expect((await library.recapRows()).days.where((d) => d.videoId == 'yyyyyyyyyyy').single.plays, 4);
    });

    test('a file with a statistics text that cannot be read still adds the library', () async {
      final (library, backend, _) = await make();
      backend.backupCounts = const BackupCounts(liked: 3, recap: 'garbage');
      final result = await library.importBackup();
      expect(result!.liked, 3);
      expect(result.recapDevices, 0);
    });

    test('a file without statistics adds the library as before', () async {
      final (library, backend, _) = await make();
      backend.backupCounts = const BackupCounts(liked: 3);
      expect((await library.importBackup())!.liked, 3);
    });

    test('clearing the statistics tells the sync, after the native side did it', () async {
      final backend = FakeBackend()..recap = _rows();
      final library = LibraryController(backend, quiet: Duration.zero);
      final store = _Memory();
      library.recapSync = RecapSync(ownRows: () async => backend.recap, clearOwn: () async {}, key: () => null, transport: FakeServer(), store: store, offload: false);
      await library.recapSync!.load();
      final writes = store.writes;
      await library.clearRecap();
      expect(backend.recap.days, isEmpty);
      expect(store.writes, greaterThan(writes), reason: 'the sync noted the clearing');
      expect(await library.recapSync!.backup(), isNull);
    });

    test('a sync whose adding up fails leaves the page what the phone counted', () async {
      final backend = FakeBackend()..recap = _rows();
      final library = LibraryController(backend, quiet: Duration.zero);
      final sync = _Broken(ownRows: () async => backend.recap, clearOwn: () async {}, key: () => null, transport: FakeServer(), store: _Memory(), offload: false);
      library.recapSync = sync;
      expect((await library.recapRows()).days, hasLength(40));
    });
  });
}

class _Memory implements RecapStateStore {
  String? text;
  var writes = 0;

  @override
  Future<String?> read() async => text;

  @override
  Future<void> write(String text) async {
    this.text = text;
    writes++;
  }
}

/// A sync that cannot put the statistics together.
class _Broken extends RecapSync {
  _Broken({required super.ownRows, required super.clearOwn, required super.key, required super.transport, required super.store, super.offload});

  @override
  Future<RecapRows> rows() async => throw StateError('boom');
}
