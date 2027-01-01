import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/chat_extra.dart';
import 'package:sapoche/data/log_line.dart' show LogLevel;
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/recap/recap_engine.dart';
import 'package:sapoche/data/recap/recap_party.dart';
import 'package:sapoche/data/recap/recap_report.dart';
import 'package:sapoche/data/recap/recap_rows.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/ui/recap/recap_party_page.dart';

import 'fake_backend.dart';
import 'pump_app.dart';

RecapCardArtist _a(String name, int minutes) => RecapCardArtist(key: name.toLowerCase(), name: name, minutes: minutes);

RecapCardExtra _card({
  int year = 2026,
  int minutes = 1000,
  List<RecapCardArtist>? top,
  int? newArtists = 10,
  int artistCount = 50,
  int night = 10,
  String? label = 'loyal',
}) => RecapCardExtra(
  year: year,
  minutes: minutes,
  days: 200,
  artistCount: artistCount,
  top: top ?? [_a('Hana', 600), _a('Kenji', 300), _a('Mina', 100)],
  newArtists: newArtists,
  nightPercent: night,
  age: 24,
  label: label,
  song: (videoId: 'dQw4w9WgXcQ', title: 'Never Gonna', artist: 'Rick'),
);

ChatMessage _msg(int id, String by, RecapCardExtra card, {String? name, int? at, bool locked = false, ChatDelivery delivery = ChatDelivery.sent}) => ChatMessage(
  id: id,
  by: by,
  name: name ?? by.toUpperCase(),
  text: card.standIn(name ?? by),
  at: at ?? 1790660600000 + id * 1000,
  x: locked ? null : card.toJson(),
  locked: locked,
  delivery: delivery,
);

