import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart' show LiquidGlassVisibility;
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/calm.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/music_models.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/theme/palette.dart';
import 'package:sapoche/theme/theme.dart';
import 'package:sapoche/ui/widgets/liquid/glass_surfaces.dart';
import 'package:sapoche/ui/widgets/liquid/sheet_detents.dart';
import 'package:sapoche/ui/widgets/menu_lines.dart';
import 'package:sapoche/ui/widgets/motion.dart';
import 'package:sapoche/ui/widgets/track_tile.dart';

import 'pump_app.dart';

const _frame = Duration(milliseconds: 16);

/// A page with one button in the middle of a phone (or at [at]), which calls [onPressed] with its own context.
Future<void> _page(
  WidgetTester tester,
  void Function(BuildContext context) onPressed, {
  bool reduce = false,
  Size size = const Size(400, 800),
  Alignment at = Alignment.center,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
  if (reduce) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Palette.light),
      home: Scaffold(
        body: Align(
          alignment: at,
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => onPressed(context),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _tapOpen(WidgetTester tester) async {
  await tester.tap(find.text('Open'));
  await tester.pump();
  await tester.pump(_frame);
}

/// How opaque [finder] is drawn: every fade over it together, and how much its glass is seen.
double _opacity(WidgetTester tester, Finder finder) =>
    tester
        .widgetList<FadeTransition>(
          find.ancestor(of: finder, matching: find.byType(FadeTransition)),
        )
        .fold(1.0, (all, fade) => all * fade.opacity.value) *
    tester
        .widgetList<LiquidGlassVisibility>(
          find.ancestor(of: finder, matching: find.byType(LiquidGlassVisibility)),
        )
        .fold(1.0, (all, glass) => all * glass.visibility);

/// Catches the lines of the diary.
List<String> _diary() {
  final lines = <String>[];
  AppLog.attach(
    (line, {tag = 'ui', level}) async =>
        lines.add('${level?.letter} [$tag] $line'),
  );
  addTearDown(() => AppLog.attach((_, {tag = '', level}) async {}));
  return lines;
}

void main() {
  tearDown(() => Calm.chosen = null);

  testWidgets('an iPhone that asks for less motion is heard', (tester) async {
    await pumpApp(tester, listen: false);
    await tester.pumpAndSettle();
    BuildContext page() => tester.element(find.byType(Overlay).first);
    for (final (features, still) in const [
      (FakeAccessibilityFeatures(), false),
      (FakeAccessibilityFeatures(reduceMotion: true), true),
      (FakeAccessibilityFeatures(disableAnimations: true), true),
    ]) {
      tester.platformDispatcher.accessibilityFeaturesTestValue = features;
      await tester.pump();
      expect(MediaQuery.disableAnimationsOf(page()), still, reason: '$features');
      expect(Motion.pace(page()), still ? MotionPace.fade : MotionPace.full);
    }
  });

  group('an alert', () {
    void ask(BuildContext context) => showGlassDialog<void>(
      context: context,
      builder: (context) => GlassAlertDialog.asking(
        'Delete it? It cannot be brought back.',
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    test('has its question as its title, and the rest under it', () {
      expect(GlassAlertDialog.headOf('Delete it? For good.'), ('Delete it?', 'For good.'));
      expect(GlassAlertDialog.headOf('Delete it?'), ('Delete it?', null));
      expect(GlassAlertDialog.headOf('No question.'), ('No question.', null));
    });

    testWidgets('settles from a little larger as it fades in', (tester) async {
      await _page(tester, ask);
      await _tapOpen(tester);
      final early = tester.getSize(find.text('Delete it?')).width;
      final drawn = tester.getRect(find.text('Delete it?')).width;
      expect(drawn, greaterThan(early * 1.02));
      expect(_opacity(tester, find.text('Delete it?')), lessThan(1));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.text('Delete it?')).width, closeTo(early, 0.01));
      expect(find.text('It cannot be brought back.'), findsOneWidget);
    });

    testWidgets('only fades while the system asks for less motion', (tester) async {
      await _page(tester, ask, reduce: true);
      await _tapOpen(tester);
      final title = find.text('Delete it?');
      expect(tester.getRect(title).width, closeTo(tester.getSize(title).width, 0.01));
      expect(_opacity(tester, title), inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(_opacity(tester, title), 1);
    });

    testWidgets('is there at once at the Light effects', (tester) async {
      Calm.chosen = EffectsLevel.light;
      await _page(tester, ask);
      await _tapOpen(tester);
      expect(_opacity(tester, find.text('Delete it?')), 1);
    });

    testWidgets('lets go of what it draws only once it is gone', (tester) async {
      var gone = false;
      await _page(
        tester,
        (context) => showGlassDialog<void>(
          context: context,
          onGone: () => gone = true,
          builder: (context) => const GlassAlertDialog(title: Text('Name')),
        ),
      );
      await _tapOpen(tester);
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.text('Name'))).pop();
      await tester.pump();
      await tester.pump(_frame);
      expect(gone, isFalse);
      await tester.pumpAndSettle();
      expect(gone, isTrue);
    });
  });

  group('a menu', () {
    void open(BuildContext context) => showPopup(
      context,
      lines: const [
        MenuLine('one', Icons.add, 'First line'),
        MenuLine('two', Icons.add, 'Second line'),
      ],
    );

    testWidgets('grows out of its button', (tester) async {
      await _page(tester, open, at: Alignment.topRight);
      final button = tester.getRect(find.text('Open')).center;
      await _tapOpen(tester);
      await tester.pump(_frame);
      final early = tester.getRect(find.byType(GlassMenuBody<String>));
      await tester.pumpAndSettle();
      final still = tester.getRect(find.byType(GlassMenuBody<String>));
      expect(tester.takeException(), isNull);
      expect(still.right, closeTo(400 - 8, 1), reason: 'at the edge its button is by');
      expect(still.top, greaterThanOrEqualTo(button.dy));
      expect(early.width, lessThan(still.width * 0.8));
      expect(
        (early.center - button).distance,
        lessThan((still.center - button).distance),
        reason: 'small, it is by the button',
      );
    });

    testWidgets('only fades while the system asks for less motion', (tester) async {
      await _page(tester, open, reduce: true);
      await _tapOpen(tester);
      final menu = find.byType(GlassMenuBody<String>);
      final early = tester.getRect(menu);
      expect(_opacity(tester, menu), inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(tester.getRect(menu), early);
    });

    testWidgets('gives what was chosen, and nothing for a touch beside it', (tester) async {
      final answers = <String?>[];
      await _page(tester, (context) async {
        answers.add(
          await showPopup(
            context,
            lines: const [MenuLine('one', Icons.add, 'First line')],
          ),
        );
      });
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('First line'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(answers, ['one', null]);
    });
  });

  group('a finger resting on a song', () {
    setUp(MenuPreview.reset);

    Future<void> songs(WidgetTester tester, {Size size = const Size(540, 1200), double status = 40}) async {
      final (backend, _) = await pumpApp(tester, listen: false);
      // With a status bar, which a page has already kept clear of: a menu over it does not know of it from there
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = size
        ..padding = FakeViewPadding(top: status)
        ..viewPadding = FakeViewPadding(top: status);
      backend.searchResults = [
        for (var i = 0; i < 12; i++)
          MusicTrack(
            videoId: 'hold${i}xxxxxx',
            title: 'Hold $i',
            artist: 'Artist',
            durMs: 180000,
            isSong: true,
          ),
      ];
      backend.emit(const StateEvent(RoomSnapshot()));
      backend.emit(const LibraryEvent());
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(S.tabSearch));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'hold');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
    }

    final lifted = find.byKey(const ValueKey('menu-preview'));
    final menu = find.byType(GlassMenuBody<String>);

    testWidgets('lifts its row, with the menu beside it and not over it', (tester) async {
      final lines = _diary();
      await songs(tester);
      final row = tester.getRect(find.byType(TrackTile).first);
      await tester.longPress(find.byType(TrackTile).first);
      await tester.pumpAndSettle();
      expect(lifted, findsOneWidget);
      final place = tester.getRect(lifted);
      expect(place.overlaps(row), isTrue);
      expect(place.overlaps(tester.getRect(menu)), isFalse);
      expect(lines.where((l) => l.contains('preview skipped')), isEmpty);
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(lifted, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('goes up with its row where the menu has no room under it or over it', (tester) async {
      await songs(tester, size: const Size(540, 760));
      // Whichever song it is
      for (var i = 0; i < 6; i++) {
        final song = find.byType(TrackTile).at(i);
        await tester.longPress(song);
        await tester.pumpAndSettle();
        final place = tester.getRect(lifted);
        final box = tester.getRect(menu);
        expect(place.overlaps(box), isFalse, reason: 'song $i: $place, $box');
        expect(place.top, greaterThanOrEqualTo(40), reason: 'song $i');
        expect(box.top, greaterThanOrEqualTo(40), reason: 'song $i');
        expect(tester.takeException(), isNull);
        await tester.tapAt(const Offset(2, 2));
        await tester.pumpAndSettle();
      }
    });

    testWidgets('has the menu without the row where there is no room for both, and says so', (tester) async {
      final lines = _diary();
      await songs(tester, size: const Size(700, 340), status: 0);
      final rows = find.byType(TrackTile).hitTestable();
      await tester.longPress(rows.first);
      await tester.pumpAndSettle();
      expect(menu, findsOneWidget);
      expect(lifted, findsNothing);
      expect(
        lines.where((l) => l == 'W [ui] menu preview skipped: no-room'),
        hasLength(1),
      );
    });

    testWidgets('the "…" of the row opens the menu alone', (tester) async {
      await songs(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(TrackTile).first,
          matching: find.byType(IconButton),
        ),
      );
      await tester.pumpAndSettle();
      expect(menu, findsOneWidget);
      expect(lifted, findsNothing);
    });
  });

  group('a long sheet', () {
    void Function(BuildContext) sheet(int lines) => (context) => showGlassSheet<void>(
      context: context,
      isScrollControlled: true,
      detents: true,
      sheetAnimationStyle: Motion.sheet(context),
      builder: (_) => SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < lines; i++)
              SizedBox(height: 50, width: 300, child: Text('Line $i')),
          ],
        ),
      ),
    );
    double height(WidgetTester tester) => tester.getSize(find.byType(SheetDetents)).height;

    testWidgets('opens at half of the window, grows to a pull before it scrolls, and closes to one down', (tester) async {
      await _page(tester, sheet(40));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(height(tester), closeTo(800 * SheetHeight.medium, 1));

      await tester.drag(find.text('Line 3'), const Offset(0, -250));
      await tester.pumpAndSettle();
      expect(height(tester), closeTo(800 * SheetHeight.large, 1));
      final first = tester.getTopLeft(find.text('Line 3')).dy;
      await tester.drag(find.text('Line 8'), const Offset(0, -100));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('Line 3')).dy, lessThan(first - 50), reason: 'now it scrolls');

      await tester.drag(find.text('Line 8'), const Offset(0, 420));
      await tester.pumpAndSettle();
      expect(height(tester), closeTo(800 * SheetHeight.medium, 1));
      await tester.drag(find.text('Line 1'), const Offset(0, 330));
      await tester.pumpAndSettle();
      expect(find.byType(SheetDetents), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('is pulled by its grip, and turned up and down by a screen reader', (tester) async {
      final semantics = tester.ensureSemantics();
      await _page(tester, sheet(40));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(SheetGrip), const Offset(0, -260));
      await tester.pumpAndSettle();
      expect(height(tester), closeTo(800 * SheetHeight.large, 1));
      final grip = find.bySemanticsLabel(S.sheetSize);
      tester.semantics.performAction(
        find.semantics.byLabel(S.sheetSize),
        SemanticsAction.decrease,
      );
      await tester.pumpAndSettle();
      expect(height(tester), closeTo(800 * SheetHeight.medium, 1));
      expect(grip, findsOneWidget);
      semantics.dispose();
    });

    testWidgets('that is short is as high as what is in it', (tester) async {
      await _page(tester, sheet(3));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(height(tester), lessThan(200));
      await tester.drag(find.byType(SheetGrip), const Offset(0, -260));
      await tester.pumpAndSettle();
      expect(height(tester), lessThan(200));
    });

    for (final count in [6, 60]) {
      testWidgets('stays under a finger that pulls the grip of $count rows down and up again', (tester) async {
        await _page(tester, sheet(count));
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        final grip = find.byType(SheetGrip);
        final top = tester.getTopLeft(grip).dy;
        final finger = await tester.startGesture(tester.getCenter(grip));
        await finger.moveBy(const Offset(0, 30));
        await tester.pump(_frame);
        for (final step in [40.0, 40.0, 40.0, -40.0, 40.0]) {
          final before = tester.getTopLeft(grip).dy;
          await finger.moveBy(Offset(0, step));
          await tester.pump(_frame);
          await tester.pump(_frame);
          expect(tester.takeException(), isNull);
          expect(tester.getTopLeft(grip).dy - before, moreOrLessEquals(step, epsilon: 1));
        }
        expect(tester.getTopLeft(grip).dy, greaterThan(top + 100));
        await finger.up();
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(grip).dy, moreOrLessEquals(top, epsilon: 1));
      });
    }

    testWidgets('has one height in a low window', (tester) async {
      await _page(tester, sheet(40), size: const Size(800, 400));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(height(tester), greaterThan(400 * 0.9));
    });

    testWidgets('stands in its place and fades while the system asks for less motion', (tester) async {
      await _page(tester, sheet(3), reduce: true);
      await _tapOpen(tester);
      final early = tester.getRect(find.text('Line 0'));
      expect(_opacity(tester, find.text('Line 0')), inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.text('Line 0')), early);
      expect(_opacity(tester, find.text('Line 0')), 1);
      await tester.tapAt(const Offset(200, 20));
      await tester.pumpAndSettle();
      expect(find.text('Line 0'), findsNothing);
    });
  });
}
