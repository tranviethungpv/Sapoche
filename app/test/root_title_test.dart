import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/ui/home_shell.dart';
import 'package:sapoche/ui/widgets/root_title.dart';
import 'package:sapoche/ui/widgets/under_bar_fade.dart';

import 'adaptive_test.dart' show pumpAt;
import 'fake_backend.dart';
import 'landscape_test.dart' show resize;
import 'pump_app.dart';
import 'shots/shot_data.dart' show fillLibrary;

/// The name of the first page of a tab comes back small in the middle of the top once its large title has scrolled away.
void main() {
  final small = find.byKey(const ValueKey('small-title'));

  String nameOf(WidgetTester tester) =>
      tester.widget<Text>(find.descendant(of: small, matching: find.byType(Text))).data!;

  Future<void> drag(WidgetTester tester, double dy) async {
    final window = tester.view.physicalSize / tester.view.devicePixelRatio;
    await tester.dragFrom(Offset(window.width * 0.6, window.height * 0.5), Offset(0, dy));
    await tester.pumpAndSettle();
  }

  for (final tab in [S.tabHome, S.tabLibrary, S.tabRoom]) {
    testWidgets('on $tab', (tester) async {
      final (backend, _) = await pumpApp(tester, prepare: fillLibrary);
      // Low enough for every page to have something to scroll
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(540, 600);
      backend.emit(StateEvent(sampleRoom(songs: 40)));
      await tester.pumpAndSettle();
      if (tab != S.tabRoom) {
        await tester.tap(find.text(tab).last);
        await tester.pumpAndSettle();
      }
      expect(small, findsNothing);

      await drag(tester, -250);
      expect(small, findsOneWidget);
      if (tab != S.tabRoom) expect(nameOf(tester), tab);
      if (tab == S.tabLibrary) {
        // Clear of the pill of making and choosing at the right
        final name = tester.getRect(find.descendant(of: small, matching: find.byType(Text)));
        expect(name.right, lessThan(tester.getRect(find.byTooltip(S.newPlaylist)).left - 8));
      }
      expect(tester.getRect(small).center.dx, closeTo(270, 0.5));
      expect(tester.getRect(small).height, lessThanOrEqualTo(48));

      await drag(tester, 600);
      expect(small, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('not under the tabs at the top of a tablet, where the lit tab is the name', (tester) async {
    final backend = await pumpAt(tester, 820, 600);
    expect(HomeShell.layoutOf(tester.element(find.byType(Scaffold).first)), ShellLayout.tabs);
    backend.emit(StateEvent(sampleRoom(songs: 40)));
    await tester.tap(find.text(S.tabRoom).first);
    await tester.pumpAndSettle();
    RenderUnderBarFade fade() => tester.renderObject(find.descendant(of: find.byType(RootTitle), matching: find.byType(TopFade)).first);
    expect(fade().leftAt(0), 1);
    await drag(tester, -250);
    expect(small, findsNothing);
    // The clock over the tabs still does not stand on what scrolls by
    expect(fade().leftAt(0), 0);
    expect(fade().leftAt(60), 1);
    // Turned, the same page beside the sidebar has it
    await resize(tester, 1180, 600);
    await drag(tester, -100);
    expect(small, findsOneWidget);
  });

  testWidgets('a taskbar with icons at the foot of a tablet has the page fade out under it, the line of the gestures not', (tester) async {
    final fade = find.byKey(const ValueKey('taskbar-fade'));
    await pumpAt(tester, 1180, 800);
    expect(fade, findsNothing);
    for (final (bottom, shown) in [(24.0, false), (48.0, true)]) {
      tester.view
        ..viewPadding = FakeViewPadding(bottom: bottom * tester.view.devicePixelRatio)
        ..padding = FakeViewPadding(bottom: bottom * tester.view.devicePixelRatio);
      await tester.pumpAndSettle();
      expect(fade, shown ? findsOneWidget : findsNothing, reason: '$bottom');
    }
    final rect = tester.getRect(fade);
    expect(rect.bottom, 800);
    expect(rect.height, 72);
    expect(rect.left, 280, reason: 'the sidebar has its own ground');
  });
}