void main() {
  tearDown(() => S.current = 'en');

  group('the card', () {
    test('goes to JSON and back as it was', () {
      final card = _card();
      final back = ChatExtra.of(_msg(1, 'a', card));
      expect(back, isA<RecapCardExtra>());
      final read = back! as RecapCardExtra;
      expect((read.year, read.minutes, read.days, read.artistCount, read.nightPercent, read.age, read.label), (2026, 1000, 200, 50, 10, 24, 'loyal'));
      expect(read.newArtists, 10);
      expect([for (final a in read.top) (a.key, a.name, a.minutes)], [('hana', 'Hana', 600), ('kenji', 'Kenji', 300), ('mina', 'Mina', 100)]);
      expect((read.song!.videoId, read.song!.title, read.song!.artist), ('dQw4w9WgXcQ', 'Never Gonna', 'Rick'));
      expect(read.toJson()['k'], 'recap');
    });

    test('has a kind of at most 8 lower-case letters, as a room asks of every kind', () {
      expect(RegExp(r'^[a-z]{1,8}$').hasMatch(RecapCardExtra.kind), isTrue);
    });

    test('keeps no more than 10 artists and cuts long names, so that the JSON stays far under 12 000 characters', () {
      final long = 'N' * 300;
      final card = _card(top: [for (var i = 0; i < 25; i++) RecapCardArtist(key: '$long$i', name: long, minutes: 100)]);
      final json = card.toJson();
      expect((json['top'] as List).length, 10);
      expect(jsonEncode(json).length, lessThan(3000));
      final read = RecapCardExtra.fromJson(jsonDecode(jsonEncode(json)) as Map<String, dynamic>);
      expect(read.top.length, 10);
      expect(read.top.first.name.length, RecapCardExtra.maxText);
    });

    test('from a friend with more is cut the same way (an old or hand-made card cannot grow the screen)', () {
      final read = RecapCardExtra.fromJson({
        'k': 'recap',
        'y': 2026,
        'min': 5,
        'top': [for (var i = 0; i < 40; i++) {'a': 'k$i', 'n': 'Name $i', 'm': 1}],
      });
      expect(read.top.length, 10);
    });

    test('clamps numbers that make no sense, and leaves a missing share out', () {
      final read = RecapCardExtra.fromJson({'k': 'recap', 'y': 2026, 'min': -5, 'd': 9999, 'ni': 400, 'nw': -1, 'top': [{'a': 'x', 'n': 'X', 'm': -3}]});
      expect(read.minutes, 0);
      expect(read.days, 366);
      expect(read.nightPercent, 100);
      expect(read.newArtists, isNull);
      expect(read.top.single.minutes, 0);
    });

    test('that is damaged is not a card: its words stand in for it', () {
      ChatMessage withX(Map<String, Object?> x) => ChatMessage(id: 1, by: 'a', name: 'A', text: '📊 Recap', at: 1, x: x);
      expect(ChatExtra.of(withX({'k': 'recap'})), isNull);
      expect(ChatExtra.of(withX({'k': 'recap', 'y': 1999})), isNull);
      expect(ChatExtra.of(withX({'k': 'recap', 'y': 'soon'})), isNull);
      expect(ChatExtra.of(withX({'k': 'recap', 'y': 2026, 'top': 'many'})), isNull);
      expect(ChatExtra.of(withX({'k': 'recap', 'y': 2026, 'top': [5]})), isNull);
    });

    test('a song that is not one of YouTube Music is shown but has no id', () {
      final read = RecapCardExtra.fromJson({'k': 'recap', 'y': 2026, 's': {'v': 'local:42', 'ti': 'On Phone', 'ar': 'P'}});
      expect(read.song!.videoId, isNull);
      expect(read.song!.title, 'On Phone');
    });

    test('shows words in both languages to apps that do not know it', () {
      expect(_card().standIn('Ann'), '📊 2026 Recap of Ann');
      S.current = 'vi';
      expect(_card().standIn('Ann'), '📊 Recap 2026 của Ann');
      expect(_card().standIn('A' * 100).length, lessThan(60));
    });
  });

  group('how alike two cards are', () {
    test('is 1 for the same listening and 0 for none in common', () {
      expect(RecapParty.similarity(_card(), _card()), closeTo(1, 1e-9));
      expect(RecapParty.similarity(_card(), _card(top: [_a('Zed', 500)])), 0);
    });

    test('goes by the minutes, not by who is in the list', () {
      final a = _card(top: [_a('Hana', 900), _a('Kenji', 100)]);
      final b = _card(top: [_a('Hana', 100), _a('Kenji', 900)]);
      final c = _card(top: [_a('Hana', 800), _a('Kenji', 200)]);
      expect(RecapParty.similarity(a, c), greaterThan(RecapParty.similarity(a, b)));
    });

    test('is 0 for a card with no minutes', () {
      expect(RecapParty.similarity(_card(top: const []), _card()), 0);
    });
  });

  group('the room', () {
    test('has nothing without a card', () {
      expect(RecapParty.from(const [], me: 'a'), isNull);
      expect(RecapParty.from([ChatMessage(id: 1, by: 'a', name: 'A', text: 'hi', at: 1)]), isNull);
    });

    test('puts the friends in the order of their minutes, and the newest card of each', () {
      final party = RecapParty.from([
        _msg(1, 'a', _card(minutes: 500), name: 'Ann', at: 100),
        _msg(2, 'b', _card(minutes: 900), name: 'Binh', at: 200),
        _msg(3, 'a', _card(minutes: 1200), name: 'Ann', at: 300),
        // An older card that arrives later in the list (a page of older messages) does not win
        _msg(4, 'a', _card(minutes: 50), name: 'Ann', at: 50),
      ], me: 'b')!;
      expect([for (final m in party.members) (m.name, m.card.minutes)], [('Ann', 1200), ('Binh', 900)]);
      expect(party.members.last.isMe, isTrue);
      expect(party.includesMe, isTrue);
      expect(party.comparable, isTrue);
    });

    test('leaves out what cannot be read, what did not arrive, other kinds and the other years', () {
      final party = RecapParty.from([
        _msg(1, 'a', _card(), name: 'Ann'),
        _msg(2, 'b', _card(), name: 'Binh', locked: true),
        _msg(3, 'c', _card(), name: 'Chi', delivery: ChatDelivery.failed),
        _msg(4, 'd', _card(year: 2025), name: 'Dung'),
        ChatMessage(id: 5, by: 'e', name: 'Em', text: '🙂', at: 5, x: const {'k': 'stk', 'p': 'a', 's': 'b', 'e': '🙂'}),
      ], me: 'a')!;
      expect([for (final m in party.members) m.name], ['Ann']);
      expect(party.year, 2026);
      expect(party.comparable, isFalse);
    });

    test('shows the latest year with a card, or the year asked', () {
      final messages = [_msg(1, 'a', _card(year: 2025), name: 'Ann'), _msg(2, 'b', _card(year: 2026), name: 'Binh')];
      expect(RecapParty.from(messages)!.year, 2026);
      expect(RecapParty.from(messages, year: 2025)!.members.single.name, 'Ann');
      expect(RecapParty.from(messages, year: 2024), isNull);
    });

    test('a friend that sent two cards for two years is in both years', () {
      final messages = [_msg(1, 'a', _card(year: 2025, minutes: 10), name: 'Ann'), _msg(2, 'a', _card(year: 2026, minutes: 20), name: 'Ann')];
      expect(RecapParty.from(messages, year: 2025)!.members.single.card.minutes, 10);
      expect(RecapParty.from(messages, year: 2026)!.members.single.card.minutes, 20);
    });

    test('tells who explored most and who was up latest, and nobody when nobody was', () {
      final party = RecapParty.from([
        _msg(1, 'a', _card(newArtists: 5, artistCount: 50, night: 5), name: 'Ann'),
        _msg(2, 'b', _card(newArtists: 30, artistCount: 60, night: 40), name: 'Binh'),
        _msg(3, 'c', _card(newArtists: null, night: 15), name: 'Chi'),
      ])!;
      expect(party.explorer!.name, 'Binh');
      expect(party.nightOwl!.name, 'Binh');
      final none = RecapParty.from([
        _msg(1, 'a', _card(newArtists: 0, night: 0), name: 'Ann'),
        _msg(2, 'b', _card(newArtists: null, night: 0), name: 'Binh'),
      ])!;
      expect(none.explorer, isNull);
      expect(none.nightOwl, isNull);
    });

    test('lists the artists that more than one friend has, the most shared first', () {
      final party = RecapParty.from([
        _msg(1, 'a', _card(top: [_a('Hana', 600), _a('Kenji', 300), _a('Solo', 50)]), name: 'Ann'),
        _msg(2, 'b', _card(top: [_a('Hana', 200), _a('Kenji', 100)]), name: 'Binh'),
        _msg(3, 'c', _card(top: [_a('Hana', 100)]), name: 'Chi'),
      ])!;
      expect([for (final s in party.shared) (s.name, s.members, s.minutes)], [('Hana', 3, 900), ('Kenji', 2, 400)]);
    });

    test('finds the closest two, and the closest to this person', () {
      final party = RecapParty.from([
        _msg(1, 'a', _card(top: [_a('Hana', 900), _a('Kenji', 100)]), name: 'Ann'),
        _msg(2, 'b', _card(top: [_a('Hana', 800), _a('Kenji', 200)]), name: 'Binh'),
        _msg(3, 'c', _card(top: [_a('Kenji', 900), _a('Zed', 100)]), name: 'Chi'),
      ], me: 'c')!;
      expect({party.closest!.a.name, party.closest!.b.name}, {'Ann', 'Binh'});
      expect(party.closest!.percent, greaterThan(90));
      expect(party.twin!.other(party.members.firstWhere((m) => m.isMe))!.name, anyOf('Ann', 'Binh'));
    });

    test('has no twin for a person who put no card in, or who shares nothing', () {
      final cards = [
        _msg(1, 'a', _card(top: [_a('Hana', 900)]), name: 'Ann'),
        _msg(2, 'b', _card(top: [_a('Hana', 800)]), name: 'Binh'),
      ];
      expect(RecapParty.from(cards, me: 'x')!.twin, isNull);
      expect(RecapParty.from(cards, me: 'x')!.includesMe, isFalse);
      final apart = RecapParty.from([cards.first, _msg(3, 'c', _card(top: [_a('Zed', 5)]), name: 'Chi')], me: 'c')!;
      expect(apart.twin, isNull);
      expect(apart.closest, isNull);
    });
  });

  group('the card of a report', () {
    test('holds what the report says, and the top ten', () {
      final tracks = [for (var i = 0; i < 40; i++) Track(videoId: 'v${i.toString().padLeft(10, '0')}', title: 'Tune $i', artist: 'Artist ${i % 12}', durMs: 200000, year: '${1990 + i}')];
      final rows = RecapRows(
        days: [for (var i = 0; i < 40; i++) RecapDay(day: '2026-03-${(i % 28 + 1).toString().padLeft(2, '0')}', videoId: tracks[i].videoId, plays: 1 + i % 3, ms: (200 + i) * 1000, roomMs: 0, firstAt: 1000 + i)],
        hours: [RecapHour(day: '2026-03-01', hour: 23, ms: 600000), RecapHour(day: '2026-03-01', hour: 12, ms: 1800000)],
        tracks: {for (final t in tracks) t.videoId: t},
        exactSince: 1,
      );
      final report = RecapEngine.compute(rows, RecapRange.year(2026), thisYear: 2026, hidden: (_) => false);
      final card = RecapParty.cardOf(report, 2026);
      expect(card.year, 2026);
      expect(card.minutes, (report.totalMs / 60000).round());
      expect(card.days, report.byDay.length);
      expect(card.artistCount, report.artistCount);
      expect(card.top.length, 10);
      expect(card.top.first.name, report.topArtists.first.name);
      expect(card.nightPercent, 25);
      expect(card.song!.title, report.topSongs.first.track.title);
      expect(jsonEncode(card.toJson()).length, lessThan(3000));
    });

    test('says nothing about new artists where there is no earlier year to tell by', () {
      final card = RecapParty.cardOf(RecapReport.empty(RecapRange.year(2026)), 2026);
      expect(card.newArtists, isNull);
      expect(card.song, isNull);
      expect(card.nightPercent, 0);
    });

    test('the year to offer is this one, and the one before in the first half of January', () {
      expect(recapPartyYear(DateTime(2026, 12, 4)), 2026);
      expect(recapPartyYear(DateTime(2027, 1, 15)), 2026);
      expect(recapPartyYear(DateTime(2027, 1, 16)), 2027);
      expect(recapPartyYear(DateTime(2026, 6, 1)), 2026);
    });
  });

  group('in the app', () {
    final year = recapPartyYear(DateTime.now());

    RoomSnapshot room() => const RoomSnapshot(
      room: 'ABC234',
      link: Link.connected,
      you: 'me',
      members: [Member(id: 'me', name: 'Anna', ready: true), Member(id: 'b', name: 'Binh', ready: true), Member(id: 'c', name: 'Chi', ready: true)],
    );

    ChatEvent history(List<ChatMessage> messages) => ChatEvent(room: 'ABC234', messages: messages, replace: true);

    /// 40 songs on the first of January of this year, and of the one a card is about, which in early January is the year before:
    /// past the bar.
    RecapRows rows({int count = 40}) {
      final tracks = [for (var i = 0; i < count; i++) Track(videoId: 'v${i.toString().padLeft(10, '0')}', title: 'Tune $i', artist: 'Artist ${i % 8}', durMs: 200000)];
      return RecapRows(
        days: [
          for (final y in {year, DateTime.now().year})
            for (final t in tracks) RecapDay(day: '$y-01-01', videoId: t.videoId, plays: 1, ms: 200000, roomMs: 0, firstAt: 1000),
        ],
        tracks: {for (final t in tracks) t.videoId: t},
        exactSince: 1,
      );
    }

    Future<FakeBackend> chat(WidgetTester tester, List<ChatMessage> messages, {RecapRows? data, String language = 'en'}) async {
      final (backend, _) = await pumpApp(tester, prepare: (b) => b.recap = data ?? rows());
      S.current = language;
      backend.emit(StateEvent(room()));
      backend.emit(history(messages));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(S.chat));
      await tester.pumpAndSettle();
      return backend;
    }

    final friends = [
      _msg(1, 'b', _card(year: year, minutes: 3000, top: [_a('Hana', 900), _a('Kenji', 100)], night: 30), name: 'Binh'),
      _msg(2, 'c', _card(year: year, minutes: 1200, top: [_a('Hana', 500), _a('Mina', 200)], newArtists: 40, night: 5), name: 'Chi'),
    ];

    testWidgets('a friend\'s Recap is a card in the chat, not the words that stand in for it', (tester) async {
      await chat(tester, friends);
      expect(find.byKey(const ValueKey('recap-card')), findsNWidgets(2));
      expect(find.text(S.recapPartyTitle(year)), findsNWidgets(2));
      expect(find.textContaining('Recap of Binh'), findsNothing);
      expect(find.textContaining('Hana · Kenji'), findsOneWidget);
    });

    testWidgets('is read by a screen reader as one thing with its words, and the room can be opened from it', (tester) async {
      final handle = tester.ensureSemantics();
      await chat(tester, [friends.first]);
      final node = tester.getSemantics(find.byKey(const ValueKey('recap-card')));
      expect(node.label, contains(S.recapPartyTitle(year)));
      expect(node.label, contains('Hana'));
      expect(node.getSemanticsData().customSemanticsActionIds, isNotEmpty);
      handle.dispose();
    });

    testWidgets('a card of a sealed room that cannot be read is the locked line, not a card', (tester) async {
      await chat(tester, [_msg(1, 'b', _card(year: year), name: 'Binh', locked: true)]);
      expect(find.byKey(const ValueKey('recap-card')), findsNothing);
      expect(find.text(S.chatLocked), findsOneWidget);
    });

    testWidgets('touching it opens the Recap of the room: the order, who explored, who was up late, and what is shared', (tester) async {
      await chat(tester, friends);
      await tester.tap(find.byKey(const ValueKey('recap-card')).first);
      await tester.pumpAndSettle();
      expect(find.byType(RecapPartyScreen), findsOneWidget);
      expect(find.text(S.recapPartyBoard), findsOneWidget);
      // Binh has the most minutes
      final binh = tester.getTopLeft(find.byKey(const ValueKey('party-member-b')).first).dy;
      final chi = tester.getTopLeft(find.byKey(const ValueKey('party-member-c')).first).dy;
      expect(binh, lessThan(chi));
      expect(find.text(S.recapPartyExplorer), findsOneWidget);
      expect(find.text(S.recapPartyNight), findsOneWidget);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('party-shared-hana')), 300);
      expect(find.byKey(const ValueKey('party-shared-hana')), findsOneWidget);
      expect(find.byKey(const ValueKey('party-pair')), findsOneWidget);
      // This person has not put a card in: asked to
      await tester.scrollUntilVisible(find.text(S.recapPartyJoin), 300);
      expect(find.text(S.recapPartyJoin), findsOneWidget);
    });

    testWidgets('adding this person\'s Recap puts a card in the chat that apps that do not know it read as words', (tester) async {
      final backend = await chat(tester, friends);
      await tester.tap(find.byKey(const ValueKey('recap-card')).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('recap-party-add')));
      await tester.pumpAndSettle();
      final sent = backend.lastExtra!;
      expect(sent['k'], 'recap');
      expect(sent['y'], year);
      expect((sent['top'] as List).length, lessThanOrEqualTo(10));
      expect(backend.calls.any((c) => c.startsWith('sendChat 📊') && c.contains('Anna')), isTrue);
      expect(find.text(S.recapPartyAdded), findsOneWidget);
      // The room does not confirm it here: the wait for it ends
      await tester.pump(const Duration(seconds: 11));
    });

    testWidgets('the diary says that a card went in and that the room was opened, and names nobody and nothing they listened to', (tester) async {
      final lines = <String>[];
      AppLog.attach((line, {String tag = '', LogLevel? level}) async => lines.add('$tag $line'));
      await chat(tester, friends);
      await tester.tap(find.byKey(const ValueKey('recap-card')).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('recap-party-add')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 11));
      final mine = lines.where((l) => l.startsWith('recap ')).toList();
      expect(mine.any((l) => l.contains('party opened: year=$year members=2')), isTrue);
      expect(mine.any((l) => l.contains('party card put in the room: year=$year artists=')), isTrue);
      final all = mine.join('\n');
      for (final secret in ['Binh', 'Chi', 'Anna', 'Hana', 'Kenji', 'Mina', 'ABC234', 'Never Gonna', 'Rick']) {
        expect(all.contains(secret), isFalse, reason: secret);
      }
    });

    testWidgets('a Recap below the bar is not sent, and the person is told why', (tester) async {
      final backend = await chat(tester, friends, data: rows(count: 5));
      await tester.tap(find.byKey(const ValueKey('recap-card')).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('recap-party-add')));
      await tester.pumpAndSettle();
      expect(backend.lastExtra, isNull);
      expect(find.text(S.recapBelowBar), findsOneWidget);
    });

    testWidgets('says it in Vietnamese', (tester) async {
      await chat(tester, friends, language: 'vi');
      await tester.tap(find.byKey(const ValueKey('recap-card')).first);
      await tester.pumpAndSettle();
      expect(find.text('Recap cả phòng'), findsOneWidget);
      expect(find.text('Góp Recap $year của tôi vào phòng'), findsOneWidget);
    });

    testWidgets('after this person adds theirs, they are in the order and have a twin', (tester) async {
      final mine = _msg(3, 'me', _card(year: year, minutes: 2000, top: [_a('Hana', 700), _a('Mina', 300)]), name: 'Anna');
      await chat(tester, [...friends, mine]);
      await tester.tap(find.byKey(const ValueKey('recap-card')).first);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('party-member-me')), findsOneWidget);
      expect(find.text(S.recapPartyYou), findsWidgets);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('party-twin')), 300);
      expect(find.byKey(const ValueKey('party-twin')), findsOneWidget);
      expect(find.text(S.recapPartyJoin), findsNothing);
    });

    testWidgets('one card is shown with a line that asks for a friend\'s, not comparisons of one', (tester) async {
      await chat(tester, [friends.first]);
      await tester.tap(find.byKey(const ValueKey('recap-card')).first);
      await tester.pumpAndSettle();
      expect(find.text(S.recapPartyNeedTwo), findsOneWidget);
      expect(find.text(S.recapPartyExplorer), findsNothing);
    });

    testWidgets('the Recap page offers it in a room, and not outside one', (tester) async {
      final (backend, _) = await pumpApp(tester, listen: false, prepare: (b) => b.recap = rows());
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(411, 914);
      addTearDown(tester.view.resetPhysicalSize);
      backend.emit(const StateEvent(RoomSnapshot()));
      backend.emit(const LibraryEvent());
      await tester.pumpAndSettle();
      await tester.tap(find.text(S.tabLibrary).last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('recap-row')));
      await tester.pumpAndSettle();
      final list = find.descendant(of: find.byType(Scaffold).last, matching: find.byType(Scrollable)).first;
      await tester.drag(list, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('recap-party')), findsNothing);

      backend.emit(StateEvent(room()));
      backend.emit(history(friends));
      await tester.pumpAndSettle();
      await tester.drag(list, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('recap-party-add')), findsOneWidget);
      expect(find.byKey(const ValueKey('recap-party-open')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('recap-party-add')));
      await tester.pumpAndSettle();
      expect(backend.lastExtra!['k'], 'recap');
      await tester.pump(const Duration(seconds: 11));
    });
  });
}
