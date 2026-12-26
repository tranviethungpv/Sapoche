import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/ui/home_shell.dart';
import 'package:sapoche/ui/room_page.dart';
import 'package:sapoche/ui/rooms_sheet.dart';

import 'fake_backend.dart';
import 'pump_app.dart';

/// A person who followed an invitation: what they see, and that they end up in that room and not in one of their own.
void main() {
  late List<String> log;

  Future<FakeBackend> invited(WidgetTester tester, {String? name}) async {
    log = [];
    AppLog.attach((line, {tag = 'ui', level}) async => log.add('$tag $line'));
    addTearDown(() => AppLog.attach((line, {tag = 'ui', level}) async {}));
    final (backend, _) = await pumpApp(tester, listen: false, profile: Profile(name: name));
    backend.emit(const StateEvent(RoomSnapshot()));
    await tester.pumpAndSettle();
    backend.emit(const InviteEvent('F6RHFP'));
    await tester.pumpAndSettle();
    return backend;
  }

  Iterable<String> entered(FakeBackend backend) => backend.calls.where((c) => c.startsWith('join') || c.startsWith('createRoom'));
  bool onRoomPage() => find.byType(RoomPage).evaluate().isNotEmpty;

  testWidgets('sees which room it is, and no error before anything was done', (tester) async {
    final backend = await invited(tester);
    expect(find.text(S.invitedTitle), findsOneWidget);
    expect(find.textContaining('F6RHFP'), findsOneWidget);
    expect(find.text(S.enterName), findsNothing);
    expect(find.widgetWithText(FilledButton, S.joinInvited), findsOneWidget);
    expect(find.text(S.createRoom), findsNothing);

    await tester.tap(find.byKey(const ValueKey('invited-join')));
    await tester.pumpAndSettle();
    expect(find.text(S.enterName), findsOneWidget, reason: 'now a name is missing');
    expect(entered(backend), isEmpty);
  });

  for (final enter in [true, false]) {
    testWidgets('joins with ${enter ? 'Enter' : 'the button'} and is taken to the room', (tester) async {
      final backend = await invited(tester);
      expect(onRoomPage(), isFalse);
      await tester.enterText(find.byType(TextField), 'An');
      if (enter) {
        await tester.testTextInput.receiveAction(TextInputAction.done);
      } else {
        await tester.tap(find.byKey(const ValueKey('invited-join')));
      }
      await tester.pumpAndSettle();
      expect(entered(backend), ['join F6RHFP An']);
      expect(find.text(S.invitedTitle), findsNothing);
      expect(onRoomPage(), isTrue);
      expect(log.where((l) => l.contains('invitation')), ['room invitation: waiting for a name', 'room invitation: joining']);
      expect(log.join(), isNot(contains('F6RHFP')));
    });
  }

  testWidgets('with a name goes straight in', (tester) async {
    final backend = await invited(tester, name: 'Anna');
    expect(entered(backend), ['join F6RHFP Anna']);
    expect(onRoomPage(), isTrue);
  });

  testWidgets('that did not work keeps the invitation, to try again', (tester) async {
    final backend = await invited(tester);
    backend.failWith = BackendException('room_full', 'full');
    await tester.enterText(find.byType(TextField), 'An');
    await tester.tap(find.byKey(const ValueKey('invited-join')));
    await tester.pumpAndSettle();
    expect(find.text(S.invitedTitle), findsOneWidget);
    expect(find.text(S.serverError('room_full')!), findsOneWidget);
    expect(onRoomPage(), isFalse);
    expect(log, contains('room invitation: not joined'));
    backend.failWith = null;
    await tester.tap(find.byKey(const ValueKey('invited-join')));
    await tester.pumpAndSettle();
    expect(onRoomPage(), isTrue);
  });

  testWidgets('can still make a room of their own', (tester) async {
    final backend = await invited(tester);
    await tester.tap(find.text(S.createAnotherRoom));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'An');
    await tester.tap(find.text(S.createRoom));
    await tester.pumpAndSettle();
    expect(entered(backend), ['createRoom An']);
  });

  for (final key in [null, 'group-key']) {
    testWidgets('${key == null ? 'without' : 'with'} the key in the link, the sender is ${key == null ? 'not ' : ''}told what it opens', (tester) async {
      final (backend, room) = await pumpApp(tester, profile: const Profile(name: 'Anna', server: 'https://sapoche.example'));
      if (key != null) backend.setupLinkValue = 'sapoche://setup?server=https%3A%2F%2Fsapoche.example&key=$key';
      await room.configure();
      backend.emit(StateEvent(sampleRoom()));
      await tester.pumpAndSettle();
      showRoomSheet(tester.element(find.byType(HomeShell)));
      await tester.pumpAndSettle();
      expect(room.inviteLink('ABC234').contains('key='), key != null);
      expect(find.text(S.inviteTrust), key == null ? findsNothing : findsOneWidget);
    });
  }
}
