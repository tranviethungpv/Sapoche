import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/calm.dart';
import 'package:sapoche/data/glass_config.dart';
import 'package:sapoche/data/room_controller.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/theme/palette.dart';
import 'package:sapoche/theme/theme.dart';
import 'package:sapoche/ui/widgets/glass.dart';
import 'package:sapoche/ui/widgets/liquid/glass_chip.dart';
import 'package:sapoche/ui/widgets/liquid/glass_segmented.dart';
import 'package:sapoche/ui/widgets/liquid/liquid_tab_bar.dart';
import 'package:sapoche/ui/widgets/play_problem_note.dart';

import 'fake_backend.dart';
import 'pump_app.dart';

Widget _host(Widget child, {Palette palette = Palette.light}) => MaterialApp(
  theme: buildTheme(palette),
  home: Scaffold(body: GlassLayer(child: Center(child: child))),
);

void main() {
  setUp(() {
    Calm.chosen = null;
    Calm.weak = false;
    GlassConfig.chooseLiquid(null);
  });
  tearDown(() => GlassConfig.chooseLiquid(null));

  testWidgets('a glass chip is a labelled button that says whether it is chosen', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(Column(mainAxisSize: MainAxisSize.min, children: [
        GlassChip(label: const Text('Weekly'), selected: true, onSelected: (_) {}),
        GlassChip(label: const Text('Monthly'), onSelected: (_) {}),
      ])),
    );
    final on = tester.getSemantics(find.bySemanticsLabel('Weekly'));
    // ignore: deprecated_member_use
    expect(on.hasFlag(SemanticsFlag.isButton), isTrue);
    // ignore: deprecated_member_use
    expect(on.hasFlag(SemanticsFlag.isSelected), isTrue);
    expect(on.rect.height, greaterThanOrEqualTo(48));
    final off = tester.getSemantics(find.bySemanticsLabel('Monthly'));
    // ignore: deprecated_member_use
    expect(off.hasFlag(SemanticsFlag.isSelected), isFalse);
    handle.dispose();
  });

  testWidgets('the only row of a settings group that answers a touch is a button of its own', (tester) async {
    final handle = tester.ensureSemantics();
    final (backend, _) = await pumpApp(tester);
    backend.emit(StateEvent(sampleRoom()));
    await tester.pumpAndSettle();
    await openTopic(tester, 'playback');
    await tester.scrollUntilVisible(find.text(S.latencyTrim), 200, scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    final row = tester.getSemantics(find.text(S.equalizer));
    // The title of the group and the words under it are not part of it
    expect(row, isSemantics(label: '${S.equalizer}\n${S.eqPreset('off')}', isButton: true, hasTapAction: true));
    // A slider says what it sets, not a bare number
expect(find.semantics.byValue(RegExp('^${S.latencyTrim}, ')), findsOne);
    handle.dispose();
  });

  testWidgets('a page scrolls for the touches of an accessibility service and for the other end of a pen', (tester) async {
    final (backend, _) = await pumpApp(tester);
    backend.emit(StateEvent(sampleRoom(songs: 40)));
    await tester.pumpAndSettle();
    for (final kind in [PointerDeviceKind.unknown, PointerDeviceKind.invertedStylus]) {
      final position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      final before = position.pixels;
      final finger = await tester.startGesture(const Offset(270, 600), kind: kind);
      for (var i = 0; i < 5; i++) {
        await finger.moveBy(const Offset(0, -40));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(position.pixels, greaterThan(before), reason: '$kind');
      await finger.up();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('each segment of the glass control is a labelled button, and only one node per segment', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(GlassSegmented<int>(
        segments: const [ButtonSegment(value: 0, label: Text('Light')), ButtonSegment(value: 1, label: Text('Dark'))],
        selected: const {1},
        onSelectionChanged: (_) {},
      )),
    );
    final light = tester.getSemantics(find.bySemanticsLabel('Light'));
    final dark = tester.getSemantics(find.bySemanticsLabel('Dark'));
    // ignore: deprecated_member_use
    expect(light.hasFlag(SemanticsFlag.isButton), isTrue);
    // ignore: deprecated_member_use
    expect(light.hasFlag(SemanticsFlag.isSelected), isFalse);
    // ignore: deprecated_member_use
    expect(dark.hasFlag(SemanticsFlag.isSelected), isTrue);
    handle.dispose();
  });

  testWidgets('the tabs of the bar are 48 high for a finger, and the bar adds no unnamed button', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(SizedBox(
        width: 360,
        child: LiquidTabBar(
          tabs: const [
            LiquidTab(id: 0, icon: CupertinoIcons.house_fill, label: 'Home'),
            LiquidTab(id: 1, icon: CupertinoIcons.search, label: 'Search'),
          ],
          selected: 0,
          height: 54,
          onSelected: (_) {},
        ),
      )),
    );
    for (final name in ['Home', 'Search']) {
      expect(tester.getSemantics(find.bySemanticsLabel(name)).rect.height, greaterThanOrEqualTo(48));
    }
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  group('the notice of a song that did not start', () {
    const problem = PlayProblem('load_slow', 'Still loading…', 'because your connection is slow');

    Color? inkIn(WidgetTester tester) => tester.widget<Text>(find.text(problem.headline)).style?.color;

    testWidgets('is dark on the pale glass of the Light theme', (tester) async {
      await tester.pumpWidget(_host(const PlayProblemNote(problem)));
      expect(inkIn(tester), Palette.light.text);
    });

    testWidgets('keeps the inverse colour on the solid snack bar of the classic look', (tester) async {
      GlassConfig.chooseLiquid(false);
      await tester.pumpWidget(_host(const PlayProblemNote(problem)));
      expect(inkIn(tester), Palette.light.onSnack);
    });
  });
}
