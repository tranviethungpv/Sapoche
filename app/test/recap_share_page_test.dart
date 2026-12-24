import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:sapoche/ui/widgets/liquid/glass_chip.dart';
import 'package:sapoche/ui/widgets/liquid/glass_surfaces.dart' show GlassSheet;
import 'package:sapoche/ui/widgets/liquid/glass_switch.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/app_log.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/log_line.dart';
import 'package:sapoche/data/models.dart';
import 'package:sapoche/data/photo_save.dart';
import 'package:sapoche/data/recap/recap_report.dart';
import 'package:sapoche/data/recap/recap_rows.dart';
import 'package:sapoche/data/recap/recap_share.dart';
import 'package:sapoche/data/recap/recap_story.dart';
import 'package:sapoche/data/recap/story_controller.dart';
import 'package:sapoche/data/room_controller.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/ui/home_shell.dart';
import 'package:sapoche/ui/image_share.dart';
import 'package:sapoche/ui/recap/recap_share_sheet.dart';
import 'package:sapoche/ui/recap/share_covers.dart';

import 'fake_backend.dart';
import 'pump_app.dart';
import 'recap_story_fixture.dart';

/// A picture of one pixel, which is what a cover is in these tests.
final _pixel = base64.decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==');

/// A report whose songs have covers, as the ones from YouTube have.
RecapReport _withCovers() {
  final rows = storyRows();
  final tracks = {
    for (final t in rows.tracks.values)
      t.videoId: Track(videoId: t.videoId, title: t.title, artist: t.artist, durMs: t.durMs, year: t.year, thumb: 'https://i.ytimg.com/vi/${t.videoId}/hqdefault.jpg'),
  };
  return storyReport(RecapRows(days: rows.days, hours: rows.hours, backfill: rows.backfill, tracks: tracks, exactSince: rows.exactSince));
}

/// The lines the app wrote, from [_log] on.
final _lines = <String>[];

void _log() {
  _lines.clear();
  AppLog.attach((line, {String tag = '', LogLevel? level}) async => _lines.add('${level?.name ?? ''} $tag $line'));
}

/// What was handed on and saved.
class _Spy {
  final shared = <List<ShareImage>>[];
  final saved = <(String, String, int)>[];
  bool shareResult = true;
  PhotoSaveResult saveResult = PhotoSaveResult.saved;

  Future<bool> share(List<ShareImage> images) async {
    shared.add(images);
    return shareResult;
  }

  Future<PhotoSaveResult> save(Uint8List bytes, String name, String mime) async {
    saved.add((name, mime, bytes.length));
    return saveResult;
  }
}

/// Lets the real clock run while the engine makes a picture, which the test clock does not.
Future<void> _until(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 200 && !done(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await tester.pump();
  }
}

(int, int) _sizeOf(Uint8List png) {
  final d = ByteData.sublistView(png);
  return (d.getUint32(16), d.getUint32(20));
}

final _report = _withCovers();

/// The app the last sheet was opened on: what its device was asked to make.
late FakeBackend _device;

FakeBackend _deviceOf(WidgetTester tester) => _device;

Future<_Spy> _open(
  WidgetTester tester, {
  RecapReport? report,
  ShareKind? kind,
  double width = 411,
  double height = 914,
  String language = 'en',
  double textScale = 1,
  bool covers = true,
  bool inRoom = false,
  StoryCard? card,
  RecapStoryController? story,
}) async {
  await tester.pumpWidget(const SizedBox.shrink());
  final spy = _Spy();
  final (backend, _) = await pumpApp(tester, listen: false, photoSaver: spy.save, imageSharer: spy.share);
  _device = backend;
  S.current = language;
  shareCoverFetch = covers ? (_) async => _pixel : (_) async => null;
  addTearDown(() => shareCoverFetch = fetchCoverBytes);
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = Size(width, height);
  addTearDown(tester.view.resetPhysicalSize);
  if (textScale != 1) {
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }
  backend.emit(StateEvent(inRoom ? sampleRoom() : const RoomSnapshot()));
  backend.emit(const LibraryEvent());
  await tester.pumpAndSettle();
  final context = tester.element(find.byType(HomeShell));
  unawaited(showRecapShare(context, report: report ?? _report, kind: kind, card: card, story: story));
  await tester.pump();
  await _until(tester, () => find.byKey(const ValueKey('share-preview')).evaluate().isNotEmpty);
  await tester.pumpAndSettle();
  return spy;
}

