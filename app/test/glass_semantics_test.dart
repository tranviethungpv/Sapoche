import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/calm.dart';
import 'package:sapoche/data/glass_config.dart';
import 'package:sapoche/data/room_controller.dart';
import 'package:sapoche/theme/palette.dart';
import 'package:sapoche/theme/theme.dart';
import 'package:sapoche/ui/widgets/glass.dart';
import 'package:sapoche/ui/widgets/liquid/glass_chip.dart';
import 'package:sapoche/ui/widgets/liquid/glass_segmented.dart';
import 'package:sapoche/ui/widgets/liquid/liquid_tab_bar.dart';
import 'package:sapoche/ui/widgets/play_problem_note.dart';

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
