import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/calm.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/theme/palette.dart';
import 'package:sapoche/theme/theme.dart';
import 'package:sapoche/ui/cover_glow.dart';
import 'package:sapoche/ui/widgets/ambient_backdrop.dart';
import 'package:sapoche/ui/widgets/mini_player.dart';
import 'package:sapoche/ui/widgets/player_backdrop.dart';

import 'pump_app.dart';
import 'shots/shot_covers.dart';


Future<ui.Image> solid(int r, int g, int b, {int size = 16}) async {
  final bytes = Uint8List(size * size * 4);
  for (var i = 0; i < bytes.length; i += 4) {
    bytes[i] = r;
    bytes[i + 1] = g;
    bytes[i + 2] = b;
    bytes[i + 3] = 255;
  }
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    bytes,
    size,
    size,
    ui.PixelFormat.rgba8888,
    done.complete,
  );
  return done.future;
}

/// A cover whose colour at each point is [colour]'s, as red, green and blue.
Future<ui.Image> painted(
  List<int> Function(int x, int y) colour, {
  int size = 48,
}) async {
  final bytes = Uint8List(size * size * 4);
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      final rgb = colour(x, y);
      final i = (y * size + x) * 4;
      bytes[i] = rgb[0];
      bytes[i + 1] = rgb[1];
      bytes[i + 2] = rgb[2];
      bytes[i + 3] = 255;
    }
  }
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    bytes,
    size,
    size,
    ui.PixelFormat.rgba8888,
    done.complete,
  );
  return done.future;
}

Future<List<int>> pixelAt(ui.Image image, int x, int y) async {
  final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  final i = (y * image.width + x) * 4;
  return [
    data.getUint8(i),
    data.getUint8(i + 1),
    data.getUint8(i + 2),
    data.getUint8(i + 3),
  ];
}

