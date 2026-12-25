import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/ui/home_sections.dart';
import 'package:sapoche/ui/widgets/ask_builder.dart';

import 'pump_app.dart';

void main() {
  testWidgets('a question that fails is not asked again with every frame', (tester) async {
    var asked = 0;
    Widget page(String about) => Directionality(
      textDirection: TextDirection.ltr,
      child: AskBuilder<int>(
        about: about,
        ask: (_) async {
          asked++;
          throw StateError('no network');
        },
        builder: (_, answer) => Text(answer.hasError ? 'failed' : 'asking'),
      ),
    );
    for (var i = 0; i < 60; i++) {
      await tester.pumpWidget(page('a'));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.text('failed'), findsOneWidget);
    expect(asked, 1);
    await tester.pumpWidget(page('b'));
    expect(asked, 2, reason: 'about something else');
  });

  testWidgets('an empty answer is asked for again after the pause, a full one never', (tester) async {
    final kept = AskBuilder.pause;
    addTearDown(() => AskBuilder.pause = kept);
    var asked = 0;
    var answer = <int>[];
    Future<void> draw() async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: AskBuilder<List<int>>(
            about: 'a',
            ask: (_) async {
              asked++;
              return answer;
            },
            builder: (_, got) => Text('${got.data}'),
          ),
        ),
      );
      await tester.pump();
    }

    await draw();
    await draw();
    expect(asked, 1, reason: 'not before the pause is over');
    AskBuilder.pause = Duration.zero;
    answer = [1];
    await draw();
    expect(asked, 2);
    expect(find.text('[1]'), findsOneWidget);
    await draw();
    expect(asked, 2);
  });

  testWidgets('the charts are asked for once while there is no network', (tester) async {
    final (backend, _) = await pumpApp(
      tester,
      listen: false,
      prepare: (b) => b.musicFailWith = BackendException('network', 'no network'),
    );
    final late = OverlayEntry(builder: (_) => const ChartsShelves());
    tester.state<OverlayState>(find.byType(Overlay).first).insert(late);
    addTearDown(late.dispose);
    await tester.pump();
    backend.calls.clear();
    for (var i = 0; i < 30; i++) {
      tester.element(find.byType(ChartsShelves, skipOffstage: false).last).markNeedsBuild();
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(backend.calls, isNot(contains('musicCharts')));
    late.remove();
    await tester.pump();
  });
}
