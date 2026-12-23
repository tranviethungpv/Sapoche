import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/sync/sync_client.dart';
import 'package:sapoche/data/sync/sync_controller.dart';
import 'package:sapoche/data/sync/sync_crypto.dart';
import 'package:sapoche/strings.dart';

import 'package:sapoche/ui/sync_dialogs.dart' show syncFailureText;
import 'package:sapoche/ui/widgets/liquid/glass_surfaces.dart' show GlassAlertDialog;

import '../fake_backend.dart';
import '../pump_app.dart';
import 'sync_harness.dart';

void main() {
  late Phone phone;

  Future<void> open(WidgetTester tester, {bool withSync = true}) async {
    phone = Phone('Test', FakeServer(), Clock());
    await pumpApp(tester, sync: withSync ? phone.sync : null);
  }

  testWidgets('without an engine the settings keep the backup file only', (tester) async {
    await open(tester, withSync: false);
    await openTopic(tester, 'backup');
    expect(find.text(S.syncTurnOn), findsNothing);
    expect(find.text(S.backupSave), findsOneWidget);
  });

  testWidgets('turning sync on shows the recovery code, which stays until it is kept', (tester) async {
    await open(tester);
    await openTopic(tester, 'backup');
    expect(find.text(S.syncTurnOn), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sync-turn-on')));
    await tester.pumpAndSettle();
    expect(phone.sync.enabled, isTrue);
    expect(find.byKey(const ValueKey('sync-code')), findsOneWidget);
    expect(find.text(phone.sync.key!.display), findsOneWidget);
    // It cannot be closed by a tap beside it
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sync-code')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sync-saved')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sync-code')), findsNothing);
    expect(phone.sync.recoverySaved, isTrue);
    expect(find.byKey(const ValueKey('sync-status')), findsOneWidget);
    expect(find.text(S.syncNotSaved), findsNothing);
  });

  testWidgets('a code that is no code is refused', (tester) async {
    await open(tester);
    await openTopic(tester, 'backup');
    await tester.tap(find.byKey(const ValueKey('sync-use-code')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'not a code');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text(S.syncBadCode), findsOneWidget);
    expect(phone.sync.enabled, isFalse);
  });

  testWidgets('turning sync off asks about the copy on the server', (tester) async {
    await open(tester);
    await phone.sync.enable();
    await openTopic(tester, 'backup');
    await tester.tap(find.byKey(const ValueKey('sync-turn-off')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.syncDeleteCopy));
    await tester.pumpAndSettle();
    expect(phone.sync.enabled, isFalse);
    expect(phone.server.blobs, isEmpty);
    expect(find.text(S.syncTurnOn), findsOneWidget);
  });

  testWidgets('the library offers sync once and stops when sent away', (tester) async {
    await open(tester);
    await phone.sync.load();
    await tester.tap(find.text(S.tabLibrary));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sync-card')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sync-card-later')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sync-card')), findsNothing);
    expect(phone.sync.offerCard, isFalse);
    expect(phone.state.text, contains('"cardDismissed":true'));
    expect(phone.sync.phase, SyncPhase.off);
  });

  group('a link with the key of a library', () {
    late FakeServer server;
    late Phone other;

    /// This phone and another one, each on a library of their own (or this one on none), on one server.
    Future<FakeBackend> setUpPhones(WidgetTester tester, {required bool syncing}) async {
      server = FakeServer();
      final clock = Clock();
      other = Phone('Other', server, clock);
      await other.sync.enable();
      phone = Phone('Test', server, clock);
      if (syncing) await phone.sync.enable();
      final (backend, _) = await pumpApp(tester, sync: phone.sync);
      return backend;
    }

    testWidgets('is joined by a phone that does not sync yet', (tester) async {
      final backend = await setUpPhones(tester, syncing: false);
      backend.emit(SetupEvent(other.sync.key!.link));
      await tester.pumpAndSettle();
      // The question is the title of the alert, and what it means is under it
      final (title, rest) = GlassAlertDialog.headOf(S.syncMergeQuestion);
      expect(find.text(title), findsOneWidget);
      expect(find.text(rest!), findsOneWidget);
      await tester.tap(find.text(S.syncMerge));
      await tester.pumpAndSettle();
      expect(phone.sync.key!.code, other.sync.key!.code);
      expect(phone.sync.deviceCount, 2);
    });

    testWidgets('asks a phone that syncs another library, and moves it over on a yes', (tester) async {
      final backend = await setUpPhones(tester, syncing: true);
      final before = phone.sync.key!.code;
      backend.emit(SetupEvent(other.sync.key!.link));
      await tester.pumpAndSettle();
      expect(find.text(S.syncSwitchQuestion), findsOneWidget);
      await tester.tap(find.text(S.cancel));
      await tester.pumpAndSettle();
      expect(phone.sync.key!.code, before);

      backend.emit(SetupEvent(other.sync.key!.link));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.syncSwitch));
      await tester.pumpAndSettle();
      expect(phone.sync.key!.code, other.sync.key!.code);
      expect(phone.sync.deviceCount, 2);
      // The library it left is still on the server
      expect(server.blobs.length, 2);
    });

    testWidgets('that cannot be found leaves the phone in the library it has', (tester) async {
      final backend = await setUpPhones(tester, syncing: true);
      final before = phone.sync.key!.code;
      backend.emit(SetupEvent(SyncKey.generate().link));
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.syncSwitch));
      await tester.pumpAndSettle();
      expect(find.text(syncFailureText(SyncFailure.missing)), findsOneWidget);
      expect(phone.sync.key!.code, before);
    });

    testWidgets('of the library the phone is in only says so', (tester) async {
      final backend = await setUpPhones(tester, syncing: true);
      backend.emit(SetupEvent(phone.sync.key!.link));
      await tester.pumpAndSettle();
      expect(find.text(S.syncSameLibrary), findsOneWidget);
      expect(find.text(S.syncSwitch), findsNothing);
    });
  });
}
