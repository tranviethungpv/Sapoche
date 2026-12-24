import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/theme/palette.dart';
import 'package:sapoche/theme/theme.dart';
import 'package:sapoche/ui/widgets/cover_header.dart';
import 'package:sapoche/ui/widgets/play_row.dart';
import 'package:sapoche/ui/widgets/title_on_scroll.dart';
import 'package:sapoche/ui/widgets/under_bar_fade.dart';

Uint8List _samplePng({int width = 160, int height = 160}) {
  final image = img.Image(width: width, height: height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      image.setPixelRgb(x, y, 220, 80, 130);
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}

class _FailingProvider extends ImageProvider<_FailingProvider> {
  const _FailingProvider(this.error);

  final Object error;

  @override
  Future<_FailingProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _FailingProvider key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(Future<ImageInfo>.error(error));
}

Widget _wrap(
  Widget child, {
  Palette palette = Palette.light,
  Size size = const Size(393, 852),
  double textScale = 1.0,
}) => MaterialApp(
  theme: buildTheme(palette),
  home: MediaQuery(
    data: MediaQueryData(
      size: size,
      padding: const EdgeInsets.only(top: 44),
      textScaler: TextScaler.linear(textScale),
    ),
    child: Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        toolbarHeight: RoundBackButton.barHeight,
        leadingWidth: RoundBackButton.barWidth,
        leading: const RoundBackButton(),
      ),
      body: SingleChildScrollView(child: child),
    ),
  ),
);

