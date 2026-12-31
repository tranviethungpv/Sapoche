import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/ui/home_shell.dart';
import 'package:sapoche/ui/widgets/glass.dart';

import 'fake_backend.dart';
import 'pump_app.dart';

void main() {
  testWidgets('only a full-width library root shares the header and bars', (
    t,
  ) async {
    final (backend, _) = await pumpApp(t, listen: false);
    backend.emit(StateEvent(sampleRoom(phase: 'paused')));
    backend.emit(const LibraryEvent());
    await t.pumpAndSettle();
    BackdropKey? key() =>
        t.widget<LibraryGlassScope>(find.byType(LibraryGlassScope)).shared;
    expect(key(), isNull);
    await t.tap(find.text(S.tabLibrary).first);
    await t.pumpAndSettle();
    final shared = key();
    expect(shared, isNotNull);
    expect(
      t
          .widgetList<GlassLayer>(find.byType(GlassLayer))
          .where((g) => g.backdropKey == shared),
      hasLength(2),
    );
    final nav = Navigator.of(
      t.element(find.byKey(const ValueKey('library-edit'))),
    );
    t.platformDispatcher.clearAccessibilityFeaturesTestValue();
    await t.pump();
    for (final route in <Route<void>>[
      MaterialPageRoute<void>(builder: (_) => const Scaffold()),
      DialogRoute<void>(
        context: nav.context,
        builder: (_) => const AlertDialog(),
      ),
    ]) {
      nav.push(route);
      await t.pump();
      await t.pump(const Duration(milliseconds: 90));
      expect(key(), isNull);
      await t.pumpAndSettle();
      nav.pop();
      await t.pump();
      await t.pump(const Duration(milliseconds: 90));
      expect(key(), isNull);
      await t.pumpAndSettle();
      expect(key(), shared);
    }
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    t.view.viewInsets = const FakeViewPadding(bottom: 500);
    await t.pumpAndSettle();
    expect(key(), isNull);
    t.view.resetViewInsets();
    await t.pumpAndSettle();
    expect(key(), shared);
    t.view.physicalSize = const Size(1680, 1080);
    await t.pumpAndSettle();
    expect(key(), isNull);
  });
}