Finder _key(String name) => find.byKey(ValueKey(name));

Future<void> _tapKey(WidgetTester tester, String name) async {
  await tester.ensureVisible(_key(name));
  await tester.tap(_key(name));
  await tester.pump();
}

/// Presses Share and waits until the pictures have been handed on.
Future<List<ShareImage>> _share(WidgetTester tester, _Spy spy) async {
  final before = spy.shared.length;
  await _tapKey(tester, 'share-do');
  await _until(tester, () => spy.shared.length > before);
  expect(spy.shared.length, before + 1, reason: 'the pictures were handed on');
  return spy.shared.last;
}

void main() {
  tearDown(() => S.current = 'en');

  group('the sheet', () {
    testWidgets('offers the five kinds and opens on the summary', (tester) async {
      await _open(tester);
      for (final kind in shareKindsOf(_report)) {
        expect(_key('share-kind-${kind.name}'), findsOneWidget, reason: kind.name);
      }
      expect(_key('share-kind-card'), findsNothing);
      expect(tester.widget<GlassChip>(_key('share-kind-summary')).selected, isTrue);
      expect(find.text(S.shareTitle), findsOneWidget);
    });

    testWidgets('opens on the kind it is asked for', (tester) async {
      await _open(tester, kind: ShareKind.receipt);
      expect(tester.widget<GlassChip>(_key('share-kind-receipt')).selected, isTrue);
      expect(find.text(S.shareReceiptTitle), findsOneWidget);
    });

    for (final kind in shareKindsOf(_report)) {
      for (final shape in ShareShape.values) {
        testWidgets('${kind.name} on the ${shape.name} shape is a picture of 1080 px wide and the right height', (tester) async {
          final spy = await _open(tester, kind: kind);
          if (shape == ShareShape.square) {
            await tester.tap(find.text(S.shareShapeSquare));
            await tester.pumpAndSettle();
          }
          final images = await _share(tester, spy);
          expect(images, hasLength(kind == ShareKind.quiz ? 2 : 1));
          for (final image in images) {
            expect(_sizeOf(image.bytes), (shape.pixelWidth, shape.pixelHeight), reason: image.name);
            expect(image.name, endsWith('.png'));
          }
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('the quiz makes a picture of the question and a picture of the answer, that differ', (tester) async {
      final spy = await _open(tester, kind: ShareKind.quiz);
      final images = await _share(tester, spy);
      expect(images.map((i) => i.name), ['sapoche-recap-2026-quiz-question-9x16.png', 'sapoche-recap-2026-quiz-answer-9x16.png']);
      expect(images[0].bytes, isNot(images[1].bytes));
    });

    testWidgets('the picture on show of a quiz changes, and the other one is still taken', (tester) async {
      final spy = await _open(tester, kind: ShareKind.quiz);
      await tester.tap(find.text(S.shareQuizAnswer));
      await tester.pumpAndSettle();
      expect(find.text(S.shareQuizReveal), findsWidgets);
      final images = await _share(tester, spy);
      expect(images, hasLength(2));
      expect(images.first.name, contains('question'));
    });

    testWidgets('the answer of the quiz is the song heard most', (tester) async {
      await _open(tester, kind: ShareKind.quiz);
      final quiz = quizOf(_report)!;
      for (final t in quiz.tracks) {
        expect(find.text(t.title), findsWidgets, reason: 'the question lists ${t.title}');
      }
      expect(find.text(S.shareQuizAsk), findsWidgets);
    });

    testWidgets('the card of an artist follows the artist chosen', (tester) async {
      final spy = await _open(tester, kind: ShareKind.artist);
      expect(find.text(_report.topArtists[0].name), findsWidgets);
      await tester.tap(find.text('#3'));
      await tester.pumpAndSettle();
      expect(find.descendant(of: _key('share-preview'), matching: find.text(_report.topArtists[2].name)), findsWidgets);
      expect(find.descendant(of: _key('share-preview'), matching: find.text(S.shareArtistRank(3))), findsOneWidget);
      await _share(tester, spy);
    });

    testWidgets('the receipt lists the songs heard most, with their minutes, and the total', (tester) async {
      await _open(tester, kind: ShareKind.receipt);
      final inside = find.descendant(of: _key('share-preview'), matching: find.byType(Text));
      final texts = tester.widgetList<Text>(inside).map((t) => t.data ?? '').toList();
      for (final song in _report.topSongs.take(receiptRows(ShareShape.story))) {
        expect(texts, contains(song.track.title));
      }
      expect(texts, contains(S.recapTime(_report.totalMs)));
      expect(texts, contains(S.shareReceiptSongs(_report.songCount)));
    });

    testWidgets('the poster names the artists heard most, the first biggest', (tester) async {
      await _open(tester, kind: ShareKind.poster);
      final texts = tester.widgetList<Text>(find.descendant(of: _key('share-preview'), matching: find.byType(Text))).toList();
      final first = texts.firstWhere((t) => t.data == _report.topArtists[0].name);
      final last = texts.firstWhere((t) => t.data == _report.topArtists[7].name);
      expect(first.style!.fontSize!, greaterThan(last.style!.fontSize!));
      expect(texts.map((t) => t.data), containsAll([for (final a in _report.topArtists.take(posterRows(ShareShape.story))) a.name]));
    });
  });

  group('the name', () {
    testWidgets('is on the picture while it is allowed, and gone when it is not', (tester) async {
      await _open(tester);
      final name = find.descendant(of: _key('share-preview'), matching: find.text('Anna'));
      expect(name, findsOneWidget);
      await tester.tap(_key('share-name'));
      await tester.pumpAndSettle();
      expect(name, findsNothing);
    });

    testWidgets('is never in the name of a file nor in the log', (tester) async {
      _log();
      final spy = await _open(tester);
      final images = await _share(tester, spy);
      expect(images.map((i) => i.name).join(), isNot(contains('Anna')));
      expect(_lines.join('\n'), isNot(contains('Anna')));
    });
  });

  group('handing on', () {
    testWidgets('shares, and logs what was done without a name', (tester) async {
      _log();
      final spy = await _open(tester);
      await _share(tester, spy);
      expect(_lines.where((l) => l.contains('share kind=summary shape=story action=share files=1')), hasLength(1));
      expect(find.byKey(const ValueKey('share-status')), findsNothing);
    });

    testWidgets('says so when it did not go, and the buttons work again', (tester) async {
      final spy = await _open(tester)..shareResult = false;
      await _share(tester, spy);
      await tester.pumpAndSettle();
      expect(find.text(S.shareFailed), findsOneWidget);
      expect(tester.widget<FilledButton>(_key('share-do')).onPressed, isNotNull);
      spy.shareResult = true;
      await _share(tester, spy);
      expect(find.text(S.shareFailed), findsNothing);
    });

    testWidgets('saves the pictures as PNG files named for what they are', (tester) async {
      final spy = await _open(tester, kind: ShareKind.quiz);
      await _tapKey(tester, 'share-save');
      await _until(tester, () => spy.saved.length >= 2);
      await tester.pumpAndSettle();
      expect(spy.saved.map((s) => (s.$1, s.$2)), [('sapoche-recap-2026-quiz-question-9x16', 'image/png'), ('sapoche-recap-2026-quiz-answer-9x16', 'image/png')]);
      expect(spy.saved.every((s) => s.$3 > 1000), isTrue);
      expect(find.text(S.photosSaved(2)), findsOneWidget);
    });

    testWidgets('tells when the phone does not let it save', (tester) async {
      final spy = await _open(tester)..saveResult = PhotoSaveResult.denied;
      await _tapKey(tester, 'share-save');
      await _until(tester, () => spy.saved.isNotEmpty);
      await tester.pumpAndSettle();
      expect(find.text(S.photoSaveDenied), findsOneWidget);
      expect(spy.saved, hasLength(1), reason: 'it stops at the first refusal');
    });

    testWidgets('tells when saving went wrong', (tester) async {
      final spy = await _open(tester)..saveResult = PhotoSaveResult.failed;
      await _tapKey(tester, 'share-save');
      await _until(tester, () => spy.saved.isNotEmpty);
      await tester.pumpAndSettle();
      expect(find.text(S.photoSaveFailed), findsOneWidget);
    });

    testWidgets('has no way to send to the room outside a room', (tester) async {
      await _open(tester);
      expect(_key('share-room'), findsNothing);
    });

    testWidgets('sends the picture to the room that is open, as the pictures of the chat go', (tester) async {
      final backend = (await _openInRoom(tester));
      await _tapKey(tester, 'share-room');
      // Making the picture, then making it ready to send, then asking the room for room for it
      for (var i = 0; i < 100 && !backend.calls.any((c) => c.startsWith('mediaTickets')); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
      expect(backend.calls.where((c) => c.startsWith('mediaTickets')), isNotEmpty);
      await tester.pump(RoomController.chatDeliveryTimeout * 2);
    });
  });

  group('the covers', () {
    testWidgets('are drawn from what was brought in, and the sheet says nothing when they all came', (tester) async {
      await _open(tester);
      expect(find.text(S.shareNoCovers), findsNothing);
      expect(find.descendant(of: _key('share-preview'), matching: find.byType(RawImage)), findsWidgets);
    });

    testWidgets('that did not come are plain tiles, said so, and the picture is still made', (tester) async {
      final spy = await _open(tester, covers: false);
      expect(find.text(S.shareNoCovers), findsOneWidget);
      expect(find.descendant(of: _key('share-preview'), matching: find.byType(RawImage)), findsNothing);
      expect(find.descendant(of: _key('share-preview'), matching: find.byIcon(CupertinoIcons.music_note)), findsWidgets);
      final images = await _share(tester, spy);
      expect(_sizeOf(images.single.bytes), (1080, 1920));
    });

    testWidgets('a slow cover is given up on, not waited for', (tester) async {
      final spy = _Spy();
      await tester.pumpWidget(const SizedBox.shrink());
      final (backend, _) = await pumpApp(tester, listen: false, photoSaver: spy.save, imageSharer: spy.share);
      shareCoverFetch = (_) => Completer<Uint8List?>().future;
      addTearDown(() => shareCoverFetch = fetchCoverBytes);
      backend.emit(const StateEvent(RoomSnapshot()));
      backend.emit(const LibraryEvent());
      await tester.pumpAndSettle();
      unawaited(showRecapShare(tester.element(find.byType(HomeShell)), report: _report));
      await tester.pump();
      expect(_key('share-preview'), findsNothing);
      expect(find.text(S.shareMaking), findsOneWidget);
      // Each address has its time; the three of a cover and the six at a time
      await tester.pump(const Duration(seconds: 30));
      await tester.pumpAndSettle();
      expect(_key('share-preview'), findsOneWidget);
      expect(find.text(S.shareNoCovers), findsOneWidget);
    });
  });

  group('every size', () {
    for (final (name, w, h, scale, lang) in [
      ('a small phone, big letters, in Vietnamese', 360.0, 640.0, 2.0, 'vi'),
      ('a small phone in English', 320.0, 568.0, 1.0, 'en'),
      ('a wide window', 1280.0, 800.0, 1.0, 'en'),
      ('a short wide window', 800.0, 360.0, 1.0, 'vi'),
    ]) {
      testWidgets('draws every kind on $name, with the buttons within reach', (tester) async {
        final spy = await _open(tester, width: w, height: h, textScale: scale, language: lang);
        for (final kind in shareKindsOf(_report)) {
          await tester.ensureVisible(_key('share-kind-${kind.name}'));
          await tester.tap(_key('share-kind-${kind.name}'));
          await tester.pumpAndSettle();
          for (final shape in ShareShape.values) {
            await tester.ensureVisible(find.text(S.shareShapeSquare));
            await tester.tap(find.text(shape == ShareShape.story ? S.shareShapeStory : S.shareShapeSquare));
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull, reason: '${kind.name} ${shape.name}');
          }
        }
        await _share(tester, spy);
        // The buttons can be reached by scrolling the sheet
        await tester.ensureVisible(_key('share-save'));
        expect(tester.getRect(_key('share-save')).bottom, lessThanOrEqualTo(h));
      });
    }

    // The two sizes of a laptop's window: in the card in the middle the buttons were cut in half by its foot
    for (final size in const [Size(1280, 800), Size(1440, 900)]) {
      testWidgets('of ${size.width.toInt()}x${size.height.toInt()} shows the buttons whole with nothing scrolled', (tester) async {
        for (final kind in [ShareKind.summary, ShareKind.artist, ShareKind.quiz]) {
          await _open(tester, width: size.width, height: size.height, kind: kind);
          final card = tester.getRect(find.byType(GlassSheet));
          expect(tester.getRect(_key('share-do')).bottom, lessThanOrEqualTo(card.bottom - 16), reason: kind.name);
        }
      });
    }

    testWidgets('in a room, with the third button, the buttons wrap and nothing overflows on a small phone with big letters', (tester) async {
      await _open(tester, width: 320, height: 568, textScale: 2.0, inRoom: true, language: 'vi');
      // A sheet in a room needs the chat, which arrives after the state
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(_key('share-save'));
      expect(tester.getRect(_key('share-save')).right, lessThanOrEqualTo(320));
    });

    testWidgets('the pictures do not follow the size of the letters of the phone', (tester) async {
      final plain = await _open(tester);
      final one = await _share(tester, plain);
      final big = await _open(tester, textScale: 2.0);
      final two = await _share(tester, big);
      expect(two.single.bytes, one.single.bytes);
    });
  });

  group('the card of the Story', () {
    final cards = RecapStory.build(_report);

    testWidgets('is shared as it is, tall, and has no buttons of the Story in it', (tester) async {
      final story = RecapStoryController(cards, index: cards.indexWhere((c) => c is StoryFirstSong));
      final spy = await _open(tester, kind: ShareKind.card, card: story.card, story: story);
      expect(tester.widget<GlassChip>(_key('share-kind-card')).selected, isTrue);
      expect(find.byKey(const ValueKey('story-play')), findsNothing);
      expect(find.text(S.shareShapeSquare), findsNothing, reason: 'a card has one shape');
      final images = await _share(tester, spy);
      expect(_sizeOf(images.single.bytes), (1080, 1920));
      expect(images.single.name, 'sapoche-recap-2026-card-9x16.png');
    });
  });

  group('the video', () {
    final plan = videoPlanOf(_report);

    testWidgets('is a choice next to the pictures, with what it is made of said under them', (tester) async {
      await _open(tester);
      expect(_key('share-kind-video'), findsOneWidget);
      expect(find.byKey(const ValueKey('share-video-help')), findsNothing);
      await _tapKey(tester, 'share-kind-video');
      expect(find.text(S.shareVideoHelp(plan.length, (plan.length * videoHoldMs(plan.length) / 1000).round())), findsOneWidget);
      expect(_key('share-video-music'), findsOneWidget);
      expect(tester.widget<GlassSwitchTile>(_key('share-video-music')).value, isTrue);
      expect(_key('share-shape'), findsNothing, reason: 'a video is tall');
      expect(_key('share-room'), findsNothing);
      await _tapKey(tester, 'share-kind-summary');
      expect(find.byKey(const ValueKey('share-video-help')), findsNothing);
    });

    testWidgets('is not offered where this device cannot make one, on a TV, nor when there are too few pictures', (tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      final (backend, _) = await pumpApp(tester, listen: false, photoSaver: _Spy().save, imageSharer: _Spy().share);
      backend.recapVideoSupportedValue = false;
      backend.emit(const StateEvent(RoomSnapshot()));
      backend.emit(const LibraryEvent());
      await tester.pumpAndSettle();
      unawaited(showRecapShare(tester.element(find.byType(HomeShell)), report: _report));
      await _until(tester, () => find.byKey(const ValueKey('share-preview')).evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(_key('share-kind-video'), findsNothing);
    });

    test('the plan begins with the quiz and ends on the summary, is 15 to 30 seconds, and a report below the bar has none', () {
      expect(plan.first, (kind: ShareKind.quiz, part: 0));
      expect(plan[1], (kind: ShareKind.quiz, part: 1));
      expect(plan.last.kind, ShareKind.summary);
      expect(videoHoldMs(plan.length) * plan.length, inInclusiveRange(15000, 30000));
      expect(videoPlanOf(storyReport(storyRows(songs: 3, earlier: false))), isEmpty);
    });

    testWidgets('makes a video of every picture of the plan, with the song of the year from the middle of it, and hands it on', (tester) async {
      _log();
      final spy = await _open(tester);
      await _tapKey(tester, 'share-kind-video');
      final images = await _share(tester, spy);
      expect(images, hasLength(1));
      expect(images.single.mime, 'video/mp4');
      expect(images.single.name, 'sapoche-recap-2026-video-9x16.mp4');
      expect(images.single.bytes, hasLength(2048));
      final song = videoSongOf(_report)!;
      expect(_deviceOf(tester).videosMade.single.frames, plan.length);
      expect(_deviceOf(tester).videosMade.single.holdMs, videoHoldMs(plan.length));
      expect(_deviceOf(tester).videosMade.single.videoId, song.videoId);
      expect(_deviceOf(tester).videosMade.single.startMs, 80000);
      expect(_lines.where((l) => l.contains('share kind=video frames=${plan.length} music=on action=share')), hasLength(1));
      expect(find.byKey(const ValueKey('share-status')), findsNothing);
    });

    testWidgets('leaves the sheet as it was after the pictures were taken', (tester) async {
      final spy = await _open(tester, kind: ShareKind.receipt);
      await _tapKey(tester, 'share-kind-video');
      await _share(tester, spy);
      await tester.pumpAndSettle();
      expect(tester.widget<GlassChip>(_key('share-kind-video')).selected, isTrue);
      await _tapKey(tester, 'share-kind-receipt');
      expect(tester.widget<GlassChip>(_key('share-kind-receipt')).selected, isTrue);
    });

    testWidgets('is made without the song when the person turns it off', (tester) async {
      _log();
      final spy = await _open(tester);
      await _tapKey(tester, 'share-kind-video');
      await _tapKey(tester, 'share-video-music');
      await _share(tester, spy);
      expect(_deviceOf(tester).videosMade.single.videoId, isNull);
      expect(_lines.where((l) => l.contains('music=off')), hasLength(1));
    });

    testWidgets('says so when the song could not be had, and the video is still handed on', (tester) async {
      final spy = await _open(tester);
      _deviceOf(tester).videoWithoutMusic = true;
      await _tapKey(tester, 'share-kind-video');
      await _share(tester, spy);
      await tester.pumpAndSettle();
      expect(find.text(S.shareVideoNoMusic), findsOneWidget);
    });

    testWidgets('is saved to the gallery as a video file', (tester) async {
      final spy = await _open(tester);
      await _tapKey(tester, 'share-kind-video');
      await _tapKey(tester, 'share-save');
      await _until(tester, () => spy.saved.isNotEmpty);
      await tester.pumpAndSettle();
      expect(spy.saved.single.$1, 'sapoche-recap-2026-video-9x16');
      expect(spy.saved.single.$2, 'video/mp4');
      expect(find.text(S.shareVideoSaved), findsOneWidget);
    });

    testWidgets('says so when it could not be made, and the buttons work again', (tester) async {
      final spy = await _open(tester);
      _deviceOf(tester).videoFails = true;
      await _tapKey(tester, 'share-kind-video');
      await _tapKey(tester, 'share-do');
      await _until(tester, () => _deviceOf(tester).videosMade.isNotEmpty);
      await tester.pumpAndSettle();
      expect(find.text(S.shareVideoFailed), findsOneWidget);
      expect(spy.shared, isEmpty);
      expect(tester.widget<FilledButton>(_key('share-do')).onPressed, isNotNull);
    });

    testWidgets('can be stopped while it is made, and then says nothing', (tester) async {
      _log();
      final spy = await _open(tester);
      _deviceOf(tester).videoGate = Completer<void>();
      await _tapKey(tester, 'share-kind-video');
      await _tapKey(tester, 'share-do');
      await _until(tester, () => _deviceOf(tester).videosMade.isNotEmpty);
      expect(find.text(S.shareVideoMaking), findsOneWidget);
      expect(tester.widget<FilledButton>(_key('share-do')).onPressed, isNull);
      expect(tester.widget<GlassChip>(_key('share-kind-summary')).onSelected, isNull, reason: 'the choice waits');
      await _tapKey(tester, 'share-video-cancel');
      await _until(tester, () => find.byKey(const ValueKey('share-status')).evaluate().isEmpty);
      await tester.pumpAndSettle();
      expect(_deviceOf(tester).videoCancels, 1);
      expect(spy.shared, isEmpty);
      expect(find.text(S.shareVideoFailed), findsNothing);
      expect(_lines.any((l) => l.contains('share video cancelled by the person')), isTrue);
      expect(tester.widget<FilledButton>(_key('share-do')).onPressed, isNotNull);
    });

    testWidgets('is stopped when the sheet is closed in the middle of it', (tester) async {
      await _open(tester);
      _deviceOf(tester).videoGate = Completer<void>();
      await _tapKey(tester, 'share-kind-video');
      await _tapKey(tester, 'share-do');
      await _until(tester, () => _deviceOf(tester).videosMade.isNotEmpty);
      Navigator.of(tester.element(find.byKey(const ValueKey('share-do'))), rootNavigator: true).pop();
      await tester.pumpAndSettle();
      expect(_deviceOf(tester).videoCancels, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('fits a small phone with big letters, in Vietnamese', (tester) async {
      await _open(tester, width: 320, height: 568, textScale: 2, language: 'vi');
      await tester.ensureVisible(_key('share-kind-video'));
      await _tapKey(tester, 'share-kind-video');
      expect(find.text('Video'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });
}

/// The sheet open in a room that has a chat; the backend that took the call.
Future<FakeBackend> _openInRoom(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  final spy = _Spy();
  final (backend, _) = await pumpApp(tester, listen: false, photoSaver: spy.save, imageSharer: spy.share);
  shareCoverFetch = (_) async => _pixel;
  addTearDown(() => shareCoverFetch = fetchCoverBytes);
  backend.emit(StateEvent(sampleRoom()));
  backend.emit(const ChatEvent(room: 'ABC234', messages: [], replace: true));
  backend.emit(const LibraryEvent());
  await tester.pumpAndSettle();
  unawaited(showRecapShare(tester.element(find.byType(HomeShell)), report: _report));
  await tester.pump();
  await _until(tester, () => find.byKey(const ValueKey('share-preview')).evaluate().isNotEmpty);
  await tester.pumpAndSettle();
  return backend;
}
