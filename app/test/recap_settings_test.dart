import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/recap/recap_rows.dart';

import 'pump_app.dart';

void main() {
  testWidgets('the switch for the listening statistics tells the native side', (tester) async {
    final (backend, _) = await pumpApp(tester);
    await openTopic(tester, 'storage');
    final toggle = find.byKey(const ValueKey('recap-recording-switch'));
    await tester.scrollUntilVisible(toggle, 200);
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(backend.calls, contains('recapRecording false'));
    expect(backend.recap.recording, isFalse);
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
  });

  testWidgets('the switch shows what the native side says', (tester) async {
    final (_, _) = await pumpApp(tester, prepare: (b) => b.recap = const RecapRows(recording: false));
    await openTopic(tester, 'storage');
    final toggle = find.byKey(const ValueKey('recap-recording-switch'));
    await tester.scrollUntilVisible(toggle, 200);
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
  });

  testWidgets('deleting the statistics asks first, and keeps the history', (tester) async {
    final (backend, _) = await pumpApp(tester);
    await openTopic(tester, 'storage');
    final clear = find.byKey(const ValueKey('recap-clear'));
    await tester.scrollUntilVisible(clear, 200);
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(find.textContaining('Your history and liked songs are kept'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(backend.calls, isNot(contains('recapClear')));
    await tester.tap(clear);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(backend.calls, contains('recapClear'));
    expect(backend.calls, isNot(contains('clearHistory')));
  });
}