void main() {
  testWidgets('in a low, wide window the shade under the clock melts at the sides with the cover, with no hard edge', (
    tester,
  ) async {
    Future<int> masksOver(Size size) async {
      final header = CoverHeader(picture: (_, _) => const SizedBox(), fallback: const SizedBox(), bottom: const SizedBox(height: 40));
      await tester.pumpWidget(_wrap(header, size: size));
      await tester.pump();
      final shade = find.descendant(
        of: find.byType(CoverHeader),
        matching: find.byWidgetPredicate(
          (w) => w is DecoratedBox && switch (w.decoration) { BoxDecoration(:final gradient?) => gradient is LinearGradient, _ => false },
        ),
      );
      return find
          .ancestor(of: shade, matching: find.byWidgetPredicate((w) => w is ShaderMask && w.blendMode == BlendMode.dstIn))
          .evaluate()
          .length;
    }

    expect(await masksOver(const Size(852, 393)), 1);
    expect(await masksOver(const Size(393, 852)), 0);
  });

  testWidgets('renders full-bleed cover with alpha gradient when image loads', (
    tester,
  ) async {
    final logs = <String>[];
    AppLog.attach(
      (line, {tag = 'ui', level}) async =>
          logs.add('${level?.letter} [$tag] $line'),
    );
    addTearDown(() => AppLog.attach((_, {tag = '', level}) async {}));

    final provider = MemoryImage(_samplePng());
    await tester.pumpWidget(
      _wrap(
        CoverHeader(
          imageProvider: provider,
          fallback: const Text('FALLBACK'),
          bottom: const Text('Album Title'),
        ),
      ),
    );
    await tester.runAsync(() => precacheImage(provider, tester.element(find.byType(CoverHeader))));
    await tester.pumpAndSettle();

    expect(find.byType(ShaderMask), findsOneWidget);
    expect(find.byType(RawImage), findsOneWidget);
    expect(find.text('FALLBACK'), findsNothing);
    expect(find.text('Album Title'), findsOneWidget);
    expect(logs, isEmpty);
  });

  testWidgets('shows fallback without logging when there is no cover', (
    tester,
  ) async {
    final logs = <String>[];
    AppLog.attach(
      (line, {tag = 'ui', level}) async =>
          logs.add('${level?.letter} [$tag] $line'),
    );
    addTearDown(() => AppLog.attach((_, {tag = '', level}) async {}));

    await tester.pumpWidget(
      _wrap(
        const CoverHeader(
          url: null,
          fallback: Text('FALLBACK'),
          bottom: Text('Album Title'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('FALLBACK'), findsOneWidget);
    expect(find.byType(ShaderMask), findsNothing);
    expect(logs, isEmpty);
  });

  testWidgets('falls back and logs W once on load error without URL or name', (
    tester,
  ) async {
    final logs = <String>[];
    AppLog.attach(
      (line, {tag = 'ui', level}) async =>
          logs.add('${level?.letter} [$tag] $line'),
    );
    addTearDown(() => AppLog.attach((_, {tag = '', level}) async {}));

    await tester.pumpWidget(
      _wrap(
        const CoverHeader(
          imageProvider: _FailingProvider(SocketException('offline')),
          fallback: Text('FALLBACK'),
          bottom: Text('Secret Album Name'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('FALLBACK'), findsOneWidget);
    expect(find.byType(ShaderMask), findsNothing);
    expect(logs, ['W [ui] cover header fell back: reason=load']);
  });

  testWidgets('logs reason=decode when image bytes cannot be decoded', (
    tester,
  ) async {
    final logs = <String>[];
    AppLog.attach(
      (line, {tag = 'ui', level}) async =>
          logs.add('${level?.letter} [$tag] $line'),
    );
    addTearDown(() => AppLog.attach((_, {tag = '', level}) async {}));

    await tester.pumpWidget(
      _wrap(
        CoverHeader(
          imageProvider: _FailingProvider(
            Exception('Invalid image data: codec failed'),
          ),
          fallback: const Text('FALLBACK'),
          bottom: const Text('Title'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('FALLBACK'), findsOneWidget);
    expect(logs, ['W [ui] cover header fell back: reason=decode']);
  });

  testWidgets('handles 16:9 image, 2.0 text scale and landscape without overflow', (
    tester,
  ) async {
    final widePng = _samplePng(width: 320, height: 180);
    for (final (size, scale) in const [
      (Size(360, 800), 2.0),
      (Size(844, 390), 1.0),
    ]) {
      final provider = MemoryImage(widePng);
      await tester.pumpWidget(
        _wrap(
          CoverHeader(
            imageProvider: provider,
            fallback: const Text('FALLBACK'),
            bottom: const Column(
              children: [
                Text(
                  'A Very Long Album Title That Wraps Across Two Lines Easily',
                  textAlign: TextAlign.center,
                ),
                Text('Artist Name'),
              ],
            ),
          ),
          size: size,
          textScale: scale,
        ),
      );
      await tester.runAsync(() => precacheImage(provider, tester.element(find.byType(CoverHeader))));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$size x$scale');
      expect(find.byType(RawImage), findsOneWidget);
      // Cover stays inside the OverflowBox square crop so 16:9 frames do not show pillar bars
      expect(find.byType(OverflowBox), findsOneWidget);
    }
  });

  testWidgets('the icons of the status bar are the light ones over a cover, and the theme\'s own beside the sidebar', (
    tester,
  ) async {
    Future<SystemUiOverlayStyle?> style(Size size, Palette palette) async {
      SystemUiOverlayStyle? found;
      await tester.pumpWidget(_wrap(
        Builder(builder: (context) {
          found = CoverHeader.statusBarStyleOf(context);
          return const SizedBox();
        }),
        size: size,
        palette: palette,
      ));
      await tester.pumpAndSettle();
      return found;
    }

    for (final palette in [Palette.light, Palette.dark]) {
      for (final size in const [Size(393, 852), Size(800, 1280)]) {
        expect((await style(size, palette))?.statusBarIconBrightness, Brightness.light);
      }
    }
    // The clock is over the sidebar, which is white in the light theme
    expect(await style(const Size(1280, 800), Palette.light), isNull);
    expect((await style(const Size(1280, 800), Palette.dark))?.statusBarIconBrightness, Brightness.light);
  });

  testWidgets('a short name with nothing wide under it is in the middle of the page', (tester) async {
    for (final image in [MemoryImage(_samplePng()), null]) {
      await tester.pumpWidget(
        _wrap(
          CoverHeader(
            imageProvider: image,
            fallback: const SizedBox(width: 100, height: 100),
            bottom: const Column(mainAxisSize: MainAxisSize.min, children: [Text('Orinn')]),
          ),
        ),
      );
      await tester.pump();
      final page = tester.getRect(find.byType(CoverHeader));
      expect(tester.getCenter(find.text('Orinn')).dx, closeTo(page.center.dx, 0.5));
    }
  });

  group('under the bar of a scrolled page', () {
    late SystemUiOverlayStyle? clock;
    Future<ScrollController> open(WidgetTester tester, {bool behind = true}) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Palette.light),
          home: TitleOnScroll(
            title: 'An album',
            builder: (context, title) => Scaffold(
              extendBodyBehindAppBar: behind,
              appBar: AppBar(
                systemOverlayStyle: clock = CoverHeader.statusBarStyleOf(context),
                toolbarHeight: RoundBackButton.barHeight,
                title: title,
              ),
              body: UnderBarFade(
                child: ListView.builder(
                  controller: scroll,
                  itemExtent: 56,
                  itemCount: 60,
                  itemBuilder: (_, i) => Text('Song $i'),
                ),
              ),
            ),
          ),
        ),
      );
      return scroll;
    }

    RenderUnderBarFade fade(WidgetTester tester) =>
        tester.renderObject(find.descendant(of: find.byType(UnderBarFade), matching: find.byType(TopFade)));

    testWidgets('the rows are gone behind the name, and whole a little below the bar', (tester) async {
      final scroll = await open(tester);
      const bar = RoundBackButton.barHeight;
      expect(fade(tester).leftAt(0), 1, reason: 'the cover at the top of the page is not faded');
      expect(fade(tester).alwaysNeedsCompositing, isFalse, reason: 'no layer while nothing is masked');

      scroll.jumpTo(210);
      await tester.pumpAndSettle();
      expect(fade(tester).leftAt(0), closeTo(0.5, 0.01), reason: 'it comes in with the scrolling');

      scroll.jumpTo(600);
      await tester.pumpAndSettle();
      expect(find.text('An album'), findsOneWidget);
      final name = tester.getRect(find.text('An album'));
      expect(fade(tester).leftAt(name.center.dy), 0);
      expect(fade(tester).leftAt(name.bottom), lessThan(0.1));
      expect(fade(tester).leftAt(bar + 16), 1);
      expect(tester.layers.whereType<ShaderMaskLayer>(), hasLength(1));

      scroll.jumpTo(0);
      await tester.pumpAndSettle();
      expect(tester.layers.whereType<ShaderMaskLayer>(), isEmpty);
    });

    testWidgets('a list that ends below the bar loses only its hard edge', (tester) async {
      final scroll = await open(tester, behind: false);
      scroll.jumpTo(600);
      await tester.pumpAndSettle();
      expect(fade(tester).leftAt(0), 0);
      expect(fade(tester).leftAt(16), 1);
    });

    testWidgets('the clock takes the colour of the theme once the cover has scrolled away', (tester) async {
      final scroll = await open(tester);
      expect(clock?.statusBarIconBrightness, Brightness.light);
      scroll.jumpTo(600);
      await tester.pumpAndSettle();
      expect(clock, isNull);
    });
  });
}
