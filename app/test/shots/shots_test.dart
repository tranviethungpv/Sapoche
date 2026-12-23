// The camera of `docs/plans/2026-11-12-ui-fixed-yardstick.md` (K0): draws every screen of `shot_screens.dart` at every
// window of `shot_harness.dart` from one fixed set of data (`shot_data.dart`), and writes the pictures to a folder.
//
//   SHOTS_OUT=/some/folder flutter test test/shots/shots_test.dart
//   SHOTS_MATRIX=quick|base|full|apple   which windows (default base); SHOTS_ONLY=player,album   which screens
//
// `tool/shots.py run` draws it in several parts at once: each is a file that calls [draw] with its share.
//
// Without SHOTS_OUT it does nothing, so that `flutter test` stays quick.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sapoche/strings.dart';
import 'shot_audit.dart';
import 'shot_covers.dart';
import 'shot_harness.dart';
import 'shot_screens.dart';

void main() => draw();

/// Draws the pictures, or the share [part] of [parts] of them.
void draw({int part = 0, int parts = 1}) {
  final out = Platform.environment['SHOTS_OUT'];
  if (out == null) {
    test('draws the pictures', () {}, skip: 'set SHOTS_OUT to draw them');
    return;
  }
  final only = Platform.environment['SHOTS_ONLY']?.split(',');
  final dir = Directory(out)..createSync(recursive: true);

  final audit = StringBuffer();
  final counts = <String, int>{};
  tearDownAll(() {
    File('${dir.path}/audit${parts == 1 ? '' : '-$part'}.txt').writeAsStringSync(audit.toString());
    stdout.writeln('audit: ${counts.entries.map((e) => '${e.key}=${e.value}').join(' ')}');
  });

  setUpAll(() async {
    await loadFonts();
    goldenFileComparator = FolderWriter(dir);
  });

  var at = 0;
  for (final screen in shotScreens) {
    if (only != null ? !only.contains(screen.id) : shotMatrix == 'apple' && !appleScreens.contains(screen.id)) continue;
    for (final combo in combos(sizes: screen.windows, big: screen.bigText)) {
      if (screen.only != null && !screen.only!(combo)) continue;
      if (at++ % parts != part) continue;
      testWidgets('${screen.id} ${combo.name}', (tester) async {
        final catcher = ErrorCatcher()..start();
        final semantics = tester.ensureSemantics();
        startCovers();
        try {
          await pumpShot(tester, screen, combo);
          await settleCovers(tester);
          await expectLater(find.byType(MaterialApp).first, matchesGoldenFile('${screen.id}__${combo.name}.png'));
          final lines = [
            for (final e in catcher.overflows) 'overflow: $e',
            ...sortAudit(auditText(tester, {S.tabHome, S.tabLibrary, S.tabListen, S.tabRoom})),
            ...await auditGuidelines(tester),
          ];
          for (final l in lines) {
            audit.writeln('${screen.id} ${combo.name} $l');
            counts.update(l.split(':').first, (n) => n + 1, ifAbsent: () => 1);
          }
        } finally {
          for (final c in shotCleanups) {
            c();
          }
          shotCleanups.clear();
          stopCovers();
          catcher.stop();
          semantics.dispose();
        }
      });
    }
  }
}
