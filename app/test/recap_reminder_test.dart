import 'package:sapoche/ui/widgets/liquid/glass_switch.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/log_line.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/music_models.dart' show BlockedItem;
import 'package:sapoche/data/recap/recap_reminder.dart';
import 'package:sapoche/data/recap/recap_rows.dart';
import 'package:sapoche/data/room_controller.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/ui/recap/recap_page.dart' show RecapScreen;

import 'fake_backend.dart';
import 'pump_app.dart';

RecapRows _rows(int year, {int songs = 40, int artists = 8}) {
  final tracks = [
    for (var i = 0; i < songs; i++)
      Track(videoId: 'v${i.toString().padLeft(10, '0')}', title: 'Tune $i', artist: 'Artist ${i % artists}', durMs: 200000, year: '${1995 + i}'),
  ];
  return RecapRows(
    days: [
      for (var i = 0; i < songs; i++)
        RecapDay(day: '$year-01-${(i % 28 + 1).toString().padLeft(2, '0')}', videoId: tracks[i].videoId, plays: 2, ms: (200 + i) * 1000, roomMs: 0, firstAt: 1000 + i),
    ],
    tracks: {for (final t in tracks) t.videoId: t},
    exactSince: 1,
  );
}

class _Store implements RecapReminderStore {
  bool on = true;
  int? done;
  String? plan;
  Object? failWrites;

  @override
  Future<bool> readOn() async => on;

  @override
  Future<void> writeOn(bool value) async {
    if (failWrites != null) throw failWrites!;
    on = value;
  }

  @override
  Future<({int? done, String? plan})> readState() async => (done: done, plan: plan);

  @override
  Future<void> writeState({int? done, String? plan}) async {
    if (failWrites != null) throw failWrites!;
    this.done = done;
    this.plan = plan;
  }
}

typedef _Call = ({int? at, String title, String body, bool ask});

/// The phone, as the reminder asks it.
class _Phone {
  final calls = <_Call>[];
  NoticePermission answer = NoticePermission.granted;
  Object? fail;
  Completer<void>? hold;

  /// What the phone holds now: the last call that gave a time.
  _Call? get held => calls.isEmpty || calls.last.at == null ? null : calls.last;

  Future<NoticePermission> call({int? at, String title = '', String body = '', bool ask = false}) async {
    calls.add((at: at, title: title, body: body, ask: ask));
    await hold?.future;
    if (fail != null) throw fail!;
    return answer;
  }
}

