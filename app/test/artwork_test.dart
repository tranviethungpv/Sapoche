import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/ui/widgets/cached_cover.dart';
import 'package:sapoche/theme/palette.dart';
import 'package:sapoche/theme/theme.dart';
import 'package:sapoche/ui/widgets/artwork.dart';

void main() {
  test('a YouTube video thumbnail becomes the largest one of that video', () {
    expect(
      sharpThumbnail(
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/hq720.jpg?sqp=-oaymwEXCNUGEOADIAQ&rs=AOn4CLD',
      ),
      'https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg',
    );
    expect(
      sharpThumbnail('https://i.ytimg.com/vi_webp/dQw4w9WgXcQ/mqdefault.webp'),
      'https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg',
    );
  });

  test('a video with no largest thumbnail has the next one tried before the one its song came with', () {
    const v = 'https://i.ytimg.com/vi/dQw4w9WgXcQ';
    expect(sharpThumbnails('$v/hqdefault.jpg?sqp=x&rs=y'), [
      '$v/maxresdefault.jpg',
      '$v/sddefault.jpg',
      '$v/hqdefault.jpg?sqp=x&rs=y',
    ]);
    // Of a video that has it, and larger than sddefault
    expect(sharpThumbnails('$v/hq720.jpg?sqp=x'), ['$v/maxresdefault.jpg', '$v/hq720.jpg', '$v/hq720.jpg?sqp=x']);
    expect(sharpThumbnails('https://lh3.googleusercontent.com/abc=w544-h544'), [
      'https://lh3.googleusercontent.com/abc=w1200-h1200',
      'https://lh3.googleusercontent.com/abc=w544-h544',
    ]);
    expect(sharpThumbnails('https://example.com/a.jpg'), ['https://example.com/a.jpg']);
  });

  test('a picture already cut to 16:9 has no bars', () {
    expect(hasBars('https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg'), isTrue);
    expect(hasBars('https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg?sqp=x&rs=y'), isFalse);
  });

  for (final (name, width, zoom) in [('square', null, 4 / 3), ('tall', 200.0, 4 / 3), ('wide', 300 * 16 / 9, 1.0)]) {
    testWidgets('a big $name cover falls back past the largest picture, and shows no bars', (tester) async {
      const v = 'https://i.ytimg.com/vi/dQw4w9WgXcQ';
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Palette.dark),
          home: Center(child: Artwork(url: '$v/hqdefault.jpg?sqp=x', size: 300, width: width, sharp: true)),
        ),
      );
      final tried = <String>[];
      Image largest() => tester.widget<Image>(find.byType(Image).first);
      var image = largest();
      // What each picture that is not there gives way to
      while (true) {
        tried.add((image.image as CachedCover).url);
        final next = image.errorBuilder!(tester.element(find.byType(Artwork)), 'gone', null);
        if (next is! Image) break;
        image = next;
        if (tried.length == 1) {
          final shown = image.frameBuilder!(tester.element(find.byType(Artwork)), const SizedBox(), 0, true);
          expect(shown is Transform ? shown.transform.storage[0] : 1.0, closeTo(zoom, 1e-9));
        }
      }
      expect(tried, ['$v/maxresdefault.jpg', '$v/sddefault.jpg', '$v/hqdefault.jpg?sqp=x']);
    });
  }

  test('a Google-hosted cover asks for a bigger size', () {
    expect(
      sharpThumbnail('https://lh3.googleusercontent.com/abc=w544-h544-l90-rj'),
      'https://lh3.googleusercontent.com/abc=w1200-h1200-l90-rj',
    );
  });

  test('a thumbnail without black bars is the one sized 320 by 180', () {
    expect(
      barlessThumbnail('https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg'),
      'https://i.ytimg.com/vi/dQw4w9WgXcQ/mqdefault.jpg',
    );
    expect(
      barlessThumbnail('https://lh3.googleusercontent.com/abc=w544-h544'),
      'https://lh3.googleusercontent.com/abc=w544-h544',
    );
  });

  test('any other address is left alone', () {
    for (final url in [
      'http://t/1.jpg',
      'https://example.com/vi/dQw4w9WgXcQ/x.jpg',
      'not a url',
    ]) {
      expect(sharpThumbnail(url), url);
    }
  });

  group(
    'a 4:3 YouTube thumbnail, whose picture sits between two black bars',
    () {
      const bars = 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg';

      Future<(String, bool)> shown(
        WidgetTester tester,
        String url,
        double size, {
        bool sharp = false,
      }) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Palette.dark),
            home: Artwork(url: url, size: size, sharp: sharp),
          ),
        );
        final image = tester.widget<Image>(find.byType(Image).first).image;
        final address =
            (image is ResizeImage ? image.imageProvider : image) as CachedCover;
        final zoomed = find
            .descendant(
              of: find.byType(Artwork),
              matching: find.byType(Transform),
            )
            .evaluate()
            .any((e) => (e.widget as Transform).transform.storage[0] > 1.3);
        return (address.url, zoomed);
      }

      testWidgets('a small cover asks for the one without bars', (
        tester,
      ) async {
        expect(await shown(tester, bars, 56), (
          'https://i.ytimg.com/vi/dQw4w9WgXcQ/mqdefault.jpg',
          false,
        ));
      });

      testWidgets(
        'a big cover keeps the picture and zooms to between the bars',
        (tester) async {
          expect(await shown(tester, bars, 190), (bars, true));
        },
      );

      testWidgets('a picture that has no bars is left as it is', (
        tester,
      ) async {
        for (final url in [
          'https://i.ytimg.com/vi/dQw4w9WgXcQ/mqdefault.jpg',
          'https://i.ytimg.com/vi/dQw4w9WgXcQ/hq720.jpg?sqp=x',
          'https://lh3.googleusercontent.com/abc=w544-h544',
        ]) {
          expect(await shown(tester, url, 190), (url, false), reason: url);
        }
      });

      testWidgets(
        'a sharp cover asks for the biggest picture, with the one it came with under it past its bars',
        (tester) async {
          expect(await shown(tester, bars, 300, sharp: true), (
            'https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg',
            true,
          ));
        },
      );
    },
  );

  group('a song with no picture', () {
    for (final crossfade in [false, true]) {
      testWidgets(
        'has a tile of the cover\'s size${crossfade ? ', also in a cross-fade' : ''}',
        (tester) async {
          await tester.pumpWidget(
            MaterialApp(
              theme: buildTheme(Palette.dark),
              home: Center(
                child: Artwork(
                  url: null,
                  size: 300,
                  radius: 16,
                  crossfade: crossfade,
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 400));
          expect(
            tester.getSize(find.byType(ColoredBox).last),
            const Size(300, 300),
          );
        },
      );
    }
  });

  group('a big cover while its enlarged picture is still coming', () {
    const small = 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hq720.jpg?sqp=x';

    List<String> pictures(WidgetTester tester) => [
      for (final image in tester.widgetList<Image>(find.byType(Image)))
        ((image.image is ResizeImage
                    ? (image.image as ResizeImage).imageProvider
                    : image.image)
                as CachedCover)
            .url,
    ];

    testWidgets('shows the picture the song came with, not the note', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Palette.dark),
          home: const Artwork(url: small, size: 300, sharp: true),
        ),
      );
      final shown = pictures(tester);
      expect(shown.first, 'https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg');
      expect(shown.last, small);
    });

    testWidgets(
      'has nothing under it when the picture is the biggest there is',
      (tester) async {
        const same = 'https://example.com/cover.jpg';
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Palette.dark),
            home: const Artwork(url: same, size: 300, sharp: true),
          ),
        );
        expect(pictures(tester), [same]);
      },
    );
  });

  group('the edge of a cover', () {
    Future<Border?> borderIn(WidgetTester tester, ThemeData theme) async {
      await tester.pumpWidget(
        MaterialApp(theme: theme, home: const Artwork(url: null, size: 80)),
      );
      final box = tester
          .widgetList<DecoratedBox>(
            find.descendant(
              of: find.byType(Artwork),
              matching: find.byType(DecoratedBox),
            ),
          )
          .firstWhere((b) => b.position == DecorationPosition.foreground);
      return (box.decoration as BoxDecoration).border as Border?;
    }

    testWidgets(
      'has a hairline in the light theme, so that a white cover has an edge',
      (tester) async {
        expect(await borderIn(tester, buildTheme(Palette.light)), isNotNull);
      },
    );

    testWidgets('has none in the dark theme', (tester) async {
      expect(await borderIn(tester, buildTheme(Palette.dark)), isNull);
    });
  });

  artworkShapeTests();
}

void artworkShapeTests() {
  // A video's thumbnail is 16:9 and a cover is a square: in a cross-fade the picture is given loose constraints by the
  // switcher's own Stack and takes its own shape, a 16:9 strip across the middle of the cover, unless that Stack tells
  // what it holds to fill. (Seen on a phone, 1.41.0: a song whose picture is a video's thumbnail had a wide cover in Audio.)
  testWidgets('a cross-fade of covers tells the picture to fill the square', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Palette.light),
        home: const Center(
          child: Artwork(
            url: 'https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg',
            size: 300,
            sharp: true,
            crossfade: true,
          ),
        ),
      ),
    );
    final stack = tester.widget<Stack>(
      find
          .descendant(
            of: find.byType(AnimatedSwitcher),
            matching: find.byType(Stack),
          )
          .first,
    );
    expect(stack.fit, StackFit.expand);
  });
}
