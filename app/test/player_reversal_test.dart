import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/ui/player_sheet.dart';
import 'package:sapoche/ui/widgets/motion.dart';

void main() {
  for (final delay in [8, 48, 96, 160, 240, 360, 472]) {
    testWidgets('Back after $delay ms starts at the displayed height', (
      t,
    ) async {
      final sheet = PlayerSheetController(t);
      addTearDown(sheet.dispose);
      sheet.open();
      await t.pump();
      await t.pump(Duration(milliseconds: delay));
      final before = sheet.eased;
      expect(before, inExclusiveRange(0, 1));
      sheet.back();
      expect(sheet.eased, closeTo(before, 1e-10));
      await t.pump();
      expect(sheet.eased, closeTo(before, 1e-10));
      var previous = before;
      for (var i = 0; i < 65; i++) {
        await t.pump(const Duration(milliseconds: 8));
        expect(sheet.eased, inInclusiveRange(0, previous));
        previous = sheet.eased;
      }
      expect(sheet.position.value, 0);
      expect(sheet.isOpen, isFalse);
    });
  }
  testWidgets('full trips preserve the original spring in both directions', (
    t,
  ) async {
    final sheet = PlayerSheetController(t);
    addTearDown(sheet.dispose);
    for (final opening in [true, false]) {
      if (opening) {
        sheet.open();
      } else {
        sheet.back();
      }
      await t.pump();
      for (var i = 0; i < 60; i++) {
        await t.pump(const Duration(milliseconds: 8));
        final v = sheet.position.value;
        expect(
          sheet.eased,
          opening
              ? Motion.smooth.transform(v)
              : const FlippedCurve(Motion.smooth).transform(v),
        );
      }
      expect(sheet.position.value, opening ? 1 : 0);
      await t.pumpAndSettle();
      expect(sheet.position.isAnimating, isFalse);
    }
  });
  testWidgets('reverse twice, interrupt with a drag and release', (t) async {
    final sheet = PlayerSheetController(t);
    addTearDown(sheet.dispose);
    sheet.open();
    for (final command in [sheet.back, sheet.open, sheet.beginDrag]) {
      await t.pump();
      await t.pump(const Duration(milliseconds: 64));
      final before = sheet.eased;
      expect(before, inExclusiveRange(0, 1));
      command();
      expect(sheet.eased, closeTo(before, 1e-10));
    }
    final held = sheet.eased;
    sheet.dragBy(4, const Size(400, 800));
    expect(sheet.eased, closeTo(held - 4 / 680, 1e-10));
    sheet.endDrag(1200, startedClosed: false);
    await t.pumpAndSettle();
    expect(sheet.eased, 0);
  });
  testWidgets(
    'Back before first tick and reduced motion have stable endpoints',
    (t) async {
      var still = false;
      final sheet = PlayerSheetController(t, isStill: () => still);
      addTearDown(sheet.dispose);
      sheet.open();
      sheet.back();
      await t.pumpAndSettle();
      expect(sheet.eased, 0);
      sheet.open();
      await t.pump();
      await t.pump(const Duration(milliseconds: 96));
      sheet.back();
      await t.pump();
      still = true;
      sheet.open();
      await t.pumpAndSettle();
      expect(sheet.eased, 1);
      sheet.back();
      await t.pumpAndSettle();
      expect(sheet.eased, 0);
    },
  );
}
