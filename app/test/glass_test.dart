import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:sapoche/data/calm.dart';
import 'package:sapoche/data/glass_config.dart';
import 'package:sapoche/theme/palette.dart';
import 'package:sapoche/theme/theme.dart';
import 'package:sapoche/ui/widgets/glass.dart';
import 'package:sapoche/ui/widgets/liquid/glass_chip.dart';
import 'package:sapoche/ui/widgets/liquid/glass_segmented.dart';
import 'package:sapoche/ui/widgets/liquid/glass_slider.dart';
import 'package:sapoche/ui/widgets/liquid/glass_switch.dart';

/// A [Glass] on a page of colours, with or without a layer above it.
Widget _page({required bool layer}) {
  final glass = Glass(
    borderRadius: BorderRadius.circular(28),
    child: const SizedBox(
      width: 200,
      height: 56,
      child: Center(child: Text('bar')),
    ),
  );
  return MaterialApp(
    theme: buildTheme(Palette.light),
    home: Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: ColoredBox(color: Color(0xFF3DDC97))),
          Center(child: layer ? GlassLayer(child: glass) : glass),
        ],
      ),
    ),
  );
}

void main() {
  setUp(() {
    Calm.chosen = null;
    Calm.weak = false;
    GlassConfig.chooseLiquid(null);
    GlassConfig.reduceTransparency.value = false;
    GlassConfig.refracts = false;
    GlassConfig.setTint(GlassConfig.defaultTint);
  });
  tearDown(() {
    Calm.chosen = null;
    Calm.weak = false;
    GlassConfig.chooseLiquid(null);
    GlassConfig.reduceTransparency.value = false;
    GlassConfig.refracts = false;
  });

  group('Liquid Glass on or off', () {
    test('is on by default, and off by default on a weak phone, unless the person chose', () {
      expect(GlassConfig.liquid.value, isTrue);
      Calm.weak = true;
      expect(GlassConfig.liquid.value, isFalse);
      GlassConfig.chooseLiquid(true);
      expect(GlassConfig.liquid.value, isTrue);
      GlassConfig.chooseLiquid(null);
      expect(GlassConfig.liquid.value, isFalse);
      Calm.weak = false;
      expect(GlassConfig.liquid.value, isTrue);
      GlassConfig.chooseLiquid(false);
      expect(GlassConfig.liquid.value, isFalse);
      Calm.chosen = EffectsLevel.full;
      expect(GlassConfig.liquid.value, isFalse);
    });

    test('off, all glass is solid and says why', () {
      GlassConfig.refracts = true;
      expect(GlassConfig.mode, GlassMode.full);
      GlassConfig.chooseLiquid(false);
      expect(GlassConfig.mode, GlassMode.solid);
      expect(GlassConfig.solidReason, 'classic');
    });

    testWidgets('off, the controls are the plain ones of 1.70, and on they are the glass ones, as it is turned', (tester) async {
      var on = true;
      var value = 0.5;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Palette.light),
          home: Scaffold(
            body: Column(
              children: [
                GlassSwitch(value: on, onChanged: (_) {}),
                GlassSwitchTile(value: on, onChanged: (_) {}, title: const Text('tile')),
                GlassSlider(value: value, onChanged: (_) {}),
                GlassSegmented<int>(
                  segments: const [ButtonSegment(value: 0, label: Text('a')), ButtonSegment(value: 1, label: Text('b'))],
                  selected: const {0},
                  onSelectionChanged: (_) {},
                ),
                GlassChip(label: const Text('chip'), onSelected: (_) {}),
              ],
            ),
          ),
        ),
      );
      Finder plain() => find.byWidgetPredicate(
        (w) => w is Switch || w is SwitchListTile || w is SegmentedButton || w is FilterChip,
      );
      expect(plain(), findsNothing);
      GlassConfig.chooseLiquid(false);
      await tester.pump();
      expect(find.byType(Switch), findsNWidgets(2));
      expect(find.byType(SwitchListTile), findsOneWidget);
      expect(find.byType(SegmentedButton<int>), findsOneWidget);
      expect(find.byType(FilterChip), findsOneWidget);
      GlassConfig.chooseLiquid(true);
      await tester.pump();
      expect(plain(), findsNothing);
      expect(on && value > 0, isTrue);
    });
  });

  group('the mode of the glass', () {
    test('is blurred where the device cannot bend what is behind it, and bent where it can', () {
      expect(GlassConfig.mode, GlassMode.fake);
      GlassConfig.refracts = true;
      expect(GlassConfig.mode, GlassMode.full);
    });

    test('is solid while the effects are lightened or the system asks for less transparency', () {
      GlassConfig.refracts = true;
      Calm.chosen = EffectsLevel.light;
      expect(GlassConfig.mode, GlassMode.solid);
      expect(GlassConfig.solidReason, 'calm');
      Calm.chosen = EffectsLevel.minimal;
      expect(GlassConfig.solidReason, 'minimal');
      Calm.chosen = EffectsLevel.full;
      expect(GlassConfig.mode, GlassMode.full);
      GlassConfig.reduceTransparency.value = true;
      expect(GlassConfig.mode, GlassMode.solid);
      expect(GlassConfig.solidReason, 'reduce-transparency');
    });

    test('the slider keeps to 0 and 1', () {
      GlassConfig.setTint(3);
      expect(GlassConfig.tint.value, 1);
      GlassConfig.setTint(-1);
      expect(GlassConfig.tint.value, 0);
    });
  });

  group('the veil of blurred glass', () {
    test(
      'is firmer the more tinted the slider is, and as it was at the middle',
      () {
        final clear = Glass.tintOf(Palette.light, tint: 0).a;
        final middle = Glass.tintOf(Palette.light).a;
        final tinted = Glass.tintOf(Palette.light, tint: 1).a;
        expect(clear, lessThan(middle));
        expect(middle, lessThan(tinted));
        // Solid is the veil with nothing behind it
        expect(Glass.tintOf(Palette.dark, calm: true, tint: 0).a, 1);
      },
    );
  });

  group('a Glass', () {
    testWidgets(
      'under a layer is drawn by the layer, which is one reading of the page behind',
      (tester) async {
        await tester.pumpWidget(_page(layer: true));
        expect(find.byType(LiquidGlassLayer), findsOneWidget);
        expect(find.byType(LiquidGlass), findsOneWidget);
        expect(find.text('bar'), findsOneWidget);
      },
    );

    testWidgets('pinned at the top of a page shares one reading of that page, and never with another page', (
      tester,
    ) async {
      GlassConfig.refracts = true;
      Widget pinned(String label) => Glass(
        alone: true,
        live: true,
        pinned: true,
        borderRadius: BorderRadius.circular(24),
        child: Text(label),
      );
      Widget page() => Scaffold(body: Row(children: [pinned('back'), pinned('more')]));
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(navigatorKey: navigator, theme: buildTheme(Palette.light), home: page()));
      List<BackdropKey?> keys() =>
          [for (final l in tester.widgetList<LiquidGlassLayer>(find.byType(LiquidGlassLayer))) l.backdropKey];
      final first = keys();
      expect(first, hasLength(2));
      expect(first.first, isNotNull);
      expect(first.last, same(first.first));

      navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => page()));
      await tester.pumpAndSettle();
      final second = keys();
      expect(second, hasLength(2));
      expect(second.last, same(second.first));
      expect(second.first, isNot(same(first.first)));
    });

    testWidgets('pinned on a page is glass from the first frame of a slide, on the page that moves and the one under it', (
      tester,
    ) async {
      GlassConfig.refracts = true;
      Widget page(String label) => Scaffold(
        body: Glass(
          alone: true,
          live: true,
          pinned: true,
          borderRadius: BorderRadius.circular(24),
          child: Text(label),
        ),
      );
      Finder liveOn(String label) =>
          find.ancestor(of: find.text(label), matching: find.byType(LiquidGlass));
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(navigatorKey: navigator, theme: buildTheme(Palette.light), home: page('under')));
      expect(liveOn('under'), findsOneWidget);

      // Another page slides over it: no wait for the glass of either, flat until the page stands
      navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => page('over')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(liveOn('under'), findsOneWidget);
      expect(liveOn('over'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(liveOn('over'), findsOneWidget);

      // It slides away again
      navigator.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(liveOn('over'), findsOneWidget);
      expect(liveOn('under'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(liveOn('under'), findsOneWidget);
    });

    testWidgets('with no layer above it is blurred glass of its own', (
      tester,
    ) async {
      await tester.pumpWidget(_page(layer: false));
      expect(find.byType(LiquidGlass), findsNothing);
      expect(find.byType(BackdropFilter), findsOneWidget);
    });

    testWidgets(
      'is a solid veil, with no blur and no layer, while the effects are lightened',
      (tester) async {
        Calm.chosen = EffectsLevel.light;
        await tester.pumpWidget(_page(layer: true));
        expect(find.byType(LiquidGlassLayer), findsNothing);
        expect(find.byType(LiquidGlass), findsNothing);
        final blur = tester.widget<BackdropFilter>(find.byType(BackdropFilter));
        expect(blur.enabled, isFalse);
      },
    );

    testWidgets(
      'turns solid and back as the system asks for less transparency',
      (tester) async {
        await tester.pumpWidget(_page(layer: true));
        expect(find.byType(LiquidGlass), findsOneWidget);
        GlassConfig.reduceTransparency.value = true;
        await tester.pump();
        expect(find.byType(LiquidGlass), findsNothing);
        GlassConfig.reduceTransparency.value = false;
        await tester.pump();
        expect(find.byType(LiquidGlass), findsOneWidget);
      },
    );

    testWidgets(
      'alone content surface draws no LiquidGlass and no BackdropFilter',
      (tester) async {
        GlassConfig.refracts = true;
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Palette.dark),
            home: Scaffold(
              body: Center(
                child: Glass(
                  alone: true,
                  borderRadius: BorderRadius.circular(16),
                  child: const Text('card'),
                ),
              ),
            ),
          ),
        );
        expect(find.byType(LiquidGlass), findsNothing);
        expect(find.byType(BackdropFilter), findsNothing);
        expect(find.text('card'), findsOneWidget);
      },
    );

    testWidgets('a content surface is a flat see-through veil, in every mode', (tester) async {
      Color? fillOf() {
        final box = tester.widget<DecoratedBox>(
          find.descendant(of: find.byType(Glass), matching: find.byType(DecoratedBox)).first,
        );
        return (box.decoration as BoxDecoration).color;
      }

      Widget card(Palette p) => MaterialApp(
        theme: buildTheme(p),
        home: Scaffold(
          body: Center(
            child: Glass(
              alone: true,
              borderRadius: BorderRadius.circular(16),
              child: const Text('card'),
            ),
          ),
        ),
      );

      for (final palette in [Palette.dark, Palette.light]) {
        await tester.pumpWidget(card(palette));
        await tester.pumpAndSettle();
        expect(fillOf()!.a, lessThan(1));
        expect(find.descendant(of: find.byType(Glass), matching: find.byType(BackdropFilter)), findsNothing);
        expect(fillOf(), Glass.contentFill(palette));
        expect(fillOf(), isNot(palette.base));
        GlassConfig.reduceTransparency.value = true;
        await tester.pump();
        expect(fillOf(), Glass.contentFill(palette));
        GlassConfig.reduceTransparency.value = false;
      }
    });

    testWidgets(
      'alone live overlay refracts when full, blurs when fake, and turns solid when calm',
      (tester) async {
        GlassConfig.refracts = true;
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Palette.dark),
            home: Scaffold(
              body: Center(
                child: Glass(
                  alone: true,
                  live: true,
                  borderRadius: BorderRadius.circular(24),
                  child: const Text('sheet'),
                ),
              ),
            ),
          ),
        );
        expect(find.byType(LiquidGlass), findsOneWidget);

        GlassConfig.refracts = false;
        GlassConfig.setTint(0.6);
        await tester.pump();
        expect(find.byType(LiquidGlass), findsNothing);
        expect(find.byType(BackdropFilter), findsOneWidget);

        Calm.chosen = EffectsLevel.light;
        await tester.pump();
        final blur = tester.widget<BackdropFilter>(find.byType(BackdropFilter));
        expect(blur.enabled, isFalse);
      },
    );

    testWidgets(
      'squish wraps the glass in LiquidStretch unless motion is reduced',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Palette.dark),
            home: Scaffold(
              body: Center(
                child: Glass(
                  alone: true,
                  live: true,
                  squish: true,
                  borderRadius: BorderRadius.circular(24),
                  child: const SizedBox.square(dimension: 48),
                ),
              ),
            ),
          ),
        );
        expect(find.byType(LiquidStretch), findsOneWidget);

        Calm.chosen = EffectsLevel.light;
        await tester.pump();
        expect(find.byType(LiquidStretch), findsNothing);
      },
    );
  });

  group('GlassFade', () {
    testWidgets(
      'dissolves the glass under a layer and fades what has no layer',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Palette.light),
            home: const Scaffold(
              body: Column(
                children: [
                  GlassLayer(
                    child: GlassFade(visibility: 0.5, child: Text('layered')),
                  ),
                  GlassFade(visibility: 0.5, child: Text('plain')),
                ],
              ),
            ),
          ),
        );
        // Under a layer an Opacity would fade the writing and leave the glass: there is none
        expect(
          find.ancestor(
            of: find.text('layered'),
            matching: find.byType(Opacity),
          ),
          findsNothing,
        );
        expect(
          find.ancestor(of: find.text('plain'), matching: find.byType(Opacity)),
          findsOneWidget,
        );
      },
    );
  });

  group('the glass of a menu (deferTransition)', () {
    testWidgets(
      'defers while a sheet opens, then keeps the glass alive while dragged down',
      (tester) async {
        GlassConfig.refracts = true;
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Palette.light),
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    builder: (_) => const SizedBox(
                      height: 300,
                      child: Center(
                        child: Glass(
                          alone: true,
                          live: true,
                          deferTransition: true,
                          borderRadius: BorderRadius.all(Radius.circular(16)),
                          child: Text('sheet-glass'),
                        ),
                      ),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        // Mid-entry: deferred, no LiquidGlassLayer yet
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byType(LiquidGlassLayer), findsNothing);

        // Settled open: the glass has its layer
        await tester.pumpAndSettle();
        expect(find.byType(LiquidGlassLayer), findsOneWidget);

        // Drag the sheet part-way down (keeps route animation < 1.0 in forward direction):
        // the glass must stay mounted instead of flashing flat.
        final gesture = await tester.startGesture(
          tester.getCenter(find.text('sheet-glass')),
        );
        await gesture.moveBy(const Offset(0, 60));
        await tester.pump();
        expect(find.byType(LiquidGlassLayer), findsOneWidget);
        await gesture.up();
        await tester.pumpAndSettle();
      },
    );

    testWidgets('glass keeps what it holds when it turns from flat to live, built once', (tester) async {
      GlassConfig.refracts = true;
      _Born.count = 0;
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navigator, theme: buildTheme(Palette.light), home: const Scaffold(body: Text('home'))),
      );
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            body: Glass(
              alone: true,
              live: true,
              deferTransition: true,
              borderRadius: BorderRadius.circular(24),
              child: const _Born(Text('pinned')),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.ancestor(of: find.text('pinned'), matching: find.byType(LiquidGlass)), findsNothing);
      await tester.pumpAndSettle();
      expect(find.ancestor(of: find.text('pinned'), matching: find.byType(LiquidGlass)), findsOneWidget);
      // Moved from the flat glass to the live one, not built anew: a field being typed in keeps its words
      expect(_Born.count, 1);
    });
  });
}

/// Counts how many times it is built from scratch.
class _Born extends StatefulWidget {
  const _Born(this.child);

  final Widget child;
  static int count = 0;

  @override
  State<_Born> createState() => _BornState();
}

class _BornState extends State<_Born> {
  @override
  void initState() {
    super.initState();
    _Born.count++;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
