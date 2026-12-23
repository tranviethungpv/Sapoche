import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/theme/palette.dart';
import 'package:sapoche/theme/theme.dart';
import 'package:sapoche/ui/widgets/cover_header.dart';
import 'package:sapoche/ui/widgets/play_row.dart';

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
}