void main() {
  late List<String> lines;
  late _Phone phone;
  late _Store store;
  late DateTime clock;
  late RecapRows rows;
  late int reads;
  late List<BlockedItem> blocked;
  var supported = true;

  setUp(() {
    lines = [];
    AppLog.attach((line, {String tag = '', LogLevel? level}) async => lines.add('${level?.name ?? ''} $tag $line'));
    phone = _Phone();
    store = _Store();
    clock = DateTime(2026, 3, 10, 12);
    rows = _rows(2026);
    reads = 0;
    blocked = [];
    supported = true;
  });

  tearDown(() => S.current = 'en');

  RecapReminder make({Duration gap = const Duration(hours: 20)}) => RecapReminder(
    backend: phone.call,
    rows: () async {
      reads++;
      return rows;
    },
    blocked: () => blocked,
    store: store,
    supported: () => supported,
    now: () => clock,
    checkGap: gap,
  );

  group('the day the notice comes', () {
    DateTime? at(DateTime now, {int? done}) => RecapReminderPlan.next(now, doneYear: done)?.at;

    test('is 1 December at 10:00 of this year, from any day before it', () {
      for (final now in [DateTime(2026, 1, 1), DateTime(2026, 3, 10, 12), DateTime(2026, 11, 30, 23, 59), DateTime(2026, 12, 1, 9, 59)]) {
        expect(at(now), DateTime(2026, 12, 1, 10), reason: '$now');
      }
    });

    test('is the next 10:00 at least an hour away when 1 December is behind', () {
      expect(at(DateTime(2026, 12, 1, 10)), DateTime(2026, 12, 2, 10));
      expect(at(DateTime(2026, 12, 4, 22)), DateTime(2026, 12, 5, 10));
      expect(at(DateTime(2026, 12, 4, 9, 30)), DateTime(2026, 12, 5, 10));
      expect(at(DateTime(2026, 12, 4, 8, 30)), DateTime(2026, 12, 4, 10));
      expect(at(DateTime(2026, 12, 30, 23)), DateTime(2026, 12, 31, 10));
    });

    test('is none once the year is over, for the Recap of a year is no news in January', () {
      expect(at(DateTime(2026, 12, 31, 10)), isNull);
      expect(at(DateTime(2026, 12, 31, 23, 59)), isNull);
    });

    test('is none for a year that was told or opened, and comes again the year after', () {
      expect(at(DateTime(2026, 12, 4), done: 2026), isNull);
      expect(at(DateTime(2026, 3, 10), done: 2026), isNull);
      expect(at(DateTime(2027, 1, 3), done: 2026), DateTime(2027, 12, 1, 10));
    });

    test('counts the days of the person’s calendar, with the clocks that change', () {
      // 10:00 on the wall, whatever the zone does between now and then
      final plan = RecapReminderPlan.next(DateTime(2026, 3, 10, 12))!;
      expect(plan.at.hour, 10);
      expect(plan.at.minute, 0);
      expect(plan.year, 2026);
    });
  });

  group('the notice on the phone', () {
    test('is held for 1 December with the words of the language of the app, when there is enough to tell', () async {
      final reminder = make();
      await reminder.reconcile();
      final held = phone.held!;
      expect(DateTime.fromMillisecondsSinceEpoch(held.at!), DateTime(2026, 12, 1, 10));
      expect(held.title, S.recapReminderTitle(2026));
      expect(held.body, S.recapReminderBody);
      expect(held.ask, isFalse);
      expect(reminder.permission, NoticePermission.granted);
      expect(store.plan, startsWith('2026|'));
    });

    test('is held in Vietnamese when the app is', () async {
      S.current = 'vi';
      await make().reconcile();
      expect(phone.held!.title, 'Nhìn lại 2026 của bạn đã sẵn sàng');
    });

    test('is not set when there is not enough to tell: 30 songs and 5 artists is the bar', () async {
      rows = _rows(2026, songs: 20);
      await make().reconcile();
      expect(phone.calls, isEmpty);
      rows = _rows(2026, artists: 4);
      await make().reconcile(force: true);
      expect(phone.calls, isEmpty);
    });

    test('is not set from the listening of another year', () async {
      rows = _rows(2025);
      await make().reconcile();
      expect(phone.calls, isEmpty);
    });

    test('counts what the person hid as the page does: hidden songs only stay out of the lists', () async {
      blocked = [for (var i = 0; i < 8; i++) BlockedItem(kind: 'artist', key: 'artist $i', label: 'Artist $i')];
      await make().reconcile();
      expect(phone.held, isNotNull);
    });

    test('is not set where the phone cannot hold one', () async {
      supported = false;
      final reminder = make();
      await reminder.reconcile();
      await reminder.setOn(true);
      await reminder.appMoved(resumed: false);
      expect(phone.calls, isEmpty);
      expect(reads, 0);
    });

    test('is asked of the phone once, not each time the app goes away', () async {
      final reminder = make();
      await reminder.reconcile();
      await reminder.reconcile();
      await reminder.appMoved(resumed: false);
      clock = clock.add(const Duration(days: 3));
      await reminder.appMoved(resumed: false);
      expect(phone.calls, hasLength(1));
    });

    test('is moved when the words change, as the person changes the language', () async {
      final reminder = make();
      await reminder.reconcile();
      S.current = 'vi';
      await reminder.reconcile();
      expect(phone.calls, hasLength(2));
      expect(phone.held!.title, S.recapReminderTitle(2026));
    });

    test('is taken back when the statistics were cleared', () async {
      final reminder = make();
      await reminder.reconcile();
      rows = const RecapRows();
      await reminder.changed();
      expect(phone.calls.last.at, isNull);
      expect(store.plan, isNull);
      expect(lines.any((l) => l.contains('taken back')), isTrue);
    });

    test('is set when what was missing comes in, as a backup file does', () async {
      rows = _rows(2026, songs: 10);
      final reminder = make();
      await reminder.reconcile();
      expect(phone.calls, isEmpty);
      rows = _rows(2026);
      await reminder.changed();
      expect(phone.held, isNotNull);
    });

    test('keeps what was found for a day, so that the work is not done each time the app is left', () async {
      final reminder = make();
      rows = _rows(2026, songs: 5);
      await reminder.appMoved(resumed: false);
      await reminder.appMoved(resumed: false);
      await reminder.appMoved(resumed: false);
      expect(reads, 1);
      clock = clock.add(const Duration(hours: 21));
      await reminder.appMoved(resumed: false);
      expect(reads, 2);
    });

    test('is not looked at again on coming back to the front within the day, but is on leaving', () async {
      final reminder = make();
      await reminder.appMoved(resumed: false);
      expect(reads, 1);
      await reminder.appMoved(resumed: true);
      expect(reads, 1);
      clock = clock.add(const Duration(hours: 21));
      await reminder.appMoved(resumed: true);
      expect(reads, 2);
    });

    test('is one, whatever the number of looks that come at the same time', () async {
      phone.hold = Completer();
      final reminder = make();
      final first = reminder.reconcile();
      final second = reminder.reconcile();
      final third = reminder.changed();
      await Future<void>.delayed(Duration.zero);
      phone.hold!.complete();
      await Future.wait([first, second, third]);
      // The first, and one more for what came during it: never three at once
      expect(phone.calls.length, lessThanOrEqualTo(2));
      expect(phone.held!.at, DateTime(2026, 12, 1, 10).millisecondsSinceEpoch);
    });
  });

  group('the switch', () {
    test('is on until the person turns it off, and turned off takes the notice back', () async {
      final reminder = make();
      await reminder.load();
      expect(reminder.on, isTrue);
      await reminder.reconcile();
      expect(phone.held, isNotNull);
      await reminder.setOn(false);
      expect(reminder.on, isFalse);
      expect(store.on, isFalse);
      expect(phone.held, isNull);
      expect(phone.calls.last.at, isNull);
      final before = phone.calls.length;
      await reminder.appMoved(resumed: false);
      expect(phone.calls.length, before, reason: 'off stays off');
    });

    test('stays off after the app is closed and opened again', () async {
      await make().setOn(false);
      final again = make();
      await again.reconcile();
      expect(again.on, isFalse);
      expect(phone.held, isNull);
    });

    test('turned on asks the phone’s leave even when there is nothing to tell yet', () async {
      rows = _rows(2026, songs: 3);
      store.on = false;
      final reminder = make();
      await reminder.setOn(true);
      expect(phone.calls.single.ask, isTrue);
      expect(phone.calls.single.at, isNull);
      expect(reminder.permission, NoticePermission.granted);
      // The notice is set when there is enough
      rows = _rows(2026);
      await reminder.changed();
      expect(phone.held, isNotNull);
    });

    test('turned on and refused by the phone is said so, and the notice is still held for when the person allows', () async {
      phone.answer = NoticePermission.denied;
      final reminder = make();
      await reminder.setOn(true);
      expect(reminder.permission, NoticePermission.denied);
      expect(reminder.active, isFalse);
      expect(phone.held, isNotNull);
      expect(lines.any((l) => l.startsWith('warn recap') && l.contains('does not let the app show notifications')), isTrue);
    });
  });

  group('the Recap that was told', () {
    test('is not told again: once the time came it is done for the year, the next day too and after a restart', () async {
      final reminder = make();
      await reminder.reconcile();
      clock = DateTime(2026, 12, 1, 10, 5);
      await reminder.reconcile(force: true);
      final calls = phone.calls.length;
      expect(store.done, 2026);
      expect(store.plan, isNull);
      clock = DateTime(2026, 12, 2, 12);
      await reminder.reconcile(force: true);
      await make().reconcile(force: true);
      expect(phone.calls.length, calls, reason: 'nothing more is set for this year');
    });

    test('is not told when the person opened the Recap in December before its time', () async {
      clock = DateTime(2026, 12, 4, 20);
      final reminder = make();
      await reminder.reconcile();
      expect(phone.held!.at, DateTime(2026, 12, 5, 10).millisecondsSinceEpoch);
      await reminder.pageOpened();
      expect(phone.calls.last.at, isNull);
      expect(store.done, 2026);
      await reminder.reconcile(force: true);
      expect(phone.calls.last.at, isNull);
      expect(lines.any((l) => l.contains('was opened')), isTrue);
    });

    test('is told when the person looked at the page in March, which is not the Recap of the year', () async {
      final reminder = make();
      await reminder.reconcile();
      await reminder.pageOpened();
      expect(phone.held, isNotNull);
      expect(store.done, isNull);
    });

    test('is told late, on the next morning, when the app came after 1 December', () async {
      clock = DateTime(2026, 12, 4, 22);
      await make().reconcile();
      expect(phone.held!.at, DateTime(2026, 12, 5, 10).millisecondsSinceEpoch);
    });

    test('has nothing to tell in a new year before the person listened in it', () async {
      store.done = 2026;
      clock = DateTime(2027, 1, 3, 12);
      await make().reconcile();
      expect(phone.calls, isEmpty, reason: 'the rows are of 2026');
      rows = _rows(2027);
      await make().reconcile(force: true);
      expect(DateTime.fromMillisecondsSinceEpoch(phone.held!.at!), DateTime(2027, 12, 1, 10));
    });
  });

  group('when something breaks', () {
    test('the phone failing is a line in the log and nothing else, and the next look tries again', () async {
      phone.fail = StateError('no way');
      final reminder = make();
      await reminder.reconcile();
      expect(lines.any((l) => l.startsWith('warn recap') && l.contains('could not set it')), isTrue);
      phone.fail = null;
      await reminder.reconcile(force: true);
      expect(phone.held, isNotNull);
    });

    test('the rows failing to read is a line in the log', () async {
      final reminder = RecapReminder(
        backend: phone.call,
        rows: () async => throw StateError('rows'),
        blocked: () => blocked,
        store: store,
        supported: () => true,
        now: () => clock,
      );
      await reminder.reconcile();
      expect(phone.calls, isEmpty);
      expect(lines.any((l) => l.startsWith('warn recap') && l.contains('could not set it')), isTrue);
    });

    test('what is kept failing to be written does not stop the notice', () async {
      store.failWrites = StateError('disk');
      await make().reconcile();
      expect(phone.held, isNotNull);
      expect(lines.any((l) => l.contains('could not keep its state')), isTrue);
    });
  });

  group('the diary', () {
    test('tells what was set and why it was taken back, and nothing of the songs, the artists or the person', () async {
      final reminder = make();
      await reminder.reconcile();
      rows = const RecapRows();
      await reminder.changed();
      await reminder.setOn(false);
      final text = lines.join('\n');
      expect(text, contains('recap reminder: set for 2026'));
      expect(text, contains('taken back'));
      expect(text, contains('switch off'));
      for (final secret in ['Artist', 'Tune', 'v0000000']) {
        expect(text, isNot(contains(secret)));
      }
    });
  });

  group('the Settings', () {
    NotificationInfo info({NoticePermission permission = NoticePermission.undecided, bool recap = true}) =>
        NotificationInfo(supported: true, permission: permission, recapSupported: recap);

    RecapReminder onPhone(FakeBackend backend, RoomController room) => RecapReminder(
      backend: backend.recapReminder,
      rows: () async => rows,
      blocked: () => const [],
      store: store,
      supported: () => room.notificationInfo.recapSupported,
      now: () => clock,
    );

    testWidgets('have the switch where the phone can hold a notice, off until the phone allows', (tester) async {
      await pumpApp(tester, prepare: (b) => b.noticeInfo = info(), recapReminder: onPhone);
      await openTopic(tester, 'notices');
      final tile = tester.widget<GlassSwitchTile>(find.byKey(const ValueKey('notices-recap')));
      expect(tile.value, isFalse, reason: 'not asked yet: nothing would be shown');
      expect(find.text(S.recapReminderSwitch), findsOneWidget);
      expect(find.text(S.recapReminderHelp), findsOneWidget);
    });

    testWidgets('are on when the phone already allows notices', (tester) async {
      await pumpApp(tester, prepare: (b) => b.noticeInfo = info(permission: NoticePermission.granted), recapReminder: onPhone);
      await openTopic(tester, 'notices');
      expect(tester.widget<GlassSwitchTile>(find.byKey(const ValueKey('notices-recap'))).value, isTrue);
    });

    testWidgets('have no switch where the device cannot plan one', (tester) async {
      await pumpApp(tester, prepare: (b) => b.noticeInfo = info(recap: false), recapReminder: onPhone);
      await openTopic(tester, 'notices');
      expect(find.byKey(const ValueKey('notices-recap')), findsNothing);
      expect(find.byKey(const ValueKey('notices-switch')), findsOneWidget);
    });

    testWidgets('turn it on with a touch that asks the phone’s leave, and off with another', (tester) async {
      final (backend, _) = await pumpApp(tester, prepare: (b) => b.noticeInfo = info(), recapReminder: onPhone);
      await openTopic(tester, 'notices');
      await tester.tap(find.byKey(const ValueKey('notices-recap')));
      await tester.pumpAndSettle();
      // The touch is the one that asks the phone's leave; there is enough to tell, so the time goes with it
      expect(backend.calls.where((c) => c.startsWith('recapReminder')).first, endsWith(' ask'));
      expect(tester.widget<GlassSwitchTile>(find.byKey(const ValueKey('notices-recap'))).value, isTrue);
      await tester.tap(find.byKey(const ValueKey('notices-recap')));
      await tester.pumpAndSettle();
      expect(tester.widget<GlassSwitchTile>(find.byKey(const ValueKey('notices-recap'))).value, isFalse);
      expect(store.on, isFalse);
    });

    testWidgets('say what to do when the phone blocks them, and let the switch be', (tester) async {
      await pumpApp(tester, prepare: (b) => b.noticeInfo = info(permission: NoticePermission.denied), recapReminder: onPhone);
      await openTopic(tester, 'notices');
      expect(tester.widget<GlassSwitchTile>(find.byKey(const ValueKey('notices-recap'))).onChanged, isNull);
    });

    testWidgets('the notice, touched, opens the page of the Recap', (tester) async {
      final (backend, _) = await pumpApp(tester, listen: false, prepare: (b) => b.recap = _rows(DateTime.now().year));
      backend.emit(const StateEvent(RoomSnapshot()));
      await tester.pumpAndSettle();
      backend.emit(const OpenRecapEvent());
      await tester.pumpAndSettle();
      expect(find.byType(RecapScreen), findsOneWidget);
    });
  });
}
