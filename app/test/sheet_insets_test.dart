import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/theme/palette.dart';
import 'package:sapoche/theme/theme.dart';
import 'package:sapoche/ui/widgets/liquid/glass_surfaces.dart';

void main() {
  testWidgets('a centred sheet does not keep room for a camera at a far edge', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(891, 411);
    tester.view.padding = const FakeViewPadding(left: 40);
    late BuildContext page;
    late EdgeInsets inside;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Palette.dark),
        home: Builder(
          builder: (context) {
            page = context;
            return const SizedBox.expand();
          },
        ),
      ),
    );
    showGlassSheet<void>(
      context: page,
      builder: (context) {
        inside = MediaQuery.paddingOf(context);
        return const SafeArea(child: SizedBox(height: 120));
      },
    );
    await tester.pumpAndSettle();
    expect(inside.left, 0, reason: 'the sheet stands in the middle, far from the camera');

    // A sheet as wide as the window still keeps it
    tester.view.physicalSize = const Size(600, 411);
    await tester.pumpAndSettle();
    expect(inside.left, 40);
  });
}
