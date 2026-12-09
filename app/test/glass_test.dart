import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:sapoche/data/calm.dart';
import 'package:sapoche/data/glass_config.dart';
import 'package:sapoche/theme/palette.dart';
import 'package:sapoche/theme/theme.dart';
import 'package:sapoche/ui/widgets/glass.dart';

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
    GlassConfig.reduceTransparency.value = false;
    GlassConfig.refracts = false;
    GlassConfig.setTint(GlassConfig.defaultTint);
  });
  tearDown(() {
    Calm.chosen = null;
    GlassConfig.reduceTransparency.value = false;
    GlassConfig.refracts = false;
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
}
