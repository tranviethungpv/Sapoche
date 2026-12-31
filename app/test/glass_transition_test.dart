import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';
import 'package:sapoche/data/app_settings.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/calm.dart';
import 'package:sapoche/data/glass_config.dart';
import 'package:sapoche/theme/palette.dart';
import 'package:sapoche/theme/theme.dart';
import 'package:sapoche/ui/now_playing_page.dart';
import 'package:sapoche/ui/player_sheet.dart';
import 'package:sapoche/ui/widgets/glass.dart';
import 'package:sapoche/ui/widgets/liquid/glass_segmented.dart';
import 'package:sapoche/ui/widgets/liquid/glass_slider.dart';
import 'package:sapoche/ui/widgets/liquid/glass_snack_bar.dart';
import 'package:sapoche/ui/widgets/liquid/glass_surfaces.dart';
import 'package:sapoche/ui/widgets/liquid/glass_switch.dart';
import 'package:sapoche/ui/widgets/mini_player.dart';
import 'package:sapoche/ui/widgets/player_bar.dart';

import 'fake_backend.dart';
import 'pump_app.dart';

const _frame = Duration(milliseconds: 16);

/// How much of the glass at [glass] is seen; fails if it is not glass, or if something round it fades it as a picture, in
/// which its blur has nothing to read until the fade is over (the hitch the owner saw, 2026-12-23).
double _seen(WidgetTester tester, Finder glass, {required String at}) {
  final real = GlassConfig.refracts
      ? find.descendant(of: glass, matching: find.byType(LiquidGlassLayer))
      : find.descendant(of: glass, matching: find.byWidgetPredicate((w) => w is BackdropFilter && w.enabled));
  final seen = tester
      .widgetList<LiquidGlassVisibility>(find.ancestor(of: glass, matching: find.byType(LiquidGlassVisibility)))
      .fold(1.0, (all, v) => all * v.visibility);
  if (seen > 0) expect(real, findsWidgets, reason: 'flat instead of glass $at');
  RenderObject? above = tester.renderObject(glass).parent;
  while (above != null) {
    final faded = switch (above) {
      RenderOpacity(:final opacity) => opacity,
      RenderAnimatedOpacity(:final opacity) => opacity.value,
      _ => 1.0,
    };
    expect(faded, 1, reason: 'the glass is inside a fade $at');
    above = above.parent;
  }
  return seen;
}

/// Follows the glass at [glass] frame by frame until nothing moves: it is glass in each, and comes ([to] 1) or goes with
/// no jump. An alert, a menu and a toast are up within a third of their way, so a frame is a good part of that.
Future<void> _follow(WidgetTester tester, Finder glass, {required double to}) async {
  double? last;
  for (var i = 0; i < 60 && glass.evaluate().isNotEmpty; i++) {
    final now = _seen(tester, glass, at: 'in frame $i on the way to $to');
    if (last != null) expect((now - last).abs(), lessThan(0.45), reason: 'a jump in frame $i');
    last = now;
    await tester.pump(_frame);
  }
  if (to == 1) {
    expect(last, 1);
  } else {
    expect(glass, findsNothing);
    expect(last, lessThan(0.45), reason: 'it was still seen when it went');
  }
}

Future<void> _page(WidgetTester tester, void Function(BuildContext) open, {bool reduce = false}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = const Size(400, 800);
  addTearDown(tester.view.reset);
  if (reduce) {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Palette.light),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(onPressed: () => open(context), child: const Text('Open')),
          ),
        ),
      ),
    ),
  );
}

