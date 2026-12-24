import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart' show LiquidGlassVisibility;
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/music_models.dart';
import 'package:sapoche/theme/palette.dart';
import 'package:sapoche/theme/theme.dart';
import 'package:sapoche/ui/player/lyrics_view.dart';
import 'package:sapoche/ui/search_page.dart';
import 'package:sapoche/ui/settings_page.dart';
import 'package:sapoche/ui/home_shell.dart';
import 'package:sapoche/ui/widgets/cover_header.dart';
import 'package:sapoche/ui/widgets/liquid/glass_snack_bar.dart';
import 'package:sapoche/ui/widgets/liquid/glass_surfaces.dart';

import 'fake_backend.dart';
import 'player_panels_test.dart' show openPanel;
import 'pump_app.dart';

/// What the review of every screen on 2026-12-24 found.

/// A picture as a browser hands it over when it may show it and not read it: there is no image in it.
class _ElementImage implements ImageInfo {
  @override
  ui.Image get image => throw UnsupportedError('no pixels');

  @override
  int get sizeBytes => 4;

  @override
  void dispose() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _ElementProvider extends ImageProvider<_ElementProvider> {
  const _ElementProvider();

  @override
  Future<_ElementProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_ElementProvider key, ImageDecoderCallback decode) =>
      _ElementCompleter();
}

class _ElementCompleter extends ImageStreamCompleter {
  @override
  void addListener(ImageStreamListener listener) =>
      listener.onImage(_ElementImage(), false);
}

Widget _app(Widget home) => MaterialApp(theme: buildTheme(Palette.light), home: home);

