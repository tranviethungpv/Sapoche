import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/room_controller.dart';
import 'package:sapoche/strings.dart';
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
}
