import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/calm.dart';
import 'package:sapoche/ui/widgets/appear.dart';
import 'package:sapoche/ui/widgets/motion.dart';

/// The interface's motion: springs like Apple's, short fades, and none at all while the system asks for less or the phone is
/// warm, in battery saver or set to "Light effects" (`docs/plans/2026-11-11-ui-polish.md`, G11).
void main() {
  tearDown(() => Calm.chosen = null);

  Widget host({required bool reduce, required Widget child}) => MediaQuery(
    data: MediaQueryData(disableAnimations: reduce),
    child: MaterialApp(home: Scaffold(body: child)),
  );

  double opacityOf(WidgetTester tester, Finder inside) => tester
      .widget<FadeTransition>(
        find.ancestor(of: inside, matching: find.byType(FadeTransition)).first,
      )
      .opacity
      .value;

  test('what fades takes at most 300 ms, and a spring has all but arrived by then', () {
    for (final ms in [Motion.quick, Motion.short, Motion.medium, Motion.long]) {
      expect(ms, lessThanOrEqualTo(300));
    }
    for (final spring in [Motion.smooth, Motion.snappy, Motion.bouncy]) {
      expect(spring.transform(300 / Motion.spring), closeTo(1, 0.05));
      // At rest where it stops: no jump in the last frame
      expect(spring.transform(0.9999), closeTo(1, 0.002));
    }
  });

  test('the springs go past their place as far as Apple\'s do: not, a hair, and so that it is seen', () {
    double most(Curve c) =>
        [for (var i = 0; i <= 200; i++) c.transform(i / 200)].reduce((a, b) => a > b ? a : b);
    expect(most(Motion.smooth), lessThanOrEqualTo(1));
    expect(most(Motion.snappy), inInclusiveRange(1.003, 1.01));
    expect(most(Motion.bouncy), inInclusiveRange(1.03, 1.06));
  });

  group('the durations', () {
    testWidgets('are given as asked, and none when reduced by the system', (
      tester,
    ) async {
      late BuildContext context;
      Future<void> pump(bool reduce) => tester.pumpWidget(
        host(
          reduce: reduce,
          child: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      );
      await pump(false);
      expect(Motion.of(context, 240), const Duration(milliseconds: 240));
      expect(Motion.sheet(context).duration, const Duration(milliseconds: Motion.spring));
      await pump(true);
      expect(Motion.of(context, 240), Duration.zero);
      expect(Motion.sheet(context), AnimationStyle.noAnimation);
    });

    testWidgets('are none while the phone is asked to do less', (tester) async {
      late BuildContext context;
      await tester.pumpWidget(
        host(
          reduce: false,
          child: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      );
      Calm.chosen = EffectsLevel.light;
      expect(Motion.reduced(context), isTrue);
      expect(Motion.of(context, 240), Duration.zero);
      Calm.chosen = EffectsLevel.full;
      expect(Motion.reduced(context), isFalse);
    });
  });

  group('somebody who comes in', () {
    const face = SizedBox(key: ValueKey('face'), width: 40, height: 40);

    testWidgets('pops in on a spring', (tester) async {
      await tester.pumpWidget(
        host(reduce: false, child: const Pop(animate: true, child: face)),
      );
      expect(opacityOf(tester, find.byKey(const ValueKey('face'))), 0);
      await tester.pump(const Duration(milliseconds: 150));
      final half = opacityOf(tester, find.byKey(const ValueKey('face')));
      expect(half, greaterThan(0));
      expect(half, lessThan(1));
      await tester.pump(const Duration(milliseconds: Motion.spring - 140));
      expect(opacityOf(tester, find.byKey(const ValueKey('face'))), 1);
    });

    testWidgets(
      'is there at once when reduced, or when they were already here',
      (tester) async {
        await tester.pumpWidget(
          host(reduce: true, child: const Pop(animate: true, child: face)),
        );
        expect(opacityOf(tester, find.byKey(const ValueKey('face'))), 1);
        await tester.pumpWidget(
          host(reduce: false, child: const Pop(animate: false, child: face)),
        );
        expect(opacityOf(tester, find.byKey(const ValueKey('face'))), 1);
      },
    );

    testWidgets('and with Light effects on', (tester) async {
      Calm.chosen = EffectsLevel.light;
      await tester.pumpWidget(
        host(reduce: false, child: const Pop(animate: true, child: face)),
      );
      expect(opacityOf(tester, find.byKey(const ValueKey('face'))), 1);
    });
  });

  group('a song that is added to the queue', () {
    const row = SizedBox(key: ValueKey('row'), width: 40, height: 40);

    testWidgets('slides in over 300 ms, and not at all when reduced', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(reduce: false, child: const Appear(animate: true, child: row)),
      );
      expect(opacityOf(tester, find.byKey(const ValueKey('row'))), 0);
      await tester.pump(const Duration(milliseconds: 310));
      expect(opacityOf(tester, find.byKey(const ValueKey('row'))), 1);
      await tester.pumpWidget(
        host(
          reduce: true,
          child: const Appear(
            animate: true,
            child: SizedBox(key: ValueKey('row2'), width: 40, height: 40),
          ),
        ),
      );
      expect(opacityOf(tester, find.byKey(const ValueKey('row2'))), 1);
    });
  });
}
