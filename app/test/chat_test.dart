import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:sapoche/ui/widgets/liquid/glass_switch.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/room_controller.dart';
import 'package:sapoche/flutter_texts.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/theme/palette.dart';
import 'package:sapoche/theme/theme.dart';
import 'package:sapoche/ui/chat_sheet.dart';
import 'package:sapoche/ui/sticker_store_page.dart';
import 'package:sapoche/ui/widgets/liquid/glass_surfaces.dart' show GlassAlertDialog;
import 'package:sapoche/ui/widgets/reactions.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_backend.dart';
import 'player_panels_test.dart' show openPlayer;
import 'pump_app.dart';

ChatMessage message(int id, String by, String text, {String? cid, int? at}) =>
    ChatMessage(
      id: id,
      by: by,
      name: by == 'me' ? 'Anna' : 'Binh',
      text: text,
      at: at ?? 1790660600000 + id * 1000,
      cid: cid,
    );

ChatEvent history(List<ChatMessage> messages, {String room = 'ABC234'}) =>
    ChatEvent(room: room, messages: messages, replace: true);

ChatEvent arrived(ChatMessage m, {String room = 'ABC234'}) =>
    ChatEvent(room: room, messages: [m], replace: false);

void main() {
  group('the chat in the controller', () {
    late FakeBackend backend;
    late RoomController controller;
    late List<Notice> notices;

    setUp(() async {
      backend = FakeBackend();
      controller = RoomController(backend);
      await controller.start();
      notices = [];
      controller.notices.listen(notices.add);
      backend.emit(StateEvent(sampleRoom()));
      await settle();
    });

    tearDown(() => controller.dispose());

    test(
      'a room whose server keeps no chat has none, and sends no reactions',
      () async {
        expect(controller.hasChat, isFalse);
        controller.react(Reaction.heart);
        await controller.sendChat('hello');
        expect(controller.chat.value, isEmpty);
        expect(backend.calls, isNot(contains(startsWith('react'))));
        expect(backend.calls, isNot(contains(startsWith('sendChat'))));
      },
    );

    test(
      'the history on arriving is there to read, not counted as news',
      () async {
        var told = 0;
        controller.addListener(() => told++);
        backend.emit(
          history([message(1, 'b', 'hi'), message(2, 'b', 'anyone?')]),
        );
        await settle();
        expect(controller.hasChat, isTrue);
        expect(told, greaterThan(0));
        expect(controller.chat.value.map((m) => m.text), ['hi', 'anyone?']);
        expect(controller.unreadChat.value, 0);
        expect(notices, isEmpty);
      },
    );

    test('a message of somebody else is counted and told about until the chat is opened', () async {
      backend.emit(history([message(1, 'b', 'hi')]));
      backend.emit(arrived(message(2, 'b', 'are you there')));
      backend.emit(arrived(message(3, 'me', 'yes')));
      await settle();
      expect(controller.unreadChat.value, 1);
      expect(notices.single.text, 'Binh: are you there');
      expect(notices.single.opensChat, isTrue);

      controller.setChatOpen(true);
      expect(controller.unreadChat.value, 0);
      backend.emit(arrived(message(4, 'b', 'good')));
      await settle();
      expect(controller.unreadChat.value, 0);
      expect(notices, hasLength(1));

      controller.setChatOpen(false);
      backend.emit(arrived(message(5, 'b', 'bye')));
      await settle();
      expect(controller.unreadChat.value, 1);
    });

    test('the same message twice is shown once', () async {
      backend.emit(history([message(1, 'b', 'hi')]));
      backend.emit(arrived(message(2, 'b', 'again')));
      backend.emit(arrived(message(2, 'b', 'again')));
      await settle();
      expect(controller.chat.value.map((m) => m.id), [1, 2]);
    });

    test(
      'a reconnect brings the history again without counting it twice',
      () async {
        backend.emit(history([message(1, 'b', 'hi')]));
        backend.emit(arrived(message(2, 'b', 'new')));
        await settle();
        expect(controller.unreadChat.value, 1);
        backend.emit(
          history([
            message(1, 'b', 'hi'),
            message(2, 'b', 'new'),
            message(3, 'b', 'meanwhile'),
          ]),
        );
        await settle();
        expect(controller.chat.value.map((m) => m.id), [1, 2, 3]);
        expect(controller.unreadChat.value, 2);
      },
    );

    test(
      'the chat goes with the room, and another room brings its own',
      () async {
        backend.emit(history([message(1, 'b', 'hi')]));
        backend.emit(arrived(message(2, 'b', 'unread')));
        await settle();
        backend.emit(StateEvent(sampleRoom(local: true)));
        await settle();
        expect(controller.hasChat, isFalse);
        expect(controller.chat.value, isEmpty);
        expect(controller.unreadChat.value, 0);

        // The new room's history can come before the state that names the room
        backend.emit(history([message(7, 'b', 'other room')], room: 'XYZ789'));
        await settle();
        backend.emit(
          StateEvent(
            RoomSnapshot(
              room: 'XYZ789',
              you: 'me',
              members: sampleRoom().members,
            ),
          ),
        );
        await settle();
        expect(controller.hasChat, isTrue);
        expect(controller.chat.value.single.text, 'other room');
      },
    );

    test('a message of another room is not mixed in', () async {
      backend.emit(history([message(1, 'b', 'hi')]));
      backend.emit(arrived(message(9, 'b', 'stray'), room: 'XYZ789'));
      await settle();
      expect(controller.chat.value.map((m) => m.text), ['hi']);
    });

    test('older messages come above the ones shown, once, and stop when there are no more', () async {
      backend.emit(
        ChatEvent(
          room: 'ABC234',
          messages: [message(21, 'b', 'a'), message(22, 'b', 'b')],
          replace: true,
          more: true,
        ),
      );
      await settle();
      expect(controller.chatHasOlder.value, isTrue);

      await controller.loadOlderChat();
      expect(backend.calls, contains('loadOlderChat 21'));
      // A page is on its way: asking again does not ask again
      await controller.loadOlderChat();
      expect(backend.calls.where((c) => c.startsWith('loadOlderChat')), hasLength(1));

      backend.emit(
        ChatEvent(
          room: 'ABC234',
          messages: [message(19, 'b', 'x'), message(20, 'me', 'y'), message(21, 'b', 'a')],
          replace: false,
          older: true,
          more: false,
        ),
      );
      await settle();
      expect(controller.chat.value.map((m) => m.id), [19, 20, 21, 22]);
      expect(controller.chatHasOlder.value, isFalse);
      // Reading the past is not news
      expect(controller.unreadChat.value, 0);
      expect(notices, isEmpty);

      await controller.loadOlderChat();
      expect(backend.calls.where((c) => c.startsWith('loadOlderChat')), hasLength(1));
    });

    test('a reaction to a message from further back than the ones shown is left for its page', () async {
      backend.emit(
        ChatEvent(room: 'ABC234', messages: [message(21, 'b', 'a')], replace: true, more: true),
      );
      backend.emit(arrived(message(5, 'b', 'old one')));
      await settle();
      expect(controller.chat.value.map((m) => m.id), [21]);
      backend.emit(arrived(message(22, 'b', 'new')));
      await settle();
      expect(controller.chat.value.map((m) => m.id), [21, 22]);
    });

    test('what an answer quotes goes to the backend with it, for a sealed room to seal inside', () async {
      backend.emit(history([message(2, 'b', 'a question')]));
      await settle();
      const quote = ChatQuote(id: 2, by: 'b', name: 'Binh', text: 'a question');
      await controller.sendChat('an answer', reply: quote);
      expect(backend.calls, contains('sendChat an answer reply 2'));
      expect(backend.lastQuote, same(quote));
      await Future<void>.delayed(const Duration(milliseconds: 1));
    });

    test('with no connection the page can be asked for again at once', () async {
      backend.emit(
        ChatEvent(room: 'ABC234', messages: [message(21, 'b', 'a')], replace: true, more: true),
      );
      await settle();
      backend.chatConnected = false;
      await controller.loadOlderChat();
      backend.chatConnected = true;
      await controller.loadOlderChat();
      expect(backend.calls.where((c) => c.startsWith('loadOlderChat')), hasLength(2));
    });

    test('a reaction of somebody else comes with their name', () async {
      final shown = <RoomReaction>[];
      controller.reactions.listen(shown.add);
      controller.watchReactions();
      backend.emit(const ReactionEvent('b', Reaction.fire, 3));
      backend.emit(const ReactionEvent('b', null, 1));
      await settle();
      expect(shown.single.name, 'Binh');
      expect(shown.single.reaction, Reaction.fire);
      expect(shown.single.count, 3);
      expect(shown.single.mine, isFalse);
    });
  });

  group('reactions that nothing was showing', () {
    late FakeBackend backend;
    late RoomController controller;
    late List<RoomReaction> shown;

    setUp(() async {
      backend = FakeBackend();
      controller = RoomController(backend);
      await controller.start();
      backend.emit(StateEvent(sampleRoom()));
      await settle();
      shown = [];
      controller.reactions.listen(shown.add);
    });

    tearDown(() => controller.dispose());

    Future<void> wait([int ms = 900]) =>
        Future<void>.delayed(Duration(milliseconds: ms));

    test(
      'are shown, a few of them, when a place that shows them opens',
      () async {
        backend.emit(const ReactionEvent('b', Reaction.fire, 5));
        backend.emit(const ReactionEvent('b', Reaction.fire, 4));
        backend.emit(const ReactionEvent('b', Reaction.heart, 1));
        await wait(100);
        expect(shown, isEmpty);

        controller.watchReactions();
        await wait();
        // One of each kind, the taps added up and held to a few
        expect(shown.map((r) => (r.reaction, r.count, r.name)), [
          (Reaction.fire, RoomController.lateTaps, 'Binh'),
          (Reaction.heart, 1, 'Binh'),
        ]);
        controller.unwatchReactions();

        // Told once
        controller.watchReactions();
        await wait();
        expect(shown, hasLength(2));
      },
    );

    test(
      'that came while the screen was off are shown when it is back',
      () async {
        controller.watchReactions();
        backend.emit(const ReactionEvent('b', Reaction.clap, 2, late: true));
        await wait(100);
        expect(shown, isEmpty);
        await wait();
        expect(shown.single.reaction, Reaction.clap);
        expect(shown.single.count, 2);
      },
    );

    test('are shown as they come while a place shows them', () async {
      controller.watchReactions();
      backend.emit(const ReactionEvent('b', Reaction.wow, 1));
      await wait(50);
      expect(shown.single.reaction, Reaction.wow);
    });

    test('are kept to the last few kinds', () async {
      final kinds = Reaction.named.take(RoomController.lateKinds + 5).toList();
      for (final kind in kinds) {
        backend.emit(ReactionEvent('b', kind, 1));
      }
      await wait(50);
      controller.watchReactions();
      await wait(2500);
      expect(shown.map((r) => r.reaction), kinds.skip(5).toList());
    });
  });

  group('writing and reacting', () {
    Future<(FakeBackend, RoomController)> inRoom(WidgetTester tester) async {
      final backend = FakeBackend();
      final controller = RoomController(backend);
      addTearDown(controller.dispose);
      await controller.start();
      backend.emit(StateEvent(sampleRoom()));
      backend.emit(history([message(1, 'b', 'hi')]));
      await tester.pump();
      return (backend, controller);
    }

    testWidgets(
      'a message shows at once and becomes the room’s when it comes back',
      (tester) async {
        final (backend, controller) = await inRoom(tester);
        await controller.sendChat('  hello there  ');
        expect(backend.calls, contains('sendChat hello there'));
        final pending = controller.chat.value.last;
        expect(
          (pending.text, pending.delivery, pending.by),
          ('hello there', ChatDelivery.sending, 'me'),
        );

        backend.emit(
          arrived(message(2, 'me', 'hello there', cid: backend.lastChatCid)),
        );
        await tester.pump();
        expect(controller.chat.value.map((m) => (m.id, m.delivery)), [
          (1, ChatDelivery.sent),
          (2, ChatDelivery.sent),
        ]);
        // Long after, it is still sent
        await tester.pump(RoomController.chatDeliveryTimeout * 2);
        expect(controller.chat.value.last.delivery, ChatDelivery.sent);
      },
    );

    testWidgets('an empty message is not sent', (tester) async {
      final (backend, controller) = await inRoom(tester);
      await controller.sendChat('   ');
      expect(backend.calls, isNot(contains(startsWith('sendChat'))));
      expect(controller.chat.value, hasLength(1));
    });

    testWidgets(
      'with no connection a message is shown as not sent, and can be sent again',
      (tester) async {
        final (backend, controller) = await inRoom(tester);
        backend.chatConnected = false;
        await controller.sendChat('lost');
        expect(controller.chat.value.last.delivery, ChatDelivery.failed);

        backend.chatConnected = true;
        backend.calls.clear();
        await controller.resendChat(controller.chat.value.last);
        expect(backend.calls, ['sendChat lost']);
        expect(
          controller.chat.value.where((m) => m.text == 'lost').single.delivery,
          ChatDelivery.sending,
        );
        await tester.pump(RoomController.chatDeliveryTimeout * 2);
      },
    );

    testWidgets('a message the room never confirms is shown as not sent', (
      tester,
    ) async {
      final (_, controller) = await inRoom(tester);
      await controller.sendChat('into the void');
      await tester.pump(
        RoomController.chatDeliveryTimeout - const Duration(milliseconds: 100),
      );
      expect(controller.chat.value.last.delivery, ChatDelivery.sending);
      await tester.pump(const Duration(milliseconds: 200));
      expect(controller.chat.value.last.delivery, ChatDelivery.failed);
    });

    testWidgets(
      'a message still on its way stays after a reconnect brings the history',
      (tester) async {
        final (backend, controller) = await inRoom(tester);
        await controller.sendChat('on its way');
        final cid = backend.lastChatCid;
        backend.emit(
          history([message(1, 'b', 'hi'), message(2, 'b', 'meanwhile')]),
        );
        await tester.pump();
        expect(controller.chat.value.map((m) => m.text), [
          'hi',
          'meanwhile',
          'on its way',
        ]);
        // And one the history already has is not shown twice
        backend.emit(
          history([
            message(1, 'b', 'hi'),
            message(2, 'b', 'meanwhile'),
            message(3, 'me', 'on its way', cid: cid),
          ]),
        );
        await tester.pump();
        expect(controller.chat.value.map((m) => (m.id, m.delivery)), [
          (1, ChatDelivery.sent),
          (2, ChatDelivery.sent),
          (3, ChatDelivery.sent),
        ]);
        await tester.pump(RoomController.chatDeliveryTimeout * 2);
        expect(controller.chat.value.last.delivery, ChatDelivery.sent);
      },
    );

    testWidgets(
      'a message of somebody else arriving before this device’s own still on its way goes above it',
      (tester) async {
        final (backend, controller) = await inRoom(tester);
        await controller.sendChat('mine');
        backend.emit(arrived(message(2, 'b', 'theirs')));
        await tester.pump();
        expect(controller.chat.value.map((m) => m.text), [
          'hi',
          'theirs',
          'mine',
        ]);
        await tester.pump(RoomController.chatDeliveryTimeout * 2);
      },
    );

    testWidgets(
      'a reaction shows here at once and quick taps go to the room together',
      (tester) async {
        final (backend, controller) = await inRoom(tester);
        final shown = <RoomReaction>[];
        controller.reactions.listen(shown.add);
        for (var i = 0; i < 3; i++) {
          controller.react(Reaction.heart);
        }
        controller.react(Reaction.clap);
        await tester.pump();
        expect(shown.map((r) => (r.reaction, r.mine)), [
          (Reaction.heart, true),
          (Reaction.heart, true),
          (Reaction.heart, true),
          (Reaction.clap, true),
        ]);
        expect(backend.calls, isNot(contains(startsWith('react'))));
        await tester.pump(RoomController.reactionGathering);
        expect(backend.calls.where((c) => c.startsWith('react')), [
          'react heart 3',
          'react clap 1',
        ]);

        // A burst is capped to what the room accepts in one message
        backend.calls.clear();
        for (var i = 0; i < 25; i++) {
          controller.react(Reaction.fire);
        }
        await tester.pump(RoomController.reactionGathering);
        expect(backend.calls, [
          'react fire ${RoomController.maxReactionCount}',
        ]);
      },
    );
  });

  group('on screen', () {
    Future<(FakeBackend, RoomController)> roomWithChat(
      WidgetTester tester,
    ) async {
      final (backend, room) = await pumpApp(tester);
      backend.emit(StateEvent(sampleRoom()));
      backend.emit(
        history([message(1, 'b', 'hi there'), message(2, 'me', 'hello')]),
      );
      await tester.pumpAndSettle();
      return (backend, room);
    }

    testWidgets('the song that is on stays at the top of the chat, with its button', (
      tester,
    ) async {
      final (backend, _) = await roomWithChat(tester);
      await tester.tap(find.byTooltip(S.chat));
      await tester.pumpAndSettle();
      final strip = find.byKey(const ValueKey('chat-now'));
      expect(strip, findsOneWidget);
      expect(find.descendant(of: strip, matching: find.text('Song 0')), findsOneWidget);
      await tester.tap(find.descendant(of: strip, matching: find.byIcon(CupertinoIcons.pause_fill)));
      await tester.pump();
      expect(backend.calls.last, 'pause');
    });

    testWidgets('the song that is on stays when the keyboard comes up', (tester) async {
      await roomWithChat(tester);
      await tester.tap(find.byTooltip(S.chat));
      await tester.pumpAndSettle();
      // The keyboard: 300 dp of the bottom of a tall window
      tester.view.viewInsets = FakeViewPadding(bottom: 300 * tester.view.devicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('chat-now')), findsOneWidget);
    });

    testWidgets('with no song on there is no strip', (tester) async {
      final (backend, _) = await pumpApp(tester);
      backend.emit(StateEvent(sampleRoom(songs: 0, phase: 'idle')));
      backend.emit(history([message(1, 'b', 'hi there')]));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(S.chat));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('chat-now')), findsNothing);
    });

    testWidgets('it closes, with what is open over it, once out of the room', (tester) async {
      final (backend, _) = await pumpApp(tester);
      backend.emit(StateEvent(sampleRoom()));
      backend.emit(history([message(1, 'b', 'hi there')]));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(S.chat));
      await tester.pumpAndSettle();
      expect(find.byType(ChatSheet), findsOneWidget);
      // Something of the chat's own over it
      final navigator = Navigator.of(tester.element(find.byType(ChatSheet)));
      navigator.push(DialogRoute<void>(context: navigator.context, builder: (_) => const Text('over the chat')));
      await tester.pumpAndSettle();
      expect(find.text('over the chat'), findsOneWidget);
      // The owner removed this device
      backend.emit(const StateEvent(RoomSnapshot()));
      await tester.pumpAndSettle();
      expect(find.text('over the chat'), findsNothing);
      expect(find.byType(ChatSheet), findsNothing);
    });

    testWidgets('a room whose server keeps no chat shows no way into it', (
      tester,
    ) async {
      final (backend, _) = await pumpApp(tester);
      backend.emit(StateEvent(sampleRoom()));
      await tester.pumpAndSettle();
      expect(find.byType(ChatButton), findsOneWidget);
      expect(find.byTooltip(S.chat), findsNothing);
    });

    testWidgets(
      'its head pulls it down to half of the window, back up, and away',
      (tester) async {
        await roomWithChat(tester);
        await tester.tap(find.byTooltip(S.chat));
        await tester.pumpAndSettle();
        final window = tester.view.physicalSize.height / tester.view.devicePixelRatio;
        final head = find.descendant(
          of: find.byType(ChatSheet),
          matching: find.text(S.chat),
        );
        double height() => window - tester.getTopLeft(head).dy;
        final tall = height();
        await tester.drag(head, const Offset(0, 260));
        await tester.pumpAndSettle();
        final half = height();
        expect(half, closeTo(tall - window * (0.85 - 0.55), 2));
        await tester.drag(head, const Offset(0, -260));
        await tester.pumpAndSettle();
        expect(height(), closeTo(tall, 1));
        await tester.drag(head, const Offset(0, 260));
        await tester.pumpAndSettle();
        // The keyboard needs the room: it is tall while someone writes
        tester.view.viewInsets = const FakeViewPadding(bottom: 600);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpAndSettle();
        expect(height(), closeTo(window, window * 0.16));
        tester.view.viewInsets = FakeViewPadding.zero;
        await tester.pumpAndSettle();
        expect(height(), closeTo(half, 1));
        await tester.drag(head, const Offset(0, 420));
        await tester.pumpAndSettle();
        expect(find.byType(ChatSheet), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'the chat opens from the room, shows who said what, and sends what is written',
      (tester) async {
        final (backend, room) = await roomWithChat(tester);
        await tester.tap(find.byTooltip(S.chat));
        await tester.pumpAndSettle();
        expect(find.byType(ChatSheet), findsOneWidget);
        expect(find.text('hi there'), findsOneWidget);
        expect(find.text('hello'), findsOneWidget);
        // The others' name stands above what they wrote; this device's own does not
        expect(find.text('Binh'), findsWidgets);
        final theirs = tester.getCenter(find.text('hi there'));
        final mine = tester.getCenter(find.text('hello'));
        expect(mine.dx, greaterThan(theirs.dx));

        await tester.enterText(
          find.byKey(const ValueKey('chat-field')),
          'on my way',
        );
        await tester.pump();
        await tester.tap(find.byTooltip(S.chatSend));
        await tester.pump();
        expect(backend.calls, contains('sendChat on my way'));
        expect(find.text('on my way'), findsOneWidget);
        expect(
          tester
              .widget<TextField>(find.byKey(const ValueKey('chat-field')))
              .controller!
              .text,
          isEmpty,
        );

        backend.emit(
          arrived(message(3, 'me', 'on my way', cid: backend.lastChatCid)),
        );
        await tester.pumpAndSettle();
        expect(find.text('on my way'), findsOneWidget);
        expect(room.chat.value.last.delivery, ChatDelivery.sent);
      },
    );

    testWidgets(
      'the send key of the keyboard sends too, and an empty field sends nothing',
      (tester) async {
        final (backend, _) = await roomWithChat(tester);
        await tester.tap(find.byTooltip(S.chat));
        await tester.pumpAndSettle();
        final send = tester.widget<IconButton>(
          find.widgetWithIcon(IconButton, CupertinoIcons.arrow_up),
        );
        expect(send.onPressed, isNull);
        await tester.enterText(
          find.byKey(const ValueKey('chat-field')),
          'by the key',
        );
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await tester.pump();
        expect(backend.calls, contains('sendChat by the key'));
        await tester.pump(RoomController.chatDeliveryTimeout * 2);
      },
    );

    testWidgets(
      'a message that did not go is marked, and a tap sends it again',
      (tester) async {
        final (backend, _) = await roomWithChat(tester);
        backend.chatConnected = false;
        await tester.tap(find.byTooltip(S.chat));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('chat-field')),
          'lost',
        );
        await tester.pump();
        await tester.tap(find.byTooltip(S.chatSend));
        await tester.pumpAndSettle();
        expect(find.text(S.chatNotSent), findsOneWidget);

        backend.chatConnected = true;
        await tester.tap(find.text(S.chatNotSent));
        await tester.pump();
        expect(backend.calls.where((c) => c == 'sendChat lost'), hasLength(2));
        expect(find.text(S.chatNotSent), findsNothing);
        await tester.pump(RoomController.chatDeliveryTimeout * 2);
      },
    );

    testWidgets(
      'what comes while the chat is closed shows on its button and in a note that opens it',
      (tester) async {
        final (backend, room) = await roomWithChat(tester);
        backend.emit(arrived(message(3, 'b', 'look at this')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(room.unreadChat.value, 1);
        expect(
          find.byTooltip('${S.chat} · ${S.unreadMessages(1)}'),
          findsOneWidget,
        );
        expect(find.text('Binh: look at this'), findsOneWidget);

        // Called as the note's button would: in a test the note sits under the page it is shown over
        final action = tester.widget<SnackBarAction>(
          find.byType(SnackBarAction),
        );
        expect(action.label, S.chatOpen);
        action.onPressed();
        await tester.pumpAndSettle();
        expect(find.byType(ChatSheet), findsOneWidget);
        expect(room.unreadChat.value, 0);

        // While it is open nothing else tells about the messages
        backend.emit(arrived(message(4, 'b', 'and this')));
        await tester.pumpAndSettle();
        expect(find.text('and this'), findsOneWidget);
        expect(find.text('Binh: and this'), findsNothing);
        expect(room.unreadChat.value, 0);
      },
    );

    group('in the light theme, the chat is dark all the same', () {
      Future<FakeBackend> playerOpen(WidgetTester tester) => openPlayer(
        tester,
        before: (backend) => backend.emit(history([message(1, 'b', 'hi there')])),
      );

      Future<void> fromNote(WidgetTester tester, FakeBackend backend) async {
        backend.emit(arrived(message(3, 'b', 'look at this')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        tester.widget<SnackBarAction>(find.byType(SnackBarAction).first).onPressed();
      }

      Future<void> fromNotice(WidgetTester tester, FakeBackend backend) async =>
          backend.emit(const OpenChatEvent('ABC234'));

      Future<void> fromButton(WidgetTester tester, FakeBackend backend) =>
          tester.tap(find.byTooltip(S.chat));

      Brightness shown(WidgetTester tester, Type sheet) =>
          Theme.of(tester.element(find.byType(sheet))).brightness;

      for (final (name, open) in [
        ('its button', fromButton),
        ('a note', fromNote),
        ('a notice of the system', fromNotice),
      ]) {
        testWidgets('over the player, from $name', (tester) async {
          final backend = await playerOpen(tester);
          await open(tester, backend);
          await tester.pumpAndSettle();
          expect(shown(tester, ChatSheet), Brightness.dark);
        });
      }

      for (final (name, open) in [
        ('its button', fromButton),
        ('a note', fromNote),
        ('a notice of the system', fromNotice),
      ]) {
        testWidgets('over the page of the room, from $name', (tester) async {
          final (backend, _) = await roomWithChat(tester);
          await open(tester, backend);
          await tester.pumpAndSettle();
          expect(shown(tester, ChatSheet), Brightness.dark);
          // Words that name no colour of their own
          final chat = tester.element(find.byType(ChatSheet));
          expect(DefaultTextStyle.of(chat).style.color, Theme.of(chat).textTheme.bodyMedium!.color);
        });
      }

      testWidgets('with the pages it opens', (tester) async {
        await roomWithChat(tester);
        await tester.tap(find.byTooltip(S.chat));
        await tester.pumpAndSettle();
        showStickerStore(tester.element(find.byType(BackdropGroup).last)).ignore();
        await tester.pumpAndSettle();
        expect(shown(tester, StickerStorePage), Brightness.dark);
      });

      testWidgets('an invitation to another room is dark over the player too', (tester) async {
        final backend = await playerOpen(tester);
        backend.emit(const OpenChatEvent('K2A5RF'));
        await tester.pumpAndSettle();
        expect(shown(tester, GlassAlertDialog), Brightness.dark);
      });
    });

    testWidgets(
      'a chat with older messages asks for them at its top and shows them when they come',
      (tester) async {
        final (backend, _) = await pumpApp(tester);
        backend.emit(StateEvent(sampleRoom()));
        backend.emit(
          ChatEvent(
            room: 'ABC234',
            messages: [message(21, 'b', 'twenty-one'), message(22, 'me', 'twenty-two')],
            replace: true,
            more: true,
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip(S.chat));
        // The wheel at the top turns for as long as the page is awaited: no settling
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(backend.calls, contains('loadOlderChat 21'));
        expect(find.byKey(const ValueKey('chat-older')), findsOneWidget);

        backend.emit(
          ChatEvent(
            room: 'ABC234',
            messages: [message(20, 'b', 'twenty')],
            replace: false,
            older: true,
            more: false,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('twenty'), findsOneWidget);
        expect(find.byKey(const ValueKey('chat-older')), findsNothing);
      },
    );

    testWidgets(
      'a sealed chat without its key says how to get it, takes no words, and reads once the key is pasted',
      (tester) async {
        final (backend, _) = await pumpApp(tester);
        backend.emit(StateEvent(sampleRoom(encrypted: true)));
        backend.emit(
          ChatEvent(
            room: 'ABC234',
            messages: [
              ChatMessage(id: 1, by: 'b', name: 'Binh', text: '', at: 5, locked: true),
            ],
            replace: true,
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip(S.chat));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('chat-needs-key')), findsOneWidget);
        expect(find.byKey(const ValueKey('chat-field')), findsNothing);
        expect(find.byKey(const ValueKey('chat-encrypted')), findsOneWidget);

        // A link that is no link, one with no key in it, then the real one
        await tester.tap(find.text(S.encryptionPaste));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'hello');
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(find.text(S.encryptionNotALink), findsOneWidget);
        expect(backend.calls.where((c) => c.startsWith('setRoomSecret')), isEmpty);

        await tester.tap(find.text(S.encryptionPaste));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'https://x.example/join/ABC234#k=${'B' * 43}');
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(backend.calls, contains('setRoomSecret ABC234 ${'B' * 43}'));

        // The device now has the key: the chat opens, and a message that still cannot be read is marked
        backend.emit(StateEvent(sampleRoom(encrypted: true, encryptionKey: true)));
        backend.emit(
          ChatEvent(
            room: 'ABC234',
            messages: [
              ChatMessage(id: 1, by: 'b', name: 'Binh', text: '', at: 5, locked: true),
              message(2, 'b', 'readable now'),
            ],
            replace: true,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('chat-needs-key')), findsNothing);
        expect(find.byKey(const ValueKey('chat-field')), findsOneWidget);
        expect(find.text('readable now'), findsOneWidget);
        expect(find.text(S.chatLocked), findsOneWidget);
      },
    );

    testWidgets(
      'the owner turns encryption on from the room sheet after being told what it does, and the link then carries the key',
      (tester) async {
        final (backend, room) = await pumpApp(tester);
        backend.emit(
          StateEvent(
            sampleRoom(
              ownerId: 'me',
              members: const [
                Member(id: 'me', name: 'Anna', ready: true, owner: true),
                Member(id: 'b', name: 'Binh', ready: true),
              ],
            ),
          ),
        );
        backend.emit(history([message(1, 'b', 'hi there')]));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip(S.roomSettings));
        await tester.pumpAndSettle();
        expect(room.inviteLink('ABC234'), isNot(contains('#k=')));

        await tester.ensureVisible(find.byKey(const ValueKey('encryption-turn-on')));
        await tester.tap(find.byKey(const ValueKey('encryption-turn-on')));
        await tester.pumpAndSettle();
        expect(find.text(S.encryptionConfirmBody), findsOneWidget);
        expect(backend.calls, isNot(contains('enableEncryption')));
        await tester.tap(find.byKey(const ValueKey('encryption-confirm')));
        await tester.pumpAndSettle();
        expect(backend.calls, contains('enableEncryption'));
        expect(find.text(S.encryptionTurnedOn), findsOneWidget);

        // The room says it is sealed, and this device has the key it made: the link it shares has it in
        backend.emit(StateEvent(sampleRoom(ownerId: 'me', encrypted: true, encryptionKey: true)));
        await tester.pumpAndSettle();
        expect(room.inviteLink('ABC234'), endsWith('#k=${'S' * 43}'));
      },
    );

    testWidgets('a guest is not offered encryption, and is told when it is on', (tester) async {
      final (backend, _) = await pumpApp(tester);
      backend.emit(StateEvent(sampleRoom(ownerId: 'b')));
      backend.emit(history([message(1, 'b', 'hi there')]));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(S.roomSettings));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('encryption-card')), findsNothing);

      backend.emit(StateEvent(sampleRoom(ownerId: 'b', encrypted: true, encryptionKey: true)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('encryption-card')), findsOneWidget);
      expect(find.byKey(const ValueKey('encryption-turn-on')), findsNothing);
    });

    testWidgets('once encryption is on its row is dimmed and its switch is drawn faded', (tester) async {
      final (backend, _) = await pumpApp(tester);
      backend.emit(StateEvent(sampleRoom(ownerId: 'me', encrypted: true, encryptionKey: true)));
      backend.emit(history([message(1, 'b', 'hi there')]));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(S.roomSettings));
      await tester.pumpAndSettle();
      final on = find.byKey(const ValueKey('encryption-on'));
      await tester.ensureVisible(on);
      expect(tester.widget<GlassSwitch>(on).onChanged, isNull);
      final theme = Theme.of(tester.element(on)).switchTheme;
      final live = theme.trackColor!.resolve({WidgetState.selected})!;
      final faded = theme.trackColor!.resolve({WidgetState.selected, WidgetState.disabled})!;
      expect(faded.a, lessThan(live.a), reason: 'a switch that cannot be turned does not look like one that can');
      // The title of the row is in the colour of what cannot be touched
      final title = tester.widget<Text>(find.descendant(of: find.byKey(const ValueKey('encryption-card')), matching: find.text(S.encryptionTitle)));
      expect(title.style?.color, Palette.light.textTertiary);
    });

    testWidgets('an empty chat says so', (tester) async {
      final (backend, _) = await pumpApp(tester);
      backend.emit(StateEvent(sampleRoom()));
      backend.emit(history(const []));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(S.chat));
      await tester.pumpAndSettle();
      expect(find.text(S.chatEmpty), findsOneWidget);
    });

    testWidgets(
      'a long gap puts the time between messages, and a run of one person shows their name once',
      (tester) async {
        final (backend, _) = await pumpApp(tester);
        backend.emit(StateEvent(sampleRoom()));
        const start = 1790660600000;
        backend.emit(
          history([
            message(1, 'b', 'one', at: start),
            message(2, 'b', 'two', at: start + 60 * 1000),
            message(3, 'b', 'much later', at: start + 60 * 60 * 1000),
          ]),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip(S.chat));
        await tester.pumpAndSettle();
        final sheet = find.byType(ChatSheet);
        expect(
          find.descendant(of: sheet, matching: find.text('Binh')),
          findsNWidgets(2),
        );
      },
    );

    testWidgets(
      'the player offers the way to the emoji in a room with a chat, and theirs fly up and go',
      (tester) async {
        final backend = await openPlayer(tester);
        moving(tester);
        expect(find.byTooltip(S.reactMore), findsNothing);
        backend.emit(history(const []));
        await tester.pump();
        expect(find.byType(ReactionBar), findsNothing);
        expect(find.byTooltip(S.reactMore), findsOneWidget);

        // Somebody else's, with their name, three taps one after another
        backend.emit(const ReactionEvent('b', Reaction.laugh, 3));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(flying('😂'), 3);
        expect(find.text('Binh'), findsWidgets);

        // Then they are gone, and nothing keeps running
        await tester.pump(
          ReactionShower.flight + const Duration(milliseconds: 500),
        );
        expect(flying('😂'), 0);
      },
    );

    testWidgets(
      'the chat has the quick reactions, and a tap on one flies up and goes to the room',
      (tester) async {
        final backend = await openPlayer(tester);
        moving(tester);
        backend.emit(history(const []));
        await tester.pump();
        await tester.tap(find.byTooltip(S.chat));
        await tester.pumpAndSettle();
        for (final reaction in Reaction.quick) {
          expect(
            find.byKey(ValueKey('react-${reaction.name}')),
            findsOneWidget,
          );
        }
        expect(find.byKey(const ValueKey('react-guitar')), findsNothing);

        await tester.tap(find.byKey(const ValueKey('react-heart')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(flying('❤️'), greaterThan(0));
        await tester.pump(RoomController.reactionGathering);
        expect(backend.calls, contains('react heart 1'));
        await tester.pumpAndSettle();
      },
    );

    for (final (width, height) in [
      (360.0, 568.0),
      (375.0, 667.0),
      (360.0, 640.0),
      (393.0, 852.0),
    ]) {
      testWidgets('the player of a room with a chat fits ${width}x$height', (
        tester,
      ) async {
        final backend = await openPlayer(tester);
        tester.view.physicalSize = Size(width * 2, height * 2);
        backend.emit(history(const []));
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.takeException(), isNull);
        // Nothing of the controls is pushed off the screen or under another
        for (final tooltip in [S.chat, S.reactMore, S.lyrics, S.playOn]) {
          expect(
            find.byTooltip(tooltip).hitTestable(),
            findsOneWidget,
            reason: tooltip,
          );
        }
      });
    }

    testWidgets(
      'the chat stays below the island with the keyboard up, and a touch outside the field puts the keyboard away',
      (tester) async {
        // 393x852 with an island (59) at the top and a keyboard of 336 at the bottom
        final backend = await openPlayer(tester);
        tester.view.physicalSize = const Size(393 * 2, 852 * 2);
        tester.view.padding = const FakeViewPadding(
          top: 59 * 2,
          bottom: 34 * 2,
        );
        backend.emit(
          history([message(1, 'b', 'hello'), message(2, 'me', 'hi')]),
        );
        await tester.pump();
        await tester.tap(find.byTooltip(S.chat));
        await tester.pumpAndSettle();
        final sheet = find.byType(ChatSheet);

        await tester.tap(find.byKey(const ValueKey('chat-field')));
        tester.view.viewInsets = const FakeViewPadding(bottom: 336 * 2);
        await tester.pumpAndSettle();
        final typing = tester.getRect(sheet);
        expect(typing.top, greaterThanOrEqualTo(59));
        expect(
          tester.getRect(find.byKey(const ValueKey('chat-field'))).bottom,
          lessThanOrEqualTo(852 - 336),
        );
        expect(tester.testTextInput.isVisible, isTrue);

        // The head of the sheet is outside the field and the messages: the keyboard goes
        await tester.tap(find.text(S.chat).first);
        await tester.pumpAndSettle();
        expect(tester.testTextInput.isVisible, isFalse);
        addTearDown(tester.view.resetViewInsets);
        addTearDown(tester.view.resetPadding);
      },
    );

    testWidgets(
      'the keyboard stays up for a touch on a message, a drag of it sideways and a quick reaction, and goes for the space between messages',
      (tester) async {
        final (backend, _) = await roomWithChat(tester);
        backend.emit(
          history([message(1, 'b', 'hello'), message(2, 'me', 'hi')]),
        );
        await tester.pump();
        await tester.tap(find.byTooltip(S.chat));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('chat-field')));
        await tester.pumpAndSettle();
        expect(tester.testTextInput.isVisible, isTrue);

        // A touch on a message shows its time
        await tester.tap(find.text('hello'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('chat-message-time')), findsOneWidget);
        expect(tester.testTextInput.isVisible, isTrue);

        // Dragging it sideways answers it, with the keyboard still up
        await tester.drag(find.text('hello'), const Offset(120, 0));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('chat-reply-banner')), findsOneWidget);
        expect(tester.testTextInput.isVisible, isTrue);

        // A quick reaction goes while one writes
        await tester.tap(find.byKey(const ValueKey('react-heart')));
        await tester.pump();
        expect(tester.testTextInput.isVisible, isTrue);
        await tester.pump(const Duration(seconds: 1));

        // The space beside a message is a touch on the list itself
        final list = tester.getRect(
          find.descendant(of: find.byType(ChatSheet), matching: find.byType(ListView)),
        );
        await tester.tapAt(Offset(list.left + 2, list.top + 2));
        await tester.pumpAndSettle();
        expect(tester.testTextInput.isVisible, isFalse);
      },
    );

    testWidgets(
      'every emoji is a tap further, and picking one sends it and shows it flying',
      (tester) async {
        final backend = await openPlayer(tester);
        moving(tester);
        backend.emit(history(const []));
        await tester.pump();
        await tester.tap(find.byTooltip(S.reactMore));
        await tester.pumpAndSettle();
        expect(find.byType(EmojiPicker), findsOneWidget);

        // One the room has had by name goes by its name, so older apps show it too; and the sheet stays, to tap again
        await tester.tap(find.text('😍'));
        await tester.tap(find.text('😍'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(EmojiPicker), findsOneWidget);
        expect(flying('😍'), greaterThan(1));
        expect(backend.calls, contains('react love 2'));

        // Any other goes as itself
        await tester.tap(find.text('😀'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(EmojiPicker), findsOneWidget);
        expect(backend.calls, contains('react 😀 1'));

        // A touch outside puts it away
        await tester.tapAt(const Offset(200, 20));
        await tester.pumpAndSettle();
        expect(find.byType(EmojiPicker), findsNothing);
      },
    );

    for (final language in S.languages) {
      testWidgets('$language: every kind of emoji is there, and one is found by its English name', (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(language),
            supportedLocales: [Locale(language)],
            localizationsDelegates: flutterTexts,
            theme: buildTheme(Palette.light),
            home: Builder(
              builder: (context) => TextButton(onPressed: () => pickReaction(context), child: const Text('open')),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        final picker = tester.widget<EmojiPicker>(find.byType(EmojiPicker));
        expect(
          [for (final kind in picker.config.emojiSet!(Locale(language))) kind.category],
          unorderedEquals([...Category.values]..remove(Category.RECENT)),
        );

        await tester.tap(find.byType(SearchButton));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'pizza');
        await tester.pumpAndSettle();
        expect(find.text('🍕'), findsOneWidget);
      });
    }

    test(
      'a name or an emoji from the room is a reaction, and nothing else is',
      () {
        expect(Reaction.parse('guitar'), Reaction.guitar);
        for (final e in ['🍕', '👍🏽', '🇻🇳', '👨‍👩‍👧‍👦', '1️⃣', '❤️']) {
          expect(Reaction.parse(e)?.emoji, e);
        }
        for (final e in [
          'poop',
          '12',
          '#',
          'a🍕',
          '<b>🍕</b>',
          '',
          '🍕' * 17,
        ]) {
          expect(Reaction.parse(e), isNull, reason: e);
        }
        expect(Reaction.parse(null), isNull);
        // An emoji picked that has a name goes by it
        expect(Reaction.of('🎸').wire, 'guitar');
        expect(Reaction.of('🍕').wire, '🍕');
      },
    );

    test('the reactions that go by name are the names the room has had', () {
      // The same names as REACTIONS in server/src/protocol.ts
      expect(Reaction.named.map((r) => r.name), [
        'heart',
        'love',
        'kiss',
        'hug',
        'blush',
        'cool',
        'wink',
        'pleading',
        'laugh',
        'rofl',
        'grin',
        'wow',
        'mindblown',
        'think',
        'eyes',
        'sad',
        'cry',
        'skull',
        'sleepy',
        'fire',
        'clap',
        'raise',
        'party',
        'hundred',
        'sparkles',
        'rocket',
        'muscle',
        'thumbsup',
        'thumbsdown',
        'ok',
        'pray',
        'music',
        'dance',
        'headphones',
        'mic',
        'guitar',
        'drum',
        'speaker',
        'replay',
      ]);
      expect(
        Reaction.named.map((r) => r.emoji).toSet(),
        hasLength(Reaction.named.length),
      );
      expect(Reaction.quick.map((r) => r.name), [
        'heart',
        'fire',
        'laugh',
        'wow',
        'sad',
        'clap',
      ]);
    });

    testWidgets('reactions pile up only so far', (tester) async {
      final backend = await openPlayer(tester);
      moving(tester);
      backend.emit(history(const []));
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        backend.emit(const ReactionEvent('b', Reaction.fire, 10));
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1100));
      expect(flying('🔥'), ReactionShower.maxFlying);
      await tester.pump(ReactionShower.flight * 2);
      expect(flying('🔥'), 0);
    });

    testWidgets('outside a room the player has no reactions and no chat', (
      tester,
    ) async {
      final backend = await openPlayer(
        tester,
        snapshot: sampleRoom(local: true),
      );
      backend.emit(history(const []));
      await tester.pump();
      expect(find.byType(ReactionBar), findsNothing);
      expect(find.byTooltip(S.chat), findsNothing);
    });

    testWidgets(
      'a touch on the quote of an answer goes to the message it answers, far up, and a button goes back',
      (tester) async {
        final (backend, _) = await roomWithChat(tester);
        final messages = [
          for (var i = 1; i <= 60; i++) message(i, i.isEven ? 'me' : 'b', 'line $i'),
          ChatMessage(
            id: 61,
            by: 'me',
            name: 'Anna',
            text: 'the answer',
            at: 1790660600000 + 61000,
            reply: const ChatQuote(id: 2, by: 'me', name: 'Anna', text: 'quoted words'),
          ),
        ];
        backend.emit(history(messages));
        await tester.pump();
        await tester.tap(find.byTooltip(S.chat));
        await tester.pumpAndSettle();

        double arrow() => tester
            .widget<AnimatedOpacity>(
              find.ancestor(of: find.byKey(const ValueKey('chat-to-newest')), matching: find.byType(AnimatedOpacity)),
            )
            .opacity;
        // At the newest message there is no way down to offer, and the message answered is far out of sight
        expect(arrow(), 0);
        expect(find.text('line 2'), findsNothing);

        await tester.tap(find.byKey(const ValueKey('chat-quote')));
        await tester.pumpAndSettle();
        // The message answered is on screen, and lit for a moment
        expect(find.text('line 2'), findsOneWidget);
        expect(find.byKey(const ValueKey('chat-flash')), findsOneWidget);
        expect(find.text('the answer'), findsNothing);
        expect(arrow(), 1);
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('chat-flash')), findsNothing);

        // The arrow brings the newest back
        await tester.tap(find.byKey(const ValueKey('chat-to-newest')));
        await tester.pumpAndSettle();
        expect(find.text('the answer'), findsOneWidget);
        expect(arrow(), 0);
      },
    );
  });
}

Future<void> settle() => Future<void>.delayed(Duration.zero);

/// Reactions [emoji] in the air, leaving out the button that sends it.
int flying(String emoji) =>
    find.text(emoji).evaluate().length -
    find
        .descendant(of: find.byType(ReactionBar), matching: find.text(emoji))
        .evaluate()
        .length;

/// The app's tests run with animations turned off, which makes reactions over in a flash; these watch them fly.
void moving(WidgetTester tester) =>
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures();