void main() {
  group('what goes on under the full cover', () {
    double linear(int c) {
      final v = c / 255;
      return v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    }

    double light(List<int> p) =>
        0.2126 * linear(p[0]) + 0.7152 * linear(p[1]) + 0.0722 * linear(p[2]);

    testWidgets('of a white cover, is read under white words from the name of the song down', (tester) async {
      await tester.runAsync(() async {
        final below = await CoverGlow.renderBelow(await solid(255, 255, 255));
        expect(below.height, CoverGlow.belowHeight);
        // The upper part is as light as the cover: the sharp picture over it melts into it with no step
        expect(light(await pixelAt(below, 24, 14)), greaterThan(0.75));
        // On the shortest phone the name begins at 0.84 of the cover
        for (var y = (0.84 * CoverGlow.belowCover).ceil(); y < CoverGlow.belowHeight; y++) {
          expect(1.05 / (light(await pixelAt(below, 24, y)) + 0.05), greaterThanOrEqualTo(4.5), reason: 'row $y');
        }
      });
    });

    testWidgets('keeps the colour of a dark cover, and eases from row to row', (tester) async {
      await tester.runAsync(() async {
        final dark = await CoverGlow.renderBelow(await solid(20, 60, 50));
        expect(await pixelAt(dark, 24, 20), [20, 60, 50, 255]);
        // Under the name its colours are brought up, and it is as light as it was: nothing is darkened
        final foot = await pixelAt(dark, 24, 41);
        expect(foot[3], 255);
        expect(light(foot), closeTo(light([20, 60, 50]), 0.006));
        expect(foot[1] - foot[0], greaterThanOrEqualTo(40), reason: 'not duller than the cover');
        final white = await CoverGlow.renderBelow(await solid(255, 255, 255));
        var last = await pixelAt(white, 24, 0);
        for (var y = 1; y < CoverGlow.belowHeight; y++) {
          final now = await pixelAt(white, 24, y);
          expect((now[1] - last[1]).abs(), lessThan(18), reason: 'row $y');
          last = now;
        }
        expect(last[3], lessThan(3), reason: 'gone at its foot, with no edge there');
      });
    });
  });

  group('the numbers behind it', () {
    test('a pale cover is darkened a lot, a dark one hardly at all', () {
      expect(CoverGlow.darkening(0.95), lessThan(0.4));
      expect(CoverGlow.darkening(0.1), 0.9);
      expect(
        CoverGlow.darkening(0.0),
        0.9,
        reason: 'black does not divide by zero',
      );
    });

    test('the average brightness counts clear pixels only', () {
      final white = Uint8List.fromList([255, 255, 255, 255, 0, 0, 0, 255]);
      expect(CoverGlow.averageLuma(white), closeTo(0.5, 0.01));
      final clear = Uint8List.fromList([255, 255, 255, 0, 0, 0, 0, 255]);
      expect(CoverGlow.averageLuma(clear), closeTo(0, 0.01));
      expect(CoverGlow.averageLuma(Uint8List(0)), 0.5);
    });

    test('a dark cover is faded more than a light one in the light theme', () {
      expect(CoverGlow.lightKeep(0), 0.2);
      expect(CoverGlow.lightKeep(0.4), greaterThan(CoverGlow.lightKeep(0.1)));
      expect(
        CoverGlow.lightKeep(1),
        0.3,
        reason: 'white does not divide by zero',
      );
    });

    test('a lower saturation pulls colours apart less', () {
      double spread(List<double> m) {
        const orange = [200.0, 120.0, 40.0];
        double row(int at) =>
            m[at] * orange[0] + m[at + 1] * orange[1] + m[at + 2] * orange[2];
        return row(0) - row(10);
      }

      expect(
        spread(CoverGlow.tint(1, saturation: 1.35)),
        lessThan(spread(CoverGlow.tint(1))),
      );
      expect(spread(CoverGlow.tint(1, saturation: 1)), closeTo(160, 0.01));
    });

    test('the light matrix mixes white in', () {
      final m = CoverGlow.tint(0.4, lift: 0.6);
      expect(m[4], closeTo(153, 0.01));
      expect(m[9], closeTo(153, 0.01));
      expect(m[14], closeTo(153, 0.01));
      expect(CoverGlow.tint(1)[4], 0);
    });

    test('the colour matrix keeps grey grey and pulls colours apart', () {
      final m = CoverGlow.tint(1);
      double apply(List<double> row, List<double> rgb) =>
          row[0] * rgb[0] + row[1] * rgb[1] + row[2] * rgb[2];
      const grey = [100.0, 100.0, 100.0];
      expect(apply(m.sublist(0, 5), grey), closeTo(100, 0.01));
      expect(apply(m.sublist(5, 10), grey), closeTo(100, 0.01));
      const orange = [200.0, 120.0, 40.0];
      final red = apply(m.sublist(0, 5), orange);
      final blue = apply(m.sublist(10, 15), orange);
      expect(
        red - blue,
        greaterThan(200 - 40),
        reason: 'more vivid than before',
      );
    });
  });

  group('the picture', () {
    testWidgets('has the colour of the cover and is darker than it', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final cover = await solid(220, 40, 60);
        final glow = await CoverGlow.render(cover);
        expect(glow.width, CoverGlow.width);
        expect(glow.height, CoverGlow.height);
        final centre = await pixelAt(glow, 36, 78);
        expect(centre[0], greaterThan(centre[1] + 40), reason: 'still red');
        double luma(List<int> px) =>
            0.2126 * px[0] + 0.7152 * px[1] + 0.0722 * px[2];
        // The red is stronger than in the cover (more vivid), the picture as a whole darker
        expect(luma(centre), lessThan(luma([220, 40, 60])), reason: 'darkened');
        expect(centre[3], 255);
      });
    });

    testWidgets('of a white cover is dark enough for white text', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final glow = await CoverGlow.render(await solid(255, 255, 255));
        final px = await pixelAt(glow, 36, 78);
        final luma = (0.2126 * px[0] + 0.7152 * px[1] + 0.0722 * px[2]) / 255;
        expect(luma, lessThan(0.45));
      });
    });

    testWidgets('in the light theme is pale, even from a black cover', (
      tester,
    ) async {
      await tester.runAsync(() async {
        double luma(List<int> px) =>
            (0.2126 * px[0] + 0.7152 * px[1] + 0.0722 * px[2]) / 255;
        final black = await CoverGlow.render(await solid(0, 0, 0), light: true);
        expect(luma(await pixelAt(black, 36, 78)), greaterThan(0.55));
        final red = await CoverGlow.render(
          await solid(220, 40, 60),
          light: true,
        );
        final px = await pixelAt(red, 36, 78);
        expect(px[0], greaterThan(px[1] + 30), reason: 'still red');
        expect(luma(px), greaterThan(0.55));
      });
    });

    testWidgets('of a black cover stays dark and does not break', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final glow = await CoverGlow.render(await solid(0, 0, 0));
        final px = await pixelAt(glow, 10, 10);
        expect(px[0] + px[1] + px[2], lessThan(30));
      });
    });

    testWidgets(
      'in vivid mode keeps light covers intact in light theme and dark covers intact in dark theme',
      (tester) async {
        await tester.runAsync(() async {
          final pastel = await CoverGlow.render(
            await solid(210, 236, 245),
            light: true,
            vivid: true,
          );
          final pLight = await pixelAt(pastel, 36, 78);
          expect(pLight[2] - pLight[0], greaterThan(25), reason: 'hue kept without white wash');
          expect(pLight[0], closeTo(210, 12));

          final olive = await CoverGlow.render(
            await solid(75, 78, 45),
            light: false,
            vivid: true,
          );
          final pDark = await pixelAt(olive, 36, 78);
          expect(pDark[1] - pDark[2], greaterThan(25), reason: 'colour kept without black veil');
          expect(pDark[1], greaterThan(68));
        });
      },
    );
  });

  group('the glow along the top', () {
    Uint8List rgbaOf(List<int> Function(int x, int y) colour) {
      const size = 48;
      final bytes = Uint8List(size * size * 4);
      for (var y = 0; y < size; y++) {
        for (var x = 0; x < size; x++) {
          final rgb = colour(x, y);
          final i = (y * size + x) * 4;
          bytes.setRange(i, i + 3, rgb);
          bytes[i + 3] = 255;
        }
      }
      return bytes;
    }

    test('takes the colour of each part of the cover', () {
      final cells = CoverGlow.gridColors(
        rgbaOf((x, y) => x < 24 ? [220, 30, 30] : [30, 30, 220]),
        48,
        48,
      );
      expect(cells.length, CoverGlow.grid * CoverGlow.grid);
      expect(cells.first.r, greaterThan(cells.first.b));
      expect(
        cells[CoverGlow.grid - 1].b,
        greaterThan(cells[CoverGlow.grid - 1].r),
      );
    });

    test('does not let a black bar or a muddy mean win over the colour', () {
      // Half of every cell is black, as in the picture of a video with bars: the colour is what is taken
      final cells = CoverGlow.gridColors(
        rgbaOf((x, y) => y.isEven ? [0, 0, 0] : [240, 40, 40]),
        48,
        48,
      );
      expect(cells.first.r * 255, greaterThan(200));
      expect(cells.first.g * 255, lessThan(60));
      // Red beside green stays a vivid one rather than a brown halfway
      final mixed = CoverGlow.gridColors(
        rgbaOf((x, y) => x.isEven ? [240, 40, 40] : [40, 200, 40]),
        48,
        48,
      );
      expect((mixed.first.r - mixed.first.g).abs() * 255, greaterThan(20));
    });

    test('has no colour for a part that is clear', () {
      final cells = CoverGlow.gridColors(Uint8List(48 * 48 * 4), 48, 48);
      expect(cells.first.r, closeTo(0.5, 0.01), reason: 'neutral grey');
    });

    testWidgets('is the size it says and thins towards the foot, where it still is', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final glow = await CoverGlow.renderPage(await solid(220, 40, 60));
        expect(glow.width, CoverGlow.pageWidth);
        expect(glow.height, CoverGlow.pageHeight);
        final top = await pixelAt(glow, 32, 0);
        final middle = await pixelAt(glow, 32, CoverGlow.pageHeight ~/ 2);
        final bottom = await pixelAt(glow, 32, CoverGlow.pageHeight - 1);
        expect(top[3], greaterThan(130));
        expect(middle[3], lessThan(top[3]));
        expect(bottom[3], lessThan(middle[3]));
        expect(bottom[3], greaterThan(90));
        expect(top[0], greaterThan(top[1] + 30), reason: 'still red');
      });
    });

    testWidgets('for the pages that are not about one cover it is gone at its foot', (tester) async {
      await tester.runAsync(() async {
        final glow = await CoverGlow.renderPage(await solid(220, 40, 60), fades: true);
        expect((await pixelAt(glow, 32, 0))[3], greaterThan(130));
        expect((await pixelAt(glow, 32, CoverGlow.pageHeight - 1))[3], lessThan(12));
      });
    });

    testWidgets('keeps the colours where they were, left and right', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final cover = await painted(
          (x, y) => x < 24 ? [220, 30, 30] : [30, 30, 220],
        );
        final glow = await CoverGlow.renderPage(cover);
        final left = await pixelAt(glow, 4, 2);
        final right = await pixelAt(glow, CoverGlow.pageWidth - 5, 2);
        expect(left[0], greaterThan(left[2]));
        expect(right[2], greaterThan(right[0]));
      });
    });

    testWidgets('has no shape of the cover in it, only soft colour', (
      tester,
    ) async {
      await tester.runAsync(() async {
        // A white spot on black: as a picture it would show as a spot, here the cells run into one another
        final cover = await painted(
          (x, y) => (x - 24).abs() < 3 && (y - 8).abs() < 3
              ? [255, 255, 255]
              : [0, 0, 0],
        );
        final glow = await CoverGlow.renderPage(cover);
        var steepest = 0;
        for (var x = 1; x < CoverGlow.pageWidth; x++) {
          final a = await pixelAt(glow, x - 1, 6);
          final b = await pixelAt(glow, x, 6);
          steepest = steepest > (b[0] - a[0]).abs()
              ? steepest
              : (b[0] - a[0]).abs();
        }
        expect(steepest, lessThan(8));
      });
    });

    testWidgets('keeps a grey cover grey', (tester) async {
      await tester.runAsync(() async {
        for (final light in [false, true]) {
          final glow = await CoverGlow.renderPage(
            await solid(120, 120, 120),
            light: light,
          );
          final px = await pixelAt(glow, 32, 2);
          expect((px[0] - px[1]).abs(), lessThan(6));
          expect((px[1] - px[2]).abs(), lessThan(6));
        }
      });
    });

    testWidgets('is pale in the light theme, even from a black cover', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final glow = await CoverGlow.renderPage(
          await solid(0, 0, 0),
          light: true,
        );
        final px = await pixelAt(glow, 32, 2);
        // Over a white page: what is left of white after the fade is what shows
        final shown = px[0] + (255 - px[3]);
        expect(shown, greaterThan(0.55 * 255));
      });
    });
  });

  group('the background of the player', () {
    testWidgets('is the plain ground of the theme when there is no cover, or one that cannot be read', (tester) async {
      Color ground() => tester
          .widget<ColoredBox>(
            find
                .descendant(
                  of: find.byType(PlayerBackdrop),
                  matching: find.byType(ColoredBox),
                )
                .first,
          )
          .color;
      for (final url in [null, 'https://example.invalid/none.jpg']) {
        final mode = ValueNotifier(Palette.light);
        addTearDown(mode.dispose);
        await tester.pumpWidget(
          ValueListenableBuilder(
            valueListenable: mode,
            builder: (context, palette, _) => MaterialApp(
              theme: buildTheme(palette),
              home: Scaffold(body: PlayerBackdrop(coverUrl: url)),
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 1));
        expect(ground(), Palette.light.base);
        mode.value = Palette.dark;
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)),
        );
        await tester.pump(const Duration(seconds: 1));
        expect(ground(), Palette.dark.base);
        expect(
          find.descendant(
            of: find.byType(PlayerBackdrop),
            matching: find.byType(CustomPaint),
          ),
          findsNothing,
        );
      }
    });

    testWidgets('lays no veil over the colours', (tester) async {
      for (final palette in [Palette.light, Palette.dark]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(palette),
            home: const Scaffold(body: PlayerBackdrop(coverUrl: null)),
          ),
        );
        final stack = tester.widget<Stack>(
          find
              .descendant(
                of: find.byType(PlayerBackdrop),
                matching: find.byType(Stack),
              )
              .first,
        );
        expect(stack.children.whereType<DecoratedBox>(), isEmpty);
      }
    });

    /// The picture the ground is painted with, null for the plain ground.
    bool coloured(WidgetTester tester) => tester.any(find.descendant(of: find.byType(PlayerBackdrop), matching: find.byType(CustomPaint)));

    Widget page(String url, {Palette palette = Palette.light}) => MaterialApp(theme: buildTheme(palette), home: Scaffold(body: PlayerBackdrop(coverUrl: url, mesh: true)));

    testWidgets('of a cover that did not come is asked for again the next time', (tester) async {
      const url = 'https://example.invalid/slowcover.jpg';
      await tester.pumpWidget(page(url));
      await settleCovers(tester);
      expect(coloured(tester), isFalse);

      await tester.pumpWidget(const SizedBox());
      await withCovers(tester, () => tester.pumpWidget(page(url)));
      expect(coloured(tester), isTrue);
    });

    testWidgets('of a page keeps the colours of the small cover when the larger one cannot be read, in the theme they were made for', (tester) async {
      await withCovers(tester, () => tester.pumpWidget(page('https://example.invalid/small.jpg')));
      expect(coloured(tester), isTrue);

      await tester.pumpWidget(page('https://example.invalid/large.jpg'));
      await settleCovers(tester);
      expect(coloured(tester), isTrue);

      // Pale colours under the white words of the dark theme would hide them
      await tester.pumpWidget(page('https://example.invalid/large.jpg', palette: Palette.dark));
      await settleCovers(tester);
      expect(coloured(tester), isFalse);
    });

    testWidgets('of a page still open is drawn again after many other covers were read, as when a tablet is turned', (tester) async {
      await withCovers(tester, () => tester.pumpWidget(page('https://example.invalid/mine.jpg')));
      await withCovers(tester, () async {
        for (var i = 0; i < 20; i++) {
          CoverGlow.page('https://example.invalid/other$i.jpg', light: true).ignore();
        }
      });
      tester.view.physicalSize = const Size(1600, 2560);
      addTearDown(tester.view.reset);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(coloured(tester), isTrue);
    });

    testWidgets('has a glow that ends on a whole device pixel', (tester) async {
      // The phone this was seen on: 34% of 2340 device pixels is 795.6, part-way through a pixel
      tester.view
        ..devicePixelRatio = 2.625
        ..physicalSize = const Size(1080, 2340);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Palette.light),
          home: const Scaffold(
            body: PlayerBackdrop(coverUrl: null, glowHeight: 0.34),
          ),
        ),
      );
      // The box the glow is drawn in
      final height = tester
          .getSize(
            find
                .descendant(
                  of: find.byType(PlayerBackdrop),
                  matching: find.byType(SizedBox),
                )
                .first,
          )
          .height;
      expect(height * 2.625, closeTo((height * 2.625).roundToDouble(), 1e-6));
      expect(height * 2.625, lessThanOrEqualTo(2340 * 0.34));
    });

    testWidgets('AmbientBackdrop pauses cover updates while hidden behind the open player sheet', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final (backend, _) = await pumpApp(tester, mode: ThemeMode.dark);
      RoomSnapshot withIndex(int idx) => RoomSnapshot(
        index: idx,
        phase: 'playing',
        queue: const [
          QueueEntry(id: 'q0', videoId: 'v0', title: 'Song 0', artist: 'A', thumb: 'https://example.test/0.jpg', durMs: 180000, addedBy: ''),
          QueueEntry(id: 'q1', videoId: 'v1', title: 'Song 1', artist: 'B', thumb: 'https://example.test/1.jpg', durMs: 180000, addedBy: ''),
        ],
      );
      backend.emit(StateEvent(withIndex(0)));
      await tester.pump();
      await tester.pump();

      PlayerBackdrop ambientBackdrop() => tester.widget<PlayerBackdrop>(
        find.descendant(
          of: find.byType(AmbientBackdrop, skipOffstage: false),
          matching: find.byType(PlayerBackdrop, skipOffstage: false),
          skipOffstage: false,
        ).first,
      );

      expect(ambientBackdrop().coverUrl, 'https://example.test/0.jpg');

      // Open the full player sheet so HomeShell's AmbientBackdrop is covered (TickerMode disabled)
      await tester.tap(find.byType(MiniPlayer));
      await tester.pumpAndSettle();

      // Track 1 while covered: AmbientBackdrop keeps the old coverUrl (no CoverGlow.top work)
      backend.emit(StateEvent(withIndex(1)));
      await tester.pump();
      await tester.pump();
      expect(ambientBackdrop().coverUrl, 'https://example.test/0.jpg');
    });

    testWidgets('the pages have the glow of the song that plays, none with nothing playing or at the Minimal effects', (tester) async {
      final (backend, _) = await pumpApp(tester, mode: ThemeMode.light);
      addTearDown(() => Calm.chosen = null);
      Finder glow() => find.descendant(of: find.descendant(of: find.byType(AmbientBackdrop), matching: find.byType(PlayerBackdrop)).first, matching: find.byType(CustomPaint));
      expect(glow(), findsNothing);
      await withCovers(tester, () async => backend.emit(
        const StateEvent(RoomSnapshot(index: 0, phase: 'playing', queue: [
          QueueEntry(id: 'q0', videoId: 'v0', title: 'Song', artist: 'A', thumb: 'https://example.test/glow.jpg', durMs: 180000, addedBy: ''),
        ])),
      ));
      expect(glow(), findsOneWidget);
      Calm.chosen = EffectsLevel.minimal;
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byType(AmbientBackdrop), matching: find.byType(PlayerBackdrop)), findsNothing);
    });
  });
}
