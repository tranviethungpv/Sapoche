import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/ui/widgets/pull_refresh.dart';

import 'pump_app.dart';

void main() {
  late int asked;
  late Completer<void> answer;

  Future<void> pump(WidgetTester tester) async {
    asked = 0;
    answer = Completer();
    await tester.pumpWidget(
      MaterialApp(
        home: CustomScrollView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: [
            PullRefresh(
              top: 59,
              onRefresh: () {
                asked++;
                return answer.future;
              },
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 3000)),
          ],
        ),
      ),
    );
  }

  testWidgets('a pull asks once, and the spinner turns under the status bar until the answer', (tester) async {
    await pump(tester);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 420));
    await tester.pump();
    expect(asked, 1);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    final spinner = find.byType(CupertinoActivityIndicator);
    expect(spinner, findsOneWidget);
    expect(tester.getTopLeft(spinner).dy, greaterThanOrEqualTo(59));
    answer.complete();
    await tester.pumpAndSettle();
    expect(spinner, findsNothing);
    expect(asked, 1);
  });

  testWidgets('a short pull and a hard fling to the top ask for nothing', (tester) async {
    await pump(tester);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 90));
    await tester.pumpAndSettle();
    expect(asked, 0);
    final position = tester.state<ScrollableState>(find.byType(Scrollable)).position;
    position.jumpTo(1500);
    await tester.pump();
    await tester.fling(find.byType(CustomScrollView), const Offset(0, 300), 8000);
    await tester.pumpAndSettle();
    expect(position.pixels, 0);
    expect(asked, 0);
  });

  testWidgets('every page bounces on Android too, whatever it is made of', (tester) async {
    await pumpApp(tester);
    final physics = <ScrollPhysics>[];
    void walk(ScrollPhysics? p) {
      for (var at = p; at != null; at = at.parent) {
        physics.add(at);
      }
    }

    walk(tester.state<ScrollableState>(find.byType(Scrollable).first).position.physics);
    expect(physics.whereType<BouncingScrollPhysics>(), isNotEmpty);
    expect(physics.whereType<ClampingScrollPhysics>(), isEmpty);
    expect(find.byType(StretchingOverscrollIndicator), findsNothing);
  });
}
