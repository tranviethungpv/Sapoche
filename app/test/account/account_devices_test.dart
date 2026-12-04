import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/account/account_client.dart';
import 'package:sapoche/data/account/account_controller.dart';
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/connect/connect_controller.dart';
import 'package:sapoche/data/connect/connect_wire.dart' show DeviceKind;
import 'package:sapoche/data/sync/sync_crypto.dart';
import 'package:sapoche/strings.dart';

import '../connect/fake_cluster.dart';
import '../connect/harness.dart';
import '../pump_app.dart';
import '../sync/sync_harness.dart';
import 'account_test.dart' show FakeAccounts, FakeGoogle, MemoryAccountStore;

/// "Your devices" on the account page: the devices of the person that Connect knows, to be seen and (the ones that are gone) to be
/// forgotten; docs/plans/2026-12-04-device-management.md.
void main() {
  late FakeCluster cluster;
  late SyncKey key;
  late AccountController account;
  ConnectController? mine;
  final remotes = <RemoteDevice>[];

  setUp(() {
    cluster = FakeCluster();
    key = SyncKey.generate();
    mine = null;
  });

  /// A widget test that lets go of the devices before it ends: the timers of their connections are not left pending.
  void uiTest(String name, Future<void> Function(WidgetTester tester) body) => testWidgets(name, (tester) async {
    try {
      await body(tester);
    } finally {
      AppLog.attach((line, {tag = 'ui', level}) async {});
      mine?.dispose();
      for (final r in remotes) {
        r.connect.dispose();
      }
      remotes.clear();
    }
  });

  /// The app with a signed-in person, on their account page. [withConnect] false is a phone that has no sync key.
  Future<void> openPage(WidgetTester tester, {bool withConnect = true}) async {
    final accounts = FakeAccounts();
    final phone = Phone('A', FakeServer(), Clock());
    account = AccountController(
      client: AccountClient(server: () => 'https://server.example', headers: () async => const {}, client: accounts.client),
      store: MemoryAccountStore(),
      google: FakeGoogle()..next = 'ann',
      sync: phone.sync,
    );
    final (backend, _) = await pumpApp(
      tester,
      listen: false,
      account: account,
      sync: phone.sync,
      connect: (backend) => mine = withConnect
          ? connectFor(backend, cluster, key, 'mmmmmmmm-mine', name: 'My phone')
          : ConnectController(
              inner: backend,
              syncChanges: ChangeNotifier(),
              syncKey: () => null,
              server: () async => Uri.parse('http://server'),
              serverKey: () async => 'k',
              store: MemoryConnectStore({'client': 'mmmmmmmm-mine'}),
              kind: () => DeviceKind.phone,
              defaultName: () => 'My phone',
              opener: cluster.opener,
            ),
    );
    backend.emit(const StateEvent(RoomSnapshot()));
    backend.emit(const LibraryEvent());
    await tester.pumpAndSettle();
    await tester.runAsync(account.signIn);
    await tester.pumpAndSettle();
  }

  Future<void> goToAccountPage(WidgetTester tester) async {
    await openSettingsViaAccount(tester);
    await tester.tap(find.byKey(const ValueKey('settings-account')));
    await tester.pumpAndSettle();
  }

  uiTest('it lists this device first, the others that are here, and the ones that are gone, dimmed and with a way to forget', (tester) async {
    final lines = <String>[];
    AppLog.attach((line, {tag = 'ui', level}) async => lines.add('${level?.letter} [$tag] $line'));
    final remote = RemoteDevice(cluster, key);
    remotes.add(remote);
    final other = RemoteDevice(cluster, key, name: 'Old tablet', clientId: 'tttttttt-tablet');
    remotes.add(other);
    await openPage(tester);
    await tester.runAsync(remote.connect.start);
    await tester.runAsync(other.connect.start);
    await waitReal(tester, () => mine!.devices.length == 3, why: 'the app sees the two others');
    other.connect.dispose();
    await waitReal(tester, () => mine!.recent.length == 1, why: 'one of them is seen as gone');
    final gone = mine!.recent.single.id;

    await goToAccountPage(tester);
    expect(find.text(S.yourDevices.toUpperCase()), findsOneWidget);
    expect(find.text('My phone'), findsOneWidget);
    expect(find.text(S.thisDevice), findsOneWidget);
    expect(find.text('Living room'), findsOneWidget);
    expect(find.text('Old tablet'), findsOneWidget);
    expect(find.text('${S.deviceOffline} · ${S.ago(Duration.zero)}'), findsOneWidget);
    // This one is above the others
    expect(tester.getTopLeft(find.text('My phone')).dy, lessThan(tester.getTopLeft(find.text('Living room')).dy));
    expect(find.textContaining(S.accountAutoSignOut), findsOneWidget);

    // Forgetting takes it off the list and asks the server to; nothing is signed out
    await tester.tap(find.byKey(ValueKey('account-forget-$gone')));
    await tester.pumpAndSettle();
    expect(find.text('Old tablet'), findsNothing);
    expect(find.text('Living room'), findsOneWidget);
    await waitReal(tester, () => cluster.sent.any((s) => s.$1 == 'mmmmmmmm-mine' && s.$2['t'] == 'forget' && s.$2['id'] == gone), why: 'the server is asked to forget');
    expect(account.signedIn, isTrue);

    expect(lines, contains(matches(RegExp(r'^K \[account\] devices shown: \d+ here, \d+ recent, link online$'))));
    expect(lines, contains('K [account] forget asked from the account page'));
    expect(lines.where((l) => l.contains('[account]')).join('\n'), isNot(anyOf(contains('My phone'), contains('Living room'), contains('Old tablet'), contains(gone))));
  });

  uiTest('a device with no sync key has no list, and the question of signing out of every device says the rest', (tester) async {
    final lines = <String>[];
    AppLog.attach((line, {tag = 'ui', level}) async => lines.add('${level?.letter} [$tag] $line'));
    await openPage(tester, withConnect: false);
    await goToAccountPage(tester);
    expect(find.text(S.yourDevices.toUpperCase()), findsNothing);
    expect(find.byKey(const ValueKey('account-devices-wait')), findsNothing);
    expect(lines, contains('K [account] devices not shown: no sync key'));

    await tester.ensureVisible(find.byKey(const ValueKey('account-sign-out-all')));
    await tester.tap(find.byKey(const ValueKey('account-sign-out-all')));
    await tester.pumpAndSettle();
    expect(find.textContaining(S.accountAutoSignOut), findsOneWidget);
  });
}
