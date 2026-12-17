import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/room_controller.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/ui/widgets/queued_autoplay.dart' show NewArtistMark;
import 'package:sapoche/ui/widgets/spinner.dart';

import 'fake_backend.dart';
import 'pump_app.dart';

/// The pink of a chip is the colour of the [Ink] that holds its word.
Color? _fill(WidgetTester tester, String label) {
  final ink = find.ancestor(of: find.text(label), matching: find.byType(Ink));
  final box = tester.widget<Ink>(ink.first).decoration as BoxDecoration;
  return box.color;
}

void main() {
  Future<(FakeBackend, RoomController)> openUpNext(WidgetTester tester) async {
    final (backend, controller) = await pumpApp(tester);
    backend.nextAutoplayContext = const AutoplayContextInfo(
      region: 'zh',
      chips: [
        RadioChipInfo(label: 'Mandopop', playlistId: 'RDAT1', params: 'p1'),
        RadioChipInfo(label: 'Chill', playlistId: 'RDAT2', params: 'p2'),
      ],
    );
    backend.emit(StateEvent(sampleRoom(local: true)));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    await tapMiniPlayer(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.tap(find.byTooltip('Up next'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    return (backend, controller);
  }

  testWidgets('the heading says Autoplay, and a long list name is read whole on the smaller line under it', (tester) async {
    final (backend, _) = await pumpApp(tester);
    backend.nextAutoplayContext = const AutoplayContextInfo(
      region: 'zh',
      chips: [RadioChipInfo(label: 'Mandopop', playlistId: 'RDAT1', params: 'p1')],
    );
    const list = 'Nhạc Hoa nghe khi làm việc buổi tối';
    backend.emit(StateEvent(sampleRoom(local: true, label: list)));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    await tapMiniPlayer(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.tap(find.byTooltip('Up next'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text(S.autoplay), findsWidgets, reason: 'the heading is only the name of the section');
    final about = S.autoplayContext(S.regionLabel('zh'), list)!;
    expect(about, contains(list));
    final line = find.text(about);
    expect(line, findsOneWidget);
    final text = tester.widget<Text>(line);
    expect(text.maxLines, 2, reason: 'room for the whole name, not one cut line');
    final painter = TextPainter(
      text: TextSpan(text: about, style: text.style),
      textDirection: TextDirection.ltr,
      maxLines: 2,
    )..layout(maxWidth: tester.getSize(line).width);
    expect(painter.didExceedMaxLines, isFalse, reason: 'read whole at the width it has');
  });

  testWidgets('a chip is lit the moment it is touched, even when its radio is slow', (tester) async {
    final (backend, _) = await openUpNext(tester);
    backend.filterGate = Completer<void>();
    final off = _fill(tester, 'Mandopop');

    await tester.tap(find.text('Mandopop'));
    await tester.pump();
    expect(_fill(tester, 'Mandopop'), isNot(off), reason: 'lit before the songs came');
    expect(_fill(tester, S.autoplayAll), off, reason: 'the old one is out');
    expect(backend.filtered, ['Mandopop']);
    expect(find.byType(Spinner), findsOneWidget, reason: 'a wheel while the songs are on their way');

    backend.filterGate!.complete();
    await tester.pump();
    await tester.pump();
    expect(find.byType(Spinner), findsNothing);
    expect(_fill(tester, 'Mandopop'), isNot(off), reason: 'stays lit once the songs came');
  });

  testWidgets('another chip touched while one is loading is not lost, the last touched wins', (tester) async {
    final (backend, _) = await openUpNext(tester);
    backend.filterGate = Completer<void>();

    await tester.tap(find.text('Mandopop'));
    await tester.pump();
    await tester.tap(find.text('Chill'));
    await tester.pump();
    final off = _fill(tester, S.autoplayAll);
    expect(_fill(tester, 'Chill'), isNot(off));
    expect(_fill(tester, 'Mandopop'), off);

    backend.filterGate!.complete();
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(backend.filtered, ['Mandopop', 'Chill'], reason: 'one after the other, never two at once');
    expect(_fill(tester, 'Chill'), isNot(off));
    expect(_fill(tester, 'Mandopop'), off);
  });

  testWidgets('a chip whose radio gave nothing goes back to the one that was on', (tester) async {
    final (backend, controller) = await openUpNext(tester);
    backend.filterFails = true;
    final told = <String>[];
    controller.messages.listen(told.add);

    await tester.tap(find.text('Mandopop'));
    await tester.pump();
    await tester.pump();
    await tester.pump();
    final off = _fill(tester, 'Chill');
    expect(_fill(tester, 'Mandopop'), off, reason: 'not left lit');
    expect(_fill(tester, S.autoplayAll), isNot(off), reason: 'All is the one on');
    expect(told, [S.autoplayChipEmpty]);
  });
  testWidgets('chips come when a round of autoplay ends after the song began, not only at the next song', (tester) async {
    final (backend, _) = await pumpApp(tester);
    backend.emit(StateEvent(sampleRoom(local: true)));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    await tapMiniPlayer(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.tap(find.byTooltip('Up next'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Mandopop'), findsNothing, reason: 'no round of autoplay has run yet');

    backend.nextAutoplayContext = const AutoplayContextInfo(
      region: 'zh',
      chips: [RadioChipInfo(label: 'Mandopop', playlistId: 'RDAT1', params: 'p1')],
    );
    backend.emit(StateEvent(sampleRoom(local: true, songs: 6)));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Mandopop'), findsOneWidget);
  });

  group('what Up Next shows of autoplay', () {
    Future<FakeBackend> open(WidgetTester tester, RoomSnapshot snapshot) async {
      final (backend, _) = await pumpApp(tester);
      backend.emit(StateEvent(snapshot));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      await tapMiniPlayer(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      await tester.tap(find.byTooltip('Up next'));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      return backend;
    }

    QueueEntry lined(int n) => QueueEntry(id: 'auto$n', videoId: 'auto${n}xxxxxxx', title: 'Lined $n', artist: 'A', durMs: 200000, addedBy: '', auto: true);

    testWidgets('asks autoplay to line songs up once when none are, and shows the ones it lined up', (tester) async {
      final backend = await open(tester, sampleRoom(local: true));
      expect(backend.calls.where((c) => c == 'prepareAutoplay'), hasLength(1));
      backend.emit(StateEvent(sampleRoom(local: true, queue: [...sampleRoom(local: true).queue, lined(1), lined(2)])));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Lined 1'), findsOneWidget);
      expect(find.text('Lined 2'), findsOneWidget);
      expect(backend.calls.where((c) => c == 'prepareAutoplay'), hasLength(1), reason: 'songs stand there: nothing more is asked');
    });

    testWidgets('the Familiar chip leads the chips, and each lined up song says why it is there', (tester) async {
      final (backend, _) = await pumpApp(tester);
      backend.nextAutoplayContext = const AutoplayContextInfo(
        region: 'zh',
        chips: [RadioChipInfo(label: 'Mandopop', playlistId: 'RDAT1', params: 'p1')],
        reasons: {'auto1xxxxxxx': 'fond|Adele', 'auto2xxxxxxx': 'new', 'auto3xxxxxxx': 'chip|Mandopop', 'auto4xxxxxxx': 'familiar'},
      );
      backend.emit(StateEvent(sampleRoom(local: true, queue: [...sampleRoom(local: true).queue, lined(1), lined(2), lined(3), lined(4)])));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      await tapMiniPlayer(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      await tester.tap(find.byTooltip('Up next'));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.getTopLeft(find.text(S.autoplayFamiliar)).dx, lessThan(tester.getTopLeft(find.text('Mandopop')).dx));
      expect(find.text('A · ${S.autoplayWhy('fond', 'Adele')}'), findsOneWidget);
      // An artist new to the person: a short mark beside the artist rather than words after it
      expect(find.text('A · ${S.autoplayWhy('new', '')}'), findsNothing);
      expect(find.byType(NewArtistMark), findsOneWidget);
      expect(find.text(S.newArtistMark), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(NewArtistMark),
          matching: find.byWidgetPredicate((w) => w is Semantics && w.properties.label == S.autoplayWhy('new', '')),
        ),
        findsOneWidget,
        reason: 'read out in full',
      );
      expect(find.text('A · ${S.autoplayWhy('chip', 'Mandopop')}'), findsOneWidget);
      expect(find.text('A · ${S.autoplayWhy('familiar', '')}'), findsOneWidget);

      await tester.tap(find.text(S.autoplayFamiliar));
      await tester.pump();
      expect(backend.filtered, [RadioChipInfo.familiar.label], reason: 'asked by the id of Sapoche\'s own chip');
    });

    testWidgets('says so when no songs could be had, and asks again on "Try again"', (tester) async {
      final (backend, _) = await pumpApp(tester);
      backend.prepareAutoplayResult = false;
      backend.emit(StateEvent(sampleRoom(local: true)));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      await tapMiniPlayer(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      await tester.tap(find.byTooltip('Up next'));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(S.autoplayNothing), findsOneWidget);
      backend.prepareAutoplayResult = true;
      await tester.tap(find.text(S.tryAgain));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(S.autoplayNothing), findsNothing);
      expect(backend.calls.where((c) => c == 'prepareAutoplay'), hasLength(2));
    });

    testWidgets('while the queue repeats there is one line: autoplay starts once repeat is off', (tester) async {
      final backend = await open(tester, sampleRoom(local: true, repeat: Repeat.all));
      expect(find.text(S.autoplayAfterRepeat), findsOneWidget);
      expect(backend.calls.where((c) => c == 'prepareAutoplay'), isEmpty);
    });
  });
}
