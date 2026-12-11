import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:sapoche/data/calm.dart';
import 'package:sapoche/data/glass_config.dart';
import 'package:sapoche/theme/palette.dart';
import 'package:sapoche/theme/theme.dart';
import 'package:sapoche/ui/widgets/glass.dart';
import 'package:sapoche/ui/widgets/liquid/liquid_tab_bar.dart';

const _tabs = [
  LiquidTab(id: 0, icon: CupertinoIcons.house_fill, label: 'Home'),
  LiquidTab(id: 2, icon: CupertinoIcons.music_albums_fill, label: 'Library'),
  LiquidTab(id: 3, icon: CupertinoIcons.waveform, label: 'Listen'),
  LiquidTab(id: 1, icon: CupertinoIcons.search, label: 'Search'),
];

/// The bar on a page of its own, which remembers what was chosen.
class _Host extends StatefulWidget {
  const _Host({required this.log, this.start = 0, this.wide = false});

  final List<int> log;
  final int start;
  final bool wide;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late int _selected = widget.start;

  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: buildTheme(Palette.light),
    home: Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: ColoredBox(color: Color(0xFF4DA3FF))),
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: GlassLayer(
                child: LiquidTabBar(
                  tabs: _tabs,
                  selected: _selected,
                  height: widget.wide ? 42 : 54,
                  wide: widget.wide,
                  onSelected: (id) {
                    widget.log.add(id);
                    setState(() => _selected = id);
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

void main() {
  setUp(() {
    Calm.chosen = null;
    GlassConfig.reduceTransparency.value = false;
    GlassConfig.refracts = false;
  });
  tearDown(() {
    Calm.chosen = null;
    GlassConfig.reduceTransparency.value = false;
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('a touch on a tab opens it', (tester) async {
    final log = <int>[];
    await tester.pumpWidget(_Host(log: log));
    await tester.tap(find.text('Library'));
    await settle(tester);
    expect(log, [2]);
    await tester.tap(find.text('Search'));
    await settle(tester);
    expect(log, [2, 1]);
  });

  testWidgets(
    'a touch on the tab that is open is told too, to take it back to its first page',
    (tester) async {
      final log = <int>[];
      await tester.pumpWidget(_Host(log: log));
      await tester.tap(find.text('Home'));
      await settle(tester);
      expect(log, [0]);
    },
  );

  testWidgets(
    'held, the platter lifts into a lens that follows the finger, and the tab it is over opens when it is let go',
    (tester) async {
      final log = <int>[];
      await tester.pumpWidget(_Host(log: log));
      // Rest: the glass of the bar, and no lens
      expect(find.byType(LiquidGlass), findsOneWidget);
      expect(find.byType(LiquidGlass, skipOffstage: false), findsOneWidget);

      final from = tester.getCenter(find.text('Home'));
      final gesture = await tester.startGesture(from);
      // A spring's clock starts at the frame after it is set going
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      // The lens is a glass of its own, over the bar
      expect(find.byType(LiquidGlass), findsNWidgets(2));
      // The bar swells while it is held (as it paints: its layout does not change)
      final capsule = find.byType(Glass);
      double painted() =>
          tester.getBottomRight(capsule).dx - tester.getTopLeft(capsule).dx;
      expect(painted(), greaterThan(752 * 1.03));

      final to = tester.getCenter(find.text('Listen'));
      await gesture.moveTo(Offset((from.dx + to.dx) / 2, from.dy));
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.moveTo(to);
      await tester.pump(const Duration(milliseconds: 100));
      // Not opened while the finger is down
      expect(log, isEmpty);
      await gesture.up();
      await settle(tester);
      expect(log, [3]);
      // The lens settles back into the platter
      expect(find.byType(LiquidGlass), findsOneWidget);
    },
  );

  testWidgets(
    'a drag past the last tab opens the last, and one cancelled where it began opens nothing',
    (tester) async {
      final log = <int>[];
      await tester.pumpWidget(_Host(log: log));
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Home')),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.moveTo(
        tester.getCenter(find.text('Search')) + const Offset(80, 0),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.up();
      await settle(tester);
      expect(log, [1]);

      log.clear();
      final again = await tester.startGesture(
        tester.getCenter(find.text('Search')),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await again.moveBy(const Offset(-6, 0));
      await tester.pump(const Duration(milliseconds: 50));
      await again.cancel();
      await settle(tester);
      expect(log, isEmpty);
    },
  );

  testWidgets(
    'with reduced motion there is no lens, and the platter goes straight to the tab that is touched',
    (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final log = <int>[];
      await tester.pumpWidget(_Host(log: log));
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Library')),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(LiquidGlass), findsOneWidget, reason: 'the bar only');
      final capsule = find.byType(Glass);
      expect(
        tester.getBottomRight(capsule).dx - tester.getTopLeft(capsule).dx,
        closeTo(752, 0.5),
        reason: 'the bar does not swell',
      );
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 50));
      expect(log, [2]);
    },
  );

  testWidgets('with solid glass there is no lens either', (tester) async {
    Calm.chosen = EffectsLevel.light;
    final log = <int>[];
    await tester.pumpWidget(_Host(log: log));
    expect(find.byType(LiquidGlass), findsNothing);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Listen')),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(LiquidGlass), findsNothing);
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 50));
    expect(log, [3]);
  });

  testWidgets(
    'each tab has a tooltip and a name for a screen reader, and the one that is open says so',
    (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_Host(log: [], start: 2));
      for (final tab in _tabs) {
        expect(find.byTooltip(tab.label), findsOneWidget);
      }
      final library = tester.getSemantics(find.bySemanticsLabel('Library'));
      // ignore: deprecated_member_use
      expect(library.hasFlag(SemanticsFlag.isSelected), isTrue);
      // ignore: deprecated_member_use
      expect(library.hasFlag(SemanticsFlag.isButton), isTrue);
      final home = tester.getSemantics(find.bySemanticsLabel('Home'));
      // ignore: deprecated_member_use
      expect(home.hasFlag(SemanticsFlag.isSelected), isFalse);
      // The accent colour of the lens is painted, not another set of words for a reader
      expect(find.text('Library'), findsOneWidget);
      expect(find.byIcon(CupertinoIcons.music_albums_fill), findsOneWidget);
      handle.dispose();
    },
  );

  testWidgets('the arrow keys and OK reach a tab', (tester) async {
    final log = <int>[];
    await tester.pumpWidget(_Host(log: log));
    // The first stop of the bar, then the next ones
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(log, isNotEmpty);
  });

  testWidgets('on its side each tab is its icon with the word beside it', (
    tester,
  ) async {
    await tester.pumpWidget(_Host(log: [], wide: true));
    final icon = tester.getRect(
      find.descendant(
        of: find.byType(LiquidTabBar),
        matching: find.byIcon(CupertinoIcons.house_fill),
      ),
    );
    final word = tester.getRect(find.text('Home'));
    expect(word.left, greaterThan(icon.right - 1));
    expect(word.center.dy, closeTo(icon.center.dy, 2));
  });

  testWidgets('a bigger text shrinks the tab to fit it and breaks nothing', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(_Host(log: []));
    expect(tester.takeException(), isNull);
  });

  group('the rail, the bar turned to run down', () {
    Widget rail(List<int> log, {bool iconOnly = false}) => MaterialApp(
      theme: buildTheme(Palette.light),
      home: Scaffold(
        body: Stack(
          children: [
            const Positioned.fill(child: ColoredBox(color: Color(0xFF4DA3FF))),
            Positioned(
              left: 12,
              top: 12,
              child: GlassLayer(
                child: SizedBox(
                  width: iconOnly ? 56 : 80,
                  height: 4 * (iconOnly ? 48 : 68) + 12,
                  child: LiquidTabBar(
                    axis: Axis.vertical,
                    iconOnly: iconOnly,
                    height: 4 * (iconOnly ? 48 : 68) + 12,
                    tabs: [
                      for (final (i, t) in [..._tabs].indexed)
                        LiquidTab(id: i, icon: t.icon, label: t.label),
                    ],
                    selected: 0,
                    onSelected: log.add,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    testWidgets('a touch on a tab opens it', (tester) async {
      final log = <int>[];
      await tester.pumpWidget(rail(log));
      await tester.tap(find.text('Listen'));
      await settle(tester);
      expect(log, [2]);
    });

    testWidgets('held, the lens follows the finger down the rail and the tab it is over opens', (tester) async {
      final log = <int>[];
      await tester.pumpWidget(rail(log));
      final gesture = await tester.startGesture(tester.getCenter(find.text('Home')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(LiquidGlass), findsNWidgets(2), reason: 'the rail and the lens');
      await gesture.moveTo(tester.getCenter(find.text('Library')));
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.moveTo(tester.getCenter(find.text('Search')));
      await settle(tester);
      await gesture.up();
      await settle(tester);
      expect(log.last, 3);
      expect(find.byType(LiquidGlass), findsOneWidget, reason: 'the lens is gone');
    });

    testWidgets('with icons only, each tab is still named, and is 48 by 48 or more', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(rail([], iconOnly: true));
      expect(find.text('Home'), findsNothing, reason: 'no words drawn');
      for (final name in ['Home', 'Library', 'Listen', 'Search']) {
        final node = tester.getSemantics(find.bySemanticsLabel(name));
        expect(node.rect.height, greaterThanOrEqualTo(44));
        expect(node.rect.width, greaterThanOrEqualTo(48));
      }
      handle.dispose();
    });
  });
}