void _window(WidgetTester tester, Size size) {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('a cover the browser can only show, not read, leaves the page with the plain head', (tester) async {
    final log = <String>[];
    AppLog.attach((line, {tag = '', level}) async => log.add(line));
    addTearDown(() => AppLog.attach((_, {tag = '', level}) async {}));
    await tester.pumpWidget(
      _app(
        const Scaffold(
          body: CoverHeader(
            imageProvider: _ElementProvider(),
            fallback: Text('Plain head'),
            bottom: Text('Name'),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Plain head'), findsOneWidget);
    expect(find.text('Name'), findsOneWidget);
    expect(log, contains(contains('cover header fell back: reason=pixels')));
  });

  testWidgets('the line of the lyrics may waver between two lines', (tester) async {
    final (backend, _) = await pumpApp(tester, prefs: {'player_style': 'appleMusic'});
    _window(tester, const Size(412, 915));
    // Only with its fades does the ticker hold more than one line
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures();
    backend.lyricsResult = Lyrics(
      lines: [for (var i = 0; i < 40; i++) LyricLine(i * 1500, 'Line number $i of the song')],
    );
    void at(int ms) => backend.emit(
      PositionEvent(PlayerPosition(playing: true, positionMs: ms, durationMs: 200000)),
    );
    backend.emit(StateEvent(sampleRoom()));
    at(4000);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    await tapMiniPlayer(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    for (final ms in [6000, 7600, 6000, 7600, 6000]) {
      at(ms);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.takeException(), isNull, reason: 'at $ms');
    }
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the lyrics of the full cover are as large as the panel asks', (tester) async {
    double size() => tester
        .widget<Text>(find.descendant(of: find.byType(LyricsView), matching: find.byType(Text)).first)
        .style!
        .fontSize!;
    final (backend, _) = await pumpApp(tester, prefs: {'player_style': 'appleMusic'});
    _window(tester, const Size(412, 915));
    backend.lyricsResult = Lyrics(
      lines: [for (var i = 0; i < 40; i++) LyricLine(i * 1500, 'Line number $i of the song')],
    );
    backend.emit(StateEvent(sampleRoom()));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    await tapMiniPlayer(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await openPanel(tester, 'Lyrics');
    await tester.pump(const Duration(milliseconds: 500));
    // Apple's capitals are 26 pt high on an iPhone, which are 36 of this font; a narrower phone has them in proportion
    expect(size(), inInclusiveRange(33, 38));
    expect(tester.takeException(), isNull);
  });

  test('no row of moods is left short where the count allows it', () {
    expect(moodColumns(10, 360), 2);
    expect(moodColumns(10, 768), 2);
    expect(moodColumns(10, 900), 5);
    expect(moodColumns(12, 900), 4);
    expect(moodColumns(9, 700), 3);
    // Seven cannot be shared out: the usual number
    expect(moodColumns(7, 700), 3);
    expect(moodColumns(0, 360), 2);
  });

  test('the tiles of the moods are told apart, and white words are read on each', () {
    for (final p in [Palette.light, Palette.dark]) {
      final tones = [for (var i = 0; i < 10; i++) moodTone(p, i)];
      for (final tone in tones) {
        expect(1.05 / (tone.computeLuminance() + 0.05), greaterThanOrEqualTo(4.5), reason: '$tone');
      }
      final hues = [for (final t in tones) HSLColor.fromColor(t).hue]..sort();
      for (var i = 1; i < hues.length; i++) {
        expect(hues[i] - hues[i - 1], greaterThan(8), reason: '$hues');
      }
    }
  });

  testWidgets('a toast of three lines keeps its corners and its shadow', (tester) async {
    _window(tester, const Size(360, 640));
    await tester.pumpWidget(_app(const Scaffold(body: SizedBox.expand())));
    ScaffoldMessenger.of(tester.element(find.byType(SizedBox).first)).showSnackBar(
      GlassSnackBar(content: Text('A long word of what went wrong, ' * 4)),
    );
    await tester.pumpAndSettle();
    final bar = tester.widget<SnackBar>(find.bySubtype<SnackBar>());
    expect(bar.shape, isNot(isA<StadiumBorder>()));
    expect(bar.clipBehavior, Clip.none);
  });

  group('a sheet in a wide window', () {
    late BuildContext page;
    Future<void> open(WidgetTester tester, Size window) async {
      _window(tester, window);
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) {
              page = context;
              return const Scaffold(body: SizedBox.expand());
            },
          ),
        ),
      );
    }

    Future<String?> sheet(BuildContext context, String name) => showGlassSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SizedBox(
        height: 200,
        child: TextButton(
          onPressed: () => name == 'First' ? sheet(context, 'Second') : Navigator.pop(context, name),
          child: Text(name),
        ),
      ),
    );

    testWidgets('stands in the middle, and a touch beside it closes it', (tester) async {
      await open(tester, const Size(1280, 800));
      sheet(page, 'First');
      await tester.pumpAndSettle();
      final box = tester.getRect(find.byType(GlassSheet));
      expect(box.center.dx, closeTo(640, 1));
      expect(box.center.dy, closeTo(400, 1));
      expect(box.width, 560);
      expect(find.byType(BottomSheet), findsNothing);
      await tester.tapAt(const Offset(40, 40));
      await tester.pumpAndSettle();
      expect(find.byType(GlassSheet), findsNothing);
    });

    testWidgets('gives its place to one that is opened from it, and has it back', (tester) async {
      await open(tester, const Size(1280, 800));
      sheet(page, 'First');
      await tester.pumpAndSettle();
      double seen(String name) => LiquidGlassVisibility.of(tester.element(find.text(name)));
      expect(seen('First'), 1);
      await tester.tap(find.text('First'));
      await tester.pumpAndSettle();
      expect(seen('Second'), 1);
      expect(seen('First'), 0);
      await tester.tap(find.text('Second'));
      await tester.pumpAndSettle();
      expect(find.text('Second'), findsNothing);
      expect(seen('First'), 1);
    });

    testWidgets('keeps clear of the keyboard, and what is in it is not told of it', (tester) async {
      await open(tester, const Size(1280, 800));
      sheet(page, 'First');
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 400);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(GlassSheet)).bottom, lessThanOrEqualTo(400));
      expect(MediaQuery.viewInsetsOf(tester.element(find.text('First'))).bottom, 0);
    });

    testWidgets('is at the foot of a phone, also on its side', (tester) async {
      for (final window in const [Size(412, 915), Size(915, 412)]) {
        await open(tester, window);
        sheet(page, 'First');
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsOneWidget, reason: '$window');
        Navigator.of(page).pop();
        await tester.pumpAndSettle();
      }
    });
  });

  testWidgets('the settings say their name at the top once it has scrolled away', (tester) async {
    await pumpApp(tester);
    _window(tester, const Size(412, 700));
    openSettings(tester.element(find.byType(HomeShell)));
    await tester.pumpAndSettle();
    final small = find.descendant(
      of: find.byType(SettingsPage),
      matching: find.byKey(const ValueKey('small-title')),
    );
    expect(small, findsNothing);
    await tester.drag(find.byType(SettingsPage), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(small, findsOneWidget);
    // Beside the button that goes back, not under it
    final name = tester.getRect(find.descendant(of: small, matching: find.byType(Text)));
    final back = tester.getRect(find.byType(BackButton).last);
    expect(name.left, greaterThan(back.right));
    expect(name.center.dy, closeTo(back.center.dy, 2));
  });
}