void main() {
  void reset() {
    Calm.chosen = null;
    GlassConfig.chooseLiquid(null);
    GlassConfig.reduceTransparency.value = false;
    GlassConfig.refracts = false;
  }

  setUp(reset);
  tearDown(reset);

  void menu(BuildContext context) => showGlassMenu<String>(
    context,
    entries: const [PopupMenuItem(value: 'a', child: Text('Line'))],
    origin: const Rect.fromLTWH(180, 380, 40, 40),
    place: (window, _) => (RelativeRect.fromRect(const Rect.fromLTWH(180, 380, 40, 40), Offset.zero & window), 0),
  );
  void alert(BuildContext context) => showGlassDialog<void>(
    context: context,
    builder: (_) => const GlassAlertDialog(title: Text('Line')),
  );
  void sheet(BuildContext context) => showGlassSheet<void>(
    context: context,
    builder: (_) => const SizedBox(height: 200, child: Text('Line')),
  );

  for (final refracts in [true, false]) {
    group(refracts ? 'glass that bends' : 'glass that only blurs (the web)', () {
      for (final (name, open) in [('a menu', menu), ('an alert', alert), ('a sheet', sheet)]) {
        for (final reduce in [false, true]) {
          testWidgets('$name is glass from its first frame to its last${reduce ? ', with less motion' : ''}', (tester) async {
            GlassConfig.refracts = refracts;
            await _page(tester, open, reduce: reduce);
            await tester.tap(find.text('Open'));
            await tester.pump();
            final glass = find.ancestor(of: find.text('Line'), matching: find.byType(Glass));
            expect(glass, findsOneWidget);
            await _follow(tester, glass, to: 1);
            tester.state<NavigatorState>(find.byType(Navigator)).pop();
            await tester.pump();
            if (name == 'a sheet' && !reduce) {
              // It goes by sliding out of the window, all there
              for (var i = 0; i < 40 && glass.evaluate().isNotEmpty; i++) {
                expect(_seen(tester, glass, at: 'sliding out'), 1);
                await tester.pump(_frame);
              }
              expect(glass, findsNothing);
            } else {
              await _follow(tester, glass, to: 0);
            }
          });
        }
      }

      testWidgets('a toast is glass from its first frame to its last', (tester) async {
        GlassConfig.refracts = refracts;
        await _page(tester, (context) {
          ScaffoldMessenger.of(context).showSnackBar(GlassSnackBar(content: const Text('Line')));
        });
        await tester.tap(find.text('Open'));
        await tester.pump();
        await tester.pump();
        final glass = find.ancestor(of: find.text('Line'), matching: find.byType(Glass));
        expect(glass, findsOneWidget);
        await _follow(tester, glass, to: 1);
        tester.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger)).hideCurrentSnackBar();
        await tester.pump();
        await _follow(tester, glass, to: 0);
      });
    });
  }

  testWidgets('solid glass fades as well, words and all', (tester) async {
    GlassConfig.reduceTransparency.value = true;
    await _page(tester, alert);
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(_frame);
    double words() => tester
        .widgetList<Opacity>(find.ancestor(of: find.text('Line'), matching: find.byType(Opacity)))
        .fold(1, (all, o) => all * o.opacity);
    expect(words(), inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(words(), 1);
  });

  testWidgets('the mini player comes and goes with its glass, which nothing fades from outside', (tester) async {
    final (backend, _) = await pumpApp(tester, listen: false);
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    backend.emit(StateEvent(sampleRoom(local: true, songs: 0, phase: 'idle')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    backend.emit(StateEvent(sampleRoom(local: true)));
    await tester.pump();
    final seen = <double>[];
    for (var i = 0; i < 40; i++) {
      await tester.pump(_frame);
      final glass = find.descendant(of: find.byType(MiniPlayerCapsule), matching: find.byType(LiquidGlass));
      if (glass.evaluate().isEmpty) continue;
      seen.add(LiquidGlassVisibility.of(tester.element(glass)));
      for (final shape in tester.elementList(find.byType(LiquidGlass))) {
        shape.visitAncestorElements((above) {
          expect(above.widget, isNot(anyOf(isA<Opacity>(), isA<FadeTransition>(), isA<AnimatedOpacity>())));
          return above.widget is! LiquidGlassLayer;
        });
      }
    }
    expect(seen.first, lessThan(0.5));
    expect(seen.last, 1);
  });

  testWidgets('the shadow of glass is as faint as the glass', (tester) async {
    await tester.pumpWidget(
      const LiquidGlassVisibility(
        visibility: 0.5,
        child: GlassShadow(
          borderRadius: BorderRadius.zero,
          shadows: [BoxShadow(color: Color(0x80000000))],
          child: SizedBox(),
        ),
      ),
    );
    final box = tester.widget<DecoratedBox>(find.byType(DecoratedBox)).decoration as BoxDecoration;
    expect(box.boxShadow!.single.color.a, closeTo(0.25, 0.01));
  });

  testWidgets('the lens of a switch, a slider and segments comes in over the thumb and does not take its place at once', (
    tester,
  ) async {
    GlassConfig.refracts = true;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Palette.light),
        home: Scaffold(
          body: Column(
            children: [
              GlassSwitch(value: false, onChanged: (_) {}),
              GlassSlider(value: 0.5, onChanged: (_) {}),
              GlassSegmented<int>(
                segments: const [
                  ButtonSegment(value: 0, label: Text('One')),
                  ButtonSegment(value: 1, label: Text('Two')),
                ],
                selected: const {0},
                onSelectionChanged: (_) {},
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final control in [GlassSwitch, GlassSlider, GlassSegmented<int>]) {
      final lens = find.descendant(
        of: find.byType(control),
        matching: find.byWidgetPredicate((w) => w is Glass && w.clear),
      );
      expect(lens, findsNothing, reason: 'nothing to pay for at rest');
      final box = tester.getRect(find.byType(control));
      final held = control != GlassSwitch && control != GlassSlider;
      final finger = await tester.startGesture(held ? box.centerLeft + const Offset(40, 0) : box.center);
      if (held) await tester.pump(const Duration(milliseconds: 600));
      final seen = <double>[];
      for (var i = 0; i < 40; i++) {
        await tester.pump(_frame);
        if (lens.evaluate().isNotEmpty) seen.add(_seen(tester, lens, at: 'under the finger'));
      }
      expect(seen.first, lessThan(0.35), reason: '$control');
      expect(seen.last, closeTo(1, 0.01), reason: '$control');
      await finger.up();
      final down = <double>[];
      for (var i = 0; i < 60; i++) {
        await tester.pump(_frame);
        if (lens.evaluate().isNotEmpty) down.add(_seen(tester, lens, at: 'let go'));
      }
      expect(lens, findsNothing);
      expect(down.last, lessThan(0.35), reason: '$control');
    }
  });

  group('the player on its way to the mini player', () {
    for (final style in PlayerStyle.values) {
      for (final (w, h, bar) in [(393.0, 852.0, MiniPlayerCapsule), (1280.0, 800.0, PlayerBarBody)]) {
        testWidgets('${style.name} ${w.toInt()}x${h.toInt()}: ends in the mini player itself, glass and cover and all', (tester) async {
          final (backend, _) = await pumpApp(tester, prefs: {'player_style': style.name});
          // The app of the tests stands still in a window of its own
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
          tester.view
            ..devicePixelRatio = 1
            ..physicalSize = Size(w, h);
          backend.emit(StateEvent(sampleRoom()));
          await tester.pump(const Duration(milliseconds: 500));
          await tester.pump(const Duration(milliseconds: 500));
          final sheet = PlayerSheetScope.of(tester.element(find.byType(bar)));
          final rest = tester.getRect(find.byType(bar));
          final cover = tester.getRect(find.byKey(sheet.miniCover));

          sheet.open();
          await tester.pump();
          for (var i = 0; i < 50; i++) {
            await tester.pump(_frame);
          }
          expect(sheet.position.value, 1);
          sheet.close();
          await tester.pump();
          await tester.pump(_frame);

          double? page;
          var riding = 0;
          Rect? flown;
          while (sheet.position.value > 0) {
            // The one capsule there is, in a layer of glass that holds nothing else: with the tabs in it the layer would
            // change its height in every frame, which left a strip of their old edge under them
            expect(find.byType(bar), findsOneWidget, reason: 'no picture of it besides');
            final layer = find.ancestor(of: find.byType(bar), matching: find.byType(LiquidGlassLayer)).first;
            expect(find.descendant(of: layer, matching: find.byType(LiquidGlass)), findsOneWidget);
            page = tester
                .widgetList<Opacity>(find.ancestor(of: find.byType(NowPlayingPage), matching: find.byType(Opacity)))
                .fold<double>(1, (all, o) => all * o.opacity);
            if (sheet.eased < PlayerSheetController.solid) {
              riding++;
              expect(
                tester.getTopLeft(find.byType(bar)).dy,
                closeTo(tester.getTopLeft(find.byType(NowPlayingPage)).dy, 0.5),
                reason: 'at the top edge of the sheet',
              );
            }
            final flight = find.byKey(const ValueKey('cover-in-flight'));
            if (sheet.coverFlies!() && sheet.eased < 0.02) flown = tester.getRect(flight);
            await tester.pump(_frame);
          }
          expect(riding, greaterThan(3));
          expect(page, lessThan(0.05), reason: 'nothing left of the page to take away in the last frame');
          expect(find.byType(NowPlayingPage), findsNothing);
          expect(tester.getRect(find.byType(bar)), rest);
          expect(
            find.ancestor(of: find.byType(bar), matching: find.byType(LiquidGlassLayer)),
            findsOneWidget,
            reason: 'one layer at rest, which is cheaper',
          );
          if (flown != null) {
            expect(flown.left, closeTo(cover.left, 2));
            expect(flown.width, closeTo(cover.width, 3));
          }
        });
      }
    }

    testWidgets('goes with the cover and all where a card has taken the place of the mini player', (tester) async {
      final (backend, _) = await pumpApp(tester, prefs: {'player_style': PlayerStyle.spotify.name});
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(393, 852);
      backend.emit(StateEvent(sampleRoom()));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      final sheet = PlayerSheetScope.of(tester.element(find.byType(MiniPlayerCapsule)));
      double mini() =>
          tester.widget<GlassFade>(find.ancestor(of: find.byType(MiniPlayer), matching: find.byType(GlassFade))).visibility;
      expect(mini(), 0, reason: 'the card of the room is in view');

      sheet.open();
      await tester.pump();
      for (var i = 0; i < 50; i++) {
        await tester.pump(_frame);
      }
      expect(sheet.position.value, 1);
      sheet.close();
      await tester.pump();
      double? cover;
      while (sheet.position.value > 0) {
        if (sheet.eased < PlayerSheetController.solid) {
          expect(mini(), 0, reason: 'not seen on its way out');
          cover = tester
              .widgetList<Opacity>(
                find.ancestor(of: find.byKey(const ValueKey('cover-in-flight')), matching: find.byType(Opacity)),
              )
              .fold<double>(1, (all, o) => all * o.opacity);
        }
        await tester.pump(_frame);
      }
      expect(cover, lessThan(0.05), reason: 'nothing left of the cover to take away in the last frame');
    });
  });
}
