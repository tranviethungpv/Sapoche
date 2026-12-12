import 'package:sapoche/ui/widgets/glass.dart';
import 'package:sapoche/ui/widgets/liquid/glass_slider.dart';
import 'package:sapoche/ui/widgets/liquid/glass_switch.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sapoche/data/app_settings.dart';
import 'package:sapoche/data/calm.dart';
import 'package:sapoche/data/glass_config.dart';
import 'package:sapoche/strings.dart';

import 'pump_app.dart';

void main() {
  setUp(() {
    Calm.chosen = null;
    GlassConfig.reduceTransparency.value = false;
    GlassConfig.refracts = false;
    GlassConfig.setTint(GlassConfig.defaultTint);
    GlassConfig.chooseLiquid(null);
  });
  tearDown(() {
    Calm.chosen = null;
    GlassConfig.chooseLiquid(null);
    GlassConfig.reduceTransparency.value = false;
  });

  const slider = ValueKey('glass-tint');

  Future<GlassSlider> open(
    WidgetTester tester, {
    Map<String, Object> prefs = const {},
  }) async {
    await pumpApp(tester, prefs: prefs);
    await openTopic(tester, 'appearance');
    await tester.ensureVisible(find.byKey(slider));
    await tester.pumpAndSettle();
    return tester.widget<GlassSlider>(find.byKey(slider));
  }

  testWidgets(
    'Appearance has a Liquid Glass group with a slider from Clear to Tinted, at Default until it is moved',
    (tester) async {
      final bar = await open(tester);
      expect(find.text('LIQUID GLASS'), findsOneWidget);
      for (final word in [S.glassClear, S.glassDefault, S.glassTinted]) {
        expect(find.text(word), findsOneWidget);
      }
      expect(bar.value, GlassConfig.defaultTint);
      expect(bar.onChanged, isNotNull);
      // After Accent colour and before Effects
      final accent = tester
          .getTopLeft(find.text(S.accentColor.toUpperCase()))
          .dy;
      final glass = tester.getTopLeft(find.text('LIQUID GLASS')).dy;
      final effects = tester
          .getTopLeft(find.text(S.effectsTitle.toUpperCase()))
          .dy;
      expect(accent, lessThan(glass));
      expect(glass, lessThan(effects));
    },
  );

  testWidgets(
    'dragging it changes the glass at once and is kept when the finger lifts',
    (tester) async {
      await open(tester);
      await tester.drag(find.byKey(slider), const Offset(-400, 0));
      await tester.pumpAndSettle();
      expect(GlassConfig.tint.value, lessThan(0.2));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getDouble('glass_tint'), GlassConfig.tint.value);

      await tester.drag(find.byKey(slider), const Offset(800, 0));
      await tester.pumpAndSettle();
      expect(GlassConfig.tint.value, greaterThan(0.9));
      expect(prefs.getDouble('glass_tint'), GlassConfig.tint.value);
    },
  );

  testWidgets('its preview is the glass of the app, flat while the page slides as the pinned glass of a page is', (
    tester,
  ) async {
    await open(tester);
    final layer = tester.widget<GlassLayer>(
      find.descendant(of: find.byKey(const ValueKey('glass-preview')), matching: find.byType(GlassLayer)),
    );
    expect(layer.deferTransition, isTrue);
  });

  testWidgets('holds on Default near the middle', (tester) async {
    final bar = await open(tester);
    bar.onChanged!(0.53);
    await tester.pump();
    expect(GlassConfig.tint.value, GlassConfig.defaultTint);
    bar.onChanged!(0.6);
    await tester.pump();
    expect(GlassConfig.tint.value, 0.6);
  });

  testWidgets('the arrow keys move it and keep it, as a remote does on a TV', (
    tester,
  ) async {
    await open(tester);
    // The way a remote gets there: stop after stop until the slider has the focus
    for (var i = 0; i < 80; i++) {
      final held = FocusManager.instance.primaryFocus?.context;
      if (held != null &&
          (held.widget is GlassSlider ||
              held.findAncestorWidgetOfExactType<GlassSlider>() != null)) {
        break;
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(GlassConfig.tint.value, greaterThan(GlassConfig.defaultTint));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('glass_tint'), GlassConfig.tint.value);
  });

  testWidgets('a value that was kept comes back with the app', (tester) async {
    final bar = await open(tester, prefs: {'glass_tint': 0.2});
    expect(bar.value, 0.2);
    expect(GlassConfig.tint.value, 0.2);
    expect((await AppSettings.load()).glassTint, 0.2);
  });

  testWidgets('is locked, and says why, while the effects are Light', (
    tester,
  ) async {
    final bar = await open(tester, prefs: {'effects': 'light', 'liquid_glass': true});
    expect(bar.onChanged, isNull);
    expect(find.text(S.glassHelpSolid), findsOneWidget);
  });

  testWidgets(
    'is locked while the system asks for less transparency, and free again after',
    (tester) async {
      await open(tester);
      GlassConfig.reduceTransparency.value = true;
      await tester.pump();
      expect(tester.widget<GlassSlider>(find.byKey(slider)).onChanged, isNull);
      expect(find.text(S.glassHelpSolid), findsOneWidget);
      GlassConfig.reduceTransparency.value = false;
      await tester.pump();
      expect(tester.widget<GlassSlider>(find.byKey(slider)).onChanged, isNotNull);
    },
  );

  testWidgets(
    'says that a device that cannot bend the glass draws it blurred',
    (tester) async {
      await open(tester);
      expect(find.textContaining(S.glassHelpNoBend), findsOneWidget);
    },
  );

  testWidgets('says nothing of the sort on a device that can', (tester) async {
    GlassConfig.refracts = true;
    await open(tester);
    expect(find.textContaining(S.glassHelpNoBend), findsNothing);
    expect(find.text(S.glassHelp), findsOneWidget);
  });

  testWidgets('has its words in Vietnamese too', (tester) async {
    await pumpApp(tester, prefs: {'language': 'vi'});
    await openTopic(tester, 'appearance');
    await tester.ensureVisible(find.byKey(slider));
    expect(find.text('Trong'), findsOneWidget);
    expect(find.text('Mặc định'), findsOneWidget);
    expect(find.text('Đậm'), findsOneWidget);
  });

  group('the switch for Liquid Glass', () {
    const liquid = ValueKey('liquid-switch');

    testWidgets('is on by default, and turning it off keeps the classic look, hides the slider and is kept', (tester) async {
      await pumpApp(tester);
      await openTopic(tester, 'appearance');
      await tester.ensureVisible(find.byKey(liquid));
      await tester.pumpAndSettle();
      expect(tester.widget<GlassSwitchTile>(find.byKey(liquid)).value, isTrue);
      expect(find.byKey(slider), findsOneWidget);

      await tester.tap(find.byKey(liquid));
      await tester.pumpAndSettle();
      expect(GlassConfig.liquid.value, isFalse);
      expect(GlassConfig.mode, GlassMode.solid);
      expect(find.byKey(slider), findsNothing);
      expect(find.descendant(of: find.byKey(liquid), matching: find.byType(Switch)), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('liquid_glass'), isFalse);

      await tester.tap(find.byKey(liquid));
      await tester.pumpAndSettle();
      expect(GlassConfig.liquid.value, isTrue);
      expect(find.byKey(slider), findsOneWidget);
      expect(prefs.getBool('liquid_glass'), isTrue);
    });

    testWidgets('off, kept, comes back with the app', (tester) async {
      await pumpApp(tester, prefs: const {'liquid_glass': false});
      expect(GlassConfig.liquid.value, isFalse);
    });

    testWidgets('on, kept, comes back with the app on a weak phone, which would have picked classic', (tester) async {
      Calm.chosen = null;
      Calm.weak = true;
      addTearDown(() => Calm.weak = false);
      await pumpApp(tester, prefs: const {'liquid_glass': true});
      expect(GlassConfig.liquid.value, isTrue);
    });

    testWidgets('a weak phone that has not chosen is classic', (tester) async {
      Calm.weak = true;
      addTearDown(() => Calm.weak = false);
      await pumpApp(tester);
      expect(GlassConfig.liquid.value, isFalse);
    });
  });
}
